import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import '../exceptions/error_text.dart';
import '../services/download_gateway.dart';
import '../theme/tokens.dart';

/// 长剧集每组集数（用户拍板 2026-12-01：20 集，分组更小、首屏更轻）。
const episodeGroupSize = 20;

/// 当前集所在组的起始下标（0 基）；无当前集/空列表返回 0。
int episodeGroupStart(int currentIndex, int totalCount) {
  if (totalCount <= 0 || currentIndex < 0) return 0;
  final safeIndex = currentIndex >= totalCount ? totalCount - 1 : currentIndex;
  return (safeIndex ~/ episodeGroupSize) * episodeGroupSize;
}

/// 指定组的结束下标（开区间），最大不超过总集数。
int episodeGroupEnd(int groupStart, int totalCount) {
  final start = groupStart.clamp(0, totalCount);
  return (start + episodeGroupSize).clamp(start, totalCount);
}

/// 选集列表（懒加载 Sliver 版，播放页使用）：
/// 白卡底（首行/末行圆角）、行高 48、当前集主色加粗；行尾下载图标经
/// [DownloadGateway] 就地入队，已入队显示实心勾。
///
/// 必须走 Sliver：252 集时逐行全部构建会卡死主线程（真机抓到
/// Skipped 935 frames），SliverList.builder 只构建视口内的行。
class SliverEpisodeList extends StatelessWidget {
  const SliverEpisodeList({
    super.key,
    required this.titles,
    required this.urls,
    required this.onTap,
    required this.downloadParamsOf,
    this.currentIndex = -1,
    this.currentRowKey,
  });

  /// 当前行定位锚点；配合外层 ensureVisible 自动滚到当前集。
  final GlobalKey? currentRowKey;

  /// 与 [urls] 等长；标题为空时回退显示 url。
  final List<String> titles;
  final List<String> urls;

  /// 当前集下标（0 基）；-1 表示无高亮。
  final int currentIndex;

  final ValueChanged<int> onTap;

  /// 第 i 集的下载入队参数（pkg/bangumi/ep/title/cover/eptitle）。
  final Map<String, String> Function(int index) downloadParamsOf;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverList.builder(
      itemCount: urls.length,
      itemBuilder: (context, i) {
        final isFirst = i == 0;
        final isLast = i == urls.length - 1;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFirst)
              Padding(
                padding: const EdgeInsets.only(left: AppTokens.space4),
                child: Container(
                  height: 1,
                  color: Theme.of(context).dividerColor,
                ),
              ),
            DecoratedBox(
              key: i == currentIndex ? currentRowKey : null,
              decoration: BoxDecoration(
                color: cs.surface,
                // 首行上圆角、末行下圆角，模拟整卡白底。
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(isFirst ? AppTokens.radiusCard : 0),
                  bottom: Radius.circular(isLast ? AppTokens.radiusCard : 0),
                ),
              ),
              child: _EpisodeRow(
                label: (i < titles.length && titles[i].isNotEmpty)
                    ? titles[i]
                    : urls[i],
                selected: i == currentIndex,
                onTap: () => onTap(i),
                downloadParams: downloadParamsOf(i),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 列表行：集名（当前集主色加粗）+ 行尾下载按钮。
class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.downloadParams,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Map<String, String> downloadParams;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.only(
              left: AppTokens.space4,
              right: AppTokens.space1,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? cs.primary
                          : cs.onSurface.withValues(alpha: 0.85),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.space2),
                _EnqueueDownloadButton(params: downloadParams),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 行内下载按钮：点按入队（图标下载→对勾 900ms），已入队显示实心勾。
/// 下载状态变化经 [DownloadGateway.version] 触发重建。
/// 不用 Tooltip：长列表逐行创建 Tooltip 成本高（真机卡顿来源之一）。
class _EnqueueDownloadButton extends StatefulWidget {
  const _EnqueueDownloadButton({required this.params});

  final Map<String, String> params;

  @override
  State<_EnqueueDownloadButton> createState() => _EnqueueDownloadButtonState();
}

class _EnqueueDownloadButtonState extends State<_EnqueueDownloadButton> {
  var _done = false;
  var _busy = false;

  Future<void> _tap() async {
    if (_busy || _done) return;
    final enqueue = DownloadGateway.enqueue;
    final messenger = ScaffoldMessenger.of(context);
    final failedPrefix = FlutterI18n.translate(
      context,
      'downloads.enqueueFailed',
    );
    if (enqueue == null) {
      messenger.showSnackBar(SnackBar(content: Text(failedPrefix)));
      return;
    }
    setState(() => _busy = true);
    try {
      await enqueue(widget.params);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => _done = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text('$failedPrefix: ${friendlyError(context, e)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: DownloadGateway.version,
      builder: (context, _, _) {
        final enqueued =
            DownloadGateway.isEnqueued?.call(
              widget.params['pkg'] ?? '',
              widget.params['ep'] ?? '',
            ) ??
            false;
        if (enqueued) {
          return Icon(Icons.check_circle, size: 18, color: cs.primary);
        }
        return IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: _tap,
          icon: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: cs.primary,
                  ),
                )
              : AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) =>
                      ScaleTransition(scale: animation, child: child),
                  child: Icon(
                    _done ? Icons.check : Icons.download_outlined,
                    key: ValueKey(_done),
                    size: 18,
                    color: _done ? cs.primary : AppTokens.textTertiary,
                  ),
                ),
        );
      },
    );
  }
}
