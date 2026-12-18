import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 应用日志级别。
enum LogLevel { debug, info, warning, error }

/// 是否把日志镜像到控制台。
///
/// debug 构建恒开；release 默认关闭（避免刷屏），排查线上问题时用
/// `--dart-define=GRAIN_LOG_CONSOLE=true` 构建即可在 logcat 看到全量日志。
const bool _consoleMirror = bool.fromEnvironment('GRAIN_LOG_CONSOLE');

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

/// 应用日志（P2 日志体系，设计帧 259:2）。
///
/// - 四级 + tag 分模块；1000 条内存环（O(1) 进出，内存恒定）
/// - **错误级落盘**：追加写 `logs/error.log`，崩溃/重启后可查；
///   文件超 256KB 截断保留后半
/// - debug 构建镜像到控制台（原 debugPrint 行为不丢）
/// - [version] 驱动查看页刷新（DownloadGateway 同款模式）
///
/// 异常三层约定（新代码强制）：
/// L1 用户可感知失败 → 界面 friendlyError + AppLogger.e（下载另入库 errorMsg）
/// L2 可降级失败 → AppLogger.w 留痕，界面静默
/// L3 环境性失败（测试 stub/平台不支持）→ 空 catch + 注释，不留痕
/// 脱敏铁律：不记请求头值与用户输入原文；URL 可记（排障必需）。
abstract final class AppLogger {
  static const int _cap = 1000;
  static const int _maxFileBytes = 256 * 1024;

  /// 日志保留时长：仅保留最近 7 天（写入与回读历史错误时淘汰更早条目）。
  static const Duration retention = Duration(days: 7);

  /// 会话内 error.log 字节上限：超出后截断前半（重启时另有 [_maxFileBytes]
  /// 的截断，两者独立——本上限防止长会话把文件无限写大）。
  static const int _sessionFileBytes = 1024 * 1024;

  static final ListQueue<LogEntry> _ring = ListQueue();
  static File? _errorFile;

  /// 落盘串行链：一次 flush 一次 append，避免并发 open/append/close。
  static Future<void> _writeChain = Future<void>.value();

  /// 待落盘的错误条目（同一事件循环内的突发合并为一批写入，K-23）。
  static final List<LogEntry> _pending = [];
  static bool _flushScheduled = false;

  /// 当前 error.log 已知字节数（会话内上限判断用）。
  static int _fileBytes = 0;

  /// 日志版本号：任何写入/清空 +1，查看页据此重建。
  /// 同一事件循环内的多次写入只通知一次（尾随微任务补发），
  /// 避免高频日志把页面重建刷爆。
  static final ValueNotifier<int> version = ValueNotifier(0);
  static bool _notifyScheduled = false;

  /// 当前全部日志（旧→新）。惰性视图：只读转发内存环，不复制。
  /// 1000 条量级下 `List.unmodifiable` 每帧重建的分配也值得省。
  static List<LogEntry> get entries => UnmodifiableListView(_ring);

  /// 启动初始化：装载错误日志文件（重启后可查历史错误）。
  /// [dir] 测试注入用；缺省应用支持目录。失败静默（不阻塞启动）。
  static Future<void> init({Directory? dir}) async {
    try {
      final base = dir ?? await getApplicationSupportDirectory();
      final logDir = Directory('${base.path}${Platform.pathSeparator}logs');
      await logDir.create(recursive: true);
      _errorFile = File('${logDir.path}${Platform.pathSeparator}error.log');
      // 换目录（测试）时旧 pending 不得写进新文件。
      _pending.clear();
      _flushScheduled = false;
      if (await _errorFile!.exists()) {
        // 截断：超上限只留后半（按行对齐）。
        final len = await _errorFile!.length();
        _fileBytes = len;
        if (len > _maxFileBytes) {
          // 按字符数截半：文件长度是字节数，中文日志下不能当 substring 下标
          // （会 RangeError，被外层静默吞掉，error.log 永不截断）。
          final text = await _errorFile!.readAsString();
          final tail = text.substring(text.length ~/ 2);
          final firstNewline = tail.indexOf('\n');
          final kept = firstNewline > 0
              ? tail.substring(firstNewline + 1)
              : tail;
          await _errorFile!.writeAsString(kept);
          _fileBytes = kept.length;
        }
        // 回读历史错误进环（解析失败的行跳过）。仅供「运行日志」查看，
        // 不再镜像到控制台，否则旧插件错误会在热重启日志里伪装成新请求。
        final lines = await _errorFile!.readAsLines();
        final cutoff = DateTime.now().subtract(retention);
        for (final line in lines) {
          final entry = _parse(line);
          if (entry != null && !entry.time.isBefore(cutoff)) {
            _append(entry, persist: false, mirror: false);
          }
        }
      }
    } on Object {
      // 无 path_provider（测试环境）/文件不可写：仅内存环。
    }
  }

  static void d(String tag, String message) =>
      _log(LogLevel.debug, tag, message);
  static void i(String tag, String message) =>
      _log(LogLevel.info, tag, message);
  static void w(String tag, String message, [Object? error]) =>
      _log(LogLevel.warning, tag, message, error);
  static void e(String tag, String message, [Object? error]) =>
      _log(LogLevel.error, tag, message, error);

  static void _log(
    LogLevel level,
    String tag,
    String message, [
    Object? error,
  ]) {
    _append(
      LogEntry(
        time: DateTime.now(),
        level: level,
        tag: tag,
        message: error == null ? message : '$message: $error',
      ),
    );
  }

  static void _append(
    LogEntry entry, {
    bool persist = true,
    bool mirror = true,
  }) {
    final cutoff = entry.time.subtract(retention);
    while (_ring.isNotEmpty && _ring.first.time.isBefore(cutoff)) {
      _ring.removeFirst();
    }
    if (_ring.length >= _cap) _ring.removeFirst();
    _ring.add(entry);
    if (mirror && (kDebugMode || _consoleMirror)) {
      debugPrint('[${entry.levelLetter}] [${entry.tag}] ${entry.message}');
    }
    if (persist && entry.level == LogLevel.error) {
      _pending.add(entry);
      _scheduleFlush();
    }
    _notify();
  }

  /// 落盘合并：同一事件循环内的突发错误一次性 append（避免每条 error
  /// 独立 open/append/close）。微任务而非 Timer：不产生跨帧悬挂的计时器，
  /// widget 测试与热重启都不留尾。
  static void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      unawaited(_flush());
    });
  }

  /// 通知节流：同一事件循环内多次写入只 +1；若有写入落在回调执行之后，
  /// 再补一个微任务保证「最后一次写入后必然通知」。
  static void _notify() {
    if (_notifyScheduled) {
      // 已有尾随通知在途，它会把最新状态一并带出。
      return;
    }
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      // 微任务执行期间若有新写入（_append 跑到这里之后），会再次调度。
      version.value++;
    });
  }

  /// 批量 flush：串行链上一次 append 一批，避免每条 error 独立 open/close。
  static Future<void> _flush() {
    final batch = List<LogEntry>.of(_pending);
    _pending.clear();
    if (batch.isEmpty) return _writeChain;
    return _writeChain = _writeChain.then((_) async {
      final file = _errorFile;
      if (file == null) return;
      try {
        final text = StringBuffer();
        for (final e in batch) {
          text
            ..write(_serialize(e))
            ..write('\n');
        }
        await file.writeAsString(text.toString(), mode: FileMode.append);
        _fileBytes += text.length;
        if (_fileBytes > _sessionFileBytes) await _trimSessionFile(file);
      } on Object {
        // 落盘失败不影响内存环。
      }
    });
  }

  /// 会话内超上限：读全文按字符截半（中文按字节计长），回写并校正计数。
  static Future<void> _trimSessionFile(File file) async {
    try {
      final text = await file.readAsString();
      final tail = text.substring(text.length ~/ 2);
      final firstNewline = tail.indexOf('\n');
      final kept = firstNewline > 0 ? tail.substring(firstNewline + 1) : tail;
      await file.writeAsString(kept);
      _fileBytes = kept.length;
    } on Object {
      // 截断失败不阻塞后续写入。
    }
  }

  /// 把待落盘条目立即写出（进程退出/测试收尾用）。
  static Future<void> flush() async {
    _flushScheduled = false;
    await _flush();
  }

  /// 序列化：`ISO时间|E|tag|消息`（消息可含 |，解析按前 3 段切）。
  static String _serialize(LogEntry e) =>
      '${e.time.toIso8601String()}|${e.levelLetter}|${e.tag}|${e.message}';

  static LogEntry? _parse(String line) {
    final parts = line.split('|');
    if (parts.length < 4) return null;
    final time = DateTime.tryParse(parts[0]);
    final level =
        LogLevel.values.asNameMap()[switch (parts[1]) {
          'E' => 'error',
          'W' => 'warning',
          'I' => 'info',
          _ => 'debug',
        }];
    if (time == null || level == null) return null;
    return LogEntry(
      time: time,
      level: level,
      tag: parts[2],
      message: parts.sublist(3).join('|'),
    );
  }

  /// 导出为纯文本（分享用）：`[HH:mm:ss] [E] [tag] 消息` 每行一条。
  static String exportText() {
    final buf = StringBuffer();
    for (final e in _ring) {
      buf.writeln(
        '[${_hhmmss(e.time)}] [${e.levelLetter}] [${e.tag}] ${e.message}',
      );
    }
    return buf.toString();
  }

  /// 当前错误日志文件占用（字节）；未初始化或不可读时返回 0。
  static Future<int> sizeBytes() async {
    try {
      final file = _errorFile;
      if (file == null || !await file.exists()) return 0;
      return await file.length();
    } on Object {
      return 0;
    }
  }

  /// 清空内存环与错误日志文件。
  static Future<void> clear() async {
    _ring.clear();
    _fileBytes = 0;
    // 丢弃待写批次，并等串行链上在途的一次 append 完成后再删文件，
    // 否则排队的 append 会把旧日志写回来。
    _pending.clear();
    _flushScheduled = false;
    _notifyScheduled = false;
    version.value++;
    await _writeChain;
    try {
      if (await _errorFile?.exists() ?? false) await _errorFile!.delete();
    } on Object {
      // 删除失败不阻塞清空。
    }
  }

  static String _hhmmss(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
}
