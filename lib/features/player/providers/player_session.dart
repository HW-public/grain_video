import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:grain_video/extension/models.dart';

/// 单次播放会话的可变状态：进度、当前媒体引用、起播/暂停/结束标志。
///
/// 从 [PlayerController] 中拆出，保证「新一轮 load / 换集」能一次性统一
/// 复位，不再靠分散的手工字段赋值（漏一个字段就会把上一会话的 ended /
/// userPaused / mediaReady 带进新会话）。
class PlayerSession {
  /// seek 重开流前截下的最后一帧：盖在黑屏上，起播后清除，
  /// 避免「当前画面加载」被黑屏打断（主流播放器观感）。
  final ValueNotifier<Uint8List?> seekFrame = ValueNotifier(null);
  Timer? frameClearTimer;

  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  /// 本地过滤播放列表的真实总时长：mpv 对 HLS seek 后可能把 duration
  /// 改成「已缓存终点」，这里用 EXTINF 之和钉死 UI/seek 的时间轴。
  Duration? durationHint;

  /// seek 后、播放器真正到位前的“乐观位置”：进度条立即跳到目标，
  /// 避免重开流期间停一下再跳（滞空感）。到位或超时自动清除。
  Duration? seekVisual;
  DateTime? seekVisualAt;

  /// 当前播放的媒体（本地过滤列表场景下 seek 需要重开）。
  StreamInfo? activeStream;
  String? activeMediaUrl;
  Map<String, String> activeHeaders = const {};
  bool activeLocalPlaylist = false;

  /// 本地列表做过广告过滤（摘过断点段、时间轴被改过）：seek 必须重开流；
  /// 纯镜像列表时间轴与原始一致，走普通 mpv seek。
  bool activeFilteredPlaylist = false;

  Duration resumePosition = Duration.zero;
  bool seekApplied = true;

  /// 新流是否已经 open 完成：open 期间（换集解析/旧媒体尾巴）忽略
  /// position tick，避免旧集进度把新集的 started 提前置真、吞掉新集错误。
  bool mediaReady = false;

  /// 本段媒体是否已有真实首帧证据（mpv 报出视频宽或高）。暂停态 seek
  /// 起播判定用。
  bool mediaFrameReady = false;

  /// 本次加载内的起播超时自动重试次数（最多 2 次）。部分源 CDN 时通
  /// 时断：真机实测同一地址 5 次里 1 次能通，自动重开比让用户手点强。
  int startupRetries = 0;

  /// 用户主动暂停标记：看门狗据此区分「用户暂停」与「流自己停了」。
  bool userPaused = false;

  /// 本集已正常播完：不再周期落库，避免结束页每 5s 写一次相同进度。
  bool ended = false;

  DateTime? lastProgressAt;

  /// 本次进入播放页时的播放器音量：切后台/退出时恢复（用户要求）。
  /// 在首次 open 时记录（此时 Player 才真正创建，测试环境不会触发）。
  double? initialVolume;

  /// 新一轮会话整体复位：清除全部会话状态（含当前媒体引用与音量）。
  void reset() {
    frameClearTimer?.cancel();
    frameClearTimer = null;
    position = Duration.zero;
    duration = Duration.zero;
    durationHint = null;
    seekVisual = null;
    seekVisualAt = null;
    activeStream = null;
    activeMediaUrl = null;
    activeHeaders = const {};
    activeLocalPlaylist = false;
    activeFilteredPlaylist = false;
    resumePosition = Duration.zero;
    seekApplied = true;
    mediaReady = false;
    mediaFrameReady = false;
    startupRetries = 0;
    userPaused = false;
    ended = false;
    lastProgressAt = null;
    initialVolume = null;
  }

  /// 清掉上一轮媒体引用：加载/换集窗口内的 seek 不能落到旧流上。
  void clearMedia() {
    activeStream = null;
    activeMediaUrl = null;
    activeHeaders = const {};
    activeLocalPlaylist = false;
    activeFilteredPlaylist = false;
  }

  /// 开始 open 新流：重置起播标志与进度，保留 initialVolume。
  void beginOpen({required int resumeMs}) {
    mediaReady = false;
    mediaFrameReady = false;
    position = Duration.zero;
    duration = Duration.zero;
    lastProgressAt = null;
    userPaused = false;
    ended = false;
    resumePosition = Duration(milliseconds: resumeMs);
    seekApplied = resumeMs <= 0;
  }
}
