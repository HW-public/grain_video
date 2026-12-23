/// 过滤/镜像后的播放列表：本地 URL + 真实总时长（EXTINF 之和）。
class PreparedHls {
  const PreparedHls(this.url, this.duration, {this.filtered = false});

  final String url;
  final Duration duration;

  /// 是否做过广告段过滤（时间轴被改过：seek 需重开流；纯镜像列表与原始
  /// 播放列表时间轴一致，走普通 mpv seek）。
  final bool filtered;
}
