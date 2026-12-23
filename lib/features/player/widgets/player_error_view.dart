import 'dart:async';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/search_intent.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';

/// 错误态：错误信息 + 重试（取流失败 GrainException 等）。
class PlayerErrorView extends ConsumerWidget {
  const PlayerErrorView({
    super.key,
    required this.error,
    this.sourceTitle = '',
    this.onBack,
  });

  final Object error;

  /// 当前条目标题：出错页提供「换个源」（到搜索页用标题重新搜）。
  final String sourceTitle;

  /// 返回入口：错误页可能出现在全屏/横屏中，系统栏不可见时必须能退出。
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          if (onBack != null)
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  tooltip: 'back',
                  icon: const Icon(Icons.arrow_back),
                  color: cs.onSurface,
                  onPressed: onBack,
                ),
              ),
            ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 48,
                    color: cs.onSurface.withValues(alpha: 0.65),
                  ),
                  const SizedBox(height: 12),
                  // 错误文案分层（D5）：友好主文案 + 技术细节小字。
                  Text(
                    friendlyError(context, error),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    error.toString(),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    // 就地重开当前流；只有取流阶段失败才回退完整 load。
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .retryPlayback(),
                    ),
                    child: Text(FlutterI18n.translate(context, 'common.retry')),
                  ),
                  if (sourceTitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      // 源本身不可用时，到搜索页用标题重新聚合搜索换源。
                      onPressed: () {
                        SearchIntent.instance.request(sourceTitle);
                        context.go(AppRoutes.search);
                      },
                      child: Text(
                        FlutterI18n.translate(context, 'player.switchSource'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
