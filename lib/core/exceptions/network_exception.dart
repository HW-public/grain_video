part of 'app_exception.dart';

/// 网络类：dio/socket/超时归一。
final class NetworkException extends AppException {
  const NetworkException(super.message, [super.cause]);
}
