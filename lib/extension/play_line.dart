import 'package:grain_video/extension/episode.dart';

/// 播放线路：detail 返回的 playlines 元素 `{"name","episodes":[...]}`。
class PlayLine {
  const PlayLine({required this.name, required this.episodes});

  static PlayLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final list = json['episodes'];
    final episodes = list is List
        ? list.map(Episode.fromJson).whereType<Episode>().toList()
        : const <Episode>[];
    if (episodes.isEmpty) return null;
    final name = json['name'];
    return PlayLine(
      name: name is String && name.trim().isNotEmpty ? name.trim() : '',
      episodes: episodes,
    );
  }

  final String name;
  final List<Episode> episodes;

  @override
  String toString() => 'PlayLine($name, ${episodes.length} 集)';
}
