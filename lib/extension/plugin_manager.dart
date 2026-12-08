import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grain_engine/grain_engine.dart';
import 'package:path_provider/path_provider.dart';

import '../core/exceptions/app_exception.dart' as app;
import '../core/services/app_logger.dart' hide LogEntry;
import 'models.dart';

export 'package:grain_engine/grain_engine.dart' show LogEntry;

/// 插件管理器：装载沙箱默认全开（fuel 单次调用上限），
/// UI 层只读 [state] 与调用 [callLatest]/[callSearch]，不直接接触 wasm 文件。
///
/// 装载目录：默认应用支持目录下的 `plugins/`（不存在时空表，不报错）；
/// 可用 [load] 的 [dir] 参数指向其他目录（调试/测试）。
final pluginManagerProvider =
    NotifierProvider<PluginManager, List<PluginEntry>>(PluginManager.new);

class PluginManager extends Notifier<List<PluginEntry>> {
  /// 已装载实例镜像。riverpod 3 禁止在 dispose 生命周期内读写 [state]，
  /// 故实例释放走本列表，状态同步由 [_sync] 维护。
  final List<PluginEntry> _live = [];

  @override
  List<PluginEntry> build() {
    ref.onDispose(() {
      for (final e in _live) {
        e.plugin.dispose();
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
        AppLogger.w('plugin', 'startup load failed', e);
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

  /// 单次调用燃料预算（指令计数）。
  ///
  /// v1.1.0 起死循环的第一道防线是 [epochInterruption]（按墙钟，见 load），
  /// fuel 退为**防御纵深**：指令计数独立于 ticker 线程，ticker 失效时仍能
  /// 兜住无限烧 CPU。实测开销约 8%（450ms → 489ms 最快样本），相对真实
  /// 调用（2.7~8.8s）只占 1.4%，值得保留。
  ///
  /// 预算值：100k 实测不够（bili-wbi latest 即 trap），100M 给足余量，
  /// 纯计算死循环约 7 秒内被掐。
  static const int _perCallFuel = 100000000;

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

  /// 装载目录中的全部 .wasm 插件（替换当前已装载的）。
  /// 单个插件失败（非法文件/trap/超时）不影响其余插件。
  Future<void> load({Directory? dir}) async {
    final d = dir ?? await _defaultDir();
    if (!await d.exists()) {
      loadFailureCount.value = 0;
      _sync(const []);
      return;
    }
    disposeAll();

    final files = await d
        .list()
        .where((f) => f is File && f.path.endsWith('.wasm'))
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
          AppLogger.w('plugin', 'load failed: ${f.path}', e);
          return null;
        }),
    ]);
    loadFailureCount.value = failures;
    _sync([
      for (final e in loaded)
        if (e != null) e,
    ]);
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
      state[oldIndex].plugin.dispose();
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
    entry.plugin.dispose();
    _sync(state.where((e) => e != entry).toList());
    final f = File(entry.info.sourcePath);
    if (await f.exists()) await f.delete();
  }

  /// 重新扫描安装目录（等价于 [load] 无参默认行为）。
  Future<void> reload() => load();

  /// 卸载并释放全部插件实例。
  void disposeAll() {
    for (final e in state) {
      e.plugin.dispose();
    }
    _sync(const []);
  }

  /// 指定插件的日志环（guest + 宿主事件统一时间线）。
  List<LogEntry> logsOf(PluginEntry entry) => entry.plugin.logs;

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

  /// 让引擎的 epoch 预算与本次调用预算对齐（+20% 余量）。
  ///
  /// 引擎的 epoch 中断按墙钟 trap 死循环 guest，默认 30s。若 App 侧传了
  /// 更紧的 10s（后台路径）而脉冲仍按 30s，慢插件会白占 20s。这里在每次
  /// 调用前把预算压到与 timeout 一致——留 20% 余量，保证正常插件不会因为
  /// 「墙钟比耗时略紧」被误杀，真正的死循环仍在预算附近被掐。
  void _applyCallBudget(PluginEntry entry, Duration timeout) {
    final budget = timeout * 1.2;
    try {
      entry.plugin.setGuestCallBudget(budget);
    } on Object {
      // 未启用 epoch 中断或实例已释放：静默跳过（不影响本次调用）。
    }
  }

  /// 调 latest；插件域异常在边界统一转成应用异常体系。
  Future<List<BangumiItem>> callLatest(
    PluginEntry entry,
    int page, {
    Duration timeout = defaultTimeout,
  }) async {
    _applyCallBudget(entry, timeout);
    return _guard(entry, 'callLatest', () async {
      final raw = await entry.plugin.callLatest(page, timeout: timeout);
      return BangumiItem.parseList(raw);
    });
  }

  Future<List<BangumiItem>> callSearch(
    PluginEntry entry,
    String keyword, {
    Duration timeout = defaultTimeout,
  }) async {
    _applyCallBudget(entry, timeout);
    return _guard(entry, 'callSearch', () async {
      final raw = await entry.plugin.callSearch(keyword, timeout: timeout);
      return BangumiItem.parseList(raw);
    });
  }

  /// 条目详情（插件未实现 detail 时抛 AbiError）。
  Future<BangumiDetail?> callDetail(
    PluginEntry entry,
    String url, {
    Duration timeout = defaultTimeout,
  }) async {
    _applyCallBudget(entry, timeout);
    return _guard(entry, 'callDetail', () async {
      final raw = await entry.plugin.callDetail(url, timeout: timeout);
      return BangumiDetail.parse(raw);
    });
  }

  /// 解析播放直链（插件未实现 watch 时抛 AbiError）。
  Future<StreamInfo?> callWatch(
    PluginEntry entry,
    String url, {
    Duration timeout = defaultTimeout,
  }) async {
    _applyCallBudget(entry, timeout);
    return _guard(entry, 'callWatch', () async {
      final raw = await entry.plugin.callWatch(url, timeout: timeout);
      return StreamInfo.parse(raw);
    });
  }

  /// 插件域异常 → 应用异常体系（UI 只用 friendlyError，不再按字符串猜类型）。
  Future<T> _guard<T>(
    PluginEntry entry,
    String op,
    Future<T> Function() run,
  ) async {
    try {
      return await run();
    } on GrainException catch (e) {
      AppLogger.w('plugin', '$op failed: ${entry.info.package}', e);
      throw _mapGrainException(e);
    } on PluginException catch (e) {
      // 引擎兼容层的旧式错误（v0 错误信封）。
      AppLogger.w('plugin', '$op failed (legacy): ${entry.info.package}', e);
      throw app.PluginRuntimeException(e.message, e);
    } on FormatException catch (e) {
      AppLogger.w('plugin', '$op bad payload: ${entry.info.package}', e);
      throw app.PluginRuntimeException(e.message, e);
    } on app.AppException {
      // 已是应用异常体系（理论上不会从引擎逃出）：保持原类型。
      rethrow;
    } on Object catch (e) {
      // 兜底：非信封 trap / 宿主异常（引擎只保证自己的 GrainException
      // 类型化）。必须在边界定性为插件域异常，否则会逃到
      // AppException.wrap 的消息特征归类（含 "timeout" 的插件消息
      // 会被误判成 NetworkException）。
      AppLogger.w('plugin', '$op failed (untyped): ${entry.info.package}', e);
      throw app.PluginRuntimeException('$e', e);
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

/// 已装载插件条目：实例 + 元数据视图。
class PluginEntry {
  PluginEntry._({required this.plugin, required this.info});

  static Future<PluginEntry> load(String wasmPath) async {
    final plugin = await GrainPlugin.instantiate(
      wasmPath,
      consumeFuel: true,
      perCallFuel: PluginManager._perCallFuel,
      // 按墙钟掐死死循环 guest（fuel 只算指令数，拦不住长阻塞调用）。
      // 引擎默认 tick 100ms、单次预算 30s；App 侧的 timeout 分层更细
      // （后台 10s / 用户点击 30s），由调用方传 timeout 收紧。
      epochInterruption: true,
      // 单实例线性内存上限：插件 metadata 声明时引擎自动生效，
      // 这里显式给同值兜底（未声明也不会无上限）。
      maxMemoryBytes: PluginManager._maxPluginMemoryBytes,
    );
    return PluginEntry._(
      plugin: plugin,
      info: PluginInfo.fromMetadata(wasmPath, plugin.metadata),
    );
  }

  final GrainPlugin plugin;
  final PluginInfo info;

  /// 类型过滤辅助（bangumi / manga ……）。
  bool get isBangumi => info.type == 'bangumi';
}
