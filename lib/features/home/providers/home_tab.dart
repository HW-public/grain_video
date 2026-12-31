/// 首页顶部分类 Tab（设计稿 4:31 / 286:4 / 286:906 / 286:540）。
///
/// [category] 是传给插件 `category` 导出的分类名（插件协议约定中文
/// 「电影」「综艺」，不随界面语言变化）；null 表示各源 latest 第 1 页（顺序逐源加载）。
enum HomeTab {
  recommend(null, 'home.tabRecommend'),
  movie('电影', 'home.tabMovie'),
  variety('综艺', 'home.tabVariety');

  const HomeTab(this.category, this.labelKey);

  final String? category;

  /// Tab 文案 l10n key。
  final String labelKey;
}
