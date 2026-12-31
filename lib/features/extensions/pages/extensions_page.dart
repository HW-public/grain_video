import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/swipe_delete_tile.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_updater.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/providers/manifest_update_state.dart';
import 'package:grain_video/features/extensions/routes.dart';
import 'package:grain_video/features/extensions/widgets/plugin_icon.dart';
import 'package:grain_video/features/extensions/widgets/plugin_tile.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 扩展管理：
/// - 手机 / 竖屏：按 Figma `27:210` 范式单列条目卡；
/// - 平板横屏（非手机且宽 ≥ 840 横屏）：按 `301:1639` `iPad扩展管理-横屏`
///   双列卡片（图标 + 名称 / 域名 / 版本三行，行内「更新」药丸），
///   顶部返回 + 刷新、底部 400×48 居中安装按钮。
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

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  Future<void> _onUpdateEntry(BuildContext context, String package) async {
    final release = ref.read(pendingUpdatesProvider).pending[package];
    if (release == null) return;
    final controller = ref.read(extensionsControllerProvider);
    final updates = ref.read(pendingUpdatesProvider.notifier);
    // 跨 await 的状态与文案提前捕获：更新期间用户可能退出页面，
    // 之后再 ref.read / 用 context 会抛 unmounted 异常。
    final installedPrefix = FlutterI18n.translate(
      context,
      'extensions.installed',
    );
    await _run(
      context,
      () async {
        await controller.install(release);
        // 先乐观移除该条目的「可更新」标记，按钮立即复位（K-10）；
        // 清单重算异步进行，不阻塞提示。
        updates.remove(release.package);
        unawaited(updates.refresh());
        if (!context.mounted) return;
        _toast(context, '$installedPrefix: ${release.version}');
      },
      errorPrefix: FlutterI18n.translate(context, 'extensions.updateFailed'),
    );
  }

  /// 已下架插件的「卸载」：弹危险确认框（Figma 616:96 / 616:158 / 616:224），
  /// 确认后走与删除一致的 removePlugin（释放实例 + 删文件 + 同步状态）。
  Future<void> _onUninstallEntry(
    BuildContext context,
    PluginEntry entry,
    ExtensionsController controller,
  ) async {
    final ok = await showAppConfirmDialog(
      context,
      title: FlutterI18n.translate(context, 'extensions.uninstallTitle'),
      message: FlutterI18n.translate(
        context,
        'extensions.uninstallHint',
        translationParams: {'name': entry.info.name},
      ),
      cancelLabel: FlutterI18n.translate(context, 'common.cancel'),
      confirmLabel: FlutterI18n.translate(
        context,
        'extensions.uninstallConfirm',
      ),
      danger: true,
    );
    if (ok != true || !context.mounted) return;
    await _onDeleteEntry(context, entry, controller);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(pluginManagerProvider);
    final pending = ref.watch(pendingUpdatesProvider);
    final controller = ref.watch(extensionsControllerProvider);
    final cs = Theme.of(context).colorScheme;

    if (_isTabletLandscape(context)) {
      return _buildLandscape(context, entries, pending, controller, cs);
    }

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
                      release: pending.pending[entry.info.package],
                      delisted: pending.delisted.containsKey(
                        entry.info.package,
                      ),
                      onUpdate: () =>
                          _onUpdateEntry(context, entry.info.package),
                      onUninstall: () =>
                          _onUninstallEntry(context, entry, controller),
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

  /// 平板横屏正文（Figma `301:1639`）：透明顶栏 + 副标题 → 2 列 561:561 卡 →
  /// 左滑提示；底部居中 400×48「＋ 安装扩展 / 浏览仓库」。
  Widget _buildLandscape(
    BuildContext context,
    List<PluginEntry> entries,
    ManifestUpdateState pending,
    ExtensionsController controller,
    ColorScheme cs,
  ) {
    final muted = cs.brightness == Brightness.dark
        ? cs.onSurface.withValues(alpha: 0.55)
        : const Color(0xFF9C93A1);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 4,
        title: Text(
          FlutterI18n.translate(context, 'me.extensions'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        actions: [
          IconButton(
            tooltip: FlutterI18n.translate(context, 'extensions.reload'),
            icon: const Icon(Icons.refresh),
            onPressed: () => _reloadAll(context),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: entries.isEmpty
          ? _emptyBody(context)
          : ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              children: [
                Text(
                  FlutterI18n.translate(
                    context,
                    'extensions.summary',
                    translationParams: {
                      'count': '${entries.length}',
                      'sites': '${entries.map(siteOfEntry).toSet().length}',
                    },
                  ),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 13),
                for (var i = 0; i < entries.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _landscapeTile(
                          context,
                          entries[i],
                          i,
                          pending,
                          controller,
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: i + 1 < entries.length
                            ? _landscapeTile(
                                context,
                                entries[i + 1],
                                i + 1,
                                pending,
                                controller,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  FlutterI18n.translate(context, 'extensions.swipeToDelete'),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 24),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.primary,
                    foregroundColor: AppTokens.textPrimary,
                    minimumSize: const Size(400, 48),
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

  Widget _landscapeTile(
    BuildContext context,
    PluginEntry entry,
    int index,
    ManifestUpdateState pending,
    ExtensionsController controller,
  ) {
    final package = entry.info.package;
    return SwipeDeleteTile(
      key: ValueKey('swipe:$package'),
      confirmTitleKey: 'extensions.delete',
      confirmHintKey: 'extensions.deleteHint',
      labelKey: 'extensions.delete',
      child: _LandscapePluginCard(
        key: ValueKey(package),
        entry: entry,
        release: pending.pending[package],
        delisted: pending.delisted.containsKey(package),
        index: index,
        onUpdate: () => _onUpdateEntry(context, package),
        onUninstall: () => _onUninstallEntry(context, entry, controller),
      ),
      onDelete: () => _onDeleteEntry(context, entry, controller),
    );
  }

  Future<void> _onDeleteEntry(
    BuildContext context,
    PluginEntry entry,
    ExtensionsController controller,
  ) async {
    await _run(context, () async {
      await controller.remove(entry);
      if (!context.mounted) return;
      _toast(context, FlutterI18n.translate(context, 'extensions.removed'));
    });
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

const _tilePalette = <(Color, Color)>[
  (Color(0xFF9CE4B4), Color(0xFF202726)),
  (Color(0xFF6CE5B0), Color(0xFF202726)),
  (Color(0xFF45AB66), Color(0xFFFFFFFF)),
  (Color(0xFF2FAE7E), Color(0xFFFFFFFF)),
  (Color(0xFFD5F5E7), Color(0xFF202726)),
];

/// 横屏插件卡（Figma `301:1639`）：80 高 rx12，左 44 圆角图标，
/// 名称 14/600 → 域名 11.5 → 版本行（`vX · 最新` 或 `vA → vB 可更新`），
/// 右侧 80×36 全圆角描边「更新」药丸（有更新时显示）。
/// 已下架插件版本行变珊瑚红「vX · 已下架」，右侧换成红色描边「卸载」药丸
/// （Figma 614:90 / 614:92；桌面宽同样走此卡片，规格 64×28 记偏离）。
class _LandscapePluginCard extends StatefulWidget {
  const _LandscapePluginCard({
    super.key,
    required this.entry,
    required this.release,
    this.delisted = false,
    required this.index,
    required this.onUpdate,
    this.onUninstall,
  });

  final PluginEntry entry;
  final PluginRelease? release;

  /// 清单已下架该插件。
  final bool delisted;
  final int index;
  final Future<void> Function() onUpdate;

  /// 下架插件点「卸载」：弹二次确认并删除（由页面注入）。
  final Future<void> Function()? onUninstall;

  @override
  State<_LandscapePluginCard> createState() => _LandscapePluginCardState();
}

class _LandscapePluginCardState extends State<_LandscapePluginCard> {
  var _updating = false;

  Future<void> _tapUpdate() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await widget.onUpdate();
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final muted = dark
        ? cs.onSurface.withValues(alpha: 0.55)
        : const Color(0xFF9C93A1);
    final deepGreen = dark ? cs.primary : const Color(0xFF1F9E6E);
    final palette = _tilePalette[widget.index % _tilePalette.length];
    final version = widget.entry.info.version;
    final delisted = widget.delisted;
    final release = delisted ? null : widget.release;
    final danger = AppTokens.danger;
    final String verText;
    if (delisted) {
      final label = FlutterI18n.translate(context, 'extensions.delisted');
      verText = version.trim().isEmpty
          ? label
          : '${PluginUpdater.displayVersion(version)} · $label';
    } else if (release != null) {
      verText = FlutterI18n.translate(
        context,
        'extensions.updatable',
        translationParams: {
          'from': PluginUpdater.displayVersion(version),
          'to': PluginUpdater.displayVersion(release.version),
        },
      );
    } else if (version.trim().isEmpty) {
      verText = FlutterI18n.translate(context, 'extensions.versionUnknown');
    } else {
      verText =
          '${PluginUpdater.displayVersion(version)} · '
          '${FlutterI18n.translate(context, 'extensions.latest')}';
    }

    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 80,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              PluginIcon(
                iconUrl: widget.entry.info.icon,
                fallback: Icons.extension,
                size: 44,
                fallbackColor: palette.$1,
                iconColor: palette.$2,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.entry.info.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 17 / 14,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      siteOfEntry(widget.entry),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 14 / 11.5,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      verText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 14 / 11.5,
                        fontWeight: delisted || release != null
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: delisted
                            ? danger
                            : release != null
                            ? deepGreen
                            : muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (delisted) ...[
                const SizedBox(width: 12),
                Material(
                  color: cs.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: danger, width: 1.5),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onUninstall,
                    child: SizedBox(
                      width: 80,
                      height: 36,
                      child: Center(
                        child: Text(
                          FlutterI18n.translate(
                            context,
                            'extensions.uninstall',
                          ),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: danger,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ] else if (release != null) ...[
                const SizedBox(width: 12),
                Material(
                  color: cs.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: cs.primary),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _updating ? null : _tapUpdate,
                    child: SizedBox(
                      width: 80,
                      height: 36,
                      child: Center(
                        child: _updating
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: deepGreen,
                                ),
                              )
                            : Text(
                                FlutterI18n.translate(
                                  context,
                                  'extensions.update',
                                ),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: deepGreen,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
