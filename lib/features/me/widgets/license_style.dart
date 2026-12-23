import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/data/license_entries.dart';

/// 开源许可页的配色映射：列表字母托、详情页组件托、许可证家族徽标。
({Color tile, Color ink}) licenseToneColors(
  LicenseTone tone, {
  bool detail = false,
}) {
  switch (tone) {
    case LicenseTone.mint:
      return (tile: AppTokens.licenseMintTile, ink: AppTokens.licenseMintInk);
    case LicenseTone.blue:
      return (tile: AppTokens.licenseBlueTile, ink: AppTokens.licenseBlueInk);
    case LicenseTone.amber:
      return detail
          ? (
              tile: AppTokens.licenseDetailAmberTile,
              ink: AppTokens.licenseDetailAmberInk,
            )
          : (tile: AppTokens.licenseAmberTile, ink: AppTokens.licenseAmberInk);
    case LicenseTone.pink:
      return (tile: AppTokens.licensePinkTile, ink: AppTokens.licensePinkInk);
    case LicenseTone.purple:
      return (
        tile: AppTokens.licensePurpleTile,
        ink: AppTokens.licensePurpleInk,
      );
    case LicenseTone.slate:
      return (tile: AppTokens.licenseSlateTile, ink: AppTokens.licenseSlateInk);
  }
}

({Color bg, Color ink}) licenseFamilyColors(String family) {
  switch (family) {
    case 'MIT':
      return (bg: AppTokens.licenseMintTile, ink: AppTokens.licenseMintInk);
    case 'BSD':
      return (bg: AppTokens.licenseBlueTile, ink: AppTokens.licenseBlueInk);
    case 'GPL':
      return (
        bg: AppTokens.licenseAmberTile,
        ink: AppTokens.licenseTagAmberInk,
      );
    case 'Apache':
      return (bg: AppTokens.licensePurpleTile, ink: AppTokens.licensePurpleInk);
    default:
      return (bg: AppTokens.licenseSlateTile, ink: AppTokens.licenseSlateInk);
  }
}
