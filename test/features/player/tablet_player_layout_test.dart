import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/pages/player_page.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/player_body_skeleton.dart';
import 'package:grain_video/features/player/widgets/player_immersive_controls.dart';
import 'package:grain_video/features/player/widgets/player_portrait_body.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';
import 'package:grain_video/features/player/widgets/tablet_split_body.dart';

class _FakePlatformPlayer extends PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    state = state.copyWith(playing: play);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> stop() async {
    state = state.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
  }

  @override
  Future<void> setRate(double rate) async {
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
  }) async => null;

  Future<void> setProperty(String key, String value) async {}

  Future<String> getProperty(String key) async => '';
}

class _FakeVideoController implements VideoController {
  _FakeVideoController(this.player);

  @override
  final Player player;
  @override
  final platform = Completer<PlatformVideoController>();
  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);
  @override
  final id = ValueNotifier<int?>(null);
  @override
  final rect = ValueNotifier<Rect?>(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakePlayerController extends PlayerController {
  _FakePlayerController({this.initialLoading = false});

  final bool initialLoading;
  final switchedUrls = <String>[];
  var nextCalls = 0;

  @override
  PlayerViewState build() => PlayerViewState(
    args: const PlayerArgs(
      src: 'pkg.test',
      bangumi: 'bg-1',
      ep: 'ep-3',
      title: '测试番',
    ),
    loading: initialLoading,
    episodes: [
      if (!initialLoading)
        for (var i = 1; i <= 24; i++) Episode(title: '第 $i 集', url: 'ep-$i'),
    ],
    currentEpIndex: initialLoading ? -1 : 2,
    description: '示例简介内容',
    videoWidth: 1920,
    videoHeight: 1080,
  );

  @override
  Future<void> load(PlayerArgs args) async {}

  @override
  Future<void> switchEpisode(
    String episodeUrl, {
    int? lineIndex,
    int? resumeMs,
  }) async {
    switchedUrls.add(episodeUrl);
    final index = state.episodes.indexWhere((e) => e.url == episodeUrl);
    if (index >= 0) state = state.copyWith(currentEpIndex: index);
  }

  @override
  Future<void> nextEpisode() async {
    nextCalls++;
  }

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
  }

  @override
  void toggle() {}

  @override
  void pauseOnExit() {}

  @override
  void detachPage() {}

  @override
  Future<void> saveProgress({bool onlyWhilePlaying = false}) async {}
}

Widget _wrap(ProviderContainer container) {
  final delegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: const Locale('zh'),
      home: const PlayerPage(
        args: PlayerArgs(src: 'pkg.test', bangumi: 'bg-1', title: '测试番'),
      ),
      localizationsDelegates: [
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
    ),
  );
}

Future<_FakePlayerController> _pumpAt(
  WidgetTester tester,
  Size size, {
  bool initialLoading = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final fake = _FakePlatformPlayer();
  final player = Player(platformPlayer: fake);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final fakeController = _FakePlayerController(initialLoading: initialLoading);
  final fakeVideoController = _FakeVideoController(player);
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      playerProvider.overrideWithValue(player),
      videoControllerProvider.overrideWithValue(fakeVideoController),
      playerTuningProvider.overrideWithValue(Future<void>.value()),
      playerControllerProvider.overrideWith(() => fakeController),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await db.close();
    await player.dispose();
  });

  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );

  await tester.pumpWidget(_wrap(container));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  return fakeController;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'gesture_hint_shown': true});
    AppSettings.gestureHintShown = true;
  });

  tearDown(() {
    AppSettings.gestureHintShown = false;
  });

  testWidgets('平板横屏默认分栏页，点全屏进普通整窗全屏，返回回分栏', (tester) async {
    const statusBar = FakeViewPadding(top: 28);
    tester.view.padding = statusBar;
    tester.view.viewPadding = statusBar;
    addTearDown(tester.view.reset);
    await _pumpAt(tester, const Size(1194, 834));
    expect(find.byType(TabletSplitBody), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(PlayerPortraitBody)).dy,
      greaterThanOrEqualTo(28),
      reason: '右栏白卡需避开状态栏高度，首次进入标题不被遮挡',
    );
    expect(
      find.byType(PlayerPortraitBody),
      findsOneWidget,
      reason: '分栏右栏直接复用竖屏详情正文',
    );
    expect(
      find.byType(PlayerVideoArea),
      findsOneWidget,
      reason: '分栏左侧直接复用竖屏视频区',
    );
    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isFalse,
    );
    expect(find.byIcon(Icons.stay_current_landscape), findsOneWidget);
    expect(
      find.byIcon(Icons.stay_current_portrait),
      findsNothing,
      reason: '横屏分栏下不显示竖屏铺满全屏入口',
    );
    expect(find.text('追番'), findsNothing, reason: '旧稿追番残留不得恢复');

    await tester.tap(find.byIcon(Icons.stay_current_landscape));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TabletSplitBody), findsOneWidget);
    expect(find.byType(PlayerPortraitBody), findsNothing);
    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isTrue,
      reason: '点全屏进与其他端一致的整窗沉浸播放器，而非侧栏页',
    );
    expect(find.byType(ImmersiveControls), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TabletSplitBody), findsOneWidget);
    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isFalse,
    );
  });

  testWidgets('平板横屏全屏锁定横屏正反方向，转向不回落解锁，退出交还系统', (tester) async {
    await _pumpAt(tester, const Size(1194, 834));
    final orientationCalls = <List<String>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientationCalls.add(List<String>.from(call.arguments as List));
        }
        return null;
      },
    );

    await tester.tap(find.byIcon(Icons.stay_current_landscape));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 800));
    const landscapeLock = [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ];
    expect(orientationCalls, isNotEmpty);
    expect(orientationCalls.last, landscapeLock);
    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isTrue,
    );

    // 模拟物理横竖转向带来的窗口尺寸变化：全屏期间不得回退到方向解锁或竖屏锁。
    tester.view.physicalSize = const Size(834, 1194);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      orientationCalls.where(
        (c) => c.isEmpty || c.contains('DeviceOrientation.portraitUp'),
      ),
      isEmpty,
    );
    expect(orientationCalls.every((c) => listEquals(c, landscapeLock)), isTrue);
    expect(tester.takeException(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(orientationCalls.last, isEmpty);
  });

  test('Android 16 大屏声明方向锁兼容属性，避免全屏方向请求被系统忽略', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(
      manifest,
      contains('android.window.PROPERTY_COMPAT_ALLOW_RESTRICTED_RESIZABILITY'),
    );
  });

  testWidgets('平板分栏右栏左上角收起按钮功能与全屏一致', (tester) async {
    await _pumpAt(tester, const Size(1194, 834));
    final collapseBtn = find.byKey(const Key('tablet-collapse-panel'));
    expect(collapseBtn, findsOneWidget);
    expect(
      find.descendant(of: collapseBtn, matching: find.byIcon(Icons.last_page)),
      findsOneWidget,
    );
    final bodyLeft = tester.getTopLeft(find.byType(PlayerPortraitBody)).dx;
    expect(tester.getTopLeft(collapseBtn).dx - bodyLeft, closeTo(16, 0.5));

    final orientationCalls = <List<String>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientationCalls.add(List<String>.from(call.arguments as List));
        }
        return null;
      },
    );

    await tester.tap(collapseBtn);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 800));

    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isTrue,
      reason: '点收起应进入与全屏相同的整窗沉浸播放',
    );
    expect(orientationCalls.last, [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    expect(find.byType(PlayerPortraitBody), findsNothing, reason: '右栏已收起隐藏');

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<PlayerVideoArea>(find.byType(PlayerVideoArea)).immersive,
      isFalse,
    );
    expect(orientationCalls.last, isEmpty);
  });

  testWidgets('竖屏播放页不显示右栏收起按钮，标题不右移', (tester) async {
    await _pumpAt(tester, const Size(834, 1194));
    expect(find.byKey(const Key('tablet-collapse-panel')), findsNothing);
    expect(find.byIcon(Icons.last_page), findsNothing);
  });

  testWidgets('平板横屏首次加载显示分栏骨架，不出现整块深底空屏', (tester) async {
    const statusBar = FakeViewPadding(top: 28);
    tester.view.padding = statusBar;
    tester.view.viewPadding = statusBar;
    addTearDown(tester.view.reset);
    await _pumpAt(tester, const Size(1194, 834), initialLoading: true);
    final skeleton = find.byType(PlayerBodySkeleton);
    expect(skeleton, findsOneWidget);
    expect(tester.getTopLeft(skeleton).dy, greaterThanOrEqualTo(28));
    expect(tester.getSize(skeleton).height, greaterThan(0));
    expect(
      tester.getTopLeft(skeleton).dx + tester.getSize(skeleton).width,
      closeTo(1194, 1),
    );
  });

  testWidgets('分栏右侧竖屏详情宫格点集回调到控制器', (tester) async {
    final fakeController = await _pumpAt(tester, const Size(1194, 834));
    await tester.tap(find.text('第 4 集'));
    await tester.pump();
    expect(fakeController.switchedUrls, contains('ep-4'));
  });

  testWidgets('平板竖屏仍走竖屏详情正文，不渲染横屏分栏', (tester) async {
    await _pumpAt(tester, const Size(834, 1194));
    expect(find.byType(TabletSplitBody), findsNothing);
    expect(find.byType(PlayerPortraitBody), findsOneWidget);
  });

  testWidgets('手机横屏保持原整窗视频分支，不进入平板分栏', (tester) async {
    await _pumpAt(tester, const Size(844, 390));
    expect(find.byType(TabletSplitBody), findsNothing);
    expect(find.byType(PlayerVideoArea), findsOneWidget);
  });

  testWidgets('平板分栏单击画面可显隐控制层，底部控制避让系统导航栏', (tester) async {
    const insets = FakeViewPadding(top: 28, bottom: 48);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    await _pumpAt(tester, const Size(1194, 834));

    expect(
      tester
          .widget<PlayerVideoArea>(find.byType(PlayerVideoArea))
          .bottomPadding,
      48,
    );
    expect(find.byIcon(Icons.stay_current_landscape), findsOneWidget);

    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<PlayerVideoArea>(find.byType(PlayerVideoArea))
          .controlsVisible,
      isFalse,
    );
    expect(find.byIcon(Icons.stay_current_landscape), findsNothing);

    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<PlayerVideoArea>(find.byType(PlayerVideoArea))
          .controlsVisible,
      isTrue,
    );
    expect(find.byIcon(Icons.stay_current_landscape), findsOneWidget);
  });

  testWidgets('平板进出全屏 Video 子树与右侧正文 State 全程常驻不销毁', (tester) async {
    await _pumpAt(tester, const Size(1194, 834));
    final bodyState = tester.state(find.byType(PlayerPortraitBody));
    final videoElement = tester.element(find.byType(Video));

    await tester.tap(find.byIcon(Icons.stay_current_landscape));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Video, skipOffstage: false), findsOneWidget);
    expect(tester.element(find.byType(Video)), same(videoElement));

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Video, skipOffstage: false), findsOneWidget);
    expect(tester.element(find.byType(Video)), same(videoElement));
    expect(tester.state(find.byType(PlayerPortraitBody)), same(bodyState));
  });

  testWidgets('平板系统拒绝横屏时 700ms 后启用虚拟旋转兜底全屏', (tester) async {
    await _pumpAt(tester, const Size(834, 1194));
    expect(find.byIcon(Icons.stay_current_landscape), findsOneWidget);

    await tester.tap(find.byIcon(Icons.stay_current_landscape));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(ImmersiveControls), findsOneWidget);
    expect(
      MediaQuery.of(tester.element(find.byType(PlayerVideoArea))).size.height,
      greaterThan(
        MediaQuery.of(tester.element(find.byType(PlayerVideoArea))).size.width,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
