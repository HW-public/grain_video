import 'package:material_ui/material_ui.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/layout/breakpoints.dart';

void main() {
  group('Breakpoints', () {
    test('手机宽度落在 compact', () {
      expect(Breakpoints.fromWidth(390), WindowSizeClass.compact);
      expect(Breakpoints.fromWidth(599), WindowSizeClass.compact);
    });

    test('平板竖屏落在 medium：iPad 768 用底部导航', () {
      expect(Breakpoints.fromWidth(600), WindowSizeClass.medium);
      expect(Breakpoints.fromWidth(768), WindowSizeClass.medium);
      expect(Breakpoints.fromWidth(839), WindowSizeClass.medium);
    });

    test('平板横屏/桌面落在 expanded：iPad 1024 与桌面 1440 用 Rail', () {
      expect(Breakpoints.fromWidth(840), WindowSizeClass.expanded);
      expect(Breakpoints.fromWidth(1024), WindowSizeClass.expanded);
      expect(Breakpoints.fromWidth(1440), WindowSizeClass.expanded);
    });

    test('isHandset 按最短边判断，与横竖屏旋转无关', () {
      expect(Breakpoints.isHandset(const Size(390, 844)), isTrue);
      expect(Breakpoints.isHandset(const Size(844, 390)), isTrue);
      expect(Breakpoints.isHandset(const Size(768, 1024)), isFalse);
      expect(Breakpoints.isHandset(const Size(1024, 768)), isFalse);
    });
  });

  group('PosterGrid', () {
    test('手机保底两列', () {
      expect(PosterGrid.columns(390), 2);
      expect(PosterGrid.columns(358), 2);
    });

    test('平板竖屏四列、横屏五列、桌面六列', () {
      expect(PosterGrid.columns(768 - 32), 4);
      expect(PosterGrid.columns(1024 - 32), 5);
      // 桌面 1440 减 Rail(208) 再减左右内边距(32) → 1200，正好 6 列，
      // 与设计稿桌面首页「每个分类行 6 张卡」一致。
      expect(PosterGrid.columns(1440 - 208 - 32), 6);
    });

    test('列宽与列数同源：N 列加间距正好填满可用宽', () {
      const widths = [358.0, 736.0, 992.0, 1408.0];
      for (final available in widths) {
        final columns = PosterGrid.columns(available);
        final card = PosterGrid.cardWidth(available, columns);
        final total = card * columns + PosterGrid.gap * (columns - 1);
        expect(total, closeTo(available, 0.001));
      }
    });
  });
}
