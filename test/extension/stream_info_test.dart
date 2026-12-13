import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/extension/models.dart';

void main() {
  group('StreamInfo.parse', () {
    test('老格式（只有 url）默认 trusted', () {
      final s = StreamInfo.parse('{"url":"https://a/b.m3u8"}');
      expect(s, isNotNull);
      expect(s!.url, 'https://a/b.m3u8');
      expect(s.headers, isEmpty);
      expect(s.resolve, StreamResolve.trusted);
      expect(s.hosts, isEmpty);
      expect(s.declaredHosts, isEmpty);
    });

    test('headers 照常解析', () {
      final s = StreamInfo.parse(
        '{"url":"https://a/b.m3u8","headers":{"Referer":"https://a/"}}',
      );
      expect(s!.headers['Referer'], 'https://a/');
      expect(s.resolve, StreamResolve.trusted);
    });

    test('network.resolve 三种取值', () {
      for (final (raw, expected) in [
        ('"trusted"', StreamResolve.trusted),
        ('"system"', StreamResolve.system),
        ('"none"', StreamResolve.none),
      ]) {
        final s = StreamInfo.parse(
          '{"url":"https://a/b.m3u8","network":{"resolve":$raw}}',
        );
        expect(s!.resolve, expected, reason: raw);
      }
    });

    test('无法识别的 resolve 回落 trusted 且不报错', () {
      final s = StreamInfo.parse(
        '{"url":"https://a/b.m3u8","network":{"resolve":"weird"}}',
      );
      expect(s!.resolve, StreamResolve.trusted);
    });

    test('network 类型不符时忽略', () {
      final s = StreamInfo.parse('{"url":"https://a/b.m3u8","network":"x"}');
      expect(s!.resolve, StreamResolve.trusted);
      expect(s.hosts, isEmpty);
    });

    test('hosts 解析并可按播放域名取用', () {
      final s = StreamInfo.parse(
        '{"url":"https://svip.example.com/x/index.m3u8",'
        '"network":{"resolve":"trusted","hosts":{'
        '"svip.example.com":["1.2.3.4","5.6.7.8"],'
        '"other.com":["9.9.9.9"]}}}',
      );
      expect(s!.hosts['svip.example.com'], ['1.2.3.4', '5.6.7.8']);
      expect(s.declaredHosts, ['1.2.3.4', '5.6.7.8']);
      expect(s.hosts['other.com'], ['9.9.9.9']);
    });

    test('hosts 里的非法值被跳过（非字符串/空串/非数组）', () {
      final s = StreamInfo.parse(
        '{"url":"https://a.com/b.m3u8",'
        '"network":{"hosts":{'
        '"a.com":["1.1.1.1",123,""],'
        '"b.com":"notalist"}}}',
      );
      expect(s!.hosts['a.com'], ['1.1.1.1']);
      expect(s.hosts.containsKey('b.com'), isFalse);
    });

    test('url 缺失/为空返回 null', () {
      expect(StreamInfo.parse('{}'), isNull);
      expect(StreamInfo.parse('{"url":""}'), isNull);
      expect(StreamInfo.parse('not json'), isNull);
    });

    test('hasNetwork 只在插件显式返回 network 对象时为真', () {
      expect(
        StreamInfo.parse('{"url":"https://a/b.m3u8"}')!.hasNetwork,
        isFalse,
      );
      expect(
        StreamInfo.parse(
          '{"url":"https://a/b.m3u8","network":{"resolve":"trusted"}}',
        )!.hasNetwork,
        isTrue,
      );
      // 类型不符等同没声明。
      expect(
        StreamInfo.parse(
          '{"url":"https://a/b.m3u8","network":"x"}',
        )!.hasNetwork,
        isFalse,
      );
    });
  });
}
