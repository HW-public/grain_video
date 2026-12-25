import 'dart:async';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/log_export_service.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/features/me/widgets/logs_svgs.dart';
import 'package:grain_video/features/me/widgets/logs_auto_scroll_toggle.dart';
import 'package:grain_video/features/me/widgets/logs_footer_button.dart';
import 'package:grain_video/features/me/widgets/logs_level_chip.dart';
import 'package:grain_video/features/me/widgets/logs_log_row.dart';
import 'package:grain_video/features/me/widgets/logs_module_chip.dart';
import 'package:grain_video/features/me/widgets/logs_search_bar.dart';
import 'package:grain_video/features/me/widgets/logs_table_header.dart';

/// 运行日志（Figma 320:15888）：
/// 关键词搜索 → 级别筛选（带实时计数）→ 模块筛选 + 自动滚动开关 →
/// 表头（时间 / 级别 / 模块）+ 斑马纹日志卡（ERROR 浅红行）→
/// 底部保留策略统计 + 清空日志 / 导出分享。
///
/// 数据来自 [AppLogger] 内存环（含启动回读的历史错误，仅保留最近 7 天）。
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  LogLevel? _level;
  String? _tag;
  String _query = '';
  bool _autoScroll = true;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();

  List<LogEntry> _all = const [];
  List<LogEntry> _visible = const [];
  List<String> _tags = const [];
  final Map<LogLevel, int> _levelCounts = {};
  int _cachedVersion = -1;
  LogLevel? _cachedLevel;
  String? _cachedTag;
  String? _cachedQuery;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _refreshIfStale(int version) {
    if (version == _cachedVersion &&
        _level == _cachedLevel &&
        _tag == _cachedTag &&
        _query == _cachedQuery) {
      return;
    }
    _cachedVersion = version;
    _cachedLevel = _level;
    _cachedTag = _tag;
    _cachedQuery = _query;
    final all = AppLogger.entries.toList(growable: false);
    _all = all;
    _tags = {for (final e in all) e.tag}.toList()..sort();
    _levelCounts.clear();
    for (final e in all) {
      _levelCounts[e.level] = (_levelCounts[e.level] ?? 0) + 1;
    }
    final q = _query.trim().toLowerCase();
    _visible = [
      for (final e in all)
        if ((_level == null || e.level == _level) &&
            (_tag == null || e.tag == _tag) &&
            (q.isEmpty ||
                e.message.toLowerCase().contains(q) ||
                e.tag.toLowerCase().contains(q)))
          e,
    ];
  }

  Future<void> _export() async {
    await LogExportService.shareLogs(
      AppLogger.exportText(),
      subject: '禾禾影视运行日志',
    );
  }

  Future<void> _confirmClear() async {
    if (_all.isEmpty) return;
    final ok = await showAppConfirmDialog(
      context,
      title: _t('logs.clearConfirmTitle'),
      message: _t('logs.clearConfirmMessage'),
      cancelLabel: _t('common.cancel'),
      confirmLabel: _t('logs.clear'),
      danger: true,
    );
    if (ok == true) await AppLogger.clear();
  }

  String _t(String key, [Map<String, String>? params]) =>
      FlutterI18n.translate(context, key, translationParams: params);

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  void _onAutoScrollChanged(bool v) {
    setState(() => _autoScroll = v);
    if (v) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  Widget _buildLandscapeBody(BuildContext context) {
    const thStyle = TextStyle(
      fontSize: 11.5,
      height: 14 / 11.5,
      fontWeight: FontWeight.w600,
      color: AppTokens.textTertiary,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              height: 62,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppTokens.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  LogsLevelChip(
                    label: _t('logs.levelAll'),
                    count: _all.length,
                    dotColor: null,
                    selected: _level == null,
                    onTap: () => setState(() => _level = null),
                  ),
                  const SizedBox(width: 10),
                  LogsLevelChip(
                    label: _t('logs.levelInfo'),
                    count: _levelCounts[LogLevel.info] ?? 0,
                    dotColor: AppTokens.defaultPalette.primary,
                    selected: _level == LogLevel.info,
                    onTap: () => setState(() => _level = LogLevel.info),
                  ),
                  const SizedBox(width: 10),
                  LogsLevelChip(
                    label: _t('logs.levelWarn'),
                    count: _levelCounts[LogLevel.warning] ?? 0,
                    dotColor: AppTokens.logsWarnDot,
                    selected: _level == LogLevel.warning,
                    onTap: () => setState(() => _level = LogLevel.warning),
                  ),
                  const SizedBox(width: 10),
                  LogsLevelChip(
                    label: _t('logs.levelError'),
                    count: _levelCounts[LogLevel.error] ?? 0,
                    dotColor: AppTokens.danger,
                    selected: _level == LogLevel.error,
                    onTap: () => setState(() => _level = LogLevel.error),
                  ),
                  const SizedBox(width: 16),
                  Container(width: 1, height: 28, color: AppTokens.logsBorder),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Center(
                          child: LogsModuleChip(
                            label: _t('logs.tagAll'),
                            selected: _tag == null,
                            onTap: () => setState(() => _tag = null),
                          ),
                        ),
                        for (final tag in _tags) ...[
                          const SizedBox(width: 8),
                          Center(
                            child: LogsModuleChip(
                              label: tag,
                              selected: _tag == tag,
                              onTap: () => setState(() => _tag = tag),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _t('logs.autoScroll'),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 15 / 12,
                      color: AppTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LogsAutoScrollToggle(
                    enabled: _autoScroll,
                    onChanged: _onAutoScrollChanged,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppTokens.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTokens.logsBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Container(
                      height: 40,
                      padding: const EdgeInsets.only(left: 19, right: 15),
                      decoration: const BoxDecoration(
                        color: AppTokens.logsHeaderBg,
                        border: Border(
                          bottom: BorderSide(color: AppTokens.logsBorder),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 128,
                            child: Text(_t('logs.colTime'), style: thStyle),
                          ),
                          SizedBox(
                            width: 92,
                            child: Text(_t('logs.colLevel'), style: thStyle),
                          ),
                          SizedBox(
                            width: 108,
                            child: Text(_t('logs.colModule'), style: thStyle),
                          ),
                          Expanded(
                            child: Text(_t('logs.colMessage'), style: thStyle),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _visible.isEmpty
                          ? EmptyState(
                              icon: Icons.receipt_long_outlined,
                              message: _t(
                                _all.isEmpty
                                    ? 'logs.empty'
                                    : 'logs.emptyFiltered',
                              ),
                            )
                          : ListView.separated(
                              controller: _scroll,
                              padding: EdgeInsets.zero,
                              itemCount: _visible.length,
                              separatorBuilder: (_, _) => const Divider(
                                height: 1,
                                indent: 20,
                                endIndent: 16,
                                color: AppTokens.logsBorder,
                              ),
                              itemBuilder: (context, i) => _LandscapeLogRow(
                                entry: _visible[i],
                                striped: i.isOdd,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _t('logs.footerCount', {
                      'shown': '${_visible.length}',
                      'total': '${_all.length}',
                    }),
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 15 / 12.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                LogsFooterButton(
                  label: _t('logs.clear'),
                  svg: LogsSvgs.trash,
                  onTap: () => unawaited(_confirmClear()),
                ),
                const SizedBox(width: 12),
                LogsFooterButton(
                  label: _t('logs.export'),
                  svg: LogsSvgs.export,
                  primary: true,
                  onTap: () => unawaited(_export()),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape = _isTabletLandscape(context);
    final searchBar = LogsSearchBar(
      controller: _search,
      focusNode: _searchFocus,
      hint: _t('logs.searchHint'),
      onChanged: (v) => setState(() => _query = v),
      onTap: () => _searchFocus.requestFocus(),
      onClear: () {
        _search.clear();
        setState(() => _query = '');
      },
    );
    return Scaffold(
      backgroundColor: AppTokens.logsPageBg,
      resizeToAvoidBottomInset: false,
      appBar: landscape
          ? AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              toolbarHeight: 52,
              titleSpacing: 0,
              title: Text(
                _t('logs.title'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.textPrimary,
                ),
              ),
              actions: [
                Center(
                  child: SizedBox(width: 372, height: 40, child: searchBar),
                ),
                const SizedBox(width: 24),
              ],
            )
          : AppBar(
              title: Text(
                _t('logs.title'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.textPrimary,
                ),
              ),
            ),
      body: ValueListenableBuilder<int>(
        valueListenable: AppLogger.version,
        builder: (context, logVersion, _) {
          final hadNewLogs = logVersion != _cachedVersion;
          _refreshIfStale(logVersion);
          if (_autoScroll && hadNewLogs) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_scroll.hasClients) {
                _scroll.jumpTo(_scroll.position.maxScrollExtent);
              }
            });
          }
          if (landscape) return _buildLandscapeBody(context);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
            child: Column(
              children: [
                const SizedBox(height: 2),
                LogsSearchBar(
                  controller: _search,
                  focusNode: _searchFocus,
                  hint: _t('logs.searchHint'),
                  onChanged: (v) => setState(() => _query = v),
                  onTap: () => _searchFocus.requestFocus(),
                  onClear: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 30,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      LogsLevelChip(
                        label: _t('logs.levelAll'),
                        count: _all.length,
                        dotColor: null,
                        selected: _level == null,
                        onTap: () => setState(() => _level = null),
                      ),
                      const SizedBox(width: 9),
                      LogsLevelChip(
                        label: _t('logs.levelInfo'),
                        count: _levelCounts[LogLevel.info] ?? 0,
                        dotColor: AppTokens.defaultPalette.primary,
                        selected: _level == LogLevel.info,
                        onTap: () => setState(() => _level = LogLevel.info),
                      ),
                      const SizedBox(width: 9),
                      LogsLevelChip(
                        label: _t('logs.levelWarn'),
                        count: _levelCounts[LogLevel.warning] ?? 0,
                        dotColor: AppTokens.logsWarnDot,
                        selected: _level == LogLevel.warning,
                        onTap: () => setState(() => _level = LogLevel.warning),
                      ),
                      const SizedBox(width: 9),
                      LogsLevelChip(
                        label: _t('logs.levelError'),
                        count: _levelCounts[LogLevel.error] ?? 0,
                        dotColor: AppTokens.danger,
                        selected: _level == LogLevel.error,
                        onTap: () => setState(() => _level = LogLevel.error),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      Expanded(
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            LogsModuleChip(
                              label: _t('logs.tagAll'),
                              selected: _tag == null,
                              onTap: () => setState(() => _tag = null),
                            ),
                            for (final tag in _tags) ...[
                              const SizedBox(width: 6),
                              LogsModuleChip(
                                label: tag,
                                selected: _tag == tag,
                                onTap: () => setState(() => _tag = tag),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _t('logs.autoScroll'),
                        style: const TextStyle(
                          fontSize: 11,
                          height: 13 / 11,
                          color: AppTokens.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      LogsAutoScrollToggle(
                        enabled: _autoScroll,
                        onChanged: (v) {
                          setState(() => _autoScroll = v);
                          if (v) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (_scroll.hasClients) {
                                _scroll.jumpTo(
                                  _scroll.position.maxScrollExtent,
                                );
                              }
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTokens.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTokens.logsBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        LogsTableHeader(
                          timeLabel: _t('logs.colTime'),
                          levelLabel: _t('logs.colLevel'),
                          moduleLabel: _t('logs.colModule'),
                        ),
                        Expanded(
                          child: _visible.isEmpty
                              ? EmptyState(
                                  icon: Icons.receipt_long_outlined,
                                  message: _t(
                                    _all.isEmpty
                                        ? 'logs.empty'
                                        : 'logs.emptyFiltered',
                                  ),
                                )
                              : ListView.separated(
                                  controller: _scroll,
                                  padding: EdgeInsets.zero,
                                  itemCount: _visible.length,
                                  separatorBuilder: (_, _) => const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: AppTokens.space3,
                                    ),
                                    child: Divider(
                                      height: 1,
                                      color: AppTokens.logsBorder,
                                    ),
                                  ),
                                  itemBuilder: (context, i) => LogsLogRow(
                                    entry: _visible[i],
                                    striped: i.isOdd,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 60),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTokens.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                        bottom: Radius.circular(14),
                      ),
                      border: Border.all(color: AppTokens.logsBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _t('logs.footerCount', {
                              'shown': '${_visible.length}',
                              'total': '${_all.length}',
                            }),
                            style: const TextStyle(
                              fontSize: 10,
                              height: 14 / 10,
                              color: AppTokens.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        LogsFooterButton(
                          label: _t('logs.clear'),
                          svg: LogsSvgs.trash,
                          onTap: () => unawaited(_confirmClear()),
                        ),
                        const SizedBox(width: 8),
                        LogsFooterButton(
                          label: _t('logs.export'),
                          svg: LogsSvgs.export,
                          primary: true,
                          onTap: () => unawaited(_export()),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LandscapeLogRow extends StatelessWidget {
  const _LandscapeLogRow({required this.entry, required this.striped});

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
    final detail = lines.length > 1 ? lines.skip(1).join(' ') : '';
    return Container(
      height: 55,
      padding: const EdgeInsets.only(left: 19, right: 15),
      color: isError
          ? AppTokens.logsErrorRowBg
          : (striped ? AppTokens.logsRowAltBg : AppTokens.surface),
      child: Row(
        children: [
          SizedBox(
            width: 128,
            child: Text(
              _timestamp(entry.time),
              style: const TextStyle(
                fontSize: 11.5,
                height: 15 / 11.5,
                color: AppTokens.textTertiary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          SizedBox(
            width: 92,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 56,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _levelBg[entry.level],
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _levelLabel(entry.level),
                  style: TextStyle(
                    fontSize: 10,
                    height: 12 / 10,
                    fontWeight: FontWeight.w700,
                    color: _levelInk[entry.level],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 108,
            child: Text(
              entry.tag,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                height: 15 / 12.5,
                fontWeight: FontWeight.w600,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 16 / 12,
                    color: isError
                        ? AppTokens.textPrimary
                        : AppTokens.textSecondary,
                  ),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 15 / 11,
                      color: AppTokens.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
