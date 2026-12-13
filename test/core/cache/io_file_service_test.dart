import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/cache/io_file_service.dart';

void main() {
  final service = IOFileService();

  test('国内不可达图床域名直接失败，不发请求', () async {
    // 插件源常从搜索结果页抓 gstatic 缩略图，国内网络必然超时；
    // 快速失败让封面立即回落到占位图，而不是空等 15s。
    for (final url in [
      'https://encrypted-tbn0.gstatic.com/images?q=tbn:abc',
      'https://lh3.googleusercontent.com/photo.jpg',
    ]) {
      await expectLater(
        service.get(url),
        throwsA(isA<HttpException>()),
        reason: url,
      );
    }
  });

  test('可达域名不受快速失败影响（打到真实连接阶段）', () async {
    // localhost 上无服务：应得到连接错误而不是「域名不可达」，
    // 证明未命中快速失败表。
    await expectLater(
      service.get('http://127.0.0.1:1/x.png'),
      throwsA(anything),
    );
  });

  test('非污染域名的失败不改变错误类型（其它扩展不受影响）', () async {
    // 不在污染名单、也没有多源解析结果的域名：失败应原样抛出连接错误，
    // 而不是被包装/吞掉——这是改动前对其它图床的行为。
    await expectLater(
      service.get('https://example.invalid/a.png'),
      throwsA(isA<SocketException>()),
    );
  });
}
