import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/update/update_dialog.dart';
import 'package:grain_video/features/me/pages/feedback_page.dart';
import 'package:grain_video/features/me/pages/help_center_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/router.dart';

Widget _buildApp({String initialLocation = MeRoutes.help}) {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    routerConfig: buildAppRouter(initialLocation: initialLocation),
    localizationsDelegates: [
      i18nDelegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh')],
  );
}

const _q0 = '为什么提示「需要更新后继续使用」？';
const _q1 = '更新后收藏与观看历史会丢失吗？';
const _q2 = '扩展源加载失败或解析超时怎么办？';
const _q3 = '离线下载的剧集可以导出到其他设备吗？';
const _q4 = '如何清理缓存而不影响离线剧集？';
const _q5 = '播放器提示解码失败或画面黑屏怎么处理？';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    String initialLocation = MeRoutes.help,
  }) async {
    // 设计稿为 390×844，完整列表超过默认 800×600 测试视口；
    // 放大到 1000 高，确保联系卡与全部 FAQ 都被 ListView 构建。
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_buildApp(initialLocation: initialLocation));
    await tester.pumpAndSettle();
  }

  testWidgets('renders title, subtitle, search, chips and first FAQ expanded', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.byType(HelpCenterPage), findsOneWidget);
    expect(find.text('帮助中心'), findsOneWidget);
    expect(find.text('查找常见问题的解决方案，或了解更新与数据管理说明'), findsOneWidget);
    expect(find.text('搜索问题关键词，如：强制更新、扩展源…'), findsOneWidget);

    expect(find.byKey(const Key('help-cat-all')), findsOneWidget);
    expect(find.byKey(const Key('help-cat-update')), findsOneWidget);
    expect(find.byKey(const Key('help-cat-source')), findsOneWidget);
    expect(find.byKey(const Key('help-cat-download')), findsOneWidget);
    expect(find.byKey(const Key('help-cat-privacy')), findsOneWidget);

    expect(find.text(_q0), findsOneWidget);
    expect(find.text(_q1), findsOneWidget);
    expect(find.text(_q2), findsOneWidget);
    expect(find.text(_q3), findsOneWidget);
    expect(find.text(_q4), findsOneWidget);
    expect(find.text(_q5), findsOneWidget);

    // 首条默认展开：说明 + 三步步骤可见
    expect(find.text('为保障扩展源解析与播放服务稳定，旧版本已停止支持。请按以下步骤完成升级：'), findsOneWidget);
    expect(find.text('点击弹窗中的「立即更新」，等待安装包下载完成。'), findsOneWidget);
    expect(find.text('按系统提示完成安装，iPadOS 需在「设置」中信任开发者证书。'), findsOneWidget);
    expect(find.text('升级后收藏、历史与本地设置会自动保留，无需重新配置。'), findsOneWidget);

    // 未展开条目不渲染答案
    expect(find.text('退出播放页后重新进入，或切换其他剧集/线路重试。'), findsNothing);

    expect(find.text('没找到答案？'), findsOneWidget);
    expect(find.text('提交问题时附上诊断日志，能帮助我们更快定位并解决。'), findsOneWidget);
    expect(find.text('提交反馈'), findsOneWidget);
  });

  testWidgets('tapping a question expands it and collapses the previous one', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text(_q2));
    await tester.pumpAndSettle();

    expect(find.text('为保障扩展源解析与播放服务稳定，旧版本已停止支持。请按以下步骤完成升级：'), findsNothing);
    expect(find.text('先确认网络与扩展状态，再按以下顺序排查：'), findsOneWidget);
    expect(find.text('到「我的 → 扩展管理」查看扩展是否正常加载，必要时重新安装或更新扩展。'), findsOneWidget);

    // 再点同一问题收起
    await tester.tap(find.text(_q2));
    await tester.pumpAndSettle();
    expect(find.text('先确认网络与扩展状态，再按以下顺序排查：'), findsNothing);
  });

  testWidgets('category chips filter FAQs', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('help-cat-privacy')));
    await tester.pumpAndSettle();
    expect(find.text(_q1), findsOneWidget);
    expect(find.text(_q0), findsNothing);
    expect(find.text(_q2), findsNothing);
    expect(find.text(_q3), findsNothing);

    await tester.tap(find.byKey(const Key('help-cat-source')));
    await tester.pumpAndSettle();
    expect(find.text(_q2), findsOneWidget);
    expect(find.text(_q5), findsOneWidget);
    expect(find.text(_q1), findsNothing);
    expect(find.text(_q0), findsNothing);

    await tester.tap(find.byKey(const Key('help-cat-download')));
    await tester.pumpAndSettle();
    expect(find.text(_q3), findsOneWidget);
    expect(find.text(_q4), findsOneWidget);
    expect(find.text(_q2), findsNothing);

    await tester.tap(find.byKey(const Key('help-cat-update')));
    await tester.pumpAndSettle();
    expect(find.text(_q0), findsOneWidget);
    expect(find.text(_q3), findsNothing);
    expect(find.text('为保障扩展源解析与播放服务稳定，旧版本已停止支持。请按以下步骤完成升级：'), findsNothing);

    await tester.tap(find.byKey(const Key('help-cat-all')));
    await tester.pumpAndSettle();
    expect(find.text(_q0), findsOneWidget);
    expect(find.text(_q5), findsOneWidget);
  });

  testWidgets(
    'search matches question, tag and answer text, with empty state',
    (tester) async {
      await pumpApp(tester);

      final field = find.byKey(const Key('help-search'));
      await tester.enterText(field, '黑屏');
      await tester.pumpAndSettle();
      expect(find.text(_q5), findsOneWidget);
      expect(find.text(_q0), findsNothing);
      expect(find.text(_q1), findsNothing);

      // 答案正文命中
      await tester.enterText(field, '覆盖安装');
      await tester.pumpAndSettle();
      expect(find.text(_q1), findsOneWidget);
      expect(find.text(_q5), findsNothing);

      // 无结果空态
      await tester.enterText(field, 'zzz-none');
      await tester.pumpAndSettle();
      expect(find.text('没有找到相关的问题'), findsOneWidget);
      expect(find.text(_q0), findsNothing);

      // 清空恢复全部，且清空按钮消失
      await tester.tap(find.byKey(const Key('help-search-clear')));
      await tester.pumpAndSettle();
      expect(find.text(_q0), findsOneWidget);
      expect(find.byKey(const Key('help-search-clear')), findsNothing);
    },
  );

  testWidgets('contact card button navigates to feedback page', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('help-contact-feedback')));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackPage), findsOneWidget);
  });

  testWidgets('about page has help center entry that opens it', (tester) async {
    await pumpApp(tester, initialLocation: MeRoutes.about);
    expect(find.byKey(const Key('about-help')), findsOneWidget);
    expect(find.text('帮助中心'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('about-help')));
    await tester.tap(find.byKey(const Key('about-help')));
    await tester.pumpAndSettle();
    expect(find.byType(HelpCenterPage), findsOneWidget);
  });

  testWidgets(
    'force update help link opens in-app help center and back returns',
    (tester) async {
      await pumpApp(tester, initialLocation: MeRoutes.about);
      const release = AppRelease(
        tagName: 'v9.9.9',
        date: '2026-12-20',
        force: true,
        apkUrl: 'https://example.com/app.apk',
        notes: '- feat: 强制更新测试',
      );
      unawaited(AppUpdateDialog.show(release));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsOneWidget);

      await tester.tap(find.text('更新遇到问题？查看帮助'));
      await tester.pumpAndSettle();
      expect(find.byType(HelpCenterPage), findsOneWidget);
      expect(find.text(_q0), findsOneWidget);
      // 首个 FAQ（版本更新）默认展开
      expect(find.text('点击弹窗中的「立即更新」，等待安装包下载完成。'), findsOneWidget);

      // 返回后仍回到强制更新弹窗
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(HelpCenterPage), findsNothing);
      expect(find.byType(AppUpdateDialog), findsOneWidget);
      expect(find.text('更新遇到问题？查看帮助'), findsOneWidget);
    },
  );
  testWidgets('平板横屏 1194×834 帮助中心左右双栏尺寸与设计一致且筛选可用', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    final catCard = find
        .ancestor(of: find.text('全部问题'), matching: find.byType(Container))
        .first;
    expect(tester.getSize(catCard), const Size(300, 268));
    expect(tester.getTopLeft(catCard), const Offset(24, 92));

    expect(find.text('常见问题'), findsOneWidget);
    expect(find.text('版本更新'), findsWidgets);
    expect(find.text('提交问题反馈'), findsOneWidget);
    expect(find.byKey(const Key('help-faq-update')), findsOneWidget);

    await tester.tap(find.byKey(const Key('help-cat-source')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-faq-source')), findsOneWidget);
    expect(find.byKey(const Key('help-faq-update')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1066×600 帮助中心一屏放下且联系卡可跳转反馈页', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    final contactBtn = find.byKey(const Key('help-contact-feedback'));
    expect(tester.getBottomLeft(contactBtn).dy, lessThanOrEqualTo(600));
    expect(
      tester.getBottomLeft(find.byKey(const Key('help-cat-privacy'))).dy,
      lessThanOrEqualTo(600),
    );

    await tester.tap(contactBtn);
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
