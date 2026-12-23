import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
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

/// 某条目各集观看进度（0~1，key = episodeUrl）：竖屏选集格底部进度条。
final episodeProgressProvider = FutureProvider.autoDispose
    .family<Map<String, double>, BangumiRef>((ref, bangumi) async {
      final history = await ref
          .watch(watchHistoryRepositoryProvider)
          .forBangumi(bangumi.src, bangumi.url);
      return {
        for (final h in history)
          if (h.durationMs > 0)
            h.episodeUrl: (h.positionMs >= h.durationMs - 5000)
                ? 1.0
                : (h.positionMs / h.durationMs).clamp(0.0, 1.0),
      };
    });
