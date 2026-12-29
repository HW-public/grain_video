import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/data/download_gateway.dart';
import 'package:grain_video/core/settings/preload_next.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 亮底弹层骨架（选集/播放设置/批量下载共用，Figma 320:11203）：
/// 40×4 拖拽把手 + 左对齐标题/副标题 + 右侧关闭钮。
Future<T?> showPlayerSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
  String? subtitle,
}) {
  // 竖屏默认 9/16 限高会让长列表（批量下载全选 50+ 集）溢出；
  // 开启 isScrollControlled 并统一上限 85% 屏高，短弹层仍按内容自适应。
  final size = MediaQuery.sizeOf(context);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: AppTokens.surface,
    isScrollControlled: true,
    constraints: BoxConstraints(maxWidth: 480, maxHeight: size.height * 0.85),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTokens.playerLine,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppTokens.textPrimary,
                          ),
                        ),
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTokens.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    tooltip: MaterialLocalizations.of(
                      sheetContext,
                    ).closeButtonTooltip,
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: AppTokens.textSecondary,
                    ),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(child: child),
            ],
          ),
        ),
      );
    },
  );
}

/// 选集弹层：剧集列表，当前集主色标记，点击换集并关闭。
Future<void> showPlayerEpSheet(BuildContext context) {
  final state = ProviderScope.containerOf(
    context,
  ).read(playerControllerProvider);
  final episodes = state.episodes;
  return showPlayerSheet(
    context,
    title: FlutterI18n.translate(context, 'player.episodes'),
    child: episodes.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                FlutterI18n.translate(context, 'player.emptyEpisodes'),
                style: const TextStyle(color: AppTokens.textSecondary),
              ),
            ),
          )
        : _EpisodeList(
            episodes: episodes,
            currentEpIndex: state.currentEpIndex,
          ),
  );
}

/// 选集列表：打开时滚到当前集附近（长番 200+ 集时不用从头滑）。
class _EpisodeList extends ConsumerStatefulWidget {
  const _EpisodeList({required this.episodes, required this.currentEpIndex});

  final List<Episode> episodes;
  final int currentEpIndex;

  @override
  ConsumerState<_EpisodeList> createState() => _EpisodeListState();
}

class _EpisodeListState extends ConsumerState<_EpisodeList> {
  static const _itemExtent = 48.0;

  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.currentEpIndex > 0
        ? widget.currentEpIndex * _itemExtent
        : 0,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.episodes;
    // 跟随控制器：弹层打开期间自动播下一集时高亮不会停在旧行。
    final currentIndex = ref.watch(playerControllerProvider).currentEpIndex;
    return ListView.builder(
      controller: _scroll,
      shrinkWrap: true,
      itemCount: episodes.length,
      itemBuilder: (context, i) {
        final current = i == currentIndex;
        final title = episodes[i].title.isEmpty
            ? '${i + 1}'
            : episodes[i].title;
        final state = ProviderScope.containerOf(
          context,
        ).read(playerControllerProvider);
        return ListTile(
          dense: true,
          title: Text(
            title,
            style: TextStyle(
              color: current
                  ? AppTokens.defaultPalette.primary
                  : AppTokens.textPrimary,
              fontWeight: current ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (current)
                Icon(Icons.check, color: AppTokens.defaultPalette.primary),
              // 下载入口：就地入队 + 图标变勾动画（不跳页）。
              // 当前集也显示（单集番剧否则永远看不到下载入口）。
              _EnqueueDownloadIcon(
                params: {
                  RouteQueryKeys.pkg: state.args.src,
                  RouteQueryKeys.bangumi: state.args.bangumi,
                  RouteQueryKeys.ep: episodes[i].url,
                  RouteQueryKeys.title: state.args.title,
                  RouteQueryKeys.eptitle: episodes[i].title,
                  RouteQueryKeys.cover: state.cover,
                },
              ),
            ],
          ),
          onTap: () {
            Navigator.of(context).pop();
            unawaited(
              ProviderScope.containerOf(context)
                  .read(playerControllerProvider.notifier)
                  .switchEpisode(episodes[i].url),
            );
          },
        );
      },
    );
  }
}

/// 播放设置弹层（Figma 320:11203）：剧集副标题 + 五档倍速轨道 +
/// 播放线路列表 + 预加载下一集开关。
Future<void> showPlayerSpeedSheet(BuildContext context) {
  final state = ProviderScope.containerOf(
    context,
  ).read(playerControllerProvider);
  final subtitle = state.args.title.isEmpty
      ? null
      : state.currentEpIndex >= 0
      ? '${state.args.title} · ${FlutterI18n.translate(context, 'player.episodeNumber', translationParams: {'index': '${state.currentEpIndex + 1}'})}'
      : state.args.title;

  return showPlayerSheet(
    context,
    title: FlutterI18n.translate(context, 'player.settings'),
    subtitle: subtitle,
    child: const _PlayerSettingsBody(),
  );
}

class _PlayerSettingsBody extends ConsumerWidget {
  const _PlayerSettingsBody();

  static const _speeds = [0.5, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(playerControllerProvider).rate;
    // 横屏窗口矮，线路段 + 预加载开关加起来会超弹层上限，包滚动避免底部溢出。
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            FlutterI18n.translate(context, 'player.speed'),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppTokens.playerTrackBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                for (var i = 0; i < _speeds.length; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: i > 0 ? 2 : 0),
                      child: _SpeedChip(
                        label: '${_speeds[i]}x',
                        selected: _speeds[i] == current,
                        onTap: () => unawaited(
                          ref
                              .read(playerControllerProvider.notifier)
                              .setRate(_speeds[i]),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppTokens.playerLine),
          const _PlayLineSection(),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppTokens.playerLine),
          const SizedBox(height: 4),
          const _PreloadTile(),
        ],
      ),
    );
  }
}

/// 切换线路弹层（Figma 567:631）：只含线路列表，点选即切当前集。
Future<void> showPlayerLineSheet(BuildContext context) {
  final state = ProviderScope.containerOf(
    context,
  ).read(playerControllerProvider);
  final lines = state.playLines;
  final subtitle = lines.isEmpty
      ? null
      : FlutterI18n.translate(
          context,
          'player.lineCountLong',
          translationParams: {
            'source': state.displaySource,
            'count': '${lines.length}',
          },
        );
  return showPlayerSheet(
    context,
    title: FlutterI18n.translate(context, 'player.switchLine'),
    subtitle: subtitle,
    child: const _PlayLineList(closeOnSelect: true),
  );
}

/// 多线路时才有切换意义；单线路（或插件未返回 playlines）不展示线路区块。
bool hasLineChoices(PlayerViewState state) => state.playLines.length > 1;

const _lineSelBg = Color(0xFFEDF9F3);
const _lineRadioIdle = Color(0xFFC6D2CC);
const _lineRowHeight = 46.0;
const _lineMaxVisible = 5;

class _PlayLineSection extends ConsumerWidget {
  const _PlayLineSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    if (!hasLineChoices(state)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'player.lines'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                FlutterI18n.translate(
                  context,
                  'player.lineCount',
                  translationParams: {'count': '${state.playLines.length}'},
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 设计稿 320:11203 设置弹层内嵌 4 行，独立切换线路弹层 567:631 为 5 行。
          const _PlayLineList(closeOnSelect: false, maxVisible: 4),
        ],
      ),
    );
  }
}

/// 线路单选列表：当前线路绿字 + 浅绿底 + 绿勾，其余空心圆。
class _PlayLineList extends ConsumerWidget {
  const _PlayLineList({
    required this.closeOnSelect,
    this.maxVisible = _lineMaxVisible,
  });

  /// 独立「切换线路」弹层里点选即关弹层；设置弹层内嵌时只切线路、不关弹层。
  final bool closeOnSelect;
  final int maxVisible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final lines = state.playLines;
    if (lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            FlutterI18n.translate(context, 'player.emptyEpisodes'),
            style: const TextStyle(color: AppTokens.textSecondary),
          ),
        ),
      );
    }
    final current = state.currentLineIndex;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: _lineRowHeight * maxVisible),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: lines.length,
            itemExtent: _lineRowHeight,
            itemBuilder: (context, i) {
              final line = lines[i];
              final name = line.name.isEmpty ? '${i + 1}' : line.name;
              return _PlayLineRow(
                name: name,
                episodeCount: line.episodes.length,
                selected: i == current,
                onTap: () {
                  if (closeOnSelect) Navigator.of(context).pop();
                  unawaited(
                    ProviderScope.containerOf(
                      context,
                      listen: false,
                    ).read(playerControllerProvider.notifier).selectLine(i),
                  );
                },
              );
            },
          ),
        ),
        if (lines.length > maxVisible)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              FlutterI18n.translate(context, 'player.lineMoreHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
      ],
    );
  }
}

class _PlayLineRow extends StatelessWidget {
  const _PlayLineRow({
    required this.name,
    required this.episodeCount,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final int episodeCount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: selected
            ? BoxDecoration(
                color: _lineSelBg,
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: selected
                            ? AppTokens.brandDeep
                            : AppTokens.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    FlutterI18n.translate(
                      context,
                      'player.lineEpisodes',
                      translationParams: {'count': '$episodeCount'},
                    ),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? AppTokens.brandDeep : _lineRadioIdle,
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? AppTokens.defaultPalette.primary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppTokens.textPrimary : AppTokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 预加载下一集开关（持久化在 shared_preferences）。
class _PreloadTile extends ConsumerWidget {
  const _PreloadTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(preloadNextProvider);
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        FlutterI18n.translate(context, 'player.preloadNext'),
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: AppTokens.textPrimary,
        ),
      ),
      subtitle: Text(
        FlutterI18n.translate(context, 'player.preloadNextDesc'),
        style: const TextStyle(fontSize: 11, color: AppTokens.textTertiary),
      ),
      value: enabled,
      activeThumbColor: AppTokens.brandDeep,
      activeTrackColor: AppTokens.playerMintSoft,
      onChanged: (v) =>
          unawaited(ref.read(preloadNextProvider.notifier).set(v)),
    );
  }
}

/// 选集行内下载按钮：点按经 DownloadGateway 就地入队，
/// 图标下载→对勾 morph（900ms）代表已进入下载队列；失败弹提示并还原。
class _EnqueueDownloadIcon extends StatefulWidget {
  const _EnqueueDownloadIcon({required this.params});

  final Map<String, String> params;

  @override
  State<_EnqueueDownloadIcon> createState() => _EnqueueDownloadIconState();
}

class _EnqueueDownloadIconState extends State<_EnqueueDownloadIcon> {
  var _done = false;
  var _busy = false;

  Future<void> _tap() async {
    if (_busy || _done) return;
    final enqueue = DownloadGateway.enqueue;
    final failedPrefix = FlutterI18n.translate(
      context,
      'downloads.enqueueFailed',
    );
    if (enqueue == null) {
      showAppToast(context, failedPrefix, icon: Icons.error_outline);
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
      // 图标变勾动画：勾停留 900ms 后还原为下载图标。
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => _done = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showAppToast(
        context,
        '$failedPrefix: ${friendlyError(context, e)}',
        icon: Icons.error_outline,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _done
        ? AppTokens.defaultPalette.primary
        : AppTokens.textTertiary;
    // 已入队（排队/下载中/暂停/完成）则隐藏入口，防重复入队；
    // 下载状态变化经 DownloadGateway.version 触发重建。
    return ValueListenableBuilder<int>(
      valueListenable: DownloadGateway.version,
      builder: (context, _, child) {
        final enqueued =
            DownloadGateway.isEnqueued?.call(
              widget.params[RouteQueryKeys.pkg] ?? '',
              widget.params[RouteQueryKeys.ep] ?? '',
            ) ??
            false;
        // _done 的 900ms 内保持显示对勾动画，否则入队瞬间就被隐藏、
        // 用户看不到任何确认反馈。
        if (enqueued && !_done) return const SizedBox.shrink();
        return child!;
      },
      child: IconButton(
        tooltip: FlutterI18n.translate(context, 'downloads.enqueue'),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, animation) =>
              ScaleTransition(scale: animation, child: child),
          child: Icon(
            _done ? Icons.check : Icons.download_outlined,
            key: ValueKey(_done),
            size: 20,
            color: color,
          ),
        ),
        onPressed: _tap,
      ),
    );
  }
}
