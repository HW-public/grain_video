import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/constants/log_tags.dart';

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

  /// 补充解析源：114/百度。实测这两家会返回离用户最近的 gccdn 节点，
  /// 而部分公共 DNS 会返回跨网/海外节点。系统 DNS 也一起作为候选。
  static const _dnsServers = ['114.114.114.114', '180.76.76.76'];

  /// DoH 解析端点（走 443，不受污染 DNS 影响）。
  ///
  /// 这类影视源域名在国内被污染成 Facebook 网段（实测
  /// `svip.feifei-play.com` 的系统 DNS/阿里 DNS 返回 31.13.95.x、
  /// 157.240.1.9，全部连不通，真实 CDN 是 216.180.x）。明文 UDP DNS 一律
  /// 不可信，必须另取一路加密解析做交叉验证。doh.pub 与 1.12.12.12 实测
  /// 返回真实答案，阿里 DoH 同样被污染，不采用。
  static const _dohEndpoints = [
    'https://doh.pub/dns-query',
    'https://1.12.12.12/dns-query',
  ];

  /// 解析源可信度：至少这么多个**独立**来源同时给出同一 IP 才采信。
  /// 污染 DNS 给出的是同一组假地址（多家上游共用污染结果），DoH 给出真实
  /// 地址，二者几乎不会重合。
  static const _minAgreement = 2;

  static const _probeTimeout = Duration(milliseconds: 700);
  static const _dnsTimeout = Duration(milliseconds: 1200);
  static const _dohTimeout = Duration(milliseconds: 2500);
  static const _cacheTtl = Duration(minutes: 10);

  /// 系统 DNS 解析超时。`InternetAddress.lookup` 本身没有超时，链路黑洞时
  /// 会无限挂住，而这正是每个新域名首连必经的第一段。
  static const _systemDnsTimeout = Duration(seconds: 2);

  /// 解析链总预算。三路来源并行后正常约 2.5s，TLS 实证再加 3s；给 6s
  /// 留余量，超时就用已拿到的来源继续，不能把首连拖到十秒以上。
  static const _resolveBudget = Duration(seconds: 6);

  /// TLS 实证的总预算：每个候选内部还有 3s 建连 + 4s 握手，不加总预算
  /// 时一批候选最坏要等 7s。
  static const _tlsBudget = Duration(seconds: 3);

  /// TLS 实证的并发上限：解析结果偶尔带几十个污染地址，不设上限会同时
  /// 开几十个握手。
  static const _verifyConcurrency = 8;

  /// 客户端读写（首包、flush）的最长等待：半开对端否则会让每条连接
  /// 永久占着 socket。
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
  final Map<String, _Choice> _cache = {};

  /// 播放反馈：缓存欠载（卡顿）累计。一次性吞吐探测只能反映建连那一刻，
  /// 会话中途节点被限速/调度到差线路时探测不出来，用户就一直卡。播放器
  /// 把 mpv 的欠载事件报进来，短窗口内多次即判定节点劣化并换节点。
  final Map<String, _StallSignal> _stalls = {};
  static const _stallWindow = Duration(seconds: 60);
  static const _stallLimit = 3;
  static const _stallCooldown = Duration(minutes: 2);

  /// 被判定劣化、暂时不要再用的节点（`host:port` → ip）。
  /// 只从缓存里删掉不够：下次连接走 [_pick] 的 RTT 探测可能又挑回同一个
  /// 节点（它往往延迟低、只是带宽差）。选路成功或实际连通后清除。
  final Map<String, String> _avoid = {};

  /// 扩展声明按系统 DNS 直连的播放地址（`network.resolve = "system"`）。
  /// 这些 `host:port` 不做多源解析、不优选，[_pick] 直接返回 null 让上游
  /// 按域名建连；代理仍照常转发（分片转发与本地播放列表需要它）。
  final Set<String> _systemDns = {};

  /// 声明该播放地址跳过宿主解析与优选，按系统 DNS 连接。
  ///
  /// 每次 open 前整组替换（[url] 为 null 即清空）：播放器是单例、同一时刻
  /// 只播一路，粘性记录反而会在换源到同名域名时把 `trusted` 也误降级。
  void useSystemDns(Uri? url) {
    _systemDns.clear();
    if (url == null) return;
    if (url.scheme != 'https' && url.scheme != 'http') return;
    final host = url.host;
    if (_isIPv4(host)) return;
    final port = url.port == 0 ? (url.scheme == 'https' ? 443 : 80) : url.port;
    final key = _cacheKey(host, port);
    _systemDns.add(key);
    _cache.remove(key);
    _avoid.remove(key);
    AppLogger.i(LogTag.cdnProxy, '$key: system DNS (extension declared)');
  }

  /// 连续连接失败的 host（host → 失败记录）。死节点上 mpv 会持续重试，
  /// 每次都要等满 5s 超时；连续失败达到阈值后直接回 502 快速失败，
  /// 让播放器尽快走错误/换源路径，而不是让用户对着转圈干等几十秒。
  ///
  /// 记录带时间戳并在 [_failTtl] 后自然过期：没有过期的话，一次网络抖动
  /// 就会让该 host 在本进程生命周期内永久 502，源恢复了也播不了。
  final Map<String, _FailStreak> _failStreak = {};
  static const _failLimit = 2;
  static const _failTtl = Duration(seconds: 30);

  /// 当前该 host 是否处于快速失败窗口内；过期即清除。
  bool _isFastFailing(String host) {
    final streak = _failStreak[host];
    if (streak == null) return false;
    if (DateTime.now().difference(streak.at) > _failTtl) {
      _failStreak.remove(host);
      return false;
    }
    return streak.count >= _failLimit;
  }

  void _noteFailure(String host) {
    final prev = _failStreak[host];
    // 窗口外重新从 1 计数（上一轮失败的余温不该累计）。
    final count =
        (prev == null || DateTime.now().difference(prev.at) > _failTtl)
        ? 1
        : prev.count + 1;
    _failStreak[host] = _FailStreak(count, DateTime.now());
  }

  /// 解析 host 并返回经过交叉验证的候选 IP（可能为空）。
  ///
  /// 给非 mpv 的 HTTP 流量（图片等）复用同一套防污染解析：dart:io 的
  /// `HttpClient` 走系统 DNS，对这类源会拿到 Facebook 网段的假地址。
  /// 返回空表示不信任任何候选，调用方应按域名直连。
  Future<Set<String>> resolveTrusted(String host) => _candidates(host, 443);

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
    final key = _cacheKey(url.host, port);
    final now = DateTime.now();
    final prev = _stalls[key];
    // 冷却期内忽略：最近刚换过节点，再抖几下不足以证明新节点也差。
    if (prev != null &&
        prev.lastRetry != null &&
        now.difference(prev.lastRetry!) < _stallCooldown) {
      return;
    }
    final count = (prev == null || now.difference(prev.at) > _stallWindow)
        ? 1
        : prev.count + 1;
    if (count < _stallLimit) {
      _stalls[key] = _StallSignal(count, now, prev?.lastRetry);
      return;
    }
    // 达到阈值：排除当前节点并重选。
    final bad = _cache[key]?.ip;
    _stalls[key] = _StallSignal(0, now, now);
    _cache.remove(key);
    if (bad != null) _avoid[key] = bad;
    AppLogger.i(LogTag.cdnProxy, 'stall x$count on $key, reselect (drop $bad)');
    // 探测要带原请求的 UA/Referer：防盗链源缺头会直接 403，测不出吞吐。
    unawaited(prefer(url, headers, exclude: bad));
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
        end = _headerEnd(head);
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
        'CONNECT ${target.host} -> ${_cache[_cacheKey(target.host, target.port)]?.ip ?? '-'}',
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
      'http forward ${uri.host}:$port -> ${_cache[_cacheKey(uri.host, port)]?.ip ?? '-'}',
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
      _failStreak.remove(host);
      _avoid.remove(_cacheKey(host, port));
      return socket;
    } on Object {
      if (ip == null) {
        _noteFailure(host);
        rethrow;
      }
      // 缓存节点失效：清掉缓存与劣化标记后重选，让它能挑回任何候选
      // （此时连不上是硬失败，比带宽劣化更严重）。
      _cache.remove(_cacheKey(host, port));
      _avoid.remove(_cacheKey(host, port));
      ip = await _pick(host, port);
      try {
        final socket = await Socket.connect(
          ip ?? host,
          port,
          timeout: const Duration(seconds: 5),
        );
        _failStreak.remove(host);
        _avoid.remove(_cacheKey(host, port));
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
    if (uri == null || !uri.hasAuthority || !_isLoopbackHost(uri.host)) {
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
    if (_isIPv4(host) || declared.isEmpty) return null;
    final port = url.port == 0 ? (url.scheme == 'https' ? 443 : 80) : url.port;
    // https 走 TLS 实证；http 源没有证书可验，只能按连通性筛。
    final verified = url.scheme == 'https'
        ? await _verifyTls(host, port, declared.toSet())
        : await _verifyTcp(port, declared);
    if (verified.isEmpty) {
      AppLogger.w(
        LogTag.cdnProxy,
        '$host: declared hosts all failed verification (${declared.length})',
      );
      return null;
    }
    // 按扩展给出的顺序取第一个通过验证的。
    final chosen = declared.firstWhere(verified.contains);
    _cache[_cacheKey(host, port)] = _Choice(chosen, DateTime.now());
    _avoid.remove(_cacheKey(host, port));
    // 声明了具体 IP 就不该再按系统 DNS 直连。
    _systemDns.remove(_cacheKey(host, port));
    AppLogger.i(
      LogTag.cdnProxy,
      '$host:$port -> $chosen (declared, ${verified.length}/${declared.length})',
    );
    return chosen;
  }

  /// 只做 TCP 连通性判断（http 源无证书可验）。
  Future<Set<String>> _verifyTcp(int port, List<String> candidates) async {
    final results = await Future.wait(
      candidates.map((ip) async {
        Socket? socket;
        try {
          socket = await Socket.connect(
            ip,
            port,
            timeout: const Duration(seconds: 3),
          );
          return ip;
        } on Object {
          return null;
        } finally {
          socket?.destroy();
        }
      }),
    );
    return results.whereType<String>().toSet();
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
    if (_isIPv4(host)) return;
    try {
      final port = url.port == 0
          ? (url.scheme == 'https' ? 443 : 80)
          : url.port;
      if (_systemDns.contains(_cacheKey(host, port))) return;
      final all = await _candidates(host, port);
      if (all.isEmpty) return;
      final key = _cacheKey(host, port);
      final avoid = _avoid[key];
      // 同时排除本次传入的坏节点与上次播放反馈标记的劣化节点。
      final kept = all.where((ip) => ip != exclude && ip != avoid).toList();
      if (kept.isEmpty) {
        // 全部被排除：劣化判断可能过于激进，退回用全部候选。
        AppLogger.d(LogTag.cdnProxy, 'prefer $host: exclude covers all');
        _avoid.remove(key);
      } else if (kept.length == 1) {
        // 只有一个可选节点：直接用它，不再测速（测出来也没得挑），
        // 同时保证真能从坏节点换走。
        _cache[key] = _Choice(kept.first, DateTime.now());
        _avoid.remove(key);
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
        _cache.remove(key);
        AppLogger.w(
          LogTag.cdnProxy,
          'prefer $host:$port: all ${candidates.length} candidate(s) failed, '
          'fall back to direct',
        );
        return;
      }
      final best = valid.first;
      _cache[key] = _Choice(best.ip, DateTime.now());
      _avoid.remove(key);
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

  /// 解析结果的短期缓存与在途去重。
  ///
  /// mpv 每个分片都会新建连接、走一次 [_pick]，不做缓存的话每个分片都要
  /// 打 4 次 DNS/DoH，代价过高且会被对端限流。
  final Map<String, _CandidateSet> _resolved = {};
  static const _resolveTtl = Duration(minutes: 3);

  /// 空结果（全部来源失败/超时）只缓存一小会儿：死源下次仍要可重试，
  /// 但 30s 内不必每次首连都重走全链。
  static const _negativeTtl = Duration(seconds: 30);
  final Map<String, Future<Set<String>>> _resolving = {};

  /// 收集候选 IP，并剔除疑似被 DNS 污染的结果。
  ///
  /// 两个判据叠加（满足其一即采信）：
  /// 1. **多源一致**：某 IP 被至少 [_minAgreement] 个独立来源同时返回；
  /// 2. **TLS 实证**：用原域名做 SNI 能握手成功——这是最可靠的信号，
  ///    被污染的假地址（Facebook/Dropbox 网段）不会为本站域名出示有效证书。
  ///
  /// 为什么需要第 2 条：实测这类源只有 114 返回真实地址，系统 DNS、百度、
  /// 阿里、DoH 全部投毒，多源一致永远凑不齐票。TLS 握手才是唯一稳定判据。
  ///
  /// 只有单个来源时不采信，返回空让调用方按域名直连。
  Future<Set<String>> _candidates(String host, int port) {
    final key = _cacheKey(host, port);
    final cached = _resolved[key];
    if (cached != null) {
      final ttl = cached.ips.isEmpty ? _negativeTtl : _resolveTtl;
      if (DateTime.now().difference(cached.at) < ttl) {
        return Future.value(cached.ips);
      }
    }
    return _resolving[key] ??= () async {
      try {
        final ips = await _resolveCandidates(host, port);
        _resolved[key] = _CandidateSet(ips, DateTime.now());
        return ips;
      } finally {
        _resolving.remove(key);
      }
    }();
  }

  Future<Set<String>> _resolveCandidates(String host, int port) async {
    final watch = Stopwatch()..start();
    // 每个来源一个集合（集合内部去重），来源之间独立。
    final groups = <Set<String>>[];
    // 来源先回来先记：总预算超时后仍可用已拿到的 groups 继续判定。
    // 预算到点后关闸：迟到的来源不再写入，避免与下方的判定并发读写。
    var open = true;
    void addIfAny(List<String> list) {
      if (open && list.isNotEmpty) groups.add(list.toSet());
    }

    // 系统 DNS、UDP、DoH 三路并行：串行时 1.2s + 2.5s 会叠加，并行只取
    // 最慢的一路。系统 lookup 自身无超时，这里显式补 2s。
    final sources = <Future<void>>[
      _lookupSystem(host).then(addIfAny),
      for (final server in _dnsServers) _queryOne(server, host).then(addIfAny),
      for (final endpoint in _dohEndpoints)
        _queryDoh(endpoint, host).then(addIfAny),
    ];
    // 总预算：任一路异常挂住时不能把首连拖死；超时就用已拿到的来源。
    // 未完成的来源仍在后台自清理（各自都有超时），此处不再等待。
    try {
      await Future.wait(sources).timeout(_resolveBudget);
    } on TimeoutException {
      AppLogger.d(LogTag.cdnProxy, '$host: resolve budget exceeded, partial');
    } finally {
      open = false;
    }

    if (groups.isEmpty) return {};
    final snapshot = groups.toList();

    // 判据 1：多源一致。
    final agreed = confirmByAgreement(snapshot, _minAgreement);
    // 判据 2：TLS 实证。对「未被多源确认」的候选做一次真实握手（SNI=域名），
    // 能成功握手的就是真节点。假地址（Facebook/Dropbox 等）不会为本域名
    // 出示证书，握手必定失败；TCP 黑路由也会在这一步超时。
    final all = <String>{for (final g in snapshot) ...g};
    final unconfirmed = all.difference(agreed);
    // TLS 与来源收集共享同一个总预算，避免 6s + 3s 叠加。
    final remaining = _resolveBudget - watch.elapsed;
    final budget = remaining < _tlsBudget ? remaining : _tlsBudget;
    final verified = budget <= Duration.zero
        ? <String>{}
        : await _verifyTls(host, port, unconfirmed, budget: budget);

    final trusted = {...agreed, ...verified};
    if (trusted.isEmpty) {
      AppLogger.w(
        LogTag.cdnProxy,
        '$host: no IP passed agreement or TLS verify '
        '(${groups.length} sources, ${all.length} candidates)',
      );
    } else {
      AppLogger.i(
        LogTag.cdnProxy,
        '$host: trusted ${trusted.length}/${all.length} '
        '(agreed=${agreed.length}, tls=${verified.length})',
      );
    }
    return trusted;
  }

  /// 系统 DNS 解析（带超时；失败返回空列表，不抛）。
  Future<List<String>> _lookupSystem(String host) async {
    try {
      final result = <String>[];
      for (final address in await InternetAddress.lookup(
        host,
      ).timeout(_systemDnsTimeout)) {
        if (address.type == InternetAddressType.IPv4) {
          result.add(address.address);
        }
      }
      return result;
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'system lookup $host failed: $e');
      return const [];
    }
  }

  /// 已确认被污染的网段（DNS 投毒返回的常见落地）。
  ///
  /// `31.13.x` / `157.240.x` / `69.63.180.x` / `173.252.x` 等是 Facebook
  /// 的地址，`108.160.x` 是 Dropbox，`0.0.0.0` 是黑洞。这类地址不可能
  /// 为影视源域名提供证书，直接排除，省掉一次 3s 的握手超时。
  static bool _isPoisonedSubnet(String ip) => isPoisonedSubnet(ip);

  /// 并发验证候选 IP 能否用 [host] 完成 TLS 握手（SNI 正确、证书有效）。
  ///
  /// 只测 https 端口；http 源（端口 80）无法做 TLS 验证，只能靠多源一致。
  /// [budget] 为整批的总时限（默认 [_tlsBudget]），到时丢弃未完成的结果；
  /// 单个候选仍保留自己的建连/握手超时。
  Future<Set<String>> _verifyTls(
    String host,
    int port,
    Set<String> candidates, {
    Duration budget = _tlsBudget,
  }) async {
    if (port != 443 || candidates.isEmpty) return {};
    final probes = candidates.where((ip) => !_isPoisonedSubnet(ip)).toList();
    if (probes.isEmpty) return {};
    Future<String?> probe(String ip) async {
      Socket? raw;
      try {
        raw = await Socket.connect(
          ip,
          port,
          timeout: const Duration(seconds: 3),
        );
        final secure = await SecureSocket.secure(
          raw,
          host: host, // SNI + 证书校验按原域名
        ).timeout(const Duration(seconds: 4));
        secure.destroy();
        return ip;
      } on Object {
        return null;
      } finally {
        raw?.destroy();
      }
    }

    // 分批限并发（避免几十个污染地址同时握手），整批共享 [budget]：
    // 每批只等「剩余预算」，用掉的时间从下一批扣。
    final watch = Stopwatch()..start();
    final results = <String>[];
    for (var i = 0; i < probes.length; i += _verifyConcurrency) {
      final left = budget - watch.elapsed;
      if (left <= Duration.zero) break;
      final end = i + _verifyConcurrency;
      final batch = probes.sublist(
        i,
        end > probes.length ? probes.length : end,
      );
      try {
        final done = await Future.wait(batch.map(probe)).timeout(left);
        results.addAll(done.whereType<String>());
      } on TimeoutException {
        break;
      }
    }
    return results.toSet();
  }

  /// DoH JSON 查询（RFC 8484 的 JSON 变体）：返回 A 记录。
  /// 走 443 加密通道，不受本地污染 DNS 影响；失败按空结果处理。
  Future<List<String>> _queryDoh(String endpoint, String host) async {
    // 必须 DIRECT：全局 HttpOverrides 会把 HttpClient 接到用户代理上，
    // 而部分代理对 DoH 端点直接 RST（实测设备上 1.12.12.12/doh.pub 被重置，
    // 同一网络里系统 curl 却是 200）。这里绕过 HttpOverrides 取裸客户端。
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse(
        endpoint,
      ).replace(queryParameters: {'name': host, 'type': 'A'});
      final request = await client.getUrl(uri).timeout(_dohTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(_dohTimeout);
      if (response.statusCode != 200) {
        await response.drain<void>();
        return const [];
      }
      final body = await utf8.decodeStream(response).timeout(_dohTimeout);
      final json = jsonDecode(body);
      if (json is! Map) return const [];
      final answers = json['Answer'];
      if (answers is! List) return const [];
      final result = <String>[];
      for (final answer in answers) {
        if (answer is! Map) continue;
        // type 1 = A；CNAME 等其它类型跳过。
        if (answer['type'] != 1) continue;
        final data = answer['data'];
        if (data is String && _isIPv4(data)) result.add(data);
      }
      return result;
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'doh $endpoint failed: $e');
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  /// 解析 host 并返回最优 IP；无法解析时返回 null（调用方直接用域名）。
  ///
  /// [port] 只用于 TCP 探测：http 源常跑在非标准端口，按 443 探测会全部
  /// 失败而退化成「用域名直连」，优选形同虚设。
  Future<String?> _pick(String host, int port) async {
    if (_isIPv4(host)) return host;
    final key = _cacheKey(host, port);
    // 扩展声明按系统 DNS：不做多源解析，返回 null 让上游按域名建连。
    if (_systemDns.contains(key)) return null;
    final cached = _cache[key];
    final now = DateTime.now();
    if (cached != null && now.difference(cached.at) < _cacheTtl) {
      return cached.ip;
    }

    final all = await _candidates(host, port);
    if (all.isEmpty) return null;
    // 播放反馈标记的劣化节点不参与 RTT 探测：它往往延迟低但带宽差，
    // 不排除的话换节点后会立刻又选中它。
    final avoid = _avoid[key];
    final kept = all.where((ip) => ip != avoid).toList();
    final candidates = kept.isEmpty ? all : kept;
    final best = candidates.length == 1
        ? candidates.first
        : await _fastest(candidates, port);
    // 探测全部连不上：返回 null 让调用方按域名直连，不把流量打到握手
    // 都失败的 IP 上。
    if (best == null) {
      AppLogger.d(
        LogTag.cdnProxy,
        '$host:$port: no reachable candidate, direct',
      );
      return null;
    }
    _cache[key] = _Choice(best, now);
    AppLogger.i(
      LogTag.cdnProxy,
      '$host:$port -> $best (${candidates.length} candidates)',
    );
    return best;
  }

  Future<List<String>> _queryOne(String server, String host) async {
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final id = Random().nextInt(0x10000);
      final completer = Completer<Uint8List?>();
      // send 失败（无网络路由时 errno 101）在 Dart 里走 socket 的 stream
      // error 通道而不是同步抛出；必须监听 onError，否则会变成 zone 级
      // 未捕获异常（真机日志实测）。
      sub = socket.listen(
        (event) {
          if (event != RawSocketEvent.read || completer.isCompleted) return;
          final datagram = socket?.receive();
          if (datagram == null) return;
          final data = datagram.data;
          if (data.length < 12) return;
          if (((data[0] << 8) | data[1]) != id) return;
          completer.complete(data);
        },
        onError: (Object _) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );
      socket.send(buildDnsQueryA(id, host), InternetAddress(server), 53);
      final data = await completer.future.timeout(
        _dnsTimeout,
        onTimeout: () => null,
      );
      return data == null ? const [] : parseDnsAResponse(data);
    } on Object {
      return const [];
    } finally {
      await sub?.cancel();
      socket?.close();
    }
  }

  /// 并行 TCP 探测（握手 RTT），返回最快的 IP；全部失败返回 null。
  Future<String?> _fastest(Iterable<String> ips, int port) async {
    final results = await Future.wait(
      ips.map((ip) async {
        final watch = Stopwatch()..start();
        Socket? socket;
        try {
          socket = await Socket.connect(ip, port, timeout: _probeTimeout);
          watch.stop();
          return (ip, watch.elapsedMicroseconds);
        } on Object {
          return (ip, -1);
        } finally {
          socket?.destroy();
        }
      }),
    );
    final valid = results.where((r) => r.$2 >= 0).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return valid.isEmpty ? null : valid.first.$1;
  }
}

class _Choice {
  const _Choice(this.ip, this.at);

  final String ip;
  final DateTime at;
}

/// 某 host 的连续连接失败记录（带最后失败时间，用于过期判定）。
class _FailStreak {
  const _FailStreak(this.count, this.at);

  final int count;
  final DateTime at;
}

/// 某 host 的播放卡顿累计（窗口计数 + 上次换节点时间）。
class _StallSignal {
  const _StallSignal(this.count, this.at, this.lastRetry);

  final int count;
  final DateTime at;
  final DateTime? lastRetry;
}

/// 某 host 的交叉验证后候选 IP（带解析时间，用于短期缓存）。
class _CandidateSet {
  const _CandidateSet(this.ips, this.at);

  final Set<String> ips;
  final DateTime at;
}

int _headerEnd(List<int> bytes) {
  for (var i = 3; i < bytes.length; i++) {
    if (bytes[i - 3] == 13 &&
        bytes[i - 2] == 10 &&
        bytes[i - 1] == 13 &&
        bytes[i] == 10) {
      return i + 1;
    }
  }
  return -1;
}

bool _isLoopbackHost(String host) {
  final value = host.toLowerCase();
  return value == '127.0.0.1' || value == 'localhost' || value == '::1';
}

/// 优选缓存键：同一 host 的 http/https 可能落在不同节点与不同端口，
/// 只按 host 缓存会让后写入的结果覆盖先前的（探测用的端口也会错）。
String _cacheKey(String host, int port) => '$host:$port';

/// 交叉验证：只保留被至少 [minAgreement] 个**不同解析来源**同时返回的 IP。
/// 输入按来源分组（每组是一次独立解析的结果）。国内这类源被 DNS 污染时，
/// 被污染的几个来源会给出一整组假地址、真实来源给出真实地址，二者几乎
/// 不会重合，因此「多源一致」是识别假 IP 的有效信号。
Set<String> confirmByAgreement(Iterable<Set<String>> groups, int minAgreement) {
  final votes = <String, int>{};
  for (final group in groups) {
    for (final ip in group) {
      votes[ip] = (votes[ip] ?? 0) + 1;
    }
  }
  return votes.entries
      .where((e) => e.value >= minAgreement)
      .map((e) => e.key)
      .toSet();
}

/// 是否属于已知的 DNS 投毒落地网段（Facebook/Dropbox/黑洞）。
///
/// 这些网段的地址不可能为影视源域名出示有效证书，TLS 验证前直接剔除，
/// 省掉一次 3s 的连接/握手超时。
bool isPoisonedSubnet(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]) ?? -1;
  final b = int.tryParse(parts[1]) ?? -1;
  if (a <= 0) return true; // 0.0.0.0 / 非法
  if (a == 31 && b == 13) return true; // Facebook
  if (a == 157 && b == 240) return true; // Facebook
  if (a == 69 && b == 63) return true; // Facebook
  if (a == 173 && b == 252) return true; // Facebook
  if (a == 66 && b == 220) return true; // Facebook
  if (a == 108 && b == 160) return true; // Dropbox
  return false;
}

bool _isIPv4(String s) {
  final parts = s.split('.');
  if (parts.length != 4) return false;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}

/// 解析 CONNECT 的 authority 形式（`host:port` / `[v6]:port`）。
({String host, int port})? parseAuthority(String value) {
  if (value.startsWith('[')) {
    final close = value.indexOf(']');
    if (close < 0 || close + 1 >= value.length) return null;
    if (value[close + 1] != ':') return null;
    final port = int.tryParse(value.substring(close + 2));
    if (port == null) return null;
    return (host: value.substring(1, close), port: port);
  }
  final colon = value.lastIndexOf(':');
  if (colon <= 0) return null;
  final port = int.tryParse(value.substring(colon + 1));
  if (port == null) return null;
  return (host: value.substring(0, colon), port: port);
}

/// 构造 DNS A 查询报文（标准 12 字节头 + 单问题）。
Uint8List buildDnsQueryA(int id, String host) {
  final builder = BytesBuilder();
  builder.addByte(id >> 8);
  builder.addByte(id & 0xff);
  builder.add(const [0x01, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
  for (final label in host.split('.')) {
    if (label.isEmpty) continue;
    final bytes = ascii.encode(label);
    if (bytes.length > 63) continue;
    builder.addByte(bytes.length);
    builder.add(bytes);
  }
  builder.addByte(0);
  builder.add(const [0x00, 0x01, 0x00, 0x01]); // TYPE=A, CLASS=IN
  return builder.toBytes();
}

/// 解析 DNS 响应里的 A 记录（忽略 CNAME 等其它类型）。
List<String> parseDnsAResponse(Uint8List data) {
  if (data.length < 12) return const [];
  final questions = (data[4] << 8) | data[5];
  final answers = (data[6] << 8) | data[7];
  var offset = 12;
  for (var i = 0; i < questions; i++) {
    offset = _skipName(data, offset);
    if (offset < 0 || offset + 4 > data.length) return const [];
    offset += 4;
  }
  final result = <String>[];
  for (var i = 0; i < answers; i++) {
    offset = _skipName(data, offset);
    if (offset < 0 || offset + 10 > data.length) break;
    final type = (data[offset] << 8) | data[offset + 1];
    final length = (data[offset + 8] << 8) | data[offset + 9];
    offset += 10;
    if (offset + length > data.length) break;
    if (type == 1 && length == 4) {
      result.add(
        '${data[offset]}.${data[offset + 1]}.'
        '${data[offset + 2]}.${data[offset + 3]}',
      );
    }
    offset += length;
  }
  return result;
}

int _skipName(Uint8List data, int offset) {
  var cursor = offset;
  while (cursor < data.length) {
    final length = data[cursor];
    if (length == 0) return cursor + 1;
    if ((length & 0xc0) == 0xc0) return cursor + 2;
    cursor += 1 + length;
  }
  return -1;
}
