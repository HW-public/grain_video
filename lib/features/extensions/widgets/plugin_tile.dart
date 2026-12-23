import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_updater.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/widgets/plugin_icon.dart';

/// 单个插件条目卡（Figma 27:210 范式演进版）：白底 r12 高 64，
/// 矢量/在线 icon 40 + 两行文本：
/// - 第一行 名称 14/600，类型/语言标签右对齐贴边
/// - 第二行 站点 · 版本 11.5；有更新时整行变主题色并显示「vA → vB 可更新」
/// 右侧出「更新」描边药丸；无「设置 ›」入口（配置项随扩展详情页一并取消，
/// 操作=左滑删除/点按看日志）。
class PluginTile extends StatefulWidget {
  const PluginTile({
    super.key,
    required this.entry,
    this.release,
    required this.onTap,
    required this.onUpdate,
  });

  final PluginEntry entry;

  /// 清单中可更新的 release；null = 已最新。
  final PluginRelease? release;
  final VoidCallback onTap;
  final Future<void> Function() onUpdate;

  @override
  State<PluginTile> createState() => _PluginTileState();
}

class _PluginTileState extends State<PluginTile> {
  /// 更新请求在途：按钮变转圈并挡住重复点击。
  var _updating = false;

  Future<void> _tapUpdate() async {
    // 双击在同一帧内会各触发一次（重建尚未发生），必须显式挡。
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await widget.onUpdate();
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  /// 按内容源给个稳定矢量 icon（无真实图标字段，用站点名哈希避免频繁变动）。
  static const _icons = [
    Icons.movie_outlined,
    Icons.menu_book_outlined,
    Icons.book_outlined,
    Icons.live_tv_outlined,
    Icons.inventory_2_outlined,
    Icons.local_movies_outlined,
    Icons.video_library_outlined,
    Icons.podcasts_outlined,
  ];

  static IconData _iconFor(PluginEntry entry) {
    final site = siteOfEntry(entry);
    var hash = 0;
    for (final code in site.codeUnits) {
      hash = (hash + code) % _icons.length;
    }
    return _icons[hash];
  }

  /// 版本行：本地版本为空（metadata 缺 version）时显示「版本未知」，
  /// 不要说成「未知 · 最新」——无法判断是否有更新。
  static String _versionLabel(BuildContext context, String version) {
    if (version.trim().isEmpty) {
      return FlutterI18n.translate(context, 'extensions.versionUnknown');
    }
    return '${PluginUpdater.displayVersion(version)} · '
        '${FlutterI18n.translate(context, 'extensions.latest')}';
  }

  /// 类型/语言标签：metadata 的 type/lang 映射为本地化短词，未识别不显示。
  List<String> _tags(BuildContext context) {
    final out = <String>[];
    const typeKeys = {
      'bangumi': 'extensions.typeBangumi',
      'movie': 'extensions.typeMovie',
      'manga': 'extensions.typeManga',
      'novel': 'extensions.typeNovel',
      'music': 'extensions.typeMusic',
    };
    const langKeys = {
      'zh': 'extensions.langZh',
      'zh-cn': 'extensions.langZh',
      'zh-tw': 'extensions.langZh',
      'en': 'extensions.langEn',
      'ja': 'extensions.langJa',
    };
    final typeKey = typeKeys[widget.entry.info.type.toLowerCase()];
    if (typeKey != null) out.add(FlutterI18n.translate(context, typeKey));
    final langKey = langKeys[widget.entry.info.lang.toLowerCase()];
    if (langKey != null) out.add(FlutterI18n.translate(context, langKey));
    return out;
  }

  /// 站点行：优先 webSite 主机名（去 www.），回退 package。
  String get _siteLabel => siteOfEntry(widget.entry);

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final pending = widget.release;
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
          child: Row(
            children: [
              // 有声明图标就用原站图标，缺失回落到按站点哈希的矢量图标。
              PluginIcon(
                iconUrl: entry.info.icon,
                fallback: _iconFor(entry),
                size: 40,
                iconColor: cs.onSurface,
              ),
              const SizedBox(width: AppTokens.space3),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 第一行：名称（可截断）+ 标签右对齐贴卡片右缘。
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.info.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_tags(context).isNotEmpty) ...[
                          const SizedBox(width: AppTokens.space2),
                          _TagRow(tags: _tags(context)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    // 第二行：站点 · 版本 / 更新提示（左），更新按钮（右）。
                    // 按钮与标签共用同一条右边线，避免两行右缘参差。
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            pending == null
                                ? '$_siteLabel · '
                                      '${_versionLabel(context, entry.info.version)}'
                                : '$_siteLabel · '
                                      '${FlutterI18n.translate(context, 'extensions.updatable', translationParams: {'from': PluginUpdater.displayVersion(entry.info.version), 'to': PluginUpdater.displayVersion(pending.version)})}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: pending == null
                                  ? cs.onSurface.withValues(alpha: 0.65)
                                  : cs.primary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (pending != null) ...[
                          const SizedBox(width: AppTokens.space2),
                          if (_updating)
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Center(
                                child: SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: cs.primary,
                                  ),
                                ),
                              ),
                            )
                          else
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: cs.primary,
                                side: BorderSide(color: cs.primary, width: 1),
                                minimumSize: const Size(0, 24),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusChip,
                                  ),
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: _tapUpdate,
                              child: Text(
                                FlutterI18n.translate(
                                  context,
                                  'extensions.update',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 名称后的小号类型/语言标签组（弱底 pill，不抢标题视觉）。
class _TagRow extends StatelessWidget {
  const _TagRow({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < tags.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(AppTokens.radiusChip),
            ),
            child: Text(
              tags[i],
              style: TextStyle(
                fontSize: 10,
                height: 1.3,
                fontWeight: FontWeight.w500,
                color: cs.primary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
