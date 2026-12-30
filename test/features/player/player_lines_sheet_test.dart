import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeController extends PlayerController {
  _FakeController(this.initial);

  final PlayerViewState initial;
  final selectedLines = <int>[];
  final switchedUrls = <String>[];

  @override
  PlayerViewState build() => initial;

  @override
  Future<void> load(PlayerArgs args) async {}

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
  }

  @override
  Future<void> selectLine(int lineIndex) async {
    selectedLines.add(lineIndex);
    final line = state.playLines[lineIndex];
    state = state.copyWith(
      currentLineIndex: lineIndex,
      episodes: line.episodes,
      args: state.args.copyWith(ep: line.episodes.first.url),
    );
  }

  @override
  Future<void> switchEpisode(
    String episodeUrl, {
    int? lineIndex,
    int? resumeMs,
  }) async {
    switchedUrls.add(episodeUrl);
  }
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
    episodes: [Episode(title: '第1集', url: 'b-1')],
  ),
  PlayLine(
    name: '大陆专用',
    episodes: [Episode(title: '第1集', url: 'c-1')],
  ),
];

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

  testWidgets('线路弹层只含线路列表：展示源名+线路数，点选切线路并关闭', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _FakeController controller;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerLineSheet(context),
            child: const Text('open-line'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(() {
            controller = _FakeController(
              const PlayerViewState(
                args: PlayerArgs(src: '樱花源', bangumi: 'bg-1', title: '测试'),
                episodes: [
                  Episode(title: '第1集', url: 'a-1'),
                  Episode(title: '第2集', url: 'a-2'),
                ],
                currentEpIndex: 1,
                playLines: _lines,
                currentLineIndex: 0,
                sourceName: '樱花源',
              ),
            );
            return controller;
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open-line'));
    await tester.pumpAndSettle();

    expect(find.text('切换线路'), findsOneWidget);
    expect(find.text('樱花源 · 共 3 条线路'), findsOneWidget);
    expect(find.text('播放线路'), findsNothing);
    expect(find.text('倍速'), findsNothing);
    expect(find.text('秒播'), findsOneWidget);
    expect(find.text('4K'), findsOneWidget);
    expect(find.text('大陆专用'), findsOneWidget);
    expect(find.text('共 2 集'), findsOneWidget);
    expect(find.text('共 1 集'), findsNWidgets(2));
    // 3 条不超过 5 条，不显示滑动提示。
    expect(find.text('上下滑动查看更多线路'), findsNothing);
    // 单选圆/选中勾统一贴行右对齐，不随线路名长度左右漂。
    final radioRightEdges = [
      ...find.byIcon(Icons.radio_button_unchecked).evaluate(),
      ...find.byIcon(Icons.check_circle).evaluate(),
    ].map((e) => tester.getRect(find.byWidget(e.widget)).right).toSet();
    expect(radioRightEdges, hasLength(1));

    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();
    expect(controller.selectedLines, [1]);
    expect(find.text('切换线路'), findsNothing);
  });

  testWidgets('播放设置弹层内嵌播放线路段：单线路隐藏、多线路点击切线路不关弹层', (tester) async {
    late _FakeController controller;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerSpeedSheet(context),
            child: const Text('open-settings'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(() {
            controller = _FakeController(
              const PlayerViewState(
                args: PlayerArgs(src: '樱花源', bangumi: 'bg-1', title: '测试'),
                episodes: [
                  Episode(title: '第1集', url: 'a-1'),
                  Episode(title: '第2集', url: 'a-2'),
                ],
                currentEpIndex: 1,
                playLines: _lines,
                currentLineIndex: 0,
                sourceName: '樱花源',
              ),
            );
            return controller;
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open-settings'));
    await tester.pumpAndSettle();

    expect(find.text('播放设置'), findsOneWidget);
    expect(find.text('播放线路'), findsOneWidget);
    expect(find.text('共 3 条'), findsOneWidget);

    await tester.tap(find.text('4K'));
    await tester.pumpAndSettle();
    expect(controller.selectedLines, [1]);
    expect(find.text('播放设置'), findsOneWidget);
  });

  testWidgets('单线路时设置弹层不显示播放线路段', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerSpeedSheet(context),
            child: const Text('open-settings'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(
            () => _FakeController(
              const PlayerViewState(
                args: PlayerArgs(src: '樱花源', bangumi: 'bg-1', title: '测试'),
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
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open-settings'));
    await tester.pumpAndSettle();
    expect(find.text('播放线路'), findsNothing);
  });

  testWidgets('横屏矮窗打开播放设置弹层：线路段与预加载开关不溢出屏幕', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.75;
    tester.view.padding = const FakeViewPadding(top: 56);
    tester.view.viewPadding = const FakeViewPadding(top: 56);
    addTearDown(tester.view.reset);

    final manyLines = [
      for (var i = 1; i <= 13; i++)
        const PlayLine(
          name: '线路',
          episodes: [Episode(title: '第1集', url: 'u-1')],
        ),
    ];
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerSpeedSheet(context),
            child: const Text('open-speed'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(
            () => _FakeController(
              const PlayerViewState(
                args: PlayerArgs(src: '樱花源', bangumi: 'bg-1', title: '大叔与美少年'),
                episodes: [Episode(title: '第1集', url: 'u-1')],
                currentEpIndex: 0,
                sourceName: '毒蛇电影',
              ).copyWith(playLines: manyLines),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open-speed'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('播放设置'), findsOneWidget);
    final preloadRect = tester.getRect(find.byType(SwitchListTile));
    expect(preloadRect.bottom, lessThanOrEqualTo(1080 / 1.75));
    expect(preloadRect.top, greaterThanOrEqualTo(56 / 1.75));
  });
}
