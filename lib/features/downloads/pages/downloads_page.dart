import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/core/constants/download_status.dart';
import 'package:grain_video/core/constants/route_queries.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/core/widgets/swipe_delete_tile.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/hero_tags.dart';

/// 下载管理（Figma 98:6 范式）：汇总卡 + 三态分段 + 条目行
/// （封面/标题/来源·集数/进度或状态/右操作）+ 底栏全部暂停·开始全部。
/// 支持动作路由入队：/downloads?enqueue=1&pkg=..&ep=..（播放器选集跳入）。
class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key, this.enqueueQuery = const {}});

  /// enqueue=1 时的入队参数（routes 从 query 解析）。
  final Map<String, String> enqueueQuery;

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  var _tab = 0;

  Future<void> _refresh() async {
    try {
      await ref.read(downloadManagerProvider.notifier).refresh();
    } on Object catch (e) {
      AppLogger.w(LogTag.download, 'refresh failed', e);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.enqueueQuery[RouteQueryKeys.enqueue] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // 异步前取好文案，catch 里不再跨 gap 用 context。
        final failedPrefix = FlutterI18n.translate(
          context,
          'downloads.enqueueFailed',
        );
        try {
          await ref
              .read(downloadManagerProvider.notifier)
              .enqueueFromQuery(widget.enqueueQuery);
        } catch (e) {
          if (mounted) {
            showAppToast(
              context,
              '$failedPrefix: ${friendlyError(context, e)}',
              icon: Icons.error_outline,
              // 随后会 replace 掉当前路由，提示要跨页继续显示。
              scope: AppToastScope.global,
            );
          }
        }
        // 清掉入队参数，避免回退重放。
        if (mounted) context.replace(AppRoutes.downloads);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 展示层按已安装插件过滤（管理器 state 保持全量，暂停/恢复等
    // 管理逻辑不受影响）：源卸载后任务无法播放，隐藏优于点开报错。
    final installed = ref.watch(installedPluginPackagesProvider);
    final items = ref
        .watch(downloadManagerProvider)
        .where((d) => installed.contains(d.sourcePackage))
        .toList();
    final cs = Theme.of(context).colorScheme;
    final downloading = items
        .where(
          (d) => DownloadStatus.parse(d.status) == DownloadStatus.downloading,
        )
        .length;
    final done = items
        .where((d) => DownloadStatus.parse(d.status) == DownloadStatus.done)
        .length;
    // 总量 = 全部任务的已下字节（含下载中的部分文件，均占磁盘）。
    final totalBytes = items.fold<int>(0, (sum, d) => sum + d.receivedBytes);

    final visible = switch (_tab) {
      1 => items.where((d) => DownloadStatus.parse(d.status).isActive),
      2 => items.where(
        (d) => DownloadStatus.parse(d.status) == DownloadStatus.done,
      ),
      _ => items,
    }.toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'downloads.title')),
      ),
      body: RefreshIndicator(
        color: cs.primary,
        onRefresh: _refresh,
        child: items.isEmpty
            ? CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.download_outlined,
                      message: FlutterI18n.translate(
                        context,
                        'downloads.empty',
                      ),
                    ),
                  ),
                ],
              )
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.space4,
                  AppTokens.space2,
                  AppTokens.space4,
                  AppTokens.space6,
                ),
                children: [
                  // 汇总卡（帧 98:12~16）。
                  Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.space4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.download_outlined, color: cs.primary),
                        const SizedBox(width: AppTokens.space3),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${FlutterI18n.translate(context, 'downloads.summarySize')} '
                                '${formatBytes(totalBytes)}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: cs.primary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                FlutterI18n.translate(
                                  context,
                                  'downloads.summaryCount',
                                  translationParams: {
                                    'count': '${items.length}',
                                    'downloading': '$downloading',
                                  },
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.space3),
                  // 三态分段（帧 98:17~21）。
                  Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: cs.onSurface.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Row(
                      children: [
                        _segButton(
                          0,
                          FlutterI18n.translate(
                            context,
                            'downloads.segAll',
                            translationParams: {'count': '${items.length}'},
                          ),
                        ),
                        _segButton(
                          1,
                          FlutterI18n.translate(
                            context,
                            'downloads.segActive',
                            translationParams: {'count': '$downloading'},
                          ),
                        ),
                        _segButton(
                          2,
                          FlutterI18n.translate(
                            context,
                            'downloads.segDone',
                            translationParams: {'count': '$done'},
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.space3),
                  for (final item in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppTokens.space2),
                      child: SwipeDeleteTile(
                        confirmTitleKey: 'downloads.removeTitle',
                        confirmHintKey: 'downloads.removeHint',
                        onDelete: () => ref
                            .read(downloadManagerProvider.notifier)
                            .remove(item.id),
                        child: _DownloadRow(item: item),
                      ),
                    ),
                ],
              ),
      ),
      bottomNavigationBar: items.isEmpty
          ? null
          : SafeArea(
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).dividerColor,
                      width: 1,
                    ),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.space4,
                  vertical: AppTokens.space3,
                ),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () =>
                          ref.read(downloadManagerProvider.notifier).pauseAll(),
                      child: Text(
                        FlutterI18n.translate(context, 'downloads.pauseAll'),
                        style: TextStyle(
                          fontSize: 14,
                          color: cs.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () =>
                          ref.read(downloadManagerProvider.notifier).startAll(),
                      child: Text(
                        FlutterI18n.translate(context, 'downloads.startAll'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _segButton(int index, String label) {
    final cs = Theme.of(context).colorScheme;
    final active = _tab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: active ? cs.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
              color: active ? cs.primary : cs.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ),
      ),
    );
  }
}

/// 条目行（帧 98:22~42 范式）：56×76 封面 + 标题/来源·集数/进度或状态，
/// 右侧按状态出操作图标；done 点击播放本地文件。
class _DownloadRow extends ConsumerWidget {
  const _DownloadRow({required this.item});

  final Download item;

  /// 进度百分比：总长已知按字节；HLS 按分段；都未知为 0。
  int get _pct {
    if (item.totalBytes > 0) {
      return (item.receivedBytes / item.totalBytes * 100).round();
    }
    if (item.totalSegments > 0) {
      return (item.doneSegments / item.totalSegments * 100).round();
    }
    return 0;
  }

  /// 已下/总量成对格式化（同单位，总量在 MB 前）：128.5/794 MB。
  /// 直连按 content-length；HLS 总长未知按分段均速估算；都无从估算只显示已下。
  String get _bytesLine {
    var total = item.totalBytes;
    if (total <= 0 && item.totalSegments > 0 && item.doneSegments > 0) {
      total = (item.receivedBytes / item.doneSegments * item.totalSegments)
          .round();
    }
    if (total <= 0) return formatBytes(item.receivedBytes);
    final r = item.receivedBytes;
    if (total < 1024) return '$r/$total B';
    if (total < 1024 * 1024) {
      return '${(r / 1024).toStringAsFixed(1)}/${(total / 1024).toStringAsFixed(1)} KB';
    }
    return '${(r / 1048576).toStringAsFixed(1)}/${(total / 1048576).toStringAsFixed(1)} MB';
  }

  String _statusLine(BuildContext context) {
    switch (DownloadStatus.parse(item.status)) {
      case DownloadStatus.queued:
        return FlutterI18n.translate(context, 'downloads.stateQueued');
      case DownloadStatus.downloading:
        return '$_pct% · $_bytesLine';
      case DownloadStatus.paused:
        // 暂停保留进度信息（置灰展示），「已暂停」缀在最后。
        return '$_pct% · $_bytesLine · '
            '${FlutterI18n.translate(context, 'downloads.statePaused')}';
      case DownloadStatus.failed:
        // 错误文案分层（D5）：友好建议上界面，原始错误留在日志/数据库。
        return item.errorMsg.isEmpty
            ? FlutterI18n.translate(context, 'downloads.stateFailed')
            : '${FlutterI18n.translate(context, 'downloads.stateFailed')} · '
                  '${friendlyError(context, item.errorMsg)}';
      case DownloadStatus.done:
        return FlutterI18n.translate(
          context,
          'downloads.stateDone',
          translationParams: {'size': formatBytes(item.receivedBytes)},
        );
    }
  }

  void _playLocal(BuildContext context) {
    // src 占位传来源包名：本地文件分支在查插件前就返回，src 不会被使用。
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.downloads}${item.id}';
    context.push(
      playerLocation(
        ep: item.localPath,
        src: item.sourcePackage,
        title: item.title,
        bangumi: item.bangumiUrl,
        cover: item.cover,
        htag: heroTag,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final manager = ref.read(downloadManagerProvider.notifier);
    // 半成品试播：起下即落 localPath，有路径且有字节即可播（ts 可播到断点）。
    final canPlay = item.localPath.isNotEmpty && item.receivedBytes > 0;

    final (statusColor, trailing, onTap) = switch (DownloadStatus.parse(
      item.status,
    )) {
      DownloadStatus.downloading => (
        cs.primary,
        IconButton(
          icon: Icon(Icons.pause, color: cs.primary),
          onPressed: () => manager.pause(item.id),
        ),
        canPlay ? () => _playLocal(context) : null,
      ),
      DownloadStatus.queued => (
        cs.primary,
        IconButton(
          icon: Icon(Icons.pause, color: cs.primary),
          onPressed: () => manager.pause(item.id),
        ),
        null,
      ),
      DownloadStatus.paused => (
        cs.onSurface.withValues(alpha: 0.65),
        IconButton(
          icon: Icon(Icons.play_arrow, color: cs.primary),
          onPressed: () => manager.retry(item.id),
        ),
        // 有半成品点行试播（续下走右侧 ▶ 钮）；没有则点行即续下。
        canPlay ? () => _playLocal(context) : () => manager.retry(item.id),
      ),
      DownloadStatus.failed => (
        AppTokens.danger,
        IconButton(
          tooltip: FlutterI18n.translate(context, 'common.retry'),
          // 失败态与暂停续播区分：刷新箭头明确表示重新尝试。
          icon: Icon(Icons.refresh, color: cs.primary),
          onPressed: () => manager.retry(item.id),
        ),
        canPlay ? () => _playLocal(context) : () => manager.retry(item.id),
      ),
      DownloadStatus.done => (
        cs.onSurface.withValues(alpha: 0.65),
        IconButton(
          icon: Icon(Icons.play_circle_outline, color: cs.primary),
          onPressed: () => _playLocal(context),
        ),
        () => _playLocal(context),
      ),
    };

    return InkWell(
      onTap: onTap,
      child: Container(
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.space3),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        ),
        child: Row(
          children: [
            _Cover(
              url: item.cover,
              heroTag: item.cover.isEmpty
                  ? ''
                  : '${HeroTagPrefixes.downloads}${item.id}',
            ),
            const SizedBox(width: AppTokens.space3),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.episodeTitle.isEmpty
                        ? item.title
                        : '${item.title} · ${item.episodeTitle}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.sourcePackage,
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  // 下载中与已暂停都展示进度条；暂停态整体置灰（进度信息保留）。
                  if (DownloadStatus.parse(item.status) ==
                          DownloadStatus.downloading ||
                      DownloadStatus.parse(item.status) ==
                          DownloadStatus.paused) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        // 总长已知按字节；HLS 按分段；都未知走不确定态。
                        value: item.totalBytes > 0
                            ? (item.receivedBytes / item.totalBytes).clamp(
                                0.0,
                                1.0,
                              )
                            : item.totalSegments > 0
                            ? (item.doneSegments / item.totalSegments).clamp(
                                0.0,
                                1.0,
                              )
                            : null,
                        minHeight: 4,
                        backgroundColor: Theme.of(context).dividerColor,
                        valueColor: AlwaysStoppedAnimation(
                          DownloadStatus.parse(item.status) ==
                                  DownloadStatus.paused
                              ? cs.onSurface.withValues(alpha: 0.35)
                              : cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                  ] else
                    const SizedBox(height: 6),
                  Text(
                    _statusLine(context),
                    style: TextStyle(fontSize: 12, color: statusColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url, this.heroTag = ''});

  final String url;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const width = 56.0;
    const height = 76.0;
    if (url.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: cs.onSurface.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(AppTokens.space2),
        ),
        child: Icon(
          Icons.play_circle_outline,
          size: 24,
          color: cs.onSurface.withValues(alpha: 0.45),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.space2),
      child: HeroCover(
        tag: heroTag,
        child: AdaptiveCover(url: url, width: width, height: height),
      ),
    );
  }
}
