import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 简介：默认最多 3 行（Figma 320:13366），可展开/收起。
class DescriptionBlock extends StatefulWidget {
  const DescriptionBlock({super.key, required this.text});

  final String text;

  @override
  State<DescriptionBlock> createState() => _DescriptionBlockState();
}

class _DescriptionBlockState extends State<DescriptionBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) {
      return Text(
        FlutterI18n.translate(context, 'detail.noDescription'),
        style: const TextStyle(fontSize: 11.5, color: AppTokens.textTertiary),
      );
    }
    final style = const TextStyle(
      fontSize: 11.5,
      height: 1.55,
      color: AppTokens.textSecondary,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 3,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: constraints.maxWidth);
        final overflow = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              maxLines: _expanded ? null : 3,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflow)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: AppTokens.space1),
                  child: Text(
                    FlutterI18n.translate(
                      context,
                      _expanded ? 'detail.collapse' : 'detail.expand',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTokens.brandDeep,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
