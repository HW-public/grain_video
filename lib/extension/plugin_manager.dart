import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grain_engine/grain_engine.dart';
import 'package:path_provider/path_provider.dart';

import 'package:grain_video/core/exceptions/app_exception.dart' as app;
import 'package:grain_video/core/services/app_logger.dart' hide LogEntry;
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/core/constants/log_tags.dart';

export 'package:grain_engine/grain_engine.dart' show LogEntry;

/// 插件管理器：装载沙箱默认全开（fuel 单次调用上限），
/// UI 层只读 [state] 与调用 [callLatest]/[callSearch]，不直接接触 wasm 文件。
///
/// 装载目录：默认应用支持目录下的 `plugins/`（不存在时空表，不报错）；
/// 可用 [load] 的 [dir] 参数指向其他目录（调试/测试）。
final pluginManagerProvider =
    NotifierProvider<PluginManager, List<PluginEntry>>(PluginManager.new);

/// 已安装插件包名集合。
///
/// 本机内容数据（观看历史/收藏/追番/下载）按它过滤展示：源已卸载的条目
/// 无法播放，隐藏优于点开报错；数据本身保留，重装同源即恢复可见。
/// 放在 extension 层：features 之间禁止互相 import，各内容页都要用它。
final installedPluginPackagesProvider = Provider<Set<String>>((ref) {
  return {for (final e in ref.watch(pluginManagerProvider)) e.info.package};
});

class PluginManager extends Notifier<List<PluginEntry>> {
  /// 已装载实例镜像。riverpod 3 禁止在 dispose 生命周期内读写 [state]，
  /// 故实例释放走本列表，状态同步由 [_sync] 维护。
  final List<PluginEntry> _live = [];

  /// 每实例在途调用计数（K-01）。
  ///
  /// worker 线程跑 guest 期间宿主 reply 事件必须送达；此刻 `dispose()`
  /// 会取消 host-call 订阅 → worker 永远等不到 reply、实例锁不释放 →
  /// 该实例后续调用全部永久挂起，并连累 frb 线程池。
  /// dispose 前先等计数归零（键取 [PluginEntry]，实例即唯一身份）。
  final Map<PluginEntry, int> _inflight = {};

  /// 各实例空闲通知：计数归零时 complete 并移除。
  final Map<PluginEntry, Completer<void>> _idle = {};

  @override
  List<PluginEntry> build() {
    ref.onDispose(() {
      for (final e in _live) {
        e.provider.dispose();
      }
      _live.clear();
    });
    // 启动即扫描安装目录：应用重启后插件直接生效，
    // 无需先进扩展页点刷新（装载失败不致命，如测试环境无 path_provider 实现）。
    Future<void>.microtask(() async {
      try {
        await load();
      } on Object catch (e) {
        // L2：保持空表，扩展页手动刷新可重试，留痕。
        AppLogger.w(LogTag.plugin, 'startup load failed', e);
      }
    });
    return const [];
  }

  void _sync(List<PluginEntry> next) {
    state = next;
    _live
      ..clear()
      ..addAll(next);
  }

  /// 等在途调用归零；超时也放行（卡住比泄漏更糟：引擎侧 dispose 已
  /// 不会阻塞，最坏是本条调用拿不到结果）。并发等待共享同一个 completer。
  /// 已从 [_inflight] 消失（dispose 过的旧实例）立即返回。
  Future<void> _waitIdle(
    PluginEntry e, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_inflight.containsKey(e)) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        AppLogger.w(
          LogTag.plugin,
          'dispose wait timeout (${timeout.inSeconds}s): ${e.info.package}',
        );
        return;
      }
      final done = _idle.putIfAbsent(e, Completer<void>.new).future;
      try {
        await done.timeout(remaining);
      } on TimeoutException {
        AppLogger.w(
          LogTag.plugin,
          'dispose wait timeout (${timeout.inSeconds}s): ${e.info.package}',
        );
        return;
      }
    }
  }

  void _enterInflight(PluginEntry e) {
    _inflight.update(e, (n) => n + 1, ifAbsent: () => 1);
  }

  void _exitInflight(PluginEntry e) {
    // 键不存在说明计数已被 `_disposeAllIdle` 清空（实例已释放）：直接返回。
    // 不能默认成 1——那会把「enter/exit 不配对」这类 bug 静默掩盖。
    final current = _inflight[e];
    if (current == null) return;
    final left = current - 1;
    if (left > 0) {
      _inflight[e] = left;
      return;
    }
    _inflight.remove(e);
    _idle.remove(e)?.complete();
  }

  /// 单实例线性内存上限（16 MiB，与引擎默认一致）。
  /// 插件 metadata 声明了 `maxMemoryBytes` 时引擎以声明值为准。
  static const int _maxPluginMemoryBytes = 16 << 20;

  /// 最近一次 [load] 中装载失败的插件数：扩展页刷新后据此提示
  /// （坏插件不能只从列表里静默消失）。
  ///
  /// 用 [ValueNotifier] 而不是普通字段：全部装载失败时插件表仍是空表，
  /// 状态相等不会触发重建，失败数必须自有一条通知通道。
  final ValueNotifier<int> loadFailureCount = ValueNotifier(0);

  int get lastLoadFailures => loadFailureCount.value;

  /// 在途装载：并发调用复用同一次。
  ///
  /// [build] 的启动微任务与 `main.dart` 启动页预取会同时触发 `load()`。
  /// 两次交叉执行时，一个的 [disposeAll] 会拆掉另一个正在实例化的插件，
  /// wasmtime 的 epoch 线程随之失去 Dart isolate，原生层直接 abort
  /// （真机 2026-12-13：`Cannot invoke native callback outside an isolate`）。
  Future<void>? _loading;

  /// 装载目录中的全部插件（`.wasm` 沙箱插件 + `.json` 声明式规则源，
  /// 替换当前已装载的）。
  /// 单个插件失败（非法文件/trap/超时）不影响其余插件。
  Future<void> load({Directory? dir}) {
    return _loading ??= _load(dir).whenComplete(() {
      _loading = null;
    });
  }

  Future<void> _load(Directory? dir) async {
    final d = dir ?? await _defaultDir();
    if (!await d.exists()) {
      // 无插件目录 = 全部卸载：同样要等在途调用（并发等待，不串行叠加）。
      await _disposeAllIdle();
      loadFailureCount.value = 0;
      _sync(const []);
      return;
    }
    // K-01：reload 会重装全部实例，必须等在途调用结束再拆。
    // 已有的 `_loading` 去重保证并发 load 共用同一次，不会把这个等待放大。
    await _disposeAllIdle();

    final files = await d
        .list()
        .where(
          (f) =>
              f is File &&
              (f.path.endsWith('.wasm') || f.path.endsWith('.json')),
        )
        .cast<File>()
        .toList();
    // 并发装载：插件多时启动不再线性变慢（每个插件独立 WASM 实例，
    // 互不共享状态）；单插件失败跳过不影响其余（L2 留痕）。
    var failures = 0;
    final loaded = await Future.wait([
      for (final f in files)
        PluginEntry.load(f.path).then<PluginEntry?>((e) => e).catchError((
          Object e,
        ) {
          failures++;
          AppLogger.w(LogTag.plugin, 'load failed: ${f.path}', e);
          return null;
        }),
    ]);
    loadFailureCount.value = failures;
    _sync([
      for (final e in loaded)
        if (e != null) e,
    ]);
    // 成功装载也要留痕：首页「只加载到一个扩展」这类问题，先要能分清是
    // 「没装够」还是「装了但调用失败」。
    AppLogger.i(
      LogTag.plugin,
      'loaded ${files.length - failures}/${files.length}: '
      '${state.map((e) => e.info.package).join(', ')}',
    );
  }

  Future<Directory> _defaultDir() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}${Platform.pathSeparator}plugins');
  }

  /// 插件安装目录（不存在则创建）。
  Future<Directory> ensurePluginDir() async {
    final d = await _defaultDir();
    await d.create(recursive: true);
    return d;
  }

  /// 导入插件：读取文件字节后走 [installBytes]（安全替换语义）。
  Future<PluginEntry> importPlugin(File wasmFile, {Directory? dir}) async {
    if (!await wasmFile.absolute.exists()) {
      throw ArgumentError('插件文件不存在: ${wasmFile.path}');
    }
    final bytes = await wasmFile.readAsBytes();
    return installBytes(
      bytes,
      fileName: wasmFile.uri.pathSegments.last,
      dir: dir,
    );
  }

  /// 安装文件名白名单：只接受纯文件名（无路径分隔符、无 `..`），
  /// 且必须是 `.wasm` 或声明式规则 `.json`。清单里的 `file` 字段
  /// 参与拼接安装路径，必须在这里拦死路径穿越。
  static final RegExp _safeFileName = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]{0,126}\.(wasm|json)$',
  );

  static bool isSafeFileName(String name) =>
      name.isNotEmpty && !name.contains('..') && _safeFileName.hasMatch(name);

  /// 以字节安装/更新插件（导入与在线更新共用）。
  ///
  /// 安全替换：写 `.tmp` → 换入正式文件（旧文件先改 `.bak`）→ 装载验证
  /// 正式文件 → 成功删 `.bak`；装载失败则删新文件、`.bak` 还原旧文件，
  /// **旧文件与旧实例保持可用**。文件名决定安装位置（同名即更新）。
  Future<PluginEntry> installBytes(
    List<int> bytes, {
    required String fileName,
    Directory? dir,
  }) async {
    if (!isSafeFileName(fileName)) {
      throw ArgumentError.value(fileName, 'fileName', '非法插件文件名');
    }
    final d = dir ?? await ensurePluginDir();
    await d.create(recursive: true);
    final sep = Platform.pathSeparator;
    final finalFile = File('${d.path}$sep$fileName');
    final tmp = File('${finalFile.path}.tmp');
    final bak = File('${finalFile.path}.bak');

    await tmp.writeAsBytes(bytes, flush: true);

    // 旧文件移开（保留回滚源）。
    if (await finalFile.exists()) {
      if (await bak.exists()) await bak.delete();
      await finalFile.rename(bak.path);
    }
    await tmp.rename(finalFile.path);

    late PluginEntry entry;
    try {
      entry = await PluginEntry.load(finalFile.path);
    } catch (_) {
      // 回滚：新文件作废，旧文件还原。
      if (await finalFile.exists()) await finalFile.delete();
      if (await bak.exists()) await bak.rename(finalFile.path);
      rethrow;
    }
    if (await bak.exists()) await bak.delete();

    final oldIndex = state.indexWhere(
      (e) => e.info.sourcePath == entry.info.sourcePath,
    );
    if (oldIndex >= 0) {
      final old = state[oldIndex];
      // K-01：旧实例可能仍在 worker 上跑 guest，dispose 会丢 host reply
      // 事件并永久卡死该实例（进而耗尽 frb 线程池）。先等在途调用结束。
      await _waitIdle(old);
      old.provider.dispose();
      _sync([
        for (var i = 0; i < state.length; i++)
          if (i == oldIndex) entry else state[i],
      ]);
    } else {
      _sync([...state, entry]);
    }
    return entry;
  }

  /// 卸载插件：释放实例并从安装目录删除文件。
  Future<void> removePlugin(PluginEntry entry) async {
    // K-01：同 installBytes，dispose 前等在途调用结束。
    await _waitIdle(entry);
    entry.provider.dispose();
    _sync(state.where((e) => e != entry).toList());
    final f = File(entry.info.sourcePath);
    if (await f.exists()) await f.delete();
  }

  /// 重新扫描安装目录（等价于 [load] 无参默认行为）。
  Future<void> reload() => load();

  /// 卸载并释放全部插件实例（reload 内部路径）。
  ///
  /// 并发等待所有实例 idle 后再统一 dispose；`_disposeAllIdle` 的等待不串行
  /// 叠加，启动装载不会退化成逐个 30s 串行。保留同步版供 `_sync` 之外调用。
  Future<void> _disposeAllIdle() async {
    final entries = state;
    if (entries.isNotEmpty) {
      await Future.wait(entries.map(_waitIdle));
    }
    for (final e in entries) {
      e.provider.dispose();
    }
    _inflight.clear();
    _idle.clear();
    _sync(const []);
  }

  /// 同步卸载（无在途等待）：仅限确定没有在途调用的场景（如容器销毁）。
  /// 正常卸载路径请走 [removePlugin] / [reload]。
  void disposeAll() {
    for (final e in state) {
      e.provider.dispose();
    }
    _inflight.clear();
    _idle.clear();
    _sync(const []);
  }

  /// 指定插件的日志环（guest + 宿主事件统一时间线）。
  /// 声明式规则源没有沙箱日志，返回空表。
  List<LogEntry> logsOf(PluginEntry entry) => entry.logs;

  /// 插件调用默认预算：用户点击路径（详情/起播/搜索）留给慢源足够时间。
  /// 后台路径（首页 latest 合并、追更刷新、预载下一集）用
  /// [backgroundTimeout]，比默认短但不能太短。
  static const Duration defaultTimeout = Duration(seconds: 30);

  /// 后台调用预算（首页合并 / 追更刷新 / 预载下一集）。
  ///
  /// 实测 360zy 在桌面网络稳态就要 2.8~6.6s（不是冷启动开销），
  /// 10s 在移动网络下会误杀正常调用；15s 兼顾「后台别占太久」与
  /// 「慢源不至于白失败」。真正卡死的由 epoch 中断在 budget×1.2 兜底。
  static const Duration backgroundTimeout = Duration(seconds: 15);

  /// epoch 预算不在这里按次设置。
  ///
  /// `setGuestCallBudget` 走 frb 的 **同步** FFI，且引擎侧要拿实例锁；
  /// 当同一实例正在 worker 线程上跑 guest 调用（`callLatest` 与
  /// `callSearch` 并发，如首页多源 + 源主页）时，主 isolate 调它会一直等锁
  /// —— 真机 2026-12-13 表现为点按 5s 无响应、系统弹「应用无响应」(ANR)，
  /// 主线程栈停在 `grain_wasm_instance_id_set_epoch_deadline_ticks`。
  ///
  /// 引擎在 `instantiate` 时已把每实例预算设为默认 30s，并在 Rust 侧每次
  /// `call_guest` 进入时用 store 内保存的值刷新 deadline；单次调用的时间
  /// 上限由 `pump` 的 [timeout] 参数在 Dart 侧保证。因此无需逐次下发。

  /// 调 latest；插件域异常在边界统一转成应用异常体系。
  /// 大响应（>64KB）的 JSON 解码走后台 isolate，主线程只做轻量映射。
  Future<List<BangumiItem>> callLatest(
    PluginEntry entry,
    int page, {
    Duration timeout = defaultTimeout,
  }) async {
    return _guard(entry, 'callLatest', () async {
      final raw = await entry.provider.callLatest(page, timeout: timeout);
      return BangumiItem.parseJson(await decodePluginJsonAsync(raw));
    });
  }

  Future<List<BangumiItem>> callSearch(
    PluginEntry entry,
    String keyword, {
    Duration timeout = defaultTimeout,
  }) async {
    return _guard(entry, 'callSearch', () async {
      final raw = await entry.provider.callSearch(keyword, timeout: timeout);
      return BangumiItem.parseJson(await decodePluginJsonAsync(raw));
    });
  }

  /// 条目详情（插件未实现 detail 时抛 AbiError）。
  Future<BangumiDetail?> callDetail(
    PluginEntry entry,
    String url, {
    Duration timeout = defaultTimeout,
  }) async {
    return _guard(entry, 'callDetail', () async {
      final raw = await entry.provider.callDetail(url, timeout: timeout);
      return BangumiDetail.parse(raw);
    });
  }

  /// 解析播放直链（插件未实现 watch 时抛 AbiError）。
  Future<StreamInfo?> callWatch(
    PluginEntry entry,
    String url, {
    Duration timeout = defaultTimeout,
  }) async {
    return _guard(entry, 'callWatch', () async {
      final raw = await entry.provider.callWatch(url, timeout: timeout);
      return StreamInfo.parse(raw);
    });
  }

  /// 插件域异常 → 应用异常体系（UI 只用 friendlyError，不再按字符串猜类型）。
  /// 同时在途计数 +1/-1：dispose 前 [_waitIdle] 据此等在途 worker 调用结束。
  Future<T> _guard<T>(
    PluginEntry entry,
    String op,
    Future<T> Function() run,
  ) async {
    _enterInflight(entry);
    try {
      return await run();
    } on GrainException catch (e) {
      AppLogger.w(LogTag.plugin, '$op failed: ${entry.info.package}', e);
      throw _mapGrainException(e);
    } on PluginException catch (e) {
      // 引擎兼容层的旧式错误（v0 错误信封）。
      AppLogger.w(
        LogTag.plugin,
        '$op failed (legacy): ${entry.info.package}',
        e,
      );
      throw app.PluginRuntimeException(e.message, e);
    } on FormatException catch (e) {
      AppLogger.w(LogTag.plugin, '$op bad payload: ${entry.info.package}', e);
      throw app.PluginRuntimeException(e.message, e);
    } on app.AppException {
      // 已是应用异常体系（理论上不会从引擎逃出）：保持原类型。
      rethrow;
    } on Object catch (e) {
      // 兜底：非信封 trap / 宿主异常（引擎只保证自己的 GrainException
      // 类型化）。必须在边界定性为插件域异常，否则会逃到
      // AppException.wrap 的消息特征归类（含 "timeout" 的插件消息
      // 会被误判成 NetworkException）。
      AppLogger.w(
        LogTag.plugin,
        '$op failed (untyped): ${entry.info.package}',
        e,
      );
      throw app.PluginRuntimeException('$e', e);
    } finally {
      _exitInflight(entry);
    }
  }

  app.AppException _mapGrainException(GrainException e) => switch (e) {
    TimeoutError() => app.PluginTimeoutException(e.message, e),
    SandboxError() => app.PluginRuntimeException(e.message, e),
    AbiError() => app.PluginRuntimeException(e.message, e),
    PluginLogicError() => app.PluginRuntimeException(e.message, e),
    // v1.1.0 新增：权限拒绝（插件 metadata.permissions 未覆盖目标 host）。
    PermissionError() => app.PluginPermissionException(e.message, e),
    CapabilityError(:final httpStatus) =>
      httpStatus != null && httpStatus >= 400
          ? app.SourceException(e.message, e)
          : app.NetworkException(e.message, e),
    // 熔断（circuit_open）在引擎里没从 barrel 导出；按 code 匹配。
    GrainException(code: 'circuit_open') => app.PluginCircuitOpenException(
      e.message,
      e,
    ),
    _ => app.PluginRuntimeException(e.message, e),
  };
}

/// 已装载插件条目：统一源接口 + 元数据视图。
///
/// 底层可以是 WASM 沙箱插件（[GrainPlugin]）或声明式 JSON 规则源
/// （[RuleSource]），调用方只面向引擎的 [SourceProvider]。
class PluginEntry {
  PluginEntry._({required this.provider, required this.info});

  static Future<PluginEntry> load(String path) async {
    final SourceProvider provider;
    if (path.toLowerCase().endsWith('.json')) {
      provider = await RuleSource.load(path);
    } else {
      provider = await GrainPlugin.instantiate(
        path,
        // 死循环防护由 epoch 中断（按墙钟）承担，不再开 fuel 指令计量：
        // 三个 ABI 均为 wasmtime 51（armv7 走 Pulley），epoch 全覆盖，
        // 省下 fuel 计数的约 8% 指令开销。
        epochInterruption: true,
        // 单实例线性内存上限：插件 metadata 声明时引擎自动生效，
        // 这里显式给同值兜底（未声明也不会无上限）。
        maxMemoryBytes: PluginManager._maxPluginMemoryBytes,
      );
    }
    return PluginEntry._(
      provider: provider,
      info: PluginInfo.fromMetadata(path, provider.metadata),
    );
  }

  final SourceProvider provider;
  final PluginInfo info;

  /// 沙箱日志环（仅 WASM 插件有；规则源返回空表）。
  List<LogEntry> get logs {
    final p = provider;
    return p is GrainPlugin ? p.logs : const [];
  }

  /// 类型过滤辅助（bangumi / manga ……）。
  bool get isBangumi => info.type == 'bangumi';
}
