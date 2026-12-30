import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ValueNotifier, kDebugMode, visibleForTesting;
import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';
import 'package:grain_video/core/net/hls_playlist_server.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/features/player/providers/network_routing.dart';
import 'package:grain_video/core/settings/preload_next.dart';
import 'package:grain_video/core/settings/proxy_setting.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/providers/mpv_tuning.dart';
import 'package:grain_video/features/player/providers/player_session.dart';
import 'package:grain_video/features/player/providers/player_network_ops.dart';
import 'package:grain_video/features/player/providers/preloaded_streams.dart';

/// 测试专用：替换播放器内部“现在”的来源（testWidgets 的假时间不推进
/// DateTime.now()，停滞看门狗无法靠 pump 推进）。
@visibleForTesting
DateTime Function()? debugNow;

/// 播放器控制器内部取「现在」的唯一入口（测试可替换）。
DateTime playerNow() => debugNow?.call() ?? DateTime.now();

/// 单例 [Player]：换集只 open()，绝不 dispose 重建
/// （Windows 上重建 VideoController 会挂约 200 秒，见 spike-media-kit）。
///
/// 惰性创建：首次进播放页才建 Player。启动即创建会让每次热重启都销毁
/// 一个存活的 mpv 核心，触发上游 dispose 竞态（media_kit #1430）导致
/// SIGSEGV；惰性化后首页等页面热重启不再崩溃。
final playerProvider = Provider<Player>((ref) {
  // demuxer 缓存容量必须建核前给到（media_kit 默认仅 32MB）：HLS/弱网下
  // 每秒都要预读分片，32MB 很容易被写满而停止预读，表现为周期性欠载。
  // 其余 mpv 属性见 tuneBuffering。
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
  return tuneBuffering(ref.watch(playerProvider));
});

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
  Iterable<WatchHistory> recentHistory = const [],
}) {
  if (recentHistory.isNotEmpty) {
    for (final h in recentHistory) {
      for (var i = 0; i < episodes.length; i++) {
        final title = episodes[i].title;
        final unique =
            title.isNotEmpty &&
            episodes.where((e) => e.title == title).length == 1;
        if (episodeHistoryMatches(
          h,
          episodeUrl: episodes[i].url,
          episodeIndex: i,
          episodeTitle: title,
          episodeTitleUnique: unique,
        )) {
          return episodes[i].url;
        }
      }
    }
  }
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

  /// 单次播放会话状态（进度/媒体引用/起止标志）。
  final PlayerSession _session = PlayerSession();

  /// 网络侧操作（CDN 预热/列表预取/代理下发）。
  late final PlayerNetworkOps _net = PlayerNetworkOps(ref, () => _requestEpoch);

  /// seek 冻结帧（供视频区叠加显示）。
  ValueNotifier<Uint8List?> get seekFrame => _session.seekFrame;

  /// 请求代际：快速连点选集/重试时，只有最新请求能落地状态与 open。
  /// 流回调在建立时捕获该值，旧媒体迟到的 position/EOF/buffering 事件
  /// 一律丢弃，避免旧集 EOF 给新集写 ended/进度永久跳过落库（R2-02）。
  int _requestEpoch = 0;

  /// 退页代际：只在 detach（真正卸载媒体）时递增。用于区分「被更新的
  /// 请求取代」与「页面已退出」——只有后者才需要 stop() 刚打开的媒体
  /// （R2-01），前者 stop 会误杀新请求的播放。
  int _exitSeq = 0;

  /// 起播前的错误缓冲：mpv 的网络读超时可能是瞬时的，先等一拍，
  /// 期间若成功起播就丢弃，避免把正在恢复的播放误判成整页错误。
  Timer? _pendingErrorTimer;

  /// 起播后停滞看门狗：position 长时间不推进时提示/降级，
  /// 避免「画面定格、无错误、无重试入口」。
  Timer? _stallWatch;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<bool>? _completedSub;

  /// 真机排查缓冲问题：mpv/ffmpeg 日志与缓存健康度采样（debug 构建）。
  StreamSubscription<PlayerLog>? _logSub;
  Timer? _cacheProbe;

  /// 起播超时兜底：open 成功但始终没有首帧（黑洞连接、直播无数据）时
  /// mpv 可能既不报错也不产生 position tick，不能永远转圈。
  Timer? _startupWatch;

  /// 暂停态 seek 后无 position tick，改用首帧/时长证据判定起播
  /// （R2-08）；超时仍无证据则报可重试错误。
  Timer? _pausedFrameWatch;

  /// 页面是否仍挂着（未 detach）。detach 后所有在途 open/状态写入都要放弃。
  bool _attached = true;

  /// 是否处于后台（切后台暂停）。在途 open 据此改为 play:false——媒体仍
  /// 装载但不有声，回前台继续（与 `_attached` 区分：后者是退页卸载）。
  bool _backgrounded = false;

  @override
  PlayerViewState build() {
    ref.onDispose(() {
      unawaited(_positionSub?.cancel());
      unawaited(_errorSub?.cancel());
      unawaited(_widthSub?.cancel());
      unawaited(_heightSub?.cancel());
      unawaited(_bufferingSub?.cancel());
      unawaited(_completedSub?.cancel());
      unawaited(_logSub?.cancel());
      _cacheProbe?.cancel();
      _session.frameClearTimer?.cancel();
      _session.seekFrame.dispose();
      _pendingErrorTimer?.cancel();
      _stallWatch?.cancel();
      _startupWatch?.cancel();
      _pausedFrameWatch?.cancel();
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
    // 倍速是会话偏好（跨媒体保留、不随 load 复位）：重置 state 前先取。
    final keepRate = state.rate;
    // 新一轮会话：页面重新视为挂着（旧媒体的迟到事件由各回调的
    // `_requestEpoch` 代际校验作废，见 [_attachStreamListeners]）。
    _attached = true;
    _backgrounded = false;
    _session.reset();
    if (!args.isEntryValid) {
      state = PlayerViewState(
        args: args,
        error: StateError('missing player params'),
        rate: keepRate,
      );
      return;
    }
    state = PlayerViewState(args: args, loading: true, rate: keepRate);
    // 丢弃上一轮的待展示错误与 seek 冻结帧（否则会盖在新接的流上）。
    _pendingErrorTimer?.cancel();
    _session.frameClearTimer?.cancel();
    seekFrame.value = null;
    // 旧媒体可能还在出声：先暂停，避免旧声音压在新页面加载过程中。
    _playerCall('pause on load', () => ref.read(playerProvider).pause());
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
        AppLogger.e(LogTag.player, 'load local file failed', e);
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
      var playLines = const <PlayLine>[];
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
          playLines = detail.playLines;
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
          AppLogger.e(LogTag.player, 'load detail failed', e);
          state = state.copyWith(loading: false, error: e);
          return;
        }
        final history = await ref
            .read(watchHistoryRepositoryProvider)
            .forBangumi(args.src, args.bangumi);
        var ep = selectInitialEpisodeUrl(
          episodes: episodes,
          recentEpisodeUrls: history.map((h) => h.episodeUrl),
          recentHistory: history,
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
          final selectedHistory = latestHistoryForEpisode(
            history,
            episodeUrl: ep,
            episodeIndex: selectedIndex,
            episodeTitle: episodes[selectedIndex].title,
            episodeTitleUnique:
                episodes
                    .where((e) => e.title == episodes[selectedIndex].title)
                    .length ==
                1,
          );
          final finished =
              selectedHistory != null &&
              selectedHistory.durationMs > 0 &&
              selectedHistory.positionMs >= selectedHistory.durationMs - 5000;
          if (finished) ep = episodes[selectedIndex + 1].url;
        }
        args = args.copyWith(ep: ep, title: title);
        state = state.copyWith(args: args);
      }

      StreamInfo? stream;
      Object? watchError;
      try {
        stream = await manager.callWatch(entry, args.ep);
        if (stream == null) {
          watchError = const SourceException('plugin returned no stream');
        }
      } on Object catch (e) {
        watchError = e;
      }
      if (watchError != null) {
        // 带 ep 直入先取流后拉详情：取流失败时补拉详情填 playLines/episodes，
        // 内联错误面板才有「换个线路」；详情也失败则标记 detailFailed，
        // 让选集区展示「重试加载选集」。
        try {
          await loadDetail();
          if (epoch == _requestEpoch) {
            final errorLineIndex = _lineIndexFor(playLines, episodes, args.ep);
            final errorEpisodes = _episodesOfLine(
              playLines,
              episodes,
              errorLineIndex,
            );
            state = state.copyWith(
              episodes: errorEpisodes,
              playLines: playLines,
              currentLineIndex: errorLineIndex,
              currentEpIndex: errorEpisodes.indexWhere((e) => e.url == args.ep),
              sourceName: entry.info.name,
              description: description,
              cover: cover,
            );
          }
        } on Object catch (detailError) {
          AppLogger.w(
            LogTag.player,
            'load detail for error fallback failed',
            detailError,
          );
          if (epoch == _requestEpoch) {
            state = state.copyWith(detailFailed: true);
          }
        }
        throw watchError;
      }
      final resolvedStream = stream!;

      try {
        await loadDetail();
      } on Object catch (e) {
        // 已拿到 stream，详情失败不阻断播放；标记失败让 UI 提供
        // 「重试加载选集」入口（episodes 此时为空）。
        AppLogger.w(LogTag.player, 'load detail after watch failed', e);
        state = state.copyWith(detailFailed: true);
      }
      if (title.isNotEmpty) args = args.copyWith(title: title);
      // args.ep 可能属于非首条线路（历史/分享直入）：先定位所属线路，
      // 再用该线路的选集算下标，保证 episodes 与 currentLineIndex 一致。
      final lineIndex = _lineIndexFor(playLines, episodes, args.ep);
      final currentEpisodes = _episodesOfLine(playLines, episodes, lineIndex);
      final index = currentEpisodes.indexWhere((e) => e.url == args.ep);

      final history = await ref
          .read(watchHistoryRepositoryProvider)
          .forBangumi(args.src, args.bangumi);
      var resumeMs = 0;
      final watched = latestHistoryForEpisode(
        history,
        episodeUrl: args.ep,
        episodeIndex: index,
        episodeTitle: index >= 0 ? currentEpisodes[index].title : '',
        episodeTitleUnique:
            index >= 0 &&
            currentEpisodes
                    .where((e) => e.title == currentEpisodes[index].title)
                    .length ==
                1,
      );
      if (watched != null) {
        // 上次看到接近片尾：视为看完，从头开始，避免一进来就 seek 到结尾。
        final finished =
            watched.durationMs > 0 &&
            watched.positionMs >= watched.durationMs - 5000;
        resumeMs = finished ? 0 : watched.positionMs;
      }

      // 已被更新的请求取代：放弃本次结果，避免旧请求覆盖用户最后选择。
      if (epoch != _requestEpoch) return;
      state = state.copyWith(
        args: args,
        loading: false,
        episodes: currentEpisodes,
        playLines: playLines,
        currentLineIndex: lineIndex,
        sourceName: entry.info.name,
        currentEpIndex: index,
        description: description,
        cover: cover,
      );
      await _open(resolvedStream, resumeMs: resumeMs, epoch: epoch);
      // L1/L2：后台预载下一集（不阻塞起播）。
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
      if (epoch != _requestEpoch) return;
      AppLogger.e(LogTag.player, 'load failed', e);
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
      AppLogger.w(
        LogTag.player,
        'retry detail skipped: plugin missing ${args.src}',
      );
      return;
    }
    state = state.copyWith(detailFailed: false);
    try {
      final detail = await ref
          .read(pluginManagerProvider.notifier)
          .callDetail(entry, args.bangumi);
      if (detail == null) {
        AppLogger.w(LogTag.player, 'retry detail returned null');
        state = state.copyWith(detailFailed: true);
        return;
      }
      final lines = detail.playLines;
      final lineIndex = _lineIndexFor(lines, detail.episodes, state.args.ep);
      final currentEpisodes = _episodesOfLine(
        lines,
        detail.episodes,
        lineIndex,
      );
      final index = currentEpisodes.indexWhere((e) => e.url == state.args.ep);
      state = state.copyWith(
        episodes: currentEpisodes,
        playLines: lines.isNotEmpty ? lines : null,
        currentLineIndex: lineIndex,
        sourceName: entry.info.name,
        description: detail.description,
        cover: detail.cover,
        currentEpIndex: index >= 0 ? index : state.currentEpIndex,
        detailFailed: false,
      );
    } on Object catch (e) {
      AppLogger.w(LogTag.player, 'retry detail failed', e);
      state = state.copyWith(detailFailed: true);
    }
  }

  /// 换集：复用单例 Player，只重新取流 + open()。
  /// [lineIndex] 非空时同时切换当前线路（播放线路列表点选）；
  /// [resumeMs] 非空时从指定位置续播（切线路沿用当前位置），否则从头起播。
  Future<void> switchEpisode(
    String episodeUrl, {
    int? lineIndex,
    int? resumeMs,
  }) async {
    // 点当前正在播的集：no-op，避免从头重播丢掉观看进度。
    // 用「是否真的有媒体在播」判断，而不是 started——seek 重开期间
    // started 会短暂为 false，不能因此把当前集从头重播。
    // 显式指定另一条线路时不算重复点击（两线路可能有相同 URL）。
    if (episodeUrl == state.args.ep &&
        (lineIndex == null || lineIndex == state.currentLineIndex) &&
        (_session.activeMediaUrl != null || state.started)) {
      return;
    }
    final line = lineIndex == null
        ? null
        : (lineIndex >= 0 &&
              lineIndex < state.playLines.length &&
              (lineIndex != state.currentLineIndex ||
                  episodeUrl != state.args.ep))
        ? state.playLines[lineIndex]
        : null;
    if (lineIndex != null && line == null) return;
    // 换集前先把上一集最新进度落库并刷新选集格的观看进度条。
    unawaited(saveProgress());
    final epoch = ++_requestEpoch;
    _session.startupRetries = 0;
    // 换集窗口内清空媒体引用：双击/拖动 seek 不能落到上一集。
    // 同时丢掉上一集可能残留的 seek 冻结帧（新旧画面混叠）。
    _session.frameClearTimer?.cancel();
    seekFrame.value = null;
    _session.clearMedia();
    final args = state.args.copyWith(ep: episodeUrl);
    final nextEpisodes = line?.episodes ?? state.episodes;
    var index = nextEpisodes.indexWhere((e) => e.url == episodeUrl);
    // 目标线路是另一套 URL：按位置对齐（先按旧集下标，再按 URL 反查，
    // 越界落末集），保证 currentEpIndex 与线路剧集序号一致。
    if (index < 0 && line != null) {
      var pos = state.currentEpIndex;
      if (pos < 0 || pos >= state.episodes.length) {
        pos = state.episodes.indexWhere((e) => e.url == state.args.ep);
      }
      if (pos < 0 || pos >= nextEpisodes.length) pos = nextEpisodes.length - 1;
      index = pos;
    }
    _pendingErrorTimer?.cancel();
    // 先停旧集：下面解析新流要等待，取流失败时不能出现
    // 「整页错误 + 旧集声音还在放」；同时清掉旧集进度，避免新集
    // 尚未起播就被判定 started。
    _playerCall('pause on switch', () => ref.read(playerProvider).pause());
    _session.position = Duration.zero;
    _session.duration = Duration.zero;
    _session.mediaReady = false;
    state = state.copyWith(
      args: args,
      loading: true,
      error: null,
      episodes: line?.episodes,
      currentLineIndex: line == null ? null : lineIndex,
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
      await _open(stream, resumeMs: resumeMs ?? 0, epoch: epoch);
      unawaited(_preloadNext(entry));
    } on Object catch (e) {
      if (epoch != _requestEpoch) return;
      AppLogger.e(LogTag.player, 'switch episode failed', e);
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// 切线路：保持当前集数，换到目标线路同集；无对应集时落到该线路首集。
  Future<void> selectLine(int lineIndex) async {
    final lines = state.playLines;
    if (lineIndex < 0 ||
        lineIndex >= lines.length ||
        lineIndex == state.currentLineIndex) {
      return;
    }
    final target = _episodeAtSamePosition(
      lines[lineIndex],
      currentEpIndex: state.currentEpIndex,
      currentEpisodes: state.episodes,
      currentEpUrl: state.args.ep,
    );
    if (target == null) return;
    // 同集换源沿用当前播放位置，避免从头起播后落库覆盖原线路进度。
    final resumeMs = _session.position.inMilliseconds;
    await switchEpisode(target.url, lineIndex: lineIndex, resumeMs: resumeMs);
  }

  static List<Episode> _episodesOfLine(
    List<PlayLine> lines,
    List<Episode> fallback,
    int lineIndex,
  ) {
    if (lineIndex >= 0 && lineIndex < lines.length) {
      final lineEpisodes = lines[lineIndex].episodes;
      if (lineEpisodes.isNotEmpty) return lineEpisodes;
    }
    return fallback;
  }

  static int _lineIndexFor(
    List<PlayLine> lines,
    List<Episode> episodes,
    String currentEp,
  ) {
    if (lines.isEmpty) return -1;
    final line = lines.indexWhere(
      (l) => l.episodes.any((e) => e.url == currentEp),
    );
    if (line >= 0) return line;
    // 宿主 args.ep 不在 playlines 中（如旧数据/直链）：与 episodes 同源则视为首线路。
    final ep = episodes.indexWhere((e) => e.url == currentEp);
    final first = lines.first.episodes;
    if (ep >= 0 &&
        ep < episodes.length &&
        ep < first.length &&
        episodes[ep].url == first[ep].url) {
      return 0;
    }
    return -1;
  }

  static Episode? _episodeAtSamePosition(
    PlayLine line, {
    required int currentEpIndex,
    required List<Episode> currentEpisodes,
    required String currentEpUrl,
  }) {
    final eps = line.episodes;
    if (eps.isEmpty) return null;
    var pos = currentEpIndex;
    if (pos < 0 || pos >= currentEpisodes.length) {
      pos = currentEpisodes.indexWhere((e) => e.url == currentEpUrl);
    }
    if (pos < 0 || pos >= eps.length) return eps.last;
    return eps[pos];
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
          .callWatch(entry, nextUrl, timeout: PluginManager.backgroundTimeout);
      if (stream == null) return;
      // 解析期间用户换了集：这集的"下一集"已不属于当前播放上下文。
      if (state.args.ep != originEp) return;
      // 只缓存直链供换集免解析等待；**不加入播放单**——media_kit 会在
      // 当前项 EOF 后自动推进到下一项，但 App 没有 completed 监听，
      // 会出现「画面换了、状态/标题仍停在旧集」，进度还会写到错误集。
      ref.read(preloadedStreamsProvider.notifier).store(nextUrl, stream);
    } on Object catch (e) {
      // L2：预载失败不影响当前播放，留痕。
      AppLogger.w(LogTag.player, 'preload next failed', e);
    }
  }

  /// 打开流：open() 后立即推 playing=true（media_kit 行为），
  /// 起播判定只用 position > 0 && duration > 0。
  ///
  /// 起播关键路径只保留一次本地预取（有上限）：宿主把 m3u8 拉一次（必要时
  /// 过滤广告）交给本地服务，避免 mpv 自己拉两遍（lavf 探测 + HLS demuxer
  /// 各一遍，含 302 与两次 TLS 握手）。其余网络预处理——https 降级探活、
  /// CDN 吞吐探测、HLS 列表预取——都不阻塞 open()，放在后台任务
  /// （[_warmNetwork] / [_warmPlaylist]）。
  Future<void> _open(
    StreamInfo stream, {
    required int resumeMs,
    required int epoch,
    bool endGuard = true,
    bool refreshCdn = true,
  }) async {
    final player = ref.read(playerProvider);
    // 记录本次进页的初始音量（换集不会覆盖，仍以进页时为准）。
    _session.initialVolume ??= player.state.volume;
    _attachStreamListeners(player);
    _session.beginOpen(resumeMs: resumeMs);
    _pausedFrameWatch?.cancel();
    _pausedFrameWatch = null;
    if (state.ended) state = state.copyWith(ended: false);
    // 退页代际：只有「本次 open 期间页面被 detach」才需要事后 stop，
    // 被更新的请求取代时媒体已归新请求，不能 stop（R2-01 第二道防线）。
    final exitSeq = _exitSeq;
    // 缓冲调优只影响建流参数：等它完成再 open，但设总上限，超时照常起播。
    await ref
        .read(playerTuningProvider)
        .timeout(const Duration(seconds: 4), onTimeout: () {});
    if (epoch != _requestEpoch) return;

    if (stream.hasNetwork) {
      AppLogger.i(
        LogTag.player,
        'network: resolve=${stream.resolve.name} '
        'hosts=${stream.declaredHosts.length}',
      );
    }
    // 每次 open 先重置代理侧的解析策略（单例播放器，上一集的声明不延续）。
    final action = networkActionFor(stream, refreshCdn: refreshCdn);
    final systemDns =
        action == NetworkAction.systemDns ||
        (action == NetworkAction.adoptDeclared &&
            stream.resolve == StreamResolve.system);
    CdnProxy.instance.useSystemDns(systemDns ? Uri.parse(stream.url) : null);
    final refreshNetwork =
        refreshCdn &&
        (action == NetworkAction.prefer ||
            action == NetworkAction.adoptDeclared);

    // 广告插播的 m3u8 会让 ffmpeg 时间轴重置 → mpv 跳回开头。用户没有
    // 自配代理时，由宿主预取一次列表（必要时过滤广告，无广告也镜像）并
    // 从本地提供给 mpv：mpv 自己拉会拉两遍（lavf 探测 + HLS demuxer 各
    // 一遍，含 302 与两次 TLS 握手，高 RTT 链路上是起播最大头）。预取
    // 限时等待，超时先播原始地址（预取后台继续并缓存，下次打开命中）。
    var mediaUrl = stream.url;
    var localPlaylist = false;
    var filteredPlaylist = false;
    _session.durationHint = null;
    final userProxyEmpty = (ref.read(proxyProvider).url ?? '').isEmpty;
    final isM3u8 = isM3u8Url(stream.url);
    if (userProxyEmpty && isM3u8) {
      final cached = HlsPlaylistServer.instance.peek(stream.url);
      final prepared =
          cached ??
          await HlsPlaylistServer.instance
              .prepare(
                stream.url,
                stream.headers,
                viaProxy: stream.resolve != StreamResolve.none,
              )
              .timeout(playlistPrefetchTimeout, onTimeout: () => null);
      if (epoch != _requestEpoch) return;
      if (prepared != null) {
        mediaUrl = prepared.url;
        localPlaylist = true;
        filteredPlaylist = prepared.filtered;
        _session.durationHint = prepared.duration;
      }
    }
    // 续播点离片尾太近（历史被拖到过 EOF 时会出现）→ 从头播，
    // 避免一进页就 seek 到 EOF 边界触发 HLS demuxer 的时间轴错乱。
    final hint = _session.durationHint;
    if (endGuard &&
        hint != null &&
        _session.resumePosition > hint - const Duration(seconds: 60)) {
      _session.resumePosition = Duration.zero;
      _session.seekApplied = true;
    }
    await _net.applyProxy(
      player,
      originalUrl: stream.url,
      localPlaylist: localPlaylist,
      resolve: stream.resolve,
    );
    if (epoch != _requestEpoch) return;
    // 起播后的后台预热：CDN 节点优选 + HLS 列表预取过滤（都不阻塞 open）。
    final warmNetwork = refreshNetwork
        ? _net.warmNetwork(stream, action, epoch)
        : Future<void>.value();
    final warmPlaylist = userProxyEmpty && isM3u8 && !localPlaylist
        ? _net.warmPlaylist(stream)
        : Future<void>.value();
    try {
      // K-13：media_kit 的调用串行于静态全局锁，open 无超时挂住会连带
      // 阻塞 stop/dispose。超时视为起播失败（原生调用无法取消，只能
      // 放弃等待）。
      await player
          .open(
            Media(mediaUrl, httpHeaders: stream.headers),
            // 退页/切后台后到达的 open 不能起播（否则首页/后台开始出声）。
            // 退页（detach）另由下面的 exitSeq 兜底卸载媒体。
            play: _attached && !_backgrounded,
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException catch (e) {
      AppLogger.w(LogTag.player, 'open timeout after 15s', e);
      _stopStaleMediaAfterTimeout(player, epoch);
      throw const SourceException('起播超时，请重试');
    }
    // 后台到达：媒体已装载但保持暂停，回前台由用户继续。
    if (_backgrounded) {
      try {
        await player.pause().timeout(const Duration(seconds: 5));
      } on Object {
        // 平台未初始化（测试）时忽略。
      }
    }
    // 第二道防线：open 在途时页面被 detach（退页/切后台）→ 卸载刚打开
    // 的媒体。必须先判 detach 代际且仍处于 detach：detach 同时会递增
    // epoch，被更新请求取代时媒体已归新请求，都不能在这里 stop（会误杀）。
    if (!_attached && exitSeq != _exitSeq) {
      try {
        await player.stop().timeout(const Duration(seconds: 5));
      } on Object {
        // 平台未初始化（测试）时忽略。
      }
      return;
    }
    if (epoch != _requestEpoch) return;
    _session.activeStream = stream;
    _session.activeMediaUrl = mediaUrl;
    _session.activeHeaders = stream.headers;
    _session.activeLocalPlaylist = localPlaylist;
    _session.activeFilteredPlaylist = filteredPlaylist;
    _session.mediaReady = true;
    unawaited(warmNetwork);
    unawaited(warmPlaylist);
    // 会话级 state 已复位（rate=1.0），但单例 mpv 仍带着上一会话的倍速，
    // 这里按当前 state 重新下发（R2-04 + OPT-04）。
    try {
      await player.setRate(state.rate).timeout(const Duration(seconds: 5));
    } on Object {
      // 平台未初始化（测试）时忽略。
    }
    // setRate 期间可能已退页：不能再武装看门狗（会随退页被取消后又复活）。
    if (epoch != _requestEpoch) return;
    _startStartupWatch(epoch);
  }

  /// 起播超时兜底：open 成功但 30s 内没有首帧（黑洞连接/直播无数据，
  /// mpv 不报错也不产生 position tick）→ 可重试错误，避免永远转圈。
  /// 慢 CDN 首片 TLS+拉流实测可到 20s+，20s 会误杀（真机 vdm8 源）。
  void _startStartupWatch(int epoch) {
    _startupWatch?.cancel();
    _startupWatch = Timer(const Duration(seconds: 30), () {
      if (epoch != _requestEpoch) return;
      if (!_session.mediaReady ||
          state.started ||
          state.hasError ||
          state.loading) {
        return;
      }
      // R2-09：后台期间（用户暂停）先不拉起播放；用户回前台点播放
      // 会清掉标记（[toggle]）并重挂看门狗（[rearmStartupWatch]）。
      if (_session.userPaused || _backgrounded) return;
      // 慢/抖源自动重开：每次重开由 _reopenAt 重新挂看门狗。
      if (_session.startupRetries < 2) {
        _session.startupRetries++;
        AppLogger.i(
          LogTag.player,
          'startup timeout, auto retry ${_session.startupRetries}/2',
        );
        state = state.copyWith(retrying: true, error: null, stalled: false);
        unawaited(retryPlayback());
        return;
      }
      state = state.copyWith(
        error: const SourceException('起播超时，请重试'),
        retrying: false,
      );
    });
  }

  /// K-13：fire-and-forget 的 player 调用同样要带超时并吞掉异常——这些
  /// 调用本就不等结果，但一个永久挂住的 future 会把回调/错误泄成未捕获
  /// 异步异常，也让排障看不到「卡在哪一步」。超时不会取消原生调用（
  /// media_kit 无取消能力），只是不再无限期跟随它。
  void _playerCall(
    String label,
    Future<void> Function() call, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    Future<void> invoked;
    try {
      invoked = call();
    } on Object catch (e) {
      // 播放器实例构造失败（测试环境未初始化 media_kit）等同步异常。
      AppLogger.w(LogTag.player, '$label failed', e);
      return;
    }
    unawaited(
      invoked.timeout(timeout).catchError((Object e) {
        AppLogger.w(LogTag.player, '$label failed', e);
      }),
    );
  }

  /// K-13：open 超时后的兜底卸载。原生 open 无法取消，只能在它最终释放
  /// 全局锁后立刻 stop。仅当代际未变时才停：被新请求取代时，新 open 已
  /// 排在同一把锁的队列里，会自行覆盖旧媒体，这里插手反而会误杀新流。
  void _stopStaleMediaAfterTimeout(Player player, int epoch) {
    if (epoch != _requestEpoch) return;
    unawaited(
      player.stop().timeout(const Duration(seconds: 5)).catchError((Object e) {
        AppLogger.w(LogTag.player, 'stop after open timeout failed', e);
      }),
    );
  }

  /// 它可能在后台就已触发（被 `_session.userPaused` 早退）而失效；回前台重建一次，
  /// 避免「媒体还在、started=false」永久转圈、无错误无重试。
  /// 由页面在 `resumed` 时调用（内部自检是否真的需要）。
  ///
  /// 这里**不清** `_session.userPaused`：仍处暂停态时回调会自行早退、不拉起播放；
  /// 用户点播放（[toggle]）清掉该标记后会再次重建并生效。
  void rearmStartupWatch() {
    // 已回前台：后续 open 恢复为自动起播（否则换集会被误判成后台而暂停）。
    _backgrounded = false;
    if (!_session.mediaReady ||
        state.started ||
        state.hasError ||
        state.loading) {
      return;
    }
    _startStartupWatch(_requestEpoch);
  }

  /// 当前流订阅所绑定的请求代际：与 [_requestEpoch] 不一致时必须重建，
  /// 否则上一媒体建的回调会把旧集事件写进新集（R2-02）。
  int _listenerEpoch = -1;

  void _attachStreamListeners(Player player) {
    if (_positionSub != null && _listenerEpoch == _requestEpoch) return;
    if (_positionSub != null) _cancelStreamListeners();
    final openId = _requestEpoch;
    _listenerEpoch = openId;
    _positionSub = player.stream.position.listen((position) {
      if (openId != _requestEpoch) return;
      // 新流 open 完成前的 tick（换集解析期间旧媒体的尾巴）不可信，
      // 既不能推进进度，也不能把新集误判成已起播。
      if (!_session.mediaReady) return;
      // 有进度 = 流已恢复：清掉停滞看门狗留下的可重试错误页。
      if (state.hasError && state.started) {
        state = state.copyWith(error: null, stalled: false);
      }
      final total = _session.durationHint ?? player.state.duration;
      _session.duration = total;
      // seek 乐观值：播放器到位（±2s）或超过 3s 就交还真实位置。
      final visual = _session.seekVisual;
      if (visual != null &&
          ((position - visual).abs() <= const Duration(seconds: 2) ||
              playerNow().difference(_session.seekVisualAt!) >
                  const Duration(seconds: 3))) {
        _session.seekVisual = null;
      }
      // 新流已推进 0.3s = 帧在正常上屏，可以立即撤掉冻结帧。
      if (seekFrame.value != null &&
          _session.resumePosition > Duration.zero &&
          position >=
              _session.resumePosition + const Duration(milliseconds: 300)) {
        _session.frameClearTimer?.cancel();
        seekFrame.value = null;
      }
      // 旧版 ffmpeg 的 HLS seek 偶发把时间轴推过片尾；主流播放器都
      // 不会让当前时间超过总时长，这里直接夹住，进度落库也一并受控。
      _session.position = total > Duration.zero && position > total
          ? total
          : position;
      _session.lastProgressAt = playerNow();
      if (state.stalled) state = state.copyWith(stalled: false);
      if (!state.started &&
          position > Duration.zero &&
          _session.duration > Duration.zero) {
        // 已成功起播：此前缓存的瞬时错误/起播超时都不再需要。
        _pendingErrorTimer?.cancel();
        _startupWatch?.cancel();
        // 起播 tick 早于视频纹理真正刷出首帧：延后 250ms 再撤截图，
        // 并交给 AnimatedSwitcher 做淡出，避免切换瞬间黑一下。
        if (seekFrame.value != null) {
          _session.frameClearTimer?.cancel();
          // 首帧真正上屏通常比 started tick 晚 0.3~0.8s；留足时间再淡出。
          _session.frameClearTimer = Timer(
            const Duration(milliseconds: 700),
            () {
              seekFrame.value = null;
            },
          );
        }
        state = state.copyWith(started: true, error: null, retrying: false);
        _session.lastProgressAt = playerNow();
        _startStallWatch();
        if (!_session.seekApplied) {
          _session.seekApplied = true;
          _playerCall(
            'resume seek',
            () => player.seek(_clampPosition(_session.resumePosition)),
          );
        }
      }
    });
    // 缓冲中：UI 显示小加载环（不遮控制层）。
    _bufferingSub = player.stream.buffering.listen((buffering) {
      if (openId != _requestEpoch) return;
      if (buffering != state.buffering) {
        // 真机排查用：欠载进入/恢复的频率就是「断断续续」的直接证据。
        AppLogger.d(
          LogTag.player,
          buffering ? 'cache underrun' : 'cache recovered',
        );
        // 反馈闭环：已起播后的欠载是节点劣化的实证（吞吐探测只看建连那一
        // 刻）。短窗口内多次欠载由 CdnProxy 排除当前节点并重选，下一次
        // 分片请求就会走新节点，不用等 30s 起播看门狗。
        if (buffering && state.started && !_session.userPaused) {
          final active = _session.activeStream;
          // 用户自配代理时流量不走 CdnProxy，换节点无意义；
          // 扩展声明 system/none 时也没有宿主优选可换。
          final customProxy = ref.read(proxyProvider).url ?? '';
          if (active != null &&
              customProxy.isEmpty &&
              active.resolve == StreamResolve.trusted) {
            unawaited(
              CdnProxy.instance.reportStall(
                Uri.parse(active.url),
                active.headers,
              ),
            );
          }
        }
        state = state.copyWith(buffering: buffering);
      }
    });
    // 正常播完（EOF）：不是卡死，抑制停滞看门狗，避免播完弹「网络超时」。
    // 用户点播放键时 media_kit 会从头重播。
    _completedSub = player.stream.completed.listen((completed) {
      if (openId != _requestEpoch) return;
      if (!completed) return;
      AppLogger.d(LogTag.player, 'playback completed');
      // 播完先记一次最终进度，再停掉周期落库。
      unawaited(saveProgress());
      _session.ended = true;
      _session.userPaused = true;
      state = state.copyWith(
        ended: true,
        buffering: false,
        stalled: false,
        error: null,
      );
    });
    // mpv/ffmpeg 的 HTTP、HLS、缓存日志：只留排障相关行，避免刷屏。
    _logSub ??= player.stream.log.listen((log) {
      if (openId != _requestEpoch) return;
      final lower = log.text.toLowerCase();
      if (!lower.contains('http') &&
          !lower.contains('hls') &&
          !lower.contains('cache') &&
          !lower.contains('connection') &&
          !lower.contains('ffmpeg')) {
        return;
      }
      AppLogger.d(LogTag.mpv, '${log.prefix}/${log.level}: ${log.text}');
    });
    // 缓存健康度采样（仅 debug）：cache-time 长期贴近 0 说明网络跟不上码率。
    if (kDebugMode) {
      _cacheProbe ??= Timer.periodic(const Duration(seconds: 5), (_) {
        if (!state.started) return;
        unawaited(_logCacheStats());
      });
    }
    // 视频真实尺寸：画面比例自适应 + 全屏方向判定（竖屏源竖屏全屏）。
    // 同时作为「新流已解出视频」的首帧证据（暂停态 seek 判定，R2-08）。
    _widthSub = player.stream.width.listen((w) {
      if (openId != _requestEpoch) return;
      if (w != null && w > 0) {
        _session.mediaFrameReady = true;
        if (w != state.videoWidth) state = state.copyWith(videoWidth: w);
      }
    });
    _heightSub = player.stream.height.listen((h) {
      if (openId != _requestEpoch) return;
      if (h != null && h > 0) {
        _session.mediaFrameReady = true;
        if (h != state.videoHeight) state = state.copyWith(videoHeight: h);
      }
    });
    _errorSub = player.stream.error.listen((message) {
      if (openId != _requestEpoch) return;
      if (message.isEmpty) return;
      // 起播后的网络类报错多为 mpv 可自愈的瞬时读失败（tcp/ffurl_read
      // 超时等），mpv 会自行重试，画面/声音通常还在继续。此时升级成
      // 整页错误会把正在播放的页面顶掉，故只留日志。
      if (state.started) {
        AppLogger.w(LogTag.player, 'transient stream error', message);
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
          // 连接类失败（CDN 死节点/黑线路）给「源不可用」而非泛化网络
          // 错误：消息按失败特征归类，引导用户换源而不是反复重试。
          final error = isConnectFailure(message)
              ? SourceException(message)
              : message;
          state = state.copyWith(error: error);
        }
      });
    });
  }

  /// 解绑并置空页面级流订阅（下次 [_attachStreamListeners] 才会重建，
  /// 它的重入守卫是 `_positionSub != null`）。否则退出后 mpv 的日志
  /// 仍会持续转进应用日志，日志文件被刷满。
  void _cancelStreamListeners() {
    for (final sub in [
      _positionSub,
      _errorSub,
      _widthSub,
      _heightSub,
      _bufferingSub,
      _completedSub,
      _logSub,
    ]) {
      unawaited(sub?.cancel());
    }
    _positionSub = null;
    _errorSub = null;
    _widthSub = null;
    _heightSub = null;
    _bufferingSub = null;
    _completedSub = null;
    _logSub = null;
    _listenerEpoch = -1;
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
      read('volume'),
      read('mute'),
      read('aid'),
      read('ao'),
    ]);
    AppLogger.d(
      LogTag.player,
      'cache pos=${_session.position.inSeconds}s dur=${_session.duration.inSeconds}s '
      '${parts.join(' ')}',
    );
  }

  /// 起播后停滞看门狗：12s 无进度 → 缓冲提示；30s 仍无 → 降级为可重试
  /// 错误（否则真正断流会永远定格且没有出口）。
  void _startStallWatch() {
    _stallWatch ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (!state.started || state.hasError || state.loading) return;
      final last = _session.lastProgressAt;
      if (last == null) return;
      bool playing;
      try {
        playing = ref.read(playerProvider).state.playing;
      } on Object {
        return;
      }
      // 用户主动暂停时跳过；流自己停了（playing=false 且不是用户暂停）
      // 继续计时，让定格画面最终降级为可重试错误。
      if (!playing && _session.userPaused) return;
      final idle = playerNow().difference(last).inSeconds;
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

  /// 错误页重试：有当前媒体时就地重开（不重新走插件解析）；
  /// 没有活跃媒体（取流失败）才回退到完整 load。
  ///
  /// https 失效降级只在重试路径上做：部分源 https 已死而 http 仍可用
  /// （实测 v.fengbao14.com）。首次起播不再为它等待探活（短路起播）；
  /// 起播失败点重试时才探测并替换成 http 地址。
  Future<void> retryPlayback() async {
    if (_session.activeMediaUrl != null && _session.activeStream != null) {
      AppLogger.d(LogTag.player, 'retry in place');
      state = state.copyWith(error: null, stalled: false, buffering: false);
      final active = _session.activeStream!;
      final downgraded = await _net.downgradeToHttpIfDead(active);
      if (downgraded.url != active.url) {
        _session.activeStream = downgraded;
        _session.activeMediaUrl = downgraded.url;
        _session.activeHeaders = downgraded.headers;
        _session.activeLocalPlaylist = false;
        _session.activeFilteredPlaylist = false;
      }
      final target = _session.position > Duration.zero
          ? _session.position
          : _session.resumePosition;
      await _reopenAt(target);
      try {
        if (!ref.read(playerProvider).state.playing) {
          await ref
              .read(playerProvider)
              .play()
              .timeout(const Duration(seconds: 5));
        }
      } on Object {
        // 平台未初始化（测试）/超时：忽略，_reopenAt 自己已有错误出口。
      }
      return;
    }
    await load(state.args);
  }

  /// 播完后重播：有当前媒体就从 0 重开（过滤列表走重开，普通源 seek 0）。
  Future<void> replay() async {
    _session.ended = false;
    state = state.copyWith(ended: false, stalled: false, error: null);
    if (_session.activeMediaUrl != null && _session.activeStream != null) {
      await _reopenAt(Duration.zero);
    } else {
      try {
        await ref
            .read(playerProvider)
            .seek(Duration.zero)
            .timeout(const Duration(seconds: 5));
      } on Object {
        // 平台未初始化（测试）时忽略。
      }
    }
    try {
      if (!ref.read(playerProvider).state.playing) {
        await ref
            .read(playerProvider)
            .play()
            .timeout(const Duration(seconds: 5));
      }
    } on Object {
      // 忽略。
    }
  }

  void toggle() {
    final player = ref.read(playerProvider);
    final wasPlaying = player.state.playing;
    // 记录用户意图（pause 后 state.playing 可能异步才更新）。
    _session.userPaused = wasPlaying;
    if (!wasPlaying && _session.ended) {
      // 播完后再点播放：media_kit 会从头重播。
      _session.ended = false;
      state = state.copyWith(ended: false);
    }
    // 重新起播：刷新起播看门狗窗口（后台恢复时挂的表可能已临近超时，
    // 不能让它刚点播放就误判起播超时）。
    if (!wasPlaying) rearmStartupWatch();
    if (!wasPlaying && state.started) {
      // 恢复播放：刷新停滞计时基准并确保看门狗在跑（暂停态 seek 路径
      // 只由首帧看门狗置 started，可能没挂 stall watch）。
      _session.lastProgressAt = playerNow();
      _startStallWatch();
    }
    _playerCall(wasPlaying ? 'pause on toggle' : 'play on toggle', () {
      return wasPlaying ? player.pause() : player.play();
    });
  }

  /// 切后台/退页：暂停单例 Player，保留媒体与看门狗（回前台继续用）。
  /// `_session.userPaused` 置真让看门狗回调不再自动拉起播放，并在 [_open] 里阻止
  /// **在途**的 open 以 play:true 起播（R2-01 的 Home 键路径）。
  /// 测试环境 media_kit 未初始化等场景静默忽略。
  void pauseOnExit() {
    _session.userPaused = true;
    _backgrounded = true;
    _playerCall('pause on exit', () => ref.read(playerProvider).pause());
  }

  /// 退页收尾：作废所有在途请求 + 停掉页面级定时器与流订阅，并**卸载
  /// 媒体**（`stop()`，不 dispose Player 因此不影响下次进页快启）。
  ///
  /// 真机 2026-12-05 现象：退出播放页后日志仍在刷 HLS 分片请求、失败还
  /// 无限重试。原因：只 pause 的话 mpv 在暂停态继续预读缓存
  /// （cache-secs=300），且 debug 的 mpv 日志订阅 / 5s 缓存探针都没停。
  /// 这套定时器是页面级的，必须随页面一起结束（provider 非 autoDispose，
  /// `ref.onDispose` 在退页时不会执行）。
  void detachPage() {
    _startExitWork();
    // stop 只卸载当前媒体、释放 demuxer 缓存（约 96MB），
    // 下次 load() 会重新 open，无需恢复逻辑。
    _playerCall('stop on detach', () => ref.read(playerProvider).stop());
  }

  void _startExitWork() {
    // 作废在途 load()/switchEpisode()/_reopenAt()：慢源解析中退页，
    // 之后到达的 `_open` 不得再 open(play:true) 让后台出声（R2-01）。
    _requestEpoch++;
    _exitSeq++;
    _attached = false;
    _session.userPaused = true;
    _stallWatch?.cancel();
    _stallWatch = null;
    _cacheProbe?.cancel();
    _cacheProbe = null;
    _startupWatch?.cancel();
    _startupWatch = null;
    _pendingErrorTimer?.cancel();
    _pendingErrorTimer = null;
    _pausedFrameWatch?.cancel();
    _pausedFrameWatch = null;
    _session.frameClearTimer?.cancel();
    _cancelStreamListeners();
  }

  /// 恢复进入播放页时的播放器音量（切后台/退出播放页时调用）。
  /// 用户要求：音量调节只在播放页生效，离开即回到初始值。
  void restoreInitialVolume() {
    final volume = _session.initialVolume;
    if (volume == null) return;
    _playerCall(
      'restore volume',
      () => ref.read(playerProvider).setVolume(volume.clamp(0.0, 100.0)),
    );
  }

  /// 对外展示的总时长：过滤播放列表时用 EXTINF 之和，避免 mpv 在
  /// HLS seek 后把 duration 改成缓存终点导致进度条/总时长乱跳。
  Duration displayDuration(Duration mpvDuration) =>
      _session.durationHint ?? mpvDuration;

  /// 对外展示的当前进度：seek 后先显示目标位置（乐观值），
  /// 且不超过总时长（与主流播放器一致）。
  Duration displayPosition(Duration mpvPosition) {
    final visual = _session.seekVisual;
    final value = visual ?? mpvPosition;
    final total = _session.durationHint ?? _session.duration;
    if (total > Duration.zero && value > total) return total;
    return value < Duration.zero ? Duration.zero : value;
  }

  /// 把 seek 目标限制在 [0, 总时长-10s]，避免拖到片尾触发 HLS demuxer
  /// 的 EOF/回绕边界。
  Duration _clampPosition(Duration target) {
    final total =
        _session.durationHint ??
        (_session.duration > Duration.zero ? _session.duration : null);
    final lower = target < Duration.zero ? Duration.zero : target;
    if (total != null && total > const Duration(seconds: 20)) {
      final max = total - const Duration(seconds: 10);
      return lower > max ? max : lower;
    }
    return lower;
  }

  Future<void> seekTo(Duration position) async {
    // 加载/换集/seek 重开窗口内忽略 seek：此时没有可信的当前媒体。
    if (state.loading || !_session.mediaReady) return;
    // 元数据未就绪（duration 未知）时不允许 seek，否则会提交 seekTo(0)，
    // 本地列表模式下还会白白重开整条流。
    if ((_session.durationHint ?? _session.duration) <= Duration.zero) return;
    // seek 期间本来就没有进度，别让停滞看门狗误判。
    _session.lastProgressAt = playerNow();
    final target = _clampPosition(position);
    AppLogger.d(
      LogTag.player,
      'seek ${target.inSeconds}s (from ${_session.position.inSeconds}s, '
      'total ${(_session.durationHint ?? _session.duration).inSeconds}s)',
    );
    // 播完后拖进度条：清掉结束标记（否则结束面板常驻、5s 落库永久跳过）
    // 并按目标续播。
    final wasEnded = _session.ended;
    if (wasEnded) {
      _session.ended = false;
      _session.userPaused = false;
      state = state.copyWith(ended: false);
    }
    _session.seekVisual = target;
    _session.seekVisualAt = playerNow();
    if (_session.activeFilteredPlaylist && _session.activeMediaUrl != null) {
      await _reopenAt(target, forcePlay: wasEnded ? true : null);
      return;
    }
    _session.position = target;
    // K-13：seek 挂住会占全局锁；超时只记日志，不弹错误页（画面仍在，
    // 用户可以再拖一次）。_session.seekVisual 到期会自然交还真实位置。
    try {
      final player = ref.read(playerProvider);
      await player.seek(target).timeout(const Duration(seconds: 5));
      if (wasEnded) {
        await player.play().timeout(const Duration(seconds: 5));
      }
    } on TimeoutException catch (e) {
      AppLogger.w(LogTag.player, 'seek timeout after 5s', e);
    } on Object {
      // 平台未初始化（测试）时忽略。
    }
  }

  /// 本地过滤播放列表下，旧版 ffmpeg 的 HLS seek 会丢 seek/推错时间轴，
  /// 直接以目标位置重开同一条流（列表已在本地，重开很快）。
  Future<void> _reopenAt(Duration target, {bool? forcePlay}) async {
    final player = ref.read(playerProvider);
    final wasPlaying = forcePlay ?? player.state.playing;
    final epoch = ++_requestEpoch;
    // 重开即换媒体：流回调必须重绑到新代际，否则新流的 tick 全被旧
    // 回调的代际守卫丢掉，画面永久定格（R2-02）。
    _attachStreamListeners(player);
    AppLogger.d(LogTag.player, 'reopen @ ${target.inSeconds}s');
    _session.mediaReady = false;
    _session.mediaFrameReady = false;
    _session.position = target;
    _session.resumePosition = target;
    _session.seekApplied = false;
    _session.lastProgressAt = playerNow();
    final exitSeq = _exitSeq;
    // 起播判定按新流重来：首个 tick 会触发 seek 到目标位置。
    state = state.copyWith(started: false, stalled: false, buffering: false);
    try {
      await _net.applyProxy(
        player,
        originalUrl: _session.activeStream?.url ?? '',
        localPlaylist: _session.activeLocalPlaylist,
        resolve: _session.activeStream?.resolve ?? StreamResolve.trusted,
      );
      if (epoch != _requestEpoch) return;
      // 先截下当前帧盖住黑屏，起播后再撤掉。
      // K-02：screenshot 持 media_kit 全局锁且无取消能力——mpv 无可用帧/
      // demuxer 卡住时会永久挂住，连带阻塞 open/stop/dispose。1s 超时后
      // 降级为不盖冻结帧，**继续执行下面的 open**（绝不 return）。
      Uint8List? frame;
      try {
        frame = await player
            .screenshot(format: 'image/jpeg')
            .timeout(const Duration(seconds: 1));
      } on Object catch (e) {
        AppLogger.d(LogTag.player, 'seek screenshot failed: $e');
        frame = null;
      }
      if (epoch != _requestEpoch) return;
      seekFrame.value = frame;
      try {
        await player
            .open(
              Media(
                _session.activeMediaUrl!,
                httpHeaders: _session.activeHeaders,
              ),
              play: wasPlaying,
            )
            .timeout(const Duration(seconds: 15));
      } on TimeoutException catch (e) {
        AppLogger.w(LogTag.player, 'reopen open timeout after 15s', e);
        _stopStaleMediaAfterTimeout(player, epoch);
        if (epoch != _requestEpoch) return;
        // 放弃等待：给可重试错误出口，不留永久定格/转圈。
        _session.mediaReady = true;
        seekFrame.value = null;
        state = state.copyWith(error: const SourceException('起播超时，请重试'));
        return;
      }
      if (epoch != _requestEpoch) return;
      // 重开在途时退页：卸载刚打开的媒体（与 [_open] 同一道防线）。
      if (!_attached && exitSeq != _exitSeq) {
        try {
          await player.stop().timeout(const Duration(seconds: 5));
        } on Object {
          // 平台未初始化（测试）时忽略。
        }
        return;
      }
      if (!wasPlaying) {
        await player.seek(target).timeout(const Duration(seconds: 5));
        _session.seekApplied = true;
        // R2-08：暂停态 seek 不会有 position tick，**不能**凭此伪造
        // `started=true`（否则冻结帧被撤 → 黑屏、无加载环、无错误）。
        // 保持未起播，改用首帧证据（视频尺寸）判定，并挂暂停态看门狗。
        _startPausedFrameWatch(epoch);
      }
      _session.mediaReady = true;
      _session.lastProgressAt = playerNow();
      // 重开同样要有起播超时兜底，否则卡住会一直转圈、无错误可重试。
      _startStartupWatch(epoch);
      // 兜底：起播后 3s 内仍要撤掉截图（未起播则保留，避免黑屏）。
      unawaited(
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (epoch == _requestEpoch && state.started) {
            seekFrame.value = null;
          }
        }),
      );
    } on Object catch (e) {
      AppLogger.w(LogTag.player, 'reopen seek failed', e);
      _session.mediaReady = true;
      seekFrame.value = null;
      state = state.copyWith(error: const SourceException('拖动进度失败，请重试'));
    }
  }

  /// 暂停态 seek 后的首帧看门狗（R2-08）：暂停时 mpv 不产生 position
  /// tick，改以「视频轨道尺寸已知」（mpv 解出视频头/首帧后 width > 0）
  /// 作为真实证据；超时仍无证据则报可重试错误，不留下无出口的转圈/黑屏。
  void _startPausedFrameWatch(int epoch) {
    _pausedFrameWatch?.cancel();
    var waited = 0;
    _pausedFrameWatch = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (epoch != _requestEpoch) {
        timer.cancel();
        _pausedFrameWatch = null;
        return;
      }
      waited++;
      if (state.hasError || state.started) {
        // 已有出口（错误页/已起播）：看门狗收工。
        timer.cancel();
        _pausedFrameWatch = null;
        return;
      }
      // 只认本轮 open 后的**新**尺寸事件（media_kit 的 width/height 流在
      // open 时会先置 null 再发新值），不能用 state.videoWidth——它可能
      // 还是上一段媒体/上一轮 seek 的旧值，会把黑屏误判成已起播。
      if (_session.mediaFrameReady) {
        timer.cancel();
        _pausedFrameWatch = null;
        if (!state.started) {
          // 首帧已在解码器里（非黑屏），撤冻结帧走 started 即可。
          seekFrame.value = null;
          state = state.copyWith(
            started: true,
            error: null,
            retrying: false,
            stalled: false,
          );
        }
        _startStallWatch();
        return;
      }
      if (waited >= 15) {
        timer.cancel();
        _pausedFrameWatch = null;
        state = state.copyWith(
          error: const SourceException('起播超时，请重试'),
          retrying: false,
        );
      }
    });
  }

  Future<void> skip(Duration offset) => seekTo(
    _session.position + offset < Duration.zero
        ? Duration.zero
        : _session.position + offset,
  );

  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    // K-13：setRate 也排队于全局锁，挂住会连带阻塞后续 open/dispose。
    try {
      await ref
          .read(playerProvider)
          .setRate(rate)
          .timeout(const Duration(seconds: 5));
    } on Object catch (e) {
      // 超时/平台未初始化：UI 倍速已更新，播放器下轮 open 会重新下发。
      AppLogger.w(LogTag.player, 'setRate failed', e);
    }
  }

  /// 当前倍速（跨媒体保留：倍速是会话偏好，不随 load() 复位）。
  /// 单例 mpv 换流后仍带着它，[_open] 每次重新下发。
  double get rate => state.rate;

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
  ///
  /// [onlyWhilePlaying]：页面 5s 周期落库专用——暂停挂页时跳过写库；
  /// 暂停/退出/切后台/换集走默认值仍会显式落库。
  Future<void> saveProgress({bool onlyWhilePlaying = false}) async {
    if (_session.ended) return;
    final args = state.args;
    if (!args.isValid || !state.started) return;
    if (onlyWhilePlaying) {
      final bool playing;
      try {
        playing = ref.read(playerProvider).state.playing;
      } on Object {
        return; // 测试/无原生环境。
      }
      if (!playing) return;
    }
    final positionMs = _session.position.inMilliseconds;
    final durationMs = _session.duration.inMilliseconds;
    if (positionMs <= 0) return;
    final episodeTitle = currentEpisodeTitle;
    final episodeTitleUnique =
        episodeTitle.isNotEmpty &&
        state.episodes.where((e) => e.title == episodeTitle).length == 1;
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
            episodeIndex: state.currentEpIndex,
            episodeTitleUnique: episodeTitleUnique,
            positionMs: positionMs,
            durationMs: durationMs,
          );
      // 只更新「已追」条目的进度：setProgress 是单条 UPDATE，未追条目
      // 自然是空操作（不会把点播过的条目自动变成追番），无需先 find()。
      if (state.episodes.isNotEmpty && state.currentEpIndex >= 0) {
        final follows = ref.read(followsRepositoryProvider);
        await follows.setProgress(
          sourcePackage: args.src,
          bangumiUrl: args.bangumi,
          currentEpisode: state.currentEpIndex + 1,
          totalEpisode: state.episodes.length,
        );
      }
      ref.invalidate(
        bangumiHistoryProvider(BangumiRef(src: args.src, url: args.bangumi)),
      );
    } on Object {
      // 落库失败不阻塞播放/退出。
    }
  }
}
