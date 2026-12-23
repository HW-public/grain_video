import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/setting_notifier.dart';

/// 播放器「预加载下一集」开关（state 镜像，UI 用）。
final preloadNextProvider = NotifierProvider<PreloadNext, bool>(
  PreloadNext.new,
);

class PreloadNext extends SettingNotifier<bool> {
  @override
  bool snapshot() => AppSettings.preloadNext;

  @override
  Future<void> persist(bool value) => AppSettings.setPreloadNext(value);
}
