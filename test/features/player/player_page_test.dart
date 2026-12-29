import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/player/pages/player_page.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/routes.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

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

/// 播放页外壳在错误态仍正常渲染视频区/正文，需注入假播放器避免测试
/// 环境触碰原生 media_kit（与 tablet_player_layout_test 同一套假件）。
List<Override> _fakePlayerOverrides() {
  final player = Player(platformPlayer: _FakePlatformPlayer());
  return [
    playerProvider.overrideWithValue(player),
    videoControllerProvider.overrideWithValue(_FakeVideoController(player)),
    playerTuningProvider.overrideWithValue(Future<void>.value()),
  ];
}

Widget _app([
  String initialLocation = AppRoutes.player,
  List<Override> overrides = const [],
]) {
  final delegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return ProviderScope(
    overrides: [..._fakePlayerOverrides(), ...overrides],
    child: MaterialApp.router(
      localizationsDelegates: [
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
      routerConfig: GoRouter(
        initialLocation: initialLocation,
        routes: playerRoutes,
      ),
    ),
  );
}

/// 只喂「暂无选集」错误态，不触碰 WASM/播放器/平台通道。
class _NoEpisodeController extends PlayerController {
  @override
  PlayerViewState build() => const PlayerViewState(
    args: PlayerArgs(src: 'pkg.test', bangumi: 'bg-1'),
    error: SourceException('该条目暂无选集'),
  );

  @override
  Future<void> load(PlayerArgs args) async {}
}

void main() {
  test('player route is registered at AppRoutes.player', () {
    expect(playerRoutes, hasLength(1));
    final route = playerRoutes.single as GoRoute;
    expect(route.path, AppRoutes.player);
  });

  testWidgets('no params enters error state without crashing', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // 错误态：错误图标 + 重试按钮，不崩。
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('plugin not installed shows error state with retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app('${AppRoutes.player}?ep=ep-1&src=pkg.none&title=T&bangumi=bg-1'),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);

    // 重试仍回到错误态（插件依旧未安装），验证重试链路不崩。
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('PlayerPage built directly with empty args shows error state', (
    tester,
  ) async {
    final delegate = FlutterI18nDelegate(
      translationLoader: FileTranslationLoader(
        basePath: 'assets/l10n',
        fallbackFile: 'zh',
        useCountryCode: false,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: _fakePlayerOverrides(),
        child: MaterialApp(
          home: const PlayerPage(args: PlayerArgs()),
          localizationsDelegates: [
            delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh'), Locale('en')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('无选集错误可展示详情并安全重试', (tester) async {
    await tester.pumpWidget(
      _app(AppRoutes.player, [
        playerControllerProvider.overrideWith(_NoEpisodeController.new),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('该条目暂无选集'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('该条目暂无选集'), findsOneWidget);
  });

  testWidgets('路由透传封面与 Hero tag 到播放页', (tester) async {
    await tester.pumpWidget(
      _app(
        '${AppRoutes.player}?src=pkg.none&bangumi=bg-1'
        '&title=%E6%B5%8B%E8%AF%95&cover=cover.jpg&htag=home%3A1',
      ),
    );
    await tester.pumpAndSettle();

    final page = tester.widget<PlayerPage>(find.byType(PlayerPage));
    expect(page.args.cover, 'cover.jpg');
    expect(page.args.heroTag, 'home:1');
    expect(page.args.title, '测试');
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });
}
