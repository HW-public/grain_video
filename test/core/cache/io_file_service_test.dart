import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/cache/io_file_service.dart';

void main() {
  final service = IOFileService();

  test('未知域名的失败不改变错误类型（其它扩展不受影响）', () async {
    // 不在运行期失败名单里、也没有多源解析结果的域名：失败应原样抛出
    // 连接错误，而不是被包装/吞掉。
    await expectLater(
      service.get('https://example.invalid/a.png'),
      throwsA(isA<SocketException>()),
    );
  });

  test('本地端口无服务时按连接错误失败', () async {
    await expectLater(
      service.get('http://127.0.0.1:1/x.png'),
      throwsA(anything),
    );
  });
}
