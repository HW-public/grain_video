import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';
import 'package:grain_video/core/net/cdn_routing_policy.dart';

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

  group('confirmByAgreement', () {
    test('只保留多源一致的真实地址，孤立假地址被丢弃', () {
      // 实测场景：系统 DNS/阿里返回 Facebook 网段（污染），DoH 与 114
      // 返回 216.180.x（真实）。只有一个来源给出的地址不可信。
      final trusted = confirmByAgreement([
        {'31.13.95.38'}, // 系统 DNS（污染）
        {'31.13.95.169'}, // 阿里 DoH（同样污染）
        {'216.180.234.222', '216.180.232.206'}, // 114 UDP
        {'216.180.234.222', '216.180.238.11'}, // doh.pub
      ], 2);
      expect(trusted, {'216.180.234.222'});
    });

    test('同一来源内部重复不增加票数', () {
      final trusted = confirmByAgreement([
        {'1.1.1.1'},
        {'1.1.1.1'},
      ], 2);
      expect(trusted, {'1.1.1.1'});
    });

    test('低于阈值全部丢弃（疑似污染时宁可直接直连）', () {
      expect(
        confirmByAgreement([
          {'9.9.9.9'},
          {'8.8.8.8'},
        ], 2),
        isEmpty,
      );
    });

    test('所有来源一致时全部保留', () {
      final all = {'1.2.3.4', '5.6.7.8'};
      expect(confirmByAgreement([all, all, all], 2), {'1.2.3.4', '5.6.7.8'});
    });
  });

  group('isPoisonedSubnet', () {
    test('识别 DNS 投毒常见落地网段', () {
      for (final ip in [
        '31.13.95.38', // Facebook
        '157.240.1.9', // Facebook
        '69.63.180.173', // Facebook
        '173.252.12.5', // Facebook
        '66.220.1.1', // Facebook
        '108.160.166.61', // Dropbox
        '0.0.0.0', // 黑洞
      ]) {
        expect(isPoisonedSubnet(ip), isTrue, reason: ip);
      }
    });

    test('真实图床/CDN 网段不误伤', () {
      for (final ip in [
        '172.247.250.182',
        '23.225.140.69',
        '162.209.128.126',
        '216.180.234.222',
        '173.244.209.150',
      ]) {
        expect(isPoisonedSubnet(ip), isFalse, reason: ip);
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

  group('CdnRoutingPolicy', () {
    test('system DNS 只按 host:port 开关，不清其他域名', () {
      final p = CdnRoutingPolicy();
      final now = DateTime(2026, 1, 1);
      p.setSystemDns('a.com:443', enabled: true);
      p.setSystemDns('b.com:443', enabled: true);
      expect(p.isSystemDns('a.com:443'), isTrue);
      expect(p.isSystemDns('b.com:443'), isTrue);
      p.setSystemDns('a.com:443', enabled: false);
      expect(p.isSystemDns('a.com:443'), isFalse);
      expect(p.isSystemDns('b.com:443'), isTrue);
      expect(p.cachedIp('b.com:443', now), isNull);
    });

    test('stall 达到阈值后清缓存并标记劣化节点', () {
      final p = CdnRoutingPolicy();
      final now = DateTime(2026, 1, 1);
      p.cacheChoice('h:443', '1.2.3.4', now);
      expect(p.noteStall('h:443', now).reselect, isFalse);
      expect(p.noteStall('h:443', now).reselect, isFalse);
      final third = p.noteStall('h:443', now);
      expect(third.reselect, isTrue);
      expect(third.bad, '1.2.3.4');
      expect(p.cachedIp('h:443', now), isNull);
      expect(p.avoidIp('h:443'), '1.2.3.4');
      // 冷却期内继续上报不触发再次换节点。
      expect(p.noteStall('h:443', now).reselect, isFalse);
    });

    test('失败记录在窗口后自然过期', () {
      final p = CdnRoutingPolicy();
      final now = DateTime(2026, 1, 1);
      p.noteFailure('h', now);
      expect(p.isFastFailing('h', now), isFalse);
      p.noteFailure('h', now);
      expect(p.isFastFailing('h', now), isTrue);
      expect(
        p.isFastFailing('h', now.add(const Duration(seconds: 31))),
        isFalse,
      );
    });
  });
}
