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

/// 把历史记录映射到当前线路的选集 URL，供选集格显示进度。
Map<String, double> episodeProgressFor(
  Iterable<WatchHistory> history,
  List<Episode> episodes,
) {
  final result = <String, double>{};
  for (var i = 0; i < episodes.length; i++) {
    final episode = episodes[i];
    final title = episode.title;
    final watched = latestHistoryForEpisode(
      history,
      episodeUrl: episode.url,
      episodeIndex: i,
      episodeTitle: title,
      episodeTitleUnique:
          title.isNotEmpty &&
          episodes.where((e) => e.title == title).length == 1,
    );
    if (watched == null || watched.durationMs <= 0) continue;
    result[episode.url] = watched.positionMs >= watched.durationMs - 5000
        ? 1.0
        : (watched.positionMs / watched.durationMs).clamp(0.0, 1.0);
  }
  return result;
}
