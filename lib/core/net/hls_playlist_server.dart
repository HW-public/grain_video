import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../services/app_logger.dart';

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

  /// 预取并过滤播放列表；成功返回本地 URL 与真实总时长，失败返回 null
  /// （调用方回退到原始地址）。
  Future<PreparedHls?> prepare(
    String url,
    Map<String, String> headers,
  ) async {
    final cached = _cache[url];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
      return cached.prepared;
    }
    try {
      final base = Uri.parse(url);
      var playlistUrl = base;
      var text = await _fetch(playlistUrl, headers);
      if (text == null) return null;

      // 主播放列表：取第一个变体（本类源都是单档）。
      final variant = _firstVariant(text, playlistUrl);
      if (variant != null) {
        playlistUrl = variant;
        final media = await _fetch(variant, headers);
        if (media == null) return null;
        text = media;
      }

      final filtered = filterHlsPlaylist(text, playlistUrl);
      if (filtered == null || filtered == text) {
        // 没有广告可过滤（或过滤不可靠）：不启用本地列表，保持原行为。
        return null;
      }
      final local = await _serve(filtered);
      if (local == null) return null;
      final prepared = PreparedHls(local, playlistDuration(filtered));
      _cache[url] = _Cached(prepared, DateTime.now());
      AppLogger.i(
        'hlsfilter',
        'filtered ${playlistUrl.host}${playlistUrl.path} -> $local '
            '(${prepared.duration.inSeconds}s)',
      );
      return prepared;
    } on Object catch (e) {
      AppLogger.w('hlsfilter', 'prepare failed', e);
      return null;
    }
  }

  Future<String?> _fetch(Uri uri, Map<String, String> headers) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri).timeout(_fetchTimeout);
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(_fetchTimeout);
      if (response.statusCode != 200) {
        AppLogger.w('hlsfilter', 'fetch ${uri.host} -> ${response.statusCode}');
        return null;
      }
      final text = await utf8.decodeStream(response).timeout(_fetchTimeout);
      return text.trim().isEmpty ? null : text;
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
    if (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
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
        AppLogger.i('hlsfilter', 'serving on 127.0.0.1:${server.port}');
      } on Object catch (e) {
        AppLogger.w('hlsfilter', 'server start failed', e);
      }
    }();
    _starting = future;
    await future;
    return _server;
  }

  void _handle(HttpRequest request) {
    final path = request.uri.path;
    final id = path.split('/').firstWhere(
      (e) => e.isNotEmpty && e != 'playlist.m3u8',
      orElse: () => '',
    );
    // 兼容 /<id>.m3u8 与 /<id> 两种形式。
    final key = id.endsWith('.m3u8')
        ? id.substring(0, id.length - 5)
        : id;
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

  final PreparedHls prepared;
  final DateTime at;
}

/// 过滤后的播放列表：本地 URL + 真实总时长（EXTINF 之和）。
class PreparedHls {
  const PreparedHls(this.url, this.duration);

  final String url;
  final Duration duration;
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
/// 规则：统计所有分片 URL 的目录，占比 ≥90% 的目录视为正片；其余目录
/// 的分片（广告）连同其 `#EXT-X-DISCONTINUITY` / `METHOD=NONE` 一起丢弃。
/// 正片占比不足或过滤后分片太少时不处理，避免误伤多段拼接的片源。
String? filterHlsPlaylist(String text, Uri base) {
  final lines = text
      .replaceAll('\r', '')
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (lines.length < 3 || !lines.first.startsWith('#EXTM3U')) return null;
  if (text.contains('#EXT-X-STREAM-INF')) return null; // 主列表不在这里处理

  // 目录分布。
  final dirCount = <String, int>{};
  var total = 0;
  for (final line in lines) {
    if (line.startsWith('#')) continue;
    final uri = base.resolve(line);
    final dir = _dirOf(uri);
    dirCount[dir] = (dirCount[dir] ?? 0) + 1;
    total++;
  }
  if (total == 0 || dirCount.length <= 1) return null;
  final dominant = dirCount.entries.reduce(
    (a, b) => a.value >= b.value ? a : b,
  );
  if (dominant.value / total < 0.9) return null;

  final out = <String>[];
  final pending = <String>[];
  String? activeKey;
  String? emittedKey;
  var kept = 0;

  // 头部（首个 #EXTINF 之前的标签）直接保留，KEY/MAP 做绝对化。
  var index = 0;
  for (; index < lines.length; index++) {
    final line = lines[index];
    if (line.startsWith('#EXTINF')) break;
    if (line.startsWith('#EXT-X-KEY')) {
      activeKey = _resolveKey(line, base);
      continue;
    }
    if (line.startsWith('#EXT-X-DISCONTINUITY')) continue;
    out.add(line.startsWith('#EXT-X-MAP')
        ? _resolveMap(line, base)
        : line);
  }

  for (; index < lines.length; index++) {
    final line = lines[index];
    if (line.startsWith('#')) {
      if (line.startsWith('#EXT-X-ENDLIST')) continue;
      if (line.startsWith('#EXT-X-KEY')) {
        activeKey = _resolveKey(line, base);
        continue;
      }
      if (line.startsWith('#EXT-X-DISCONTINUITY')) continue;
      pending.add(line);
      continue;
    }
    // 分片行。
    final uri = base.resolve(line);
    final keep = _dirOf(uri) == dominant.key;
    if (keep) {
      if (activeKey != null && activeKey != emittedKey) {
        out.add(activeKey);
        emittedKey = activeKey;
      }
      for (final tag in pending) {
        out.add(tag.startsWith('#EXT-X-MAP')
            ? _resolveMap(tag, base)
            : tag);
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
