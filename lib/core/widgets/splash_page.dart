import 'package:material_ui/material_ui.dart';

import '../../core/update/app_updater.dart';
import '../../core/theme/tokens.dart';

/// 启动页（Figma 320:14190，390×844 薄荷绿稿）：
/// 薄荷底 + 双光斑 + 光环环线 + 品牌胶囊/图标/名/标语 + 三张特性卡 +
/// 真实进度条与版本号。初始化完成后由 main 切换到 HeHeApp。
class SplashPage extends StatelessWidget {
  const SplashPage({super.key, this.progress});

  /// 真实预加载进度（0~1，main 分阶段汇报）；null 走循环假进度兜底。
  final ValueNotifier<double>? progress;

  /// 设计稿基准尺寸（Figma 320:14190）。
  static const double _designWidth = 390;
  static const double _designHeight = 844;

  @override
  Widget build(BuildContext context) {
    // 启动阶段无外层 MaterialApp（main 先 runApp 本页），自包一层提供
    // Directionality/主题基础设施；整体固定薄荷绿稿配色，不依赖 ThemeData。
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: AppTokens.splashBg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(painter: _SplashBackdropPainter()),
            Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: MediaQuery.withNoTextScaling(
                  child: SizedBox(
                    width: _designWidth,
                    height: _designHeight,
                    child: _SplashBody(progress: progress),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 双光斑背景：按设计稿 390×844 归一化坐标铺满整个窗口（桌面/平板不裁边）。
class _SplashBackdropPainter extends CustomPainter {
  const _SplashBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / SplashPage._designWidth;
    final sy = size.height / SplashPage._designHeight;
    canvas.drawOval(
      Rect.fromLTWH(140 * sx, -160 * sy, 480 * sx, 390 * sy),
      Paint()..color = AppTokens.splashBlobTop,
    );
    canvas.drawOval(
      Rect.fromLTWH(-180 * sx, 660 * sy, 420 * sx, 345 * sy),
      Paint()..color = AppTokens.splashBlobBottom,
    );
  }

  @override
  bool shouldRepaint(_SplashBackdropPainter oldDelegate) => false;
}

/// 前景内容：全部按设计稿 390×844 绝对坐标定位（FittedBox 等比缩放适配）。
class _SplashBody extends StatelessWidget {
  const _SplashBody({required this.progress});

  final ValueNotifier<double>? progress;

  static const _features = [
    (_FeatIcon.play, '多源聚合', '番剧 · 漫画 · 小说'),
    (_FeatIcon.extension, '扩展生态', '社区插件即装即用'),
    (_FeatIcon.download, '离线下载', '缓存剧集随时观看'),
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 光环环线 + 双圆点。
        Positioned(
          left: 45,
          top: 80,
          width: 300,
          height: 300,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTokens.splashHalo, width: 1.5),
            ),
          ),
        ),
        Positioned(
          left: 75,
          top: 110,
          width: 8,
          height: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTokens.mint.primary,
            ),
          ),
        ),
        Positioned(
          left: 310,
          top: 340,
          width: 7,
          height: 7,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        // 品牌胶囊「生长即进度」。
        Positioned(
          left: 120,
          top: 142,
          width: 150,
          height: 30,
          child: Container(
            decoration: BoxDecoration(
              color: AppTokens.mint.primaryContainer,
              borderRadius: BorderRadius.circular(15),
            ),
            alignment: Alignment.center,
            child: const Text(
              '生长即进度',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 15 / 12,
                color: AppTokens.brandDeep,
              ),
            ),
          ),
        ),
        // 品牌图标：圆角 44 + 底部绿色投影。
        Positioned(
          left: 125,
          top: 190,
          width: 140,
          height: 140,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(44),
              boxShadow: [
                BoxShadow(
                  color: AppTokens.mint.primarySoft.withValues(alpha: 0.3),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(44),
              child: Image.asset(
                'assets/brand/mint.png',
                width: 140,
                height: 140,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        // 品牌名。
        const Positioned(
          left: 0,
          top: 352,
          width: 390,
          height: 34,
          child: Text(
            '禾禾影视',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 34 / 28,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        // 标语。
        const Positioned(
          left: 0,
          top: 394,
          width: 390,
          height: 15,
          child: Text(
            '追剧 · 追番 · 追漫 · 一站式聚合',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 15 / 12.5,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        // 三张特性卡。
        for (var i = 0; i < _features.length; i++)
          Positioned(
            left: 32,
            top: 444 + i * 86,
            width: 326,
            height: 72,
            child: _FeatureCard(
              icon: _features[i].$1,
              title: _features[i].$2,
              subtitle: _features[i].$3,
            ),
          ),
        // 真实进度条。
        Positioned(
          left: 85,
          top: 728,
          width: 220,
          height: 5,
          child: _SplashBar(progress: progress),
        ),
        // 加载提示。
        const Positioned(
          left: 0,
          top: 748,
          width: 390,
          height: 15,
          child: Text(
            '正在为你准备片库…',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              height: 15 / 12,
              color: AppTokens.textTertiary,
            ),
          ),
        ),
        // 版本号（设计稿末尾「基于开源项目」字样按项目约定不展示）。
        Positioned(
          left: 0,
          top: 810,
          width: 390,
          height: 14,
          child: FutureBuilder<String>(
            future: AppUpdater.currentVersion(),
            builder: (context, snapshot) {
              final version = snapshot.data ?? AppUpdater.cachedVersion;
              return Text(
                '禾禾影视${version.isEmpty ? '' : ' v$version'}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  height: 14 / 11.5,
                  color: AppTokens.splashVersion,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 特性卡：白底 r14 + 品牌描边；左侧 40 圆底图标 + 标题/副标题。
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final _FeatIcon icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTokens.brandCardBorder),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 16,
            width: 40,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTokens.mint.primaryContainer,
              ),
              child: Center(
                child: CustomPaint(
                  size: const Size.square(22),
                  painter: _FeatIconPainter(icon),
                ),
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 15,
            width: 236,
            height: 16,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 16 / 13,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 40,
            width: 236,
            height: 13,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                height: 13 / 11,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _FeatIcon { play, extension, download }

/// 特性图标自绘（路径逐值取自 Figma 320:14204/14212/14227，
/// viewBox 22×22，描边 1.65 品牌深绿）。
class _FeatIconPainter extends CustomPainter {
  const _FeatIconPainter(this.icon);

  final _FeatIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 22;
    canvas.save();
    canvas.scale(scale);
    final stroke = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65;
    final fill = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.fill;
    switch (icon) {
      case _FeatIcon.play:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(2.29167, 3.6665, 19.7083, 15.5832),
            const Radius.circular(2.29167),
          ),
          stroke,
        );
        final play = Path()
          ..moveTo(9.16667, 7.7915)
          ..lineTo(13.2917, 10.0832)
          ..lineTo(9.16667, 12.3748)
          ..close();
        canvas.drawPath(play, fill);
        canvas.drawLine(
          const Offset(7.33333, 18.7915),
          const Offset(14.6667, 18.7915),
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round,
        );
      case _FeatIcon.extension:
        for (final rect in const [
          Rect.fromLTRB(2.75, 2.75, 9.625, 9.625),
          Rect.fromLTRB(2.75, 12.375, 9.625, 19.25),
          Rect.fromLTRB(12.375, 12.375, 19.25, 19.25),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.65)),
            stroke,
          );
        }
        final roundStroke = Paint()
          ..color = AppTokens.brandDeep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.65
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          const Offset(15.8125, 2.75),
          const Offset(15.8125, 9.625),
          roundStroke,
        );
        canvas.drawLine(
          const Offset(12.375, 6.1875),
          const Offset(19.25, 6.1875),
          roundStroke,
        );
      case _FeatIcon.download:
        final path = Path()
          ..moveTo(11, 3.2085)
          ..lineTo(11, 13.2918)
          ..moveTo(7.15, 9.90016)
          ..lineTo(11, 13.7502)
          ..lineTo(14.85, 9.90016)
          ..moveTo(4.125, 15.1252)
          ..lineTo(4.125, 17.1418)
          ..cubicTo(4.125, 17.5794, 4.29884, 17.9991, 4.60827, 18.3086)
          ..cubicTo(4.91771, 18.618, 5.33739, 18.7918, 5.775, 18.7918)
          ..lineTo(16.225, 18.7918)
          ..cubicTo(16.6626, 18.7918, 17.0823, 18.618, 17.3917, 18.3086)
          ..cubicTo(17.7012, 17.9991, 17.875, 17.5794, 17.875, 17.1418)
          ..lineTo(17.875, 15.1252);
        canvas.drawPath(
          path,
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FeatIconPainter oldDelegate) => oldDelegate.icon != icon;
}

/// 启动页加载条：有真进度时平滑追赶（300ms 补间），
/// 无真进度（兜底/测试）退回 0→90% 循环动画。
class _SplashBar extends StatelessWidget {
  const _SplashBar({required this.progress});

  final ValueNotifier<double>? progress;

  @override
  Widget build(BuildContext context) {
    final notifier = progress;
    if (notifier != null) {
      return ValueListenableBuilder<double>(
        valueListenable: notifier,
        builder: (context, value, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, _) => _track(v),
        ),
      );
    }
    return const _LoopFill();
  }

  Widget _track(double fraction) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.splashTrack,
        borderRadius: BorderRadius.circular(2.5),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: fraction,
        child: Container(
          decoration: BoxDecoration(
            color: AppTokens.mint.primary,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
      ),
    );
  }
}

/// 兜底循环填充（无真进度源时）：0.15→0.85 往返。
class _LoopFill extends StatefulWidget {
  const _LoopFill();

  @override
  State<_LoopFill> createState() => _LoopFillState();
}

class _LoopFillState extends State<_LoopFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        decoration: BoxDecoration(
          color: AppTokens.splashTrack,
          borderRadius: BorderRadius.circular(2.5),
        ),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.15 + _controller.value * 0.7,
          child: Container(
            decoration: BoxDecoration(
              color: AppTokens.mint.primary,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        ),
      ),
    );
  }
}
