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
    b
      ..writeln('/20260101/PART2/hls/end.ts');
    expect(filterHlsPlaylist(b.toString(), base), isNull);
  });
}
