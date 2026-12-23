import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/net/cdn_net_helpers.dart';
import 'package:grain_video/core/net/cdn_resolver.dart';
import 'package:grain_video/core/net/cdn_routing_policy.dart';

export 'package:grain_video/core/net/cdn_net_helpers.dart';
export 'package:grain_video/core/net/cdn_resolver.dart';

/// 本地 CONNECT 代理：给 mpv 的 HTTPS 媒体连接做 CDN 优选。
///
/// 背景（2026-12-04 真机实测）：部分源的同一个域名在不同 DNS 答案里会
/// 落到不同 CDN 节点，速度差 20 倍（7MB/s vs 0.35MB/s）。mpv/ffmpeg
/// 每个分片都新建连接、重新解析 DNS，会话中途被轮换到慢节点就会周期性
/// 欠载。系统 DNS 不可控，因此这里自己解析候选 IP、并行探测、固定最快
/// 节点，缓存 10 分钟，会话内不再被轮换。
///
/// 只监听 127.0.0.1，只允许 CONNECT 到 80/443；mpv 侧通过
/// `http-proxy` 指向它。TLS 由 mpv 端到端完成（代理只转发字节），
/// SNI/证书校验不受影响。
class CdnProxy {
  CdnProxy._internal();

  static final CdnProxy instance = CdnProxy._internal();

  static const _ioTimeout = Duration(seconds: 5);

  /// 吞吐探测总时限。`channel.timeout` 只约束事件间隔，慢速涓流（每
  /// 3.9s 一个字节）可以一直续命，必须另有从开始计时的硬时限。
  static const _measureBudget = Duration(seconds: 5);

  /// 拒绝的端口：特权端口（<1024，除 80/443）与常见危险服务。
  /// 其余端口一律放行——影视源的播放列表/分片常用非标准端口
  /// （如 142.248.97.115:21302、8xxx 等），硬白名单会让起播直接失败。
  static const _blockedPorts = <int>{
    21,
    22,
    23,
    25,
    135,
    137,
    138,
    139,
    445,
    1433,
    1521,
    3306,
    3389,
    5432,
    6379,
    27017,
  };

  static bool _isAllowedPort(int port) {
    if (port < 1024 && port != 80 && port != 443) return false;
    return !_blockedPorts.contains(port);
  }

  ServerSocket? _server;
  String? _url;
  Future<String?>? _starting;

  /// 每 `host:port` 的选路状态（优选缓存/劣化/失败/系统 DNS/解析候选）。
  final CdnRoutingPolicy _policy = CdnRoutingPolicy();
  late final CdnResolver _resolver = CdnResolver(_policy);

  /// 最近一次由播放器声明为 system DNS 的键：换源时只撤销自己声明的那条，
  /// 不清空其他域名（并行预取/图片请求的策略保持不变）。
  String? _lastSystemDnsKey;

  /// 声明该播放地址跳过宿主解析与优选，按系统 DNS 连接。
  ///
  /// 播放器是单例、同一时刻只播一路：每次 open 前只替换上一次声明的键；
  /// 粘性记录反而会在换源到同名域名时把 `trusted` 也误降级。
  void useSystemDns(Uri? url) {
    final prev = _lastSystemDnsKey;
    if (prev != null) _policy.setSystemDns(prev, enabled: false);
    _lastSystemDnsKey = null;
    if (url == null) return;
    if (url.scheme != 'https' && url.scheme != 'http') return;
    final host = url.host;
    if (isIPv4(host) || isLoopbackHost(host)) return;
    final port = url.port == 0 ? (url.scheme == 'https' ? 443 : 80) : url.port;
    final key = cdnCacheKey(host, port);
    _policy.setSystemDns(key, enabled: true);
    _lastSystemDnsKey = key;
    AppLogger.i(LogTag.cdnProxy, '$key: system DNS (extension declared)');
  }

  /// 当前该 host 是否处于快速失败窗口内；过期即清除。
  bool _isFastFailing(String host) =>
      _policy.isFastFailing(host, DateTime.now());

  void _noteFailure(String host) => _policy.noteFailure(host, DateTime.now());

  /// 解析 host 并返回经过交叉验证的候选 IP（可能为空）。
  ///
  /// 给非 mpv 的 HTTP 流量（图片等）复用同一套防污染解析：dart:io 的
  /// `HttpClient` 走系统 DNS，对这类源会拿到 Facebook 网段的假地址。
  /// 返回空表示不信任任何候选，调用方应按域名直连。
  Future<Set<String>> resolveTrusted(String host) =>
      _resolver.candidates(host, 443);

  /// 播放器反馈一次缓存欠载（卡顿）。
  ///
  /// 同一 host 在 [_stallWindow] 内累计到 [_stallLimit] 次，就清掉它的优选
  /// 缓存并排除当前节点，下次连接重新探测选路。有 [_stallCooldown] 冷却，
  /// 避免第一次抖动就反复重探（每次探测本身要拉 64KB，也有代价）。
  Future<void> reportStall(
    Uri url, [
    Map<String, String> headers = const {},
  ]) async {
    if (url.scheme != 'https' && url.scheme != 'http') return;
    final port = url.port == 0 ? (url.scheme == 'https' ? 443 : 80) : url.port;
    final key = cdnCacheKey(url.host, port);
    final signal = _policy.noteStall(key, DateTime.now());
    if (!signal.reselect) return;
    AppLogger.i(
      LogTag.cdnProxy,
      'stall x${signal.count} on $key, reselect (drop ${signal.bad})',
    );
    // 探测要带原请求的 UA/Referer：防盗链源缺头会直接 403，测不出吞吐。
    unawaited(prefer(url, headers, exclude: signal.bad));
  }

  Future<String?> ensureStarted() {
    return _starting ??= _start()
        .timeout(const Duration(seconds: 3))
        .then(
          (url) {
            // 启动失败（端口占用等临时问题）时清掉缓存，下次打开重试，
            // 否则代理/优选会在整个进程生命周期里被静默禁用。
            if (url == null) _starting = null;
            return url;
          },
          // 绑端口挂住时不能把 `_starting` 永久钉死：清缓存供下次重试，
          // 本次按「代理不可用」降级（调用方回退直连）。
          onError: (Object e) {
            _starting = null;
            AppLogger.w(LogTag.cdnProxy, 'start timeout', e);
            return null;
          },
        );
  }

  Future<String?> _start() async {
    if (_server != null) return _url;
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen(
        (client) => unawaited(_handle(client)),
        onError: (Object e) => AppLogger.w(LogTag.cdnProxy, 'server error', e),
      );
      final url = 'http://127.0.0.1:${server.port}';
      _url = url;
      AppLogger.i(LogTag.cdnProxy, 'listening $url');
      return url;
    } on Object catch (e) {
      AppLogger.w(LogTag.cdnProxy, 'start failed', e);
      return null;
    }
  }

  Future<void> _handle(Socket client) async {
    final iterator = StreamIterator<List<int>>(client);
    final head = <int>[];
    var end = -1;
    try {
      while (true) {
        // 半开连接下 moveNext 可以永不返回；首包等不到就整条销毁，
        // 否则每个半开连接都会永久泄漏一个 socket 与一个 handle 协程。
        final bool hasNext;
        try {
          hasNext = await iterator.moveNext().timeout(_ioTimeout);
        } on TimeoutException {
          AppLogger.d(LogTag.cdnProxy, 'client head read timed out');
          client.destroy();
          return;
        }
        if (!hasNext) break;
        head.addAll(iterator.current);
        end = headerEnd(head);
        if (end >= 0) break;
        if (head.length > 16 * 1024) {
          await iterator.cancel();
          client.destroy();
          return;
        }
      }
      if (end < 0) {
        await iterator.cancel();
        client.destroy();
        return;
      }
      final requestLine = latin1
          .decode(head.sublist(0, end))
          .split('\r\n')
          .first;
      final parts = requestLine.split(' ');
      if (parts.length < 2) {
        client.write('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
        await _flush(client);
        await iterator.cancel();
        client.destroy();
        return;
      }
      if (parts[0] != 'CONNECT') {
        // ffmpeg 的 demuxer http_proxy 对 m3u8 本身也生效，本地播放列表
        // （127.0.0.1 的 absolute-form GET）必须转发，否则 405。
        if ((parts[0] == 'GET' || parts[0] == 'HEAD') &&
            await _forwardLoopback(client, iterator, head, end, parts[1])) {
          return;
        }
        // 明文 http 源的请求同样走代理（absolute-form）：上游按优选节点
        // 连接后改写为 origin-form 转发。只允许 http: scheme。
        if ((parts[0] == 'GET' || parts[0] == 'HEAD' || parts[0] == 'POST') &&
            await _forwardHttp(
              client,
              iterator,
              head,
              end,
              parts[1],
              parts[0],
            )) {
          return;
        }
        client.write(
          'HTTP/1.1 405 Method Not Allowed\r\n'
          'Connection: close\r\n\r\n',
        );
        await _flush(client);
        await iterator.cancel();
        client.destroy();
        return;
      }
      final target = parseAuthority(parts[1]);
      // 端口白名单只挡明显的滥用（telnet/smtp 等）；片源的播放列表/分片
      // 常跑在非标准端口上（实测毒蛇电影用 142.248.97.115:21302），白名单
      // 会把它们全部 403 拒绝，导致「起播即失败」。改为只排除特权端口
      // 与常见危险服务端口。
      if (target == null || !_isAllowedPort(target.port)) {
        client.write('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
        await _flush(client);
        await iterator.cancel();
        client.destroy();
        return;
      }
      // 该 host 连续连不通：已确认是死节点/线路问题，快速失败让播放器
      // 立刻报错（用户点重试或换源），不再逐次等满连接超时。
      if (_isFastFailing(target.host)) {
        AppLogger.d(LogTag.cdnProxy, 'fast-fail ${target.host}');
        client.write('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
        await _flush(client);
        await iterator.cancel();
        client.destroy();
        return;
      }
      final Socket upstream;
      try {
        upstream = await _connectUpstream(target.host, target.port);
      } on Object catch (e) {
        AppLogger.d(LogTag.cdnProxy, 'CONNECT ${target.host} failed: $e');
        client.write('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
        await _flush(client);
        await iterator.cancel();
        client.destroy();
        return;
      }
      AppLogger.d(
        LogTag.cdnProxy,
        'CONNECT ${target.host} -> ${_policy.ipOf(cdnCacheKey(target.host, target.port)) ?? '-'}',
      );
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (!await _flush(client)) {
        upstream.destroy();
        client.destroy();
        return;
      }
      // CONNECT 与 TLS ClientHello 常在同一包：握手后剩余的字节要转给上游。
      final rest = head.sublist(end);
      if (rest.isNotEmpty) upstream.add(rest);
      unawaited(_upstreamToClient(upstream, client));
      await _clientToUpstream(iterator, upstream);
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'tunnel failed: $e');
    } finally {
      try {
        await iterator.cancel();
      } on Object {
        // 已关闭。
      }
      client.destroy();
    }
  }

  /// 把已写入的字节刷到客户端；对端半开时 flush 也可能永久挂住，
  /// 超时返回 false 让调用方销毁连接（返回 true 后 socket 仍可用）。
  Future<bool> _flush(Socket client) async {
    try {
      await client.flush().timeout(_ioTimeout);
      return true;
    } on TimeoutException {
      AppLogger.d(LogTag.cdnProxy, 'client flush timed out');
      return false;
    } on Object {
      return true; // 写失败：后续读写自会失败，交由外层清理。
    }
  }

  /// 把 absolute-form 的明文 HTTP 请求转发出去（http 源优选的关键一环）。
  ///
  /// ffmpeg 走 http_proxy 时，http 目标的请求行是 `GET http://h/p HTTP/1.1`，
  /// 与 https 目标的 CONNECT 完全不同：要自己按优选 IP 建连，并把请求行
  /// 改写成 origin-form（`GET /p HTTP/1.1`）再发给上游。
  Future<bool> _forwardHttp(
    Socket client,
    StreamIterator<List<int>> iterator,
    List<int> head,
    int end,
    String target,
    String method,
  ) async {
    final uri = Uri.tryParse(target);
    if (uri == null || !uri.hasAuthority || uri.scheme != 'http') return false;
    final port = uri.hasPort ? uri.port : 80;
    if (!_isAllowedPort(port)) return false;
    final Socket upstream;
    try {
      upstream = await _connectUpstream(uri.host, port);
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'http ${uri.host} failed: $e');
      client.write('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
      await _flush(client);
      await iterator.cancel();
      client.destroy();
      return true;
    }
    final lines = latin1.decode(head.sublist(0, end)).split('\r\n');
    final path = uri.path.isEmpty ? '/' : uri.path;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    final rewritten = <String>[
      '$method $path$query HTTP/1.1',
      ...lines.skip(1),
    ].join('\r\n');
    upstream.add(latin1.encode(rewritten));
    final rest = head.sublist(end);
    if (rest.isNotEmpty) upstream.add(rest);
    AppLogger.d(
      LogTag.cdnProxy,
      'http forward ${uri.host}:$port -> ${_policy.ipOf(cdnCacheKey(uri.host, port)) ?? '-'}',
    );
    unawaited(_upstreamToClient(upstream, client));
    await _clientToUpstream(iterator, upstream);
    return true;
  }

  /// 按优选 IP 建连；缓存节点失效时丢弃缓存重选一次，仍失败才抛出。
  ///
  /// 失败会记入 [_failStreak]，连续失败后由调用方走快速失败，避免每个
  /// 分片都等满连接超时。
  Future<Socket> _connectUpstream(String host, int port) async {
    var ip = await _pick(host, port);
    try {
      final socket = await Socket.connect(
        ip ?? host,
        port,
        timeout: const Duration(seconds: 5),
      );
      _policy.clearFailure(host);
      _policy.removeAvoid(cdnCacheKey(host, port));
      return socket;
    } on Object {
      if (ip == null) {
        _noteFailure(host);
        rethrow;
      }
      // 缓存节点失效：清掉缓存与劣化标记后重选，让它能挑回任何候选
      // （此时连不上是硬失败，比带宽劣化更严重）。
      _policy.removeChoice(cdnCacheKey(host, port));
      _policy.removeAvoid(cdnCacheKey(host, port));
      ip = await _pick(host, port);
      try {
        final socket = await Socket.connect(
          ip ?? host,
          port,
          timeout: const Duration(seconds: 5),
        );
        _policy.clearFailure(host);
        _policy.removeAvoid(cdnCacheKey(host, port));
        return socket;
      } on Object {
        _noteFailure(host);
        rethrow;
      }
    }
  }

  /// 把 absolute-form 的明文 HTTP 请求转发给本地服务（仅回环地址）。
  Future<bool> _forwardLoopback(
    Socket client,
    StreamIterator<List<int>> iterator,
    List<int> head,
    int end,
    String target,
  ) async {
    final uri = Uri.tryParse(target);
    if (uri == null || !uri.hasAuthority || !isLoopbackHost(uri.host)) {
      return false;
    }
    final port = uri.hasPort ? uri.port : 80;
    final lines = latin1.decode(head.sublist(0, end)).split('\r\n');
    final path = uri.path.isEmpty ? '/' : uri.path;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    final method = lines.first.split(' ').first;
    final rewritten = <String>[
      '$method $path$query HTTP/1.1',
      ...lines.skip(1),
    ].join('\r\n');
    final upstream = await Socket.connect(
      uri.host,
      port,
      timeout: const Duration(seconds: 3),
    );
    upstream.add(latin1.encode(rewritten));
    final rest = head.sublist(end);
    if (rest.isNotEmpty) upstream.add(rest);
    AppLogger.d(LogTag.cdnProxy, 'local forward $port$path');
    unawaited(_upstreamToClient(upstream, client));
    await _clientToUpstream(iterator, upstream);
    return true;
  }

  Future<void> _upstreamToClient(Socket upstream, Socket client) async {
    try {
      await upstream.cast<List<int>>().pipe(client);
    } on Object {
      // 任一端断开即结束。
    } finally {
      client.destroy();
    }
  }

  Future<void> _clientToUpstream(
    StreamIterator<List<int>> iterator,
    Socket upstream,
  ) async {
    try {
      while (await iterator.moveNext()) {
        upstream.add(iterator.current);
      }
      await upstream.flush();
    } on Object {
      // 任一端断开即结束。
    } finally {
      upstream.destroy();
    }
  }

  /// 采用扩展声明的 IP（`network.hosts`），TLS 验证通过后写入优选缓存。
  ///
  /// 扩展比 DNS 更了解自己的源，声明的 IP 优先使用；但**必须经过 TLS 握手
  /// 验证**（SNI=原域名、校验证书），否则插件写错 IP 会直接黑屏。验证失败
  /// 的跳过，一个都没过就什么也不写，让调用方回退到 [prefer]。
  ///
  /// 返回实际采用的 IP（未采用时为 null）。
  Future<String?> adoptDeclared(
    Uri url,
    List<String> declared, {
    Map<String, String> headers = const {},
  }) async {
    if (url.scheme != 'https' && url.scheme != 'http') return null;
    final host = url.host;
    if (isIPv4(host) || declared.isEmpty) return null;
    final port = url.port == 0 ? (url.scheme == 'https' ? 443 : 80) : url.port;
    // https 走 TLS 实证；http 源没有证书可验，只能按连通性筛。
    final verified = url.scheme == 'https'
        ? await _resolver.verifyTls(host, port, declared.toSet())
        : await _resolver.verifyTcp(port, declared);
    if (verified.isEmpty) {
      AppLogger.w(
        LogTag.cdnProxy,
        '$host: declared hosts all failed verification (${declared.length})',
      );
      return null;
    }
    // 按扩展给出的顺序取第一个通过验证的。
    final chosen = declared.firstWhere(verified.contains);
    _policy.cacheChoice(cdnCacheKey(host, port), chosen, DateTime.now());
    // 声明了具体 IP 就不该再按系统 DNS 直连。
    _policy.removeSystemDns(cdnCacheKey(host, port));
    AppLogger.i(
      LogTag.cdnProxy,
      '$host:$port -> $chosen (declared, ${verified.length}/${declared.length})',
    );
    return chosen;
  }

  /// 用真实分片/播放列表做**吞吐**探测，选出最快的 IP。
  ///
  /// 只看 TCP 握手 RTT 会选中「延迟低但带宽差」的节点（实测 209.142.71.11
  /// RTT 很低但只有 0.35MB/s）。这里对每个候选拉 64KB 播放列表，按
  /// bytes/s 选最优，结果写入缓存供后续连接使用。
  ///
  /// http 源同样适用：国内 maccms 源大量是 http，且常出现「https 死了、
  /// http 还活着」的情况（实测 v.fengbao14.com），只给 https 优选等于把
  /// 最需要选路的那批源排除在外。
  ///
  /// [exclude] 用于反馈闭环换节点：播放卡顿确认的坏节点跳过，不参与本次
  /// 优选；没有别的可选节点时才退回用它（宁可慢也别断）。
  Future<void> prefer(
    Uri url,
    Map<String, String> headers, {
    String? exclude,
  }) async {
    if (url.scheme != 'https' && url.scheme != 'http') return;
    final host = url.host;
    if (isIPv4(host)) return;
    try {
      final port = url.port == 0
          ? (url.scheme == 'https' ? 443 : 80)
          : url.port;
      if (_policy.isSystemDns(cdnCacheKey(host, port))) return;
      final all = await _resolver.candidates(host, port);
      if (all.isEmpty) return;
      final key = cdnCacheKey(host, port);
      final avoid = _policy.avoidIp(key);
      // 同时排除本次传入的坏节点与上次播放反馈标记的劣化节点。
      final kept = all.where((ip) => ip != exclude && ip != avoid).toList();
      if (kept.isEmpty) {
        // 全部被排除：劣化判断可能过于激进，退回用全部候选。
        AppLogger.d(LogTag.cdnProxy, 'prefer $host: exclude covers all');
        _policy.removeAvoid(key);
      } else if (kept.length == 1) {
        // 只有一个可选节点：直接用它，不再测速（测出来也没得挑），
        // 同时保证真能从坏节点换走。
        _policy.cacheChoice(key, kept.first, DateTime.now());
        AppLogger.i(
          LogTag.cdnProxy,
          'prefer $host:$port -> ${kept.first} (only)',
        );
        return;
      }
      final candidates = kept.isEmpty ? all : kept;
      // 主播放列表只有几百字节，直接测它会被握手耗时淹没（实测选出的
      // “最快”节点只有 1KB/s）。先解析出第一个变体，用媒体列表测吞吐。
      var probeUrl = url;
      final text = await _fetchPlaylistText(url, headers);
      if (text != null && text.contains('#EXT-X-STREAM-INF')) {
        for (final raw in text.split('\n')) {
          final line = raw.trim();
          if (line.isEmpty || line.startsWith('#')) continue;
          probeUrl = url.resolve(line);
          break;
        }
      }
      final results = await Future.wait(
        candidates.map(
          (ip) async => (ip: ip, speed: await _measure(ip, probeUrl, headers)),
        ),
      );
      final valid = results.where((e) => e.speed > 0).toList()
        ..sort((a, b) => b.speed.compareTo(a.speed));
      if (valid.isEmpty) {
        // 所有候选的真实取流都失败（TLS 被断/超时）。此时**绝不能**再留
        // 一个缓存节点：宁可清掉缓存让后续连接按域名直连，也不要主动把
        // mpv 打到实测已失败的 IP 上（否则每次连接都白等一次握手超时）。
        _policy.removeChoice(key);
        AppLogger.w(
          LogTag.cdnProxy,
          'prefer $host:$port: all ${candidates.length} candidate(s) failed, '
          'fall back to direct',
        );
        return;
      }
      final best = valid.first;
      _policy.cacheChoice(key, best.ip, DateTime.now());
      AppLogger.i(
        LogTag.cdnProxy,
        'prefer $host:$port -> ${best.ip} (${best.speed ~/ 1024}KB/s of '
        '${valid.length}/${candidates.length})',
      );
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'prefer $host failed: $e');
    }
  }

  Future<String?> _fetchPlaylistText(
    Uri url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client
          .getUrl(url)
          .timeout(const Duration(seconds: 4));
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != 200) return null;
      return await utf8
          .decodeStream(response)
          .timeout(const Duration(seconds: 4));
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _measure(String ip, Uri url, Map<String, String> headers) async {
    Socket? raw;
    try {
      final isTls = url.scheme == 'https';
      final port = url.port == 0 ? (isTls ? 443 : 80) : url.port;
      raw = await Socket.connect(ip, port, timeout: const Duration(seconds: 2));
      // http 源不建 TLS：明文直接发请求即可（这类源本来就没有证书）。
      final Socket channel;
      if (isTls) {
        channel = await SecureSocket.secure(
          raw,
          host: url.host,
          onBadCertificate: (_) => false,
        ).timeout(const Duration(seconds: 2));
      } else {
        channel = raw;
      }
      final path = url.hasQuery ? '${url.path}?${url.query}' : url.path;
      final buffer = StringBuffer()
        ..write('GET $path HTTP/1.1\r\n')
        ..write('Host: ${url.host}\r\n')
        ..write('Range: bytes=0-65535\r\n')
        ..write('Connection: close\r\n');
      headers.forEach((k, v) => buffer.write('$k: $v\r\n'));
      buffer.write('\r\n');
      final watch = Stopwatch()..start();
      channel.add(latin1.encode(buffer.toString()));
      var total = 0;
      var statusLine = '';
      var timedOut = false;
      // channel.timeout 约束的是「相邻事件间隔」，慢速涓流每 3.9s 挤一个字节
      // 可以无限续命；这里再从开始计时加一道硬预算。
      final cutoff = Timer(_measureBudget, () {
        timedOut = true;
        channel.destroy();
      });
      try {
        await for (final chunk in channel.timeout(const Duration(seconds: 4))) {
          if (statusLine.length < 32) {
            statusLine += latin1.decode(chunk, allowInvalid: true);
          }
          total += chunk.length;
          if (total > 80 * 1024) break;
        }
      } on Object {
        if (!timedOut) rethrow;
      } finally {
        cutoff.cancel();
      }
      watch.stop();
      channel.destroy();
      if (timedOut) {
        AppLogger.d(LogTag.cdnProxy, 'measure $ip timed out ($total bytes)');
      }
      if (total <= 0) return -1;
      // 非 200/206（如 403/404 的错误页）不能当吞吐有效样本，否则会把
      // 一个“秒回一个小错误页”的节点固定选中 10 分钟。
      if (!statusLine.contains(' 200 ') && !statusLine.contains(' 206 ')) {
        return -1;
      }
      return total * 1000000 ~/ watch.elapsedMicroseconds;
    } on Object {
      return -1;
    } finally {
      raw?.destroy();
    }
  }

  /// 解析 host 并返回最优 IP；无法解析时返回 null（调用方直接用域名）。
  ///
  /// [port] 只用于 TCP 探测：http 源常跑在非标准端口，按 443 探测会全部
  /// 失败而退化成「用域名直连」，优选形同虚设。
  Future<String?> _pick(String host, int port) async {
    if (isIPv4(host)) return host;
    final key = cdnCacheKey(host, port);
    // 扩展声明按系统 DNS：不做多源解析，返回 null 让上游按域名建连。
    if (_policy.isSystemDns(key)) return null;
    final now = DateTime.now();
    final cached = _policy.cachedIp(key, now);
    if (cached != null) return cached;

    final all = await _resolver.candidates(host, port);
    if (all.isEmpty) return null;
    // 播放反馈标记的劣化节点不参与 RTT 探测：它往往延迟低但带宽差，
    // 不排除的话换节点后会立刻又选中它。
    final avoid = _policy.avoidIp(key);
    final kept = all.where((ip) => ip != avoid).toList();
    final candidates = kept.isEmpty ? all : kept;
    final best = candidates.length == 1
        ? candidates.first
        : await _resolver.fastest(candidates, port);
    // 探测全部连不上：返回 null 让调用方按域名直连，不把流量打到握手
    // 都失败的 IP 上。
    if (best == null) {
      AppLogger.d(
        LogTag.cdnProxy,
        '$host:$port: no reachable candidate, direct',
      );
      return null;
    }
    _policy.cacheChoice(key, best, now);
    AppLogger.i(
      LogTag.cdnProxy,
      '$host:$port -> $best (${candidates.length} candidates)',
    );
    return best;
  }
}
