import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_updater.dart';
import 'package:grain_video/features/extensions/providers/extensions_providers.dart';

/// 假管理器：不扫目录（真实实现会在 build 里读 path_provider，测试环境不可用）。
class _FakeManager extends PluginManager {
  @override
  List<PluginEntry> build() => const [];
}

/// 假 updater：installOrUpdate 挂起在外部 Completer 上，用于观察并发行为。
class _FakeUpdater extends PluginUpdater {
  _FakeUpdater(this.pending);

  final Completer<PluginEntry> pending;
  int calls = 0;

  @override
  Future<PluginEntry> installOrUpdate(
    PluginManager manager,
    PluginRelease release, {
    Directory? dir,
    Duration? timeout,
  }) {
    calls++;
    return pending.future;
  }
}

PluginRelease _release(String pkg) => PluginRelease(
  package: pkg,
  name: pkg,
  version: '1.0.1',
  file: '$pkg.wasm',
  url: 'https://example.com/$pkg.wasm',
  sha256: 'x',
  signature: 'y',
);

void main() {
  test('同一包名并发安装只触发一次下载', () async {
    final pending = Completer<PluginEntry>();
    final fake = _FakeUpdater(pending);
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(_FakeManager.new),
        extensionsControllerProvider.overrideWith(
          (ref) => ExtensionsController(ref, updater: () => fake),
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(extensionsControllerProvider);

    final a = controller.install(_release('a.ts'));
    final b = controller.install(_release('a.ts'));
    expect(identical(a, b), isTrue, reason: '在途请求必须复用同一个 Future');
    expect(fake.calls, 1);

    // 不同包名各自独立。
    final c = controller.install(_release('b.ts'));
    expect(identical(a, c), isFalse, reason: '不同包名不能互相复用');
    expect(fake.calls, 2);

    // 共享 Future 出错时三个引用都会带错，先全部挂上处理器，避免未处理
    // 异步异常挂住测试进程。
    final drained = <Future<void>>[
      a.then((_) {}, onError: (_) {}),
      b.then((_) {}, onError: (_) {}),
      c.then((_) {}, onError: (_) {}),
    ];
    pending.completeError(StateError('stop'));
    await Future.wait(drained);
    await expectLater(a, throwsStateError);

    // 失败结束也要清掉在途表，否则重试会被永久卡住。
    final retry = controller.install(_release('a.ts'));
    await expectLater(retry, throwsStateError);
    expect(fake.calls, 3, reason: '清理后应重新发起');
  });
}
