import 'package:flutter/foundation.dart';

/// 跨功能页的搜索请求信号：播放页错误页「换个源」把标题写进来，搜索页
/// （外壳 IndexedStack 里常驻）监听到后预填输入框并立即聚合搜索。
///
/// 放在 core 层避免 feature 之间互相 import（check_imports 会拦）。
class SearchIntent extends ChangeNotifier {
  SearchIntent._();

  static final SearchIntent instance = SearchIntent._();

  String? _keyword;

  /// 发起一次搜索请求（空串忽略）。
  void request(String keyword) {
    final k = keyword.trim();
    if (k.isEmpty) return;
    _keyword = k;
    notifyListeners();
  }

  /// 取走待处理的关键词（只消费一次）。
  String? take() {
    final k = _keyword;
    _keyword = null;
    return k;
  }
}
