import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import 'package:grain_video/extension/episode.dart';
import 'package:grain_video/extension/play_line.dart';

/// 条目详情：detail 结果 `{"title","cover","description","episodes":[...]}`。
class BangumiDetail {
  const BangumiDetail({
    required this.title,
    required this.cover,
    required this.description,
    required this.episodes,
    this.playLines = const [],
  });

  /// 解析失败（非法 JSON/非对象）抛 FormatException，由 PluginManager
  /// 边界转成 PluginRuntimeException；「确实没有选集」仍是空列表。
  static BangumiDetail? parse(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException(
        'plugin returned invalid detail JSON: ${e.message}',
      );
    }
    if (json is! Map) {
      throw FormatException(
        'plugin expected a detail object, got ${json.runtimeType}',
      );
    }
    final list = json['episodes'];
    final lines = json['playlines'];
    final playLines = lines is List
        ? lines.map(PlayLine.fromJson).whereType<PlayLine>().toList()
        : const <PlayLine>[];
    return BangumiDetail(
      title: json['title'] is String ? json['title'] as String : '',
      cover: json['cover'] is String ? json['cover'] as String : '',
      // 源站简介常带 HTML 实体（&#39;）与标签（<p>/<br>），
      // 统一解码剥标签后展示（用户真机抓包 360 源 &#39; 原文显示）。
      description: json['description'] is String
          ? _sanitizeText(json['description'] as String)
          : '',
      episodes: list is List
          ? list.map(Episode.fromJson).whereType<Episode>().toList()
          : const [],
      playLines: playLines,
    );
  }

  final String title;
  final String cover;
  final String description;
  final List<Episode> episodes;

  /// 全部播放线路（首条即默认线路，episodes 与其保持一致）。
  final List<PlayLine> playLines;

  @override
  String toString() => 'BangumiDetail($title, ${episodes.length} 集)';
}

/// HTML 实体解码 + 标签剥离（html 包解析取纯文本）。
String _sanitizeText(String raw) {
  final text = html_parser.parse(raw).documentElement?.text ?? raw;
  return text.trim();
}
