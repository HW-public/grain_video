import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:grain_video/core/constants/urls.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/feedback_platform.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/widgets/feedback_dashed_box_painter.dart';
import 'package:grain_video/features/me/widgets/feedback_diag_card.dart';
import 'package:grain_video/features/me/widgets/feedback_diag_toggle.dart';
import 'package:grain_video/features/me/widgets/feedback_section_label.dart';
import 'package:grain_video/features/me/widgets/feedback_shot_thumb.dart';
import 'package:grain_video/features/me/widgets/feedback_svgs.dart';
import 'package:grain_video/features/me/widgets/feedback_type_option.dart';
import 'package:grain_video/features/me/widgets/feedback_type_row.dart';
import 'package:grain_video/features/me/widgets/feedback_upload_bar.dart';

/// 问题反馈（Figma 320:15470）：
/// 副标题 → 自动附带诊断信息卡（开关，默认开）→ 表单白卡
/// （反馈类型 4 行单选 / 问题描述 500 字 / 截图选填最多 3 张 / 联系方式）→
/// 隐私说明 + 提交按钮 → 页脚说明。
///
/// 无反馈后端：提交跳 GitHub 新建 issue 并预填标题/正文（真实可达）；
/// 诊断信息（版本、设备型号、错误日志）随开关附加到正文；
/// 截图经系统选择器挑选后预览，提交时写入剪贴板（content:// URI），
/// 在浏览器反馈页粘贴即可上传。
class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  static const int _maxDesc = 500;
  static const int _minDesc = 10;
  static const int _maxShots = 3;

  static const List<FeedbackTypeOption> _types = [
    (
      id: 'bug',
      titleKey: 'feedback.typeBug',
      subKey: 'feedback.typeBugSub',
      svg: FeedbackSvgs.bug,
      tile: AppTokens.feedbackTileBug,
    ),
    (
      id: 'feature',
      titleKey: 'feedback.typeFeature',
      subKey: 'feedback.typeFeatureSub',
      svg: FeedbackSvgs.feature,
      tile: AppTokens.feedbackTileFeature,
    ),
    (
      id: 'ui',
      titleKey: 'feedback.typeUi',
      subKey: 'feedback.typeUiSub',
      svg: FeedbackSvgs.ui,
      tile: AppTokens.feedbackTileUi,
    ),
    (
      id: 'other',
      titleKey: 'feedback.typeOther',
      subKey: 'feedback.typeOtherSub',
      svg: FeedbackSvgs.other,
      tile: AppTokens.feedbackTileOther,
    ),
  ];

  var _typeId = 'bug';
  var _diag = true;
  final List<String> _shots = [];
  final _desc = TextEditingController();
  final _contact = TextEditingController();

  @override
  void dispose() {
    _desc.dispose();
    _contact.dispose();
    super.dispose();
  }

  FeedbackTypeOption get _type => _types.firstWhere((t) => t.id == _typeId);

  String _t(String key, [Map<String, String>? params]) =>
      FlutterI18n.translate(context, key, translationParams: params);

  Future<void> _pickShots() async {
    final remaining = _maxShots - _shots.length;
    if (remaining <= 0) {
      showAppToast(context, _t('feedback.shotLimit'), icon: Icons.info_outline);
      return;
    }
    final picked = await FeedbackPlatform.pickImages(maxCount: remaining);
    if (!mounted) return;
    if (picked == null) {
      showAppToast(
        context,
        _t('feedback.shotUnsupported'),
        icon: Icons.info_outline,
      );
      return;
    }
    var overflow = 0;
    var added = 0;
    for (final path in picked.paths) {
      if (_shots.length >= _maxShots) {
        overflow++;
        continue;
      }
      if (_shots.contains(path)) continue;
      _shots.add(path);
      added++;
    }
    if (added > 0) setState(() {});
    if (picked.skipped > 0) {
      showAppToast(
        context,
        _t('feedback.shotSkipped', {'count': '${picked.skipped}'}),
        icon: Icons.error_outline,
      );
    } else if (overflow > 0) {
      showAppToast(context, _t('feedback.shotLimit'), icon: Icons.info_outline);
    }
  }

  Future<String> _buildDiagnostics() async {
    String version;
    try {
      version = await AppUpdater.currentVersion();
    } on Object {
      version = AppUpdater.cachedVersion;
    }
    final device = await FeedbackPlatform.getDeviceInfo();
    final buffer = StringBuffer()
      ..writeln('**${_t('feedback.issueDiagHeading')}**')
      ..writeln('- **${_t('feedback.issueVersion')}**: $version')
      ..writeln('- **${_t('feedback.issueDevice')}**: ${device.model}')
      ..writeln('- **${_t('feedback.issueOs')}**: ${device.os}');
    final errors = [
      for (final e in AppLogger.entries)
        if (e.level == LogLevel.error) e,
    ];
    final tail = errors.length > 10
        ? errors.sublist(errors.length - 10)
        : errors;
    buffer.writeln('- **${_t('feedback.issueLogs')}**:');
    if (tail.isEmpty) {
      buffer.writeln('  ${_t('feedback.issueNoLogs')}');
    } else {
      buffer
        ..writeln()
        ..writeln('```')
        ..writeln(
          tail
              .map(
                (e) =>
                    '[${_hhmmss(e.time)}] [${e.levelLetter}] [${e.tag}] ${e.message}',
              )
              .join('\n'),
        )
        ..writeln('```');
    }
    return buffer.toString();
  }

  static String _hhmmss(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final desc = _desc.text.trim();
    if (desc.characters.length < _minDesc) {
      showAppToast(context, _t('feedback.tooShort'), icon: Icons.error_outline);
      return;
    }
    final typeLabel = _t(_type.titleKey);
    final title =
        '[$typeLabel] ${desc.characters.length > 30 ? '${desc.characters.take(30)}…' : desc}';
    final buffer = StringBuffer()
      ..writeln('**${_t('feedback.typeLabel')}**: $typeLabel')
      ..writeln()
      ..writeln(desc);
    final contact = _contact.text.trim();
    if (contact.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('**${_t('feedback.contactLabel')}**: $contact');
    }
    if (_diag) {
      buffer
        ..writeln()
        ..write(await _buildDiagnostics());
    }
    var shotsCopied = false;
    if (_shots.isNotEmpty) {
      shotsCopied = await FeedbackPlatform.copyImagesToClipboard(_shots);
      final text = _t(
        shotsCopied ? 'feedback.issueShots' : 'feedback.issueShotsManual',
        {'count': '${_shots.length}'},
      );
      buffer
        ..writeln()
        ..writeln('**${_t('feedback.shotLabel')}**: $text');
    }
    if (!mounted) return;
    final uri = AppUrls.issuesNewUri({
      'title': title,
      'body': buffer.toString(),
    });
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) {
      showAppToast(
        context,
        _t('feedback.launchFailed'),
        icon: Icons.error_outline,
      );
    } else if (shotsCopied) {
      showAppToast(context, _t('feedback.clipsCopied'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isTabletLandscape(context)) return _buildLandscape(context);
    final palette = Theme.of(context).colorScheme;
    final descLength = _desc.text.characters.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('feedback.title'),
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
            _t('feedback.subtitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 10),
          FeedbackDiagCard(
            enabled: _diag,
            onChanged: (v) => setState(() => _diag = v),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTokens.feedbackCardBorder),
            ),
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FeedbackSectionLabel(_t('feedback.typeLabel')),
                const SizedBox(height: 8),
                for (var i = 0; i < _types.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  FeedbackTypeRow(
                    option: _types[i],
                    title: _t(_types[i].titleKey),
                    subtitle: _t(_types[i].subKey),
                    selected: _typeId == _types[i].id,
                    onTap: () => setState(() => _typeId = _types[i].id),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    FeedbackSectionLabel(_t('feedback.descLabel')),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _t('feedback.descRequired'),
                        style: const TextStyle(
                          fontSize: 11,
                          height: 13 / 11,
                          color: AppTokens.danger,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Stack(
                  children: [
                    Container(
                      height: 88,
                      decoration: BoxDecoration(
                        color: AppTokens.feedbackFieldBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTokens.feedbackCardBorder),
                      ),
                      child: TextField(
                        controller: _desc,
                        maxLength: _maxDesc,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        cursorColor: AppTokens.brandDeep,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 15 / 12.5,
                          color: AppTokens.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: _t('feedback.descHint'),
                          hintMaxLines: 3,
                          hintStyle: const TextStyle(
                            fontSize: 12.5,
                            height: 15 / 12.5,
                            color: AppTokens.textTertiary,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          counterText: '',
                          contentPadding: const EdgeInsets.fromLTRB(
                            12,
                            8,
                            12,
                            22,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 6,
                      child: IgnorePointer(
                        child: Text(
                          _t('feedback.descCount', {'count': '$descLength'}),
                          style: const TextStyle(
                            fontSize: 11,
                            height: 13 / 11,
                            color: AppTokens.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FeedbackSectionLabel(_t('feedback.shotLabel')),
                const SizedBox(height: 6),
                if (_shots.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _shots.length; i++)
                        FeedbackShotThumb(
                          key: ValueKey(_shots[i]),
                          path: _shots[i],
                          removeLabel: _t('feedback.shotRemove'),
                          onRemove: () => setState(() => _shots.removeAt(i)),
                        ),
                    ],
                  ),
                  if (_shots.length < _maxShots) const SizedBox(height: 8),
                ],
                if (_shots.length < _maxShots)
                  FeedbackUploadBar(
                    title: _t('feedback.shotUploadTitle'),
                    subtitle: _t('feedback.shotUploadSub'),
                    onTap: () => unawaited(_pickShots()),
                  ),
                const SizedBox(height: 14),
                FeedbackSectionLabel(_t('feedback.contactLabel')),
                const SizedBox(height: 6),
                Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTokens.feedbackFieldBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTokens.feedbackCardBorder),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      SvgPicture.string(
                        FeedbackSvgs.mail,
                        width: 18,
                        height: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _contact,
                          cursorColor: AppTokens.brandDeep,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 15 / 12.5,
                            color: AppTokens.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: _t('feedback.contactHint'),
                            hintStyle: const TextStyle(
                              fontSize: 12.5,
                              height: 15 / 12.5,
                              color: AppTokens.textTertiary,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: AppTokens.feedbackCardBorder),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 16),
            child: Row(
              children: [
                SvgPicture.string(FeedbackSvgs.lock, width: 14, height: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _t('feedback.privacy'),
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 13 / 10.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 138,
                  height: 36,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primary,
                      foregroundColor: AppTokens.textPrimary,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => unawaited(_submit()),
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        SvgPicture.string(
                          FeedbackSvgs.send,
                          width: 16,
                          height: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _t('feedback.submit'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 15 / 12,
                              fontWeight: FontWeight.w600,
                              color: AppTokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          Text(
            _t('feedback.footNote'),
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

  Widget _buildLandscape(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 0,
        title: Text(
          _t('feedback.title'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 700;
          final cardHeight = compact ? 494.0 : 610.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              compact ? 4 : 6,
              24,
              compact ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('feedback.subtitle'),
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
                      width: 356,
                      child: _buildLandscapeGuideCard(cs, compact, cardHeight),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: _buildLandscapeFormCard(cs, compact, cardHeight),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildLandscapeGuideCard(ColorScheme cs, bool c, double cardH) {
    final pitch = c ? 44.0 : 54.0;
    final tipBase = _pick(c, 206.0, 170.0);
    return SizedBox(
      height: cardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTokens.feedbackCardBorder),
              ),
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 20, 14),
            child: Container(
              width: _pick(c, 44, 36),
              height: _pick(c, 44, 36),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.cacheMintSoft,
                borderRadius: BorderRadius.circular(_pick(c, 12, 11)),
              ),
              child: SvgPicture.string(
                FeedbackSvgs.brandLogo,
                width: _pick(c, 24, 20),
                height: _pick(c, 24, 20),
              ),
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 76, 60),
            child: Text(
              _t('feedback.guideTitle'),
              style: TextStyle(
                fontSize: _pick(c, 17, 16),
                height: _pick(c, 21 / 17, 20 / 16),
                fontWeight: FontWeight.w700,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 106, 86),
            width: 308,
            child: Text(
              _t('feedback.guideSub'),
              style: TextStyle(
                fontSize: _pick(c, 12.5, 11.5),
                height: _pick(c, 15 / 12.5, 14.5 / 11.5),
                color: AppTokens.textSecondary,
              ),
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 154, 126),
            child: Container(
              width: 308,
              height: 1,
              color: AppTokens.feedbackCardBorder,
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 172, 140),
            child: FeedbackSectionLabel(_t('feedback.tipsTitle')),
          ),
          for (var i = 0; i < 3; i++) ...[
            Positioned(
              left: 24,
              top: tipBase + pitch * i,
              child: Container(
                width: _pick(c, 22, 20),
                height: _pick(c, 22, 20),
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppTokens.cacheMintSoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: _pick(c, 11, 10.5),
                    height: 13 / _pick(c, 11, 10.5),
                    fontWeight: FontWeight.w700,
                    color: AppTokens.brandDeep,
                  ),
                ),
              ),
            ),
            Positioned(
              left: _pick(c, 58, 50),
              top: tipBase + pitch * i + _pick(c, 2, 0),
              child: Text(
                _t('feedback.tip${i + 1}Title'),
                style: TextStyle(
                  fontSize: _pick(c, 13, 12.5),
                  height: 16 / _pick(c, 13, 12.5),
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
            ),
            Positioned(
              left: _pick(c, 58, 50),
              top: tipBase + pitch * i + _pick(c, 24, 19),
              child: Text(
                _t('feedback.tip${i + 1}Sub'),
                style: TextStyle(
                  fontSize: _pick(c, 11.5, 11),
                  height: 14 / _pick(c, 11.5, 11),
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
          Positioned(
            left: 20,
            right: 20,
            top: _pick(c, 376, 306),
            height: _pick(c, 92, 80),
            child: _buildLandscapeDiagBox(c),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 488, 402),
            child: FeedbackSectionLabel(_t('feedback.moreHelpTitle')),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 516, 426),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => context.push(MeRoutes.help),
                child: Text(
                  _t('feedback.faqLink'),
                  style: TextStyle(
                    fontSize: _pick(c, 12.5, 12),
                    height: 15 / _pick(c, 12.5, 12),
                    color: AppTokens.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            top: _pick(c, 542, 448),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => launchUrl(
                  Uri.parse(AppUrls.issues),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text(
                  _t('feedback.issuesLink'),
                  style: TextStyle(
                    fontSize: _pick(c, 12.5, 12),
                    height: 15 / _pick(c, 12.5, 12),
                    color: AppTokens.brandDeep,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeDiagBox(bool c) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.feedbackDiagBg,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        Positioned(
          left: _pick(c, 16, 12),
          top: _pick(c, 12, 8),
          child: Text(
            _t('feedback.diagTitle'),
            style: TextStyle(
              fontSize: _pick(c, 13, 12.5),
              height: 16 / _pick(c, 13, 12.5),
              fontWeight: FontWeight.w600,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        Positioned(
          left: _pick(c, 16, 12),
          right: _pick(c, 16, 12),
          top: _pick(c, 42, 37),
          child: Text(
            _t('feedback.diagSubtitleWide'),
            style: TextStyle(
              fontSize: _pick(c, 11.5, 11),
              height: 14 / _pick(c, 11.5, 11),
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        Positioned(
          right: _pick(c, 16, 12),
          top: _pick(c, 4, 1),
          child: FeedbackDiagToggle(
            enabled: _diag,
            onChanged: (v) => setState(() => _diag = v),
          ),
        ),
      ],
    );
  }

  Widget _buildLandscapeFormCard(ColorScheme cs, bool c, double cardH) {
    final descLength = _desc.text.characters.length;
    final footerDivY = _pick(c, 542, 442);
    return SizedBox(
      height: cardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTokens.feedbackCardBorder),
              ),
            ),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 24, 16),
            child: FeedbackSectionLabel(_t('feedback.typeLabel')),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 52, 38),
            right: 28,
            height: _pick(c, 68, 56),
            child: Row(
              children: [
                for (var i = 0; i < _types.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: _buildLandscapeTypeCard(_types[i], c)),
                ],
              ],
            ),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 140, 110),
            child: FeedbackSectionLabel(_t('feedback.descLabel')),
          ),
          Positioned(
            left: 90,
            top: _pick(c, 142, 112),
            child: Text(
              _t('feedback.descRequired'),
              style: const TextStyle(
                fontSize: 11,
                height: 13 / 11,
                color: AppTokens.danger,
              ),
            ),
          ),
          Positioned(
            left: 28,
            right: 28,
            top: _pick(c, 166, 134),
            height: _pick(c, 148, 106),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTokens.feedbackFieldBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTokens.feedbackCardBorder),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: TextField(
                    controller: _desc,
                    maxLength: _maxDesc,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    cursorColor: AppTokens.brandDeep,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 15 / 12.5,
                      color: AppTokens.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: _t('feedback.descHint'),
                      hintMaxLines: 3,
                      hintStyle: const TextStyle(
                        fontSize: 12.5,
                        height: 15 / 12.5,
                        color: AppTokens.textTertiary,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      counterText: '',
                      contentPadding: EdgeInsets.fromLTRB(
                        _pick(c, 16, 14),
                        _pick(c, 16, 10),
                        _pick(c, 16, 14),
                        28,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Positioned(
                  right: _pick(c, 16, 12),
                  bottom: _pick(c, 13, 8),
                  child: IgnorePointer(
                    child: Text(
                      _t('feedback.descCount', {'count': '$descLength'}),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 13 / 11,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 334, 256),
            child: FeedbackSectionLabel(_t('feedback.shotLabel')),
          ),
          Positioned(
            left: 132,
            top: _pick(c, 336, 258),
            child: Text(
              _t('feedback.shotCountHint'),
              style: const TextStyle(
                fontSize: 11.5,
                height: 14 / 11.5,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 360, 280),
            right: 28,
            height: _pick(c, 72, 66),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_shots.length < _maxShots)
                  Flexible(
                    fit: FlexFit.loose,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => unawaited(_pickShots()),
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          height: _pick(c, 72, 66),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: _pick(c, 72, 66),
                                height: _pick(c, 72, 66),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    const Positioned.fill(
                                      child: CustomPaint(
                                        painter: FeedbackDashedBoxPainter(),
                                      ),
                                    ),
                                    SvgPicture.string(
                                      _plusGraySvg,
                                      width: _pick(c, 20, 18),
                                      height: _pick(c, 20, 18),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(width: _pick(c, 16, 12)),
                              Flexible(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    top: _pick(c, 12, 6),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _t('feedback.shotUploadTitle'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: _pick(c, 12.5, 12),
                                          height: 15 / _pick(c, 12.5, 12),
                                          fontWeight: FontWeight.w500,
                                          color: AppTokens.textSecondary,
                                        ),
                                      ),
                                      SizedBox(height: _pick(c, 9, 4)),
                                      Text(
                                        _t('feedback.shotUploadSubWide'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: _pick(c, 11.5, 11),
                                          height: 14 / _pick(c, 11.5, 11),
                                          color: AppTokens.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_shots.isNotEmpty) ...[
                  if (_shots.length < _maxShots) const SizedBox(width: 24),
                  Flexible(
                    child: SizedBox(
                      height: _pick(c, 72, 66),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < _shots.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Align(
                                alignment: Alignment.topLeft,
                                child: FeedbackShotThumb(
                                  key: ValueKey(_shots[i]),
                                  path: _shots[i],
                                  removeLabel: _t('feedback.shotRemove'),
                                  onRemove: () =>
                                      setState(() => _shots.removeAt(i)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 28,
            top: _pick(c, 452, 364),
            child: FeedbackSectionLabel(_t('feedback.contactLabel')),
          ),
          Positioned(
            left: 28,
            right: 28,
            top: _pick(c, 478, 388),
            height: _pick(c, 40, 36),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTokens.feedbackFieldBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTokens.feedbackCardBorder),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Row(
                    children: [
                      SizedBox(width: _pick(c, 14, 12)),
                      SvgPicture.string(
                        FeedbackSvgs.mail,
                        width: 18,
                        height: 18,
                      ),
                      SizedBox(width: _pick(c, 10, 8)),
                      Expanded(
                        child: TextField(
                          controller: _contact,
                          cursorColor: AppTokens.brandDeep,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 15 / 12.5,
                            color: AppTokens.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: _t('feedback.contactHint'),
                            hintStyle: const TextStyle(
                              fontSize: 12.5,
                              height: 15 / 12.5,
                              color: AppTokens.textTertiary,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: footerDivY,
            child: Container(height: 1, color: AppTokens.feedbackCardBorder),
          ),
          Positioned(
            left: 28,
            top: footerDivY + _pick(c, 27, 19),
            child: SvgPicture.string(FeedbackSvgs.lock, width: 14, height: 14),
          ),
          Positioned(
            left: 50,
            top: footerDivY + _pick(c, 27, 19),
            child: Text(
              _t('feedback.privacy'),
              style: const TextStyle(
                fontSize: 11.5,
                height: 14 / 11.5,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
          Positioned(
            right: 28,
            top: footerDivY + _pick(c, 13, 8),
            width: 200,
            height: _pick(c, 42, 36),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cs.primary,
                foregroundColor: AppTokens.textPrimary,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => unawaited(_submit()),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.string(FeedbackSvgs.send, width: 16, height: 16),
                  const SizedBox(width: 8),
                  Text(
                    _t('feedback.submit'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 16 / 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeTypeCard(FeedbackTypeOption option, bool c) {
    final selected = _typeId == option.id;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => setState(() => _typeId = option.id),
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? AppTokens.cacheMintSoft
                      : AppTokens.feedbackFieldBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected
                        ? AppTokens.brandDeep
                        : AppTokens.feedbackCardBorder,
                    width: selected ? 1.5 : 1,
                  ),
                ),
              ),
            ),
            Positioned(
              left: _pick(c, 12, 10),
              top: _pick(c, 12, 8),
              child: SvgPicture.string(
                option.svg,
                width: _pick(c, 20, 18),
                height: _pick(c, 20, 18),
              ),
            ),
            Positioned(
              left: _pick(c, 38, 32),
              top: _pick(c, 11, 9),
              child: Text(
                _t(option.titleKey),
                style: TextStyle(
                  fontSize: _pick(c, 13, 12.5),
                  height: 16 / _pick(c, 13, 12.5),
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? AppTokens.brandDeep : AppTokens.textPrimary,
                ),
              ),
            ),
            Positioned(
              left: _pick(c, 12, 10),
              right: 8,
              top: _pick(c, 42, 35),
              child: Text(
                _t(option.subKey),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: _pick(c, 10.5, 10),
                  height: 13 / _pick(c, 10.5, 10),
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
            if (selected)
              Positioned(
                right: 8,
                top: _pick(c, 8, 6),
                child: SvgPicture.string(
                  FeedbackSvgs.check,
                  width: 14,
                  height: 14,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

double _pick(bool compact, double full, double compactValue) =>
    compact ? compactValue : full;
const _plusGraySvg =
    '<svg width="20" height="20" viewBox="0 0 20 20" fill="none" '
    'xmlns="http://www.w3.org/2000/svg">'
    '<path d="M10 4.1667V15.8333M4.1667 10H15.8333" stroke="#9C93A1" '
    'stroke-width="1.8" stroke-linecap="round"/></svg>';
