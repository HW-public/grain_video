import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import '../services/app_logger.dart';
import '../settings/app_settings.dart';
import 'app_updater.dart';
import 'update_dialog.dart';

/// App 升级检查统一入口。
///
/// [silent]=true（启动自动检查）：失败静默、无新版不打扰；
/// false（关于页手动）：失败/已最新都给 SnackBar 反馈。
Future<void> checkAppUpdate(BuildContext context, {bool silent = false}) async {
  void feedback(String key) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(FlutterI18n.translate(context, key))),
    );
  }

  try {
    AppLogger.i('update', 'check update (${silent ? 'silent' : 'manual'})');
    final release = await AppUpdater.fetchLatestRelease();
    // null = 仓库尚无发布，视同已最新。
    if (release == null || !await AppUpdater.isUpdateAvailable(release)) {
      AppLogger.i(
        'update',
        'no update (release=${release?.tagName ?? 'null'})',
      );
      if (!silent) feedback('me.aboutUpToDate');
      return;
    }
    AppLogger.i(
      'update',
      'update available tag=${release.tagName} force=${release.force}',
    );
    // 「不再自动检查」只静默普通更新；强制更新必须提示，否则强更机制形同虚设。
    if (silent && !AppSettings.autoCheckUpdate && !release.force) {
      AppLogger.i('update', 'auto-check disabled, skip non-forced prompt');
      return;
    }
    if (context.mounted) await AppUpdateDialog.show(context, release);
  } on Object catch (e) {
    // L2：静默检查失败仅留痕；手动检查才给用户反馈。
    AppLogger.w('update', 'check update failed', e);
    if (!silent) feedback('update.checkFailed');
  }
}
