import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';

/// R2-15/16/17：仓储写路径的稳定性与并发安全。
///
/// - 观看历史 upsert 不再删旧插新 → 自增 id 稳定（左滑删除/hero 不漂移）。
/// - 收藏 toggle 事务内读改写，双击不再撞 UNIQUE；显式 remove 幂等。
/// - 追番 setProgress 只 UPDATE，未追条目不复活。
void main() {
  late AppDatabase db;
  late WatchHistoryRepository history;
  late FavoritesRepository favorites;
  late FollowsRepository follows;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    history = WatchHistoryRepository(db);
    favorites = FavoritesRepository(db);
    follows = FollowsRepository(db);
  });

  tearDown(() => db.close());

  test('观看历史同一集重复落库：只一行且 id 不变', () async {
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'ep1',
      positionMs: 1000,
    );
    final first = (await history.recent()).single;

    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'ep1',
      positionMs: 9000,
      durationMs: 24000,
    );

    final rows = await history.recent();
    expect(rows, hasLength(1));
    expect(rows.single.id, first.id, reason: 'upsert 必须保留原自增 id');
    expect(rows.single.positionMs, 9000);
    expect(rows.single.durationMs, 24000);
  });

  test('不同集不会互相覆盖', () async {
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'ep1',
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'ep2',
    );
    expect(await history.recent(), hasLength(2));
  });

  test('同一集切换播放线路：合并为一行并保留记录 id', () async {
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'line-a-1',
      episodeTitle: '第01集',
      episodeIndex: 0,
      positionMs: 1000,
    );
    final first = (await history.recent()).single;

    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'line-b-1',
      episodeTitle: '第01集',
      episodeIndex: 0,
      positionMs: 2000,
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'line-c-1',
      episodeTitle: '第01集',
      episodeIndex: 0,
      positionMs: 3000,
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'line-c-2',
      episodeTitle: '第02集',
      episodeIndex: 1,
      positionMs: 4000,
    );

    final rows = await history.recent();
    expect(rows, hasLength(2));
    final firstEpisode = rows.firstWhere((r) => r.episodeIndex == 0);
    expect(firstEpisode.id, first.id);
    expect(firstEpisode.episodeUrl, 'line-c-1');
    expect(firstEpisode.positionMs, 3000);
    expect(rows.singleWhere((r) => r.episodeIndex == 1).episodeUrl, 'line-c-2');
  });

  test('旧记录没有集序号：按明确集号认领，通用标题不误并', () async {
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'old-line-1',
      episodeTitle: '第01集',
      positionMs: 1000,
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'new-line-1',
      episodeTitle: '第01集',
      episodeIndex: 0,
      positionMs: 2000,
    );
    expect(await history.recent(), hasLength(1));

    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'old-generic',
      episodeTitle: '正片',
      positionMs: 1000,
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'new-generic',
      episodeTitle: '正片',
      episodeIndex: 2,
      positionMs: 2000,
    );
    final rows = await history.recent();
    expect(rows, hasLength(3), reason: '无法确认集号的「正片」不能跨线路合并');
    expect(rows.where((r) => r.episodeTitle == '正片'), hasLength(2));
  });

  test('旧记录无集序号：列表含预告/下标偏移时不按「下标+1」误并', () async {
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'old-ep1',
      episodeTitle: '第01集',
      positionMs: 5000,
      durationMs: 60000,
    );
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'old-ep2',
      episodeTitle: '第02集',
      positionMs: 6000,
      durationMs: 60000,
    );

    // 当前线路第 0 项是预告：第 1 集落在下标 1，第 2 集落在下标 2。
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'new-trailer',
      episodeTitle: '预告',
      episodeIndex: 0,
      positionMs: 3000,
      durationMs: 30000,
    );
    var rows = await history.recent();
    expect(rows, hasLength(3));
    expect(rows.singleWhere((r) => r.episodeUrl == 'old-ep1').positionMs, 5000);

    // 下标 1 的第 1 话只能认领第 01 集旧记录，不能认领「集号 == 下标+1 == 2」的第 02 集。
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      title: '番',
      episodeUrl: 'new-line-ep1',
      episodeTitle: '第1话',
      episodeIndex: 1,
      positionMs: 8000,
      durationMs: 60000,
    );
    rows = await history.recent();
    expect(rows, hasLength(3));
    expect(rows.any((r) => r.episodeUrl == 'old-ep1'), isFalse);
    final merged = rows.singleWhere((r) => r.episodeUrl == 'new-line-ep1');
    expect(merged.episodeIndex, 1);
    expect(merged.positionMs, 8000);
    expect(rows.singleWhere((r) => r.episodeUrl == 'old-ep2').positionMs, 6000);
  });

  test('收藏 remove 幂等，且不会把已删条目复活', () async {
    expect(
      await favorites.toggle(sourcePackage: 'p', bangumiUrl: 'u', title: '番'),
      isTrue,
    );
    await favorites.removeFavorite(sourcePackage: 'p', bangumiUrl: 'u');
    expect(await favorites.isFavorite('p', 'u'), isFalse);
    expect(await favorites.list(), isEmpty);

    // 再删一次：空操作、不抛异常。
    await favorites.removeFavorite(sourcePackage: 'p', bangumiUrl: 'u');
    expect(await favorites.list(), isEmpty);
  });

  test('收藏连续 toggle 不撞唯一约束', () async {
    expect(
      await favorites.toggle(sourcePackage: 'p', bangumiUrl: 'u', title: '番'),
      isTrue,
    );
    expect(
      await favorites.toggle(sourcePackage: 'p', bangumiUrl: 'u', title: '番'),
      isFalse,
    );
    expect(
      await favorites.toggle(sourcePackage: 'p', bangumiUrl: 'u', title: '番'),
      isTrue,
    );
    expect(await favorites.list(), hasLength(1));
  });

  test('未追条目 setProgress 是空操作（不复活、返回 false）', () async {
    expect(
      await follows.setProgress(
        sourcePackage: 'p',
        bangumiUrl: 'u',
        currentEpisode: 3,
        totalEpisode: 12,
      ),
      isFalse,
    );
    expect(await follows.list(), isEmpty);
  });

  test('已追条目 setProgress 只更新进度（返回 true，id 不变）', () async {
    await follows.insertFollow(
      sourcePackage: 'p',
      bangumiUrl: 'u',
      title: '追番',
      totalEpisode: 12,
    );
    final first = (await follows.list()).single;

    expect(
      await follows.setProgress(
        sourcePackage: 'p',
        bangumiUrl: 'u',
        currentEpisode: 7,
        totalEpisode: 12,
      ),
      isTrue,
    );

    final row = await follows.find('p', 'u');
    expect(row, isNotNull);
    expect(row!.id, first.id);
    expect(row.currentEpisode, 7);
    expect(row.title, '追番', reason: 'UPDATE 不应丢失创建时写入的标题');
  });

  test('follow 不会覆盖已有进度（双击追番安全）', () async {
    await follows.insertFollow(
      sourcePackage: 'p',
      bangumiUrl: 'u',
      title: '追番',
      totalEpisode: 12,
    );
    await follows.setProgress(
      sourcePackage: 'p',
      bangumiUrl: 'u',
      currentEpisode: 5,
      totalEpisode: 12,
    );
    await follows.insertFollow(
      sourcePackage: 'p',
      bangumiUrl: 'u',
      title: '追番',
      totalEpisode: 12,
    );
    expect((await follows.find('p', 'u'))!.currentEpisode, 5);
  });

  test('观看历史体积随写入、覆盖与清空变化', () async {
    expect(await history.sizeBytes(), 0);

    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '番剧',
      cover: 'https://example.com/1.jpg',
      episodeUrl: 'ep-1',
      episodeTitle: '第1集',
      positionMs: 1000,
      durationMs: 2000,
    );
    final single = await history.sizeBytes();
    expect(single, greaterThan(0));

    // 同集覆盖不重复累计。
    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '番剧',
      cover: 'https://example.com/1.jpg',
      episodeUrl: 'ep-1',
      episodeTitle: '第1集',
      positionMs: 1500,
      durationMs: 2000,
    );
    expect(await history.sizeBytes(), single);

    await history.saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '番剧',
      episodeUrl: 'ep-2',
    );
    expect(await history.sizeBytes(), greaterThan(single));

    await history.clear();
    expect(await history.sizeBytes(), 0);
  });
}
