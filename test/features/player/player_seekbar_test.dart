import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/player/widgets/player_controls.dart';

const _bufferKey = ValueKey('seekbar-buffer');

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

    // 缓冲层按像素宽度渲染（长片需要最小可见宽度，不再是宽高比例）。
    // 测试视口 800 宽：buffer 60/100 -> 480px；已播 20/100 -> 0.2。
    expect(tester.getSize(find.byKey(_bufferKey)).width, closeTo(480, 0.5));
    final playedFactors = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((w) => w.widthFactor)
        .whereType<double>()
        .toList();
    expect(playedFactors, contains(0.2));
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

    // buffer 落后于已播：缓冲层至少画到已播位置 0.5 -> 400px。
    expect(tester.getSize(find.byKey(_bufferKey)).width, closeTo(400, 0.5));
    final playedFactors = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((w) => w.widthFactor)
        .whereType<double>()
        .toList();
    expect(playedFactors.where((f) => f == 0.5), hasLength(1));
  });

  testWidgets('长片缓冲段有最小可见宽度', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlayerSeekBar(
            position: Duration(seconds: 10),
            buffer: Duration(seconds: 20),
            duration: Duration(seconds: 10000),
            onSeek: _noopSeek,
          ),
        ),
      ),
    );

    // 20/10000 * 800 = 1.6px，低于 3px 下限。
    expect(tester.getSize(find.byKey(_bufferKey)).width, closeTo(3, 0.01));
  });
}

void _noopSeek(Duration _) {}
