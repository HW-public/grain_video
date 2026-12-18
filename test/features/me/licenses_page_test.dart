import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/repositories.dart';
import 'package:grain_video/features/me/pages/license_detail_page.dart';
import 'package:grain_video/features/me/pages/licenses_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/router.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

late AppDatabase db;

List<LocalizationsDelegate<dynamic>> _localizationsDelegates() {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return [
    i18nDelegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];
}

Widget _buildApp({String? initialLocation}) {
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: buildAppRouter(initialLocation: initialLocation),
      localizationsDelegates: _localizationsDelegates(),
      supportedLocales: const [Locale('zh')],
    ),
  );
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('licenses page matches design: summary card, entries, footer', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.licenses));
    await tester.pumpAndSettle();

    expect(find.byType(LicensesPage), findsOneWidget);
    expect(find.text('开源许可'), findsOneWidget);
    expect(find.text('本应用基于以下优秀的开源项目构建，感谢所有贡献者。'), findsOneWidget);
    expect(find.text('共 12 个开源组件'), findsOneWidget);
    expect(find.text('基于 Flutter 生态构建，感谢开源社区贡献者'), findsOneWidget);
    expect(find.text('MIT ×7'), findsOneWidget);
    expect(find.text('BSD ×5'), findsOneWidget);

    // 列表行：名称 + 说明 + 许可证徽标。
    await tester.scrollUntilVisible(
      find.text('package_info_plus'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('media_kit'), findsOneWidget);
    expect(find.text('跨平台原生音视频播放内核'), findsOneWidget);
    expect(find.text('package_info_plus'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('点击组件可查看许可证全文 · 第三方组件版权归原作者所有'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('点击组件可查看许可证全文 · 第三方组件版权归原作者所有'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a component opens detail with metadata and full text', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.licenses));
    await tester.pumpAndSettle();

    await tester.tap(find.text('media_kit'));
    await tester.pumpAndSettle();

    expect(find.byType(LicenseDetailPage), findsOneWidget);
    expect(find.text('开源许可详情'), findsOneWidget);
    expect(find.text('media_kit'), findsOneWidget);
    expect(find.text('v1.2.6'), findsOneWidget);
    expect(find.text('MIT License'), findsOneWidget);
    expect(find.text('跨平台原生音视频播放内核'), findsOneWidget);
    expect(find.text('语言  Dart'), findsOneWidget);
    expect(find.text('来源  pub.dev'), findsOneWidget);
    expect(
      find.textContaining('Copyright (c) 2021 & onwards Hitesh Kumar Saini'),
      findsWidgets,
    );
    for (final label in ['允许商用', '允许修改', '允许分发', '保留声明']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('MIT License 全文'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('上游仓库'), findsOneWidget);
    expect(find.text('复制许可证全文'), findsOneWidget);
    expect(find.textContaining('Permission is hereby granted'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('copying full license writes the license text to clipboard', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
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

    await tester.pumpWidget(
      _buildApp(initialLocation: MeRoutes.licenseDetailFor('dio')),
    );
    await tester.pumpAndSettle();

    expect(find.text('dio'), findsOneWidget);
    expect(find.text('v5.11.1'), findsOneWidget);

    await tester.tap(find.text('复制许可证全文'));
    await tester.pump();
    expect(copied, contains('MIT License'));
    expect(copied, contains('Copyright (c) 2018 Wen Du (wendux)'));
    expect(find.text('已复制'), findsOneWidget);
    // 让 toast 定时器按时销毁，避免测试结束仍有挂起定时器。
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
}
