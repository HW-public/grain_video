import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class FeedbackSectionLabel extends StatelessWidget {
  const FeedbackSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13.5,
        height: 16 / 13.5,
        fontWeight: FontWeight.w600,
        color: AppTokens.textPrimary,
      ),
    );
  }
}
