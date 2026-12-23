import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class FeedbackDiagToggle extends StatelessWidget {
  const FeedbackDiagToggle({
    super.key,
    required this.enabled,
    required this.onChanged,
  });

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: enabled,
      child: GestureDetector(
        key: const Key('feedback-diag-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!enabled),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            alignment: enabled ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: enabled
                  ? AppTokens.defaultPalette.primary
                  : AppTokens.feedbackToggleOff,
              borderRadius: BorderRadius.circular(12),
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
