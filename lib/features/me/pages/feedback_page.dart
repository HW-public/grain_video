import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/feedback_platform.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/local_file_image.dart';
import 'package:grain_video/features/me/widgets/feedback_svgs.dart';
import 'package:grain_video/core/constants/urls.dart';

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

typedef _TypeOption = ({
  String id,
  String titleKey,
  String subKey,
  String svg,
  Color tile,
});

class _FeedbackPageState extends State<FeedbackPage> {
  static const int _maxDesc = 500;
  static const int _minDesc = 10;
  static const int _maxShots = 3;

  static const List<_TypeOption> _types = [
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

  _TypeOption get _type => _types.firstWhere((t) => t.id == _typeId);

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
          _DiagCard(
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
                _SectionLabel(_t('feedback.typeLabel')),
                const SizedBox(height: 8),
                for (var i = 0; i < _types.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  _TypeRow(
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
                    _SectionLabel(_t('feedback.descLabel')),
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
                _SectionLabel(_t('feedback.shotLabel')),
                const SizedBox(height: 6),
                if (_shots.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _shots.length; i++)
                        _ShotThumb(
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
                  _UploadBar(
                    title: _t('feedback.shotUploadTitle'),
                    subtitle: _t('feedback.shotUploadSub'),
                    onTap: () => unawaited(_pickShots()),
                  ),
                const SizedBox(height: 14),
                _SectionLabel(_t('feedback.contactLabel')),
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
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13.5,
        height: 16 / 13.5,
        fontWeight: FontWeight.w600,
        color: AppTokens.textPrimary,
      ),
    );
  }
}

class _DiagCard extends StatelessWidget {
  const _DiagCard({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppTokens.feedbackDiagBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: SvgPicture.string(
                FeedbackSvgs.brandLogo,
                width: 26,
                height: 26,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  FlutterI18n.translate(context, 'feedback.diagTitle'),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 17 / 14,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.feedbackMintInk,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  FlutterI18n.translate(context, 'feedback.diagSubtitle'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _DiagToggle(enabled: enabled, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _DiagToggle extends StatelessWidget {
  const _DiagToggle({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: enabled,
      child: GestureDetector(
        key: const Key('feedback-diag-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!enabled),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            alignment: enabled ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: enabled
                  ? AppTokens.defaultPalette.primary
                  : AppTokens.feedbackToggleOff,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.option,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final _TypeOption option;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 44,
        foregroundDecoration: selected
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTokens.defaultPalette.primary),
              )
            : null,
        decoration: BoxDecoration(
          color: selected
              ? AppTokens.feedbackDiagBg
              : AppTokens.feedbackFieldBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const SizedBox(width: 10),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: option.tile,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: SvgPicture.string(option.svg, width: 20, height: 20),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 15 / 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? AppTokens.feedbackMintInk
                          : AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 13 / 10.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 16),
              child: selected
                  ? SvgPicture.string(FeedbackSvgs.check, width: 14, height: 14)
                  : const SizedBox(width: 14, height: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _UploadBar extends StatelessWidget {
  const _UploadBar({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: CustomPaint(
        painter: const _DashedBoxPainter(),
        child: SizedBox(
          height: 66,
          width: double.infinity,
          child: Row(
            children: [
              const SizedBox(width: 14),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTokens.feedbackDiagBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Center(
                  child: SvgPicture.string(
                    FeedbackSvgs.plus,
                    width: 18,
                    height: 18,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 15 / 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 13 / 10.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// 上传框：浅底 + 圆角虚线描边（Figma 320:15557：r10、虚线 5/4、1.5px #CBD8D1）。
class _DashedBoxPainter extends CustomPainter {
  const _DashedBoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0.75, 0.75, size.width - 1.5, size.height - 1.5);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas.drawRRect(rrect, Paint()..color = AppTokens.feedbackUploadBg);
    final stroke = Paint()
      ..color = AppTokens.feedbackDashBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + 5, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), stroke);
        distance = end + 4;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBoxPainter oldDelegate) => false;
}

class _ShotThumb extends StatelessWidget {
  const _ShotThumb({
    super.key,
    required this.path,
    required this.removeLabel,
    required this.onRemove,
  });

  final String path;
  final String removeLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 66,
      height: 66,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LocalFileImage(
              path,
              width: 66,
              height: 66,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                color: AppTokens.feedbackFieldBg,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.broken_image_outlined,
                  size: 20,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ),
          Positioned(
            top: 3,
            right: 3,
            child: Semantics(
              button: true,
              label: removeLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: Color(0x99000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
