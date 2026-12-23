/// 下载任务状态（数据库以枚举名持久化，UI/仓库/管理器统一走枚举）。
enum DownloadStatus {
  queued,
  downloading,
  paused,
  done,
  failed;

  /// 进行中状态（进程重启后会被恢复为 paused）。
  bool get isActive => this == queued || this == downloading;

  /// 从持久化字符串解析；未知值按历史行为回落为 [done]。
  static DownloadStatus parse(String raw) {
    for (final s in values) {
      if (s.name == raw) return s;
    }
    return done;
  }
}
