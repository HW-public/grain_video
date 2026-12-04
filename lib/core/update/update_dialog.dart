import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../exceptions/error_text.dart';
import '../services/app_logger.dart';
import '../settings/app_settings.dart';
import '../theme/tokens.dart';
import 'app_release.dart';
import 'app_updater.dart';

/// 更新弹窗（布局参考：图标 + 标题 + 版本/日期/更新日志 → 日志卡片 →
/// 下载源 / 不再自动检查 → 稍后 / 更新）。
///
/// 强制更新（release.force）时隐藏「稍后」且禁止点外部关闭。
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({super.key, required this.release});

  final AppRelease release;

  /// 弹出更新弹窗。
  static Future<void> show(BuildContext context, AppRelease release) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !release.force,
      builder: (_) => AppUpdateDialog(release: release),
    );
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  double? _progress;

  /// 下载源：true = 镜像优先（默认），false = 官方直连优先。
  bool _preferMirror = true;

  /// 「不再自动检查」：与设置项取反。
  bool _autoCheck = AppSettings.autoCheckUpdate;

  /// release notes 解析为「小节标题 + 条目」两类块：
  /// - `## / ###` 等 Markdown 标题 → 小节标题（粗体，无圆点）
  /// - `- / * / · / •` 或普通行 → 圆点条目
  /// 行内 Markdown（**加粗**、`代码`、[链接](url)）统一去掉标记只留文字。
  List<_NoteBlock> get _noteBlocks => _parseNotes(widget.release.notes);

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final downloading = _progress != null;
    final cs = Theme.of(context).colorScheme;
    final blocks = _noteBlocks;
    final textPrimary = cs.onSurface;
    final textSecondary = cs.onSurface.withValues(alpha: 0.65);
    final textTertiary = cs.onSurface.withValues(alpha: 0.45);
    return PopScope(
      canPop: !release.force,
      child: Dialog(
        backgroundColor: cs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
          // 最高占屏幕约 3/4，更新日志超出时在卡片内部滚动。
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.74,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 头部：图标 + 标题，下方为版本胶囊 / 日期 / 更新日志外链。
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.download_rounded,
                        size: 24,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            FlutterI18n.translate(context, 'update.newVersion'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusChip,
                                  ),
                                ),
                                child: Text(
                                  'v${release.version}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                              ),
                              if (release.date != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  release.date!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: textTertiary,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: _openChangelog,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        FlutterI18n.translate(
                                          context,
                                          'update.changelog',
                                        ),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: _accentOnSurface(cs),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Icon(
                                        Icons.open_in_new_rounded,
                                        size: 13,
                                        color: _accentOnSurface(cs),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (blocks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Flexible(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        // 浅色主题为极浅灰紫，暗色主题自动跟随 onSurface。
                        color: cs.onSurface.withValues(alpha: 0.045),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < blocks.length; i++)
                              _NoteRow(
                                block: blocks[i],
                                topSpacing: i == 0 ? 0 : null,
                                color: textSecondary,
                                headingColor: textPrimary,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                // 下载源（镜像 / 官方）。
                Row(
                  children: [
                    Icon(
                      Icons.cloud_download_outlined,
                      size: 18,
                      color: textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      FlutterI18n.translate(context, 'update.downloadSource'),
                      style: TextStyle(fontSize: 13, color: textPrimary),
                    ),
                    const Spacer(),
                    _SourceSelector(
                      mirror: _preferMirror,
                      onChanged: (v) => setState(() => _preferMirror = v),
                    ),
                  ],
                ),
                // 不再自动检查。
                Row(
                  children: [
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: Checkbox(
                        value: !_autoCheck,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        activeColor: cs.primary,
                        side: BorderSide(color: Theme.of(context).dividerColor),
                        onChanged: (v) => _setNoAutoCheck(v ?? false),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _setNoAutoCheck(_autoCheck),
                        child: Text(
                          FlutterI18n.translate(context, 'update.noAutoCheck'),
                          style: TextStyle(fontSize: 13, color: textSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
                if (downloading) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTokens.radiusChip),
                    child: LinearProgressIndicator(
                      value: _progress,
                      minHeight: 6,
                      backgroundColor: cs.primary.withValues(alpha: 0.12),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${((_progress ?? 0) * 100).toStringAsFixed(0)}%',
                      style: TextStyle(fontSize: 11, color: textTertiary),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                // 底部操作：稍后（文字）/ 更新（胶囊实心）。
                Row(
                  children: [
                    if (!release.force)
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            foregroundColor: textSecondary,
                          ),
                          onPressed: downloading
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: Text(
                            FlutterI18n.translate(context, 'update.later'),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (!release.force) const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: cs.primary,
                          foregroundColor: cs.onPrimary,
                          elevation: 0,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusChip,
                            ),
                          ),
                        ),
                        onPressed: downloading ? null : _downloadAndInstall,
                        icon: downloading
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: cs.onPrimary,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 18),
                        label: Text(
                          downloading
                              ? FlutterI18n.translate(
                                  context,
                                  'update.downloading',
                                )
                              : FlutterI18n.translate(context, 'update.now'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [noAutoCheck]=true 表示勾选「不再自动检查」。
  void _setNoAutoCheck(bool noAutoCheck) {
    setState(() => _autoCheck = !noAutoCheck);
    unawaited(AppSettings.setAutoCheckUpdate(_autoCheck));
  }

  Future<void> _openChangelog() async {
    try {
      final ok = await launchUrl(
        Uri.parse(widget.release.pageUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!ok) AppLogger.w('update', 'open changelog failed');
    } on Object catch (e) {
      AppLogger.w('update', 'open changelog failed', e);
    }
  }

  Future<void> _downloadAndInstall() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      AppLogger.i('update', 'tap install ${widget.release.tagName}');
      // 立即进入下载态（0%）：连接阶段也有进度条反馈，而不是按钮一直显示「更新」。
      setState(() => _progress = 0);
      final apk = await AppUpdater.downloadApk(
        widget.release,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        preferMirror: _preferMirror,
      );
      // 下载完成后无论弹窗是否还开着都要继续安装：中途关闭弹窗不能
      // 让「已经下完的 APK」永远不安装。
      if (mounted) Navigator.of(context).pop();
      final result = await AppUpdater.installApk(apk);
      AppLogger.i('update', 'installer ${result.type.name}: ${result.message}');
      if (result.type != ResultType.done) {
        // 安装器没起来（权限/未知）：即使弹窗已关闭也要给反馈。
        messenger.showSnackBar(
          SnackBar(content: Text('安装失败：${result.message}')),
        );
      }
    } on Object catch (e) {
      AppLogger.e('update', 'download/install failed', e);
      if (mounted) {
        setState(() => _progress = null);
        messenger.showSnackBar(
          SnackBar(content: Text(friendlyError(context, e))),
        );
      }
    }
  }
}

/// 下载源选择：胶囊 + 下拉菜单（镜像 / 官方）。
class _SourceSelector extends StatelessWidget {
  const _SourceSelector({required this.mirror, required this.onChanged});

  final bool mirror;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = FlutterI18n.translate(
      context,
      mirror ? 'update.sourceMirror' : 'update.sourceOfficial',
    );
    return PopupMenuButton<bool>(
      initialValue: mirror,
      tooltip: '',
      onSelected: onChanged,
      itemBuilder: (_) => [
        PopupMenuItem(
          value: true,
          child: Text(FlutterI18n.translate(context, 'update.sourceMirror')),
        ),
        PopupMenuItem(
          value: false,
          child: Text(FlutterI18n.translate(context, 'update.sourceOfficial')),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.only(left: 10, right: 4, top: 5, bottom: 5),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: cs.onPrimaryContainer,
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 18,
              color: cs.onPrimaryContainer,
            ),
          ],
        ),
      ),
    );
  }
}

/// 更新日志解析后的一个块：小节标题或条目。
class _NoteBlock {
  const _NoteBlock(this.text, {this.heading = false});

  final String text;
  final bool heading;
}

/// 单块渲染：标题行无圆点、条目行带圆点。
class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.block,
    required this.color,
    required this.headingColor,
    this.topSpacing,
  });

  final _NoteBlock block;
  final Color color;
  final Color headingColor;

  /// 首块传 0，其余为 null（标题 10、条目 0）。
  final double? topSpacing;

  @override
  Widget build(BuildContext context) {
    if (block.heading) {
      return Padding(
        padding: EdgeInsets.only(top: topSpacing ?? 10, bottom: 6),
        child: Text(
          block.text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: headingColor.withValues(alpha: 0.85),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: topSpacing ?? 0, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('· ', style: TextStyle(fontSize: 13, color: color)),
          Expanded(
            child: Text(
              block.text,
              style: TextStyle(fontSize: 13, height: 1.35, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// 解析 release notes：`#` 标题 → 小节标题；`-/*/·/•` 与普通行 → 条目。
List<_NoteBlock> _parseNotes(String raw) {
  final blocks = <_NoteBlock>[];
  final headingRe = RegExp(r'^#{1,6}\s*');
  final bulletRe = RegExp(r'^[-*•·]\s*');
  for (final line in raw.split('\n')) {
    var text = line.trim();
    if (text.isEmpty) continue;
    final heading = headingRe.firstMatch(text);
    if (heading != null) {
      text = text.substring(heading.end).trim();
      if (text.isEmpty) continue;
      blocks.add(_NoteBlock(_stripInlineMarkdown(text), heading: true));
      continue;
    }
    text = text.replaceFirst(bulletRe, '').trim();
    if (text.isEmpty) continue;
    blocks.add(_NoteBlock(_stripInlineMarkdown(text)));
  }
  return blocks;
}

/// 去掉行内 Markdown 标记（加粗、代码、链接），只留可读文字。
String _stripInlineMarkdown(String text) {
  var s = text;
  s = s.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '');
  s = s.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
  return s.trim();
}

/// 浅色主题下主色太浅（如薄荷绿），用于小字号文字/图标时压深一档；
/// 暗色主题主色本身足够亮，直接用。
Color _accentOnSurface(ColorScheme cs) {
  if (cs.brightness == Brightness.dark) return cs.primary;
  return Color.lerp(cs.primary, const Color(0xFF16241F), 0.55)!;
}
