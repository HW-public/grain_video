// 架构规则门禁：分层依赖 + 结构性约束（docs/architecture.md）。
//
// 用法：dart run tool/check_imports.dart   （违规时退出码 1）
import 'dart:io';

const _packageName = 'grain_video';

/// core 层禁止出现的业务符号（保证 core 无业务依赖）。
const _coreForbiddenTokens = [
  'DownloadGateway',
  'SliverEpisodeGrid',
  'pluginManagerProvider',
];

/// 禁止在代码/文档中出现的参考 App 名（只描述自身行为）。
const _forbiddenNames = ['kazumi', 'miru', 'bilipai'];

/// 历史遗留的多公开类型文件：新文件不得再新增多公开类型。
const _multiTypeAllowlist = {
  'core/exceptions/app_exception.dart',
  'core/net/hls_playlist_server.dart',
  'core/services/app_logger.dart',
  'core/theme/predictive_back_page_transitions.dart',
  'core/widgets/app_side_rail.dart',
  'core/widgets/async_view.dart',
  'data/db/database.dart',
  'data/db/database.g.dart',
  'extension/models.dart',
  'extension/plugin_manager.dart',
  'extension/plugin_updater.dart',
  'features/downloads/providers/hls_engine.dart',
  'features/extensions/providers/extensions_providers.dart',
  'features/me/data/license_entries.dart',
  'features/player/providers/bangumi_providers.dart',
  'features/search/providers/search_providers.dart',
};

void main() {
  final lib = Directory('lib');
  if (!lib.existsSync()) {
    stderr.writeln('check_imports: lib/ not found (run from project root)');
    exit(2);
  }

  final violations = <String>[];
  final dartFiles = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  for (final file in dartFiles) {
    final rel = _normalize(file.path.substring('lib'.length + 1));
    final from = _layerOf(rel);
    final lines = file.readAsLinesSync();
    final content = file.readAsStringSync();

    if (from != null) {
      _checkImports(rel, from, lines, violations);
      if (from == 'core') _checkCoreTokens(rel, lines, violations);
      if (from.startsWith('features/')) {
        _checkFeatureFile(rel, lines, content, violations);
      }
    }
    _checkGeneral(rel, lines, content, violations);
  }

  _checkFeatureDirs(violations);
  _checkForbiddenNames(violations);
  _checkDocs(violations);

  if (violations.isEmpty) {
    stdout.writeln('check_imports: OK');
    return;
  }
  for (final v in violations) {
    stderr.writeln(v);
  }
  stderr.writeln('check_imports: ${violations.length} violation(s)');
  exit(1);
}

void _checkImports(
  String rel,
  String from,
  List<String> lines,
  List<String> violations,
) {
  for (var i = 0; i < lines.length; i++) {
    final target = _importTarget(lines[i]);
    if (target == null) continue;

    final resolved = _resolve(rel, target);
    if (resolved == null) continue; // 外部包
    final to = _layerOf(resolved);
    if (to == null) continue;

    if (!_allowed(from, to)) {
      violations.add('lib/$rel:${i + 1}: $from 不允许 import $to（$target）');
    }
  }
}

/// 通用规则：相对导入、Flutter material/cupertino 直引、命名、单公开类型。
void _checkGeneral(
  String rel,
  List<String> lines,
  String content,
  List<String> violations,
) {
  final name = rel.split('/').last;
  if (!RegExp(r'^[a-z][a-z0-9_]*(\.g)?\.dart$').hasMatch(name)) {
    violations.add('lib/$rel: 文件名必须 snake_case');
  }
  if (rel.endsWith('.g.dart')) return;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trimLeft();
    if (line.startsWith("import '") || line.startsWith('import "')) {
      final target = _importTarget(line);
      if (target != null &&
          (target.startsWith('.') || target.startsWith('../'))) {
        violations.add(
          'lib/$rel:${i + 1}: 禁止相对导入（$target），用 package:$_packageName/',
        );
      }
      if (target == 'package:flutter/material.dart' ||
          target == 'package:flutter/cupertino.dart') {
        violations.add(
          'lib/$rel:${i + 1}: 禁止直引 $target，统一用 material_ui/cupertino_ui',
        );
      }
    }
  }

  final decls = RegExp(
    r'^(?:abstract\s+|final\s+|sealed\s+|base\s+|interface\s+|mixin\s+)?(?:class|enum|mixin|extension|typedef)\s+([A-Za-z_][A-Za-z0-9_]*)',
    multiLine: true,
  ).allMatches(content).map((m) => m.group(1)!).toList();
  final publicDecls = decls.where((n) => !n.startsWith('_')).toList();
  for (final n in publicDecls) {
    if (!RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(n)) {
      violations.add('lib/$rel: 公开类型名必须是 UpperCamelCase（$n）');
    }
  }
  if (publicDecls.length > 1 && !_multiTypeAllowlist.contains(rel)) {
    violations.add('lib/$rel: 一个文件只能有一个公开类型（当前: ${publicDecls.join(', ')}）');
  }
}

void _checkCoreTokens(String rel, List<String> lines, List<String> violations) {
  for (var i = 0; i < lines.length; i++) {
    for (final token in _coreForbiddenTokens) {
      if (lines[i].contains(token)) {
        violations.add('lib/$rel:${i + 1}: core 不得引用业务符号 $token');
      }
    }
  }
}

/// feature 内规则：pages 不得直连 DB/HTTP；路由路径常量必须来自 AppRoutes。
void _checkFeatureFile(
  String rel,
  List<String> lines,
  String content,
  List<String> violations,
) {
  final parts = rel.split('/'); // features/<name>/...
  final feature = parts.length >= 2 ? parts[1] : '';
  final segment = parts.length >= 3 ? parts[2] : '';

  if (segment == 'pages') {
    final forbidden = <RegExp>[
      RegExp(r'\bdatabaseProvider\b'),
      RegExp(r'\bAppDatabase\b'),
      RegExp(r'\b\w+RepositoryProvider\b'),
      RegExp(r'package:dio/'),
      RegExp(r'\bHttpClient\b'),
    ];
    for (var i = 0; i < lines.length; i++) {
      for (final re in forbidden) {
        if (re.hasMatch(lines[i])) {
          violations.add(
            'lib/$rel:${i + 1}: 页面不得直连 DB/HTTP（${re.pattern}），走 provider',
          );
        }
      }
    }

    if (rel.endsWith('_page.dart')) {
      final pageClasses =
          RegExp(r'^class\s+([A-Za-z_][A-Za-z0-9_]*)', multiLine: true)
              .allMatches(content)
              .map((m) => m.group(1)!)
              .where((n) => !n.startsWith('_'))
              .toList();
      if (pageClasses.length != 1 || !pageClasses.single.endsWith('Page')) {
        violations.add(
          'lib/$rel: 页面文件必须且只能定义一个公开 XxxPage 类（当前: ${pageClasses.join(', ')}）',
        );
      }
    }
  }

  if (rel == 'features/$feature/routes.dart') {
    final rawConst = RegExp(
      r"static\s+const\s+String\s+\w+\s*=\s*'/",
    ).allMatches(content);
    for (final m in rawConst) {
      final line = content.substring(0, m.start).split('\n').length;
      violations.add('lib/$rel:$line: 路径常量必须引用 AppRoutes，不得写字面量');
    }
    if (!content.contains('AppRoutes.')) {
      violations.add('lib/$rel: 路由路径常量必须来自 AppRoutes');
    }
  }
}

void _checkFeatureDirs(List<String> violations) {
  final dir = Directory('lib/features');
  if (!dir.existsSync()) return;
  for (final entry in dir.listSync().whereType<Directory>()) {
    final name = _normalize(entry.path).split('/').last;
    if (!Directory('${entry.path}/pages').existsSync()) {
      violations.add('lib/features/$name: 缺少 pages/ 目录');
    }
    if (!File('${entry.path}/routes.dart').existsSync()) {
      violations.add('lib/features/$name: 缺少 routes.dart');
    }
  }
}

void _checkForbiddenNames(List<String> violations) {
  final files = <File>[];
  for (final root in ['lib', 'docs']) {
    final d = Directory(root);
    if (!d.existsSync()) continue;
    files.addAll(
      d
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') || f.path.endsWith('.md')),
    );
  }
  for (final extra in ['README.md', 'README.en.md']) {
    final f = File(extra);
    if (f.existsSync()) files.add(f);
  }
  for (final f in files) {
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final lower = lines[i].toLowerCase();
      for (final name in _forbiddenNames) {
        if (lower.contains(name)) {
          violations.add('${_normalize(f.path)}:${i + 1}: 禁止出现参考 App 名（$name）');
        }
      }
    }
  }
}

/// 文档中的相对链接与 `lib/...` 路径引用必须存在。
void _checkDocs(List<String> violations) {
  final files = <File>[];
  final docs = Directory('docs');
  if (docs.existsSync()) {
    files.addAll(
      docs
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.md')),
    );
  }
  for (final p in ['README.md', 'README.en.md', 'lib/extension/README.md']) {
    final f = File(p);
    if (f.existsSync()) files.add(f);
  }
  final pathRef = RegExp(r'`(lib/[^`\s]+\.(?:dart|md|sh|yaml))`');
  final link = RegExp(r'\]\(([^)#\s]+)(?:#[^)]*)?\)');
  for (final f in files) {
    final content = f.readAsStringSync();
    final rel = _normalize(f.path);
    final dir = f.parent.path;
    final lines = content.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final m in pathRef.allMatches(line)) {
        final path = m.group(1)!.replaceAll(RegExp(r'[.,;:]+$'), '');
        if (!File(path).existsSync() && !Directory(path).existsSync()) {
          violations.add('$rel:${i + 1}: 文档引用的路径不存在（$path）');
        }
      }
      for (final m in link.allMatches(line)) {
        final target = m.group(1)!;
        if (target.startsWith('http') || target.startsWith('mailto:')) {
          continue;
        }
        final file = File('$dir/$target');
        final d = Directory('$dir/$target');
        if (!file.existsSync() && !d.existsSync()) {
          violations.add('$rel:${i + 1}: 文档相对链接不存在（$target）');
        }
      }
    }
  }
}

String _normalize(String path) => path.replaceAll('\\', '/');

String? _importTarget(String line) {
  final t = line.trimLeft();
  if (!t.startsWith('import ')) return null;
  final m = RegExp(r'''^import\s+['"]([^'"]+)['"]''').firstMatch(t);
  return m?.group(1);
}

/// 返回 lib 相对路径（如 features/home/pages/home_page.dart）；外部包返回 null。
String? _resolve(String fromRel, String target) {
  if (target.startsWith('dart:') ||
      target.startsWith('package:flutter') ||
      target.startsWith('package:go_router') ||
      target.startsWith('package:grain_engine') ||
      (target.startsWith('package:') &&
          !target.startsWith('package:$_packageName/'))) {
    return null;
  }
  if (target.startsWith('package:$_packageName/')) {
    return _normalize(target.substring('package:$_packageName/'.length));
  }
  // 相对路径：从当前文件目录解析
  final parts = fromRel.split('/')..removeLast();
  for (final seg in target.split('/')) {
    if (seg == '.' || seg.isEmpty) continue;
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

/// 层标识：core / data / extension / `features/<name>` / app / null
String? _layerOf(String rel) {
  final seg = rel.split('/');
  if (seg.length == 1) return 'app'; // main.dart / app.dart
  switch (seg.first) {
    case 'core':
      return 'core';
    case 'data':
      return 'data';
    case 'extension':
      return 'extension';
    case 'features':
      if (seg.length >= 2) return 'features/${seg[1]}';
      return 'features';
    default:
      return null;
  }
}

bool _allowed(String from, String to) {
  if (from == 'app') return true;
  if (from == to) return true;
  if (from == 'core') return false; // core 只能 import core
  if (from == 'data') return to == 'core';
  if (from == 'extension') return to == 'core';
  if (from.startsWith('features/')) {
    if (to == 'core' || to == 'data' || to == 'extension') return true;
    return to == from; // 同 feature；跨 feature 一律禁止
  }
  return false;
}
