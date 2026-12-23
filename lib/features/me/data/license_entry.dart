import 'package:grain_video/features/me/data/license_tone.dart';

class LicenseEntry {
  const LicenseEntry({
    required this.id,
    required this.name,
    required this.version,
    required this.descKey,
    required this.mark,
    required this.tone,
    required this.license,
    required this.language,
    required this.source,
    required this.homepage,
    required this.copyright,
    required this.text,
  });

  final String id;
  final String name;
  final String version;
  final String descKey;
  final String mark;
  final LicenseTone tone;

  /// SPDX 标识（MIT / BSD-3-Clause / Apache-2.0 等）。
  final String license;
  final String language;
  final String source;
  final String homepage;
  final String copyright;

  /// 许可证全文（原始 LICENSE 文本）。
  final String text;

  /// 详情页徽标显示名：MIT → MIT License，其余保持 SPDX 标识。
  String get licenseLabel => license == 'MIT' ? 'MIT License' : license;

  /// 汇总胶囊分组：MIT / BSD / Apache / GPL / 原样。
  String get licenseFamily {
    if (license.startsWith('MIT')) return 'MIT';
    if (license.startsWith('BSD')) return 'BSD';
    if (license.startsWith('Apache')) return 'Apache';
    if (license.startsWith('GPL')) return 'GPL';
    return license;
  }
}
