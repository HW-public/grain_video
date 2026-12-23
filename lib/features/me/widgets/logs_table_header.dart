import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class LogsTableHeader extends StatelessWidget {
  const LogsTableHeader({
    super.key,
    required this.timeLabel,
    required this.levelLabel,
    required this.moduleLabel,
  });

  final String timeLabel;
  final String levelLabel;
  final String moduleLabel;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 11.5,
      height: 14 / 11.5,
      fontWeight: FontWeight.w500,
      color: AppTokens.textTertiary,
    );
    return Container(
      height: 28,
      padding: const EdgeInsets.only(left: 12, right: 12),
      decoration: const BoxDecoration(
        color: AppTokens.logsHeaderBg,
        border: Border(bottom: BorderSide(color: AppTokens.logsBorder)),
      ),
      child: Row(
        children: [
          SizedBox(width: 88, child: Text(timeLabel, style: style)),
          SizedBox(width: 56, child: Text(levelLabel, style: style)),
          Expanded(child: Text(moduleLabel, style: style)),
        ],
      ),
    );
  }
}
