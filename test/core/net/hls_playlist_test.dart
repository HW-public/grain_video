import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/net/hls_playlist_server.dart';

String _adPlaylist() {
  final b = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:3')
    ..writeln('#EXT-X-TARGETDURATION:5')
    ..writeln('#EXT-X-PLAYLIST-TYPE:VOD')
    ..writeln('#EXT-X-KEY:METHOD=AES-128,URI="/main/key.key"');
  for (var i = 0; i < 20; i++) {
    b
      ..writeln('#EXTINF:2,')
      ..writeln('/20260101/MAIN/hls/m$i.ts');
    if (i == 9) {
      b
        ..writeln('#EXT-X-DISCONTINUITY')
        ..writeln('#EXT-X-KEY:METHOD=NONE')
        ..writeln('#EXTINF:5,')
        ..writeln('/20260101/AD/hls/x.ts')
        ..writeln('#EXTINF:5,')
        ..writeln('/20260101/AD/hls/y.ts')
        ..writeln('#EXT-X-DISCONTINUITY')
        ..writeln('#EXT-X-KEY:METHOD=AES-128,URI="/main/key.key"');
    }
  }
  b.writeln('#EXT-X-ENDLIST');
  return b.toString();
}

void main() {
  final base = Uri.parse('https://example.com/main/index.m3u8');

  test('过滤广告段并改写为绝对地址', () {
    final out = filterHlsPlaylist(_adPlaylist(), base)!;
    expect(out, contains('https://example.com/20260101/MAIN/hls/m0.ts'));
    expect(out, contains('https://example.com/20260101/MAIN/hls/m19.ts'));
    expect(out, isNot(contains('AD/hls')));
    expect(out, isNot(contains('DISCONTINUITY')));
    expect(out, isNot(contains('METHOD=NONE')));
    expect(out, contains('URI="https://example.com/main/key.key"'));
    expect(out.trimRight().endsWith('#EXT-X-ENDLIST'), isTrue);
    expect(out, contains('#EXT-X-TARGETDURATION:5'));
    expect(out, contains('#EXT-X-PLAYLIST-TYPE:VOD'));
  });

  test('playlistDuration 为保留分段的 EXTINF 之和', () {
    final out = filterHlsPlaylist(_adPlaylist(), base)!;
    expect(playlistDuration(out).inSeconds, 40);
  });

  test('目录占比不足 90% 时不处理（避免误伤多段拼接）', () {
    const mixed = '''
#EXTM3U
#EXTINF:2,
/a/1.ts
#EXTINF:2,
/b/2.ts
#EXTINF:2,
/a/3.ts
#EXTINF:2,
/b/4.ts
''';
    expect(filterHlsPlaylist(mixed, base), isNull);
  });

  test('单一目录（无广告）不处理', () {
    const plain = '''
#EXTM3U
#EXTINF:2,
/a/1.ts
#EXTINF:2,
/a/2.ts
''';
    expect(filterHlsPlaylist(plain, base), isNull);
  });

  test('相对分片地址按播放列表基址解析', () {
    final b = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#EXTINF:2,');
    for (var i = 0; i < 5; i++) {
      b
        ..writeln('seg$i.ts')
        ..writeln('#EXTINF:2,');
    }
    b
      ..writeln('#EXT-X-DISCONTINUITY')
      ..writeln('#EXTINF:2,')
      ..writeln('http://other.example/ad.ts')
      ..writeln('#EXT-X-DISCONTINUITY')
      ..writeln('#EXTINF:2,');
    for (var i = 5; i < 9; i++) {
      b
        ..writeln('seg$i.ts')
        ..writeln('#EXTINF:2,');
    }
    final out = filterHlsPlaylist(b.toString(), base)!;
    expect(out, contains('https://example.com/main/seg0.ts'));
    expect(out, contains('https://example.com/main/seg8.ts'));
    expect(out, isNot(contains('ad.ts')));
  });

  test('无断点的多目录片源不处理（避免误删正片后半段）', () {
    final b = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#EXTINF:2,');
    for (var i = 0; i < 19; i++) {
      b
        ..writeln('/20260101/MAIN/hls/m$i.ts')
        ..writeln('#EXTINF:2,');
    }
    b.writeln('/20260101/PART2/hls/end.ts');
    expect(filterHlsPlaylist(b.toString(), base), isNull);
  });

  test('absolutizeHlsPlaylist 改写相对分片与 URI 属性，保留绝对地址', () {
    const text = '''
#EXTM3U
#EXT-X-KEY:METHOD=AES-128,URI="key.key"
#EXTINF:5,
seg0.ts
#EXTINF:5,
https://other.example/abs.ts
#EXT-X-MAP:URI="/init.mp4"
#EXT-X-ENDLIST
''';
    final out = absolutizeHlsPlaylist(
      text,
      Uri.parse('https://cdn.example.com/vod/a/index.m3u8'),
    );
    expect(out, contains('https://cdn.example.com/vod/a/seg0.ts'));
    expect(out, contains('https://other.example/abs.ts'));
    expect(out, contains('URI="https://cdn.example.com/vod/a/key.key"'));
    expect(out, contains('URI="https://cdn.example.com/init.mp4"'));
    expect(out, contains('#EXT-X-ENDLIST'));
  });

  test('无广告的可点播列表也镜像到本地，时长取 EXTINF 之和', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <String>[];
    upstream.listen((req) {
      requests.add(req.uri.path);
      req.response.headers.contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
      );
      req.response.write('''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:5
#EXT-X-PLAYLIST-TYPE:VOD
#EXTINF:5,
seg0.ts
#EXTINF:5,
seg1.ts
#EXT-X-ENDLIST
''');
      unawaited(req.response.close());
    });
    final client = HttpClient();
    try {
      final url = 'http://127.0.0.1:${upstream.port}/hls/index.m3u8';
      final prepared = await HlsPlaylistServer.instance.prepare(
        url,
        const {},
        viaProxy: false,
      );
      expect(prepared, isNotNull);
      expect(prepared!.filtered, isFalse);
      expect(prepared.duration.inSeconds, 10);
      expect(prepared.url, startsWith('http://127.0.0.1:'));

      // 本地主列表指向本地媒体列表；媒体列表里的相对分片已绝对化到源站。
      final master = await _getText(client, prepared.url);
      final mediaLine = master
          .split('\n')
          .map((e) => e.trim())
          .firstWhere((e) => e.isNotEmpty && !e.startsWith('#'));
      final localUri = Uri.parse(prepared.url).resolve(mediaLine);
      final media = await _getText(client, localUri.toString());
      expect(media, contains('http://127.0.0.1:${upstream.port}/hls/seg0.ts'));
      expect(media, contains('http://127.0.0.1:${upstream.port}/hls/seg1.ts'));
      // 源站只被拉了一次（镜像缓存命中后不再重复）。
      expect(requests, ['/hls/index.m3u8']);
      expect(HlsPlaylistServer.instance.peek(url)?.url, prepared.url);
    } finally {
      client.close(force: true);
      await upstream.close(force: true);
    }
  });
}

Future<String> _getText(HttpClient client, String url) async {
  final response = await (await client.getUrl(Uri.parse(url))).close();
  return utf8.decodeStream(response);
}
