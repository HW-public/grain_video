part of 'app_exception.dart';

/// 插件运行失败（沙箱 trap/fuel 耗尽/ABI 不兼容/guest 逻辑错误）。
final class PluginRuntimeException extends AppException {
  const PluginRuntimeException(super.message, [super.cause]);
}
