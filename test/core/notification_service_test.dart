import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/notification_service.dart';

void main() {
  test('下载通知参数编码后可在播放页完整还原', () {
    final params = {
      'ep': r'C:\Download dir\第 1 集.ts',
      'src': 'vdm8.com',
      'title': '测试 & 番剧',
      'bangumi': 'https://example.com/detail?id=1&x=2',
      'cover': 'https://example.com/a b.jpg',
    };
    final payload = Uri(queryParameters: params).query;
    final location = NotificationService.locationForPayload(payload);

    expect(location, startsWith('${AppRoutes.player}?'));
    final query = Uri.parse(location).queryParameters;
    expect(query, params);
  });

  test('无参数通知不生成跳转地址', () {
    expect(NotificationService.locationForPayload(''), isEmpty);
  });
}
