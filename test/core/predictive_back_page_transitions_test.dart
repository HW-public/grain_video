import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/predictive_back_page_transitions.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> sendBackEvent(String method, [Map<String, dynamic>? args]) {
    final message = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, args),
    );
    return binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      message,
      (ByteData? _) {},
    );
  }

  test('亮色与暗色主题均为 Android 注册预测性返回转场', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      expect(
        theme.pageTransitionsTheme.builders[TargetPlatform.android],
        const AppPredictiveBackPageTransitionsBuilder(),
      );
    }
  });

  testWidgets('跟手滑动驱动缩放位移与圆角，取消回弹、提交出栈', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const pageAKey = ValueKey('page_a');
    const pageBKey = ValueKey('page_b');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            key: pageAKey,
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const Scaffold(key: pageBKey, body: SizedBox.expand()),
                ),
              ),
              child: const Text('push'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    Iterable<Transform> transformsOf(Key pageKey) =>
        tester.widgetList<Transform>(
          find.ancestor(
            of: find.byKey(pageKey),
            matching: find.byType(Transform),
          ),
        );
    Transform scaleOf(Key pageKey) =>
        transformsOf(pageKey).firstWhere((t) => t.transform.storage[0] < 1.0);
    double translateXOf(Key pageKey) =>
        transformsOf(pageKey).elementAt(1).transform.getTranslation().x;
    double scaleOfValue(Key pageKey) => scaleOf(pageKey).transform.storage[0];
    ClipRRect clipOf(Key pageKey) => tester.widget<ClipRRect>(
      find.ancestor(of: find.byKey(pageKey), matching: find.byType(ClipRRect)),
    );

    expect(transformsOf(pageBKey), isEmpty);

    // 系统返回键不进入跟手缩放
    await sendBackEvent('startBackGesture', const {
      'touchOffset': null,
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await tester.pump();
    expect(transformsOf(pageBKey), isEmpty);

    await sendBackEvent('startBackGesture', const {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [120.0, 300.0],
      'progress': 0.4,
      'swipeEdge': 0,
    });
    await tester.pump();

    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(translateXOf(pageBKey), greaterThan(0.0));
    expect(translateXOf(pageBKey), lessThan(screenWidth * 0.12));
    expect(scaleOfValue(pageBKey), lessThan(1.0));
    expect(scaleOfValue(pageBKey), greaterThanOrEqualTo(0.92));
    expect(clipOf(pageBKey).borderRadius, isNot(BorderRadius.zero));

    // 取消后回到原状
    await sendBackEvent('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(transformsOf(pageBKey), isEmpty);
    expect(find.byKey(pageBKey), findsOneWidget);

    // 右缘滑动时向屏幕左侧跟手位移
    await sendBackEvent('startBackGesture', const {
      'touchOffset': [1075.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 1,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [960.0, 300.0],
      'progress': 0.4,
      'swipeEdge': 1,
    });
    await tester.pump();
    expect(translateXOf(pageBKey), lessThan(0.0));
    await sendBackEvent('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(transformsOf(pageBKey), isEmpty);

    // 提交后当前页出栈
    await sendBackEvent('startBackGesture', const {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [300.0, 300.0],
      'progress': 0.9,
      'swipeEdge': 0,
    });
    await sendBackEvent('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(pageBKey), findsNothing);
    expect(find.byKey(pageAKey), findsOneWidget);
  });

  testWidgets('material_ui 应用下 MaterialGoRoute 挂载跟手返回转场', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final router = GoRouter(
      routes: [
        MaterialGoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/second'),
              child: const Text('push'),
            ),
          ),
        ),
        MaterialGoRoute(
          path: '/second',
          builder: (context, state) =>
              const Scaffold(key: ValueKey('second'), body: SizedBox.expand()),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    await sendBackEvent('startBackGesture', const {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [120.0, 300.0],
      'progress': 0.4,
      'swipeEdge': 0,
    });
    await tester.pump();

    final transforms = tester.widgetList<Transform>(
      find.ancestor(
        of: find.byKey(const ValueKey('second')),
        matching: find.byType(Transform),
      ),
    );
    expect(transforms, isNotEmpty);
    expect(transforms.first.transform.storage[0], lessThan(1.0));

    await sendBackEvent('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('second')), findsNothing);
  });

  testWidgets('快速甩动立即松手时缩放连续且不突变透明度', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const pageBKey = ValueKey('fast_flick_page');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const Scaffold(key: pageBKey, body: SizedBox.expand()),
                ),
              ),
              child: const Text('push'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    double scaleOfPageB() => tester
        .widgetList<Transform>(
          find.ancestor(
            of: find.byKey(pageBKey),
            matching: find.byType(Transform),
          ),
        )
        .first
        .transform
        .storage[0];

    await sendBackEvent('startBackGesture', const {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [660.0, 300.0],
      'progress': 0.55,
      'swipeEdge': 0,
    });
    await tester.pump();
    final duringDragScale = scaleOfPageB();
    expect(duringDragScale, closeTo(1.0 - 0.06 * 0.55, 1e-6));

    // 不经过中间帧直接松手提交
    await sendBackEvent('commitBackGesture');
    await tester.pump();
    expect(scaleOfPageB(), closeTo(duringDragScale, 1e-6));
    expect(
      find.ancestor(of: find.byKey(pageBKey), matching: find.byType(Opacity)),
      findsNothing,
    );

    await tester.pumpAndSettle();
    expect(find.byKey(pageBKey), findsNothing);
  });

  testWidgets('fadeOnPush 模式入场纯淡入，手势返回跟手缩小且不插透明度层', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const pageBKey = ValueKey('fade_on_push_page');
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/player'),
              child: const Text('push'),
            ),
          ),
        ),
        GoRoute(
          path: '/player',
          pageBuilder: (context, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 260),
            reverseTransitionDuration: const Duration(milliseconds: 200),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  return PredictiveBackTransition(
                    route: ModalRoute.of(context)! as PageRoute<dynamic>,
                    animation: animation,
                    secondaryAnimation: secondaryAnimation,
                    fadeOnPush: true,
                    child: child,
                  );
                },
            child: const Scaffold(key: pageBKey, body: SizedBox.expand()),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );
    await tester.tap(find.text('push'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      tester
          .widget<FadeTransition>(
            find.ancestor(
              of: find.byKey(pageBKey),
              matching: find.byType(FadeTransition),
            ),
          )
          .opacity
          .value,
      lessThan(1.0),
    );
    await tester.pumpAndSettle();
    expect(
      find.ancestor(of: find.byKey(pageBKey), matching: find.byType(Transform)),
      findsNothing,
    );

    await sendBackEvent('startBackGesture', const {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await sendBackEvent('updateBackGestureProgress', const {
      'touchOffset': [120.0, 300.0],
      'progress': 0.4,
      'swipeEdge': 0,
    });
    await tester.pump();

    final scale = tester
        .widgetList<Transform>(
          find.ancestor(
            of: find.byKey(pageBKey),
            matching: find.byType(Transform),
          ),
        )
        .first
        .transform
        .storage[0];
    expect(scale, closeTo(1.0 - 0.06 * 0.4, 1e-6));
    expect(
      find.ancestor(of: find.byKey(pageBKey), matching: find.byType(Opacity)),
      findsNothing,
    );

    await sendBackEvent('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(pageBKey), findsNothing);
  });
}
