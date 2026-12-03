import 'dart:async';
import 'dart:io';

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
  final player = Player();
  ref.onDispose(player.dispose);
  return player;
});

/// mpv 缓冲调优完成信号：demuxer 属性只在建流时生效，必须在首次 open
/// 前完成。与 Player 同一时刻启动，`_open` 前 await（总超时兜底）。
final playerTuningProvider = Provider<Future<void>>((ref) {
  return _tuneBuffering(ref.watch(playerProvider));
});

/// mpv 缓冲调优：默认 demuxer 前读偏保守，高码率源周期性欠载卡顿。
/// 仅原生端生效（导出层 NativePlayer 是条件桩，dynamic 直达 + 超时兜底）。
Future<void> _tuneBuffering(Player player) async {
  try {
    final native = player as dynamic;
    const timeout = Duration(seconds: 2);
    await native
        .setProperty('demuxer-readahead-secs', '30')
        .timeout(timeout, onTimeout: () {});
    await native
        .setProperty('demuxer-max-bytes', '157286400')
        .timeout(timeout, onTimeout: () {});
    await native
        .setProperty('demuxer-max-back-bytes', '52428800')
        .timeout(timeout, onTimeout: () {});
  } on Object {
    // 测试 stub / 非原生端：跳过调优。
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

  /// 本次进入播放页时的播放器音量：切后台/退出时恢复（用户要求）。
  /// 在首次 [_open] 时记录（此时 Player 才真正创建，测试环境不会触发）。
  double? _initialVolume;

  @override
  PlayerViewState build() {
    ref.onDispose(() {
      unawaited(_positionSub?.cancel());
      unawaited(_errorSub?.cancel());
      unawaited(_widthSub?.cancel());
      unawaited(_heightSub?.cancel());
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
    if (!args.isEntryValid) {
      state = PlayerViewState(
        args: args,
        error: StateError('missing player params'),
      );
      return;
    }
    state = PlayerViewState(args: args, loading: true);
    // 新一次进入播放页：重新记录初始音量（首次 _open 时取当前值）。
    _initialVolume = null;
    // 下载管理：本地已下载文件直放，不走路插件解析（无选集/不预载）。
    if (File(args.ep).existsSync()) {
      // media_kit/mpv 对本地文件要求 file:// URI（裸绝对路径在 Android
      // 上报 Failed to recognize file format）；Windows 路径转 file:///C:/...
      var localUrl = args.ep.replaceAll('\\', '/');
      if (!localUrl.startsWith('/')) localUrl = '/$localUrl';
      state = state.copyWith(loading: false);
      await _open(StreamInfo(url: 'file://$localUrl'), resumeMs: 0);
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
        final ep = selectInitialEpisodeUrl(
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
        // 已拿到 stream，详情失败不阻断播放，只记日志（episodes 留空）。
        AppLogger.w('player', 'load detail after watch failed', e);
      }
      if (title.isNotEmpty) args = args.copyWith(title: title);
      final index = episodes.indexWhere((e) => e.url == args.ep);

      final history = await ref
          .read(watchHistoryRepositoryProvider)
          .forBangumi(args.src, args.bangumi);
      var resumeMs = 0;
      for (final h in history) {
        if (h.episodeUrl == args.ep && h.positionMs > resumeMs) {
          resumeMs = h.positionMs;
        }
      }

      state = state.copyWith(
        args: args,
        loading: false,
        episodes: episodes,
        currentEpIndex: index,
        description: description,
        cover: cover,
      );
      await _open(stream, resumeMs: resumeMs);
      // L1/L2：后台预载下一集（不阻塞起播）。
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
      AppLogger.e('player', 'load failed', e);
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// 换集：复用单例 Player，只重新取流 + open()。
  Future<void> switchEpisode(String episodeUrl) async {
    final args = state.args.copyWith(ep: episodeUrl);
    final index = state.episodes.indexWhere((e) => e.url == episodeUrl);
    state = state.copyWith(
      args: args,
      loading: true,
      error: null,
      currentEpIndex: index,
      started: false,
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
      state = state.copyWith(loading: false);
      await _open(stream, resumeMs: 0);
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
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
      final cached = ref.read(preloadedStreamsProvider);
      if (cached.containsKey(nextUrl)) return;
      final stream = await ref
          .read(pluginManagerProvider.notifier)
          .callWatch(entry, nextUrl);
      if (stream == null) return;
      ref.read(preloadedStreamsProvider.notifier).store(nextUrl, stream);
      // L2：mpv 默认 prefetch-playlist，播放单中的下一项会被预缓冲。
      await ref
          .read(playerProvider)
          .add(Media(stream.url, httpHeaders: stream.headers));
    } on Object catch (e) {
      // L2：预载失败不影响当前播放，留痕。
      AppLogger.w('player', 'preload next failed', e);
    }
  }

  /// 打开流：open() 后立即推 playing=true（media_kit 行为），
  /// 起播判定只用 position > 0 && duration > 0。
  Future<void> _open(StreamInfo stream, {required int resumeMs}) async {
    final player = ref.read(playerProvider);
    // 记录本次进页的初始音量（换集不会覆盖，仍以进页时为准）。
    _initialVolume ??= player.state.volume;
    _attachStreamListeners(player);
    _resumePosition = Duration(milliseconds: resumeMs);
    _seekApplied = resumeMs <= 0;
    // 缓冲调优只影响建流参数：等它完成再 open，但设总上限，超时照常起播。
    await ref
        .read(playerTuningProvider)
        .timeout(const Duration(seconds: 4), onTimeout: () {});
    await _applyProxy(player);
    await player.open(Media(stream.url, httpHeaders: stream.headers));
  }

  /// mpv 是原生 ffmpeg 网络栈，不走 dart:io 全局代理，须单独下发
  /// http-proxy 属性（每次 open 前同步当前设置；失败静默——测试 stub）。
  Future<void> _applyProxy(Player player) async {
    try {
      final proxy = ref.read(proxyProvider);
      final native = player as dynamic;
      await native
          .setProperty('http-proxy', proxy.url ?? '')
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } on Object {
      // 测试 stub / 非原生端：跳过。
    }
  }

  void _attachStreamListeners(Player player) {
    if (_positionSub != null) return;
    _positionSub = player.stream.position.listen((position) {
      _position = position;
      _duration = player.state.duration;
      if (!state.started &&
          position > Duration.zero &&
          _duration > Duration.zero) {
        state = state.copyWith(started: true);
        if (!_seekApplied) {
          _seekApplied = true;
          unawaited(player.seek(_resumePosition));
        }
      }
    });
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
      if (message.isNotEmpty && !state.hasError) {
        state = state.copyWith(error: message);
      }
    });
  }

  void toggle() {
    final player = ref.read(playerProvider);
    player.state.playing ? player.pause() : player.play();
  }

  /// 退出播放页：暂停单例 Player（常驻不销毁，再进快启）。
  /// 测试环境 media_kit 未初始化等场景静默忽略。
  void pauseOnExit() {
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
      await ref
          .read(followsRepositoryProvider)
          .setProgress(
            sourcePackage: args.src,
            bangumiUrl: args.bangumi,
            title: args.title,
            cover: state.cover,
            currentEpisode: state.currentEpIndex + 1,
            totalEpisode: state.episodes.length,
          );
    } on Object {
      // 落库失败不阻塞播放/退出。
    }
  }
}
