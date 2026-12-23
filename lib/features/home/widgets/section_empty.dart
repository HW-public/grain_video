import 'package:material_ui/material_ui.dart';

/// 分区行内空态（整个分区占位居中显示）。
class SectionEmpty extends StatelessWidget {
  const SectionEmpty({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 96,
      child: Center(
        child: Text(
          message,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}
