import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 简介：默认最多 3 行（Figma 320:13366），可展开/收起。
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
    if (widget.text.isEmpty) {
      return Text(
        FlutterI18n.translate(context, 'detail.noDescription'),
        style: const TextStyle(fontSize: 11.5, color: AppTokens.textTertiary),
      );
    }
    final style = const TextStyle(
      fontSize: 11.5,
      height: 1.55,
      color: AppTokens.textSecondary,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 3,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: constraints.maxWidth);
        final overflow = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              maxLines: _expanded ? null : 3,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflow)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: AppTokens.space1),
                  child: Text(
                    FlutterI18n.translate(
                      context,
                      _expanded ? 'detail.collapse' : 'detail.expand',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTokens.brandDeep,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 竖屏操作行（Figma 320:13366）：收藏 / 下载 / 分享 三等分图标+文字。
class BangumiActionBar extends ConsumerWidget {
  const BangumiActionBar({
    super.key,
    required this.bangumi,
    required this.detail,
    required this.currentEpisodeTitle,
    required this.onBatchDownload,
  });

  final BangumiRef bangumi;
  final BangumiDetail detail;
  final String currentEpisodeTitle;
  final VoidCallback onBatchDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(bangumiActionsProvider);
    final favorite = ref.watch(favoriteProvider(bangumi)).value ?? false;

    Future<void> toggleFav() async {
      try {
        await actions.toggleFavorite(bangumi, detail);
        if (!context.mounted) return;
        showAppToast(
          context,
          FlutterI18n.translate(
            context,
            favorite ? 'detail.favoriteRemoved' : 'detail.favoriteAdded',
          ),
          icon: favorite ? Icons.star_border : Icons.check,
        );
      } on Object catch (e) {
        AppLogger.w(LogTag.player, 'toggle favorite failed', e);
        if (!context.mounted) return;
        showAppToast(
          context,
          friendlyError(context, e),
          icon: Icons.error_outline,
        );
      }
    }

    void share() {
      final text = FlutterI18n.translate(
        context,
        'player.shareText',
        translationParams: {
          'title': detail.title,
          'episode': currentEpisodeTitle,
          'source': bangumi.src,
        },
      );
      Share.share(text);
    }

    return Row(
      children: [
        Expanded(
          child: _ActionItem(
            icon: favorite ? Icons.star : Icons.star_border,
            label: FlutterI18n.translate(
              context,
              favorite ? 'detail.favorited' : 'detail.favorite',
            ),
            active: favorite,
            onTap: toggleFav,
          ),
        ),
        Expanded(
          child: _ActionItem(
            icon: Icons.download_outlined,
            label: FlutterI18n.translate(context, 'player.download'),
            onTap: onBatchDownload,
          ),
        ),
        Expanded(
          child: _ActionItem(
            icon: Icons.share_outlined,
            label: FlutterI18n.translate(context, 'player.share'),
            onTap: share,
          ),
        ),
      ],
    );
  }
}

class _ActionItem extends StatelessWidget {
  const _ActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppTokens.brandDeep : AppTokens.textSecondary;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusButton),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.space1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: AppTokens.space1),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
