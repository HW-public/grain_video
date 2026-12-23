import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier, kDebugMode;
import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';
import 'package:grain_video/core/net/hls_playlist_server.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/data/db/repositories.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/features/player/providers/network_routing.dart';
import 'package:grain_video/core/constants/log_tags.dart';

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

    /// 本集已正常播完：UI 显示「播放结束 / 重播 / 下一集」。
    this.ended = false,

    /// 起播超时后的自动重开中：UI 显示「网络不稳定，正在重试…」。
    this.retrying = false,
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

  /// 本集已正常播完（UI 显示结束面板）。
  final bool ended;

  /// 起播超时自动重开中（视频区提示「网络不稳定，正在重试…」）。
  final bool retrying;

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
    bool? ended,
    bool? retrying,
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
      ended: ended ?? this.ended,
      retrying: retrying ?? this.retrying,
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

/// media_kit 建核时注入的 HLS lavf 选项（必须保留，不能只写新增项）。
const _lavfDemuxerOptions =
    'seg_max_retry=5,strict=experimental,allowed_extensions=ALL,'
    // httpproxy 是 ffmpeg 走代理时的内部协议，不在白名单会导致
    // 「Protocol 'httpproxy' not on whitelist」直接打不开流。
    'protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto,'
    'httpproxy],'
    'http_persistent=1,http_multiple=1';

/// 宿主预取 HLS 列表的上限等待：超时先按原始地址起播（预取在后台继续并
/// 缓存，下次打开命中）；正常链路单次拉取 2~3s。
const _playlistPrefetchTimeout = Duration(seconds: 6);

bool _isM3u8(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  return path.endsWith('.m3u8');
}

/// 起播前的错误消息是否属于「连接不上」类失败（CDN 死节点 / 线路黑洞 /
/// 代理 502 快速失败）。这类失败重试同一节点通常无意义，错误页应引导
/// 换源，而不是让用户反复点重试。
bool _isConnectFailure(String message) {
  final m = message.toLowerCase();
  return m.contains('failed to open') ||
      m.contains('connection') ||
      m.contains('timed out') ||
      m.contains('timeout') ||
      m.contains('unreachable') ||
      m.contains('502') ||
      m.contains('refused');
}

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
    // 预读上限 300s：真机实测 60s 在长片里只占进度条 <1%（看不出缓冲），
    // 300s 约等于 96MB 字节上限（2.6Mbps 源），缓冲更抗抖动、UI 也可见。
    'cache-secs': '300',
    // 欠载恢复门槛：攒够 2s 再恢复（默认 1s 在高 RTT 源上会立刻二次欠载；
    // 原来的 5s 让起播/恢复多等 4s，折中取 2s 既不抖动也不拖慢起播）。
    'cache-pause-wait': '2',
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
    'demuxer-lavf-o': _lavfDemuxerOptions,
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
      AppLogger.w(LogTag.player, 'mpv tune failed: $key', err);
    }
  }

  await Future.wait([for (final e in props.entries) apply(e.key, e.value)]);
  if (failed == 0) {
    AppLogger.i(LogTag.player, 'mpv buffering tuned (${props.length} props)');
  } else {
    AppLogger.w(
      LogTag.player,
      'mpv buffering tuned with $failed/${props.length} '
      'failures',
    );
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
    AppLogger.i(LogTag.player, 'mpv readback ${readback.join(' ')}');
  } on Object catch (e) {
    AppLogger.w(LogTag.player, 'mpv readback failed', e);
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

  /// 本地过滤播放列表的真实总时长：mpv 对 HLS seek 后可能把 duration
  /// 改成「已缓存终点」，这里用 EXTINF 之和钉死 UI/seek 的时间轴。
  Duration? _durationHint;

  /// seek 后、播放器真正到位前的“乐观位置”：进度条立即跳到目标，
  /// 避免重开流期间停一下再跳（滞空感）。到位或超时自动清除。
  Duration? _seekVisual;
  DateTime? _seekVisualAt;

  /// seek 重开流前截下的最后一帧：盖在黑屏上，起播后清除，
  /// 避免「当前画面加载」被黑屏打断（主流播放器观感）。
  final ValueNotifier<Uint8List?> seekFrame = ValueNotifier(null);
  Timer? _frameClearTimer;

  /// 当前播放的媒体（本地过滤列表场景下 seek 需要重开）。
  StreamInfo? _activeStream;
  String? _activeMediaUrl;
  Map<String, String> _activeHeaders = const {};
  bool _activeLocalPlaylist = false;

  /// 本地列表做过广告过滤（摘过断点段、时间轴被改过）：seek 必须重开流；
  /// 纯镜像列表时间轴与原始一致，走普通 mpv seek。
  bool _activeFilteredPlaylist = false;
  Duration _resumePosition = Duration.zero;
  bool _seekApplied = true;

  /// 新流是否已经 open 完成：open 期间（换集解析/旧媒体尾巴）忽略
  /// position tick，避免旧集进度把新集的 started 提前置真、吞掉新集错误。
  bool _mediaReady = false;

  /// 请求代际：快速连点选集/重试时，只有最新请求能落地状态与 open。
  /// 流回调在建立时捕获该值，旧媒体迟到的 position/EOF/buffering 事件
  /// 一律丢弃，避免旧集 EOF 给新集写 ended/进度永久跳过落库（R2-02）。
  int _requestEpoch = 0;

  /// 退页代际：只在 detach（真正卸载媒体）时递增。用于区分「被更新的
  /// 请求取代」与「页面已退出」——只有后者才需要 stop() 刚打开的媒体
  /// （R2-01），前者 stop 会误杀新请求的播放。
  int _exitSeq = 0;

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

  /// 本段媒体是否已有真实首帧证据（mpv 报出视频宽或高）。暂停态 seek
  /// 起播判定用，见 [_startPausedFrameWatch]。
  bool _mediaFrameReady = false;

  /// 本次加载内的起播超时自动重试次数（最多 2 次）。部分源 CDN 时通
  /// 时断：真机实测同一地址 5 次里 1 次能通，自动重开比让用户手点强。
  int _startupRetries = 0;

  /// 用户主动暂停标记：看门狗据此区分「用户暂停」与「流自己停了」。
  bool _userPaused = false;

  /// 本集已正常播完：不再周期落库，避免结束页每 5s 写一次相同进度。
  bool _ended = false;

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
      _frameClearTimer?.cancel();
      seekFrame.dispose();
      _pendingErrorTimer?.cancel();
      _stallWatch?.cancel();
      _startupWatch?.cancel();
      _pausedFrameWatch?.cancel();
    });
    // 初始按加载中渲染：load() 在首帧后触发，避免未取流时构建视频区。
    return const PlayerViewState(loading: true);
  }

  /// 会话级字段复位：新一次 [load] 时整体丢弃上一会话的进度/标志，
  /// 避免首帧建立在上一次会话的 `ended`/`userPaused`/`mediaReady` 之上。
  /// （完整修法是引入 PlayerSession，这里先做最小闭环。）
  void _resetSessionFlags() {
    _position = Duration.zero;
    _duration = Duration.zero;
    _durationHint = null;
    _seekVisual = null;
    _seekVisualAt = null;
    _resumePosition = Duration.zero;
    _mediaReady = false;
    _userPaused = false;
    _ended = false;
    _seekApplied = true;
    _lastProgressAt = null;
    _mediaFrameReady = false;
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
    _startupRetries = 0;
    if (!args.isEntryValid) {
      state = PlayerViewState(
        args: args,
        error: StateError('missing player params'),
        rate: keepRate,
      );
      return;
    }
    state = PlayerViewState(args: args, loading: true, rate: keepRate);
    // 新一次进入播放页：重新记录初始音量（首次 _open 时取当前值），
    // 并丢弃上一轮的待展示错误。
    _initialVolume = null;
    _pendingErrorTimer?.cancel();
    // 清掉上一轮 seek 冻结帧：否则会盖在新接的流上（旧画面残留）。
    _frameClearTimer?.cancel();
    seekFrame.value = null;
    // R2-04：会话级字段整体复位。页面 build() 早于 load()，若只重置一半，
    // 首帧会继承上一会话的 error/ended/locked/fit/rate/mediaReady 等。
    _resetSessionFlags();
    // 清掉上一轮的媒体引用：加载期间的双击/拖动 seek 不能落到旧流上。
    _activeStream = null;
    _activeMediaUrl = null;
    _activeLocalPlaylist = false;
    _activeFilteredPlaylist = false;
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
        AppLogger.w(LogTag.player, 'load detail after watch failed', e);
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
      final index = detail.episodes.indexWhere((e) => e.url == state.args.ep);
      state = state.copyWith(
        episodes: detail.episodes,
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
  Future<void> switchEpisode(String episodeUrl) async {
    // 点当前正在播的集：no-op，避免从头重播丢掉观看进度。
    // 用「是否真的有媒体在播」判断，而不是 started——seek 重开期间
    // started 会短暂为 false，不能因此把当前集从头重播。
    if (episodeUrl == state.args.ep &&
        (_activeMediaUrl != null || state.started)) {
      return;
    }
    // 换集前先把上一集最新进度落库并刷新选集格的观看进度条。
    unawaited(saveProgress());
    final epoch = ++_requestEpoch;
    _startupRetries = 0;
    // 换集窗口内清空媒体引用：双击/拖动 seek 不能落到上一集。
    // 同时丢掉上一集可能残留的 seek 冻结帧（新旧画面混叠）。
    _frameClearTimer?.cancel();
    seekFrame.value = null;
    _activeStream = null;
    _activeMediaUrl = null;
    _activeLocalPlaylist = false;
    _activeFilteredPlaylist = false;
    final args = state.args.copyWith(ep: episodeUrl);
    final index = state.episodes.indexWhere((e) => e.url == episodeUrl);
    _pendingErrorTimer?.cancel();
    // 先停旧集：下面解析新流要等待，取流失败时不能出现
    // 「整页错误 + 旧集声音还在放」；同时清掉旧集进度，避免新集
    // 尚未起播就被判定 started。
    _playerCall('pause on switch', () => ref.read(playerProvider).pause());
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
      AppLogger.e(LogTag.player, 'switch episode failed', e);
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
    _initialVolume ??= player.state.volume;
    _attachStreamListeners(player);
    _mediaReady = false;
    _mediaFrameReady = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _lastProgressAt = null;
    _userPaused = false;
    _ended = false;
    _pausedFrameWatch?.cancel();
    _pausedFrameWatch = null;
    if (state.ended) state = state.copyWith(ended: false);
    _resumePosition = Duration(milliseconds: resumeMs);
    _seekApplied = resumeMs <= 0;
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
    _durationHint = null;
    final userProxyEmpty = (ref.read(proxyProvider).url ?? '').isEmpty;
    final isM3u8 = _isM3u8(stream.url);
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
              .timeout(_playlistPrefetchTimeout, onTimeout: () => null);
      if (epoch != _requestEpoch) return;
      if (prepared != null) {
        mediaUrl = prepared.url;
        localPlaylist = true;
        filteredPlaylist = prepared.filtered;
        _durationHint = prepared.duration;
      }
    }
    // 续播点离片尾太近（历史被拖到过 EOF 时会出现）→ 从头播，
    // 避免一进页就 seek 到 EOF 边界触发 HLS demuxer 的时间轴错乱。
    final hint = _durationHint;
    if (endGuard &&
        hint != null &&
        _resumePosition > hint - const Duration(seconds: 60)) {
      _resumePosition = Duration.zero;
      _seekApplied = true;
    }
    await _applyProxy(
      player,
      originalUrl: stream.url,
      localPlaylist: localPlaylist,
      resolve: stream.resolve,
    );
    if (epoch != _requestEpoch) return;
    // 起播后的后台预热：CDN 节点优选 + HLS 列表预取过滤（都不阻塞 open）。
    final warmNetwork = refreshNetwork
        ? _warmNetwork(stream, action, epoch)
        : Future<void>.value();
    final warmPlaylist = userProxyEmpty && isM3u8 && !localPlaylist
        ? _warmPlaylist(stream, epoch)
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
    _activeStream = stream;
    _activeMediaUrl = mediaUrl;
    _activeHeaders = stream.headers;
    _activeLocalPlaylist = localPlaylist;
    _activeFilteredPlaylist = filteredPlaylist;
    _mediaReady = true;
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

  /// 后台预热 CDN 选路（不阻塞起播）：
  /// - `prefer`：多源解析 + 吞吐探测，结果写入代理缓存供后续连接与分片使用
  ///   （本次起播仍按域名/系统 DNS 直连，代理转发照常）；
  /// - `adoptDeclared`：验证扩展声明的 IP，通过即写缓存；全部验不过且声明
  ///   为 `trusted` 时补一次优选。
  /// 请求被新 open 取代（epoch 变化）后放弃后续动作。
  Future<void> _warmNetwork(
    StreamInfo stream,
    NetworkAction action,
    int epoch,
  ) async {
    try {
      final uri = Uri.parse(stream.url);
      switch (action) {
        case NetworkAction.adoptDeclared:
          final chosen = await CdnProxy.instance.adoptDeclared(
            uri,
            stream.declaredHosts,
            headers: stream.headers,
          );
          if (epoch != _requestEpoch) return;
          if (chosen == null && stream.resolve == StreamResolve.trusted) {
            await CdnProxy.instance.prefer(uri, stream.headers);
          }
        case NetworkAction.prefer:
          await CdnProxy.instance.prefer(uri, stream.headers);
        case NetworkAction.systemDns || NetworkAction.direct:
          return;
      }
    } on Object catch (e) {
      AppLogger.d(LogTag.player, 'background network warm failed: $e');
    }
  }

  /// 后台预取/过滤/镜像 HLS 播放列表（不阻塞起播）。
  ///
  /// 预取超时后才走到这里：后台继续完成（与超时的那次共享同一请求）并
  /// 写入缓存，下次打开/重开零等待命中本地列表。
  Future<void> _warmPlaylist(StreamInfo stream, int epoch) async {
    try {
      await HlsPlaylistServer.instance.prepare(
        stream.url,
        stream.headers,
        viaProxy: stream.resolve != StreamResolve.none,
      );
    } on Object catch (e) {
      AppLogger.d(LogTag.player, 'background playlist warm failed: $e');
    }
  }

  /// 起播超时兜底：open 成功但 30s 内没有首帧（黑洞连接/直播无数据，
  /// mpv 不报错也不产生 position tick）→ 可重试错误，避免永远转圈。
  /// 慢 CDN 首片 TLS+拉流实测可到 20s+，20s 会误杀（真机 vdm8 源）。
  void _startStartupWatch(int epoch) {
    _startupWatch?.cancel();
    _startupWatch = Timer(const Duration(seconds: 30), () {
      if (epoch != _requestEpoch) return;
      if (!_mediaReady || state.started || state.hasError || state.loading) {
        return;
      }
      // R2-09：后台期间（用户暂停）先不拉起播放；用户回前台点播放
      // 会清掉标记（[toggle]）并重挂看门狗（[rearmStartupWatch]）。
      if (_userPaused || _backgrounded) return;
      // 慢/抖源自动重开：每次重开由 _reopenAt 重新挂看门狗。
      if (_startupRetries < 2) {
        _startupRetries++;
        AppLogger.i(
          LogTag.player,
          'startup timeout, auto retry $_startupRetries/2',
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

  /// https 播放列表连不上而 http 可用时，返回换 scheme 后的流。
  ///
  /// 只处理 m3u8：直链 mp4 的降级收益小，且 https 失效多是证书/线路问题。
  /// 分片地址在 m3u8 里通常是相对路径，跟随播放列表一起走 http；绝对地址
  /// 的源本来就带 scheme，不受影响。
  Future<StreamInfo> _downgradeToHttpIfDead(StreamInfo stream) async {
    if (!stream.url.startsWith('https://') || !_isM3u8(stream.url)) {
      return stream;
    }
    // 先确认 https 死了再确认 http 活着——两个条件都满足才降级，
    // 避免把正常可用的 https 误降成明文 http。
    if (await _playlistAlive(stream.url, stream.headers)) return stream;
    final downgraded = stream.url.replaceFirst('https://', 'http://');
    if (!await _playlistAlive(downgraded, stream.headers)) return stream;
    AppLogger.i(LogTag.player, 'https dead, downgrade to http: ${stream.url}');
    return StreamInfo(
      url: downgraded,
      headers: stream.headers,
      resolve: stream.resolve,
      hosts: stream.hosts,
      hasNetwork: stream.hasNetwork,
    );
  }

  /// 探活：整段（含读响应体）6s 内完成才算可用。
  ///
  /// 用 GET + `Range: bytes=0-0` 而不是 HEAD：不少 CDN 对 HEAD 直接回 405，
  /// 会把活着的源误判成死的。只读 1 字节，代价可忽略；416（范围不可满足）
  /// 说明服务活着，也算可用。
  ///
  /// K-04：`drain()` 原来无超时——对端发完头不结束响应体时永久挂，而此时
  /// 30s 起播看门狗还没武装。这里改用总预算 Stopwatch：getUrl/close/drain
  /// 各自只拿剩余预算（至少 1s），超时一律判死。finally 里 close(force:true)
  /// 会掐掉半开连接。
  Future<bool> _playlistAlive(String url, Map<String, String> headers) async {
    const budget = Duration(seconds: 6);
    final sw = Stopwatch()..start();
    Duration left() {
      final remain = budget - sw.elapsed;
      return remain > Duration.zero ? remain : Duration.zero;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(left());
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(left());
      await res.drain<void>().timeout(left());
      return res.statusCode < 400 || res.statusCode == 416;
    } on Object {
      return false;
    } finally {
      client.close(force: true);
    }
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

  /// 它可能在后台就已触发（被 `_userPaused` 早退）而失效；回前台重建一次，
  /// 避免「媒体还在、started=false」永久转圈、无错误无重试。
  /// 由页面在 `resumed` 时调用（内部自检是否真的需要）。
  ///
  /// 这里**不清** `_userPaused`：仍处暂停态时回调会自行早退、不拉起播放；
  /// 用户点播放（[toggle]）清掉该标记后会再次重建并生效。
  void rearmStartupWatch() {
    // 已回前台：后续 open 恢复为自动起播（否则换集会被误判成后台而暂停）。
    _backgrounded = false;
    if (!_mediaReady || state.started || state.hasError || state.loading) {
      return;
    }
    _startStartupWatch(_requestEpoch);
  }

  /// 每个流 open 前下发代理与 lavf 选项：
  /// - 用户配了代理 → 用它；
  /// - 否则 https 流 → 指向本地 CDN 优选代理（代理只收 CONNECT，http
  ///   流不走它，避免明文 absolute-form 请求被拒）；
  /// - lavf 选项同时带 `http_proxy`，让 HLS 分片请求也走同一出口。
  ///
  /// [resolve] 来自扩展 `network` 声明：`none` 表示该源对中间人敏感，
  /// 连本地透明转发也不要，完全直连。`system` 仍注入代理——它只关掉了
  /// 「优选」，分片转发还要靠代理。见 docs/plugin-network-contract.md。
  ///
  /// mpv 是原生 ffmpeg 网络栈，不走 dart:io 全局代理，只能单独下发属性。
  Future<void> _applyProxy(
    Player player, {
    required String originalUrl,
    required bool localPlaylist,
    StreamResolve resolve = StreamResolve.trusted,
  }) async {
    final platform = player.platform;
    if (platform == null) return; // Web：不需要。
    final native = platform as dynamic;
    final userProxy = ref.read(proxyProvider).url ?? '';
    var proxyUrl = userProxy;
    var lavf = _lavfDemuxerOptions;

    // 用户显式配了代理就尊重用户设置：扩展的 `none` 只关掉宿主自带的
    // 本地代理，不覆盖用户自己的选择。
    final direct = resolve == StreamResolve.none && userProxy.isEmpty;
    if (direct) {
      // 完全直连：不启代理、不下发任何 http_proxy。
      proxyUrl = '';
    } else if (localPlaylist) {
      // 本地播放列表（127.0.0.1）不能走全局 http-proxy，否则会回环到
      // 代理自身；分片仍走 lavf 层的 http_proxy。
      proxyUrl = '';
      if (originalUrl.startsWith('https://') ||
          originalUrl.startsWith('http://')) {
        final cdn = await CdnProxy.instance.ensureStarted() ?? '';
        if (cdn.isNotEmpty) lavf = '$_lavfDemuxerOptions,http_proxy=$cdn';
      }
    } else {
      // http 源同样走本地优选：国内 maccms 源大量是 http，且同样存在
      // 多节点快慢差。明文 HTTP 的 absolute-form 请求由代理转发（非 CONNECT）。
      if (proxyUrl.isEmpty &&
          (originalUrl.startsWith('https://') ||
              originalUrl.startsWith('http://'))) {
        proxyUrl = await CdnProxy.instance.ensureStarted() ?? '';
      }
      if (proxyUrl.isNotEmpty) {
        lavf = '$_lavfDemuxerOptions,http_proxy=$proxyUrl';
      }
    }

    try {
      await Future.wait([
        (native.setProperty('http-proxy', proxyUrl) as Future).timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        ),
        (native.setProperty('demuxer-lavf-o', lavf) as Future).timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        ),
        // 明确是 m3u8 时直接指定 HLS demuxer，跳过 lavf 的格式探测
        // （Kazumi 同款）；非 m3u8 清空，避免上一集残留。
        (native.setProperty(
                  'demuxer-lavf-format',
                  _isM3u8(originalUrl) ? 'hls' : '',
                )
                as Future)
            .timeout(const Duration(seconds: 2), onTimeout: () {}),
      ]);
    } on Object {
      // 测试 stub / 非原生端：跳过。
    }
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
      if (!_mediaReady) return;
      // 有进度 = 流已恢复：清掉停滞看门狗留下的可重试错误页。
      if (state.hasError && state.started) {
        state = state.copyWith(error: null, stalled: false);
      }
      final total = _durationHint ?? player.state.duration;
      _duration = total;
      // seek 乐观值：播放器到位（±2s）或超过 3s 就交还真实位置。
      final visual = _seekVisual;
      if (visual != null &&
          ((position - visual).abs() <= const Duration(seconds: 2) ||
              DateTime.now().difference(_seekVisualAt!) >
                  const Duration(seconds: 3))) {
        _seekVisual = null;
      }
      // 新流已推进 0.3s = 帧在正常上屏，可以立即撤掉冻结帧。
      if (seekFrame.value != null &&
          _resumePosition > Duration.zero &&
          position >= _resumePosition + const Duration(milliseconds: 300)) {
        _frameClearTimer?.cancel();
        seekFrame.value = null;
      }
      // 旧版 ffmpeg 的 HLS seek 偶发把时间轴推过片尾；主流播放器都
      // 不会让当前时间超过总时长，这里直接夹住，进度落库也一并受控。
      _position = total > Duration.zero && position > total ? total : position;
      _lastProgressAt = DateTime.now();
      if (state.stalled) state = state.copyWith(stalled: false);
      if (!state.started &&
          position > Duration.zero &&
          _duration > Duration.zero) {
        // 已成功起播：此前缓存的瞬时错误/起播超时都不再需要。
        _pendingErrorTimer?.cancel();
        _startupWatch?.cancel();
        // 起播 tick 早于视频纹理真正刷出首帧：延后 250ms 再撤截图，
        // 并交给 AnimatedSwitcher 做淡出，避免切换瞬间黑一下。
        if (seekFrame.value != null) {
          _frameClearTimer?.cancel();
          // 首帧真正上屏通常比 started tick 晚 0.3~0.8s；留足时间再淡出。
          _frameClearTimer = Timer(const Duration(milliseconds: 700), () {
            seekFrame.value = null;
          });
        }
        state = state.copyWith(started: true, error: null, retrying: false);
        _lastProgressAt = DateTime.now();
        _startStallWatch();
        if (!_seekApplied) {
          _seekApplied = true;
          _playerCall(
            'resume seek',
            () => player.seek(_clampPosition(_resumePosition)),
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
        if (buffering && state.started && !_userPaused) {
          final active = _activeStream;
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
      _ended = true;
      _userPaused = true;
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
        _mediaFrameReady = true;
        if (w != state.videoWidth) state = state.copyWith(videoWidth: w);
      }
    });
    _heightSub = player.stream.height.listen((h) {
      if (openId != _requestEpoch) return;
      if (h != null && h > 0) {
        _mediaFrameReady = true;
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
          final error = _isConnectFailure(message)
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
      'cache pos=${_position.inSeconds}s dur=${_duration.inSeconds}s '
      '${parts.join(' ')}',
    );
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

  /// 错误页重试：有当前媒体时就地重开（不重新走插件解析）；
  /// 没有活跃媒体（取流失败）才回退到完整 load。
  ///
  /// https 失效降级只在重试路径上做：部分源 https 已死而 http 仍可用
  /// （实测 v.fengbao14.com）。首次起播不再为它等待探活（对齐 Kazumi
  /// 的短路起播）；起播失败点重试时才探测并替换成 http 地址。
  Future<void> retryPlayback() async {
    if (_activeMediaUrl != null && _activeStream != null) {
      AppLogger.d(LogTag.player, 'retry in place');
      state = state.copyWith(error: null, stalled: false, buffering: false);
      final active = _activeStream!;
      final downgraded = await _downgradeToHttpIfDead(active);
      if (downgraded.url != active.url) {
        _activeStream = downgraded;
        _activeMediaUrl = downgraded.url;
        _activeHeaders = downgraded.headers;
        _activeLocalPlaylist = false;
        _activeFilteredPlaylist = false;
      }
      final target = _position > Duration.zero ? _position : _resumePosition;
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
    _ended = false;
    state = state.copyWith(ended: false, stalled: false, error: null);
    if (_activeMediaUrl != null && _activeStream != null) {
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
    _userPaused = wasPlaying;
    if (!wasPlaying && _ended) {
      // 播完后再点播放：media_kit 会从头重播。
      _ended = false;
      state = state.copyWith(ended: false);
    }
    // 重新起播：刷新起播看门狗窗口（后台恢复时挂的表可能已临近超时，
    // 不能让它刚点播放就误判起播超时）。
    if (!wasPlaying) rearmStartupWatch();
    if (!wasPlaying && state.started) {
      // 恢复播放：刷新停滞计时基准并确保看门狗在跑（暂停态 seek 路径
      // 只由首帧看门狗置 started，可能没挂 stall watch）。
      _lastProgressAt = DateTime.now();
      _startStallWatch();
    }
    _playerCall(wasPlaying ? 'pause on toggle' : 'play on toggle', () {
      return wasPlaying ? player.pause() : player.play();
    });
  }

  /// 切后台/退页：暂停单例 Player，保留媒体与看门狗（回前台继续用）。
  /// `_userPaused` 置真让看门狗回调不再自动拉起播放，并在 [_open] 里阻止
  /// **在途**的 open 以 play:true 起播（R2-01 的 Home 键路径）。
  /// 测试环境 media_kit 未初始化等场景静默忽略。
  void pauseOnExit() {
    _userPaused = true;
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
    _userPaused = true;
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
    _frameClearTimer?.cancel();
    _cancelStreamListeners();
  }

  /// 恢复进入播放页时的播放器音量（切后台/退出播放页时调用）。
  /// 用户要求：音量调节只在播放页生效，离开即回到初始值。
  void restoreInitialVolume() {
    final volume = _initialVolume;
    if (volume == null) return;
    _playerCall(
      'restore volume',
      () => ref.read(playerProvider).setVolume(volume.clamp(0.0, 100.0)),
    );
  }

  /// 对外展示的总时长：过滤播放列表时用 EXTINF 之和，避免 mpv 在
  /// HLS seek 后把 duration 改成缓存终点导致进度条/总时长乱跳。
  Duration displayDuration(Duration mpvDuration) =>
      _durationHint ?? mpvDuration;

  /// 对外展示的当前进度：seek 后先显示目标位置（乐观值），
  /// 且不超过总时长（与主流播放器一致）。
  Duration displayPosition(Duration mpvPosition) {
    final visual = _seekVisual;
    final value = visual ?? mpvPosition;
    final total = _durationHint ?? _duration;
    if (total > Duration.zero && value > total) return total;
    return value < Duration.zero ? Duration.zero : value;
  }

  /// 把 seek 目标限制在 [0, 总时长-10s]，避免拖到片尾触发 HLS demuxer
  /// 的 EOF/回绕边界。
  Duration _clampPosition(Duration target) {
    final total =
        _durationHint ?? (_duration > Duration.zero ? _duration : null);
    final lower = target < Duration.zero ? Duration.zero : target;
    if (total != null && total > const Duration(seconds: 20)) {
      final max = total - const Duration(seconds: 10);
      return lower > max ? max : lower;
    }
    return lower;
  }

  Future<void> seekTo(Duration position) async {
    // 加载/换集/seek 重开窗口内忽略 seek：此时没有可信的当前媒体。
    if (state.loading || !_mediaReady) return;
    // 元数据未就绪（duration 未知）时不允许 seek，否则会提交 seekTo(0)，
    // 本地列表模式下还会白白重开整条流。
    if ((_durationHint ?? _duration) <= Duration.zero) return;
    // seek 期间本来就没有进度，别让停滞看门狗误判。
    _lastProgressAt = DateTime.now();
    final target = _clampPosition(position);
    AppLogger.d(
      LogTag.player,
      'seek ${target.inSeconds}s (from ${_position.inSeconds}s, '
      'total ${(_durationHint ?? _duration).inSeconds}s)',
    );
    _seekVisual = target;
    _seekVisualAt = DateTime.now();
    if (_activeFilteredPlaylist && _activeMediaUrl != null) {
      await _reopenAt(target);
      return;
    }
    _position = target;
    // K-13：seek 挂住会占全局锁；超时只记日志，不弹错误页（画面仍在，
    // 用户可以再拖一次）。_seekVisual 到期会自然交还真实位置。
    try {
      await ref
          .read(playerProvider)
          .seek(target)
          .timeout(const Duration(seconds: 5));
    } on TimeoutException catch (e) {
      AppLogger.w(LogTag.player, 'seek timeout after 5s', e);
    } on Object {
      // 平台未初始化（测试）时忽略。
    }
  }

  /// 本地过滤播放列表下，旧版 ffmpeg 的 HLS seek 会丢 seek/推错时间轴，
  /// 直接以目标位置重开同一条流（列表已在本地，重开很快）。
  Future<void> _reopenAt(Duration target) async {
    final player = ref.read(playerProvider);
    final wasPlaying = player.state.playing;
    final epoch = ++_requestEpoch;
    // 重开即换媒体：流回调必须重绑到新代际，否则新流的 tick 全被旧
    // 回调的代际守卫丢掉，画面永久定格（R2-02）。
    _attachStreamListeners(player);
    AppLogger.d(LogTag.player, 'reopen @ ${target.inSeconds}s');
    _mediaReady = false;
    _mediaFrameReady = false;
    _position = target;
    _resumePosition = target;
    _seekApplied = false;
    _lastProgressAt = DateTime.now();
    final exitSeq = _exitSeq;
    // 起播判定按新流重来：首个 tick 会触发 seek 到目标位置。
    state = state.copyWith(started: false, stalled: false, buffering: false);
    try {
      await _applyProxy(
        player,
        originalUrl: _activeStream?.url ?? '',
        localPlaylist: _activeLocalPlaylist,
        resolve: _activeStream?.resolve ?? StreamResolve.trusted,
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
              Media(_activeMediaUrl!, httpHeaders: _activeHeaders),
              play: wasPlaying,
            )
            .timeout(const Duration(seconds: 15));
      } on TimeoutException catch (e) {
        AppLogger.w(LogTag.player, 'reopen open timeout after 15s', e);
        _stopStaleMediaAfterTimeout(player, epoch);
        if (epoch != _requestEpoch) return;
        // 放弃等待：给可重试错误出口，不留永久定格/转圈。
        _mediaReady = true;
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
        _seekApplied = true;
        // R2-08：暂停态 seek 不会有 position tick，**不能**凭此伪造
        // `started=true`（否则冻结帧被撤 → 黑屏、无加载环、无错误）。
        // 保持未起播，改用首帧证据（视频尺寸）判定，并挂暂停态看门狗。
        _startPausedFrameWatch(epoch);
      }
      _mediaReady = true;
      _lastProgressAt = DateTime.now();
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
      _mediaReady = true;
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
      if (_mediaFrameReady) {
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
    _position + offset < Duration.zero ? Duration.zero : _position + offset,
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
  Future<void> saveProgress() async {
    if (_ended) return;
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
      // 只更新「已追」条目的进度：setProgress 是单条 UPDATE，未追条目
      // 自然是空操作（不会把点播过的条目自动变成追番），无需先 find()。
      if (state.episodes.isNotEmpty) {
        final follows = ref.read(followsRepositoryProvider);
        await follows.setProgress(
          sourcePackage: args.src,
          bangumiUrl: args.bangumi,
          currentEpisode: state.currentEpIndex + 1,
          totalEpisode: state.episodes.length,
        );
      }
      ref.invalidate(
        episodeProgressProvider(BangumiRef(src: args.src, url: args.bangumi)),
      );
    } on Object {
      // 落库失败不阻塞播放/退出。
    }
  }
}
