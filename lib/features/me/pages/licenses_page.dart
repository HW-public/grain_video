import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/data/license_entries.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/widgets/license_style.dart';

/// 开源许可页（Figma 320:15162）：
/// 副标题 → 汇总白卡（图标 + 组件数 + 许可证家族胶囊）→
/// 组件清单卡（字母托 + 名称/说明 + 许可徽标 + 箭头）→ 页脚说明。
/// 清单为 pubspec 真实直接依赖；点击组件进入对应许可证详情。
class LicensesPage extends StatelessWidget {
  const LicensesPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (_isTabletLandscape(context)) return _buildLandscape(context);
    final palette = Theme.of(context).colorScheme;
    final families = LicenseEntries.familyCounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          FlutterI18n.translate(context, 'me.aboutLicense'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          2,
          AppTokens.space4,
          AppTokens.space6,
        ),
        children: [
          Text(
            FlutterI18n.translate(context, 'me.licensesDesc'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          _SummaryCard(families: families, surface: palette.surface),
          const SizedBox(height: 16),
          _EntryListCard(surface: palette.surface),
          const SizedBox(height: 24),
          Text(
            FlutterI18n.translate(context, 'me.licensesFooter'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 15 / 12,
              color: AppTokens.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  String _tr(BuildContext context, String key, [Map<String, String>? params]) =>
      FlutterI18n.translate(context, key, translationParams: params);

  Widget _buildLandscape(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 0,
        title: Text(
          _tr(context, 'me.aboutLicense'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 750;
          final colH = compact
              ? (constraints.maxHeight - 74).clamp(380.0, 670.0)
              : 670.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              compact ? 4 : 6,
              24,
              compact ? 10 : 8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tr(context, 'me.licensesDesc'),
                  style: const TextStyle(
                    fontSize: 13,
                    height: 16 / 13,
                    color: AppTokens.textTertiary,
                  ),
                ),
                SizedBox(height: compact ? 12 : 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: compact ? 300 : 336,
                      child: _buildLandscapeStatement(
                        context,
                        palette.surface,
                        colH,
                        compact,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: _buildLandscapeListColumn(
                        context,
                        palette.surface,
                        colH,
                        compact,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: compact ? 10 : 18),
                Center(
                  child: Text(
                    _tr(context, 'me.licensesListFooterWide'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 14 / 11.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildLandscapeStatement(
    BuildContext context,
    Color surface,
    double cardH,
    bool c,
  ) {
    final families = LicenseEntries.familyCounts;
    final pitch = c ? 52.0 : 76.0;
    final badgeTop = c ? 192.0 : 314.0;
    return SizedBox(
      height: cardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTokens.licenseCardBorder),
              ),
            ),
          ),
          Positioned(
            left: _lp(c, 24, 20),
            top: _lp(c, 24, 16),
            child: Container(
              width: _lp(c, 48, 40),
              height: _lp(c, 48, 40),
              decoration: BoxDecoration(
                color: AppTokens.licenseMintTile,
                borderRadius: BorderRadius.circular(c ? 12 : 14),
              ),
              child: Icon(
                Icons.favorite_border_rounded,
                size: _lp(c, 24, 20),
                color: AppTokens.licenseMintInk,
              ),
            ),
          ),
          Positioned(
            left: _lp(c, 24, 20),
            top: _lp(c, 90, 64),
            child: Text(
              _tr(context, 'me.licenseThanksTitle'),
              style: TextStyle(
                fontSize: _lp(c, 17, 15),
                height: _lp(c, 21 / 17, 20 / 15),
                fontWeight: FontWeight.w700,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: _lp(c, 24, 20),
            right: _lp(c, 24, 20),
            top: _lp(c, 120, 88),
            child: Text(
              _tr(context, 'me.licenseThanksSub'),
              maxLines: c ? 2 : 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _lp(c, 12.5, 11),
                height: _lp(c, 15 / 12.5, 14.5 / 11),
                color: AppTokens.textSecondary,
              ),
            ),
          ),
          Positioned(
            left: _lp(c, 24, 20),
            right: _lp(c, 24, 20),
            top: _lp(c, 196, 128),
            child: Container(height: 1, color: AppTokens.licenseCardBorder),
          ),
          Positioned(
            left: _lp(c, 24, 20),
            top: _lp(c, 214, 136),
            child: c
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${LicenseEntries.all.length}',
                        style: const TextStyle(
                          fontSize: 22,
                          height: 26 / 22,
                          fontWeight: FontWeight.w700,
                          color: AppTokens.licenseMintInk,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _tr(context, 'me.licenseCountUnitShort'),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTokens.textTertiary,
                        ),
                      ),
                    ],
                  )
                : Text(
                    '${LicenseEntries.all.length}',
                    style: const TextStyle(
                      fontSize: 28,
                      height: 34 / 28,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.licenseMintInk,
                    ),
                  ),
          ),
          if (!c)
            Positioned(
              left: 24,
              top: 250,
              child: Text(
                _tr(context, 'me.licenseCountUnitShort'),
                style: const TextStyle(
                  fontSize: 12,
                  height: 15 / 12,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          Positioned(
            left: _lp(c, 24, 20),
            top: _lp(c, 284, 172),
            child: Text(
              _tr(context, 'me.licenseDistribution'),
              style: TextStyle(
                fontSize: _lp(c, 13, 12),
                height: 16 / _lp(c, 13, 12),
                fontWeight: FontWeight.w600,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          for (var i = 0; i < families.length; i++) ...[
            Positioned(
              left: _lp(c, 24, 20),
              top: badgeTop + pitch * i,
              child: Container(
                width: _lp(c, 76, 64),
                height: _lp(c, 24, 20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: licenseFamilyColors(families[i].family).bg,
                  borderRadius: BorderRadius.circular(c ? 5 : 6),
                ),
                child: Text(
                  families[i].family,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: _lp(c, 11.5, 10.5),
                    fontWeight: FontWeight.w600,
                    color: licenseFamilyColors(families[i].family).ink,
                  ),
                ),
              ),
            ),
            Positioned(
              left: _lp(c, 112, 92),
              top: (c ? 193.0 : 317.0) + pitch * i,
              child: Text(
                _tr(context, 'me.licenseFamilyCountItems', {
                  'count': '${families[i].count}',
                }),
                style: TextStyle(
                  fontSize: _lp(c, 12.5, 11.5),
                  height: 15 / _lp(c, 12.5, 11.5),
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
            ),
            Positioned(
              left: _lp(c, 24, 20),
              right: _lp(c, 24, 20),
              top: (c ? 216.0 : 346.0) + pitch * i,
              child: Text(
                _tr(context, _familyDescKey(families[i].family)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: _lp(c, 11.5, 10.5),
                  height: 14 / _lp(c, 11.5, 10.5),
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
          Positioned(
            left: _lp(c, 20, 16),
            right: _lp(c, 20, 16),
            bottom: _lp(c, 20, 12),
            height: _lp(c, 44, 38),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('license-view-full'),
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  if (LicenseEntries.all.isEmpty) return;
                  context.push(
                    MeRoutes.licenseDetailFor(LicenseEntries.all.first.id),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTokens.licenseMintTile,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTokens.helpMintBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        size: 16,
                        color: AppTokens.licenseMintInk,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _tr(context, 'me.licenseViewFull'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.licenseMintInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _familyDescKey(String family) {
    return switch (family) {
      'MIT' => 'me.familyDescMIT',
      'BSD' => 'me.familyDescBSD',
      'Apache' => 'me.familyDescApache',
      'GPL' => 'me.familyDescGPL',
      _ => 'me.familyDescOther',
    };
  }

  Widget _buildLandscapeListColumn(
    BuildContext context,
    Color surface,
    double colH,
    bool c,
  ) {
    final entries = LicenseEntries.all;
    return SizedBox(
      height: colH,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Row(
              children: [
                Text(
                  _tr(context, 'me.licenseListTitle'),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 17 / 14,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  _tr(context, 'me.licenseListHint'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 14 / 11.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: _lp(c, 34, 26),
            bottom: c ? 0 : 11,
            child: Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTokens.licenseCardBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 2),
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final entry = entries[i];
                  final tone = licenseToneColors(entry.tone);
                  final family = licenseFamilyColors(entry.licenseFamily);
                  return SizedBox(
                    height: 52,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () => context.push(
                                MeRoutes.licenseDetailFor(entry.id),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  left: 16,
                                  right: 12,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: tone.tile,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        entry.mark,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: tone.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Padding(
                                      padding: EdgeInsets.only(
                                        right: _lp(c, 0, 10),
                                      ),
                                      child: SizedBox(
                                        width: _lp(c, 174, 140),
                                        child: Text(
                                          entry.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            height: 16 / 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppTokens.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        _tr(context, entry.descKey),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          height: 15 / 12,
                                          color: AppTokens.textTertiary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 84,
                                      ),
                                      height: 26,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: family.bg,
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        entry.license,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          height: 14 / 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: family.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: AppTokens.licenseChevron,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (i > 0)
                          Positioned(
                            left: 68,
                            right: 20,
                            top: 0,
                            child: Container(
                              height: 1,
                              color: AppTokens.licenseCardBorder,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

double _lp(bool c, double full, double compact) => c ? compact : full;

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.families, required this.surface});

  final List<({String family, int count})> families;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTokens.licenseCardBorder),
      ),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTokens.licenseMintTile,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.favorite_border_rounded,
                    size: 24,
                    color: AppTokens.licenseMintInk,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      FlutterI18n.translate(
                        context,
                        'me.licenseCount',
                        translationParams: {
                          'count': '${LicenseEntries.all.length}',
                        },
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        height: 19 / 16,
                        fontWeight: FontWeight.w700,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      FlutterI18n.translate(context, 'me.licenseSummarySub'),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 13 / 11,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 56),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in families)
                  _FamilyPill(family: f.family, count: f.count),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FamilyPill extends StatelessWidget {
  const _FamilyPill({required this.family, required this.count});

  final String family;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = licenseFamilyColors(family);
    return Container(
      width: 74,
      height: 24,
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              FlutterI18n.translate(
                context,
                'me.licenseFamilyCount',
                translationParams: {'family': family, 'count': '$count'},
              ),
              maxLines: 1,
              style: TextStyle(
                fontSize: 10.5,
                height: 13 / 10.5,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryListCard extends StatelessWidget {
  const _EntryListCard({required this.surface});

  final Color surface;

  @override
  Widget build(BuildContext context) {
    final entries = LicenseEntries.all;
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTokens.licenseCardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            _EntryRow(entry: entries[i]),
            if (i < entries.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 58, right: 12),
                child: Container(height: 1, color: AppTokens.licenseCardBorder),
              ),
          ],
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry});

  final LicenseEntry entry;

  @override
  Widget build(BuildContext context) {
    final tone = licenseToneColors(entry.tone);
    final family = licenseFamilyColors(entry.licenseFamily);
    return InkWell(
      onTap: () => context.push(MeRoutes.licenseDetailFor(entry.id)),
      child: SizedBox(
        height: 45,
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tone.tile,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  entry.mark,
                  style: TextStyle(
                    fontSize: 15,
                    height: 18 / 15,
                    fontWeight: FontWeight.w700,
                    color: tone.ink,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 15 / 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      FlutterI18n.translate(context, entry.descKey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 13 / 10.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 84),
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: family.bg,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  entry.license,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    fontWeight: FontWeight.w600,
                    color: family.ink,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppTokens.licenseChevron,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
