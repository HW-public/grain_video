import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_updater.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/widgets/plugin_icon.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 扩展仓库（Figma 131:146 范式）：搜索 pill + 仓库清单卡
/// （icon 48/名称/作者·版本/右侧状态药丸：安装/更新/已安装/安装中）。
///
/// 帧内分类 chips 与评分/简介行未实现——清单 manifest 无分类/评分/简介
/// 字段（记偏离）；搜索按名称/包名/站点过滤为真功能。
class ExtensionsRepoPage extends ConsumerStatefulWidget {
  const ExtensionsRepoPage({super.key});

  @override
  ConsumerState<ExtensionsRepoPage> createState() => _ExtensionsRepoPageState();
}

class _ExtensionsRepoPageState extends ConsumerState<ExtensionsRepoPage> {
  /// 搜索关键词。挂在 TextEditingController 上，× 清空才能同步回输入框
  /// 文本（只改 ValueNotifier 的话输入框内容会残留）。
  final _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _install(PluginRelease release) async {
    final controller = ref.read(extensionsControllerProvider);
    final installedPrefix = FlutterI18n.translate(
      context,
      'extensions.installed',
    );
    final failedPrefix = FlutterI18n.translate(
      context,
      'extensions.updateFailed',
    );
    // 跨 await 的错误文案：提前捕获翻译函数，避免 async gap 直接
    // 使用 context（use_build_context_synchronously）。
    String errorText(Object e) => friendlyError(context, e);
    String message;
    var failed = false;
    try {
      await controller.install(release);
      // 不 invalidate 任何 provider：清单与已安装状态都不变（安装本身已在
      // 管理器内 _sync 更新），而 invalidate(pluginManagerProvider) 会先
      // 回到空表再异步装载，已安装徽标会闪回「安装」一下。
      //
      // 待更新表先乐观移除该条目、再异步重算（K-10）：清单刷新有几十秒
      // 预算，安装已成功时按钮必须立刻复位；refresh 内部自带 catch，稍后
      // 完成时该条目自然消失。
      final updates = ref.read(pendingUpdatesProvider.notifier);
      updates.remove(release.package);
      unawaited(updates.refresh());
      message =
          '$installedPrefix: '
          '${PluginUpdater.displayVersion(release.version)}';
    } catch (e) {
      failed = true;
      message = '$failedPrefix: ${errorText(e)}';
    }
    if (!mounted) return;
    showAppToast(
      context,
      message,
      icon: failed ? Icons.error_outline : Icons.check_circle_outline,
    );
  }

  /// 下拉刷新：重拉清单并重算待更新表（安装状态随 pluginManagerProvider 走）。
  /// RefreshIndicator 不消费 onRefresh 的错误，这里兜底避免未捕获异步异常；
  /// 失败本身由 AsyncView 的错误态呈现。
  Future<void> _refresh() async {
    try {
      // useResult：刷新结果不需要，但需「使用」返回值（unused_result）。
      final _ = await ref.refresh(repoManifestProvider.future);
      await ref.read(pendingUpdatesProvider.notifier).refresh();
    } on Object catch (e) {
      AppLogger.w(LogTag.extensions, 'repo refresh failed', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manifest = ref.watch(repoManifestProvider);
    final installed = ref.watch(pluginManagerProvider);
    final pending = ref.watch(pendingUpdatesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'extensions.repoTitle')),
      ),
      body: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _queryController,
        // 搜索框与列表都要读关键词，必须由同一个 builder 包住：
        // 只包搜索框时列表读的是裸值，打字不会触发重建（搜索结果不更新）。
        builder: (context, value, _) {
          final query = value.text;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.space4,
                  AppTokens.space2,
                  AppTokens.space4,
                  AppTokens.space3,
                ),
                // 与搜索页 .searchbar 同范式：白底 pill 高 44、圆角 22、
                // 无描边无阴影，边框交给默认 InputDecoration 会显脏。
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: AppTokens.space4),
                        child: Icon(
                          Icons.search,
                          size: 18,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.45),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _queryController,
                          textInputAction: TextInputAction.search,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.65),
                          ),
                          cursorColor: Theme.of(context).colorScheme.primary,
                          cursorWidth: 2,
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppTokens.space2,
                            ),
                            border: InputBorder.none,
                            hintText: FlutterI18n.translate(
                              context,
                              'extensions.repoSearchHint',
                            ),
                            hintStyle: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                        ),
                      ),
                      // 有内容时显示清除 ×（实时过滤，无需提交按钮）。
                      if (query.isNotEmpty)
                        GestureDetector(
                          onTap: _queryController.clear,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTokens.space2,
                            ),
                            child: Icon(
                              Icons.cancel,
                              size: 16,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurface.withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      const SizedBox(width: AppTokens.space2),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: Theme.of(context).colorScheme.primary,
                  onRefresh: _refresh,
                  child: AsyncView<List<PluginRelease>>(
                    value: manifest,
                    // 清单加载失败（镜像全不可达/离线）可就地重试，不用退出重进。
                    onRetry: () => ref.invalidate(repoManifestProvider),
                    builder: (context, releases) {
                      final keyword = query.trim().toLowerCase();
                      final visible = keyword.isEmpty
                          ? releases
                          : releases
                                .where(
                                  (r) =>
                                      r.name.toLowerCase().contains(keyword) ||
                                      r.package.toLowerCase().contains(
                                        keyword,
                                      ) ||
                                      r.site.toLowerCase().contains(keyword),
                                )
                                .toList();
                      if (visible.isEmpty) {
                        // 空态也要能下拉刷新，故包一层可滚动容器。
                        return ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.5,
                              child: EmptyState(
                                icon: Icons.inventory_2_outlined,
                                message: FlutterI18n.translate(
                                  context,
                                  'extensions.repoEmpty',
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      final installedPkgs = installed
                          .map((e) => e.info.package)
                          .toSet();
                      return ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.space4,
                          0,
                          AppTokens.space4,
                          AppTokens.space6,
                        ),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppTokens.space3),
                        itemBuilder: (context, index) {
                          final release = visible[index];
                          final isInstalled = installedPkgs.contains(
                            release.package,
                          );
                          return _RepoCard(
                            release: release,
                            installed: isInstalled,
                            // pendingUpdates 含未安装项：只有已安装才算可更新。
                            updatable:
                                isInstalled &&
                                pending.containsKey(release.package),
                            onInstall: () => _install(release),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 仓库卡（帧 131:168 范式）：白 r12 高 96，icon 48 r12（品牌绿按包名哈希），
/// 名称 14/600 + 站点·版本 12 muted，右侧 80×36 r999 状态药丸。
class _RepoCard extends StatefulWidget {
  const _RepoCard({
    required this.release,
    required this.installed,
    required this.updatable,
    required this.onInstall,
  });

  final PluginRelease release;

  /// 同包名已安装（任意版本）。
  final bool installed;

  /// 已安装且清单版本更高。
  final bool updatable;
  final Future<void> Function() onInstall;

  @override
  State<_RepoCard> createState() => _RepoCardState();
}

class _RepoCardState extends State<_RepoCard> {
  var _installing = false;

  /// 安装已成功、正等父列表把 `installed` 传下来的过渡态。
  ///
  /// 直接把 `_installing` 置 false 会先渲染一帧「安装」按钮，下一帧才
  /// 变成「已安装」——用户看到的就是一下闪烁。这里保持转圈直到父级
  /// props 更新，期间不回退。
  var _installedPending = false;
  Timer? _pendingGuard;

  static const _iconColors = [
    Color(0xFF9CE4B4),
    Color(0xFF6CE5B0),
    Color(0xFF45AB66),
    Color(0xFF2FAE7E),
  ];

  Color get _iconColor {
    final pkg = widget.release.package;
    var hash = 0;
    for (final code in pkg.codeUnits) {
      hash = (hash + code) % _iconColors.length;
    }
    return _iconColors[hash];
  }

  Future<void> _tap() async {
    // 同一帧内的双击会各触发一次 _tap（重建还没发生），必须显式挡住，
    // 否则会并发下载同一份 wasm 并互相覆盖安装。
    if (_installing) return;
    setState(() => _installing = true);
    var ok = false;
    try {
      await widget.onInstall();
      ok = true;
    } finally {
      if (mounted) {
        setState(() {
          _installing = false;
          // 成功时保持转圈，等父级把 installed=true 传下来。
          _installedPending = ok && !widget.installed;
        });
        if (_installedPending) {
          // 父级若因任何原因没更新 props（例如该包从清单里消失），
          // 兜底放开，避免永久转圈。
          _pendingGuard?.cancel();
          _pendingGuard = Timer(const Duration(seconds: 2), () {
            if (mounted && _installedPending) {
              setState(() => _installedPending = false);
            }
          });
        }
      }
    }
  }

  @override
  void didUpdateWidget(_RepoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父级已确认安装完成（或该包已不在清单里），撤销过渡态。
    if (_installedPending && widget.installed) {
      _pendingGuard?.cancel();
      _installedPending = false;
    }
  }

  @override
  void dispose() {
    _pendingGuard?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4 - 4),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      child: Row(
        children: [
          PluginIcon(
            iconUrl: release.icon,
            fallback: Icons.extension_outlined,
            size: 40,
            fallbackColor: _iconColor,
            iconColor: Colors.white,
          ),
          const SizedBox(width: AppTokens.space3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  release.name.isEmpty ? release.package : release.name,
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
                  '${release.site.isEmpty ? release.package : release.site} · '
                  '${PluginUpdater.displayVersion(release.version)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurface.withValues(alpha: 0.65),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _buildButton(),
        ],
      ),
    );
  }

  /// 状态药丸：安装中(转圈) > 更新(主色描边) > 已安装(灰底) > 安装(主色底)。
  Widget _buildButton() {
    final cs = Theme.of(context).colorScheme;
    // 成功后的过渡帧也保持转圈：避免「安装 → 已安装」之间闪一帧按钮。
    if (_installing || _installedPending) {
      return const SizedBox(
        width: 80,
        height: 36,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (widget.updatable) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.primary,
          side: BorderSide(color: cs.primary),
          minimumSize: const Size(80, 36),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusChip),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: _tap,
        child: Text(
          FlutterI18n.translate(context, 'extensions.update'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      );
    }
    if (widget.installed) {
      return Container(
        width: 80,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: cs.onSurface.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
        ),
        child: Text(
          FlutterI18n.translate(context, 'extensions.installedBadge'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: cs.onSurface.withValues(alpha: 0.65),
          ),
        ),
      );
    }
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: cs.primary,
        minimumSize: const Size(80, 36),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: _tap,
      child: Text(
        FlutterI18n.translate(context, 'extensions.install'),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}
