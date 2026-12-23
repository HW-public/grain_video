import 'package:grain_video/core/services/log_level.dart';

/// 单条日志。
class LogEntry {
  const LogEntry({
    required this.time,
    required this.level,
    required this.tag,
    required this.message,
  });

  final DateTime time;
  final LogLevel level;
  final String tag;
  final String message;

  /// 级别徽标字母（E/W/I/D）。
  String get levelLetter => level.name[0].toUpperCase();
}
