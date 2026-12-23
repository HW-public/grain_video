import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart' hide LogEntry;
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/swipe_delete_tile.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/routes.dart';
import 'package:grain_video/features/extensions/widgets/plugin_log_sheet.dart';
import 'package:grain_video/features/extensions/widgets/plugin_tile.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 扩展管理（Figma 27:210 范式）：
/// 副标题计数 → 平铺条目卡（无站点分组、无「设置 ›」）→
/// 有更新行内「更新」药丸（进入页面静默检查）→ 左滑删除（确认弹窗）→
/// 列表下「左滑扩展可删除」提示 → 底部居中安装按钮（Figma 320:13502，280×48）。
class ExtensionsPage extends ConsumerStatefulWidget {
  const ExtensionsPage({super.key});

  @override
  ConsumerState<ExtensionsPage> createState() => _ExtensionsPageState();
}

class _ExtensionsPageState extends ConsumerState<ExtensionsPage> {
  @override
  void initState() {
    super.initState();
    // 进入页面静默检查一次更新，供行内药丸/可更新状态展示。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 跨 await 提前捕获文案，失败给非阻断提示（离线时
      // 用户进页至少知道「检查更新失败」，不是零反馈）。
      final failedText = FlutterI18n.translate(
        context,
        'extensions.checkUpdatesFailed',
      );
      final updates = ref.read(pendingUpdatesProvider.notifier);
      unawaited(() async {
        final ok = await updates.refresh();
        if (ok || !mounted) return;
        showAppToast(context, failedText, icon: Icons.error_outline);
      }());
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(pluginManagerProvider);
    final pending = ref.watch(pendingUpdatesProvider);
    final controller = ref.watch(extensionsControllerProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'nav.extensions')),
        actions: [
          IconButton(
            tooltip: FlutterI18n.translate(context, 'extensions.reload'),
            icon: const Icon(Icons.refresh),
            onPressed: () => _reloadAll(context),
          ),
        ],
      ),
      body: entries.isEmpty
          ? _emptyBody(context)
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space4,
                AppTokens.space2,
                AppTokens.space4,
                AppTokens.space6,
              ),
              children: [
                _summaryBar(entries),
                const SizedBox(height: AppTokens.space3),
                for (final entry in entries) ...[
                  SwipeDeleteTile(
                    confirmTitleKey: 'extensions.delete',
                    confirmHintKey: 'extensions.deleteHint',
                    labelKey: 'extensions.delete',
                    child: PluginTile(
                      entry: entry,
                      release: pending[entry.info.package],
                      onTap: () => PluginLogSheet.show(
                        context,
                        site: siteOfEntry(entry),
                        logs: controller.logsOf(entry),
                      ),
                      onUpdate: () async {
                        final release = pending[entry.info.package];
                        if (release == null) return;
                        // 跨 await 的状态与文案提前捕获：更新期间用户可能
                        // 退出页面，之后再 ref.read / 用 context 会抛
                        // 「Using ref when a widget is unmounted」。
                        final updates = ref.read(
                          pendingUpdatesProvider.notifier,
                        );
                        final installedPrefix = FlutterI18n.translate(
                          context,
                          'extensions.installed',
                        );
                        await _run(
                          context,
                          () async {
                            await controller.install(release);
                            // 先乐观移除该条目的「可更新」标记，按钮立即
                            // 复位（K-10）；清单重算异步进行，不阻塞提示。
                            updates.remove(release.package);
                            unawaited(updates.refresh());
                            if (!context.mounted) return;
                            _toast(
                              context,
                              '$installedPrefix: ${release.version}',
                            );
                          },
                          errorPrefix: FlutterI18n.translate(
                            context,
                            'extensions.updateFailed',
                          ),
                        );
                      },
                    ),
                    onDelete: () => _run(context, () async {
                      await controller.remove(entry);
                      if (!context.mounted) return;
                      _toast(
                        context,
                        FlutterI18n.translate(context, 'extensions.removed'),
                      );
                    }),
                  ),
                  const SizedBox(height: AppTokens.space2),
                ],
                Padding(
                  padding: const EdgeInsets.only(
                    top: AppTokens.space2,
                    left: AppTokens.space1,
                  ),
                  child: Text(
                    FlutterI18n.translate(context, 'extensions.swipeToDelete'),
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.space4,
            vertical: 26,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.primary,
                    foregroundColor: AppTokens.textPrimary,
                    minimumSize: const Size(280, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppTokens.radiusButton,
                      ),
                    ),
                  ),
                  onPressed: () => context.push(ExtensionsRoutes.repo),
                  child: Text(
                    FlutterI18n.translate(context, 'extensions.installButton'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTokens.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 17 / 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _summaryBar(List<PluginEntry> entries) {
    final sites = entries.map(siteOfEntry).toSet();
    return Builder(
      builder: (context) {
        return Text(
          FlutterI18n.translate(
            context,
            'extensions.summary',
            translationParams: {
              'count': '${entries.length}',
              'sites': '${sites.length}',
            },
          ),
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.65),
          ),
        );
      },
    );
  }

  /// 空态：区分「装载失败」与「未安装任何扩展」——有 .wasm 但全部没装上
  /// 时不能显示「还没有安装插件」（用户以为要重新导入）。
  Widget _emptyBody(BuildContext context) {
    // 全部装载失败时空表状态不变，失败数走独立通知通道重建空态。
    return ValueListenableBuilder<int>(
      valueListenable: ref
          .read(pluginManagerProvider.notifier)
          .loadFailureCount,
      builder: (context, failures, _) {
        if (failures <= 0) {
          return EmptyState(
            icon: Icons.extension_outlined,
            message: FlutterI18n.translate(context, 'extensions.empty'),
          );
        }
        final cs = Theme.of(context).colorScheme;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.extension_off_outlined, size: 48, color: cs.error),
                const SizedBox(height: 12),
                Text(
                  FlutterI18n.translate(
                    context,
                    'extensions.loadFailed',
                    translationParams: {'count': '$failures'},
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  FlutterI18n.translate(context, 'extensions.loadFailedHint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: cs.outline),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      // 运行日志是「我的」二级页；扩展页只压栈导航。
                      onPressed: () => context.push(AppRoutes.meLogs),
                      child: Text(
                        FlutterI18n.translate(context, 'extensions.viewLogs'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () => _reloadAll(context),
                      child: Text(
                        FlutterI18n.translate(context, 'extensions.retryLoad'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 重新扫描安装目录 + 静默检查更新，并按 `lastLoadFailures` 反馈结果。
  Future<void> _reloadAll(BuildContext context) async {
    final reloadedText = FlutterI18n.translate(context, 'extensions.reloaded');
    final controller = ref.read(extensionsControllerProvider);
    // 跨 await 的文案：提前捕获翻译函数，避免 async gap 用 context。
    String partialText(int count) => FlutterI18n.translate(
      context,
      'extensions.reloadPartial',
      translationParams: {'count': '$count'},
    );
    String errorText(Object e) => friendlyError(context, e);
    var failed = 0;
    var isError = false;
    String message;
    try {
      await controller.reload();
      // 更新检查失败不阻断扫描结果提示（离线时仍要看到「已重新扫描」）。
      await ref.read(pendingUpdatesProvider.notifier).refresh();
      if (!context.mounted) return;
      failed = ref.read(pluginManagerProvider.notifier).lastLoadFailures;
      message = failed > 0 ? partialText(failed) : reloadedText;
    } on Object catch (e) {
      AppLogger.w(LogTag.extensions, 'reload failed', e);
      if (!context.mounted) return;
      isError = true;
      message = errorText(e);
    }
    if (!context.mounted) return;
    showAppToast(
      context,
      message,
      icon: isError
          ? Icons.error_outline
          : failed > 0
          ? Icons.info_outline
          : Icons.check_circle_outline,
    );
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? errorPrefix,
  }) async {
    // 跨 await 的错误文案：提前捕获翻译函数，避免 async gap 用 context。
    String errorText(Object e) => friendlyError(context, e);
    final prefix =
        errorPrefix ?? FlutterI18n.translate(context, 'common.retry');
    try {
      await action();
    } on Object catch (e) {
      AppLogger.w(LogTag.extensions, 'action failed ($prefix)', e);
      if (!context.mounted) return;
      _toast(context, '$prefix: ${errorText(e)}', error: true);
    }
  }

  void _toast(BuildContext context, String message, {bool error = false}) {
    if (!context.mounted) return;
    showAppToast(
      context,
      message,
      icon: error ? Icons.error_outline : Icons.check_circle_outline,
    );
  }
}
