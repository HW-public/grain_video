import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';

void main() {
  group('parseAuthority', () {
    test('host:port', () {
      expect(parseAuthority('vod1.example.com:443'), (
        host: 'vod1.example.com',
        port: 443,
      ));
    });

    test('ipv6 bracket', () {
      expect(parseAuthority('[240e::1]:443'), (host: '240e::1', port: 443));
    });

    test('invalid forms', () {
      expect(parseAuthority('example.com'), isNull);
      expect(parseAuthority(':443'), isNull);
      expect(parseAuthority('example.com:abc'), isNull);
      expect(parseAuthority('[240e::1]443'), isNull);
    });
  });

  group('buildDnsQueryA', () {
    test('encodes id, header and labels', () {
      final bytes = buildDnsQueryA(0x1234, 'a.example.com');
      expect(bytes[0], 0x12);
      expect(bytes[1], 0x34);
      // RD 置位、单问题。
      expect(bytes[2], 0x01);
      expect(bytes[3], 0x00);
      expect((bytes[4] << 8) | bytes[5], 1);
      // qname: 1'a' 7'example' 3'com' 0
      expect(bytes.sublist(12, 27), [
        1, 0x61, //
        7, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65,
        3, 0x63, 0x6f, 0x6d, 0,
      ]);
      expect(bytes.sublist(27), [0x00, 0x01, 0x00, 0x01]);
    });
  });

  group('reportStall', () {
    test('忽略不支持的 scheme 与 IPv4 直连地址', () async {
      // 不应抛错，也不应触发任何探测。
      await CdnProxy.instance.reportStall(Uri.parse('rtmp://a/x.m3u8'));
      await CdnProxy.instance.reportStall(Uri.parse('http://1.2.3.4/x.m3u8'));
    });

    test('连续欠载不会抛错（阈值内与触发换节点后都安全）', () async {
      final url = Uri.parse('http://stall-test.invalid/x.m3u8');
      for (var i = 0; i < 5; i++) {
        await CdnProxy.instance.reportStall(url);
      }
    });
  });

  group('parseDnsAResponse', () {
    test('skips CNAME and returns A records', () {
      final b = BytesBuilder();
      // id, flags(QR|RD|RA), qd=1, an=2
      b.add(const [0x12, 0x34, 0x81, 0x80, 0x00, 0x01, 0x00, 0x02, 0, 0, 0, 0]);
      // question: 3www7example3com0, A, IN
      b.add(const [3, 0x77, 0x77, 0x77, 7]);
      b.add('example'.codeUnits);
      b.add(const [3]);
      b.add('com'.codeUnits);
      b.add(const [0, 0x00, 0x01, 0x00, 0x01]);
      // answer 1: CNAME -> 指针 + type 5
      b.add(const [0xc0, 0x0c, 0x00, 0x05, 0x00, 0x01, 0, 0, 0, 60]);
      b.add(const [0x00, 0x05, 3, 0x63, 0x64, 0x6e, 0x00]);
      // answer 2: A -> 1.2.3.4
      b.add(const [0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 60]);
      b.add(const [0x00, 0x04, 1, 2, 3, 4]);

      expect(parseDnsAResponse(b.toBytes()), ['1.2.3.4']);
    });

    test('truncated packet returns empty', () {
      expect(parseDnsAResponse(Uint8List.fromList([1, 2, 3])), isEmpty);
    });
  });
}
