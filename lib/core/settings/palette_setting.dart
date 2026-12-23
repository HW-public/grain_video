import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/setting_notifier.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 历史版本持久化的中文颜色名 → 稳定 id 兼容映射。
const _legacyPaletteNames = {'粉橘': 'sakura', '珊瑚橙': 'coral', '薄荷绿': 'mint'};

/// 按稳定 id 取色板（外观设置持久化存 id，回退默认）。
/// 旧版本存的是中文名，按别名表兼容。
AppPalette paletteByName(String id) {
  final normalized = _legacyPaletteNames[id] ?? id;
  for (final p in [AppTokens.sakura, AppTokens.coral, AppTokens.mint]) {
    if (p.id == normalized) return p;
  }
  return AppTokens.defaultPalette;
}

/// 外观-主题色板。
final paletteProvider = NotifierProvider<PaletteSetting, AppPalette>(
  PaletteSetting.new,
);

class PaletteSetting extends SettingNotifier<AppPalette> {
  @override
  AppPalette snapshot() => paletteByName(AppSettings.paletteName);

  @override
  Future<void> persist(AppPalette value) =>
      AppSettings.setPaletteName(value.id);

  /// 兼容旧调用名（select == set）。
  Future<void> select(AppPalette value) => set(value);
}
