import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';
import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/settings/proxy_setting.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/download_gateway.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/utils/date_format.dart';

/// 平板横屏「我的」双栏正文（Figma `286:1021` `iPad我的-横屏`）：
/// 顶部通栏资料卡 → 左栏（「数据概览」统计卡 + 继续观看卡）/ 右栏（通用与设置 + 本地数据保护）。
///
/// 左侧悬浮胶囊由外壳挂载（内容区已从 x=120 起），这里不重复绘制；
/// 宽度按 416:618 弹性分配，紧凑行高并按可用高度分配下方卡片，使 1066×600
/// 等横屏窗口一屏放下；更矮窗口仍保留纵向滚动兜底。
class MeLandscapeBody extends ConsumerWidget {
  const MeLandscapeBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = AppUpdater.cachedVersion;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 576.0;
        final colsH = (availH - 16 - 84 - 12).clamp(412.0, 640.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 4, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 84, child: _ProfileCard()),
              const SizedBox(height: 12),
              SizedBox(
                height: colsH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Expanded(flex: 416, child: _LeftColumn()),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 618,
                      child: _RightColumn(
                        appVersion: version.isEmpty ? '' : 'v$version',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.keyName);

  final String keyName;

  @override
  Widget build(BuildContext context) {
    return Text(
      FlutterI18n.translate(context, keyName),
      style: TextStyle(
        fontSize: 15,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

const _deepGreen = Color(0xFF1F9E6E);
const _mintTint = Color(0xFFE5F8EF);
const _mutedText = Color(0xFF7C7C8F);

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final pluginCount = ref.watch(pluginManagerProvider).length;
    final storageBytes =
        (ref.watch(imageCacheSizeProvider).value ?? 0) +
        (ref.watch(apkCacheSizeProvider).value ?? 0) +
        (ref.watch(logCacheSizeProvider).value ?? 0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primary,
              shape: BoxShape.circle,
            ),
            child: const Text(
              '禾',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  FlutterI18n.translate(context, 'me.headerName'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _mintTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          FlutterI18n.translate(context, 'me.localAccountPill'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: _deepGreen,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        FlutterI18n.translate(
                          context,
                          'me.extHealthyHint',
                          translationParams: {'count': '$pluginCount'},
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _mutedText),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF4F2),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              FlutterI18n.translate(
                context,
                'me.storageUsagePill',
                translationParams: {'size': formatBytes(storageBytes)},
              ),
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LeftColumn extends StatelessWidget {
  const _LeftColumn();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('me.dataOverviewTitle'),
        const SizedBox(height: 8),
        const _StatsCard(),
        const SizedBox(height: 12),
        const _SectionLabel('me.continueWatchingTitle'),
        const SizedBox(height: 8),
        const Expanded(child: _ContinueWatchingCard()),
      ],
    );
  }
}

class _StatsCard extends ConsumerWidget {
  const _StatsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final favorites = ref.watch(favoritesListProvider);
    final history = ref.watch(watchHistoryListProvider);
    final rows = <_StatRowData>[
      _StatRowData(
        icon: Icons.star_outline,
        tileColor: const Color(0xFFFEF5E5),
        label: FlutterI18n.translate(context, 'me.favorites'),
        count: favorites.hasError ? null : (favorites.value?.length ?? 0),
        onTap: () => context.push(MeRoutes.favorites),
      ),
      _StatRowData(
        icon: Icons.history,
        tileColor: const Color(0xFFEAF4FD),
        label: FlutterI18n.translate(context, 'me.history'),
        count: history.hasError ? null : (history.value?.length ?? 0),
        onTap: () => context.push(MeRoutes.history),
      ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const _RowDivider(indent: 60),
            _StatRow(data: rows[i]),
          ],
          ValueListenableBuilder<int>(
            valueListenable: DownloadGateway.version,
            builder: (context, _, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _RowDivider(indent: 60),
                _StatRow(
                  data: _StatRowData(
                    icon: Icons.download_outlined,
                    tileColor: _mintTint,
                    label: FlutterI18n.translate(
                      context,
                      'me.offlineDownloadsLabel',
                    ),
                    count: DownloadGateway.count?.call(),
                    onTap: () => context.push(MeRoutes.downloads),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatRowData {
  const _StatRowData({
    required this.icon,
    required this.tileColor,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color tileColor;
  final String label;
  final int? count;
  final VoidCallback onTap;
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.data});

  final _StatRowData data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: data.onTap,
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 16),
          child: Row(
            children: [
              _IconTile(icon: data.icon, color: data.tileColor, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
              ),
              Text(
                data.count?.toString() ?? '—',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, size: 16, color: _mutedText),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContinueWatchingCard extends ConsumerWidget {
  const _ContinueWatchingCard();

  void _play(BuildContext context, WatchHistory item) {
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.continueWatching}${item.sourcePackage}:${item.cover}';
    pushOnce(
      context,
      playerLocation(
        ep: item.episodeUrl,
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
    final history = ref.watch(watchHistoryListProvider).value;
    final item = (history == null || history.isEmpty) ? null : history.first;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: item == null
          ? InkWell(
              onTap: () => context.push(MeRoutes.history),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history,
                      size: 32,
                      color: cs.onSurface.withValues(alpha: 0.3),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      FlutterI18n.translate(context, 'me.emptyHistoryTitle'),
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : _ContinueWatchingBody(
              item: item,
              onPlay: () => _play(context, item),
            ),
    );
  }
}

class _ContinueWatchingBody extends StatelessWidget {
  const _ContinueWatchingBody({required this.item, required this.onPlay});

  final WatchHistory item;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fraction = item.durationMs > 0
        ? (item.positionMs / item.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final percent = (fraction * 100).round();
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.continueWatching}${item.sourcePackage}:${item.cover}';
    return InkWell(
      onTap: onPlay,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, bc) {
                  final posterH = bc.maxHeight.isFinite ? bc.maxHeight : 160.0;
                  final posterW = (posterH * 0.75).clamp(60.0, 170.0);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: posterW,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: HeroCover(
                                tag: heroTag,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: item.cover.isEmpty
                                      ? ColoredBox(
                                          color: cs.surfaceContainerHighest,
                                          child: const Icon(
                                            Icons.movie_outlined,
                                            size: 32,
                                          ),
                                        )
                                      : AdaptiveCover(
                                          url: item.cover,
                                          width: posterW,
                                          height: posterH,
                                        ),
                                ),
                              ),
                            ),
                            if (item.episodeTitle.isNotEmpty)
                              Positioned(
                                left: 6,
                                bottom: 6,
                                right: 6,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.72,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.episodeTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            const Center(
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                size: 28,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.25,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                            Text(
                              '${item.episodeTitle} · ${item.sourcePackage}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.25,
                                color: cs.onSurface.withValues(alpha: 0.55),
                              ),
                            ),
                            Text(
                              '${formatPositionClock(item.positionMs)} / '
                              '${formatPositionClock(item.durationMs)}',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 11.5,
                                height: 1.25,
                                color: _mutedText,
                              ),
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: fraction,
                                minHeight: 5,
                                backgroundColor: const Color(0xFFE6EEEA),
                                valueColor: AlwaysStoppedAnimation(cs.primary),
                              ),
                            ),
                            Text(
                              FlutterI18n.translate(
                                context,
                                'me.watchedPercent',
                                translationParams: {'percent': '$percent'},
                              ),
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 11.5,
                                height: 1.25,
                                color: _mutedText,
                              ),
                            ),
                            Material(
                              color: cs.primary,
                              borderRadius: BorderRadius.circular(10),
                              child: InkWell(
                                onTap: onPlay,
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  height: 34,
                                  width: double.infinity,
                                  child: Center(
                                    child: Text(
                                      FlutterI18n.translate(
                                        context,
                                        'me.continuePlayBtn',
                                      ),
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1B2B24),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Divider(
              height: 1,
              thickness: 1,
              color: cs.onSurface.withValues(alpha: 0.08),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                FlutterI18n.translate(
                  context,
                  'me.lastWatchedHint',
                  translationParams: {
                    'time': formatPositionClock(item.positionMs),
                  },
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.3,
                  color: _mutedText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RightColumn extends ConsumerWidget {
  const _RightColumn({required this.appVersion});

  final String appVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pluginCount = ref.watch(pluginManagerProvider).length;
    final versionLine = FlutterI18n.translate(
      context,
      'me.aboutVersionLine',
      translationParams: {
        'name': FlutterI18n.translate(context, 'appTitle'),
        'version': appVersion,
      },
    );
    final rows = <_SettingRowData>[
      _SettingRowData(
        icon: Icons.extension_outlined,
        tileColor: const Color(0xFFF3F1FA),
        labelKey: 'me.extensions',
        value: FlutterI18n.translate(
          context,
          'me.extensionsCount',
          translationParams: {'count': '$pluginCount'},
        ),
        onTap: () => context.push(AppRoutes.extensions),
      ),
      _SettingRowData(
        icon: Icons.color_lens_outlined,
        tileColor: const Color(0xFFFCEEF2),
        labelKey: 'me.appearanceTitle',
        value: FlutterI18n.translate(
          context,
          'me.appearanceValue',
          translationParams: {
            'name': FlutterI18n.translate(
              context,
              ref.watch(paletteProvider).labelKey,
            ),
          },
        ),
        onTap: () => context.push(MeRoutes.settingsAppearance),
      ),
      _SettingRowData(
        icon: Icons.public,
        tileColor: const Color(0xFFEAF4FD),
        labelKey: 'me.proxyTitle',
        value: ref.watch(proxyProvider).active
            ? '${ref.watch(proxyProvider).host}:${ref.watch(proxyProvider).port}'
            : FlutterI18n.translate(context, 'me.proxyOff'),
        onTap: () => context.push(MeRoutes.settingsProxy),
      ),
      _SettingRowData(
        icon: Icons.cleaning_services_outlined,
        tileColor: _mintTint,
        labelKey: 'me.cacheTitle',
        value: ref
            .watch(imageCacheSizeProvider)
            .when(data: formatBytes, loading: () => '', error: (_, _) => '—'),
        onTap: () => context.push(MeRoutes.settingsCache),
      ),
      _SettingRowData(
        icon: Icons.description_outlined,
        tileColor: const Color(0xFFF3F1FA),
        labelKey: 'me.aboutLogs',
        value: FlutterI18n.translate(context, 'me.logsKeep7Days'),
        onTap: () => context.push(MeRoutes.logs),
      ),
      _SettingRowData(
        icon: Icons.info_outline,
        tileColor: const Color(0xFFEFF4F2),
        labelKey: 'me.about',
        value: versionLine,
        onTap: () => context.push(MeRoutes.about),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('me.generalSettingsTitle'),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const _RowDivider(indent: 60),
                _SettingRow(data: rows[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _PrivacyCard(appVersion: appVersion)),
      ],
    );
  }
}

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({required this.appVersion});

  final String appVersion;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: _mintTint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final tight = c.maxHeight < 104;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.shield_outlined,
                      size: 20,
                      color: _deepGreen,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          FlutterI18n.translate(context, 'me.privacyTitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: _deepGreen,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          FlutterI18n.translate(
                            context,
                            'me.privacyVersionLine',
                            translationParams: {
                              'name': FlutterI18n.translate(
                                context,
                                'appTitle',
                              ),
                              'version': appVersion,
                            },
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: _mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                FlutterI18n.translate(context, 'me.privacyDesc'),
                maxLines: tight ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: Color(0xFF5A6470),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SettingRowData {
  const _SettingRowData({
    required this.icon,
    required this.tileColor,
    required this.labelKey,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color tileColor;
  final String labelKey;
  final String value;
  final VoidCallback onTap;
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.data});

  final _SettingRowData data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: data.onTap,
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 16),
          child: Row(
            children: [
              _IconTile(icon: data.icon, color: data.tileColor, size: 34),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Text(
                  FlutterI18n.translate(context, data.labelKey),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 4,
                child: Text(
                  data.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 12.5, color: _mutedText),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, size: 16, color: _mutedText),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.color, this.size = 40});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size >= 40 ? 11 : 9),
      ),
      child: Icon(icon, size: size * 0.5, color: const Color(0xFF2D3A34)),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider({required this.indent});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent, right: 20),
      child: Container(
        height: 1,
        color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
      ),
    );
  }
}
