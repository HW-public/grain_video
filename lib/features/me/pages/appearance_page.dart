import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/settings/theme_mode_setting.dart';
import 'package:grain_video/core/settings/font_scale_setting.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/widgets/theme_preview_card.dart';
import 'package:grain_video/features/me/widgets/selected_check_badge.dart';

/// 设置-外观页（Figma 320:11289）：
/// 主题色三卡（色条预览 + 对勾徽标）→ 显示模式三缩略卡（窗口预览）
/// → 界面卡（字号四档滑条即时生效；密度/圆角胶囊按稿展示、暂置灰待接线）。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  static const _palettes = [
    (palette: AppTokens.mint, descKey: 'me.themeMintDesc'),
    (palette: AppTokens.sakura, descKey: 'me.themeSakuraDesc'),
    (palette: AppTokens.coral, descKey: 'me.themeCoralDesc'),
  ];

  static const _modes = [
    (mode: ThemeMode.light, dark: false, key: 'me.modeLight'),
    (mode: ThemeMode.dark, dark: true, key: 'me.modeDark'),
    (mode: ThemeMode.system, dark: false, key: 'me.modeSystem'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = ref.watch(paletteProvider);
    final mode = ref.watch(themeModeProvider);
    final fontIndex = ref.watch(fontScaleProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.appearanceTitle')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          AppTokens.space1,
          AppTokens.space4,
          AppTokens.space6,
        ),
        children: [
          Text(
            FlutterI18n.translate(context, 'me.appearanceSubtitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 16),
          _sectionTitle(
            context,
            FlutterI18n.translate(context, 'me.themeSection'),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              for (var i = 0; i < _palettes.length; i++) ...[
                if (i > 0) const SizedBox(width: 11),
                Expanded(
                  child: ThemePreviewCard(
                    palette: _palettes[i].palette,
                    name: FlutterI18n.translate(
                      context,
                      _palettes[i].palette.labelKey,
                    ),
                    description: FlutterI18n.translate(
                      context,
                      _palettes[i].descKey,
                    ),
                    selected: _palettes[i].palette.id == palette.id,
                    onTap: () => ref
                        .read(paletteProvider.notifier)
                        .select(_palettes[i].palette),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          _sectionTitle(
            context,
            FlutterI18n.translate(context, 'me.modeSection'),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              for (var i = 0; i < _modes.length; i++) ...[
                if (i > 0) const SizedBox(width: 11),
                Expanded(
                  child: _ModeCard(
                    darkPreview: _modes[i].dark,
                    label: _modes[i].mode == ThemeMode.light
                        ? '${FlutterI18n.translate(context, 'me.modeLight')}${FlutterI18n.translate(context, 'me.modeRecommended')}'
                        : FlutterI18n.translate(context, _modes[i].key),
                    selected: mode == _modes[i].mode,
                    onTap: () => ref
                        .read(themeModeProvider.notifier)
                        .select(_modes[i].mode),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            FlutterI18n.translate(context, 'me.modeNote'),
            style: const TextStyle(
              fontSize: 12,
              height: 15 / 12,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 15),
          _sectionTitle(
            context,
            FlutterI18n.translate(context, 'me.uiSection'),
          ),
          const SizedBox(height: 11),
          _UiCard(fontIndex: fontIndex, palette: palette),
          const SizedBox(height: 16),
          Text(
            FlutterI18n.translate(context, 'me.appearanceHint'),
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

  Widget _sectionTitle(BuildContext context, String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        height: 17 / 14,
        fontWeight: FontWeight.w600,
        color: AppTokens.textPrimary,
      ),
    );
  }
}

/// 显示模式缩略卡（Figma 320:11328，112×110）：
/// 68×42 窗口预览 + 两条内容线，选中 2px 品牌绿描边 + 右上对勾圆标。
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.darkPreview,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool darkPreview;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 110,
          child: Stack(
            children: [
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 68,
                    height: 42,
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                    decoration: BoxDecoration(
                      color: darkPreview
                          ? AppTokens.textPrimary
                          : AppTokens.wireTrack,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 32,
                          height: 4,
                          decoration: BoxDecoration(
                            color: darkPreview
                                ? AppTokens.textTertiary
                                : AppTokens.surface,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          width: 22,
                          height: 4,
                          decoration: BoxDecoration(
                            color: darkPreview
                                ? AppTokens.textTertiary
                                : AppTokens.surface,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 66,
                left: 4,
                right: 4,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 14 / 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? AppTokens.brandDeep
                        : AppTokens.textPrimary,
                  ),
                ),
              ),
              if (selected)
                const Positioned(top: 6, right: 6, child: SelectedCheckBadge()),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
                      border: Border.all(
                        color: selected
                            ? AppTokens.brandDeep
                            : AppTokens.divider,
                        width: selected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UiCard extends StatelessWidget {
  const _UiCard({required this.fontIndex, required this.palette});

  final int fontIndex;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        return Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusCard),
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 66,
                child: Row(
                  children: [
                    Text(
                      FlutterI18n.translate(context, 'me.fontSize'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'A',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: palette.primary,
                          inactiveTrackColor: AppTokens.wireTrack,
                          thumbColor: AppTokens.brandDeep,
                          overlayColor: Colors.transparent,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: fontIndex.toDouble().clamp(
                            0,
                            AppSettings.fontScaleValues.length - 1.0,
                          ),
                          min: 0,
                          max: (AppSettings.fontScaleValues.length - 1)
                              .toDouble(),
                          divisions: AppSettings.fontScaleValues.length - 1,
                          onChanged: (value) => ref
                              .read(fontScaleProvider.notifier)
                              .select(value.round()),
                        ),
                      ),
                    ),
                    const Text(
                      'A',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IgnorePointer(
                      child: Opacity(
                        opacity: 0.55,
                        child: Row(
                          children: [
                            _Pill(
                              label: FlutterI18n.translate(
                                context,
                                'me.densityCompact',
                              ),
                            ),
                            const SizedBox(width: 4),
                            _Pill(
                              label: FlutterI18n.translate(
                                context,
                                'me.densityStandard',
                              ),
                              selected: true,
                            ),
                            const SizedBox(width: 4),
                            _Pill(
                              label: FlutterI18n.translate(
                                context,
                                'me.densityRelaxed',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, thickness: 1, color: AppTokens.divider),
              SizedBox(
                height: 68,
                child: Row(
                  children: [
                    Text(
                      FlutterI18n.translate(context, 'me.radiusLabel'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: 0.55,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                children: [
                                  _Pill(
                                    label: FlutterI18n.translate(
                                      context,
                                      'me.radius0',
                                    ),
                                    width: 60,
                                  ),
                                  const SizedBox(width: 6),
                                  _Pill(
                                    label: FlutterI18n.translate(
                                      context,
                                      'me.radius8',
                                    ),
                                    width: 46,
                                  ),
                                  const SizedBox(width: 6),
                                  _Pill(
                                    label: FlutterI18n.translate(
                                      context,
                                      'me.radius12',
                                    ),
                                    width: 64,
                                    selected: true,
                                    outlined: true,
                                  ),
                                  const SizedBox(width: 6),
                                  _Pill(
                                    label: FlutterI18n.translate(
                                      context,
                                      'me.radius20',
                                    ),
                                    width: 58,
                                  ),
                                ],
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
          ),
        );
      },
    );
  }
}

/// 界面区胶囊（未接线项以 55% 不透明度置灰展示）。
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    this.width = 42,
    this.selected = false,
    this.outlined = false,
  });

  final String label;
  final double width;
  final bool selected;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? AppTokens.mint.primaryContainer : AppTokens.wireTrack,
        borderRadius: BorderRadius.circular(16),
        border: outlined ? Border.all(color: AppTokens.mint.primary) : null,
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 11,
          height: 13 / 11,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? AppTokens.brandDeep : AppTokens.textSecondary,
        ),
      ),
    );
  }
}
