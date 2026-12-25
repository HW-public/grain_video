import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/note_block.dart';
import 'package:grain_video/core/update/widgets/update_note_row.dart';

class UpdateNotesCard extends StatelessWidget {
  const UpdateNotesCard({
    super.key,
    required this.blocks,
    required this.current,
    required this.latest,
    required this.force,
  });

  final List<NoteBlock> blocks;
  final String current;
  final String latest;
  final bool force;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: force ? AppTokens.updateForceNotesBg : AppTokens.updateNotesBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: force
              ? AppTokens.updateForceNotesBorder
              : AppTokens.cacheCardBorder,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'update.notesTitle'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  'v$current → v$latest',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(
            height: 1,
            thickness: 1,
            color: AppTokens.cacheCardBorder,
          ),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < blocks.length; i++)
                    UpdateNoteRow(block: blocks[i], first: i == 0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
