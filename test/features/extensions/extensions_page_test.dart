import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/app.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_release.dart';
import 'package:grain_video/features/extensions/pages/extensions_page.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/providers/pending_updates_notifier.dart';
import 'package:grain_video/features/extensions/widgets/plugin_tile.dart';
import 'package:grain_video/features/home/pages/home_page.dart';
import 'package:grain_video/router.dart';

class _ListManager extends PluginManager {
  _ListManager(this.entries);

  final List<PluginEntry> entries;

  @override
  List<PluginEntry> build() => entries;
}

class _StaticPending extends PendingUpdatesNotifier {
  _StaticPending(this.initial);

  final Map<String, PluginRelease> initial;

  @override
  Map<String, PluginRelease> build() => initial;

  @override
  Future<bool> refresh() async => true;
}

class _RecordingController extends ExtensionsController {
  _RecordingController(super.ref, this.result);

  final PluginEntry result;
  final List<String> installedPackages = [];

  @override
  Future<PluginEntry> install(PluginRelease release) async {
    installedPackages.add(release.package);
    return result;
  }
}

Future<PluginEntry> _entry(
  String package, {
  String name = '演示源',
  String version = '1.0.0',
}) async {
  final dir = await Directory.systemTemp.createTemp('grain_ext_page_');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/plugin.json');
  await file.writeAsString(
    jsonEncode({
      'schema': 1,
      'id': package,
      'name': name,
      'version': version,
      'package': package,
      'type': 'movie',
      'lang': 'zh',
      'base': 'https://example.com',
    }),
  );
  return PluginEntry.load(file.path);
}

PluginRelease _release(String pkg, {String version = '2.0.0'}) => PluginRelease(
  package: pkg,
  name: '演示源',
  version: version,
  file: '$pkg.wasm',
  url: 'https://example.com/$pkg.wasm',
  sha256: 'aa',
  signature: 'bb',
);

Widget _buildPage(List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light(),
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
      home: const ExtensionsPage(),
    ),
  );
}

void main() {
  testWidgets('entry is home page; extensions page keeps design tokens', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: HeHeApp()));
    // 首页有常驻加载态（DB/插件异步），不能用 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 启动直达首页（调试入口已撤销）。
    expect(find.byType(HomePage), findsOneWidget);

    // 跳到扩展管理页验证设计 token。
    appRouter.go(AppRoutes.extensions);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(ExtensionsPage), findsOneWidget);
    // 底部主按钮（go_router 叠放，首页的按钮仍在树中，断言至少一个）。
    expect(find.byType(FilledButton), findsWidgets);
    final installBtnFinder = find.descendant(
      of: find.byType(ExtensionsPage),
      matching: find.byType(FilledButton),
    );
    expect(tester.getSize(installBtnFinder), const Size(280, 48));
    final installBtn = tester.widget<FilledButton>(installBtnFinder);
    expect(
      installBtn.style!.backgroundColor!.resolve({}),
      AppTheme.light().colorScheme.primary,
    );
    expect(
      installBtn.style!.foregroundColor!.resolve({}),
      AppTokens.textPrimary,
    );
    final shape =
        installBtn.style!.shape!.resolve({})! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(AppTokens.radiusButton));
    final label = tester.widget<Text>(
      find.descendant(of: installBtnFinder, matching: find.byType(Text)),
    );
    expect(label.style?.color, AppTokens.textPrimary);
    expect(label.style?.fontSize, 14);
    expect(label.style?.fontWeight, FontWeight.w600);
    // Scaffold 是 ExtensionsPage 的子节点（页面自建 Scaffold）。
    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(ExtensionsPage),
        matching: find.byType(Scaffold),
      ),
    );
    // 页面不再硬编码底色，生效值来自主题（默认亮色）。
    final pageContext = tester.element(find.byType(ExtensionsPage));
    expect(
      scaffold.backgroundColor ?? Theme.of(pageContext).scaffoldBackgroundColor,
      AppTheme.light().scaffoldBackgroundColor,
    );
    // 首页无插件时也用 EmptyState（go_router 叠放仍在树中），锚定到 ExtensionsPage。
    expect(
      find.descendant(
        of: find.byType(ExtensionsPage),
        matching: find.byType(EmptyState),
      ),
      findsOneWidget,
    );
    // 离线测试环境下进页静默检查更新失败会弹 toast，等 2s 自动消失的
    // 计时器走完，避免测试结束时还有挂起的 Timer。
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('平板横屏扩展管理按 301:1639 使用 400×48 底部安装按钮', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appRouter.go(AppRoutes.extensions);
    await tester.pumpWidget(const ProviderScope(child: HeHeApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final installBtn = find.descendant(
      of: find.byType(ExtensionsPage),
      matching: find.byType(FilledButton),
    );
    expect(installBtn, findsOneWidget);
    expect(tester.getSize(installBtn), const Size(400, 48));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('竖屏点击已安装扩展卡片不再弹出底部日志面板', (tester) async {
    final entry = (await tester.runAsync(() => _entry('demo.pkg')))!;
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(() => _StaticPending(const {})),
      ]),
    );
    await tester.pumpAndSettle();

    final card = find.byType(PluginTile);
    expect(card, findsOneWidget);
    // 卡片整行不再有点击水波纹。
    expect(
      find.descendant(of: card, matching: find.byType(InkWell)),
      findsNothing,
    );

    await tester.tap(find.text('演示源'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('演示源'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('竖屏行内「更新」药丸仍触发安装且不弹日志面板', (tester) async {
    final entry = (await tester.runAsync(() => _entry('demo.pkg')))!;
    final release = _release('demo.pkg', version: '2.0.0');
    late _RecordingController controller;
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(
          () => _StaticPending({release.package: release}),
        ),
        extensionsControllerProvider.overrideWith((ref) {
          controller = _RecordingController(ref, entry);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('可更新'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, '更新'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.installedPackages, ['demo.pkg']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('平板横屏点击扩展卡片不弹日志面板，行内更新药丸可用', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final entry = (await tester.runAsync(() => _entry('demo.pkg')))!;
    final release = _release('demo.pkg', version: '2.0.0');
    late _RecordingController controller;
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(
          () => _StaticPending({release.package: release}),
        ),
        extensionsControllerProvider.overrideWith((ref) {
          controller = _RecordingController(ref, entry);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    // 横屏卡片本体点击不弹面板。
    await tester.tap(find.text('演示源'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);

    await tester.tap(find.text('更新'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.installedPackages, ['demo.pkg']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
