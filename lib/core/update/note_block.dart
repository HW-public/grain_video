import 'package:grain_video/core/update/note_tag.dart';

/// 更新日志解析后的一个块：小节标题或条目（可带 新功能/优化/修复 标签）。
class NoteBlock {
  const NoteBlock(this.text, {this.heading = false, this.tag});

  final String text;
  final bool heading;
  final NoteTag? tag;
}

/// 解析 release notes：`#` 标题 → 小节标题；支持 Conventional Commits
/// （`feat:`/`fix:`/`perf:` 等）与中文前缀（`新增`/`修复`/`优化`）映射彩色标签。
List<NoteBlock> parseNotes(String raw) {
  final blocks = <NoteBlock>[];
  final headingRe = RegExp(r'^#{1,6}\s*');
  final bulletRe = RegExp(r'^[-*•·]\s*');
  final tagRe = RegExp(
    r'^(feat|fix|perf|refactor|style)(?:\([^)]*\))?\s*[:：]\s*',
    caseSensitive: false,
  );
  final cnTagRe = RegExp(r'^(新功能|新增|修复|优化|改进)\s*[:：]?\s*');
  for (final line in raw.split('\n')) {
    var text = line.trim();
    if (text.isEmpty) continue;
    final heading = headingRe.firstMatch(text);
    if (heading != null) {
      text = text.substring(heading.end).trim();
      if (text.isEmpty) continue;
      blocks.add(NoteBlock(stripInlineMarkdown(text), heading: true));
      continue;
    }
    text = text.replaceFirst(bulletRe, '').trim();
    NoteTag? tag;
    final m = tagRe.firstMatch(text);
    if (m != null) {
      final kind = m.group(1)!.toLowerCase();
      tag = switch (kind) {
        'feat' => NoteTag.feat,
        'fix' => NoteTag.fix,
        _ => NoteTag.improve,
      };
      text = text.substring(m.end).trim();
    } else {
      final cm = cnTagRe.firstMatch(text);
      if (cm != null) {
        final label = cm.group(1)!;
        tag = switch (label) {
          '新功能' || '新增' => NoteTag.feat,
          '修复' => NoteTag.fix,
          _ => NoteTag.improve,
        };
        text = text.substring(cm.end).trim();
      }
    }
    if (text.isEmpty) continue;
    blocks.add(NoteBlock(stripInlineMarkdown(text), tag: tag));
  }
  return blocks;
}

/// 去掉行内 Markdown 标记（加粗、代码、链接），只留可读文字。
String stripInlineMarkdown(String text) {
  var s = text;
  s = s.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '');
  s = s.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
  return s.trim();
}
