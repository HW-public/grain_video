part of 'app_exception.dart';

/// 扩展类：未安装、装载失败、沙箱 trap。
final class PluginException extends AppException {
  const PluginException(super.message, [super.cause]);
}
