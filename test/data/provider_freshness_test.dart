import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';

/// 跨页数据新鲜度回归（测试缺口 3）：写历史/收藏/追番后首页与「我的」
/// provider 自动刷新（OPT-13）；pluginLatest 各源独立加载与单源失败隔离。
const _pkg = 'pkg.test';

Future<PluginEntry> _entry(String package) async {
  final dir = await Directory.systemTemp.createTemp('grain_fresh_entry_');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/plugin.json');
  await file.writeAsString(
    jsonEncode({
      'schema': 1,
      'id': package,
      'name': package,
      'version': '1.0.0',
      'package': package,
      'type': 'bangumi',
      'lang': 'zh',
      'base': 'https://example.com',
    }),
  );
  return PluginEntry.load(file.path);
}

class _FakeManager extends PluginManager {
  _FakeManager({required this.entries, this.latest});

  final List<PluginEntry> entries;
  final Future<List<BangumiItem>> Function(String package)? latest;

  @override
  List<PluginEntry> build() => entries;

  @override
  Future<List<BangumiItem>> callLatest(
    PluginEntry entry,
    int page, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    return latest?.call(entry.info.package) ?? const [];
  }
}

/// 等待 provider 在写库后异步重算完成并返回非空结果。
Future<T> _settle<T>(
  ProviderContainer container,
  AsyncValue<T> Function() read,
  bool Function(T value) ready,
) async {
  final sw = Stopwatch()..start();
  while (true) {
    final value = read().value;
    if (value != null && ready(value)) return value;
    if (sw.elapsed > const Duration(seconds: 5)) {
      fail('provider did not refresh: last=${read()}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('写观看历史/收藏/追番后首页与「我的」provider 自动刷新（OPT-13）', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        installedPluginPackagesProvider.overrideWithValue({_pkg}),
      ],
    );
    addTearDown(container.dispose);

    // 常驻监听（模拟首页/「我的」页已挂载并缓存）。
    container.listen(recentWatchProvider, (_, _) {});
    container.listen(followsProvider, (_, _) {});
    container.listen(followsListProvider, (_, _) {});
    container.listen(favoritesListProvider, (_, _) {});
    container.listen(historyCacheSizeProvider, (_, _) {});
    await container.read(recentWatchProvider.future);
    await container.read(followsProvider.future);
    await container.read(followsListProvider.future);
    await container.read(favoritesListProvider.future);
    final initialBytes = await container.read(historyCacheSizeProvider.future);
    expect(initialBytes, 0);

    final history = WatchHistoryRepository(db);
    final favorites = FavoritesRepository(db);
    final follows = FollowsRepository(db);

    // 1) 播放器 5s 落库写历史（数据层直接写，不经过页面 invalidate）。
    await history.saveProgress(
      sourcePackage: _pkg,
      bangumiUrl: 'bg-1',
      title: '番一',
      episodeUrl: 'ep-1',
      positionMs: 30000,
      durationMs: 60000,
    );
    final recent = await _settle<List<WatchHistory>>(
      container,
      () => container.read(recentWatchProvider),
      (rows) => rows.isNotEmpty,
    );
    expect(recent.first.positionMs, 30000);
    final bytesAfter = await _settle<int>(
      container,
      () => container.read(historyCacheSizeProvider),
      (v) => v > 0,
    );
    expect(bytesAfter, greaterThan(0));

    // 2) 收藏 toggle（BangumiActions 只 invalidate 单条；列表靠表更新刷新）。
    await favorites.toggle(
      sourcePackage: _pkg,
      bangumiUrl: 'bg-fav',
      title: '收藏番',
    );
    final favs = await _settle<List<Favorite>>(
      container,
      () => container.read(favoritesListProvider),
      (rows) => rows.isNotEmpty,
    );
    expect(favs.single.title, '收藏番');
    // 取消收藏同样触发刷新。
    await favorites.toggle(
      sourcePackage: _pkg,
      bangumiUrl: 'bg-fav',
      title: '收藏番',
    );
    await _settle<List<Favorite>>(
      container,
      () => container.read(favoritesListProvider),
      (rows) => rows.isEmpty,
    );

    // 3) 追番进度：首页追更条与「我的」追番列表都即时更新。
    await follows.insertFollow(
      sourcePackage: _pkg,
      bangumiUrl: 'bg-follow',
      title: '追番',
      totalEpisode: 12,
    );
    final homeFollows = await _settle<List<Follow>>(
      container,
      () => container.read(followsProvider),
      (rows) => rows.isNotEmpty,
    );
    expect(homeFollows.single.title, '追番');
    final meFollows = await _settle<List<Follow>>(
      container,
      () => container.read(followsListProvider),
      (rows) => rows.isNotEmpty,
    );
    expect(meFollows.single.title, '追番');

    // 只改进度（单条 UPDATE）也刷新。
    await follows.setProgress(
      sourcePackage: _pkg,
      bangumiUrl: 'bg-follow',
      currentEpisode: 5,
      totalEpisode: 12,
    );
    final updatedHome = await _settle<List<Follow>>(
      container,
      () => container.read(followsProvider),
      (rows) => rows.isNotEmpty && rows.first.currentEpisode == 5,
    );
    expect(updatedHome.single.currentEpisode, 5);
    final updatedMe = await _settle<List<Follow>>(
      container,
      () => container.read(followsListProvider),
      (rows) => rows.isNotEmpty && rows.first.currentEpisode == 5,
    );
    expect(updatedMe.single.currentEpisode, 5);

    // 取消追番：两个列表都移除该条目。
    await follows.remove(_pkg, 'bg-follow');
    await _settle<List<Follow>>(
      container,
      () => container.read(followsProvider),
      (rows) => rows.isEmpty,
    );
    await _settle<List<Follow>>(
      container,
      () => container.read(followsListProvider),
      (rows) => rows.isEmpty,
    );
  });

  test('pluginLatest：各源独立加载、单源失败不污染其它源、卸载源返回空', () async {
    final a = await _entry('pkg.a');
    final b = await _entry('pkg.b');
    final slow = await _entry('pkg.slow');
    final bad = await _entry('pkg.bad');
    final cGate = Completer<void>();
    final manager = _FakeManager(
      entries: [a, b, slow, bad],
      latest: (pkg) async {
        switch (pkg) {
          case 'pkg.a':
            return [
              BangumiItem.fromJson({'title': 'A1', 'url': 'a1'})!,
            ];
          case 'pkg.b':
            return [
              BangumiItem.fromJson({'title': 'B1', 'url': 'b1'})!,
            ];
          case 'pkg.slow':
            await cGate.future;
            return [
              BangumiItem.fromJson({'title': 'S1', 'url': 's1'})!,
            ];
          default:
            throw StateError('source down');
        }
      },
    );
    final container = ProviderContainer(
      overrides: [pluginManagerProvider.overrideWith(() => manager)],
    );
    addTearDown(container.dispose);

    // 慢源未完成时，快源各自先出结果（互不阻塞）。
    final slowFuture = container.read(pluginLatestProvider('pkg.slow').future);
    final fastA = await container.read(pluginLatestProvider('pkg.a').future);
    expect(fastA.single.title, 'A1');
    final fastB = await container.read(pluginLatestProvider('pkg.b').future);
    expect(fastB.single.title, 'B1');
    // 慢源此刻仍在等，取消闸门后独立出结果。
    cGate.complete();
    expect((await slowFuture).single.title, 'S1');

    // 单源失败只影响自身（其它源缓存不受牵连）。
    await expectLater(
      container.read(pluginLatestProvider('pkg.bad').future),
      throwsA(isA<StateError>()),
    );
    expect(container.read(pluginLatestProvider('pkg.a')).value, hasLength(1));
    expect(container.read(pluginLatestProvider('pkg.b')).value, hasLength(1));

    // 未安装/已卸载的源：直接返回空表，不调插件。
    expect(
      await container.read(pluginLatestProvider('pkg.missing').future),
      isEmpty,
    );
  });
}
