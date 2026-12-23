import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/note_tag.dart';

class UpdateNoteTagChip extends StatelessWidget {
  const UpdateNoteTagChip({super.key, required this.tag});

  final NoteTag tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: switch (tag) {
          NoteTag.feat => AppTokens.cacheMintSoft,
          NoteTag.improve => AppTokens.cacheBlueTile,
          NoteTag.fix => AppTokens.cacheAmberTile,
        },
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        FlutterI18n.translate(context, switch (tag) {
          NoteTag.feat => 'update.tagFeat',
          NoteTag.improve => 'update.tagImprove',
          NoteTag.fix => 'update.tagFix',
        }),
        style: TextStyle(
          fontSize: 10,
          height: 12 / 10,
          fontWeight: FontWeight.w600,
          color: switch (tag) {
            NoteTag.feat => AppTokens.brandDeep,
            NoteTag.improve => AppTokens.cacheBlueIcon,
            NoteTag.fix => AppTokens.cacheTagText,
          },
        ),
      ),
    );
  }
}
