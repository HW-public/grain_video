import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/widgets/skeleton_list_rows.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/me/pages/favorites_page.dart';
import 'package:grain_video/features/me/pages/follows_page.dart';
import 'package:grain_video/features/me/pages/watch_history_page.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/widgets/me_empty_state.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

Widget _app(Widget page, List<Override> overrides) => ProviderScope(
  // 同类型页面二次 pump 时强制换容器，避免旧骨架动画/Provider 泄漏到下一阶段。
  key: UniqueKey(),
  overrides: overrides,
  child: MaterialApp(
    localizationsDelegates: [
      FlutterI18nDelegate(
        translationLoader: FileTranslationLoader(
          basePath: 'assets/l10n',
          fallbackFile: 'zh',
          useCountryCode: false,
        ),
      ),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh')],
    home: page,
  ),
);

class _LoadingHistory extends WatchHistoryListNotifier {
  @override
  Future<List<WatchHistory>> build() => Completer<List<WatchHistory>>().future;
}

class _ErrorHistory extends WatchHistoryListNotifier {
  @override
  Future<List<WatchHistory>> build() async => throw StateError('offline');

  @override
  Future<void> refresh() async {
    state = const AsyncData(<WatchHistory>[]);
  }
}

void main() {
  testWidgets('收藏：加载骨架，失败后重试进入空态', (tester) async {
    await tester.pumpWidget(
      _app(const FavoritesPage(), [
        favoritesListProvider.overrideWith(
          (ref) => Completer<List<Favorite>>().future,
        ),
      ]),
    );
    await tester.pump();
    expect(find.byType(SkeletonListRows), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    var fail = true;
    await tester.pumpWidget(
      _app(const FavoritesPage(), [
        favoritesListProvider.overrideWith((ref) async {
          if (fail) throw StateError('offline');
          return <Favorite>[];
        }),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byType(MeEmptyState), findsOneWidget);
  });

  testWidgets('追番：加载骨架，失败后重试进入空态', (tester) async {
    await tester.pumpWidget(
      _app(const FollowsPage(), [
        followsListProvider.overrideWith(
          (ref) => Completer<List<Follow>>().future,
        ),
      ]),
    );
    await tester.pump();
    expect(find.byType(SkeletonListRows), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    var fail = true;
    await tester.pumpWidget(
      _app(const FollowsPage(), [
        followsListProvider.overrideWith((ref) async {
          if (fail) throw StateError('offline');
          return <Follow>[];
        }),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byType(MeEmptyState), findsOneWidget);
  });

  testWidgets('历史：加载骨架，失败后重试进入空态', (tester) async {
    await tester.pumpWidget(
      _app(const WatchHistoryPage(), [
        watchHistoryListProvider.overrideWith(_LoadingHistory.new),
      ]),
    );
    await tester.pump();
    expect(find.byType(SkeletonListRows), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(
      _app(const WatchHistoryPage(), [
        watchHistoryListProvider.overrideWith(_ErrorHistory.new),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byType(MeEmptyState), findsOneWidget);
  });
}
