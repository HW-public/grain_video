import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/player/providers/network_routing.dart';
import 'package:grain_video/extension/models.dart';

StreamInfo _stream({
  required String url,
  StreamResolve resolve = StreamResolve.trusted,
  Map<String, List<String>> hosts = const {},
}) => StreamInfo(url: url, resolve: resolve, hosts: hosts);

void main() {
  group('networkActionFor', () {
    test('老插件（无 network）走 trusted 优选', () {
      final s = _stream(url: 'https://a.com/x.m3u8');
      expect(networkActionFor(s, refreshCdn: true), NetworkAction.prefer);
    });

    test('seek 重开（refreshCdn=false）不重新优选', () {
      final s = _stream(url: 'https://a.com/x.m3u8');
      expect(networkActionFor(s, refreshCdn: false), NetworkAction.direct);
    });

    test('resolve=system 跳过优选，按系统 DNS', () {
      final s = _stream(
        url: 'https://a.com/x.m3u8',
        resolve: StreamResolve.system,
      );
      expect(networkActionFor(s, refreshCdn: true), NetworkAction.systemDns);
      // 即使不刷新优选，系统的语义也一样。
      expect(networkActionFor(s, refreshCdn: false), NetworkAction.systemDns);
    });

    test('resolve=none 全直连', () {
      final s = _stream(
        url: 'https://a.com/x.m3u8',
        resolve: StreamResolve.none,
      );
      expect(networkActionFor(s, refreshCdn: true), NetworkAction.direct);
      expect(networkActionFor(s, refreshCdn: false), NetworkAction.direct);
    });

    test('hosts 命中播放域名时优先采用声明 IP', () {
      final s = _stream(
        url: 'https://svip.a.com/x.m3u8',
        resolve: StreamResolve.system,
        hosts: {
          'svip.a.com': ['1.2.3.4'],
        },
      );
      expect(
        networkActionFor(s, refreshCdn: true),
        NetworkAction.adoptDeclared,
      );
    });

    test('hosts 声明的不是播放域名（未命中）时忽略', () {
      final s = _stream(
        url: 'https://svip.a.com/x.m3u8',
        hosts: {
          'other.com': ['1.2.3.4'],
        },
      );
      expect(networkActionFor(s, refreshCdn: true), NetworkAction.prefer);
    });

    test('none 优先于 hosts：没有代理通道，声明 IP 无从生效', () {
      final s = _stream(
        url: 'https://svip.a.com/x.m3u8',
        resolve: StreamResolve.none,
        hosts: {
          'svip.a.com': ['1.2.3.4'],
        },
      );
      expect(networkActionFor(s, refreshCdn: true), NetworkAction.direct);
    });
  });
}
