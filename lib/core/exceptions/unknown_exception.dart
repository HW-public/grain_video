part of 'app_exception.dart';

/// 兜底：未识别错误。
final class UnknownException extends AppException {
  const UnknownException(super.message, [super.cause]);
}
