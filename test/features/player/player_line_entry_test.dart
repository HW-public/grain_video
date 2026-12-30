import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/player_portrait_body.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeController extends PlayerController {
  _FakeController(this.initial);

  final PlayerViewState initial;
  final selectedLines = <int>[];

  @override
  PlayerViewState build() => initial;

  @override
  Future<void> load(PlayerArgs args) async {}

  @override
  Future<void> selectLine(int lineIndex) async {
    selectedLines.add(lineIndex);
  }

  @override
  Future<void> switchEpisode(
    String episodeUrl, {
    int? lineIndex,
    int? resumeMs,
  }) async {}
}

const _lines = [
  PlayLine(
    name: '秒播',
    episodes: [
      Episode(title: '第1集', url: 'a-1'),
      Episode(title: '第2集', url: 'a-2'),
    ],
  ),
  PlayLine(
    name: '4K',
    episodes: [
      Episode(title: '第1集', url: 'b-1'),
      Episode(title: '第2集', url: 'b-2'),
    ],
  ),
];

const _base = PlayerViewState(
  args: PlayerArgs(src: 'pkg.sakura', bangumi: 'bg-1', title: '葬送的芙莉莲'),
  episodes: [
    Episode(title: '第1集', url: 'a-1'),
    Episode(title: '第2集', url: 'a-2'),
  ],
  currentEpIndex: 1,
  playLines: _lines,
  currentLineIndex: 0,
  sourceName: '樱花源',
);

class _FakePlatformPlayer extends PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  @override
  Future<void> open(Playable playable, {bool play = true}) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration duration) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setVolume(double volume) async {}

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

Widget _wrap(Widget child, List<Override> overrides) {
  final delegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: [
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh')],
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'preload_next': true});
    AppSettings.preloadNext = true;
  });

  testWidgets('竖屏副标题用源名，右侧显示线路胶囊，点击打开切换线路弹层', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _FakeController controller;
    await tester.pumpWidget(
      _wrap(const PlayerPortraitBody(), [
        playerControllerProvider.overrideWith(() {
          controller = _FakeController(_base);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('第 2 集 · 樱花源'), findsOneWidget);
    expect(find.text('线路：秒播'), findsOneWidget);
    // 胶囊右缘贴内容边距，且不与标题同行。
    final chip = tester.getRect(find.text('线路：秒播'));
    expect(chip.right, lessThanOrEqualTo(390 - 16 + 0.01));

    await tester.tap(find.text('线路：秒播'));
    await tester.pumpAndSettle();
    expect(find.text('切换线路'), findsOneWidget);
    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();
    expect(controller.selectedLines, [1]);
  });

  testWidgets('分栏右栏入口同样显示浅绿胶囊', (tester) async {
    tester.view.physicalSize = const Size(420, 834);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrap(PlayerPortraitBody(onCollapsePanel: () {}), [
        playerControllerProvider.overrideWith(() => _FakeController(_base)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('线路：秒播'), findsOneWidget);
    expect(find.text('第 2 集 · 樱花源'), findsOneWidget);
    final tag = find.ancestor(
      of: find.text('线路：秒播'),
      matching: find.byType(Container),
    );
    final decoration = tester
        .widgetList<Container>(tag)
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.color == AppTokens.licenseMintTile);
    expect(decoration.borderRadius, BorderRadius.circular(13));
  });

  testWidgets('单线路不显示线路入口', (tester) async {
    await tester.pumpWidget(
      _wrap(const PlayerPortraitBody(), [
        playerControllerProvider.overrideWith(
          () => _FakeController(
            const PlayerViewState(
              args: PlayerArgs(
                src: 'pkg.sakura',
                bangumi: 'bg-1',
                title: '葬送的芙莉莲',
              ),
              episodes: [Episode(title: '第1集', url: 'a-1')],
              currentEpIndex: 0,
              playLines: [
                PlayLine(
                  name: '默认',
                  episodes: [Episode(title: '第1集', url: 'a-1')],
                ),
              ],
              currentLineIndex: 0,
              sourceName: '樱花源',
            ),
          ),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('线路：'), findsNothing);
  });

  testWidgets('播放失败内联提示：多线路显示「换个线路」并打开线路弹层', (tester) async {
    late _FakeController controller;
    final player = Player(platformPlayer: _FakePlatformPlayer());
    addTearDown(player.dispose);
    await tester.pumpWidget(
      _wrap(
        const SizedBox(height: 219, child: PlayerVideoArea(title: '葬送的芙莉莲')),
        [
          playerControllerProvider.overrideWith(() {
            controller = _FakeController(
              _base.copyWith(error: const SourceException('该源暂时不可用')),
            );
            return controller;
          }),
          playerProvider.overrideWithValue(player),
          videoControllerProvider.overrideWithValue(
            _FakeVideoController(player),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('换个线路'), findsOneWidget);

    // 播放手势层（外层 GestureDetector）在竞技场里会抢走点击，直接触发按钮回调。
    tester
        .widget<TextButton>(
          find.ancestor(
            of: find.text('换个线路'),
            matching: find.byType(TextButton),
          ),
        )
        .onPressed!
        .call();
    await tester.pumpAndSettle();
    expect(find.text('切换线路'), findsOneWidget);
    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();
    expect(controller.selectedLines, [1]);
  });

  testWidgets('播放失败内联提示：单线路不显示「换个线路」', (tester) async {
    final player = Player(platformPlayer: _FakePlatformPlayer());
    addTearDown(player.dispose);
    await tester.pumpWidget(
      _wrap(const SizedBox(height: 219, child: PlayerVideoArea(title: '测试')), [
        playerControllerProvider.overrideWith(
          () => _FakeController(
            const PlayerViewState(
              args: PlayerArgs(src: 'pkg.sakura', bangumi: 'bg-1', title: '测试'),
              episodes: [Episode(title: '第1集', url: 'a-1')],
              currentEpIndex: 0,
              error: SourceException('该源暂时不可用'),
            ),
          ),
        ),
        playerProvider.overrideWithValue(player),
        videoControllerProvider.overrideWithValue(_FakeVideoController(player)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('换个线路'), findsNothing);
  });
}
