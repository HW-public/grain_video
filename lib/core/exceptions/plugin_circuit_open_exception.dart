part of 'app_exception.dart';

/// 插件连续 trap 触发熔断（引擎侧 circuit_open，需重载扩展才恢复）。
final class PluginCircuitOpenException extends AppException {
  const PluginCircuitOpenException(super.message, [super.cause]);
}
