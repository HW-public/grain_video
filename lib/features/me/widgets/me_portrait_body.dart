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
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/download_gateway.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/utils/date_format.dart';

/// 「我的」竖屏正文：手机窄屏（宽 < 600）按 Figma `21:20`「我的」还原，
/// 平板竖屏按 `286:316` `iPad我的-竖屏` 还原：
/// 头像资料区（含本地胶囊、扩展源提示、存储占用胶囊）→ 「数据概览」三格统计卡
/// → 继续观看横卡 → 「通用与设置」6 行卡（含运行日志）→ 底部隐私说明。
class MePortraitBody extends ConsumerWidget {
  const MePortraitBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final pad = compact ? 16.0 : 24.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        pad,
        compact ? 12 : 16,
        pad,
        AppBottomNav.totalHeight,
      ),
      children: [
        const _Header(),
        SizedBox(height: compact ? 10 : 14),
        const _SectionTitle('me.dataOverviewTitle'),
        const SizedBox(height: 10),
        const _StatCardsRow(),
        SizedBox(height: compact ? 12 : 14),
        const _SectionTitle('me.continueWatchingTitle'),
        const SizedBox(height: 10),
        const _ContinueWatchingCard(),
        SizedBox(height: compact ? 12 : 24),
        const _SectionTitle('me.generalSettingsTitle'),
        const SizedBox(height: 10),
        _SettingsCard(
          appVersion: AppUpdater.cachedVersion.isEmpty
              ? ''
              : 'v${AppUpdater.cachedVersion}',
        ),
        SizedBox(height: compact ? 8 : 24),
        Text(
          FlutterI18n.translate(
            context,
            'me.portraitFootNote',
            translationParams: {
              'name': FlutterI18n.translate(context, 'appTitle'),
            },
          ),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 11 : 12, color: _mutedText),
        ),
      ],
    );
  }
}

const _deepGreen = Color(0xFF1F9E6E);
const _mintTint = Color(0xFFE5F8EF);
const _mutedText = Color(0xFF9C93A1);
const _subInk = Color(0xFF6E6373);

Color _cardBorder(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return cs.brightness == Brightness.dark
      ? cs.outlineVariant.withValues(alpha: 0.5)
      : const Color(0xFFE4EAE7);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.keyName);

  final String keyName;

  @override
  Widget build(BuildContext context) {
    return Text(
      FlutterI18n.translate(context, keyName),
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  Widget _avatar(BuildContext context, {double size = 72}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
      child: const Text(
        '禾',
        style: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _nameText(BuildContext context) {
    return Text(
      FlutterI18n.translate(context, 'me.headerName'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }

  Widget _localPill(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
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
    );
  }

  Widget _extHint(BuildContext context, WidgetRef ref) {
    final count = ref.watch(pluginManagerProvider).length;
    return Text(
      FlutterI18n.translate(
        context,
        'me.extHealthyHint',
        translationParams: {'count': '$count'},
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, color: _mutedText),
    );
  }

  Widget _storagePill(
    BuildContext context,
    WidgetRef ref, {
    bool compact = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final storageBytes =
        (ref.watch(imageCacheSizeProvider).value ?? 0) +
        (ref.watch(apkCacheSizeProvider).value ?? 0) +
        (ref.watch(logCacheSizeProvider).value ?? 0);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 16,
        vertical: compact ? 8 : 9,
      ),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _cardBorder(context)),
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
          color: cs.brightness == Brightness.dark ? cs.onSurface : _subInk,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _avatar(context),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _nameText(context),
                    const SizedBox(height: 7),
                    _localPill(context),
                    const SizedBox(height: 6),
                    _extHint(context, ref),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _storagePill(context, ref),
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _avatar(context, size: 64),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: _nameText(context)),
                      const SizedBox(width: 8),
                      _storagePill(context, ref, compact: true),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _localPill(context),
                  ),
                  const SizedBox(height: 6),
                  _extHint(context, ref),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatCardsRow extends ConsumerWidget {
  const _StatCardsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoritesListProvider);
    final history = ref.watch(watchHistoryListProvider);
    final cards = <_StatCardData>[
      _StatCardData(
        icon: Icons.star_outline,
        tileColor: const Color(0xFFFEF5E5),
        iconColor: const Color(0xFFC9821E),
        labelKey: 'me.favorites',
        count: favorites.hasError ? null : (favorites.value?.length ?? 0),
        onTap: () => context.push(MeRoutes.favorites),
      ),
      _StatCardData(
        icon: Icons.history,
        tileColor: const Color(0xFFEAF4FD),
        iconColor: const Color(0xFF3B82C4),
        labelKey: 'me.history',
        count: history.hasError ? null : (history.value?.length ?? 0),
        onTap: () => context.push(MeRoutes.history),
      ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 2; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: _StatCard(data: cards[i])),
        ],
        const SizedBox(width: 12),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: DownloadGateway.version,
            builder: (context, _, _) => _StatCard(
              data: _StatCardData(
                icon: Icons.download_outlined,
                tileColor: _mintTint,
                iconColor: _deepGreen,
                labelKey: 'me.offlineDownloadsLabel',
                count: DownloadGateway.count?.call(),
                onTap: () => context.push(MeRoutes.downloads),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatCardData {
  const _StatCardData({
    required this.icon,
    required this.tileColor,
    required this.iconColor,
    required this.labelKey,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color tileColor;
  final Color iconColor;
  final String labelKey;
  final int? count;
  final VoidCallback onTap;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.data});

  final _StatCardData data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: data.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _cardBorder(context)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final label = FlutterI18n.translate(context, data.labelKey);
              final countText = data.count?.toString() ?? '—';
              if (constraints.maxWidth < 140) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          _Tile(
                            icon: data.icon,
                            color: data.tileColor,
                            iconColor: data.iconColor,
                            size: 34,
                            radius: 9,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              countText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurface.withValues(alpha: 0.75),
                        ),
                      ),
                      const SizedBox(height: 4),
                      _FooterLink(),
                    ],
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Tile(
                          icon: data.icon,
                          color: data.tileColor,
                          iconColor: data.iconColor,
                          size: 40,
                          radius: 11,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                countText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: cs.brightness == Brightness.dark
                                      ? cs.onSurface.withValues(alpha: 0.7)
                                      : _subInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _FooterLink(),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FooterLink extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            FlutterI18n.translate(context, 'me.viewAll'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: _deepGreen,
            ),
          ),
        ),
        const Icon(Icons.chevron_right, size: 16, color: Color(0xFFB7B0BA)),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.size,
    required this.radius,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: size * 0.5, color: iconColor),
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
    final compact = MediaQuery.sizeOf(context).width < 600;
    final cs = Theme.of(context).colorScheme;
    final history = ref.watch(watchHistoryListProvider).value;
    final item = (history == null || history.isEmpty) ? null : history.first;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Container(
        constraints: const BoxConstraints(minHeight: 104),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _cardBorder(context)),
        ),
        child: item == null
            ? InkWell(
                onTap: () => context.push(MeRoutes.history),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history,
                        size: 24,
                        color: cs.onSurface.withValues(alpha: 0.35),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          FlutterI18n.translate(
                            context,
                            'me.emptyHistoryTitle',
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: Color(0xFFB7B0BA),
                      ),
                    ],
                  ),
                ),
              )
            : Padding(
                padding: EdgeInsets.fromLTRB(12, 10, compact ? 10 : 16, 10),
                child: _ContinueWatchingBody(
                  item: item,
                  compact: compact,
                  onPlay: () => _play(context, item),
                ),
              ),
      ),
    );
  }
}

class _ContinueWatchingBody extends StatelessWidget {
  const _ContinueWatchingBody({
    required this.item,
    required this.onPlay,
    required this.compact,
  });

  final WatchHistory item;
  final VoidCallback onPlay;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fraction = item.durationMs > 0
        ? (item.positionMs / item.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.continueWatching}${item.sourcePackage}:${item.cover}';
    final posterW = compact ? 56.0 : 63.0;
    final posterH = compact ? 80.0 : 84.0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPlay,
        child: Row(
          children: [
            SizedBox(
              width: posterW,
              height: posterH,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: HeroCover(
                      tag: heroTag,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: item.cover.isEmpty
                            ? ColoredBox(color: cs.surfaceContainerHighest)
                            : AdaptiveCover(
                                url: item.cover,
                                width: posterW,
                                height: posterH,
                              ),
                      ),
                    ),
                  ),
                  Center(
                    child: Icon(
                      Icons.play_circle_fill_rounded,
                      size: compact ? 18 : 20,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: compact ? 12 : 17),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.episodeTitle.isEmpty
                        ? item.title
                        : '${item.title} · ${item.episodeTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 14 : 14.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  SizedBox(height: compact ? 4 : 5),
                  Text(
                    FlutterI18n.translate(
                      context,
                      'me.watchedFrom',
                      translationParams: {
                        'pos': formatPositionClock(item.positionMs),
                        'dur': formatPositionClock(item.durationMs),
                        'source': item.sourcePackage,
                      },
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 11 : 12,
                      color: _mutedText,
                    ),
                  ),
                  SizedBox(height: compact ? 10 : 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2.5),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 5,
                      backgroundColor: const Color(0xFFEFF4F2),
                      valueColor: AlwaysStoppedAnimation(cs.primary),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: compact ? 12 : 14),
            Material(
              color: _mintTint,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: onPlay,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: compact ? 84 : 104,
                  height: compact ? 38 : 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cs.primary),
                  ),
                  child: Text(
                    FlutterI18n.translate(context, 'me.continuePlayBtn'),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: compact ? 12 : 13,
                      fontWeight: FontWeight.w600,
                      color: _deepGreen,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends ConsumerWidget {
  const _SettingsCard({required this.appVersion});

  final String appVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final cs = Theme.of(context).colorScheme;
    final pluginCount = ref.watch(pluginManagerProvider).length;
    final proxy = ref.watch(proxyProvider);
    final rows = <_SettingRowData>[
      _SettingRowData(
        icon: Icons.dashboard_outlined,
        tileColor: const Color(0xFFF3F1FA),
        iconColor: const Color(0xFF7A6FA8),
        labelKey: 'me.extensions',
        value: FlutterI18n.translate(
          context,
          'me.extensionsCount',
          translationParams: {'count': '$pluginCount'},
        ),
        onTap: () => context.push(AppRoutes.extensions),
      ),
      _SettingRowData(
        icon: Icons.palette_outlined,
        tileColor: const Color(0xFFFCEEF2),
        iconColor: const Color(0xFFD96B8C),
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
        iconColor: const Color(0xFF3B82C4),
        labelKey: 'me.proxyTitle',
        value: proxy.active
            ? '${proxy.host}:${proxy.port}'
            : FlutterI18n.translate(context, 'me.proxyOff'),
        onTap: () => context.push(MeRoutes.settingsProxy),
      ),
      _SettingRowData(
        icon: Icons.delete_outline,
        tileColor: _mintTint,
        iconColor: _deepGreen,
        labelKey: 'me.cacheTitle',
        value: ref
            .watch(imageCacheSizeProvider)
            .when(data: formatBytes, loading: () => '', error: (_, _) => '—'),
        onTap: () => context.push(MeRoutes.settingsCache),
      ),
      _SettingRowData(
        icon: Icons.code,
        tileColor: const Color(0xFFF3F1FA),
        iconColor: const Color(0xFF7A6FA8),
        labelKey: 'me.aboutLogs',
        value: FlutterI18n.translate(context, 'me.logsKeep7Days'),
        onTap: () => context.push(MeRoutes.logs),
      ),
      _SettingRowData(
        icon: Icons.info_outline,
        tileColor: const Color(0xFFEFF4F2),
        iconColor: const Color(0xFF5F7A70),
        labelKey: 'me.about',
        value: FlutterI18n.translate(
          context,
          'me.aboutVersionLine',
          translationParams: {
            'name': FlutterI18n.translate(context, 'appTitle'),
            'version': appVersion,
          },
        ),
        onTap: () => context.push(MeRoutes.about),
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _cardBorder(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 52),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: _cardBorder(context),
                ),
              ),
            _SettingRow(data: rows[i], compact: compact),
          ],
        ],
      ),
    );
  }
}

class _SettingRowData {
  const _SettingRowData({
    required this.icon,
    required this.tileColor,
    required this.iconColor,
    required this.labelKey,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color tileColor;
  final Color iconColor;
  final String labelKey;
  final String value;
  final VoidCallback onTap;
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.data, required this.compact});

  final _SettingRowData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: data.onTap,
      child: SizedBox(
        height: compact ? 50 : 68,
        child: Padding(
          padding: EdgeInsets.only(left: compact ? 14 : 16, right: 10),
          child: Row(
            children: [
              _Tile(
                icon: data.icon,
                color: data.tileColor,
                iconColor: data.iconColor,
                size: compact ? 36 : 40,
                radius: compact ? 10 : 11,
              ),
              SizedBox(width: compact ? 12 : 16),
              Expanded(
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
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: compact ? 170 : 220),
                child: Text(
                  data.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: cs.brightness == Brightness.dark
                        ? cs.onSurface.withValues(alpha: 0.6)
                        : _mutedText,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right,
                size: 16,
                color: Color(0xFFB7B0BA),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
