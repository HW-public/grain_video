import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/widgets/logs_svgs.dart';

/// 帮助中心（Figma 320:14544）：
/// 副标题 → 搜索框 → 分类胶囊（全部 / 版本更新 / 扩展源与播放 / 离线下载 /
/// 数据与隐私）→ FAQ 手风琴卡（首条默认展开）→「没找到答案？」提交反馈卡。
///
/// 搜索同时匹配问题、分类标签与答案正文；分类与关键词叠加过滤。
/// 手风琴一次只展开一条；切换分类或输入关键词时收起展开项。
class HelpCenterPage extends StatefulWidget {
  const HelpCenterPage({super.key});

  @override
  State<HelpCenterPage> createState() => _HelpCenterPageState();
}

typedef _FaqOption = ({
  String id,
  String category,
  String tagKey,
  List<String> stepKeys,
});

class _HelpCenterPageState extends State<HelpCenterPage> {
  static const List<String> _categories = [
    'all',
    'update',
    'source',
    'download',
    'privacy',
  ];

  static const List<_FaqOption> _faqs = [
    (
      id: 'update',
      category: 'update',
      tagKey: 'help.catUpdate',
      stepKeys: [
        'help.faqUpdateStep1',
        'help.faqUpdateStep2',
        'help.faqUpdateStep3',
      ],
    ),
    (
      id: 'favorites',
      category: 'privacy',
      tagKey: 'help.catPrivacy',
      stepKeys: ['help.faqFavoritesStep1', 'help.faqFavoritesStep2'],
    ),
    (
      id: 'source',
      category: 'source',
      tagKey: 'help.catSource',
      stepKeys: [
        'help.faqSourceStep1',
        'help.faqSourceStep2',
        'help.faqSourceStep3',
      ],
    ),
    (
      id: 'export',
      category: 'download',
      tagKey: 'help.catDownload',
      stepKeys: ['help.faqExportStep1', 'help.faqExportStep2'],
    ),
    (
      id: 'cache',
      category: 'download',
      tagKey: 'help.catDownload',
      stepKeys: [
        'help.faqCacheStep1',
        'help.faqCacheStep2',
        'help.faqCacheStep3',
      ],
    ),
    (
      id: 'decode',
      category: 'source',
      tagKey: 'help.catSource',
      stepKeys: [
        'help.faqDecodeStep1',
        'help.faqDecodeStep2',
        'help.faqDecodeStep3',
      ],
    ),
  ];

  String _category = 'all';
  String _query = '';
  final _search = TextEditingController();
  String? _expandedId = 'update';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _t(String key, [Map<String, String>? params]) =>
      FlutterI18n.translate(context, key, translationParams: params);

  bool _matches(_FaqOption faq) {
    if (_category != 'all' && faq.category != _category) return false;
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = [
      _t('help.faq_${faq.id}_q'),
      _t(faq.tagKey),
      _t('help.faq_${faq.id}_intro'),
      for (final key in faq.stepKeys) _t(key),
    ].join('\n').toLowerCase();
    return haystack.contains(q);
  }

  void _selectCategory(String id) {
    if (_category == id) return;
    setState(() {
      _category = id;
      _expandedId = null;
    });
  }

  void _toggle(String id) {
    setState(() => _expandedId = _expandedId == id ? null : id);
  }

  void _onQueryChanged(String value) {
    setState(() {
      _query = value;
      _expandedId = null;
    });
  }

  void _clearQuery() {
    _search.clear();
    _onQueryChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final visible = _faqs.where(_matches).toList(growable: false);
    return Scaffold(
      backgroundColor: AppTokens.helpPageBg,
      appBar: AppBar(
        title: Text(
          _t('help.title'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          2,
          AppTokens.space4,
          AppTokens.space6,
        ),
        children: [
          Text(
            _t('help.subtitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          _SearchBar(
            controller: _search,
            hint: _t('help.searchHint'),
            onChanged: _onQueryChanged,
            onClear: _clearQuery,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in _categories)
                _CategoryChip(
                  key: Key('help-cat-$id'),
                  label: _t('help.cat${id[0].toUpperCase()}${id.substring(1)}'),
                  selected: _category == id,
                  onTap: () => _selectCategory(id),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTokens.helpBorder),
            ),
            child: visible.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: EmptyState(
                      icon: Icons.search_off_outlined,
                      message: _t('help.empty'),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0) const _Divider(),
                        _FaqItem(
                          key: Key('help-faq-${visible[i].id}'),
                          option: visible[i],
                          question: _t('help.faq_${visible[i].id}_q'),
                          tag: _t(visible[i].tagKey),
                          intro: _t('help.faq_${visible[i].id}_intro'),
                          steps: [
                            for (final key in visible[i].stepKeys) _t(key),
                          ],
                          expanded: _expandedId == visible[i].id,
                          onTap: () => _toggle(visible[i].id),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _ContactCard(
            title: _t('help.contactTitle'),
            subtitle: _t('help.contactSubtitle'),
            buttonLabel: _t('help.contactButton'),
            onTap: () => context.push(MeRoutes.feedback),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTokens.helpBorder),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          SvgPicture.string(LogsSvgs.search, width: 16, height: 16),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const Key('help-search'),
              controller: controller,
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
              key: const Key('help-search-clear'),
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
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    super.key,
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
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? AppTokens.helpMintSoft : AppTokens.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected ? AppTokens.helpMintBorder : AppTokens.helpBorder,
          ),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              height: 13 / 10.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? AppTokens.helpMintInk : AppTokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(height: 1, color: AppTokens.helpBorder),
    );
  }
}

class _FaqItem extends StatelessWidget {
  const _FaqItem({
    super.key,
    required this.option,
    required this.question,
    required this.tag,
    required this.intro,
    required this.steps,
    required this.expanded,
    required this.onTap,
  });

  final _FaqOption option;
  final String question;
  final String tag;
  final String intro;
  final List<String> steps;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: expanded ? AppTokens.helpTintBg : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(10, 14, 12, expanded ? 14 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            question,
                            style: TextStyle(
                              fontSize: expanded ? 12.5 : 12,
                              height: 15 / 12,
                              fontWeight: expanded
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: expanded
                                  ? AppTokens.helpMintInk
                                  : AppTokens.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          height: 20,
                          constraints: const BoxConstraints(minWidth: 72),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: expanded
                                ? AppTokens.surface
                                : AppTokens.helpTintBg,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            tag,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              height: 12 / 10,
                              fontWeight: FontWeight.w500,
                              color: expanded
                                  ? AppTokens.helpMintInk
                                  : AppTokens.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          expanded ? Icons.remove_rounded : Icons.add_rounded,
                          size: 16,
                          color: expanded
                              ? AppTokens.helpMintInk
                              : AppTokens.textTertiary,
                        ),
                      ],
                    ),
                    if (expanded) ...[
                      const SizedBox(height: 16),
                      Text(
                        intro,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 14 / 11,
                          color: AppTokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (var i = 0; i < steps.length; i++)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                          child: _StepRow(index: i + 1, text: steps[i]),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppTokens.helpMintSoft,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$index',
            style: const TextStyle(
              fontSize: 11,
              height: 13 / 11,
              fontWeight: FontWeight.w700,
              color: AppTokens.helpMintInk,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                height: 14 / 11,
                color: AppTokens.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 80),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppTokens.helpMintSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 17 / 14,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.helpMintInk,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            key: const Key('help-contact-feedback'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Container(
              width: 108,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTokens.helpMintBorder),
              ),
              child: Text(
                buttonLabel,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 14 / 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.helpMintInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
