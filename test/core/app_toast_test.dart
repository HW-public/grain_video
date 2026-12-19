import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';

Widget _buildApp(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: Builder(builder: (context) => child)),
  );
}

Container _pillContainer(WidgetTester tester) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(Material),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == AppTokens.toastBg,
          ),
        )
        .first,
  );
  return container;
}

void main() {
  testWidgets('default toast uses deep ink-green pill and auto-dismisses', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp(
        Builder(
          builder: (context) => FilledButton(
            onPressed: () => showAppToast(context, '已加入收藏'),
            child: const Text('触发'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发'));
    await tester.pump();

    expect(find.text('已加入收藏'), findsOneWidget);
    final pill = _pillContainer(tester);
    final deco = pill.decoration as BoxDecoration;
    expect(deco.color, AppTokens.toastBg);
    expect(deco.border, isNotNull);
    expect(
      tester.getSize(find.byWidget(pill)).height,
      greaterThanOrEqualTo(44),
    );

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('已加入收藏'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('action button dismisses immediately and runs callback once', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _buildApp(
        Builder(
          builder: (context) => FilledButton(
            onPressed: () => showAppToast(
              context,
              '网络连接失败，请稍后重试',
              icon: Icons.error_outline,
              actionLabel: '重试',
              onAction: () => retries++,
            ),
            child: const Text('触发'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发'));
    await tester.pump();
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(find.text('重试'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress toast renders 3px bar and percentage label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp(
        Builder(
          builder: (context) => FilledButton(
            onPressed: () => showAppToast(
              context,
              '正在缓存第 12 集',
              progress: 0.68,
              icon: Icons.download_outlined,
            ),
            child: const Text('触发'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发'));
    await tester.pump();

    expect(find.text('正在缓存第 12 集'), findsOneWidget);
    expect(find.text('68%'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.68);
    expect(bar.backgroundColor, AppTokens.toastTrack);
    expect(tester.getSize(find.byType(LinearProgressIndicator)).height, 3);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('local scope stays in nearest overlay while global uses root', (
    tester,
  ) async {
    final rootKey = GlobalKey<NavigatorState>();
    appRootNavigatorKey = rootKey;
    addTearDown(() => appRootNavigatorKey = null);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: rootKey,
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  FilledButton(
                    onPressed: () => showAppToast(context, '局部提示'),
                    child: const Text('发局部'),
                  ),
                  FilledButton(
                    onPressed: () => showAppToast(
                      context,
                      '全局提示',
                      scope: AppToastScope.global,
                    ),
                    child: const Text('发全局'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final innerContext = tester.element(find.text('发局部'));
    final innerState = Overlay.of(innerContext);
    final rootState = Overlay.of(innerContext, rootOverlay: true);
    expect(identical(innerState, rootState), isFalse);

    await tester.tap(find.text('发局部'));
    await tester.pump();
    expect(Overlay.of(tester.element(find.text('局部提示'))), same(innerState));

    await tester.tap(find.text('发全局'));
    await tester.pump();
    expect(Overlay.of(tester.element(find.text('全局提示'))), same(rootState));

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'local toast dismisses when its page route pops; global survives',
    (tester) async {
      final rootKey = GlobalKey<NavigatorState>();
      appRootNavigatorKey = rootKey;
      addTearDown(() => appRootNavigatorKey = null);

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootKey,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (pageContext) => Scaffold(
                      body: Column(
                        children: [
                          FilledButton(
                            onPressed: () => showAppToast(pageContext, '局部提示'),
                            child: const Text('发局部'),
                          ),
                          FilledButton(
                            onPressed: () => showAppToast(
                              pageContext,
                              '全局提示',
                              scope: AppToastScope.global,
                            ),
                            child: const Text('发全局'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(pageContext).pop(),
                            child: const Text('返回'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      Future<void> openPage() async {
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
      }

      await openPage();
      await tester.tap(find.text('发局部'));
      await tester.pump();
      expect(find.text('局部提示'), findsOneWidget);

      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      expect(find.text('局部提示'), findsNothing);

      await openPage();
      await tester.tap(find.text('发全局'));
      await tester.pump();
      expect(find.text('全局提示'), findsOneWidget);

      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      expect(find.text('全局提示'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('全局提示'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
