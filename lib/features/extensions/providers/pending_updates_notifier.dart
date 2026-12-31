import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart' show AppLogger;
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/providers/manifest_update_state.dart';

/// 清单状态表（可更新 + 已下架），页面进入时静默检查填充；
/// 行内「更新」药丸、「vA → vB 可更新」与「已下架 + 卸载」状态都读这里。
class PendingUpdatesNotifier extends Notifier<ManifestUpdateState> {
  @override
  ManifestUpdateState build() => const ManifestUpdateState();

  /// 静默检查：失败（离线/清单不可用）保留旧态并返回 false，
  /// 由调用点决定是否给非阻断提示（不能静默到用户零反馈）。
  ///
  /// 同一时刻先做一次在途检查的接手（K-10）：安装/更新成功后异步重算与
  /// 页面进入时的静默检查可能撞在一起，复用同一个在途 Future。
  Future<bool> refresh() async {
    final inFlight = _refreshing;
    if (inFlight != null) return inFlight;
    final future = _refresh();
    _refreshing = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshing, future)) _refreshing = null;
    }
  }

  Future<bool>? _refreshing;

  Future<bool> _refresh() async {
    try {
      state = await ref.read(extensionsControllerProvider).checkManifest();
      return true;
    } on Object catch (e) {
      AppLogger.w(LogTag.extensions, 'check updates failed', e);
      return false;
    }
  }

  /// 安装/更新成功后的乐观移除（K-10）：清单重算可能还要几十秒，
  /// 这一条已装到清单版本，行内「更新」药丸必须立刻消失。
  void remove(String package) {
    if (!state.pending.containsKey(package)) return;
    state = ManifestUpdateState(
      pending: {...state.pending}..remove(package),
      delisted: state.delisted,
    );
  }

  void clear() => state = const ManifestUpdateState();
}
