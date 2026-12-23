import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/setting_notifier.dart';

/// 外观-显示模式（亮色/暗色/跟随系统）。
final themeModeProvider = NotifierProvider<ThemeModeSetting, ThemeMode>(
  ThemeModeSetting.new,
);

class ThemeModeSetting extends SettingNotifier<ThemeMode> {
  @override
  ThemeMode snapshot() => AppSettings.themeMode;

  @override
  Future<void> persist(ThemeMode value) => AppSettings.setThemeMode(value);

  /// 兼容旧调用名（select == set）。
  Future<void> select(ThemeMode value) => set(value);
}
