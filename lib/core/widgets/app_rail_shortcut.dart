import 'package:material_ui/material_ui.dart';

/// Rail 上「我的」里的快捷入口（用户拍板 2026-12-14）：宽屏 Rail 比底导宽裕，
/// 把扩展管理、追番列表提到一级；竖屏底导仍保持 首页/搜索/我的 三项。
class AppRailShortcut {
  const AppRailShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}
