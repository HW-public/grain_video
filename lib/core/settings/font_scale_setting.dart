import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/setting_notifier.dart';

/// 外观-字号档位（0 小 ~ 3 特大）。
final fontScaleProvider = NotifierProvider<FontScaleSetting, int>(
  FontScaleSetting.new,
);

class FontScaleSetting extends SettingNotifier<int> {
  @override
  int snapshot() => AppSettings.fontScaleIndex;

  @override
  Future<void> persist(int value) => AppSettings.setFontScaleIndex(value);

  /// 兼容旧调用名（select == set）。
  Future<void> select(int value) => set(value);
}
