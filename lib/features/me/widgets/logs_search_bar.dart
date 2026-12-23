import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/widgets/logs_svgs.dart';

class LogsSearchBar extends StatelessWidget {
  const LogsSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    required this.onTap,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: AppTokens.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTokens.logsBorder),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            SvgPicture.string(LogsSvgs.search, width: 14, height: 14),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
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
                key: const Key('logs-search-clear'),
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
      ),
    );
  }
}
