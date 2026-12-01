import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';

void main() {
  group('HLS 分段暂停策略', () {
    test('过半（含 50%）走软暂停：本段写完再停', () {
      expect(shouldSoftPauseSegment(0.5), isTrue);
      expect(shouldSoftPauseSegment(0.75), isTrue);
      expect(shouldSoftPauseSegment(1.0), isTrue);
    });

    test('不足一半立即取消：整段作废重下', () {
      expect(shouldSoftPauseSegment(0.0), isFalse);
      expect(shouldSoftPauseSegment(0.49), isFalse);
      expect(shouldSoftPauseSegment(null), isFalse);
    });

    test('阈值常量为 50%', () {
      expect(kSoftPauseSegmentThreshold, 0.5);
    });
  });
}
