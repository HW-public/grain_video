import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/note_block.dart';
import 'package:grain_video/core/update/widgets/update_note_tag_chip.dart';

class UpdateNoteRow extends StatelessWidget {
  const UpdateNoteRow({super.key, required this.block, required this.first});

  final NoteBlock block;
  final bool first;

  @override
  Widget build(BuildContext context) {
    if (block.heading) {
      return Padding(
        padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 4),
        child: Text(
          block.text,
          style: const TextStyle(
            fontSize: 12.5,
            height: 18 / 12.5,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      );
    }
    final tag = block.tag;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tag != null) ...[
            UpdateNoteTagChip(tag: tag),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                block.text,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 15 / 11.5,
                  color: AppTokens.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
