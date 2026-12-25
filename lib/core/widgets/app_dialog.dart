import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 确认对话框：手机用移动端确认卡（320:14836 的 326 宽 / 64 圆图标 / 42 高按钮），
/// 平板横屏用 318:10567（420 宽）、平板竖屏用 318:10658（356 宽）的 DangerDelete 组件。
/// 稿内文案到按钮的大段固定留白收紧为 20；danger=true 用珊瑚红实心确认钮与垃圾桶图标。
/// 返回 true=确认，false/null=取消。
Future<bool?> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String cancelLabel,
  required String confirmLabel,
  bool danger = false,
}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final cs = Theme.of(dialogContext).colorScheme;
      final size = MediaQuery.sizeOf(dialogContext);
      final phone = Breakpoints.isHandset(size);
      final landscape =
          MediaQuery.orientationOf(dialogContext) == Orientation.landscape;
      final maxWidth = phone ? 326.0 : (landscape ? 420.0 : 356.0);
      final hPad = phone ? 20.0 : 24.0;
      final iconBox = phone ? 64.0 : 44.0;
      final iconInner = phone ? 28.0 : 22.0;
      final cardRadius = phone ? 18.0 : 20.0;
      final iconGap = phone ? 14.0 : 12.0;
      final titleSize = phone ? 17.0 : 16.0;
      final titleHeight = phone ? 21 / 17 : 20 / 16;
      final btnHeight = phone ? 42.0 : 40.0;
      final btnGap = phone ? 10.0 : 8.0;
      final accent = danger ? AppTokens.danger : cs.primary;
      final hasMessage = message != null && message.isNotEmpty;
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: AppTokens.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(cardRadius),
              side: phone
                  ? BorderSide.none
                  : const BorderSide(color: Color(0xFFE6EFEA)),
            ),
            elevation: 8,
            shadowColor: const Color(0x26000000),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 20, hPad, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    key: const ValueKey('app-confirm-icon-bg'),
                    width: iconBox,
                    height: iconBox,
                    decoration: BoxDecoration(
                      color: danger
                          ? const Color(0xFFFDEEEC)
                          : accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(
                        phone ? iconBox / 2 : 13,
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        danger
                            ? Icons.delete_outline_rounded
                            : Icons.help_outline_rounded,
                        size: iconInner,
                        color: accent,
                      ),
                    ),
                  ),
                  SizedBox(height: iconGap),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: titleSize,
                      height: titleHeight,
                      fontWeight: phone ? FontWeight.w700 : FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  if (hasMessage) ...[
                    const SizedBox(height: 10),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 16 / 12,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: btnHeight,
                    child: Row(
                      children: [
                        Expanded(
                          child: Material(
                            color: phone
                                ? const Color(0xFFF4F6F5)
                                : const Color(0xFFF8FBFA),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: phone
                                  ? BorderSide.none
                                  : const BorderSide(
                                      color: AppTokens.cacheCardBorder,
                                    ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () =>
                                  Navigator.of(dialogContext).pop(false),
                              child: Center(
                                child: Text(
                                  cancelLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    height: 16 / 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppTokens.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: btnGap),
                        Expanded(
                          child: Material(
                            color: accent,
                            borderRadius: BorderRadius.circular(10),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () =>
                                  Navigator.of(dialogContext).pop(true),
                              child: Center(
                                child: Text(
                                  confirmLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 16 / 13,
                                    fontWeight: FontWeight.w600,
                                    color: danger ? Colors.white : cs.onPrimary,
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
            ),
          ),
        ),
      );
    },
  );
}

/// 根 Navigator key：由 app 层构建路由时注入，供全局弹窗与全局 Toast 使用。
GlobalKey<NavigatorState>? appRootNavigatorKey;

/// Toast 显示范围。
enum AppToastScope {
  /// 挂当前页面最近的 Overlay，并随触发它的路由退出而立即收起（默认）。
  local,

  /// 挂根 Overlay：跨页面或退出原页面后仍显示（需调用方显式指定）。
  global,
}

/// 全局轻提示 Toast（Figma 317:10153 平板端-全局Toast）：
/// 深墨绿 #1D2723 胶囊 + 9% 白描边 + 柔和投影 + 语义图标；
/// 支持右侧快捷操作（撤销/重试/去清理）与底部 3px 进度条变体。
void showAppToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_outline,
  AppToastScope scope = AppToastScope.local,
  String? actionLabel,
  VoidCallback? onAction,
  double? progress,
  Duration duration = const Duration(seconds: 2),
}) {
  final route = scope == AppToastScope.local ? ModalRoute.of(context) : null;
  final targetOverlay = switch (scope) {
    AppToastScope.local => Overlay.of(context),
    AppToastScope.global =>
      appRootNavigatorKey?.currentState?.overlay ?? Overlay.of(context),
  };
  late final OverlayEntry entry;
  var removed = false;
  void dismiss() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (toastContext) => Positioned(
      left: AppTokens.space4,
      right: AppTokens.space4,
      bottom: MediaQuery.of(toastContext).size.height * 0.10,
      child: Center(
        child: _ToastPill(
          message: message,
          icon: icon,
          actionLabel: actionLabel,
          progress: progress,
          onAction: onAction == null
              ? null
              : () {
                  dismiss();
                  onAction();
                },
        ),
      ),
    ),
  );
  targetOverlay.insert(entry);
  if (route != null) route.popped.then((_) => dismiss());
  Future<void>.delayed(duration, dismiss);
}

class _ToastPill extends StatelessWidget {
  const _ToastPill({
    required this.message,
    required this.icon,
    this.actionLabel,
    this.onAction,
    this.progress,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final isError = icon == Icons.error_outline || icon == Icons.error;
    final isWarn =
        icon == Icons.info_outline ||
        icon == Icons.warning_outlined ||
        icon == Icons.warning_amber_outlined;
    final isLoading = icon == Icons.sync || icon == Icons.refresh;
    final isProgress = progress != null;
    final accent = isError
        ? AppTokens.toastErrorInk
        : isWarn
        ? AppTokens.toastWarnInk
        : AppTokens.toastMint;
    final trailing = actionLabel ?? (isProgress ? _percent(progress!) : null);

    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, maxWidth: 460),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.space4,
          vertical: AppTokens.space3,
        ),
        decoration: BoxDecoration(
          color: AppTokens.toastBg,
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
          border: Border.all(color: AppTokens.toastBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x331D2723),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: accent,
                ),
              )
            else
              CustomPaint(
                size: const Size.square(18),
                painter: _ToastIconPainter(
                  kind: isProgress
                      ? _ToastIconKind.download
                      : isError
                      ? _ToastIconKind.error
                      : isWarn
                      ? _ToastIconKind.warning
                      : _ToastIconKind.success,
                  color: accent,
                  background: isError
                      ? AppTokens.toastErrorBg
                      : isWarn
                      ? AppTokens.toastWarnBg
                      : AppTokens.toastMint.withValues(alpha: 0.16),
                ),
              ),
            const SizedBox(width: AppTokens.space2),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.25,
                      color: Colors.white,
                    ),
                  ),
                  if (isProgress) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(1.5),
                      child: SizedBox(
                        width: 160,
                        height: 3,
                        child: LinearProgressIndicator(
                          value: progress!.clamp(0.0, 1.0),
                          backgroundColor: AppTokens.toastTrack,
                          valueColor: AlwaysStoppedAnimation(accent),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppTokens.space3),
              Container(width: 1, height: 18, color: AppTokens.toastDivider),
              const SizedBox(width: AppTokens.space2),
              if (onAction != null)
                InkWell(
                  onTap: onAction,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    child: Text(
                      trailing,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.toastMint,
                      ),
                    ),
                  ),
                )
              else
                Text(
                  trailing,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.toastMint,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String _percent(double value) =>
      '${(value.clamp(0.0, 1.0) * 100).round()}%';
}

enum _ToastIconKind { success, error, warning, download }

class _ToastIconPainter extends CustomPainter {
  const _ToastIconPainter({
    required this.kind,
    required this.color,
    required this.background,
  });

  final _ToastIconKind kind;
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 18);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (kind == _ToastIconKind.download) {
      stroke.strokeWidth = 1.35;
      final path = Path()
        ..moveTo(9, 3.375)
        ..lineTo(9, 10.5)
        ..moveTo(11.625, 7.875)
        ..lineTo(9, 10.5)
        ..lineTo(6.375, 7.875)
        ..moveTo(4.125, 13.875)
        ..lineTo(13.875, 13.875);
      canvas.drawPath(path, stroke);
      return;
    }

    canvas.drawCircle(const Offset(9, 9), 7.125, Paint()..color = background);
    stroke.strokeWidth = 1.05;
    canvas.drawCircle(const Offset(9, 9), 7.125, stroke);

    if (kind == _ToastIconKind.success) {
      stroke.strokeWidth = 1.35;
      final check = Path()
        ..moveTo(6.15, 9.225)
        ..lineTo(8.025, 11.10)
        ..lineTo(11.85, 7.05);
      canvas.drawPath(check, stroke);
    } else {
      stroke.strokeWidth = 1.5;
      final mark = Path()
        ..moveTo(9, 5.85)
        ..lineTo(9, 9.60)
        ..moveTo(9, 12.07)
        ..lineTo(9, 12.23);
      canvas.drawPath(mark, stroke);
    }
  }

  @override
  bool shouldRepaint(_ToastIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.background != background;
}
