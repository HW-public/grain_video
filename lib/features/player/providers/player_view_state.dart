import 'package:flutter/painting.dart' show BoxFit;

import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_args.dart';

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

    /// 插件返回的全部播放线路；插件未提供 playlines 时恒为空，
    /// 播放器只用 episodes（单线路）。
    this.playLines = const [],

    /// 当前线路在 playLines 中的下标（-1 = 未选/无线路）。
    this.currentLineIndex = -1,

    /// 插件显示名（如「樱花源」）；空时 UI 回退到 args.src。
    this.sourceName = '',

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

  /// 全部播放线路（插件 playlines 解析结果）。
  final List<PlayLine> playLines;

  /// 当前线路下标（-1 表示无线路数据）。
  final int currentLineIndex;

  /// 插件显示名（源名）。
  final String sourceName;

  /// 当前源显示名：优先插件名，缺省用包名。
  String get displaySource => sourceName.isEmpty ? args.src : sourceName;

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
    List<PlayLine>? playLines,
    int? currentLineIndex,
    String? sourceName,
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
      playLines: playLines ?? this.playLines,
      currentLineIndex: currentLineIndex ?? this.currentLineIndex,
      sourceName: sourceName ?? this.sourceName,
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
