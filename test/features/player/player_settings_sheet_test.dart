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
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRateController extends PlayerController {
  _FakeRateController(this.initial);

  final PlayerViewState initial;
  final requestedRates = <double>[];

  @override
  PlayerViewState build() => initial;

  @override
  Future<void> load(PlayerArgs args) async {}

  @override
  Future<void> setRate(double rate) async {
    requestedRates.add(rate);
    state = state.copyWith(rate: rate);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late bool previousPreload;

  setUp(() {
    SharedPreferences.setMockInitialValues({'preload_next': true});
    previousPreload = AppSettings.preloadNext;
    AppSettings.preloadNext = true;
  });

  tearDown(() {
    AppSettings.preloadNext = previousPreload;
  });

  Widget wrap(Widget child, List<Override> overrides) {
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

  testWidgets('播放设置弹层按 Figma 展示剧集副标题，切倍速不关弹层，预加载开关可切换', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _FakeRateController controller;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerSpeedSheet(context),
            child: const Text('open'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(() {
            controller = _FakeRateController(
              const PlayerViewState(
                args: PlayerArgs(src: '樱花源', bangumi: 'bg-1', title: '葬送的芙莉莲'),
                currentEpIndex: 11,
                episodes: [Episode(title: '12', url: 'ep-12')],
              ),
            );
            return controller;
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('播放设置'), findsOneWidget);
    expect(find.text('葬送的芙莉莲 · 第 12 集'), findsOneWidget);
    expect(find.text('倍速'), findsOneWidget);
    expect(find.text('0.5x'), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);
    expect(find.text('1.25x'), findsOneWidget);
    expect(find.text('1.5x'), findsOneWidget);
    expect(find.text('2.0x'), findsOneWidget);
    expect(find.text('预加载下一集'), findsOneWidget);

    Text chipText(String label) => tester.widget<Text>(find.text(label));
    expect(chipText('1.0x').style?.fontWeight, FontWeight.w600);
    expect(chipText('1.5x').style?.fontWeight, FontWeight.w400);

    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(controller.requestedRates, [1.5]);
    expect(chipText('1.5x').style?.fontWeight, FontWeight.w600);
    expect(chipText('1.0x').style?.fontWeight, FontWeight.w400);
    expect(find.text('播放设置'), findsOneWidget);

    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.text('预加载下一集'));
    await tester.pumpAndSettle();
    expect(AppSettings.preloadNext, isFalse);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('播放设置'), findsNothing);
  });
}
