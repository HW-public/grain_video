import 'package:material_ui/material_ui.dart';

/// 封面共享元素（用户拍板 2026-12-01「主页到播放的过渡动画」）：
/// 入口卡片封面与播放页首帧用同一 Hero tag，点击后封面原地放大飞入
/// 播放器视频区。tag 为空时原样返回（无封面/降级场景零成本）。
///
/// tag 由入口页自行加前缀保证同屏唯一（同一封面可能同时出现在
/// 首页轮播和「最近更新」里，裸 cover URL 做 tag 会撞车）。
class HeroCover extends StatelessWidget {
  const HeroCover({super.key, required this.tag, required this.child});

  final String tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (tag.isEmpty) return child;
    return Hero(tag: tag, child: child);
  }
}
