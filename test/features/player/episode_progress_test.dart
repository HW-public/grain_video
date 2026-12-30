import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';

void main() {
  late AppDatabase db;
  late WatchHistoryRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = WatchHistoryRepository(db);
  });

  tearDown(() => db.close());

  Future<List<WatchHistory>> seed(
    List<
      ({String url, String title, int index, int positionMs, int durationMs})
    >
    rows,
  ) async {
    for (final r in rows) {
      await repo.saveProgress(
        sourcePackage: 'pkg',
        bangumiUrl: 'bg',
        title: '番',
        episodeUrl: r.url,
        episodeTitle: r.title,
        episodeIndex: r.index,
        positionMs: r.positionMs,
        durationMs: r.durationMs,
      );
    }
    return repo.forBangumi('pkg', 'bg');
  }

  test('episodeProgressFor 与逐集 latestHistoryForEpisode 结果一致', () async {
    final history = await seed([
      (
        url: 'u1',
        title: '第1集',
        index: 0,
        positionMs: 30000,
        durationMs: 100000,
      ),
      (
        url: 'u2',
        title: '第2集',
        index: 1,
        positionMs: 98000,
        durationMs: 100000,
      ),
      (
        url: 'cross-line',
        title: '第3话',
        index: -1,
        positionMs: 20000,
        durationMs: 100000,
      ),
    ]);
    const episodes = [
      Episode(title: '第1话', url: 'other1'),
      Episode(title: '第2话', url: 'other2'),
      Episode(title: '第3话', url: 'other3'),
      Episode(title: '特别篇', url: 'sp1'),
      Episode(title: '特别篇', url: 'sp2'),
    ];

    final map = episodeProgressFor(history, episodes);
    final expected = <String, double>{};
    for (var i = 0; i < episodes.length; i++) {
      final e = episodes[i];
      final titleUnique =
          e.title.isNotEmpty &&
          episodes.where((x) => x.title == e.title).length == 1;
      final watched = latestHistoryForEpisode(
        history,
        episodeUrl: e.url,
        episodeIndex: i,
        episodeTitle: e.title,
        episodeTitleUnique: titleUnique,
      );
      if (watched == null || watched.durationMs <= 0) continue;
      expected[e.url] = watched.positionMs >= watched.durationMs - 5000
          ? 1.0
          : (watched.positionMs / watched.durationMs).clamp(0.0, 1.0);
    }

    expect(map, expected);
    expect(map['other1'], closeTo(0.3, 1e-6));
    expect(map['other2'], 1.0, reason: '接近片尾记为看完');
    expect(map['other3'], 0.2, reason: '无序号旧记录按两侧解析集号匹配，不按列表下标+1');
  });

  test('预告占位的列表不会把第 1 集旧进度算到预告上', () async {
    final history = await seed([
      (
        url: 'legacy-ep1',
        title: '第01集',
        index: -1,
        positionMs: 40000,
        durationMs: 100000,
      ),
    ]);
    const episodes = [
      Episode(title: '预告', url: 'trailer'),
      Episode(title: '第01话', url: 'ep1'),
    ];

    final map = episodeProgressFor(history, episodes);
    expect(map.containsKey('trailer'), isFalse);
    expect(map['ep1'], 0.4);
  });
}
