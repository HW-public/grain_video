import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/exceptions/app_exception.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/settings/app_settings.dart';
import '../../../data/db/repositories.dart';
import '../../../extension/models.dart';
import '../../../extension/plugin_manager.dart';

/// 播放页入参（queryParams：ep/src/title/bangumi/cover/htag）。
class PlayerArgs {
  const PlayerArgs({
    this.ep = '',
    this.src = '',
    this.title = '',
    this.bangumi = '',
    this.cover = '',
    this.heroTag = '',
  });

  /// 入口卡片带来的封面（共享元素飞入用；详情加载后以 detail.cover 为准）。
  final String cover;

  /// 入口卡片的 Hero tag（为空则无飞入动画）。
  final String heroTag;

  /// 剧集 url（插件私有串，原样传给 callWatch）。
  final String ep;

  /// 插件 package。
  final String src;

  /// 条目标题。
  final String title;

  /// 条目 url。
  final String bangumi;

  /// 可取流的最小入参：src + bangumi（ep 缺省时进页自动选集）。
  bool get isEntryValid => src.isNotEmpty && bangumi.isNotEmpty;

  /// ep + src 齐备才允许发起取流。
  bool get isValid => ep.isNotEmpty && src.isNotEmpty;

  PlayerArgs copyWith({String? ep, String? title}) => PlayerArgs(
    ep: ep ?? this.ep,
    src: src,
    title: title ?? this.title,
    bangumi: bangumi,
    cover: cover,
    heroTag: heroTag,
  );
}

/// 播放器视图状态（取流/选集维度；播放位置走 [Player] 流）。
class PlayerViewState {
  const PlayerViewState({
    this.args = const PlayerArgs(),
    this.loading = false,
    this.error,
    this.episodes = const [],
    this.currentEpIndex = -1,
    this.description = '',
    this.cover = '',

    /// 视频真实尺寸（media_kit 元数据；未知为 0）。用于画面比例
    /// （竖屏源不塞进 16:9 框）与全屏方向判定。
    this.videoWidth = 0,
    this.videoHeight = 0,

    /// 真实起播（position > 0 && duration > 0 的首个 tick）。
    this.started = false,
    this.rate = 1.0,

    /// 横屏锁屏（帧 21:21 控制条「锁屏」）：锁定后手势与控制层全部关闭。
    this.locked = false,

    /// 画面比例：contain 适应 / cover 铺满裁边 / fill 拉伸。
    this.fit = BoxFit.contain,

    /// 起播后 mpv 处于缓冲（UI 显示小加载环，不遮挡控制层）。
    this.buffering = false,

    /// position 长时间不推进（起播后看门狗判定），UI 提示网络不稳定。
    this.stalled = false,

    /// 详情/选集加载失败（ep 直入时详情失败不阻断播放，但选集为空，
    /// UI 提供「重试加载选集」入口）。
    this.detailFailed = false,
  });

  final PlayerArgs args;
  final bool loading;
  final Object? error;
  final List<Episode> episodes;
  final int currentEpIndex;

  /// 条目简介（callDetail 顺带返回；竖屏 body「简介」区）。
  final String description;

  /// 条目封面（callDetail 返回；进度落库时写入历史/追番，首页轮播用）。
  final String cover;

  /// 视频真实宽高（未知为 0）。
  final int videoWidth;
  final int videoHeight;

  /// 视频源是否为竖屏（高 > 宽）；尺寸未知时按横屏处理。
  bool get isPortraitSource => videoWidth > 0 && videoHeight > videoWidth;

  final bool started;
  final double rate;
  final bool locked;
  final BoxFit fit;
  final bool buffering;
  final bool stalled;
  final bool detailFailed;

  bool get hasError => error != null;
  bool get isReady => !loading && error == null && args.isValid;

  PlayerViewState copyWith({
    PlayerArgs? args,
    bool? loading,
    Object? error = _sentinel,
    List<Episode>? episodes,
    int? currentEpIndex,
    String? description,
    String? cover,
    int? videoWidth,
    int? videoHeight,
    bool? started,
    double? rate,
    bool? locked,
    BoxFit? fit,
    bool? buffering,
    bool? stalled,
    bool? detailFailed,
  }) {
    return PlayerViewState(
      args: args ?? this.args,
      loading: loading ?? this.loading,
      error: identical(error, _sentinel) ? this.error : error,
      episodes: episodes ?? this.episodes,
      currentEpIndex: currentEpIndex ?? this.currentEpIndex,
      description: description ?? this.description,
      cover: cover ?? this.cover,
      videoWidth: videoWidth ?? this.videoWidth,
      videoHeight: videoHeight ?? this.videoHeight,
      started: started ?? this.started,
      rate: rate ?? this.rate,
      locked: locked ?? this.locked,
      fit: fit ?? this.fit,
      buffering: buffering ?? this.buffering,
      stalled: stalled ?? this.stalled,
      detailFailed: detailFailed ?? this.detailFailed,
    );
  }

  static const Object _sentinel = Object();
}

/// 预加载解析结果缓存：episodeUrl → StreamInfo。
///
/// 起播当前集后后台 callWatch 下一集（L1），命中后换集免解析等待；
/// 同时把下一集追加进播放单（L2，mpv 预缓冲）。
class PreloadedStreams extends Notifier<Map<String, StreamInfo>> {
  @override
  Map<String, StreamInfo> build() => const {};

  void store(String episodeUrl, StreamInfo info) {
    state = {...state, episodeUrl: info};
  }

  /// 取出并移除（换集消费）。
  StreamInfo? take(String episodeUrl) {
    final info = state[episodeUrl];
    if (info != null) {
      state = Map.of(state)..remove(episodeUrl);
    }
    return info;
  }

  void clear() => state = const {};
}

final preloadedStreamsProvider =
    NotifierProvider<PreloadedStreams, Map<String, StreamInfo>>(
      PreloadedStreams.new,
    );

/// 单例 [Player]：换集只 open()，绝不 dispose 重建
/// （Windows 上重建 VideoController 会挂约 200 秒，见 spike-media-kit）。
///
/// 惰性创建：首次进播放页才建 Player。启动即创建会让每次热重启都销毁
/// 一个存活的 mpv 核心，触发上游 dispose 竞态（media_kit #1430）导致
/// SIGSEGV；惰性化后首页等页面热重启不再崩溃。
final playerProvider = Provider<Player>((ref) {
  // demuxer 缓存容量必须建核前给到（media_kit 默认仅 32MB）：HLS/弱网下
  // 每秒都要预读分片，32MB 很容易被写满而停止预读，表现为周期性欠载。
  // 其余 mpv 属性见 _tuneBuffering。
  final player = Player(
    configuration: PlayerConfiguration(
      // 缓存容量必须在建核时给到：运行期再 setProperty 只改值，不改已经
      // 建好的 packet 队列（实测 96MB 回读生效但缓存仍涨到 808s/256MB）。
      // 96MB ≈ 2.6Mbps 源可缓冲 5 分钟，同时把整机 PSS 从 ~600MB 压下来。
      bufferSize: 96 * 1024 * 1024,
      // 真机排查缓冲问题需要 mpv/ffmpeg 的 HTTP、缓存日志；release 保持安静。
      logLevel: kDebugMode ? MPVLogLevel.debug : MPVLogLevel.error,
    ),
  );
  ref.onDispose(player.dispose);
  return player;
});

/// mpv 缓冲调优完成信号：demuxer 属性只在建流时生效，必须在首次 open
/// 前完成。与 Player 同一时刻启动，`_open` 前 await（总超时兜底）。
final playerTuningProvider = Provider<Future<void>>((ref) {
  return _tuneBuffering(ref.watch(playerProvider));
});

/// mpv 缓冲调优：media_kit 默认 `network-timeout=5` + 磁盘缓存，在弱网/
/// HLS 源上会周期性重连/落盘，表现为「每隔几秒卡一下」。这里统一放大
/// 缓存并改为纯内存缓存。
///
/// **属性必须打到 `player.platform`（NativePlayer）上**：公开的 [Player]
/// 没有 `setProperty`，此前直连 Player 的 dynamic 调用全部
/// `NoSuchMethodError`（逐项被 catch），调优实际从未生效。
Future<void> _tuneBuffering(Player player) async {
  final platform = player.platform;
  if (platform == null) return; // Web：无原生属性。
  final native = platform as dynamic;
  const props = <String, String>{
    // 纯内存缓存：避免 HLS 分片反复落盘。
    'cache-on-disk': 'no',
    'cache': 'yes',
    // 预读上限 60s（缓存介质决定实际能存多少，1.3Mbps 源约 10MB）。
    'cache-secs': '60',
    // 欠载恢复门槛：攒够 5s 再播（默认 1s 会立刻二次欠载，形成
    // 「播几秒→缓冲→播几秒」的循环；ExoPlayer 断点恢复也是 5s）。
    'cache-pause-wait': '5',
    // media_kit 默认 5s：弱网下每 5s 丢连接→重连→再缓冲。
    'network-timeout': '30',
    'demuxer-readahead-secs': '60',
    // 实测 cache-secs 对 HLS 分片队列不封顶，真正生效的是字节上限：
    // 96MB ≈ 2.6Mbps 源可缓冲 5 分钟，足够吸收网络抖动；原 256MB 会把
    // 整机内存吃到 ~600MB（mpv 包队列 + FFmpeg 开销）。
    'demuxer-max-bytes': '100663296',
    'demuxer-max-back-bytes': '33554432',
    'demuxer-lavf-buffersize': '4194304',
    // HLS 每个分片（1~4s）都是一次 HTTP 请求；若每次重开 TCP/TLS，
    // 手机高 RTT 下单分片下载会逼近实时速度（实测 ~0.9x），缓存永远
    // 攒不起来。分片连接复用 + 双连接并行预取（curl 实测 0.95MB/s →
    // 2.2MB/s）。字符串必须保留 media_kit 建核时的其余 lavf 选项。
    'demuxer-lavf-o': 'seg_max_retry=5,strict=experimental,'
        'allowed_extensions=ALL,'
        'protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto],'
        'http_persistent=1,http_multiple=1',
    'stream-lavf-o': 'multiple_requests=1',
  };
  var failed = 0;
  Future<void> apply(String key, String value) async {
    try {
      await (native.setProperty(key, value) as Future).timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    } on Object catch (err) {
      failed++;
      AppLogger.w('player', 'mpv tune failed: $key', err);
    }
  }

  await Future.wait([for (final e in props.entries) apply(e.key, e.value)]);
  if (failed == 0) {
    AppLogger.i('player', 'mpv buffering tuned (${props.length} props)');
  } else {
    AppLogger.w('player', 'mpv buffering tuned with $failed/${props.length} '
        'failures');
  }
  // 回读关键项：mpv 对无效属性不抛错，只有读回值能证明设置真的生效。
  try {
    final readback = <String>[];
    for (final key in [
      'cache-secs',
      'cache-pause-wait',
      'demuxer-max-bytes',
      'stream-lavf-o',
    ]) {
      final value = await (native.getProperty(key) as Future).timeout(
        const Duration(seconds: 2),
        onTimeout: () => '?',
      );
      readback.add('$key=$value');
    }
    AppLogger.i('player', 'mpv readback ${readback.join(' ')}');
  } on Object catch (e) {
    AppLogger.w('player', 'mpv readback failed', e);
  }
}

/// 单例 [VideoController]（media_kit_video 2.0.1 无 dispose，随 Player 清理）。
final videoControllerProvider = Provider<VideoController>((ref) {
  return VideoController(ref.watch(playerProvider));
});

/// 无 ep 入口的首播选集：优先最近历史里仍存在于当前选集的集，
/// 否则第一集；无选集返回空串，由 load() 进入「暂无选集」错误态。
/// 独立纯函数便于锁定续播契约，不依赖插件/数据库/播放器。
String selectInitialEpisodeUrl({
  required List<Episode> episodes,
  required Iterable<String> recentEpisodeUrls,
}) {
  for (final url in recentEpisodeUrls) {
    for (final episode in episodes) {
      if (episode.url == url) return url;
    }
  }
  return episodes.isEmpty ? '' : episodes.first.url;
}

/// 播放器控制器：取流、起播、选集、倍速、进度落库。
final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerViewState>(PlayerController.new);

class PlayerController extends Notifier<PlayerViewState> {
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<int?>? _widthSub;
  StreamSubscription<int?>? _heightSub;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _resumePosition = Duration.zero;
  bool _seekApplied = true;

  /// 新流是否已经 open 完成：open 期间（换集解析/旧媒体尾巴）忽略
  /// position tick，避免旧集进度把新集的 started 提前置真、吞掉新集错误。
  bool _mediaReady = false;

  /// 请求代际：快速连点选集/重试时，只有最新请求能落地状态与 open。
  int _requestEpoch = 0;

  /// 本次进入播放页时的播放器音量：切后台/退出时恢复（用户要求）。
  /// 在首次 [_open] 时记录（此时 Player 才真正创建，测试环境不会触发）。
  double? _initialVolume;

  /// 起播前的错误缓冲：mpv 的网络读超时可能是瞬时的，先等一拍，
  /// 期间若成功起播就丢弃，避免把正在恢复的播放误判成整页错误。
  Timer? _pendingErrorTimer;

  /// 起播后停滞看门狗：position 长时间不推进时提示/降级，
  /// 避免「画面定格、无错误、无重试入口」。
  Timer? _stallWatch;
  DateTime? _lastProgressAt;
  StreamSubscription<bool>? _bufferingSub;

  /// 真机排查缓冲问题：mpv/ffmpeg 日志与缓存健康度采样（debug 构建）。
  StreamSubscription<PlayerLog>? _logSub;
  Timer? _cacheProbe;

  /// 起播超时兜底：open 成功但始终没有首帧（黑洞连接、直播无数据）时
  /// mpv 可能既不报错也不产生 position tick，不能永远转圈。
  Timer? _startupWatch;

  /// 用户主动暂停标记：看门狗据此区分「用户暂停」与「流自己停了」。
  bool _userPaused = false;

  @override
  PlayerViewState build() {
    ref.onDispose(() {
      unawaited(_positionSub?.cancel());
      unawaited(_errorSub?.cancel());
      unawaited(_widthSub?.cancel());
      unawaited(_heightSub?.cancel());
      unawaited(_bufferingSub?.cancel());
      unawaited(_logSub?.cancel());
      _cacheProbe?.cancel();
      _pendingErrorTimer?.cancel();
      _stallWatch?.cancel();
      _startupWatch?.cancel();
    });
    // 初始按加载中渲染：load() 在首帧后触发，避免未取流时构建视频区。
    return const PlayerViewState(loading: true);
  }

  /// 进入播放页（详情页已并入本页）：校验入参 → 找插件 → 细节见内。
  ///
  /// 入参只需 src + bangumi；ep 缺省时自动拉详情选集：优先历史里最近
  /// 看过的该条目集（续播），否则第一集。ep 直入（历史/下载）时保持
  /// 原有时序——先起播、再补详情，不拖慢播放。
  Future<void> load(PlayerArgs args) async {
    ref.read(preloadedStreamsProvider.notifier).clear();
    // 请求代际：快速连点/重试时，只有最新请求允许落地（打开新流/写状态）。
    final epoch = ++_requestEpoch;
    if (!args.isEntryValid) {
      state = PlayerViewState(
        args: args,
        error: StateError('missing player params'),
      );
      return;
    }
    state = PlayerViewState(args: args, loading: true);
    // 新一次进入播放页：重新记录初始音量（首次 _open 时取当前值），
    // 并丢弃上一轮的待展示错误。
    _initialVolume = null;
    _pendingErrorTimer?.cancel();
    // 下载管理：本地已下载文件直放，不走路插件解析（无选集/不预载）。
    if (File(args.ep).existsSync()) {
      // media_kit/mpv 对本地文件要求 file:// URI（裸绝对路径在 Android
      // 上报 Failed to recognize file format）；Windows 路径转 file:///C:/...
      var localUrl = args.ep.replaceAll('\\', '/');
      if (!localUrl.startsWith('/')) localUrl = '/$localUrl';
      state = state.copyWith(loading: false);
      // 本地文件打开失败同样要给错误页：原来在 try 外，异常会逃逸且
      // 页面永远停在加载环。
      try {
        await _open(
          StreamInfo(url: 'file://$localUrl'),
          resumeMs: 0,
          epoch: epoch,
        );
      } on Object catch (e) {
        if (epoch != _requestEpoch) return;
        AppLogger.e('player', 'load local file failed', e);
        state = state.copyWith(loading: false, error: e);
      }
      return;
    }
    try {
      final manager = ref.read(pluginManagerProvider.notifier);
      final entries = ref.read(pluginManagerProvider);
      final entry = entries
          .where((e) => e.info.package == args.src)
          .firstOrNull;
      if (entry == null) {
        throw PluginException('plugin not installed: ${args.src}');
      }

      // 条目详情（选集/简介/封面）；懒加载一次，避免重复 callDetail。
      var episodes = const <Episode>[];
      var description = '';
      var cover = '';
      var title = args.title;
      var detailLoaded = false;
      Future<void> loadDetail() async {
        if (detailLoaded) return;
        detailLoaded = true;
        final detail = await manager.callDetail(entry, args.bangumi);
        if (detail != null) {
          episodes = detail.episodes;
          description = detail.description;
          cover = detail.cover;
          if (title.isEmpty) title = detail.title;
        }
      }

      if (args.ep.isEmpty) {
        // 无 ep 入口：先拉详情 + 历史，自动选集。
        try {
          await loadDetail();
        } on Object catch (e) {
          // detail 失败（如插件 fuel 耗尽）直接抛给错误页，不伪装成无选集。
          AppLogger.e('player', 'load detail failed', e);
          state = state.copyWith(loading: false, error: e);
          return;
        }
        final history = await ref
            .read(watchHistoryRepositoryProvider)
            .forBangumi(args.src, args.bangumi);
        var ep = selectInitialEpisodeUrl(
          episodes: episodes,
          recentEpisodeUrls: history.map((h) => h.episodeUrl),
        );
        if (ep.isEmpty) {
          state = state.copyWith(
            loading: false,
            error: const SourceException('该条目暂无选集'),
          );
          return;
        }
        // 续播集已看完且有下一集：直接选下一集（配合 reseek 归零）。
        final selectedIndex = episodes.indexWhere((e) => e.url == ep);
        if (selectedIndex >= 0 && selectedIndex + 1 < episodes.length) {
          final selectedHistory = history.where((h) => h.episodeUrl == ep);
          final watched = selectedHistory.isNotEmpty
              ? selectedHistory.first
              : null;
          final finished =
              watched != null &&
              watched.durationMs > 0 &&
              watched.positionMs >= watched.durationMs - 5000;
          if (finished) ep = episodes[selectedIndex + 1].url;
        }
        args = args.copyWith(ep: ep, title: title);
        state = state.copyWith(args: args);
      }

      final stream = await manager.callWatch(entry, args.ep);
      if (stream == null) {
        throw const SourceException('plugin returned no stream');
      }

      try {
        await loadDetail();
      } on Object catch (e) {
        // 已拿到 stream，详情失败不阻断播放；标记失败让 UI 提供
        // 「重试加载选集」入口（episodes 此时为空）。
        AppLogger.w('player', 'load detail after watch failed', e);
        state = state.copyWith(detailFailed: true);
      }
      if (title.isNotEmpty) args = args.copyWith(title: title);
      final index = episodes.indexWhere((e) => e.url == args.ep);

      final history = await ref
          .read(watchHistoryRepositoryProvider)
          .forBangumi(args.src, args.bangumi);
      var resumeMs = 0;
      for (final h in history) {
        if (h.episodeUrl != args.ep) continue;
        // 上次看到接近片尾：视为看完，从头开始，避免一进来就 seek 到结尾。
        final finished =
            h.durationMs > 0 && h.positionMs >= h.durationMs - 5000;
        final resume = finished ? 0 : h.positionMs;
        if (resume > resumeMs) resumeMs = resume;
      }

      // 已被更新的请求取代：放弃本次结果，避免旧请求覆盖用户最后选择。
      if (epoch != _requestEpoch) return;
      state = state.copyWith(
        args: args,
        loading: false,
        episodes: episodes,
        currentEpIndex: index,
        description: description,
        cover: cover,
      );
      await _open(stream, resumeMs: resumeMs, epoch: epoch);
      // L1/L2：后台预载下一集（不阻塞起播）。
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
      if (epoch != _requestEpoch) return;
      AppLogger.e('player', 'load failed', e);
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// 重试加载详情/选集（ep 直入时详情失败、选集区为空的重试入口）。
  Future<void> retryLoadDetail() async {
    final args = state.args;
    if (!args.isValid || args.bangumi.isEmpty) return;
    final entry = ref
        .read(pluginManagerProvider)
        .where((e) => e.info.package == args.src)
        .firstOrNull;
    if (entry == null) {
      AppLogger.w('player', 'retry detail skipped: plugin missing ${args.src}');
      return;
    }
    state = state.copyWith(detailFailed: false);
    try {
      final detail = await ref
          .read(pluginManagerProvider.notifier)
          .callDetail(entry, args.bangumi);
      if (detail == null) {
        AppLogger.w('player', 'retry detail returned null');
        state = state.copyWith(detailFailed: true);
        return;
      }
      final index = detail.episodes.indexWhere((e) => e.url == state.args.ep);
      state = state.copyWith(
        episodes: detail.episodes,
        description: detail.description,
        cover: detail.cover,
        currentEpIndex: index >= 0 ? index : state.currentEpIndex,
        detailFailed: false,
      );
    } on Object catch (e) {
      AppLogger.w('player', 'retry detail failed', e);
      state = state.copyWith(detailFailed: true);
    }
  }

  /// 换集：复用单例 Player，只重新取流 + open()。
  Future<void> switchEpisode(String episodeUrl) async {
    // 点当前正在播的集：no-op，避免从头重播丢掉观看进度。
    if (episodeUrl == state.args.ep && state.started) return;
    final epoch = ++_requestEpoch;
    final args = state.args.copyWith(ep: episodeUrl);
    final index = state.episodes.indexWhere((e) => e.url == episodeUrl);
    _pendingErrorTimer?.cancel();
    // 先停旧集：下面解析新流要等待，取流失败时不能出现
    // 「整页错误 + 旧集声音还在放」；同时清掉旧集进度，避免新集
    // 尚未起播就被判定 started。
    try {
      unawaited(ref.read(playerProvider).pause());
    } on Object {
      // 测试环境/未初始化：跳过。
    }
    _position = Duration.zero;
    _duration = Duration.zero;
    _mediaReady = false;
    state = state.copyWith(
      args: args,
      loading: true,
      error: null,
      currentEpIndex: index,
      started: false,
      buffering: false,
      stalled: false,
    );
    try {
      final manager = ref.read(pluginManagerProvider.notifier);
      final entries = ref.read(pluginManagerProvider);
      final entry = entries
          .where((e) => e.info.package == args.src)
          .firstOrNull;
      if (entry == null) {
        throw PluginException('plugin not installed: ${args.src}');
      }
      // 预载命中：跳过 callWatch 解析等待。
      final stream =
          ref.read(preloadedStreamsProvider.notifier).take(args.ep) ??
          await manager.callWatch(entry, args.ep);
      if (stream == null) {
        throw const SourceException('plugin returned no stream');
      }
      // 解析期间用户又选了别的集：旧请求作废。
      if (epoch != _requestEpoch) return;
      state = state.copyWith(loading: false);
      await _open(stream, resumeMs: 0, epoch: epoch);
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
      if (epoch != _requestEpoch) return;
      AppLogger.e('player', 'switch episode failed', e);
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// L1+L2 预载下一集：开关开启、有下一集、未预载过时，
  /// 后台 callWatch 解析直链存入缓存，并追加进播放单让 mpv 预缓冲。
  Future<void> _preloadNext(PluginEntry entry) async {
    try {
      if (!ref.read(preloadNextProvider)) return;
      final index = state.currentEpIndex;
      final episodes = state.episodes;
      if (index < 0 || index + 1 >= episodes.length) return;
      final nextUrl = episodes[index + 1].url;
      final originEp = state.args.ep;
      final cached = ref.read(preloadedStreamsProvider);
      if (cached.containsKey(nextUrl)) return;
      final stream = await ref
          .read(pluginManagerProvider.notifier)
          .callWatch(entry, nextUrl);
      if (stream == null) return;
      // 解析期间用户换了集：这集的"下一集"已不属于当前播放上下文。
      if (state.args.ep != originEp) return;
      // 只缓存直链供换集免解析等待；**不加入播放单**——media_kit 会在
      // 当前项 EOF 后自动推进到下一项，但 App 没有 completed 监听，
      // 会出现「画面换了、状态/标题仍停在旧集」，进度还会写到错误集。
      ref.read(preloadedStreamsProvider.notifier).store(nextUrl, stream);
    } on Object catch (e) {
      // L2：预载失败不影响当前播放，留痕。
      AppLogger.w('player', 'preload next failed', e);
    }
  }

  /// 打开流：open() 后立即推 playing=true（media_kit 行为），
  /// 起播判定只用 position > 0 && duration > 0。
  Future<void> _open(
    StreamInfo stream, {
    required int resumeMs,
    required int epoch,
  }) async {
    final player = ref.read(playerProvider);
    // 记录本次进页的初始音量（换集不会覆盖，仍以进页时为准）。
    _initialVolume ??= player.state.volume;
    _attachStreamListeners(player);
    _mediaReady = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _lastProgressAt = null;
    _userPaused = false;
    _resumePosition = Duration(milliseconds: resumeMs);
    _seekApplied = resumeMs <= 0;
    // 缓冲调优只影响建流参数：等它完成再 open，但设总上限，超时照常起播。
    await ref
        .read(playerTuningProvider)
        .timeout(const Duration(seconds: 4), onTimeout: () {});
    if (epoch != _requestEpoch) return;
    await _applyProxy(player);
    if (epoch != _requestEpoch) return;
    await player.open(Media(stream.url, httpHeaders: stream.headers));
    if (epoch != _requestEpoch) return;
    _mediaReady = true;
    _startStartupWatch(epoch);
  }

  /// 起播超时兜底：open 成功但 20s 内没有首帧（黑洞连接/直播无数据，
  /// mpv 不报错也不产生 position tick）→ 可重试错误，避免永远转圈。
  void _startStartupWatch(int epoch) {
    _startupWatch?.cancel();
    _startupWatch = Timer(const Duration(seconds: 20), () {
      if (epoch != _requestEpoch) return;
      if (!_mediaReady || state.started || state.hasError || state.loading) {
        return;
      }
      state = state.copyWith(error: const SourceException('起播超时，请重试'));
    });
  }

  /// mpv 是原生 ffmpeg 网络栈，不走 dart:io 全局代理，须单独下发
  /// http-proxy 属性（每次 open 前同步当前设置；失败静默——测试 stub）。
  Future<void> _applyProxy(Player player) async {
    final platform = player.platform;
    if (platform == null) return; // Web：不需要。
    final native = platform as dynamic;
    try {
      final proxy = ref.read(proxyProvider);
      await (native.setProperty('http-proxy', proxy.url ?? '') as Future)
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } on Object {
      // 测试 stub / 非原生端：跳过。
    }
  }

  void _attachStreamListeners(Player player) {
    if (_positionSub != null) return;
    _positionSub = player.stream.position.listen((position) {
      // 新流 open 完成前的 tick（换集解析期间旧媒体的尾巴）不可信，
      // 既不能推进进度，也不能把新集误判成已起播。
      if (!_mediaReady) return;
      _position = position;
      _duration = player.state.duration;
      _lastProgressAt = DateTime.now();
      if (state.stalled) state = state.copyWith(stalled: false);
      if (!state.started &&
          position > Duration.zero &&
          _duration > Duration.zero) {
        // 已成功起播：此前缓存的瞬时错误/起播超时都不再需要。
        _pendingErrorTimer?.cancel();
        _startupWatch?.cancel();
        state = state.copyWith(started: true, error: null);
        _lastProgressAt = DateTime.now();
        _startStallWatch();
        if (!_seekApplied) {
          _seekApplied = true;
          unawaited(player.seek(_resumePosition));
        }
      }
    });
    // 缓冲中：UI 显示小加载环（不遮控制层）。
    _bufferingSub = player.stream.buffering.listen((buffering) {
      if (buffering != state.buffering) {
        // 真机排查用：欠载进入/恢复的频率就是「断断续续」的直接证据。
        AppLogger.d('player', buffering ? 'cache underrun' : 'cache recovered');
        state = state.copyWith(buffering: buffering);
      }
    });
    // mpv/ffmpeg 的 HTTP、HLS、缓存日志：只留排障相关行，避免刷屏。
    _logSub ??= player.stream.log.listen((log) {
      final lower = log.text.toLowerCase();
      if (!lower.contains('http') &&
          !lower.contains('hls') &&
          !lower.contains('cache') &&
          !lower.contains('connection') &&
          !lower.contains('ffmpeg')) {
        return;
      }
      AppLogger.d('mpv', '${log.prefix}/${log.level}: ${log.text}');
    });
    // 缓存健康度采样（仅 debug）：cache-time 长期贴近 0 说明网络跟不上码率。
    if (kDebugMode) {
      _cacheProbe ??= Timer.periodic(const Duration(seconds: 5), (_) {
        if (!state.started) return;
        unawaited(_logCacheStats());
      });
    }
    // 视频真实尺寸：画面比例自适应 + 全屏方向判定（竖屏源竖屏全屏）。
    _widthSub = player.stream.width.listen((w) {
      if (w != null && w > 0 && w != state.videoWidth) {
        state = state.copyWith(videoWidth: w);
      }
    });
    _heightSub = player.stream.height.listen((h) {
      if (h != null && h > 0 && h != state.videoHeight) {
        state = state.copyWith(videoHeight: h);
      }
    });
    _errorSub = player.stream.error.listen((message) {
      if (message.isEmpty) return;
      // 起播后的网络类报错多为 mpv 可自愈的瞬时读失败（tcp/ffurl_read
      // 超时等），mpv 会自行重试，画面/声音通常还在继续。此时升级成
      // 整页错误会把正在播放的页面顶掉，故只留日志。
      if (state.started) {
        AppLogger.w('player', 'transient stream error', message);
        return;
      }
      // 换集/加载中：旧媒体残留的错误事件不算到新请求头上。
      if (state.loading) return;
      if (state.hasError) return;
      // 起播前也先缓一拍：瞬时超时若随后起播成功就不弹整页错误。
      // 捕获代际：换集后旧流残留的错误事件不能算到新请求头上。
      final errorEpoch = _requestEpoch;
      _pendingErrorTimer?.cancel();
      _pendingErrorTimer = Timer(const Duration(milliseconds: 1500), () {
        if (errorEpoch != _requestEpoch) return;
        if (!state.started && !state.hasError) {
          state = state.copyWith(error: message);
        }
      });
    });
  }

  /// 采样 mpv 缓存健康度（每 5s 一次，仅 debug 日志）。
  Future<void> _logCacheStats() async {
    final platform = ref.read(playerProvider).platform;
    if (platform == null) return;
    final native = platform as dynamic;
    Future<String> read(String key) async {
      try {
        final value = await (native.getProperty(key) as Future).timeout(
          const Duration(seconds: 1),
          onTimeout: () => '?',
        );
        return '$key=$value';
      } on Object {
        return '$key=?';
      }
    }

    final parts = await Future.wait([
      read('demuxer-cache-time'),
      read('cache-buffering-state'),
      read('paused-for-cache'),
    ]);
    AppLogger.d('player', 'cache ${parts.join(' ')}');
  }

  /// 起播后停滞看门狗：12s 无进度 → 缓冲提示；30s 仍无 → 降级为可重试
  /// 错误（否则真正断流会永远定格且没有出口）。
  void _startStallWatch() {
    _stallWatch ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (!state.started || state.hasError || state.loading) return;
      final last = _lastProgressAt;
      if (last == null) return;
      bool playing;
      try {
        playing = ref.read(playerProvider).state.playing;
      } on Object {
        return;
      }
      // 用户主动暂停时跳过；流自己停了（playing=false 且不是用户暂停）
      // 继续计时，让定格画面最终降级为可重试错误。
      if (!playing && _userPaused) return;
      final idle = DateTime.now().difference(last).inSeconds;
      if (idle >= 12 && !state.stalled) {
        state = state.copyWith(stalled: true);
      }
      if (idle >= 30) {
        state = state.copyWith(
          error: const SourceException('网络连接超时，请重试'),
          stalled: false,
        );
      }
    });
  }

  void toggle() {
    final player = ref.read(playerProvider);
    final wasPlaying = player.state.playing;
    // 记录用户意图（pause 后 state.playing 可能异步才更新）。
    _userPaused = wasPlaying;
    wasPlaying ? player.pause() : player.play();
  }

  /// 退出播放页：暂停单例 Player（常驻不销毁，再进快启）。
  /// 测试环境 media_kit 未初始化等场景静默忽略。
  void pauseOnExit() {
    _userPaused = true;
    try {
      unawaited(ref.read(playerProvider).pause());
    } on Object {
      // 无播放器实例（未起播/测试环境）：无需暂停。
    }
  }

  /// 恢复进入播放页时的播放器音量（切后台/退出播放页时调用）。
  /// 用户要求：音量调节只在播放页生效，离开即回到初始值。
  void restoreInitialVolume() {
    final volume = _initialVolume;
    if (volume == null) return;
    try {
      unawaited(ref.read(playerProvider).setVolume(volume.clamp(0.0, 100.0)));
    } on Object {
      // 无播放器实例（未起播/测试环境）：跳过。
    }
  }

  Future<void> seekTo(Duration position) async {
    _position = position;
    await ref.read(playerProvider).seek(position);
  }

  Future<void> skip(Duration offset) => seekTo(
    _position + offset < Duration.zero ? Duration.zero : _position + offset,
  );

  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    await ref.read(playerProvider).setRate(rate);
  }

  /// 横屏锁屏切换（帧 21:21 控制条「锁屏」）。
  void toggleLock() => state = state.copyWith(locked: !state.locked);

  /// 解锁：退出全屏/退页时调用，避免锁状态泄漏到竖屏页。
  void unlock() => state = state.copyWith(locked: false);

  /// 画面比例三态循环：适应 → 铺满（裁边）→ 拉伸 → 适应。
  static const fitCycle = [BoxFit.contain, BoxFit.cover, BoxFit.fill];

  void cycleFit() {
    final i = (fitCycle.indexOf(state.fit) + 1) % fitCycle.length;
    state = state.copyWith(fit: fitCycle[i]);
  }

  /// 下一集（无下一集时为空操作）。
  Future<void> nextEpisode() async {
    final index = state.currentEpIndex;
    if (index < 0 || index + 1 >= state.episodes.length) return;
    await switchEpisode(state.episodes[index + 1].url);
  }

  String get currentEpisodeTitle {
    final i = state.currentEpIndex;
    if (i < 0 || i >= state.episodes.length) return '';
    return state.episodes[i].title;
  }

  /// 进度落库：观看历史 + 追番进度。由页面 5s 定时器、暂停、退出时触发。
  Future<void> saveProgress() async {
    final args = state.args;
    if (!args.isValid || !state.started) return;
    final positionMs = _position.inMilliseconds;
    final durationMs = _duration.inMilliseconds;
    if (positionMs <= 0) return;
    try {
      await ref
          .read(watchHistoryRepositoryProvider)
          .saveProgress(
            sourcePackage: args.src,
            bangumiUrl: args.bangumi,
            title: args.title,
            cover: state.cover,
            episodeUrl: args.ep,
            episodeTitle: currentEpisodeTitle,
            positionMs: positionMs,
            durationMs: durationMs,
          );
      // 只更新「已追」条目的进度：setProgress 是 delete+insert，
      // 无条件调用会把每个点播过的条目自动变成追番。
      final follows = ref.read(followsRepositoryProvider);
      if (state.episodes.isNotEmpty &&
          await follows.find(args.src, args.bangumi) != null) {
        await follows.setProgress(
          sourcePackage: args.src,
          bangumiUrl: args.bangumi,
          title: args.title,
          cover: state.cover,
          currentEpisode: state.currentEpIndex + 1,
          totalEpisode: state.episodes.length,
        );
      }
    } on Object {
      // 落库失败不阻塞播放/退出。
    }
  }
}
