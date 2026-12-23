import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 轻量设置持久化（shared_preferences）。
///
/// 读取采用「先默认值 + 微任务补读」模式（插件管理器同款），
/// 测试环境无插件实现时保持默认值不报错。
abstract final class AppSettings {
  static const _preloadNextKey = 'preload_next';
  static const _paletteKey = 'palette';
  static const _themeModeKey = 'theme_mode';
  static const _fontScaleKey = 'font_scale_index';
  static const _onboardingDoneKey = 'onboarding_done';
  static const _gestureHintShownKey = 'gesture_hint_shown';
  static const _proxyEnabledKey = 'proxy_enabled';
  static const _proxyModeKey = 'proxy_mode';
  static const _proxyHostKey = 'proxy_host';
  static const _proxyPortKey = 'proxy_port';
  static const _autoCheckUpdateKey = 'auto_check_update';

  /// 预加载下一集（L1 预解析 + L2 播放列表预缓冲），默认开。
  static bool preloadNext = true;

  /// 启动时静默检查更新，默认开（更新弹窗里的「不再自动检查」）。
  static bool autoCheckUpdate = true;

  /// 网络代理：开关与类型分离（帧 27:212 有独立启用开关）。
  /// mode: http / socks4 / socks5。
  static bool proxyEnabled = false;
  static String proxyMode = 'http';
  static String proxyHost = '';
  static int proxyPort = 0;

  /// 外观：主题色板名 / 显示模式 / 字号档位（0 小 ~ 3 特大，1=标准）/ 圆角风格。
  static String paletteName = AppTokens.defaultPalette.id;
  static ThemeMode themeMode = ThemeMode.light;
  static int fontScaleIndex = 1;

  /// 首启标记：false = 首次启动，需走引导页。
  static bool onboardingDone = false;

  /// 播放器手势浮层：false = 未展示过（首次进播放页弹一次）。
  static bool gestureHintShown = false;

  /// 字号档位 → 全局缩放系数（builder 里包 MediaQuery textScaler）。
  static const fontScaleValues = [0.9, 1.0, 1.1, 1.2];

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      preloadNext = prefs.getBool(_preloadNextKey) ?? true;
      autoCheckUpdate = prefs.getBool(_autoCheckUpdateKey) ?? true;
      paletteName = prefs.getString(_paletteKey) ?? paletteName;
      themeMode = switch (prefs.getString(_themeModeKey)) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
      fontScaleIndex = prefs.getInt(_fontScaleKey) ?? fontScaleIndex;
      onboardingDone = prefs.getBool(_onboardingDoneKey) ?? false;
      gestureHintShown = prefs.getBool(_gestureHintShownKey) ?? false;
      proxyEnabled = prefs.getBool(_proxyEnabledKey) ?? proxyEnabled;
      proxyMode = prefs.getString(_proxyModeKey) ?? proxyMode;
      proxyHost = prefs.getString(_proxyHostKey) ?? proxyHost;
      proxyPort = prefs.getInt(_proxyPortKey) ?? proxyPort;
    } on Object {
      // 无插件实现（测试环境）：保持默认。
    }
  }

  static Future<void> setPreloadNext(bool value) async {
    preloadNext = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_preloadNextKey, value);
    } on Object {
      // 持久化失败不阻塞开关。
    }
  }

  static Future<void> setAutoCheckUpdate(bool value) async {
    autoCheckUpdate = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoCheckUpdateKey, value);
    } on Object {
      // 持久化失败不阻塞开关。
    }
  }

  static Future<void> _saveString(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } on Object {
      // 持久化失败不阻塞。
    }
  }

  static Future<void> setPaletteName(String value) async {
    paletteName = value;
    await _saveString(_paletteKey, value);
  }

  static Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    await _saveString(_themeModeKey, value.name);
  }

  static Future<void> setFontScaleIndex(int value) async {
    fontScaleIndex = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_fontScaleKey, value);
    } on Object {
      // 持久化失败不阻塞。
    }
  }

  static Future<void> setOnboardingDone() async {
    onboardingDone = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_onboardingDoneKey, true);
    } on Object {
      // 持久化失败不阻塞进入。
    }
  }

  static Future<void> setGestureHintShown() async {
    gestureHintShown = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_gestureHintShownKey, true);
    } on Object {
      // 持久化失败不阻塞。
    }
  }

  /// 保存代理配置（enabled=false 时保留 mode/host/port 填写值）。
  static Future<void> setProxy({
    required bool enabled,
    required String mode,
    required String host,
    required int port,
  }) async {
    proxyEnabled = enabled;
    proxyMode = mode;
    proxyHost = host;
    proxyPort = port;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_proxyEnabledKey, enabled);
      await prefs.setString(_proxyModeKey, mode);
      await prefs.setString(_proxyHostKey, host);
      await prefs.setInt(_proxyPortKey, port);
    } on Object {
      // 持久化失败不阻塞。
    }
  }
}
