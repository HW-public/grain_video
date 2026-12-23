import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/features/search/providers/search_hit.dart';
import 'package:grain_video/features/search/providers/source_latest.dart';

export 'package:grain_video/features/search/providers/search_hit.dart';
export 'package:grain_video/features/search/providers/search_history_notifier.dart';
export 'package:grain_video/features/search/providers/source_latest.dart';

/// 搜索页状态编排。
///
/// 输入框文本（[searchQueryProvider]）与已提交关键词
/// （[searchKeywordProvider]）分离：输入经 500ms 防抖或键盘提交后
/// 才写入关键词，触发 [searchResultsProvider] 重新搜索。

/// 输入框当前文本（未提交）。
final searchQueryProvider = NotifierProvider<_QueryHolder, String>(
  _QueryHolder.new,
);

class _QueryHolder extends Notifier<String> {
  @override
  String build() => '';

  /// 外部写入（riverpod 3 中 [state] setter 为受保护成员）。
  void update(String value) => state = value;
}

/// 已提交、正在搜索的关键词；空串表示未搜索（展示初始态）。
final searchKeywordProvider = NotifierProvider<_KeywordHolder, String>(
  _KeywordHolder.new,
);

class _KeywordHolder extends Notifier<String> {
  @override
  String build() => '';

  /// 外部写入（riverpod 3 中 [state] setter 为受保护成员）。
  void update(String value) => state = value;
}

/// 源筛选：选中的插件 package；null=全部源。仅作用于结果区。
final searchSourceFilterProvider = NotifierProvider<_SourceFilter, String?>(
  _SourceFilter.new,
);

class _SourceFilter extends Notifier<String?> {
  @override
  String? build() => null;

  /// 再次点选同一源即复位为「全部」。
  void select(String? package) => state = package;
}

/// 源 chips 上的 emoji：取插件 metadata 的 `emoji` 字段，缺省 🧩。
String emojiOf(PluginInfo info) {
  try {
    final json = jsonDecode(info.raw);
    if (json is Map &&
        json['emoji'] is String &&
        (json['emoji'] as String).isNotEmpty) {
      return json['emoji'] as String;
    }
  } on Object {
    // 元数据非法时用兜底图标。
  }
  return '🧩';
}

/// 跨全部已安装插件并发 callSearch 并聚合。
///
/// 单插件失败（超时/trap/解析失败）跳过，不影响其它插件结果；
/// 插件非空但全部失败时抛错，由页面呈现错误态。
final searchResultsProvider = FutureProvider.autoDispose
    .family<List<SearchHit>, String>((ref, keyword) async {
      if (keyword.isEmpty) return const [];

      final manager = ref.watch(pluginManagerProvider.notifier);
      final entries = ref.watch(pluginManagerProvider);

      var failed = 0;
      Object? firstError;
      Future<List<SearchHit>> probe(PluginEntry entry) async {
        try {
          final items = await manager.callSearch(entry, keyword);
          return [
            for (final item in items) SearchHit(item: item, source: entry.info),
          ];
        } on Object catch (err) {
          failed++;
          firstError ??= err;
          // 单源失败不影响其它源，但必须留痕（L2）。
          AppLogger.w(
            LogTag.search,
            'plugin search failed: ${entry.info.package}',
            err,
          );
          return const [];
        }
      }

      final groups = await Future.wait(entries.map(probe));
      if (entries.isNotEmpty && failed == entries.length) {
        // 保留首个真实错误交给 friendlyError 归类，不要用无类型的 StateError。
        throw firstError ?? StateError('all plugins failed for "$keyword"');
      }
      return [for (final g in groups) ...g];
    });

final sourceLatestProvider =
    AsyncNotifierProvider.family<SourceLatest, List<BangumiItem>, String>(
      (package) => SourceLatest(package),
    );

/// 源主页：只搜单个插件。
final sourceSearchProvider =
    FutureProvider.family<
      List<BangumiItem>,
      ({String keyword, String package})
    >((ref, arg) async {
      final entry = ref
          .watch(pluginManagerProvider)
          .where((e) => e.info.package == arg.package)
          .firstOrNull;
      if (entry == null) return const [];
      return ref
          .read(pluginManagerProvider.notifier)
          .callSearch(entry, arg.keyword);
    });
