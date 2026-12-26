import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/features/me/pages/feedback_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/features/me/widgets/feedback_shot_thumb.dart';
import 'package:grain_video/router.dart';
import 'package:url_launcher_platform_interface/method_channel_url_launcher.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const _feedbackChannel = MethodChannel('top.wprop.grain_video/feedback');
const _launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
const _packageInfoChannel = MethodChannel(
  'dev.fluttercommunity.plus/package_info',
);

Widget _buildApp() {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    routerConfig: buildAppRouter(initialLocation: MeRoutes.feedback),
    localizationsDelegates: [
      i18nDelegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh')],
  );
}

void main() {
  late List<String> launchedUrls;
  late List<String> clipboardPaths;
  late List<String> pickedPaths;
  late int pickSkipped;
  late int pickCalls;
  late UrlLauncherPlatform originalLauncher;

  setUp(() {
    AppLogger.clear();
    originalLauncher = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = MethodChannelUrlLauncher();
    launchedUrls = [];
    clipboardPaths = [];
    pickedPaths = [];
    pickSkipped = 0;
    pickCalls = 0;

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_feedbackChannel, (call) async {
      switch (call.method) {
        case 'getDeviceInfo':
          return {'model': 'Xiaomi 2410DPN6CC', 'os': 'Android 16 (API 36)'};
        case 'pickImages':
          pickCalls++;
          return {'paths': pickedPaths, 'skipped': pickSkipped};
        case 'copyImagesToClipboard':
          clipboardPaths = List<String>.from(
            (call.arguments as Map)['paths'] as List,
          );
          return true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_launcherChannel, (call) async {
      if (call.method == 'launch') {
        launchedUrls.add((call.arguments as Map)['url'] as String);
        return true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_packageInfoChannel, (call) async {
      if (call.method == 'getAll') {
        return {
          'appName': '禾禾影视',
          'packageName': 'top.wprop.grain_video',
          'version': '1.4.0',
          'buildNumber': '9',
          'buildSignature': '',
          'installerStore': 'test',
        };
      }
      return null;
    });
  });

  tearDown(() {
    UrlLauncherPlatform.instance = originalLauncher;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_feedbackChannel, null);
    messenger.setMockMethodCallHandler(_launcherChannel, null);
    messenger.setMockMethodCallHandler(_packageInfoChannel, null);
  });

  testWidgets('feedback page renders all design sections and defaults', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    expect(find.byType(FeedbackPage), findsOneWidget);
    expect(find.text('问题反馈'), findsOneWidget);
    expect(find.text('遇到问题或有新想法？告诉我们，帮助我们持续改进。'), findsOneWidget);
    expect(find.text('自动附带诊断信息'), findsOneWidget);
    expect(find.text('包含版本、设备型号与错误日志，不含个人观看数据'), findsOneWidget);
    final toggle = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.byKey(const Key('feedback-diag-toggle')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(toggle.properties.toggled, isTrue);

    expect(find.text('反馈类型'), findsOneWidget);
    for (final title in ['Bug 反馈', '功能建议', '界面问题', '其他']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('功能异常或崩溃'), findsOneWidget);
    expect(find.text('布局错位或显示异常'), findsOneWidget);

    expect(find.text('问题描述'), findsOneWidget);
    expect(find.text('* 不少于 10 个字'), findsOneWidget);
    expect(find.text('0 / 500'), findsOneWidget);
    expect(find.textContaining('请详细描述你遇到的问题或建议'), findsOneWidget);

    expect(find.text('截图（选填）'), findsOneWidget);
    expect(find.text('点击上传截图'), findsOneWidget);
    expect(find.text('最多 3 张 · 支持 JPG / PNG，单张不超过 5 MB'), findsOneWidget);
    expect(find.text('联系方式（选填）'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('提交即表示同意我们将反馈内容用于产品改进'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('我们承诺不会泄露你的个人信息'), findsOneWidget);
    expect(find.text('提交反馈'), findsOneWidget);
    expect(find.text('提交即表示同意我们将反馈内容用于产品改进'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecting a feedback type moves the check mark', (tester) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('功能建议'));
    await tester.pump(const Duration(milliseconds: 400));

    final featureRow = find.ancestor(
      of: find.text('功能建议'),
      matching: find.byType(InkWell),
    );
    final bugRow = find.ancestor(
      of: find.text('Bug 反馈'),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: featureRow, matching: find.byType(SvgPicture)),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: bugRow, matching: find.byType(SvgPicture)),
      findsOneWidget,
    );
  });

  testWidgets('description counter updates and enforces 500 char limit', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '播放页闪退');
    await tester.pump();
    expect(find.text('5 / 500'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '字' * 600);
    await tester.pump();
    expect(find.text('500 / 500'), findsOneWidget);
  });

  testWidgets('submitting a too-short description shows toast and no launch', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('提交反馈'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('提交反馈'));
    await tester.pump();
    expect(find.text('描述不少于 10 个字'), findsOneWidget);
    expect(launchedUrls, isEmpty);

    await tester.enterText(find.byType(TextField).first, '太短');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('提交反馈'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('提交反馈'));
    await tester.pump();
    expect(launchedUrls, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('submit builds GitHub issue with diagnostics and contact', (
    tester,
  ) async {
    AppLogger.e('player', 'mpv crashed with signal 11');
    final longDesc = '打开第三集全屏播放时应用直接闪退，日志见附件，每次必现。';
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, longDesc);
    await tester.tap(find.text('功能建议'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField).last, 'user@example.com');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('提交反馈'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('提交反馈'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(launchedUrls, hasLength(1));
    final uri = Uri.parse(launchedUrls.single);
    expect(uri.host, 'github.com');
    expect(uri.path, '/HW-public/grain_video/issues/new');
    expect(uri.queryParameters['title'], '[功能建议] $longDesc');
    final body = uri.queryParameters['body']!;
    expect(body, contains(longDesc));
    expect(body, contains('user@example.com'));
    expect(body, contains('诊断信息'));
    expect(body, contains('1.4.0'));
    expect(body, contains('Xiaomi 2410DPN6CC'));
    expect(body, contains('Android 16 (API 36)'));
    expect(body, contains('[E] [player] mpv crashed with signal 11'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning diagnostics off omits diagnostics from issue body', (
    tester,
  ) async {
    AppLogger.e('player', 'should not be included');
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('feedback-diag-toggle')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, '这是一个不少于十个字的反馈描述');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('提交反馈'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('提交反馈'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(launchedUrls, hasLength(1));
    final uri = Uri.parse(launchedUrls.single);
    expect(uri.queryParameters['title'], startsWith('[Bug 反馈]'));
    final body = uri.queryParameters['body']!;
    expect(body, contains('这是一个不少于十个字的反馈描述'));
    expect(body, isNot(contains('诊断信息')));
    expect(body, isNot(contains('should not be included')));
  });

  testWidgets('picking screenshots previews thumbnails, skips invalid files, '
      'copies URIs on submit and allows removal', (tester) async {
    pickedPaths = [
      '/cache/feedback_shots/a.png',
      '/cache/feedback_shots/b.jpg',
      '/cache/feedback_shots/c.png',
    ];
    pickSkipped = 1;
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('点击上传截图'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(pickCalls, 1);
    expect(find.text('已跳过 1 个不支持的文件（仅 JPG / PNG，单张不超过 5 MB）'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(3));
    expect(find.text('点击上传截图'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '截图测试：画面黑屏但有声音输出');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('提交反馈'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('提交反馈'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(clipboardPaths, pickedPaths);
    expect(launchedUrls, hasLength(1));
    final body = Uri.parse(launchedUrls.single).queryParameters['body']!;
    expect(body, contains('截图：共 3 张，已复制到剪贴板'));
    expect(find.text('截图已复制，请在打开的页面中粘贴'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    // 满 3 张时上传栏隐藏；移除一张后恢复上传入口。
    await tester.ensureVisible(find.bySemanticsLabel('移除截图').first);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('移除截图').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('点击上传截图'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 问题反馈按 315:4213 左右双卡且交互可用', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    final guideCard = find
        .ancestor(of: find.text('帮助我们改进'), matching: find.byType(Stack))
        .first;
    final formCard = find
        .ancestor(of: find.text('反馈类型'), matching: find.byType(Stack))
        .first;
    // 测试环境无顶部状态栏 inset，AppBar 高 52 → 副标题 58..74，卡片顶 = 74 + 18 = 92。
    expect(tester.getSize(guideCard), const Size(356, 610));
    expect(tester.getTopLeft(guideCard), const Offset(24, 92));
    expect(tester.getSize(formCard), const Size(766, 610));
    expect(tester.getTopLeft(formCard), const Offset(404, 92));
    // 表单底与底部提交栏紧凑衔接，不留大片空白也不重叠。
    final fullGap =
        tester.getTopLeft(find.text('提交反馈')).dy -
        tester.getBottomLeft(find.byType(TextField).last).dy;
    expect(fullGap, greaterThan(20));
    expect(fullGap, lessThan(80));

    expect(find.text('提交前的小建议'), findsOneWidget);
    expect(find.text('其他帮助渠道'), findsOneWidget);
    expect(find.text('· 常见问题 FAQ'), findsOneWidget);
    expect(find.text('· GitHub Issues 反馈'), findsOneWidget);
    expect(find.text('最多 3 张，单张不超过 5 MB'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('提交反馈')).dy, lessThanOrEqualTo(834));

    await tester.tap(find.text('功能建议'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '横屏描述不少于十个字测试');
    await tester.pump();
    expect(find.text('12 / 500'), findsOneWidget);

    await tester.tap(find.byKey(const Key('feedback-diag-toggle')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('提交反馈'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(launchedUrls, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）问题反馈一屏放下无需滚动且可提交', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('提交反馈')).dy, lessThanOrEqualTo(600));
    expect(
      tester.getBottomLeft(find.text('· GitHub Issues 反馈')).dy,
      lessThanOrEqualTo(600),
    );
    expect(tester.getTopLeft(find.text('联系方式（选填）')).dy, lessThan(600));
    final compactGap =
        tester.getTopLeft(find.text('提交反馈')).dy -
        tester.getBottomLeft(find.byType(TextField).last).dy;
    expect(compactGap, greaterThan(15));
    expect(compactGap, lessThan(70));
    await tester.tap(find.text('提交反馈'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(launchedUrls, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄横屏 840×600 添加 2 张截图后缩略图不压联系方式栏且不溢出', (tester) async {
    tester.view.physicalSize = const Size(840, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    pickedPaths = [
      '/cache/feedback_shots/a.png',
      '/cache/feedback_shots/b.jpg',
    ];
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('点击上传截图'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    final thumbs = find.byType(FeedbackShotThumb);
    expect(thumbs, findsNWidgets(2));
    final lastBottom = tester.getRect(thumbs.last).bottom;
    final labelTop = tester.getTopLeft(find.text('联系方式（选填）')).dy;
    expect(lastBottom, lessThanOrEqualTo(labelTop));
  });
}
