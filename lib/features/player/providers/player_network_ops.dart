import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/net/cdn_proxy.dart';
import 'package:grain_video/core/net/hls_playlist_server.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/settings/proxy_setting.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/mpv_tuning.dart';
import 'package:grain_video/features/player/providers/network_routing.dart';

/// 播放器的网络侧操作：CDN 预热、HLS 列表预取、https 降级探活、
/// mpv 代理/lavf 选项下发。独立于 [PlayerController] 的会话状态。
class PlayerNetworkOps {
  PlayerNetworkOps(this._ref, this._currentEpoch);

  final Ref _ref;
  final int Function() _currentEpoch;

  /// 后台预热 CDN 选路（不阻塞起播）：
  /// - `prefer`：多源解析 + 吞吐探测，结果写入代理缓存供后续连接与分片使用
  ///   （本次起播仍按域名/系统 DNS 直连，代理转发照常）；
  /// - `adoptDeclared`：验证扩展声明的 IP，通过即写缓存；全部验不过且声明
  ///   为 `trusted` 时补一次优选。
  /// 请求被新 open 取代（epoch 变化）后放弃后续动作。
  Future<void> warmNetwork(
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
          if (epoch != _currentEpoch()) return;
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
  Future<void> warmPlaylist(StreamInfo stream) async {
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

  /// https 播放列表连不上而 http 可用时，返回换 scheme 后的流。
  ///
  /// 只处理 m3u8：直链 mp4 的降级收益小，且 https 失效多是证书/线路问题。
  /// 分片地址在 m3u8 里通常是相对路径，跟随播放列表一起走 http；绝对地址
  /// 的源本来就带 scheme，不受影响。
  Future<StreamInfo> downgradeToHttpIfDead(StreamInfo stream) async {
    if (!stream.url.startsWith('https://') || !isM3u8Url(stream.url)) {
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
  Future<void> applyProxy(
    Player player, {
    required String originalUrl,
    required bool localPlaylist,
    StreamResolve resolve = StreamResolve.trusted,
  }) async {
    final platform = player.platform;
    if (platform == null) return; // Web：不需要。
    final native = platform as dynamic;
    final userProxy = _ref.read(proxyProvider).url ?? '';
    var proxyUrl = userProxy;
    var lavf = lavfDemuxerOptions;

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
        if (cdn.isNotEmpty) lavf = '$lavfDemuxerOptions,http_proxy=$cdn';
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
        lavf = '$lavfDemuxerOptions,http_proxy=$proxyUrl';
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
        // （跳过格式探测）；非 m3u8 清空，避免上一集残留。
        (native.setProperty(
                  'demuxer-lavf-format',
                  isM3u8Url(originalUrl) ? 'hls' : '',
                )
                as Future)
            .timeout(const Duration(seconds: 2), onTimeout: () {}),
      ]);
    } on Object {
      // 测试 stub / 非原生端：跳过。
    }
  }
}
