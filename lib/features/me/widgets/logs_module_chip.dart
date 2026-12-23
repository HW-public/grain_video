import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class LogsModuleChip extends StatelessWidget {
  const LogsModuleChip({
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
