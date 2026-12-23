import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 预取 HLS 播放列表、过滤广告断点段，再由本地 HTTP 提供给 mpv。
///
/// 背景（2026-12-04 真机）：部分片源会把广告以 `#EXT-X-DISCONTINUITY`
/// 插进 m3u8，广告段的时间戳从 0 开始。FFmpeg 的 HLS demuxer 不实现该
/// 标签（Trac #5419），会把时间轴重置，mpv 表现为「播放到广告点突然
/// 从头开始」。播放器侧无法修复，只能在播放列表层面把广告段摘掉：
/// 广告段都在另一个目录（如 `/20261119/ODbur2pn/`），正片占绝对多数，
/// 按「目录多数派」过滤即可，同时把相对 URL 改写成绝对 URL。
///
/// 只处理 https 原始流、且用户没有自配代理的场景（见调用方）。
class HlsPlaylistServer {
  HlsPlaylistServer._internal();

  static final HlsPlaylistServer instance = HlsPlaylistServer._internal();

  static const _fetchTimeout = Duration(seconds: 10);
  static const _maxEntries = 32;

  HttpServer? _server;
  Future<void>? _starting;
  int _seq = 0;
  final Map<String, _Entry> _entries = {};
  final Map<String, _Cached> _cache = {};
  final Map<String, Future<PreparedHls?>> _inflight = {};

  /// 命中过（含「无需处理」的负缓存）：正缓存 5 分钟，
  /// 负缓存 1 分钟，避免没有广告的源每次打开都重复拉。
  _Cached? _freshEntry(String url) {
    final cached = _cache[url];
    if (cached == null) return null;
    final ttl = cached.prepared == null
        ? const Duration(minutes: 1)
        : const Duration(minutes: 5);
    if (DateTime.now().difference(cached.at) >= ttl) return null;
    return cached;
  }

  /// 同步查缓存（不发起网络请求），供起播关键路径零等待命中。
  PreparedHls? peek(String url) => _freshEntry(url)?.prepared;

  /// 预取并过滤/镜像播放列表；成功返回本地 URL 与真实总时长，失败返回 null
  /// （调用方回退到原始地址）。
  ///
  /// 同一 URL 的并发调用共享一次请求（预载与 `_open` 竞争时不重复拉取）。
  /// [viaProxy] 为 false 时（扩展声明 `resolve = "none"`，该源对中间人敏感）
  /// 预取也直连，不经过本地 CDN 代理。
  Future<PreparedHls?> prepare(
    String url,
    Map<String, String> headers, {
    bool viaProxy = true,
  }) {
    final cachedEntry = _freshEntry(url);
    if (cachedEntry != null) return Future.value(cachedEntry.prepared);
    final existing = _inflight[url];
    if (existing != null) return existing;
    final future = _prepareImpl(url, headers, viaProxy: viaProxy).whenComplete(
      () {
        _inflight.remove(url);
      },
    );
    _inflight[url] = future;
    return future;
  }

  Future<PreparedHls?> _prepareImpl(
    String url,
    Map<String, String> headers, {
    bool viaProxy = true,
  }) async {
    try {
      final base = Uri.parse(url);
      var playlistUrl = base;
      final first = await _fetch(playlistUrl, headers, viaProxy: viaProxy);
      if (first == null) return null;
      var text = first.text;
      playlistUrl = first.finalUrl;

      // 主播放列表：取第一个变体（本类源都是单档）。
      final variant = _firstVariant(text, playlistUrl);
      if (variant != null) {
        final media = await _fetch(variant, headers, viaProxy: viaProxy);
        if (media == null) return null;
        text = media.text;
        playlistUrl = media.finalUrl;
      }

      // 直播列表（无 ENDLIST 且非 VOD）镜像后会冻结：不处理，回退原始地址。
      if (!text.contains('#EXT-X-ENDLIST') &&
          !text.contains('#EXT-X-PLAYLIST-TYPE:VOD')) {
        _cache[url] = _Cached(null, DateTime.now());
        return null;
      }

      final filtered = filterHlsPlaylist(text, playlistUrl);
      final isFiltered = filtered != null && filtered != text;
      // 无广告也镜像：mpv 直接读本地列表，省掉它两次远端拉取（含 302 与
      // 两次 TLS 握手，高 RTT 链路上是起播最大头）。必须把相对分片地址
      // 改写为绝对地址，否则会相对 127.0.0.1 解析。
      final served = isFiltered
          ? filtered
          : absolutizeHlsPlaylist(text, playlistUrl);
      final local = await _serve(served);
      if (local == null) return null;
      final prepared = PreparedHls(
        local,
        playlistDuration(served),
        filtered: isFiltered,
      );
      _cache[url] = _Cached(prepared, DateTime.now());
      AppLogger.i(
        LogTag.hlsFilter,
        '${isFiltered ? 'filtered' : 'mirrored'} '
        '${playlistUrl.host}${playlistUrl.path} -> $local '
        '(${prepared.duration.inSeconds}s)',
      );
      return prepared;
    } on Object catch (e) {
      AppLogger.w(LogTag.hlsFilter, 'prepare failed', e);
      return null;
    }
  }

  Future<_FetchedPlaylist?> _fetch(
    Uri uri,
    Map<String, String> headers, {
    bool viaProxy = true,
  }) async {
    // 部分源的系统 DNS 解析极不稳定（真机实测 ppqrrs.com 5 次里只成功
    // 1 次，失败时 6s 都解析不出 IP）：https 优先走本地 CDN 代理
    // （自带 114/百度 DNS 兜底 + 节点优选），失败再回退直连。
    // 代理只支持 CONNECT（https），http 直接连；主机本身就是 IP 时没有
    // 解析/优选可做，走代理只会多一次本地转发与失败回退等待，直接连。
    final isIp = InternetAddress.tryParse(uri.host) != null;
    final proxyUrl = viaProxy && !isIp && uri.scheme == 'https'
        ? await CdnProxy.instance.ensureStarted()
        : null;
    if (proxyUrl != null) {
      final viaProxy = await _fetchOnce(uri, headers, proxyUrl);
      if (viaProxy != null) return viaProxy;
    }
    return _fetchOnce(uri, headers, null);
  }

  Future<_FetchedPlaylist?> _fetchOnce(
    Uri uri,
    Map<String, String> headers,
    String? proxyUrl,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    if (proxyUrl != null) {
      final proxy = Uri.parse(proxyUrl);
      client.findProxy = (_) => 'PROXY ${proxy.host}:${proxy.port}';
    }
    try {
      final request = await client.getUrl(uri).timeout(_fetchTimeout);
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(_fetchTimeout);
      if (response.statusCode != 200) {
        AppLogger.w(
          LogTag.hlsFilter,
          'fetch ${uri.host} -> ${response.statusCode}'
          '${proxyUrl == null ? '' : ' (proxy)'}',
        );
        await response.drain<void>().timeout(_fetchTimeout).catchError((_) {});
        return null;
      }
      // 跟随 302 后的最终地址作为相对分片的解析基址。
      var finalUrl = uri;
      for (final r in response.redirects) {
        finalUrl = finalUrl.resolveUri(r.location);
      }
      final text = await utf8.decodeStream(response).timeout(_fetchTimeout);
      if (text.trim().isEmpty) return null;
      return _FetchedPlaylist(text, finalUrl);
    } on Object catch (e) {
      AppLogger.d(
        LogTag.hlsFilter,
        'fetch ${uri.host} failed${proxyUrl == null ? '' : ' (proxy)'}: $e',
      );
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _serve(String content) async {
    final server = await _ensureServer();
    if (server == null) return null;
    // 必须再包一层主播放列表：mpv 只凭 `#EXT-X-STREAM-INF` 判定 HLS，
    // 直接给媒体列表会被它当成普通播放列表逐条播放（每个分片都打不开）。
    final mediaId = '${_seq++}m';
    final masterId = mediaId.substring(0, mediaId.length - 1);
    final now = DateTime.now();
    _entries[mediaId] = _Entry(content, now);
    _entries[masterId] = _Entry(
      '#EXTM3U\n'
      '#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1000000\n'
      '/$mediaId.m3u8\n',
      now,
    );
    final id = masterId;
    _entries.removeWhere(
      (_, e) => now.difference(e.createdAt) > const Duration(hours: 2),
    );
    // 每个播放列表占 master+media 两条：按对淘汰，避免只删掉媒体列表、
    // 主列表还在，导致命中缓存的本地 URL 变成 404。
    while (_entries.length > _maxEntries) {
      final oldest = _entries.keys.first;
      final base = oldest.endsWith('m')
          ? oldest.substring(0, oldest.length - 1)
          : oldest;
      _entries
        ..remove(oldest)
        ..remove(base)
        ..remove('${base}m');
    }
    return 'http://127.0.0.1:${server.port}/$id.m3u8';
  }

  Future<HttpServer?> _ensureServer() async {
    if (_server != null) return _server;
    if (_starting != null) {
      await _starting;
      return _server;
    }
    final future = () async {
      try {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        _server = server;
        server.listen(_handle);
        AppLogger.i(LogTag.hlsFilter, 'serving on 127.0.0.1:${server.port}');
      } on Object catch (e) {
        AppLogger.w(LogTag.hlsFilter, 'server start failed', e);
      }
    }();
    _starting = future;
    await future;
    // 启动失败：清掉缓存的 Future，下次打开还能重试。
    if (_server == null) _starting = null;
    return _server;
  }

  void _handle(HttpRequest request) {
    final path = request.uri.path;
    final id = path
        .split('/')
        .firstWhere(
          (e) => e.isNotEmpty && e != 'playlist.m3u8',
          orElse: () => '',
        );
    // 兼容 /<id>.m3u8 与 /<id> 两种形式。
    final key = id.endsWith('.m3u8') ? id.substring(0, id.length - 5) : id;
    final entry = _entries[key];
    if (entry == null) {
      request.response.statusCode = HttpStatus.notFound;
      unawaited(request.response.close());
      return;
    }
    request.response.headers.contentType = ContentType(
      'application',
      'vnd.apple.mpegurl',
      charset: 'utf-8',
    );
    request.response.write(entry.content);
    unawaited(request.response.close());
  }
}

class _Entry {
  const _Entry(this.content, this.createdAt);

  final String content;
  final DateTime createdAt;
}

class _Cached {
  const _Cached(this.prepared, this.at);

  /// null 表示「已检查、无需本地列表」（负缓存）。
  final PreparedHls? prepared;
  final DateTime at;
}

/// 过滤/镜像后的播放列表：本地 URL + 真实总时长（EXTINF 之和）。
class PreparedHls {
  const PreparedHls(this.url, this.duration, {this.filtered = false});

  final String url;
  final Duration duration;

  /// 是否做过广告段过滤（时间轴被改过：seek 需重开流；纯镜像列表与原始
  /// 播放列表时间轴一致，走普通 mpv seek）。
  final bool filtered;
}

class _FetchedPlaylist {
  const _FetchedPlaylist(this.text, this.finalUrl);

  final String text;

  /// 跟随 302 后的最终地址（相对分片 URL 的解析基址）。
  final Uri finalUrl;
}

/// 把播放列表里的相对 URL 全部改写为绝对地址（分片、KEY/MAP/MEDIA 等
/// `URI="..."` 属性），本地列表服务不翻转相对路径，否则 mpv 会相对
/// 127.0.0.1 解析而全部 404。
String absolutizeHlsPlaylist(String text, Uri base) {
  final out = <String>[];
  for (final raw in text.replaceAll('\r', '').split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (!line.startsWith('#')) {
      out.add(base.resolve(line).toString());
    } else if (line.contains('URI="')) {
      out.add(_resolveUriAttribute(line, base));
    } else {
      out.add(line);
    }
  }
  return '${out.join('\n')}\n';
}

String _resolveUriAttribute(String line, Uri base) {
  final match = RegExp(r'URI="([^"]*)"').firstMatch(line);
  if (match == null) return line;
  final abs = base.resolve(match.group(1)!).toString();
  return line.replaceFirst(match.group(0)!, 'URI="$abs"');
}

/// 播放列表总时长（所有 EXTINF 之和）；解析失败返回 0。
Duration playlistDuration(String text) {
  var milliseconds = 0.0;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (!line.startsWith('#EXTINF:')) continue;
    final value = double.tryParse(line.substring(8).split(',').first.trim());
    if (value != null && value > 0) milliseconds += value * 1000;
  }
  return Duration(milliseconds: milliseconds.round());
}

/// 主播放列表里取第一个变体的绝对地址；不是主列表返回 null。
Uri? _firstVariant(String text, Uri base) {
  if (!text.contains('#EXT-X-STREAM-INF')) return null;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    return base.resolve(line);
  }
  return null;
}

/// 过滤广告段并改写为绝对 URL；不可靠时返回 null（调用方不做处理）。
///
/// 规则（宁可不处理，不误伤正片）：
/// 1. 按 `#EXT-X-DISCONTINUITY` 把列表切成块；**没有断点**的列表一律不动
///    （多段拼接的正片常见多个目录，不能按目录全局删）；
/// 2. 只有「块长度 ≤30 段、整块都在非主目录、且不是首块」的短块才判定
///    为广告块（广告插播的典型形态）；
/// 3. 正片（主目录）占比必须 ≥90%，否则不处理；
/// 4. 相对地址（分片、AES key、EXT-X-MAP）全部改写为绝对地址。
String? filterHlsPlaylist(String text, Uri base) {
  final lines = text
      .replaceAll('\r', '')
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (lines.length < 3 || !lines.first.startsWith('#EXTM3U')) return null;
  if (text.contains('#EXT-X-STREAM-INF')) return null; // 主列表不在这里处理

  // 第一遍：按断点切块，统计每块的分片目录。
  final blockDirs = <int, List<String>>{};
  var block = 0;
  var total = 0;
  var hasDiscontinuity = false;
  for (final line in lines) {
    if (line.startsWith('#EXT-X-DISCONTINUITY')) {
      block++;
      hasDiscontinuity = true;
      continue;
    }
    if (line.startsWith('#')) continue;
    blockDirs.putIfAbsent(block, () => []).add(_dirOf(base.resolve(line)));
    total++;
  }
  if (!hasDiscontinuity || total == 0) return null;

  final dirCount = <String, int>{};
  for (final dirs in blockDirs.values) {
    for (final dir in dirs) {
      dirCount[dir] = (dirCount[dir] ?? 0) + 1;
    }
  }
  final dominant = dirCount.entries.reduce(
    (a, b) => a.value >= b.value ? a : b,
  );
  if (dominant.value / total < 0.9) return null;

  // 短且整块不在主目录的块（首块除外）判定为广告块。
  const maxAdBlockSegments = 30;
  final adBlocks = <int>{};
  for (final entry in blockDirs.entries) {
    if (entry.key == 0 || entry.value.length > maxAdBlockSegments) continue;
    if (entry.value.every((dir) => dir != dominant.key)) {
      adBlocks.add(entry.key);
    }
  }
  if (adBlocks.isEmpty) return null;

  final out = <String>[];
  final pending = <String>[];
  String? activeKey;
  String? emittedKey;
  var kept = 0;
  var currentBlock = 0;

  // 头部（首个 #EXTINF 之前的标签）直接保留，KEY/MAP 做绝对化。
  var index = 0;
  for (; index < lines.length; index++) {
    final line = lines[index];
    if (line.startsWith('#EXTINF')) break;
    if (line.startsWith('#EXT-X-KEY')) {
      activeKey = _resolveKey(line, base);
      continue;
    }
    if (line.startsWith('#EXT-X-DISCONTINUITY')) {
      currentBlock++;
      continue;
    }
    out.add(line.startsWith('#EXT-X-MAP') ? _resolveMap(line, base) : line);
  }

  for (; index < lines.length; index++) {
    final line = lines[index];
    if (line.startsWith('#')) {
      if (line.startsWith('#EXT-X-ENDLIST')) continue;
      if (line.startsWith('#EXT-X-KEY')) {
        activeKey = _resolveKey(line, base);
        continue;
      }
      if (line.startsWith('#EXT-X-DISCONTINUITY')) {
        currentBlock++;
        continue;
      }
      pending.add(line);
      continue;
    }
    // 分片行。
    final uri = base.resolve(line);
    if (!adBlocks.contains(currentBlock)) {
      if (activeKey != null && activeKey != emittedKey) {
        out.add(activeKey);
        emittedKey = activeKey;
      }
      for (final tag in pending) {
        out.add(tag.startsWith('#EXT-X-MAP') ? _resolveMap(tag, base) : tag);
      }
      out.add(uri.toString());
      kept++;
    }
    pending.clear();
  }

  // 过滤后至少保留原片段的 50%，否则视为判断不可靠。
  if (kept < total / 2) return null;
  out.add('#EXT-X-ENDLIST');
  return '${out.join('\n')}\n';
}

String _dirOf(Uri uri) {
  final path = uri.path;
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(0, slash + 1);
}

String? _resolveKey(String line, Uri base) {
  if (line.contains('METHOD=NONE')) return null;
  final match = RegExp(r'URI="([^"]*)"').firstMatch(line);
  if (match == null) return line;
  final abs = base.resolve(match.group(1)!).toString();
  return line.replaceFirst(match.group(0)!, 'URI="$abs"');
}

String _resolveMap(String line, Uri base) {
  final match = RegExp(r'URI="([^"]*)"').firstMatch(line);
  if (match == null) return line;
  final abs = base.resolve(match.group(1)!).toString();
  return line.replaceFirst(match.group(0)!, 'URI="$abs"');
}
