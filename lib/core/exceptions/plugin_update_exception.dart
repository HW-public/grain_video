part of 'app_exception.dart';

/// 扩展更新类：清单拉取/签名校验/下载/装载失败（扩展仓库页面）。
final class PluginUpdateException extends AppException {
  const PluginUpdateException(super.message, [super.cause]);
}
