import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import '../services/download_gateway.dart';
import '../theme/tokens.dart';

/// 选集列表（详情页与播放页共用的唯一实现）：
/// 白卡列表、行高 48、当前集主色加粗；行尾下载图标经 [DownloadGateway]
/// 就地入队（与播放器选集弹层同契约），已入队显示实心勾。
class EpisodeList extends StatelessWidget {
  const EpisodeList({
    super.key,
    required this.titles,
    required this.urls,
    required this.onTap,
    required this.downloadParamsOf,
    this.currentIndex = -1,
  });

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
    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < urls.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: AppTokens.space4),
                child: Container(
                  height: 1,
                  color: Theme.of(context).dividerColor,
                ),
              ),
            _EpisodeRow(
              label: (i < titles.length && titles[i].isNotEmpty)
                  ? titles[i]
                  : urls[i],
              selected: i == currentIndex,
              onTap: () => onTap(i),
              downloadParams: downloadParamsOf(i),
            ),
          ],
        ],
      ),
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
      messenger.showSnackBar(SnackBar(content: Text('$failedPrefix: $e')));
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
          return Tooltip(
            message: FlutterI18n.translate(context, 'downloads.enqueued'),
            child: Icon(Icons.check_circle, size: 18, color: cs.primary),
          );
        }
        return IconButton(
          tooltip: FlutterI18n.translate(context, 'downloads.enqueue'),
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
