import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'dart:ui' show PlatformDispatcher;

/// 读取当前系统语言对应的应用标题（窗口标题在 Widget 树外设置，无法走
/// FlutterI18n.translate；从同一份 l10n 资源读取，默认回退中文）。
Future<String> localizedAppTitle() async {
  const fallback = '禾禾影视';
  final lang = PlatformDispatcher.instance.locale.languageCode == 'en'
      ? 'en'
      : 'zh';
  try {
    final raw = await rootBundle.loadString('assets/l10n/$lang.json');
    final json = jsonDecode(raw);
    if (json is Map && json['appTitle'] is String) {
      return json['appTitle'] as String;
    }
  } on Object {
    // 资源读取失败回退内置中文标题。
  }
  return fallback;
}
