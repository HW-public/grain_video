import 'package:material_ui/material_ui.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/home/home_layout.dart';

/// 首页四端尺寸（对照 Figma 4:31 / 286:4 / 286:906 / 286:540）。
void main() {
  test('手机：16 内边距 / 10 间距 / 168 hero / 16 标题', () {
    final l = HomeLayout.fromSize(const Size(390, 844));
    expect(l.isPhone, isTrue);
    expect(l.isDesktop, isFalse);
    expect((l.leftPadding, l.rightPadding, l.gridGap), (16, 16, 10));
    expect(l.heroHeight, 168);
    expect(l.heroTitleSize, 16);
    expect(l.heroPlaySize, 32);
  });

  test('平板竖屏：24 内边距 / 12 间距 / 184 hero / 20 标题', () {
    final l = HomeLayout.fromSize(const Size(834, 1194));
    expect(l.isPhone, isFalse);
    expect(l.isDesktop, isFalse);
    expect((l.leftPadding, l.rightPadding, l.gridGap), (24, 24, 12));
    expect(l.heroHeight, 184);
    expect(l.heroInnerPad, 16);
    expect(l.heroTitleSize, 20);
    expect(l.heroPlaySize, 52);
  });

  test('平板横屏：外壳胶囊已占左侧，左内边距 0 / 右 24 / 13 间距 / 168 hero', () {
    final l = HomeLayout.fromSize(const Size(1024, 768));
    expect(l.isPhone, isFalse);
    expect(l.isDesktop, isFalse);
    expect((l.leftPadding, l.rightPadding, l.gridGap), (0, 24, 13));
    expect(l.heroHeight, 168);
    expect(l.heroTitleSize, 20);
  });

  test('桌面 1200+：32 内边距 / 16 间距 / 320 hero / 34 标题 / 64 播放钮', () {
    for (final size in const [Size(1200, 800), Size(1440, 900)]) {
      final l = HomeLayout.fromSize(size);
      expect(l.isDesktop, isTrue, reason: '$size');
      expect((l.leftPadding, l.rightPadding, l.gridGap), (32, 32, 16));
      expect(l.heroHeight, 320);
      expect(l.heroInnerPad, 24);
      expect(l.heroTitleSize, 34);
      expect(l.heroPlaySize, 64);
    }
  });

  test('手机横屏仍按手机档位（短边 < 600）', () {
    final l = HomeLayout.fromSize(const Size(844, 390));
    expect(l.isPhone, isTrue);
    expect(l.heroHeight, 168);
  });
}
