import 'package:material_ui/material_ui.dart';

/// 反馈类型单选行的一项（id + 文案 key + SVG + 图标底色）。
typedef FeedbackTypeOption = ({
  String id,
  String titleKey,
  String subKey,
  String svg,
  Color tile,
});
