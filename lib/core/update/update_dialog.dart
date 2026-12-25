import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/update/note_block.dart';
import 'package:grain_video/core/update/widgets/circle_arrow_painter.dart';
import 'package:grain_video/core/update/widgets/update_notes_card.dart';
import 'package:grain_video/core/update/widgets/update_progress_bar.dart';
import 'package:grain_video/core/update/widgets/warning_triangle_painter.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/urls.dart';

/// 更新弹窗（Figma 320:13892 关于-升级对话框 / 320:14623 关于-强制更新对话框）：
/// - 普通版：圆形箭头图标 + 标题 + 版本胶囊/日期 + 「更新内容」分类标签卡
///   + 薄荷绿「立即更新」+「稍后提醒」。
/// - 强制版：圆形警示图标 + 「重要安全更新」徽标 + 标题 + 版本胶囊/日期
///   + 「更新内容」分类标签卡 + 珊瑚红「立即更新至 vX.Y.Z」+「查看帮助」，
///   禁止返回/点外部关闭。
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

  List<NoteBlock> _noteBlocks(BuildContext context) {
    final blocks = parseNotes(widget.release.notes);
    final title = FlutterI18n.translate(context, 'update.notesTitle');
    if (blocks.isNotEmpty &&
        blocks.first.heading &&
        blocks.first.text == title) {
      return blocks.sublist(1);
    }
    return blocks;
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final force = release.force;
    final screenSize = MediaQuery.sizeOf(context);
    final phone = Breakpoints.isHandset(screenSize);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final dialogMaxWidth = phone ? 326.0 : (landscape ? 560.0 : 460.0);
    final wideLandscape =
        landscape &&
        !phone &&
        Breakpoints.fromWidth(screenSize.width) == WindowSizeClass.expanded;
    final notesMaxHeight = phone ? 204.0 : (landscape ? 196.0 : 290.0);
    final forceNotesMaxHeight = phone ? 132.0 : (landscape ? 140.0 : 190.0);
    final downloading = _progress != null;
    final cs = Theme.of(context).colorScheme;
    final blocks = _noteBlocks(context);
    final nonHeading = [
      for (final b in blocks)
        if (!b.heading) b,
    ];
    final bullets = nonHeading.isNotEmpty ? nonHeading : blocks;
    final current = _currentVersion.isEmpty ? '—' : _currentVersion;

    return PopScope(
      canPop: !force,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: dialogMaxWidth,
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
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
                padding: EdgeInsets.fromLTRB(
                  phone ? 20 : 24,
                  16,
                  phone ? 20 : 24,
                  8,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (force)
                          ..._buildForceHeader(
                            release,
                            phone,
                            wideLandscape,
                            current,
                          )
                        else
                          ..._buildNormalHeader(release, phone),
                        if (blocks.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Flexible(
                            child: force && wideLandscape
                                ? ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: forceNotesMaxHeight,
                                    ),
                                    child: _ForceBulletsCard(blocks: bullets),
                                  )
                                : ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: force
                                          ? forceNotesMaxHeight
                                          : notesMaxHeight,
                                    ),
                                    child: UpdateNotesCard(
                                      blocks: blocks,
                                      current: current,
                                      latest: release.version,
                                      force: force,
                                    ),
                                  ),
                          ),
                        ],
                        if (downloading) ...[
                          const SizedBox(height: 10),
                          UpdateProgressBar(
                            progress: _progress!,
                            color: force ? AppTokens.danger : cs.primary,
                            trackColor: cs.primary.withValues(alpha: 0.12),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 40,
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
                                    style: TextStyle(
                                      fontSize: force ? 13.5 : 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 28,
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
                              style: TextStyle(
                                fontSize: force ? 12 : 12.5,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!force)
                      Positioned(
                        top: -2,
                        right: 0,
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

  List<Widget> _buildNormalHeader(AppRelease release, bool phone) {
    return [
      Center(
        child: SizedBox.square(
          dimension: 44,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.cacheMintSoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: SizedBox.square(
                dimension: 26,
                child: CustomPaint(painter: CircleArrowPainter()),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        FlutterI18n.translate(context, 'update.newVersion'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: phone ? 17 : 19,
          height: phone ? 21 / 17 : 22 / 19,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      ),
      const SizedBox(height: 6),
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
                style: TextStyle(
                  fontSize: 11.5,
                  height: 14 / 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildForceHeader(
    AppRelease release,
    bool phone,
    bool wide,
    String current,
  ) {
    return [
      Center(
        child: SizedBox.square(
          dimension: 44,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.updateForceSoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: SizedBox.square(
                dimension: 26,
                child: CustomPaint(painter: WarningTrianglePainter()),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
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
      const SizedBox(height: 8),
      Text(
        FlutterI18n.translate(context, 'update.forceTitle'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: phone ? 17 : 19,
          height: phone ? 21 / 17 : 22 / 19,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      ),
      const SizedBox(height: 8),
      if (wide)
        Text(
          FlutterI18n.translate(
            context,
            'update.forceDescWide',
            translationParams: {'current': current, 'version': release.version},
          ),
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.5,
            height: 17 / 12.5,
            color: AppTokens.textSecondary,
          ),
        )
      else
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTokens.updateForceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'v${release.version}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 14 / 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.updateForceTag,
                  ),
                ),
              ),
              if (release.date != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    release.date!,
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
            ],
          ),
        ),
    ];
  }

  Future<void> _openHelp() async {
    // 应用内帮助中心压在强制更新弹窗之上，返回后回到弹窗继续更新。
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      try {
        unawaited(
          router.push<void>(AppRoutes.meHelp).catchError((Object e) {
            AppLogger.w(LogTag.update, 'open in-app help failed', e);
          }),
        );
        return;
      } on Object catch (e) {
        AppLogger.w(LogTag.update, 'open in-app help failed', e);
      }
    }
    try {
      await launchUrl(
        Uri.parse(AppUrls.issues),
        mode: LaunchMode.externalApplication,
      );
    } on Object catch (e) {
      AppLogger.w(LogTag.update, 'open help failed', e);
    }
  }

  Future<void> _downloadAndInstall() async {
    try {
      AppLogger.i(LogTag.update, 'tap install ${widget.release.tagName}');
      setState(() => _progress = 0);
      final apk = await AppUpdater.downloadApk(
        widget.release,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop();
      final result = await AppUpdater.installApk(apk);
      AppLogger.i(
        LogTag.update,
        'installer ${result.type.name}: ${result.message}',
      );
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
      AppLogger.e(LogTag.update, 'download/install failed', e);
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

class _ForceBulletsCard extends StatelessWidget {
  const _ForceBulletsCard({required this.blocks});

  final List<NoteBlock> blocks;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTokens.updateForceNotesBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTokens.updateForceNotesBorder),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < blocks.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 4.5),
                      child: SizedBox.square(
                        dimension: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppTokens.danger,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        blocks[i].text,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 15 / 12.5,
                          color: AppTokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
