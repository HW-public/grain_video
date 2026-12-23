import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 表写入/删除时自动失效当前 provider：播放器在 player feature 内写库，
/// 不能跨 feature 反向 invalidate「我的」provider，改由数据层广播变更。
void refreshOnTableUpdates(Ref ref, Stream<void> updates) {
  var disposed = false;
  final sub = updates.listen((_) {
    if (!disposed) ref.invalidateSelf();
  });
  ref.onDispose(() {
    disposed = true;
    sub.cancel();
  });
}
