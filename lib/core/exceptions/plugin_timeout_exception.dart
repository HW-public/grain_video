part of 'app_exception.dart';

/// 插件运行超时（宿主泵超时，插件挂起）。
final class PluginTimeoutException extends AppException {
  const PluginTimeoutException(super.message, [super.cause]);
}
