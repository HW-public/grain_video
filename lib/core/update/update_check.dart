import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/update/update_dialog.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 手动检查更新进行中状态：跨页面共享，退出关于页再进入仍保持转圈，并阻止并发重复检查。
final manualUpdateChecking = ValueNotifier<bool>(false);

/// 最近一次检查发现的可用新版本；无新版本为 null，检查失败时保留上次结果。
final availableUpdate = ValueNotifier<AppRelease?>(null);

/// App 升级检查统一入口。
///
/// [silent]=true（启动自动检查）：失败静默、无新版不打扰；
/// false（关于页手动）：失败/已最新都给全局 Toast 反馈。
Future<void> checkAppUpdate(BuildContext context, {bool silent = false}) async {
  if (!silent && manualUpdateChecking.value) return;
  if (!silent) manualUpdateChecking.value = true;
  try {
    await _runCheck(context, silent: silent);
  } finally {
    if (!silent) manualUpdateChecking.value = false;
  }
}

Future<void> _runCheck(BuildContext context, {required bool silent}) async {
  void feedback(String key, {required bool isError}) {
    final targetContext =
        appRootNavigatorKey?.currentState?.overlay?.context ??
        (context.mounted ? context : null);
    if (targetContext == null) return;
    showAppToast(
      targetContext,
      FlutterI18n.translate(targetContext, key),
      icon: isError ? Icons.error_outline : Icons.check_circle_outline,
      scope: AppToastScope.global,
    );
  }

  try {
    AppLogger.i(
      LogTag.update,
      'check update (${silent ? 'silent' : 'manual'})',
    );
    final release = await AppUpdater.fetchLatestRelease(forceRefresh: !silent);
    // null = 仓库尚无发布，视同已最新。
    final newer =
        release != null && await AppUpdater.isUpdateAvailable(release);
    availableUpdate.value = newer ? release : null;
    if (release == null || !newer) {
      AppLogger.i(
        LogTag.update,
        'no update (release=${release?.tagName ?? 'null'})',
      );
      if (!silent) feedback('me.aboutUpToDate', isError: false);
      return;
    }
    AppLogger.i(
      LogTag.update,
      'update available tag=${release.tagName} force=${release.force}',
    );
    // 「不再自动检查」只静默普通更新；强制更新必须提示，否则强更机制形同虚设。
    if (silent && !AppSettings.autoCheckUpdate && !release.force) {
      AppLogger.i(LogTag.update, 'auto-check disabled, skip non-forced prompt');
      return;
    }
    await AppUpdateDialog.show(release);
  } on Object catch (e) {
    // L2：静默检查失败仅留痕；手动检查才给用户反馈。
    AppLogger.w(LogTag.update, 'check update failed', e);
    if (!silent) feedback('update.checkFailed', isError: true);
  }
}
