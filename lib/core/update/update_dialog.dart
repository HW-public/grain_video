import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../exceptions/error_text.dart';
import '../services/app_logger.dart';
import '../theme/tokens.dart';
import '../widgets/app_dialog.dart';
import 'app_release.dart';
import 'app_updater.dart';

/// 更新弹窗（Figma 320:13892 关于-升级对话框 / 320:14623 关于-强制更新对话框）：
/// - 普通版：圆形箭头图标 + 标题 + 版本胶囊/日期 + 「更新内容」分类标签卡
///   + 薄荷绿「立即更新」+「稍后提醒」。
/// - 强制版：圆形警示图标 + 「重要安全更新」徽标 + 说明 + 红点日志卡
///   + 珊瑚红「立即更新至 vX.Y.Z」+「查看帮助」，禁止返回/点外部关闭。
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({super.key, required this.release});

  final AppRelease release;

  /// 弹出更新弹窗（优先挂根 Navigator；未注入根 key 时回退 [fallbackContext]）。
  static Future<void> show(
    AppRelease release, {
    BuildContext? fallbackContext,
  }) {
    final context = appRootNavigatorKey?.currentContext ?? fallbackContext;
    if (context == null) return Future<void>.value();
    return showDialog<void>(
      context: context,
      barrierDismissible: !release.force,
      builder: (_) => AppUpdateDialog(release: release),
    );
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  double? _progress;
  String _currentVersion = AppUpdater.cachedVersion;

  @override
  void initState() {
    super.initState();
    unawaited(
      AppUpdater.currentVersion()
          .then((v) {
            if (mounted && v.isNotEmpty) setState(() => _currentVersion = v);
          })
          .catchError((Object _) {}),
    );
  }

  List<_NoteBlock> get _noteBlocks => _parseNotes(widget.release.notes);

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final force = release.force;
    final downloading = _progress != null;
    final cs = Theme.of(context).colorScheme;
    final blocks = _noteBlocks;
    final current = _currentVersion.isEmpty ? '—' : _currentVersion;

    return PopScope(
      canPop: !force,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 326,
            maxHeight: MediaQuery.sizeOf(context).height * 0.68,
          ),
          child: Material(
            color: cs.surface,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: force
                      ? AppTokens.updateForceBorder
                      : AppTokens.updateCardBorder,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (force)
                          ..._buildForceHeader(current)
                        else
                          ..._buildNormalHeader(release),
                        if (blocks.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Flexible(
                            child: force
                                ? _ForceNotesCard(blocks: blocks)
                                : _NormalNotesCard(
                                    blocks: blocks,
                                    current: current,
                                    latest: release.version,
                                  ),
                          ),
                        ],
                        if (downloading) ...[
                          const SizedBox(height: 14),
                          _ProgressBar(
                            progress: _progress!,
                            color: force ? AppTokens.danger : cs.primary,
                            trackColor: cs.primary.withValues(alpha: 0.12),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 42,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: force
                                  ? AppTokens.danger
                                  : cs.primary,
                              foregroundColor: force
                                  ? Colors.white
                                  : AppTokens.textPrimary,
                              disabledBackgroundColor:
                                  (force ? AppTokens.danger : cs.primary)
                                      .withValues(alpha: 0.6),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: downloading ? null : _downloadAndInstall,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (downloading)
                                  const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTokens.textPrimary,
                                    ),
                                  )
                                else
                                  const Icon(Icons.download_rounded, size: 16),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    downloading
                                        ? FlutterI18n.translate(
                                            context,
                                            'update.downloading',
                                          )
                                        : force
                                        ? FlutterI18n.translate(
                                            context,
                                            'update.forceNow',
                                            translationParams: {
                                              'version': release.version,
                                            },
                                          )
                                        : FlutterI18n.translate(
                                            context,
                                            'update.now',
                                          ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 36,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTokens.textTertiary,
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: force
                                ? _openHelp
                                : downloading
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: Text(
                              FlutterI18n.translate(
                                context,
                                force ? 'update.helpLink' : 'update.later',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!force)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Tooltip(
                          message: FlutterI18n.translate(
                            context,
                            'common.cancel',
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: downloading
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: const SizedBox(
                              width: 24,
                              height: 24,
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: AppTokens.textTertiary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildNormalHeader(AppRelease release) {
    return [
      const Center(
        child: SizedBox.square(
          dimension: 52,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.cacheMintSoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: SizedBox.square(
                dimension: 30,
                child: CustomPaint(painter: _CircleArrowPainter()),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        FlutterI18n.translate(context, 'update.newVersion'),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 17,
          height: 21 / 17,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      ),
      const SizedBox(height: 9),
      Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.cacheMintSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'v${release.version}',
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 14 / 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.brandDeep,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                release.date != null
                    ? '${release.date} · ${FlutterI18n.translate(context, 'update.recommended')}'
                    : FlutterI18n.translate(context, 'update.recommended'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  height: 13 / 11,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildForceHeader(String current) {
    return [
      const Center(
        child: SizedBox.square(
          dimension: 52,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.updateForceSoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: SizedBox.square(
                dimension: 30,
                child: CustomPaint(painter: _WarningTrianglePainter()),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
          decoration: BoxDecoration(
            color: AppTokens.updateForceSoft,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            FlutterI18n.translate(context, 'update.forceTag'),
            style: const TextStyle(
              fontSize: 10.5,
              height: 13 / 10.5,
              fontWeight: FontWeight.w600,
              color: AppTokens.updateForceTag,
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        FlutterI18n.translate(context, 'update.forceTitle'),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 17,
          height: 21 / 17,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        FlutterI18n.translate(
          context,
          'update.forceDesc',
          translationParams: {
            'current': current,
            'latest': widget.release.version,
          },
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 11.5,
          height: 16 / 11.5,
          color: AppTokens.textSecondary,
        ),
      ),
    ];
  }

  Future<void> _openHelp() async {
    try {
      await launchUrl(
        Uri.parse('https://github.com/HW-public/grain_video/issues'),
        mode: LaunchMode.externalApplication,
      );
    } on Object catch (e) {
      AppLogger.w('update', 'open help failed', e);
    }
  }

  Future<void> _downloadAndInstall() async {
    try {
      AppLogger.i('update', 'tap install ${widget.release.tagName}');
      setState(() => _progress = 0);
      final apk = await AppUpdater.downloadApk(
        widget.release,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop();
      final result = await AppUpdater.installApk(apk);
      AppLogger.i('update', 'installer ${result.type.name}: ${result.message}');
      if (result.type != ResultType.done) {
        // 弹窗已 pop，失败提示要挂在根 Overlay 上继续显示。
        final target = appRootNavigatorKey?.currentState?.overlay?.context;
        if (target == null || !target.mounted) return;
        showAppToast(
          target,
          '安装失败：${result.message}',
          icon: Icons.error_outline,
          scope: AppToastScope.global,
        );
      }
    } on Object catch (e) {
      AppLogger.e('update', 'download/install failed', e);
      if (!mounted) return;
      setState(() => _progress = null);
      final target = appRootNavigatorKey?.currentState?.overlay?.context;
      if (target == null || !target.mounted) return;
      showAppToast(
        target,
        friendlyError(target, e),
        icon: Icons.error_outline,
        scope: AppToastScope.global,
      );
    }
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: trackColor,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            '${(progress * 100).toStringAsFixed(0)}%',
            style: const TextStyle(fontSize: 11, color: AppTokens.textTertiary),
          ),
        ),
      ],
    );
  }
}

class _NormalNotesCard extends StatelessWidget {
  const _NormalNotesCard({
    required this.blocks,
    required this.current,
    required this.latest,
  });

  final List<_NoteBlock> blocks;
  final String current;
  final String latest;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTokens.updateNotesBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTokens.cacheCardBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'update.notesTitle'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  'v$current → v$latest',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(
            height: 1,
            thickness: 1,
            color: AppTokens.cacheCardBorder,
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < blocks.length; i++)
                    _NormalNoteRow(block: blocks[i], first: i == 0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NormalNoteRow extends StatelessWidget {
  const _NormalNoteRow({required this.block, required this.first});

  final _NoteBlock block;
  final bool first;

  @override
  Widget build(BuildContext context) {
    if (block.heading) {
      return Padding(
        padding: EdgeInsets.only(top: first ? 0 : 10, bottom: 6),
        child: Text(
          block.text,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      );
    }
    final tag = block.tag;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tag != null) ...[
            Container(
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: switch (tag) {
                  _NoteTag.feat => AppTokens.cacheMintSoft,
                  _NoteTag.improve => AppTokens.cacheBlueTile,
                  _NoteTag.fix => AppTokens.cacheAmberTile,
                },
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                FlutterI18n.translate(context, switch (tag) {
                  _NoteTag.feat => 'update.tagFeat',
                  _NoteTag.improve => 'update.tagImprove',
                  _NoteTag.fix => 'update.tagFix',
                }),
                style: TextStyle(
                  fontSize: 10,
                  height: 12 / 10,
                  fontWeight: FontWeight.w600,
                  color: switch (tag) {
                    _NoteTag.feat => AppTokens.brandDeep,
                    _NoteTag.improve => AppTokens.cacheBlueIcon,
                    _NoteTag.fix => AppTokens.cacheTagText,
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                block.text,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 15 / 11.5,
                  color: AppTokens.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ForceNotesCard extends StatelessWidget {
  const _ForceNotesCard({required this.blocks});

  final List<_NoteBlock> blocks;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTokens.updateForceNotesBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTokens.updateForceNotesBorder),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < blocks.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _ForceNoteRow(block: blocks[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _ForceNoteRow extends StatelessWidget {
  const _ForceNoteRow({required this.block});

  final _NoteBlock block;

  @override
  Widget build(BuildContext context) {
    if (block.heading) {
      return Text(
        block.text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 5, left: 2, right: 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.danger,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: 6),
          ),
        ),
        Expanded(
          child: Text(
            block.text,
            style: const TextStyle(
              fontSize: 11.5,
              height: 15 / 11.5,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

enum _NoteTag { feat, improve, fix }

/// 更新日志解析后的一个块：小节标题或条目（可带 新功能/优化/修复 标签）。
class _NoteBlock {
  const _NoteBlock(this.text, {this.heading = false, this.tag});

  final String text;
  final bool heading;
  final _NoteTag? tag;
}

/// 解析 release notes：`#` 标题 → 小节标题；支持 Conventional Commits
/// （`feat:`/`fix:`/`perf:` 等）与中文前缀（`新增`/`修复`/`优化`）映射彩色标签。
List<_NoteBlock> _parseNotes(String raw) {
  final blocks = <_NoteBlock>[];
  final headingRe = RegExp(r'^#{1,6}\s*');
  final bulletRe = RegExp(r'^[-*•·]\s*');
  final tagRe = RegExp(
    r'^(feat|fix|perf|refactor|style)(?:\([^)]*\))?\s*[:：]\s*',
    caseSensitive: false,
  );
  final cnTagRe = RegExp(r'^(新功能|新增|修复|优化|改进)\s*[:：]?\s*');
  for (final line in raw.split('\n')) {
    var text = line.trim();
    if (text.isEmpty) continue;
    final heading = headingRe.firstMatch(text);
    if (heading != null) {
      text = text.substring(heading.end).trim();
      if (text.isEmpty) continue;
      blocks.add(_NoteBlock(_stripInlineMarkdown(text), heading: true));
      continue;
    }
    text = text.replaceFirst(bulletRe, '').trim();
    _NoteTag? tag;
    final m = tagRe.firstMatch(text);
    if (m != null) {
      final kind = m.group(1)!.toLowerCase();
      tag = switch (kind) {
        'feat' => _NoteTag.feat,
        'fix' => _NoteTag.fix,
        _ => _NoteTag.improve,
      };
      text = text.substring(m.end).trim();
    } else {
      final cm = cnTagRe.firstMatch(text);
      if (cm != null) {
        final label = cm.group(1)!;
        tag = switch (label) {
          '新功能' || '新增' => _NoteTag.feat,
          '修复' => _NoteTag.fix,
          _ => _NoteTag.improve,
        };
        text = text.substring(cm.end).trim();
      }
    }
    if (text.isEmpty) continue;
    blocks.add(_NoteBlock(_stripInlineMarkdown(text), tag: tag));
  }
  return blocks;
}

/// 去掉行内 Markdown 标记（加粗、代码、链接），只留可读文字。
String _stripInlineMarkdown(String text) {
  var s = text;
  s = s.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '');
  s = s.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
  return s.trim();
}

/// 30×30 圆形向上箭头（Figma 320:13951）。
class _CircleArrowPainter extends CustomPainter {
  const _CircleArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final center = size.center(Offset.zero);
    canvas.drawCircle(center, 10.5, paint);
    final path = Path()
      ..moveTo(center.dx, center.dy + 5.5)
      ..lineTo(center.dx, center.dy - 5.5)
      ..moveTo(center.dx - 4, center.dy - 1.5)
      ..lineTo(center.dx, center.dy - 5.5)
      ..lineTo(center.dx + 4, center.dy - 1.5);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CircleArrowPainter oldDelegate) => false;
}

/// 30×30 警示三角（Figma 320:14680）。
class _WarningTrianglePainter extends CustomPainter {
  const _WarningTrianglePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTokens.updateForceIcon
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(15, 4.5)
      ..lineTo(26.5, 24.5)
      ..lineTo(3.5, 24.5)
      ..close();
    canvas.drawPath(path, paint);
    canvas.drawLine(const Offset(15, 12), const Offset(15, 18.5), paint);
    canvas.drawCircle(
      const Offset(15, 21.5),
      1.3,
      Paint()..color = paint.color,
    );
  }

  @override
  bool shouldRepaint(_WarningTrianglePainter oldDelegate) => false;
}
