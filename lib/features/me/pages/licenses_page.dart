import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';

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
}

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
