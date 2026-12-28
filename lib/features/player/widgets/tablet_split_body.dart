import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/widgets/player_portrait_body.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';

/// 平板横屏分栏 / 全屏共用壳（Figma 143:346）：
/// [PlayerVideoArea] 全程只在同一个树槽位挂载，进出全屏只改它的矩形与
/// [PlayerVideoArea.immersive]，不重建底层 Video；右侧选集正文在非全屏时
/// 用 [Offstage] 保活，保留分组、倒序与滚动位置。
class TabletSplitBody extends ConsumerWidget {
  const TabletSplitBody({
    super.key,
    required this.onFullscreen,
    required this.onBack,
    this.immersive = false,
    this.onExitFullscreen,
    this.controlsVisible = true,
    this.onToggleControls,
  });

  final VoidCallback onFullscreen;
  final VoidCallback onBack;
  final bool immersive;
  final VoidCallback? onExitFullscreen;
  final bool controlsVisible;
  final VoidCallback? onToggleControls;

  static const double _sideWidth = 420;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topInset = math.max(
      MediaQuery.paddingOf(context).top,
      MediaQuery.viewPaddingOf(context).top,
    );
    final bottomInset = math.max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    final title = ref.watch(playerControllerProvider).args.title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 0.0;
        final sideW = math.min(_sideWidth, maxW);
        return ColoredBox(
          color: AppTokens.darkBg,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: immersive ? 0 : topInset,
                width: immersive ? maxW : math.max(0, maxW - sideW),
                height: immersive ? maxH : math.max(0, maxH - topInset),
                child: PlayerVideoArea(
                  title: title,
                  immersive: immersive,
                  controlsVisible: controlsVisible,
                  onToggleControls: onToggleControls,
                  bottomPadding: immersive ? 0 : bottomInset,
                  onBack: immersive ? (onExitFullscreen ?? onBack) : onBack,
                  onFullscreen: immersive ? onExitFullscreen : null,
                  onLandscapeFullscreen: immersive ? null : onFullscreen,
                ),
              ),
              Positioned(
                right: 0,
                top: immersive ? 0 : topInset,
                width: sideW,
                height: immersive ? maxH : math.max(0, maxH - topInset),
                child: Offstage(
                  offstage: immersive,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(24),
                    ),
                    child: ColoredBox(
                      color: AppTokens.surface,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: bottomInset),
                        child: PlayerPortraitBody(
                          backgroundColor: AppTokens.surface,
                          onCollapsePanel: immersive ? null : onFullscreen,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
