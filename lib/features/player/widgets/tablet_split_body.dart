import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/widgets/player_portrait_body.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';

/// 平板横屏分栏页（Figma 143:346）：不另写详情组件，左侧直接复用竖屏
/// [PlayerVideoArea]（非全屏：顶部返回/标题/设置 + 底部进度与控制行，
/// 全屏入口回调到普通整窗沉浸全屏），右侧 420 白卡直接复用竖屏详情
/// [PlayerPortraitBody]（只把底色换成纯白，选集/简介/收藏下载全共用）。
/// 顶部预留状态栏高度（与竖屏壳一致，取 padding/viewPadding 较大值），
/// 避免 edgeToEdge 下状态栏盖住右栏标题与非全屏视频顶栏。
class TabletSplitBody extends ConsumerWidget {
  const TabletSplitBody({
    super.key,
    required this.onFullscreen,
    required this.onBack,
  });

  final VoidCallback onFullscreen;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topInset = math.max(
      MediaQuery.paddingOf(context).top,
      MediaQuery.viewPaddingOf(context).top,
    );
    return Column(
      children: [
        Container(height: topInset, color: AppTokens.darkBg),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ColoredBox(
                  color: AppTokens.darkBg,
                  child: PlayerVideoArea(
                    title: ref.watch(playerControllerProvider).args.title,
                    controlsVisible: true,
                    onBack: onBack,
                    onPortraitFullscreen: onFullscreen,
                    onLandscapeFullscreen: onFullscreen,
                  ),
                ),
              ),
              const ClipRRect(
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(24),
                ),
                child: SizedBox(
                  width: 420,
                  child: ColoredBox(
                    color: AppTokens.surface,
                    child: PlayerPortraitBody(
                      backgroundColor: AppTokens.surface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
