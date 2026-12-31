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
import 'package:grain_video/extension/delisted_plugin.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_release.dart';
import 'package:grain_video/features/extensions/pages/extensions_page.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/providers/manifest_update_state.dart';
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
  _StaticPending(this.initial, {this.delisted = const {}});

  final Map<String, PluginRelease> initial;
  final Map<String, DelistedPlugin> delisted;

  @override
  ManifestUpdateState build() =>
      ManifestUpdateState(pending: initial, delisted: delisted);

  @override
  Future<bool> refresh() async => true;
}

class _RecordingController extends ExtensionsController {
  _RecordingController(super.ref, this.result);

  final PluginEntry result;
  final List<String> installedPackages = [];
  final List<String> removedPackages = [];

  @override
  Future<PluginEntry> install(PluginRelease release) async {
    installedPackages.add(release.package);
    return result;
  }

  @override
  Future<void> remove(PluginEntry entry) async {
    removedPackages.add(entry.info.package);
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

DelistedPlugin _delisted(String pkg, {String name = '演示源'}) =>
    DelistedPlugin(package: pkg, name: name);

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

  testWidgets('竖屏已下架插件显示「已下架」与红色「卸载」药丸，确认后卸载', (tester) async {
    final entry = (await tester.runAsync(
      () => _entry('demo.pkg', name: '演示源', version: '1.8.0'),
    ))!;
    late _RecordingController controller;
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(
          () => _StaticPending(
            const {},
            delisted: {'demo.pkg': _delisted('demo.pkg')},
          ),
        ),
        extensionsControllerProvider.overrideWith((ref) {
          controller = _RecordingController(ref, entry);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已下架'), findsOneWidget);
    final verText = tester.widget<Text>(find.textContaining('已下架'));
    expect(verText.style?.color, AppTokens.danger);
    expect(verText.style?.fontWeight, FontWeight.w500);
    expect(verText.data, contains('v1.8.0'));

    final pill = find.ancestor(
      of: find.text('卸载'),
      matching: find.byWidgetPredicate(
        (w) => w is Material && w.shape is RoundedRectangleBorder,
      ),
    );
    expect(pill, findsOneWidget);
    final shape =
        tester.widget<Material>(pill.first).shape! as RoundedRectangleBorder;
    expect(shape.side.color, AppTokens.danger);
    expect(shape.side.width, 1.5);
    expect(shape.borderRadius, BorderRadius.circular(18));
    expect(
      tester.getSize(find.byWidget(tester.widget(pill.first))),
      const Size(80, 36),
    );

    await tester.tap(find.text('卸载'));
    await tester.pumpAndSettle();

    // 二次确认：危险态弹窗，标题/说明/按钮按设计稿。
    expect(find.text('卸载扩展？'), findsOneWidget);
    expect(find.textContaining('演示源 已下架，卸载后无法继续使用。'), findsOneWidget);
    expect(find.text('确认卸载'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    expect(controller.removedPackages, isEmpty);

    // 取消不删除。
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.removedPackages, isEmpty);

    // 再点一次并确认 → 走 removePlugin 并提示已删除。
    await tester.tap(find.text('卸载'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认卸载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.removedPackages, ['demo.pkg']);
    expect(find.text('已删除'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('平板横屏已下架卡片显示「已下架」与红色「卸载」药丸，确认后卸载', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final entry = (await tester.runAsync(
      () => _entry('demo.pkg', name: '演示源', version: '1.8.0'),
    ))!;
    late _RecordingController controller;
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(
          () => _StaticPending(
            const {},
            delisted: {'demo.pkg': _delisted('demo.pkg')},
          ),
        ),
        extensionsControllerProvider.overrideWith((ref) {
          controller = _RecordingController(ref, entry);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已下架'), findsOneWidget);
    final verText = tester.widget<Text>(find.textContaining('已下架'));
    expect(verText.style?.color, AppTokens.danger);
    expect(verText.style?.fontWeight, FontWeight.w500);
    expect(verText.data, contains('v1.8.0'));

    await tester.tap(find.text('卸载'));
    await tester.pumpAndSettle();
    expect(find.text('卸载扩展？'), findsOneWidget);
    expect(find.text('确认卸载'), findsOneWidget);
    await tester.tap(find.text('确认卸载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.removedPackages, ['demo.pkg']);
    expect(find.text('已删除'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('已下架插件即使清单里仍有同包名 release 也不显示更新药丸', (tester) async {
    final entry = (await tester.runAsync(
      () => _entry('demo.pkg', name: '演示源', version: '1.8.0'),
    ))!;
    final release = _release('demo.pkg', version: '2.0.0');
    await tester.pumpWidget(
      _buildPage([
        pluginManagerProvider.overrideWith(() => _ListManager([entry])),
        pendingUpdatesProvider.overrideWith(
          () => _StaticPending(
            {release.package: release},
            delisted: {'demo.pkg': _delisted('demo.pkg')},
          ),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已下架'), findsOneWidget);
    expect(find.textContaining('可更新'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '更新'), findsNothing);
    expect(find.text('卸载'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
