import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/theme/tokens.dart';

class LogsFooterButton extends StatelessWidget {
  const LogsFooterButton({
    super.key,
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
