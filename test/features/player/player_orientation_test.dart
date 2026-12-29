import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/features/player/pages/player_page.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';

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

class _ErrorController extends PlayerController {
  @override
  PlayerViewState build() => const PlayerViewState(
    args: PlayerArgs(src: 'pkg.test', bangumi: 'bg-1'),
    error: SourceException('该条目暂无选集'),
  );

  @override
  Future<void> load(PlayerArgs args) async {}
}

Widget _wrap(Player player) {
  final delegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return ProviderScope(
    overrides: [
      playerProvider.overrideWithValue(player),
      videoControllerProvider.overrideWithValue(_FakeVideoController(player)),
      playerTuningProvider.overrideWithValue(Future<void>.value()),
      playerControllerProvider.overrideWith(_ErrorController.new),
    ],
    child: MaterialApp(
      home: const PlayerPage(
        args: PlayerArgs(src: 'pkg.test', bangumi: 'bg-1', title: '测试'),
      ),
      localizationsDelegates: [
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const portrait = ['DeviceOrientation.portraitUp'];

  Future<List<List<String>>> record(WidgetTester tester, Size size) async {
    final player = Player(platformPlayer: _FakePlatformPlayer());
    addTearDown(player.dispose);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final calls = <List<String>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(List<String>.from(call.arguments as List));
        }
        return null;
      },
    );
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.pumpWidget(_wrap(player));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerPage), findsOneWidget);

    // 退出播放页（卸载 PlayerPage 触发 dispose）。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('手机进/出播放页仍锁 portraitUp', (tester) async {
    final calls = await record(tester, const Size(390, 844));
    expect(calls, isNotEmpty);
    expect(calls.first, portrait);
    expect(calls.last, portrait);
  });

  testWidgets('平板横屏进/出播放页只解锁方向，从不请求 portraitUp', (tester) async {
    final calls = await record(tester, const Size(1024, 768));
    expect(calls, isNotEmpty);
    expect(calls.every((c) => c.isEmpty), isTrue, reason: '平板方向交还系统：$calls');
  });

  testWidgets('平板竖屏进/出播放页同样不锁方向（横竖切换自由）', (tester) async {
    final calls = await record(tester, const Size(768, 1024));
    expect(calls, isNotEmpty);
    expect(calls.every((c) => c.isEmpty), isTrue);
  });

  testWidgets('平板分屏窄窗拉宽再缩窄后退出，不向全 App 泄漏 portraitUp', (tester) async {
    final player = Player(platformPlayer: _FakePlatformPlayer());
    addTearDown(player.dispose);
    tester.view.physicalSize = const Size(540, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final calls = <List<String>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(List<String>.from(call.arguments as List));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(_wrap(player));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(calls.last, isEmpty, reason: '拉回全宽后交还系统方向');

    tester.view.physicalSize = const Size(540, 780);
    await tester.pumpAndSettle();
    expect(calls.last, portrait);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(calls.last, isEmpty, reason: '曾在平板宽窗口出现过，退出解锁而非残留竖屏锁');
  });
}
