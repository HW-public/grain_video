import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/extension/delisted_plugin.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_manifest.dart';
import 'package:grain_video/extension/plugin_release.dart';
import 'package:grain_video/features/extensions/pages/extensions_repo_page.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';
import 'package:grain_video/features/extensions/providers/manifest_update_state.dart';
import 'package:grain_video/features/extensions/providers/pending_updates_notifier.dart';
import 'package:grain_video/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

class _FakeManager extends PluginManager {
  _FakeManager(this.entries);

  final List<PluginEntry> entries;

  @override
  List<PluginEntry> build() => entries;
}

class _FakePending extends PendingUpdatesNotifier {
  _FakePending(this.initial);

  final Map<String, PluginRelease> initial;

  @override
  ManifestUpdateState build() => ManifestUpdateState(pending: initial);

  @override
  Future<bool> refresh() async => true;
}

class _FakeController extends ExtensionsController {
  _FakeController(super.ref);

  final List<String> installed = [];

  @override
  Future<PluginEntry> install(PluginRelease release) async {
    installed.add(release.package);
    throw StateError('fake install failure');
  }
}

PluginRelease _release(
  String pkg, {
  String? name,
  String version = '1.2.0',
  String site = '',
}) => PluginRelease(
  package: pkg,
  name: name ?? pkg,
  version: version,
  file: '$pkg.wasm',
  url: 'https://example.com/$pkg.wasm',
  sha256: 'aa',
  signature: 'bb',
  site: site,
);

Future<PluginEntry> _entry(String package, {String name = '演示源'}) async {
  final dir = await Directory.systemTemp.createTemp('grain_repo_entry_');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/plugin.json');
  await file.writeAsString(
    jsonEncode({
      'schema': 1,
      'id': package,
      'name': name,
      'version': '1.0.0',
      'package': package,
      'type': 'bangumi',
      'lang': 'zh',
      'base': 'https://example.com',
    }),
  );
  return PluginEntry.load(file.path);
}

Widget _buildApp(List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: buildAppRouter(initialLocation: AppRoutes.extensionsRepo),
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
    ),
  );
}

void main() {
  testWidgets('repo page lists releases with status pills and search filter', (
    tester,
  ) async {
    final installed = (await tester.runAsync(
      () => _entry('demo.pkg', name: '演示源'),
    ))!;
    final releases = [
      _release('demo.pkg', name: '演示源', version: '1.2.0', site: 'demo.com'),
      _release('other.pkg', name: '另一个源', version: '2.0.0', site: 'other.com'),
    ];
    final pending = {'demo.pkg': releases.first};
    await tester.pumpWidget(
      _buildApp([
        pluginManagerProvider.overrideWith(() => _FakeManager([installed])),
        repoManifestProvider.overrideWith(
          (ref) async => PluginManifest(releases: releases),
        ),
        pendingUpdatesProvider.overrideWith(() => _FakePending(pending)),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ExtensionsRepoPage), findsOneWidget);
    expect(find.text('扩展仓库'), findsOneWidget);
    expect(find.text('演示源'), findsOneWidget);
    expect(find.text('另一个源'), findsOneWidget);
    expect(find.text('demo.com · v1.2.0'), findsOneWidget);
    // 已安装且有待更新 → 显示「更新」；未安装 → 「安装」。
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('安装'), findsOneWidget);

    // 搜索按名称过滤（实时生效，无需提交）。
    await tester.enterText(find.byType(TextField), '另一个');
    await tester.pumpAndSettle();
    expect(find.text('另一个源'), findsOneWidget);
    expect(find.text('演示源'), findsNothing);

    // 点清除 × 恢复完整列表。
    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pumpAndSettle();
    expect(find.text('演示源'), findsOneWidget);

    // 无匹配关键词显示仓库空态。
    await tester.enterText(find.byType(TextField), '不存在的名称');
    await tester.pumpAndSettle();
    expect(find.text('仓库暂无可用扩展'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('repo page shows empty state when manifest has no releases', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp([
        pluginManagerProvider.overrideWith(() => _FakeManager(const [])),
        repoManifestProvider.overrideWith(
          (ref) async => const PluginManifest(),
        ),
        pendingUpdatesProvider.overrideWith(() => _FakePending(const {})),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('仓库暂无可用扩展'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('repo page install failure shows error toast', (tester) async {
    final releases = [_release('demo.pkg', name: '演示源')];
    late _FakeController controller;
    await tester.pumpWidget(
      _buildApp([
        pluginManagerProvider.overrideWith(() => _FakeManager(const [])),
        repoManifestProvider.overrideWith(
          (ref) async => PluginManifest(releases: releases),
        ),
        pendingUpdatesProvider.overrideWith(() => _FakePending(const {})),
        extensionsControllerProvider.overrideWith((ref) {
          controller = _FakeController(ref);
          return controller;
        }),
      ]),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.installed, ['demo.pkg']);
    expect(find.textContaining('更新失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 按设计稿使用居中搜索框与双列 76 高卡片', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final releases = [
      _release('demo.pkg', name: '演示源', version: '1.2.0', site: 'demo.com'),
      _release('other.pkg', name: '另一个源', version: '2.0.0', site: 'other.com'),
      _release('third.pkg', name: '第三个源', version: '1.0.0', site: 'third.com'),
    ];
    await tester.pumpWidget(
      _buildApp([
        pluginManagerProvider.overrideWith(() => _FakeManager(const [])),
        repoManifestProvider.overrideWith(
          (ref) async => PluginManifest(releases: releases),
        ),
        pendingUpdatesProvider.overrideWith(() => _FakePending(const {})),
      ]),
    );
    await tester.pumpAndSettle();

    // 搜索框 720×44 居中，左右留白 (1194-720)/2 = 237。
    final searchBox = find
        .ancestor(of: find.byType(TextField), matching: find.byType(Container))
        .first;
    expect(tester.getSize(searchBox), const Size(720, 44));
    expect(tester.getTopLeft(searchBox).dx, closeTo(237, 0.5));

    final left1 = tester.getTopLeft(find.text('演示源'));
    final right1 = tester.getTopLeft(find.text('另一个源'));
    final left2 = tester.getTopLeft(find.text('第三个源'));
    // 卡内边距 16 + 图标 40 + 间距 16 = 72；左右列 x 起点 24 / 609。
    expect(left1.dx, closeTo(96, 0.5));
    expect(right1.dx, closeTo(681, 0.5));
    expect(right1.dy, closeTo(left1.dy, 0.5));
    // 行距：76 卡高 + 12 间隔 = 88。
    expect(left2.dx, closeTo(96, 0.5));
    expect(left2.dy - left1.dy, closeTo(88, 0.5));

    await tester.enterText(find.byType(TextField), '第三个');
    await tester.pumpAndSettle();
    expect(find.text('演示源'), findsNothing);
    expect(find.text('第三个源'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('已下架插件不出现在扩展仓库列表', (tester) async {
    final releases = [
      _release('demo.pkg', name: '演示源', version: '1.2.0', site: 'demo.com'),
      _release('old.pkg', name: '旧插件', version: '1.0.0', site: 'old.com'),
    ];
    await tester.pumpWidget(
      _buildApp([
        pluginManagerProvider.overrideWith(() => _FakeManager(const [])),
        repoManifestProvider.overrideWith(
          (ref) async => PluginManifest(
            releases: releases,
            delisted: const [DelistedPlugin(package: 'old.pkg', name: '旧插件')],
          ),
        ),
        pendingUpdatesProvider.overrideWith(() => _FakePending(const {})),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('演示源'), findsOneWidget);
    expect(find.text('旧插件'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
