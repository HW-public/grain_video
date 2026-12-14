import 'package:material_ui/material_ui.dart';

/// 内容区最大宽度约束（居中）。
///
/// 表单/设置/列表这类「读」的页面在 1440 宽的桌面窗口里铺满会很难读，
/// 收在 [maxWidth] 内并居中；图文网格页不要用它——网格要靠列数自适应
/// 吃掉宽屏（见 [PosterGrid]）。
///
/// 平板优先阶段只有「我的」一级页用到；桌面端接入时二级设置页一并套上。
class ContentBounds extends StatelessWidget {
  const ContentBounds({super.key, required this.child, this.maxWidth = 720});

  final Widget child;

  /// 内容最大宽度：720 是设置类单列列表的可读上限。
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
