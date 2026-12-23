import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/extension/models.dart';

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
