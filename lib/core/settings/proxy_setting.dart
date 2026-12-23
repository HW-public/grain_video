import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/services/proxy_service.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/proxy_config.dart';

/// 网络代理设置（state 镜像，UI 用；生效接线在 ProxyService / 播放器）。
final proxyProvider = NotifierProvider<ProxySetting, ProxyConfig>(
  ProxySetting.new,
);

class ProxySetting extends Notifier<ProxyConfig> {
  @override
  ProxyConfig build() {
    Future<void>.microtask(() async {
      await AppSettings.load();
      state = _current();
    });
    return _current();
  }

  ProxyConfig _current() => ProxyConfig(
    enabled: AppSettings.proxyEnabled,
    mode: AppSettings.proxyMode,
    host: AppSettings.proxyHost,
    port: AppSettings.proxyPort,
  );

  Future<void> save({
    required bool enabled,
    required String mode,
    required String host,
    required int port,
  }) async {
    state = ProxyConfig(enabled: enabled, mode: mode, host: host, port: port);
    ProxyService.update(enabled ? mode : 'direct', host, port);
    await AppSettings.setProxy(
      enabled: enabled,
      mode: mode,
      host: host,
      port: port,
    );
  }
}
