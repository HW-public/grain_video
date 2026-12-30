import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/player/providers/bangumi_ref.dart';

export 'package:grain_video/features/player/providers/bangumi_actions.dart';
export 'package:grain_video/features/player/providers/bangumi_ref.dart';

/// 按包名从已装载插件里找条目来源；找不到（未安装/已卸载）返回 null。
final bangumiEntryProvider = Provider.autoDispose
    .family<PluginEntry?, BangumiRef>((ref, bangumi) {
      final entries = ref.watch(pluginManagerProvider);
      for (final e in entries) {
        if (e.info.package == bangumi.src) return e;
      }
      return null;
    });

/// 收藏状态（实时反映 favorites 表）。
final favoriteProvider = FutureProvider.autoDispose.family<bool, BangumiRef>((
  ref,
  bangumi,
) async {
  final repo = ref.watch(favoritesRepositoryProvider);
  return repo.isFavorite(bangumi.src, bangumi.url);
});

/// 某条目的观看记录；播放器换集落库后会自动刷新。
final bangumiHistoryProvider = FutureProvider.autoDispose
    .family<List<WatchHistory>, BangumiRef>((ref, bangumi) {
      return ref
          .watch(watchHistoryRepositoryProvider)
          .forBangumi(bangumi.src, bangumi.url);
    });

/// 选集进度 Provider：只在历史或选集列表变化时重算，避免播放器状态每次
/// 变化都在 build 里同步跑一遍进度映射。
final episodeProgressProvider = Provider.autoDispose
    .family<
      Map<String, double>,
      ({BangumiRef bangumi, List<Episode> episodes})
    >((ref, key) {
      final history =
          ref.watch(bangumiHistoryProvider(key.bangumi)).value ??
          const <WatchHistory>[];
      return episodeProgressFor(history, key.episodes);
    });

/// 把历史记录映射到当前线路的选集 URL，供选集格显示进度。
/// 预建标题计数与历史索引，复杂度 O(E + H)，不做逐集全量扫描。
Map<String, double> episodeProgressFor(
  Iterable<WatchHistory> history,
  List<Episode> episodes,
) {
  final result = <String, double>{};
  if (episodes.isEmpty || history.isEmpty) return result;

  final titleCounts = <String, int>{};
  for (final e in episodes) {
    if (e.title.isNotEmpty) {
      titleCounts[e.title] = (titleCounts[e.title] ?? 0) + 1;
    }
  }

  void putNewest<K>(Map<K, WatchHistory> map, K key, WatchHistory value) {
    final prev = map[key];
    if (prev == null || value.updatedAt.isAfter(prev.updatedAt)) {
      map[key] = value;
    }
  }

  final byUrl = <String, WatchHistory>{};
  final byIndex = <int, WatchHistory>{};
  final legacyByTitle = <String, WatchHistory>{};
  final legacyByNumber = <int, WatchHistory>{};
  for (final h in history) {
    putNewest(byUrl, h.episodeUrl, h);
    if (h.episodeIndex >= 0) {
      putNewest(byIndex, h.episodeIndex, h);
      continue;
    }
    if (h.episodeTitle.isNotEmpty) {
      putNewest(legacyByTitle, h.episodeTitle, h);
    }
    final number = legacyHistoryEpisodeNumber(h.episodeTitle);
    if (number != null && number > 0) {
      putNewest(legacyByNumber, number, h);
    }
  }

  for (var i = 0; i < episodes.length; i++) {
    final episode = episodes[i];
    final title = episode.title;
    final titleUnique = title.isNotEmpty && titleCounts[title] == 1;
    WatchHistory? latest;
    final candidates = <WatchHistory?>[
      byUrl[episode.url],
      byIndex[i],
      if (titleUnique) legacyByTitle[title],
      legacyByNumber[legacyHistoryEpisodeNumber(title)],
    ];
    for (final h in candidates) {
      if (h == null) continue;
      if (!episodeHistoryMatches(
        h,
        episodeUrl: episode.url,
        episodeIndex: i,
        episodeTitle: title,
        episodeTitleUnique: titleUnique,
      )) {
        continue;
      }
      if (latest == null || h.updatedAt.isAfter(latest.updatedAt)) {
        latest = h;
      }
    }
    final watched = latest;
    if (watched == null || watched.durationMs <= 0) continue;
    result[episode.url] = watched.positionMs >= watched.durationMs - 5000
        ? 1.0
        : (watched.positionMs / watched.durationMs).clamp(0.0, 1.0);
  }
  return result;
}
