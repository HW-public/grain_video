import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../services/app_logger.dart';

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

  static const _probeTimeout = Duration(milliseconds: 700);
  static const _dnsTimeout = Duration(milliseconds: 1200);
  static const _cacheTtl = Duration(minutes: 10);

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

  /// 代理地址（`http://127.0.0.1:<port>`）；启动失败返回 null，调用方
  /// 回退为不走代理。幂等。
  Future<String?> ensureStarted() {
    return _starting ??= _start().then((url) {
      // 启动失败（端口占用等临时问题）时清掉缓存，下次打开重试，
      // 否则代理/优选会在整个进程生命周期里被静默禁用。
      if (url == null) _starting = null;
      return url;
    });
  }

  Future<String?> _start() async {
    if (_server != null) return _url;
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen(
        (client) => unawaited(_handle(client)),
        onError: (Object e) => AppLogger.w('cdnproxy', 'server error', e),
      );
      final url = 'http://127.0.0.1:${server.port}';
      _url = url;
      AppLogger.i('cdnproxy', 'listening $url');
      return url;
    } on Object catch (e) {
      AppLogger.w('cdnproxy', 'start failed', e);
      return null;
    }
  }

  Future<void> _handle(Socket client) async {
    final iterator = StreamIterator<List<int>>(client);
    final head = <int>[];
    var end = -1;
    try {
      while (await iterator.moveNext()) {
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
        await client.flush();
        await iterator.cancel();
        client.destroy();
        return;
      }
      if (parts[0] != 'CONNECT') {
        // ffmpeg 的 demuxer http_proxy 对 m3u8 本身也生效，本地播放列表
        // （127.0.0.1 的 absolute-form GET）必须转发，否则 405。
        // 只转发回环地址，避免变成开放代理。
        if ((parts[0] == 'GET' || parts[0] == 'HEAD') &&
            await _forwardLoopback(client, iterator, head, end, parts[1])) {
          return;
        }
        client.write(
          'HTTP/1.1 405 Method Not Allowed\r\n'
          'Connection: close\r\n\r\n',
        );
        await client.flush();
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
        await client.flush();
        await iterator.cancel();
        client.destroy();
        return;
      }
      var ip = await _pick(target.host);
      // 该 host 连续连不通：已确认是死节点/线路问题，快速失败让播放器
      // 立刻报错（用户点重试或换源），不再逐次等满连接超时。
      if (_isFastFailing(target.host)) {
        AppLogger.d('cdnproxy', 'fast-fail ${target.host}');
        client.write('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
        await client.flush();
        await iterator.cancel();
        client.destroy();
        return;
      }
      Socket upstream;
      try {
        upstream = await Socket.connect(
          ip ?? target.host,
          target.port,
          timeout: const Duration(seconds: 5),
        );
        _failStreak.remove(target.host);
      } on Object {
        // 缓存节点已失效：丢弃缓存重选一次，仍失败才让调用方感知。
        if (ip == null) {
          _noteFailure(target.host);
          rethrow;
        }
        _cache.remove(target.host);
        ip = await _pick(target.host);
        try {
          upstream = await Socket.connect(
            ip ?? target.host,
            target.port,
            timeout: const Duration(seconds: 5),
          );
          _failStreak.remove(target.host);
        } on Object {
          _noteFailure(target.host);
          rethrow;
        }
      }
      AppLogger.d('cdnproxy', 'CONNECT ${target.host} -> ${ip ?? '-'}');
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      await client.flush();
      // CONNECT 与 TLS ClientHello 常在同一包：握手后剩余的字节要转给上游。
      final rest = head.sublist(end);
      if (rest.isNotEmpty) upstream.add(rest);
      unawaited(_upstreamToClient(upstream, client));
      await _clientToUpstream(iterator, upstream);
    } on Object catch (e) {
      AppLogger.d('cdnproxy', 'tunnel failed: $e');
    } finally {
      try {
        await iterator.cancel();
      } on Object {
        // 已关闭。
      }
      client.destroy();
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
    AppLogger.d('cdnproxy', 'local forward $port$path');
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

  /// 用真实分片/播放列表做**吞吐**探测，选出最快的 IP。
  ///
  /// 只看 TCP 握手 RTT 会选中「延迟低但带宽差」的节点（实测 209.142.71.11
  /// RTT 很低但只有 0.35MB/s）。这里对每个候选建 TLS（SNI=域名）拉
  /// 64KB 播放列表，按 bytes/s 选最优，结果写入缓存供后续 CONNECT 使用。
  Future<void> prefer(Uri url, Map<String, String> headers) async {
    if (url.scheme != 'https') return;
    final host = url.host;
    if (_isIPv4(host)) return;
    try {
      final candidates = await _candidates(host);
      if (candidates.length <= 1) return;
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
      if (valid.isEmpty) return;
      final best = valid.first;
      _cache[host] = _Choice(best.ip, DateTime.now());
      AppLogger.i(
        'cdnproxy',
        'prefer $host -> ${best.ip} (${best.speed ~/ 1024}KB/s of '
            '${valid.length}/${candidates.length})',
      );
    } on Object catch (e) {
      AppLogger.d('cdnproxy', 'prefer $host failed: $e');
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
      raw = await Socket.connect(
        ip,
        url.port == 0 ? 443 : url.port,
        timeout: const Duration(seconds: 2),
      );
      final secure = await SecureSocket.secure(
        raw,
        host: url.host,
        onBadCertificate: (_) => false,
      ).timeout(const Duration(seconds: 2));
      final path = url.hasQuery ? '${url.path}?${url.query}' : url.path;
      final buffer = StringBuffer()
        ..write('GET $path HTTP/1.1\r\n')
        ..write('Host: ${url.host}\r\n')
        ..write('Range: bytes=0-65535\r\n')
        ..write('Connection: close\r\n');
      headers.forEach((k, v) => buffer.write('$k: $v\r\n'));
      buffer.write('\r\n');
      final watch = Stopwatch()..start();
      secure.add(latin1.encode(buffer.toString()));
      var total = 0;
      var statusLine = '';
      await for (final chunk in secure.timeout(const Duration(seconds: 4))) {
        if (statusLine.length < 32) {
          statusLine += latin1.decode(chunk, allowInvalid: true);
        }
        total += chunk.length;
        if (total > 80 * 1024) break;
      }
      watch.stop();
      secure.destroy();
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

  Future<Set<String>> _candidates(String host) async {
    final candidates = <String>{};
    try {
      for (final address in await InternetAddress.lookup(host)) {
        if (address.type == InternetAddressType.IPv4) {
          candidates.add(address.address);
        }
      }
    } on Object catch (e) {
      AppLogger.d('cdnproxy', 'system lookup $host failed: $e');
    }
    try {
      candidates.addAll(await _dnsLookupAll(host));
    } on Object catch (e) {
      AppLogger.d('cdnproxy', 'udp dns $host failed: $e');
    }
    return candidates;
  }

  /// 解析 host 并返回最优 IP；无法解析时返回 null（调用方直接用域名）。
  Future<String?> _pick(String host) async {
    if (_isIPv4(host)) return host;
    final cached = _cache[host];
    final now = DateTime.now();
    if (cached != null && now.difference(cached.at) < _cacheTtl) {
      return cached.ip;
    }

    final candidates = await _candidates(host);

    if (candidates.isEmpty) return null;
    final best = candidates.length == 1
        ? candidates.first
        : await _fastest(candidates) ?? candidates.first;
    _cache[host] = _Choice(best, now);
    AppLogger.i('cdnproxy', '$host -> $best (${candidates.length} candidates)');
    return best;
  }

  Future<List<String>> _dnsLookupAll(String host) async {
    final lists = await Future.wait(
      _dnsServers.map((server) => _queryOne(server, host)),
    );
    return lists.expand((e) => e).toSet().toList();
  }

  Future<List<String>> _queryOne(String server, String host) async {
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final id = Random().nextInt(0x10000);
      socket.send(buildDnsQueryA(id, host), InternetAddress(server), 53);
      final completer = Completer<Uint8List?>();
      sub = socket.listen((event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        final data = datagram.data;
        if (data.length < 12) return;
        if (((data[0] << 8) | data[1]) != id) return;
        completer.complete(data);
      });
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
  Future<String?> _fastest(Iterable<String> ips) async {
    final results = await Future.wait(
      ips.map((ip) async {
        final watch = Stopwatch()..start();
        Socket? socket;
        try {
          socket = await Socket.connect(ip, 443, timeout: _probeTimeout);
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
