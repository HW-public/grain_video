import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/update/update_dialog.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

Widget _buildApp() {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: [
      i18nDelegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh')],
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(onPressed: () {}, child: const Text('触发')),
        ),
      ),
    ),
  );
}

AppRelease _release({required bool force}) => AppRelease(
  tagName: 'v1.1.0',
  date: '2026-12-17',
  force: force,
  apkUrl: 'https://example.com/app.apk',
  notes: '''
- feat: 新增剧集离线下载与缓存管理
- perf: 播放器支持手势调节亮度与音量
- fix: 修复下载任务偶发丢失的问题
- 文档更新说明
''',
);

void main() {
  testWidgets(
    'normal update dialog matches Figma and dismisses via 稍后提醒 / close',
    (tester) async {
      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      final context = tester.element(find.text('触发'));

      unawaited(
        AppUpdateDialog.show(_release(force: false), fallbackContext: context),
      );
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.text('v1.1.0'), findsOneWidget);
      expect(find.text('2026-12-17 · 推荐更新'), findsOneWidget);
      expect(find.text('更新内容'), findsOneWidget);
      expect(find.text('新功能'), findsOneWidget);
      expect(find.text('优化'), findsOneWidget);
      expect(find.text('修复'), findsOneWidget);
      expect(find.text('新增剧集离线下载与缓存管理'), findsOneWidget);
      expect(find.text('文档更新说明'), findsOneWidget);
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.text('稍后提醒'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('稍后提醒'));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsNothing);

      unawaited(
        AppUpdateDialog.show(_release(force: false), fallbackContext: context),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsNothing);
    },
  );

  testWidgets(
    'force update dialog hides dismiss actions and blocks barrier tap',
    (tester) async {
      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      final context = tester.element(find.text('触发'));

      unawaited(
        AppUpdateDialog.show(_release(force: true), fallbackContext: context),
      );
      await tester.pumpAndSettle();

      expect(find.text('重要安全更新'), findsOneWidget);
      expect(find.text('需要更新后继续使用'), findsOneWidget);
      expect(find.text('v1.1.0'), findsOneWidget);
      expect(find.text('更新内容'), findsOneWidget);
      expect(find.text('v— → v1.1.0'), findsOneWidget);
      expect(find.text('立即更新至 v1.1.0'), findsOneWidget);
      expect(find.text('更新遇到问题？查看帮助'), findsOneWidget);
      expect(find.text('新功能'), findsOneWidget);
      expect(find.text('优化'), findsOneWidget);
      expect(find.text('修复'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.text('稍后提醒'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsOneWidget);
    },
  );

  testWidgets(
    'long release notes stay inside dialog scroll area without growing past max height',
    (tester) async {
      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      final context = tester.element(find.text('触发'));

      final longNotes = [
        for (var i = 0; i < 60; i++) '- feat: 第 $i 条更新内容，用于验证超长更新日志的滚动表现',
      ].join('\n');

      unawaited(
        AppUpdateDialog.show(
          AppRelease(
            tagName: 'v1.1.0',
            date: '2026-12-17',
            force: false,
            apkUrl: 'https://example.com/app.apk',
            notes: longNotes,
          ),
          fallbackContext: context,
        ),
      );
      await tester.pumpAndSettle();

      final dialogCard = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final cardSize = tester.getSize(dialogCard);
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(cardSize.height, lessThanOrEqualTo(screenHeight * 0.80));
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.text('稍后提醒'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final scrollable = find.byType(SingleChildScrollView);
      expect(scrollable, findsWidgets);
      await tester.drag(scrollable.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'force update dialog with long notes keeps max height and scrolls inside notes card',
    (tester) async {
      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      final context = tester.element(find.text('触发'));

      final longNotes = [
        for (var i = 0; i < 60; i++) '- 第 $i 条重要更新内容，用于验证强制更新超长日志',
      ].join('\n');

      unawaited(
        AppUpdateDialog.show(
          AppRelease(
            tagName: 'v1.1.0',
            date: '2026-12-17',
            force: true,
            apkUrl: 'https://example.com/app.apk',
            notes: longNotes,
          ),
          fallbackContext: context,
        ),
      );
      await tester.pumpAndSettle();

      final dialogCard = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final cardSize = tester.getSize(dialogCard);
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(cardSize.height, lessThanOrEqualTo(screenHeight * 0.70));
      expect(find.text('需要更新后继续使用'), findsOneWidget);
      expect(find.text('立即更新至 v1.1.0'), findsOneWidget);
      expect(find.text('更新遇到问题？查看帮助'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final scrollable = find.byType(SingleChildScrollView);
      expect(scrollable, findsWidgets);
      await tester.drag(scrollable.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('平板横屏普通更新与强制更新对话框宽版尺寸与内容符合设计', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    final context = tester.element(find.text('触发'));

    unawaited(
      AppUpdateDialog.show(_release(force: false), fallbackContext: context),
    );
    await tester.pumpAndSettle();

    final normalBtn = find.widgetWithText(FilledButton, '立即更新');
    expect(tester.getSize(normalBtn), const Size(512, 40));
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    final normalPop = tester.widget<PopScope>(
      find.ancestor(of: normalBtn, matching: find.byType(PopScope)).first,
    );
    expect(normalPop.canPop, isTrue);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('稍后提醒'));
    await tester.pumpAndSettle();

    unawaited(
      AppUpdateDialog.show(_release(force: true), fallbackContext: context),
    );
    await tester.pumpAndSettle();

    final forceBtn = find.widgetWithText(FilledButton, '立即更新至 v1.1.0');
    expect(tester.getSize(forceBtn), const Size(512, 40));
    expect(find.textContaining('已停止支持'), findsOneWidget);
    expect(find.text('更新遇到问题？查看帮助'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    final forcePop = tester.widget<PopScope>(
      find.ancestor(of: forceBtn, matching: find.byType(PopScope)).first,
    );
    expect(forcePop.canPop, isFalse);
    expect(tester.getBottomLeft(forceBtn).dy, lessThanOrEqualTo(834));
    expect(tester.takeException(), isNull);
  });

  testWidgets('矮横屏 1066×600 更新与强制更新对话框均一屏可见', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    final context = tester.element(find.text('触发'));

    for (final force in [false, true]) {
      unawaited(
        AppUpdateDialog.show(_release(force: force), fallbackContext: context),
      );
      await tester.pumpAndSettle();
      final label = force ? '立即更新至 v1.1.0' : '立即更新';
      final btn = find.widgetWithText(FilledButton, label);
      expect(tester.getBottomLeft(btn).dy, lessThanOrEqualTo(600));
      expect(tester.takeException(), isNull);
      Navigator.of(context, rootNavigator: true).pop();
      await tester.pumpAndSettle();
    }
  });
  testWidgets('矮横屏 1066×600 长更新日志宽版对话框内部滚动不溢出', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    final context = tester.element(find.text('触发'));
    final longRelease = AppRelease(
      tagName: 'v2.0.0',
      date: '2026-12-25',
      force: true,
      apkUrl: 'https://example.com/app.apk',
      notes: [
        for (var i = 1; i <= 40; i++) '- feat: 第 $i 条很长的更新内容用于验证宽版内部滚动区域不会撑破屏幕',
      ].join('\n'),
    );
    unawaited(AppUpdateDialog.show(longRelease, fallbackContext: context));
    await tester.pumpAndSettle();
    final btn = find.widgetWithText(FilledButton, '立即更新至 v2.0.0');
    expect(tester.getBottomLeft(btn).dy, lessThanOrEqualTo(600));
    expect(find.text('更新遇到问题？查看帮助'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机/平板竖屏/平板横屏普通更新弹窗宽度分档且高度紧凑不顶满屏高', (tester) async {
    final richRelease = AppRelease(
      tagName: 'v1.1.0',
      date: '2026-12-20',
      force: false,
      apkUrl: 'https://example.com/app.apk',
      notes: [
        '## 更新内容',
        '### 扩展与管理',
        '- 新功能：插件引擎升级至 1.3.0，支持更多设备运行扩展',
        '- 优化：扩展图标显示调整',
        '### 界面与动效',
        '- 修复：页面返回时底层卡片联动缩放的问题',
      ].join('\n'),
    );
    final cases = <(Size, double, double)>[
      (const Size(390, 844), 326, 430),
      (const Size(834, 1194), 460, 520),
      (const Size(600, 1067), 460, 520),
      (const Size(1194, 834), 560, 430),
      (const Size(1066, 600), 560, 430),
    ];
    addTearDown(tester.view.reset);
    for (final (size, wantW, maxH) in cases) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      final context = tester.element(find.text('触发'));
      unawaited(AppUpdateDialog.show(richRelease, fallbackContext: context));
      await tester.pumpAndSettle();

      final card = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final rect = tester.getRect(card);
      expect(rect.width, closeTo(wantW, 0.5), reason: 'size=$size width');
      expect(
        rect.height,
        lessThanOrEqualTo(maxH),
        reason: 'size=$size height=${rect.height}',
      );
      expect(rect.height, lessThan(size.height * 0.72));
      expect(tester.takeException(), isNull, reason: 'size=$size');
      Navigator.of(context, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
