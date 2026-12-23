import 'package:drift/native.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/services/download_gateway.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/bangumi_action_bar.dart';
import 'package:grain_video/features/player/widgets/player_batch_download_sheet.dart';

class _FakeReadyController extends PlayerController {
  _FakeReadyController(this.initial);

  final PlayerViewState initial;

  @override
  PlayerViewState build() => initial;

  @override
  Future<void> load(PlayerArgs args) async {}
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

const _bangumi = BangumiRef(src: 'pkg.test', url: 'bg-1');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late List<Map<String, String>> enqueued;
  final enqueuedUrls = <String>{};

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    enqueued = [];
    enqueuedUrls.clear();
    DownloadGateway.enqueue = (params) async {
      enqueued.add(params);
      enqueuedUrls.add(params['ep']!);
      DownloadGateway.version.value++;
    };
    DownloadGateway.isEnqueued = (_, ep) => enqueuedUrls.contains(ep);
  });

  tearDown(() async {
    DownloadGateway.enqueue = null;
    DownloadGateway.isEnqueued = null;
    await db.close();
  });

  testWidgets('操作栏为收藏/下载/分享三项，收藏切换并写库', (tester) async {
    var batchTapped = false;
    await tester.pumpWidget(
      _wrap(
        BangumiActionBar(
          bangumi: _bangumi,
          detail: const BangumiDetail(
            title: '葬送的芙莉莲',
            cover: '',
            description: '',
            episodes: [Episode(title: '01', url: 'ep-1')],
          ),
          currentEpisodeTitle: '01',
          onBatchDownload: () => batchTapped = true,
        ),
        [databaseProvider.overrideWithValue(db)],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('追番'), findsNothing);

    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('已收藏'), findsOneWidget);
    expect(
      await FavoritesRepository(db).isFavorite('pkg.test', 'bg-1'),
      isTrue,
    );

    await tester.tap(find.text('下载'));
    expect(batchTapped, isTrue);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('批量下载面板支持多选、全选（跳过已下载）并批量入队', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    enqueuedUrls.add('ep-2');

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerBatchDownloadSheet(context),
            child: const Text('open'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(
            () => _FakeReadyController(
              const PlayerViewState(
                args: PlayerArgs(src: 'pkg.test', bangumi: 'bg-1', title: '测试'),
                episodes: [
                  Episode(title: '', url: 'ep-1'),
                  Episode(title: '', url: 'ep-2'),
                  Episode(title: '', url: 'ep-3'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('批量下载选集'), findsOneWidget);
    expect(find.text('已选 0 集'), findsOneWidget);

    await tester.tap(find.text('01'));
    await tester.tap(find.text('03'));
    await tester.pump();
    expect(find.text('已选 2 集'), findsOneWidget);

    // 可选项只有 ep-1/ep-3（ep-2 已下载），全选后按钮变为「取消全选」。
    await tester.tap(find.text('取消全选'));
    await tester.pump();
    expect(find.text('已选 0 集'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pump();
    expect(find.text('已选 2 集'), findsOneWidget);

    await tester.tap(find.text('加入下载 (2)'));
    await tester.pumpAndSettle();
    expect(enqueued.map((e) => e['ep']), ['ep-1', 'ep-3']);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('53 集批量下载弹层在 360x800 竖屏下不溢出且底部按钮可见', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerBatchDownloadSheet(context),
            child: const Text('open'),
          ),
        ),
        [
          playerControllerProvider.overrideWith(
            () => _FakeReadyController(
              PlayerViewState(
                args: const PlayerArgs(
                  src: 'pkg.test',
                  bangumi: 'bg-1',
                  title: '测试',
                ),
                episodes: [
                  for (var i = 0; i < 53; i++)
                    Episode(title: '第20251018期 先导片上 $i', url: 'ep-$i'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('批量下载选集'), findsOneWidget);
    expect(find.text('加入下载 (0)'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('加入下载 (0)')).dy, lessThan(800));
  });
}
