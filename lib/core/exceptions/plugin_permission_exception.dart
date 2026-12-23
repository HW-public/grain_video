part of 'app_exception.dart';

/// 插件被权限策略拒绝（v1 权限 v1：metadata.permissions 未覆盖目标 host）。
///
/// 与 [PluginRuntimeException] 区分开：这是**配置问题**（插件权限声明不全），
/// 换源或更新扩展可解，不是插件本身崩了。
final class PluginPermissionException extends AppException {
  const PluginPermissionException(super.message, [super.cause]);
}
