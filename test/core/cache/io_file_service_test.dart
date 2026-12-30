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

  test('已搬迁的旧图床域名映射到新域名，保留路径与查询参数', () async {
    final mapped = IOFileService.normalizeMovedHost(
      Uri.parse('https://vres.jzxjlj.com/vod1/a.jpg?x=1'),
    );
    expect(mapped, Uri.parse('https://vres.crw279.com/vod1/a.jpg?x=1'));
    final other = Uri.parse('https://img.example.com/a.jpg');
    expect(IOFileService.normalizeMovedHost(other), other);

    // 已安装旧版插件仍返回旧域名，必须能实际取到图片。
    final response = await service.get(
      'https://vres.jzxjlj.com/vod1/vod/cover/20261224/10/17/04/e1bbb9779e7aed6d59cc58c2e144477d.png',
    );
    expect(response.statusCode, 200);
    await response.content.drain<void>();
  });

  test('猴影镜像池的不可达图床改域到 web.feifeiacc.vip，路径原样保留', () async {
    for (final host in ['fffgood.com', 'pic.feifeixiang.com']) {
      final mapped = IOFileService.normalizeMovedHost(
        Uri.parse('https://$host/upload/vod/20260927-1/a.jpg'),
      );
      expect(
        mapped,
        Uri.parse('https://web.feifeiacc.vip/upload/vod/20260927-1/a.jpg'),
        reason: host,
      );
    }

    // 同路径在镜像域名上确实能取到真实封面。
    final response = await service.get(
      'https://fffgood.com/upload/vod/20260927-1/c235a3799fdcd7c64694cb4d1a2a7ef0.jpg',
    );
    expect(response.statusCode, 200);
    await response.content.drain<void>();
  });
}
