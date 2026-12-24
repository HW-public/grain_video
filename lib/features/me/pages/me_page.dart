import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/layout/content_bounds.dart';
import 'package:grain_video/features/me/widgets/me_landscape_body.dart';
import 'package:grain_video/features/me/widgets/me_portrait_body.dart';

/// 「我的」一级页（无 AppBar；竖屏底导、平板横屏悬浮胶囊均由外壳挂载）：
/// - 手机竖屏（宽 < 600）：按 `21:20`「我的」紧凑单列布局；
/// - 平板竖屏：按 Figma `286:316` `iPad我的-竖屏` 单列布局；
/// - 平板横屏（与外壳悬浮胶囊导航同区间）：按 `286:1021` 双栏布局。
class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    if (Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded &&
        !Breakpoints.isHandset(size) &&
        MediaQuery.orientationOf(context) == Orientation.landscape &&
        size.width < 1200) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: const MeLandscapeBody(),
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: const SafeArea(
        child: ContentBounds(maxWidth: 834, child: MePortraitBody()),
      ),
    );
  }
}
