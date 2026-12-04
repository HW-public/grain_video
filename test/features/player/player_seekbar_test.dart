import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/player/widgets/player_controls.dart';

void main() {
  testWidgets('缓冲层按缓存终点时间戳渲染', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlayerSeekBar(
            position: Duration(seconds: 20),
            // mpv demuxer-cache-time 是绝对值（缓存终点时间戳）。
            buffer: Duration(seconds: 60),
            duration: Duration(seconds: 100),
            onSeek: _noopSeek,
          ),
        ),
      ),
    );

    final factors = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((w) => w.widthFactor)
        .whereType<double>()
        .toList();
    expect(factors, containsAll([0.6, 0.2]));
  });

  testWidgets('缓冲终点落后时至少覆盖已播位置', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlayerSeekBar(
            position: Duration(seconds: 50),
            buffer: Duration(seconds: 20),
            duration: Duration(seconds: 100),
            onSeek: _noopSeek,
          ),
        ),
      ),
    );

    final factors = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((w) => w.widthFactor)
        .whereType<double>()
        .toList();
    expect(factors.where((f) => f == 0.5), hasLength(2));
  });
}

void _noopSeek(Duration _) {}
