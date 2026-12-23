part of 'app_exception.dart';

/// 存储类：数据库/文件读写。
final class StorageException extends AppException {
  const StorageException(super.message, [super.cause]);
}
