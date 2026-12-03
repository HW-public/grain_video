import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/exceptions/error_text.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../extension/models.dart';
import '../providers/bangumi_providers.dart';

/// 简介：默认最多 2 行，可展开/收起（详情页并入播放页后迁到这里）。
class DescriptionBlock extends StatefulWidget {
  const DescriptionBlock({super.key, required this.text});

  final String text;

  @override
  State<DescriptionBlock> createState() => _DescriptionBlockState();
}

class _DescriptionBlockState extends State<DescriptionBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (widget.text.isEmpty) {
      return Text(
        FlutterI18n.translate(context, 'detail.noDescription'),
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 12,
          color: cs.onSurface.withValues(alpha: 0.65),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _expanded ? null : 2,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: cs.onSurface.withValues(alpha: 0.65),
          ),
        ),
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.only(top: AppTokens.space1),
            child: Text(
              FlutterI18n.translate(
                context,
                _expanded ? 'detail.collapse' : 'detail.expand',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: cs.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 收藏 / 追番动作行（详情页并入播放页后迁到这里）。
class BangumiActionBar extends ConsumerWidget {
  const BangumiActionBar({
    super.key,
    required this.bangumi,
    required this.detail,
  });

  final BangumiRef bangumi;

  /// 动作需要标题/封面/选集数（追番总集数），由播放页状态拼出。
  final BangumiDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(bangumiActionsProvider);
    final favorite = ref.watch(favoriteProvider(bangumi)).value ?? false;
    final followed = ref.watch(followProvider(bangumi)).value != null;
    final cs = Theme.of(context).colorScheme;
    final primary = cs.primary;

    return Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              backgroundColor: primary.withValues(alpha: 0.15),
              foregroundColor: primary,
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusButton),
              ),
            ),
            onPressed: () async {
              try {
                await actions.toggleFavorite(bangumi, detail);
                if (!context.mounted) return;
                // 帧 86:247 底部 Toast 范式：深色胶囊轻提示。
                showAppToast(
                  context,
                  FlutterI18n.translate(
                    context,
                    favorite
                        ? 'detail.favoriteRemoved'
                        : 'detail.favoriteAdded',
                  ),
                  icon: favorite ? Icons.star_border : Icons.check,
                );
              } on Object catch (e) {
                AppLogger.w('player', 'toggle favorite failed', e);
                if (!context.mounted) return;
                showAppToast(
                  context,
                  friendlyError(context, e),
                  icon: Icons.error_outline,
                );
              }
            },
            icon: Icon(
              favorite ? Icons.star : Icons.star_border,
              size: 18,
              color: primary,
            ),
            label: Text(
              FlutterI18n.translate(
                context,
                favorite ? 'detail.favorited' : 'detail.favorite',
              ),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: AppTokens.space3),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: cs.onSurface,
              minimumSize: const Size.fromHeight(42),
              side: BorderSide(color: Theme.of(context).dividerColor),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusButton),
              ),
            ),
            onPressed: () async {
              try {
                await actions.toggleFollow(bangumi, detail);
              } on Object catch (e) {
                AppLogger.w('player', 'toggle follow failed', e);
                if (!context.mounted) return;
                showAppToast(
                  context,
                  friendlyError(context, e),
                  icon: Icons.error_outline,
                );
              }
            },
            icon: Icon(
              followed ? Icons.notifications : Icons.notifications_none,
              size: 18,
              color: cs.onSurface,
            ),
            label: Text(
              FlutterI18n.translate(
                context,
                followed ? 'detail.followed' : 'detail.follow',
              ),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
            ),
          ),
        ),
      ],
    );
  }
}
