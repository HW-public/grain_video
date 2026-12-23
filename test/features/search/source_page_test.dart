import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/search/pages/source_page.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';

class _FakeManager extends PluginManager {
  _FakeManager(this.entries, {this.latest, this.search});

  final List<PluginEntry> entries;
  final List<BangumiItem> Function(int page)? latest;
  final List<BangumiItem> Function(String keyword)? search;

  @override
  List<PluginEntry> build() => entries;

  @override
  Future<List<BangumiItem>> callLatest(
    PluginEntry entry,
    int page, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    return latest?.call(page) ?? const [];
  }

  @override
  Future<List<BangumiItem>> callSearch(
    PluginEntry entry,
    String keyword, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    return search?.call(keyword) ?? const [];
  }
}

Future<PluginEntry> _entry(String package, {String name = '演示源'}) async {
  final dir = await Directory.systemTemp.createTemp('grain_source_entry_');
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

BangumiItem _item(String title) =>
    BangumiItem.fromJson({'cover': '', 'title': title, 'url': 'u/$title'})!;

Widget _buildApp({required String package, required PluginManager manager}) {
  return ProviderScope(
    overrides: [pluginManagerProvider.overrideWith(() => manager)],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: SourcePage(package: package),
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
  testWidgets('source page shows empty state for unknown plugin', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp(package: 'missing.pkg', manager: _FakeManager(const [])),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SourcePage), findsOneWidget);
    expect(find.text('missing.pkg'), findsWidgets);
    expect(find.byType(EmptyState), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source page lists latest items and filters via search', (
    tester,
  ) async {
    final entry = (await tester.runAsync(
      () => _entry('demo.pkg', name: '演示源'),
    ))!;
    await tester.pumpWidget(
      _buildApp(
        package: 'demo.pkg',
        manager: _FakeManager(
          [entry],
          latest: (page) => page == 1 ? [_item('最新一'), _item('最新二')] : const [],
          search: (keyword) => keyword == '命中' ? [_item('搜索结果')] : const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('演示源'), findsOneWidget);
    expect(find.text('最新一'), findsOneWidget);
    expect(find.text('最新二'), findsOneWidget);
    expect(find.textContaining('在「演示源」中搜索'), findsOneWidget);

    // 提交关键词：切换到单源搜索结果。
    await tester.enterText(find.byType(TextField), '命中');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('最新一'), findsNothing);

    // 无结果关键词显示空态。
    await tester.enterText(find.byType(TextField), '无结果');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('「无结果」没有结果'), findsOneWidget);

    // 点清除 × 回到该源最新流。
    await tester.tap(find.byIcon(Icons.cancel));
    await tester.pumpAndSettle();
    expect(find.text('最新一'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
