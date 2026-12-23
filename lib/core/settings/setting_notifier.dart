import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';

/// 设置项 Notifier 基类（A3 单源化）：快照初值 + microtask 补读
/// （覆盖 splash 先于 load 完成的窗口）+ set 持久化，一处收敛。
/// 新增设置项只需：AppSettings 加 key/字段/load/setter + 6 行子类。
abstract class SettingNotifier<T> extends Notifier<T> {
  /// 从 AppSettings 静态快照读当前值。
  T snapshot();

  /// 持久化到 shared_preferences（静态字段由 AppSettings setter 同步）。
  Future<void> persist(T value);

  @override
  T build() {
    Future<void>.microtask(() async {
      await AppSettings.load();
      state = snapshot();
    });
    return snapshot();
  }

  Future<void> set(T value) async {
    state = value;
    await persist(value);
  }
}
