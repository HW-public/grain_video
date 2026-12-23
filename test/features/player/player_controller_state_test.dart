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
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';

/// PlayerController 运行时状态机回归（测试缺口 1）：
/// 起播 30s 看门狗/自动重试、停滞 12s/30s 升级、换集代际防串台、
/// saveProgress 门控与播完后 seek（OPT-09/29）、退页/切后台后不重试（OPT-03）。
const _src = 'pkg.test';
const _bangumi = 'bg-1';

PlayerArgs _args([String ep = 'ep-1']) =>
    PlayerArgs(src: _src, bangumi: _bangumi, ep: ep, title: '测试');

StreamInfo _stream(String ep) =>
    StreamInfo(url: 'http://127.0.0.1:9/$ep.mp4', resolve: StreamResolve.none);

/// 假平台播放器：记录 open/seek/play 等调用，并可手动推送媒体事件。
/// media_kit 的 Player 全部委派给它，避免初始化原生 mpv。
class _FakePlatformPlayer extends PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  final opened = <({String uri, bool play})>[];
  final seeks = <Duration>[];
  final rates = <double>[];
  final calls = <String>[];
  final properties = <String, String>{};

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    calls.add('open');
    opened.add((uri: playable is Media ? playable.uri : '', play: play));
    state = state.copyWith(playing: play);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = state.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration duration) async {
    calls.add('seek');
    seeks.add(duration);
    state = state.copyWith(position: duration);
  }

  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
    state = state.copyWith(rate: rate);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async {}

  @override
  Future<Uint8List?> screenshot({
    String? format = 'image/jpeg',
    bool includeLibassSubtitles = false,
  }) async {
    calls.add('screenshot');
    return null;
  }

  // PlayerNetworkOps / tuneBuffering 以 dynamic 调原生属性接口。
  Future<void> setProperty(String key, String value) async {
    properties[key] = value;
  }

  Future<String> getProperty(String key) async => properties[key] ?? '';

  void setPlaying(bool value) => state = state.copyWith(playing: value);

  void emitDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
  }

  void emitPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  void emitCompleted() {
    state = state.copyWith(completed: true);
    completedController.add(true);
  }
}

class _FakePluginManager extends PluginManager {
  _FakePluginManager(this.entries, {required this.detail, required this.watch});

  final List<PluginEntry> entries;
  final BangumiDetail detail;
  final Future<StreamInfo?> Function(String url) watch;

  @override
  List<PluginEntry> build() => entries;

  @override
  Future<BangumiDetail?> callDetail(
    PluginEntry entry,
    String url, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async => detail;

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
  });

  final _FakePlatformPlayer fake;
  final Player player;
  final ProviderContainer container;
  final AppDatabase db;

  PlayerController get controller =>
      container.read(playerControllerProvider.notifier);
  PlayerViewState get state => container.read(playerControllerProvider);
  WatchHistoryRepository get history => WatchHistoryRepository(db);
}

Future<_Harness> _pumpHarness(
  WidgetTester tester, {
  required Future<StreamInfo?> Function(String url) watch,
}) async {
  final created = (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('grain_player_ctrl_');
    final file = File('${dir.path}/plugin.json');
    await file.writeAsString(
      jsonEncode({
        'schema': 1,
        'id': _src,
        'name': '演示源',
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
    detail: const BangumiDetail(
      title: '测试',
      cover: '',
      description: '',
      episodes: [Episode(title: '第1集', url: 'ep-1')],
    ),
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
  // LIFO：container 先释放（取消页面级定时器），再释放播放器/数据库/临时目录。
  addTearDown(() => created.dir.deleteSync(recursive: true));
  addTearDown(db.close);
  addTearDown(player.dispose);
  addTearDown(container.dispose);
  return _Harness(fake: fake, player: player, container: container, db: db);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugNow = null;
  });

  tearDown(() {
    debugNow = null;
  });

  testWidgets('起播 30s 超时自动重试两次，预算用尽给出可重试错误', (tester) async {
    final h = await _pumpHarness(tester, watch: (url) async => _stream('ep-1'));
    await h.controller.load(_args());
    expect(h.state.loading, isFalse);
    expect(h.state.started, isFalse);
    expect(h.fake.opened, hasLength(1));
    expect(h.fake.opened.single.play, isTrue);
    expect(h.fake.opened.single.uri, contains('ep-1.mp4'));

    // 第一次 30s 超时：自动重开（retrying），不出错误。
    await tester.pump(const Duration(seconds: 30));
    expect(h.fake.opened, hasLength(2));
    expect(h.state.retrying, isTrue);
    expect(h.state.hasError, isFalse);

    // 第二次 30s：再次自动重开。
    await tester.pump(const Duration(seconds: 30));
    expect(h.fake.opened, hasLength(3));
    expect(h.state.retrying, isTrue);
    expect(h.state.hasError, isFalse);

    // 第三次 30s：预算用尽 → 可重试错误（不再 open）。
    await tester.pump(const Duration(seconds: 30));
    expect(h.fake.opened, hasLength(3));
    expect(h.state.retrying, isFalse);
    expect(h.state.error, isA<SourceException>());
    expect('${h.state.error}', contains('起播超时'));
  });

  testWidgets('起播超时自动重开成功：首帧到达后 started 且清掉 retrying', (tester) async {
    final h = await _pumpHarness(tester, watch: (url) async => _stream('ep-1'));
    await h.controller.load(_args());
    await tester.pump(const Duration(seconds: 30));
    expect(h.fake.opened, hasLength(2));
    expect(h.state.retrying, isTrue);

    h.fake.emitDuration(const Duration(minutes: 5));
    h.fake.emitPosition(const Duration(seconds: 1));
    await tester.pump();
    expect(h.state.started, isTrue);
    expect(h.state.retrying, isFalse);
    expect(h.state.hasError, isFalse);
    // 排掉重开后的 seek 冻结帧兜底（3s）与停滞看门狗。
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('停滞看门狗：12s 无进度提示 stalled、30s 升级为可重试错误', (tester) async {
    var offset = Duration.zero;
    final base = DateTime.now();
    debugNow = () => base.add(offset);
    final h = await _pumpHarness(tester, watch: (url) async => _stream('ep-1'));
    await h.controller.load(_args());
    h.fake.emitDuration(const Duration(minutes: 10));
    h.fake.emitPosition(const Duration(seconds: 1));
    await tester.pump();
    expect(h.state.started, isTrue);

    offset = const Duration(seconds: 13);
    await tester.pump(const Duration(seconds: 3));
    expect(h.state.stalled, isTrue);
    expect(h.state.hasError, isFalse);

    offset = const Duration(seconds: 31);
    await tester.pump(const Duration(seconds: 3));
    expect(h.state.error, isA<SourceException>());
    expect('${h.state.error}', contains('网络连接超时'));
    expect(h.state.stalled, isFalse);
  });

  testWidgets('换集代际：旧流迟到的进度/播完事件被丢弃，不污染新集', (tester) async {
    final pending = Completer<StreamInfo?>();
    final h = await _pumpHarness(
      tester,
      watch: (url) =>
          url == 'ep-2' ? pending.future : Future.value(_stream(url)),
    );
    await h.controller.load(_args());
    h.fake.emitDuration(const Duration(minutes: 10));
    h.fake.emitPosition(const Duration(seconds: 1));
    await tester.pump();
    expect(h.state.started, isTrue);

    final switching = h.controller.switchEpisode('ep-2');
    await tester.pump();
    expect(h.state.loading, isTrue);
    expect(h.state.args.ep, 'ep-2');

    // 旧媒体（ep-1）解析期间迟到的进度与 EOF：必须被代际守卫丢弃。
    h.fake.emitPosition(const Duration(seconds: 50));
    h.fake.emitCompleted();
    await tester.pump();
    expect(h.state.started, isFalse);
    expect(h.state.ended, isFalse);
    expect(h.state.hasError, isFalse);

    pending.complete(_stream('ep-2'));
    await switching;
    await tester.pump();
    expect(h.state.loading, isFalse);
    expect(h.fake.opened, hasLength(2));
    expect(h.fake.opened.last.uri, contains('ep-2.mp4'));
    expect(h.fake.opened.last.play, isTrue);

    h.fake.emitDuration(const Duration(minutes: 5));
    h.fake.emitPosition(const Duration(seconds: 2));
    await tester.pump();
    expect(h.state.started, isTrue);
    expect(h.state.ended, isFalse);

    await h.controller.saveProgress();
    final rows = await h.history.forBangumi(_src, _bangumi);
    final ep2 = rows.firstWhere((r) => r.episodeUrl == 'ep-2');
    expect(ep2.positionMs, 2000, reason: '旧集 50s 的迟到进度不能落到新集');
    final ep1 = rows.where((r) => r.episodeUrl == 'ep-1').toList();
    expect(ep1.single.positionMs, 1000, reason: '换集前落库上一集真实进度');
  });

  testWidgets('saveProgress 门控与播完后 seek 清 ended（OPT-09/29）', (tester) async {
    final h = await _pumpHarness(tester, watch: (url) async => _stream('ep-1'));
    await h.controller.load(_args());
    h.fake.emitDuration(const Duration(minutes: 10));
    h.fake.emitPosition(const Duration(seconds: 1));
    await tester.pump();
    expect(h.state.started, isTrue);

    // 暂停挂页：周期落库（onlyWhilePlaying）跳过。
    h.fake.setPlaying(false);
    h.fake.emitPosition(const Duration(seconds: 2));
    await tester.pump();
    await h.controller.saveProgress(onlyWhilePlaying: true);
    expect(await h.history.forBangumi(_src, _bangumi), isEmpty);

    // 播放中：周期落库正常写入。
    h.fake.setPlaying(true);
    await h.controller.saveProgress(onlyWhilePlaying: true);
    var rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 2000);

    // 暂停后位置前进：周期落库仍跳过（库内保持上次值）。
    h.fake.setPlaying(false);
    h.fake.emitPosition(const Duration(seconds: 4));
    await tester.pump();
    await h.controller.saveProgress(onlyWhilePlaying: true);
    rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 2000);

    // 显式落库（暂停/退出）不受 playing 限制。
    await h.controller.saveProgress();
    rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 4000);

    // 播完：记录最终进度并进入 ended。
    h.fake.emitCompleted();
    await tester.pump();
    expect(h.state.ended, isTrue);
    rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 4000);

    // 播完后落库永久跳过（即使位置又前进）。
    h.fake.emitPosition(const Duration(seconds: 8));
    await tester.pump();
    await h.controller.saveProgress();
    rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 4000);

    // 播完后拖进度：清 ended、按目标 seek 并续播。
    await h.controller.seekTo(const Duration(seconds: 3));
    expect(h.state.ended, isFalse);
    expect(h.fake.seeks.last, const Duration(seconds: 3));
    expect(h.fake.calls, contains('play'));
    await h.controller.saveProgress();
    rows = await h.history.forBangumi(_src, _bangumi);
    expect(rows.single.positionMs, 3000);
  });

  testWidgets('退页/切后台后 30s 不再自动重试且卸载媒体（OPT-03）', (tester) async {
    final h = await _pumpHarness(tester, watch: (url) async => _stream('ep-1'));
    await h.controller.load(_args());
    expect(h.fake.opened, hasLength(1));

    // 切后台：30s 看门狗不得拉起播放。
    h.controller.pauseOnExit();
    await tester.pump();
    await tester.pump(const Duration(seconds: 35));
    expect(h.fake.opened, hasLength(1));
    expect(h.state.retrying, isFalse);
    expect(h.state.hasError, isFalse);

    // 退页：取消全部页面级定时器并 stop 卸载媒体。
    h.controller.detachPage();
    await tester.pump();
    await tester.pump(const Duration(seconds: 35));
    expect(h.fake.opened, hasLength(1));
    expect(h.fake.calls, contains('stop'));
  });

  testWidgets('退页时在途 load 作废：迟到的取流结果不 open（R2-01）', (tester) async {
    final pending = Completer<StreamInfo?>();
    final h = await _pumpHarness(tester, watch: (url) => pending.future);
    final loading = h.controller.load(_args());
    await tester.pump();
    expect(h.state.loading, isTrue);
    expect(h.fake.opened, isEmpty);

    // 解析期间退页，随后插件结果才回来。
    h.controller.detachPage();
    pending.complete(_stream('ep-1'));
    await loading;
    await tester.pump();
    expect(h.fake.opened, isEmpty, reason: '退页后迟到的 load 不得再 open 出声');
  });
}
