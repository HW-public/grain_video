import 'dart:ui' show Color;

/// 引导页专属色（Figma 320:14368~320:14471 导出值；品牌/中性色复用 [AppTokens]）。
abstract final class OnboardingPalette {
  static const Color bg = Color(0xFFF4FAF7);
  static const Color blobTop = Color(0xFFDFF6EA);
  static const Color blobBottom = Color(0xFFE3F8EE);
  static const Color haloOuter = Color(0xFFE9F9F1);
  static const Color haloInner = Color(0xFFDEF4E9);
  static const Color haloRing = Color(0xFF8FDDBB);
  static const Color cardBorder = Color(0xFFE4EAE7);
  static const Color artPanel = Color(0xFFE4F5ED);
  static const Color tabBorder = Color(0xFFE5ECE8);
  static const Color chipShadow = Color(0xFF1F3D30);
  static const Color featureIconBg = Color(0xFFE5F8EF);
  static const Color indicatorIdle = Color(0xFFD4E2DB);
  static const Color tileComic = Color(0xFFFFE0C2);
  static const Color tileNovel = Color(0xFFDED4FF);
  static const Color tileMovie = Color(0xFFCFE6FF);
  static const Color iconComic = Color(0xFF8A4E1C);
  static const Color iconNovel = Color(0xFF5A3E9E);
  static const Color iconMovie = Color(0xFF245B8F);
  static const Color cover1 = Color(0xFFF4B29B);
  static const Color cover2 = Color(0xFF93D8BD);
  static const Color cover3 = Color(0xFF95B6E0);
  static const Color cover4 = Color(0xFFD5B0CF);
}
