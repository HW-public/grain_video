import 'package:media_kit/media_kit.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart';

/// media_kit 建核时注入的 HLS lavf 选项（必须保留，不能只写新增项）。
const lavfDemuxerOptions =
    'seg_max_retry=5,strict=experimental,allowed_extensions=ALL,'
    // httpproxy 是 ffmpeg 走代理时的内部协议，不在白名单会导致
    // 「Protocol 'httpproxy' not on whitelist」直接打不开流。
    'protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto,'
    'httpproxy],'
    'http_persistent=1,http_multiple=1';

/// 宿主预取 HLS 列表的上限等待：超时先按原始地址起播（预取在后台继续并
/// 缓存，下次打开命中）；正常链路单次拉取 2~3s。
const playlistPrefetchTimeout = Duration(seconds: 6);

bool isM3u8Url(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  return path.endsWith('.m3u8');
}

/// 起播前的错误消息是否属于「连接不上」类失败（CDN 死节点 / 线路黑洞 /
/// 代理 502 快速失败）。这类失败重试同一节点通常无意义，错误页应引导
/// 换源，而不是让用户反复点重试。
bool isConnectFailure(String message) {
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
Future<void> tuneBuffering(Player player) async {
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
    'demuxer-lavf-o': lavfDemuxerOptions,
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
