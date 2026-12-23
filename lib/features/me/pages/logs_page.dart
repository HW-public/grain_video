import 'dart:async';
import 'dart:io';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/features/me/widgets/logs_svgs.dart';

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
    final text = AppLogger.exportText();
    if (text.isEmpty) return;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/hehe-logs.txt');
      await file.writeAsString(text);
      await Share.shareXFiles([XFile(file.path)], subject: '禾禾影视运行日志');
    } on Object {
      // 分享取消/失败静默。
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTokens.logsPageBg,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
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
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
            child: Column(
              children: [
                const SizedBox(height: 2),
                _SearchBar(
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
                      _LevelChip(
                        label: _t('logs.levelAll'),
                        count: _all.length,
                        dotColor: null,
                        selected: _level == null,
                        onTap: () => setState(() => _level = null),
                      ),
                      const SizedBox(width: 9),
                      _LevelChip(
                        label: _t('logs.levelInfo'),
                        count: _levelCounts[LogLevel.info] ?? 0,
                        dotColor: AppTokens.defaultPalette.primary,
                        selected: _level == LogLevel.info,
                        onTap: () => setState(() => _level = LogLevel.info),
                      ),
                      const SizedBox(width: 9),
                      _LevelChip(
                        label: _t('logs.levelWarn'),
                        count: _levelCounts[LogLevel.warning] ?? 0,
                        dotColor: AppTokens.logsWarnDot,
                        selected: _level == LogLevel.warning,
                        onTap: () => setState(() => _level = LogLevel.warning),
                      ),
                      const SizedBox(width: 9),
                      _LevelChip(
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
                            _ModuleChip(
                              label: _t('logs.tagAll'),
                              selected: _tag == null,
                              onTap: () => setState(() => _tag = null),
                            ),
                            for (final tag in _tags) ...[
                              const SizedBox(width: 6),
                              _ModuleChip(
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
                      _AutoScrollToggle(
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
                        _TableHeader(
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
                                  itemBuilder: (context, i) => _LogRow(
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
                        _FooterButton(
                          label: _t('logs.clear'),
                          svg: LogsSvgs.trash,
                          onTap: () => unawaited(_confirmClear()),
                        ),
                        const SizedBox(width: 8),
                        _FooterButton(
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

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    required this.onTap,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: AppTokens.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTokens.logsBorder),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            SvgPicture.string(LogsSvgs.search, width: 14, height: 14),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                textAlignVertical: TextAlignVertical.center,
                cursorColor: AppTokens.brandDeep,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 15 / 12.5,
                  color: AppTokens.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(
                    fontSize: 12.5,
                    height: 15 / 12.5,
                    color: AppTokens.textTertiary,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (controller.text.isNotEmpty) ...[
              const SizedBox(width: 6),
              GestureDetector(
                key: const Key('logs-search-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: onClear,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

class _LevelChip extends StatelessWidget {
  const _LevelChip({
    required this.label,
    required this.count,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color? dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : AppTokens.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : AppTokens.logsBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              '$label $count',
              style: TextStyle(
                fontSize: 11,
                height: 13 / 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected
                    ? AppTokens.logsInfoInk
                    : AppTokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModuleChip extends StatelessWidget {
  const _ModuleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? AppTokens.logsChipBg : AppTokens.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppTokens.logsBorder : Colors.transparent,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              height: 13 / 11,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: selected ? AppTokens.textPrimary : AppTokens.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AutoScrollToggle extends StatelessWidget {
  const _AutoScrollToggle({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: enabled,
      child: GestureDetector(
        key: const Key('logs-auto-scroll-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!enabled),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            alignment: enabled ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: enabled
                  ? Theme.of(context).colorScheme.primary
                  : AppTokens.feedbackToggleOff,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({
    required this.timeLabel,
    required this.levelLabel,
    required this.moduleLabel,
  });

  final String timeLabel;
  final String levelLabel;
  final String moduleLabel;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 11.5,
      height: 14 / 11.5,
      fontWeight: FontWeight.w500,
      color: AppTokens.textTertiary,
    );
    return Container(
      height: 28,
      padding: const EdgeInsets.only(left: 12, right: 12),
      decoration: const BoxDecoration(
        color: AppTokens.logsHeaderBg,
        border: Border(bottom: BorderSide(color: AppTokens.logsBorder)),
      ),
      child: Row(
        children: [
          SizedBox(width: 88, child: Text(timeLabel, style: style)),
          SizedBox(width: 56, child: Text(levelLabel, style: style)),
          Expanded(child: Text(moduleLabel, style: style)),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.striped});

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

class _FooterButton extends StatelessWidget {
  const _FooterButton({
    required this.label,
    required this.svg,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final String svg;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary
          ? Theme.of(context).colorScheme.primaryContainer
          : AppTokens.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 40,
          constraints: const BoxConstraints(minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: primary
                  ? Theme.of(context).colorScheme.primary
                  : AppTokens.logsBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.string(svg, width: 14, height: 14),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  height: 13 / 11,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: primary
                      ? AppTokens.logsInfoInk
                      : AppTokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
