import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';

const _src = 'pkg.lines';
const _bangumi = 'bg-lines';

PlayerArgs _args() =>
    PlayerArgs(src: _src, bangumi: _bangumi, ep: 'a-1', title: '测试');

StreamInfo _stream(String url) =>
    StreamInfo(url: 'http://127.0.0.1:9/$url.mp4', resolve: StreamResolve.none);

class _FakePlatformPlayer extends PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  final opened = <String>[];
  final seeks = <Duration>[];

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    opened.add(playable is Media ? playable.uri : '');
    state = state.copyWith(playing: play);
  }

  @override
  Future<void> play() async => state = state.copyWith(playing: true);

  @override
  Future<void> pause() async => state = state.copyWith(playing: false);

  @override
  Future<void> stop() async => state = state.copyWith(playing: false);

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    state = state.copyWith(position: duration);
  }

  void emitDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
  }

  void emitPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  @override
  Future<void> setRate(double rate) async => state = state.copyWith(rate: rate);

  @override
  Future<void> setVolume(double volume) async =>
      state = state.copyWith(volume: volume);

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async {}

  @override
  Future<Uint8List?> screenshot({
    String? format = 'image/jpeg',
    bool includeLibassSubtitles = false,
  }) async => null;

  Future<void> setProperty(String key, String value) async {}

  Future<String> getProperty(String key) async => '';
}

class _FakePluginManager extends PluginManager {
  _FakePluginManager(this.entries, {required this.detail, required this.watch});

  final List<PluginEntry> entries;
  final BangumiDetail detail;
  final Future<StreamInfo?> Function(String url) watch;
  bool Function()? failDetail;

  @override
  List<PluginEntry> build() => entries;

  @override
  Future<BangumiDetail?> callDetail(
    PluginEntry entry,
    String url, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    if (failDetail?.call() ?? false) {
      throw const SourceException('detail boom');
    }
    return detail;
  }

  @override
  Future<StreamInfo?> callWatch(
    PluginEntry entry,
    String url, {
    Duration timeout = PluginManager.defaultTimeout,
  }) => watch(url);
}

class _Harness {
  _Harness({
    required this.fake,
    required this.player,
    required this.container,
    required this.db,
    required this.manager,
  });

  final _FakePlatformPlayer fake;
  final Player player;
  final ProviderContainer container;
  final AppDatabase db;
  final _FakePluginManager manager;

  PlayerController get controller =>
      container.read(playerControllerProvider.notifier);
  PlayerViewState get state => container.read(playerControllerProvider);
}

Future<_Harness> _pumpHarness(
  WidgetTester tester, {
  required BangumiDetail detail,
  required Future<StreamInfo?> Function(String url) watch,
}) async {
  final created = (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('grain_player_lines_');
    final file = File('${dir.path}/plugin.json');
    await file.writeAsString(
      jsonEncode({
        'schema': 1,
        'id': _src,
        'name': '樱花源',
        'version': '1.0.0',
        'package': _src,
        'type': 'bangumi',
        'lang': 'zh',
        'base': 'https://example.com',
      }),
    );
    return (dir: dir, entry: await PluginEntry.load(file.path));
  }))!;
  final fake = _FakePlatformPlayer();
  final player = Player(platformPlayer: fake);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final manager = _FakePluginManager(
    [created.entry],
    detail: detail,
    watch: watch,
  );
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      pluginManagerProvider.overrideWith(() => manager),
      installedPluginPackagesProvider.overrideWithValue({_src}),
      playerProvider.overrideWithValue(player),
      playerTuningProvider.overrideWithValue(Future<void>.value()),
    ],
  );
  addTearDown(() => created.dir.deleteSync(recursive: true));
  addTearDown(db.close);
  addTearDown(player.dispose);
  addTearDown(container.dispose);
  return _Harness(
    fake: fake,
    player: player,
    container: container,
    db: db,
    manager: manager,
  );
}

const _detail = BangumiDetail(
  title: '测试',
  cover: '',
  description: '',
  episodes: [
    Episode(title: '第1集', url: 'a-1'),
    Episode(title: '第2集', url: 'a-2'),
    Episode(title: '第3集', url: 'a-3'),
  ],
  playLines: [
    PlayLine(
      name: '秒播',
      episodes: [
        Episode(title: '第1集', url: 'a-1'),
        Episode(title: '第2集', url: 'a-2'),
        Episode(title: '第3集', url: 'a-3'),
      ],
    ),
    PlayLine(
      name: '4K',
      episodes: [
        Episode(title: '第1集', url: 'b-1'),
        Episode(title: '第2集', url: 'b-2'),
      ],
    ),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('load 记住 playlines/源名/当前线路，selectLine 保持集数换线路', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    await h.controller.load(_args());
    expect(h.state.playLines, hasLength(2));
    expect(h.state.currentLineIndex, 0);
    expect(h.state.sourceName, '樱花源');

    await h.controller.switchEpisode('a-2');
    expect(h.state.currentEpIndex, 1);
    expect(h.state.currentLineIndex, 0);

    await h.controller.selectLine(1);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.args.ep, 'b-2');
    expect(h.state.episodes, h.state.playLines[1].episodes);
    expect(h.state.currentEpIndex, 1);
    expect(h.fake.opened.last, contains('b-2.mp4'));

    // 点当前线路：no-op。
    final openedBefore = h.fake.opened.length;
    await h.controller.selectLine(1);
    expect(h.fake.opened.length, openedBefore);
  });

  testWidgets('目标线路集数更少时落到末集，并同步 args.ep', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    await h.controller.load(_args());
    await h.controller.switchEpisode('a-3');
    expect(h.state.currentEpIndex, 2);

    await h.controller.selectLine(1);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.args.ep, 'b-2');
    expect(h.state.currentEpIndex, 1);
    expect(h.fake.opened.last, contains('b-2.mp4'));
  });

  testWidgets('目标线路取流失败：报错并停在该线路', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => url.startsWith('b-')
          ? throw const SourceException('boom')
          : _stream(url),
    );
    await h.controller.load(_args());
    await h.controller.selectLine(1);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.args.ep, 'b-1');
    expect(h.state.hasError, isTrue);
    expect(h.state.loading, isFalse);
  });

  testWidgets('换线后选集：新线路 URL 在 episodes 中定位正确', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    await h.controller.load(_args());
    await h.controller.switchEpisode('a-1');
    await h.controller.selectLine(1);
    await h.controller.switchEpisode('b-1');
    expect(h.state.currentEpIndex, 0);
    expect(h.state.currentLineIndex, 1);
  });

  testWidgets('无 playlines 的插件：currentLineIndex 为 -1，selectLine 无效果', (
    tester,
  ) async {
    final h = await _pumpHarness(
      tester,
      detail: const BangumiDetail(
        title: '测试',
        cover: '',
        description: '',
        episodes: [Episode(title: '第1集', url: 'ep-1')],
      ),
      watch: (url) async => _stream(url),
    );
    await h.controller.load(_args());
    expect(h.state.playLines, isEmpty);
    expect(h.state.currentLineIndex, -1);
    await h.controller.selectLine(0);
    expect(h.state.args.ep, 'a-1');
  });

  testWidgets('带非首线路 ep 直入：按所属线路设置 episodes 与 currentEpIndex', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    await h.controller.load(
      const PlayerArgs(src: _src, bangumi: _bangumi, ep: 'b-2', title: '测试'),
    );
    expect(h.state.hasError, isFalse);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.episodes, h.state.playLines[1].episodes);
    expect(h.state.currentEpIndex, 1);
    expect(h.state.args.ep, 'b-2');
  });

  testWidgets('带非首线路 ep 直入且首拉详情失败：retryLoadDetail 后线路与选集一致', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    h.manager.failDetail = () => true;
    await h.controller.load(
      const PlayerArgs(src: _src, bangumi: _bangumi, ep: 'b-2', title: '测试'),
    );
    expect(h.state.detailFailed, isTrue);
    expect(h.state.episodes, isEmpty);

    h.manager.failDetail = () => false;
    await h.controller.retryLoadDetail();
    expect(h.state.detailFailed, isFalse);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.episodes, h.state.playLines[1].episodes);
    expect(h.state.currentEpIndex, 1);
  });

  testWidgets('selectLine 等待期间用户另选集：旧切线回写不覆盖新选择', (tester) async {
    final b1 = Completer<StreamInfo?>();
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) => url == 'b-1' ? b1.future : Future.value(_stream(url)),
    );
    await h.controller.load(_args());

    final selecting = h.controller.selectLine(1);
    await tester.pump();
    expect(h.state.args.ep, 'b-1');

    // 用户在解析 b-1 期间点了当前线路的另一集 b-2，且先起播成功。
    await h.controller.switchEpisode('b-2');
    expect(h.state.args.ep, 'b-2');

    b1.complete(_stream('b-1'));
    await selecting;
    await tester.pump();

    expect(h.state.args.ep, 'b-2');
    expect(h.state.currentEpIndex, 1);
    expect(h.fake.opened.last, contains('b-2.mp4'));
  });

  testWidgets('selectLine 同集换源沿用当前播放位置续播', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => _stream(url),
    );
    await h.controller.load(_args());
    h.fake.emitDuration(const Duration(minutes: 10));
    h.fake.emitPosition(const Duration(seconds: 80));
    await tester.pump();
    expect(h.state.started, isTrue);

    await h.controller.selectLine(1);
    h.fake.seeks.clear();
    h.fake.emitDuration(const Duration(minutes: 10));
    h.fake.emitPosition(const Duration(seconds: 81));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(h.fake.seeks, contains(const Duration(seconds: 80)));
  });

  testWidgets('两线路存在相同集 URL：带不同 lineIndex 仍可切线，同线路仍去重', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: const BangumiDetail(
        title: '测试',
        cover: '',
        description: '',
        episodes: [
          Episode(title: '第1集', url: 'shared-1'),
          Episode(title: '第2集', url: 'a-2'),
        ],
        playLines: [
          PlayLine(
            name: '线路A',
            episodes: [
              Episode(title: '第1集', url: 'shared-1'),
              Episode(title: '第2集', url: 'a-2'),
            ],
          ),
          PlayLine(
            name: '线路B',
            episodes: [
              Episode(title: '第1集', url: 'shared-1'),
              Episode(title: '第2集', url: 'b-2'),
            ],
          ),
        ],
      ),
      watch: (url) async => _stream(url),
    );
    await h.controller.load(
      const PlayerArgs(
        src: _src,
        bangumi: _bangumi,
        ep: 'shared-1',
        title: '测试',
      ),
    );
    expect(h.state.currentLineIndex, 0);

    final openedBefore = h.fake.opened.length;
    await h.controller.switchEpisode('shared-1');
    expect(h.fake.opened.length, openedBefore, reason: '同线路重复点当前集仍是 no-op');

    await h.controller.switchEpisode('shared-1', lineIndex: 1);
    expect(h.state.currentLineIndex, 1);
    expect(h.state.currentEpIndex, 0);
    expect(h.fake.opened.length, openedBefore + 1, reason: '不同线路需重新起播');
  });

  testWidgets('带 ep 直入取流失败：补拉详情填充 playLines，错误面板可直接切线恢复', (tester) async {
    var failB1 = true;
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async {
        if (url == 'b-1' && failB1) {
          throw const SourceException('watch boom');
        }
        return _stream(url);
      },
    );
    await h.controller.load(
      const PlayerArgs(src: _src, bangumi: _bangumi, ep: 'b-1', title: '测试'),
    );
    expect(h.state.hasError, isTrue);
    expect(h.state.detailFailed, isFalse);
    expect(h.state.playLines, hasLength(2));
    expect(h.state.currentLineIndex, 1);
    expect(h.state.episodes, h.state.playLines[1].episodes);

    failB1 = false;
    await h.controller.selectLine(0);
    expect(h.state.hasError, isFalse);
    expect(h.state.currentLineIndex, 0);
    expect(h.state.args.ep, 'a-1');
  });

  testWidgets('带 ep 直入取流与详情都失败：标记 detailFailed 且保留错误', (tester) async {
    final h = await _pumpHarness(
      tester,
      detail: _detail,
      watch: (url) async => throw const SourceException('watch boom'),
    );
    h.manager.failDetail = () => true;
    await h.controller.load(
      const PlayerArgs(src: _src, bangumi: _bangumi, ep: 'b-1', title: '测试'),
    );
    expect(h.state.hasError, isTrue);
    expect(h.state.detailFailed, isTrue);
    expect(h.state.episodes, isEmpty);
  });
}
