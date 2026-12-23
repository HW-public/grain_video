import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/services/app_logger.dart';

class LogsLogRow extends StatelessWidget {
  const LogsLogRow({super.key, required this.entry, required this.striped});

  final LogEntry entry;
  final bool striped;

  static const _levelInk = {
    LogLevel.error: AppTokens.logsErrorInk,
    LogLevel.warning: AppTokens.logsWarnInk,
    LogLevel.info: AppTokens.logsInfoInk,
    LogLevel.debug: AppTokens.logsDebugInk,
  };

  static const _levelBg = {
    LogLevel.error: AppTokens.logsErrorBg,
    LogLevel.warning: AppTokens.logsWarnBg,
    LogLevel.info: AppTokens.logsInfoBg,
    LogLevel.debug: AppTokens.logsDebugBg,
  };

  static String _levelLabel(LogLevel level) =>
      level == LogLevel.warning ? 'WARN' : level.name.toUpperCase();

  static String _timestamp(DateTime t) {
    String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
    return '${p(t.hour)}:${p(t.minute)}:${p(t.second)}.${p(t.millisecond, 3)}';
  }

  @override
  Widget build(BuildContext context) {
    final isError = entry.level == LogLevel.error;
    final lines = entry.message.split('\n');
    final headline = lines.first;
    final detail = lines.length > 1 ? lines.skip(1).join('\n') : '';
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: isError
          ? AppTokens.logsErrorRowBg
          : (striped ? AppTokens.logsRowAltBg : AppTokens.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SizedBox(
                width: 88,
                child: Text(
                  _timestamp(entry.time),
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 14 / 10.5,
                    color: AppTokens.textTertiary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 44,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _levelBg[entry.level],
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _levelLabel(entry.level),
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 11 / 9.5,
                        fontWeight: FontWeight.w700,
                        color: _levelInk[entry.level],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  entry.tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            headline,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 14 / 10.5,
              color: isError ? AppTokens.textPrimary : AppTokens.textSecondary,
            ),
          ),
          if (detail.isNotEmpty)
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                height: 13 / 9.5,
                color: AppTokens.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}
