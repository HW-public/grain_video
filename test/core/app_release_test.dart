import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/update/app_release.dart';

void main() {
  const apks = {
    'grainVideo-1.2.0-android-armeabi-v7a.apk': 'u/v7a',
    'grainVideo-1.2.0-android-arm64-v8a.apk': 'u/arm64',
    'grainVideo-1.2.0-android-x86_64.apk': 'u/x64',
    'grainVideo-1.2.0-android-universal.apk': 'u/all',
  };

  group('AppRelease.pickApkAsset（split-per-abi 资产选择）', () {
    test('按设备 ABI 精确匹配', () {
      expect(AppRelease.pickApkAsset(apks, abiTag: 'x86_64'), 'u/x64');
      expect(AppRelease.pickApkAsset(apks, abiTag: 'arm64-v8a'), 'u/arm64');
      expect(AppRelease.pickApkAsset(apks, abiTag: 'armeabi-v7a'), 'u/v7a');
    });

    test('ABI 无匹配（如 x86 模拟器）：arm64 兜底', () {
      expect(AppRelease.pickApkAsset(apks, abiTag: 'x86'), 'u/arm64');
    });

    test('无 arm64 时优先 universal 包', () {
      expect(
        AppRelease.pickApkAsset({
          'grainVideo-1.2.0-android-x86_64.apk': 'u/x64',
          'grainVideo-1.2.0-android-universal.apk': 'u/all',
        }, abiTag: 'x86'),
        'u/all',
      );
    });

    test('单 universal 包：任意返回', () {
      expect(
        AppRelease.pickApkAsset({
          'grainVideo-1.2.0-android-universal.apk': 'u/all',
        }, abiTag: 'x86_64'),
        'u/all',
      );
    });

    test('空资产表：null', () {
      expect(AppRelease.pickApkAsset(const {}, abiTag: 'arm64-v8a'), isNull);
    });
  });

  group('fromGitHubJson ABI 选择集成', () {
    test('多 abi 资产时选中当前设备（测试机为桌面/移动其一，断言命中其一）', () {
      final release = AppRelease.fromGitHubJson({
        'tag_name': 'v9.9.9',
        'body': 'notes',
        'assets': [
          for (final e in apks.entries)
            {'name': e.key, 'browser_download_url': e.value},
        ],
      });
      expect(release, isNotNull);
      expect(apks.values, contains(release!.apkUrl));
    });
  });
}
