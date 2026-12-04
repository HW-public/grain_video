import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/tokens.dart';
import '../../core/update/app_updater.dart';

/// 启动页（Figma 82:136）：薄荷渐变底 + 品牌图标 + 名称标语 +
/// 底部加载条与版本号。初始化完成后由 main 切换到 HeHeApp。
/// 图标/强调色跟随当前主题色板（三主题各一套品牌图标资产）。
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key, this.progress});

  /// 真实预加载进度（0~1，main 分阶段汇报）；null 走循环假进度兜底。
  final ValueNotifier<double>? progress;

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  /// 色板名 → 品牌图标资产（与 32:316 品牌图标分区同源）。
  static const _brandIcons = {
    '薄荷绿': 'assets/brand/mint.png',
    '粉橘': 'assets/brand/sakura.png',
    '珊瑚橙': 'assets/brand/coral.png',
  };

  @override
  Widget build(BuildContext context) {
    final palette = ref.watch(paletteProvider);
    final brandIcon = _brandIcons[palette.name] ?? _brandIcons['薄荷绿']!;
    // 启动阶段无外层 MaterialApp（main 先 runApp 本页），自包一层提供
    // Directionality/主题基础设施；配色显式取自色板，不依赖 ThemeData。
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Container(
          // 帧渐变：页面底 → primaryContainer（顶浅底深）。
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [palette.pageBg, palette.primaryContainer],
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(44),
                      child: Image.asset(
                        brandIcon,
                        width: 192,
                        height: 192,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      '禾禾影视',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        // 深绿主文字（亮主题可读；暗夜下 primarySoft 偏浅，
                        // 用 onSurface 保证对比度）。
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Theme.of(context).colorScheme.onSurface
                            : const Color(0xFF1F9E6E),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '追剧 · 追番 · 追漫',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              // 底部加载条 + 版本号。
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 72),
                  child: _SplashBar(
                    palette: palette,
                    progress: widget.progress,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 40),
                  child: FutureBuilder<String>(
                    future: AppUpdater.currentVersion(),
                    builder: (context, snapshot) {
                      final version = snapshot.data ?? AppUpdater.cachedVersion;
                      return Text(
                        '禾禾影视${version.isEmpty ? '' : ' v$version'}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.45),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 启动页加载条：有真进度时平滑追赶（300ms 补间），
/// 无真进度（兜底/测试）退回 0→90% 循环动画。
class _SplashBar extends StatelessWidget {
  const _SplashBar({required this.palette, required this.progress});

  final AppPalette palette;
  final ValueNotifier<double>? progress;

  @override
  Widget build(BuildContext context) {
    final notifier = progress;
    final Widget fill;
    if (notifier != null) {
      fill = ValueListenableBuilder<double>(
        valueListenable: notifier,
        builder: (context, value, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, _) => _track(v),
        ),
      );
    } else {
      fill = _LoopFill(palette: palette);
    }
    return SizedBox(width: 120, height: 4, child: fill);
  }

  Widget _track(double fraction) {
    return Container(
      decoration: BoxDecoration(
        color: palette.primaryContainer,
        borderRadius: BorderRadius.circular(2),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: fraction,
        child: Container(
          decoration: BoxDecoration(
            color: palette.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// 兜底循环填充（无真进度源时）：0.15→0.85 往返。
class _LoopFill extends StatefulWidget {
  const _LoopFill({required this.palette});

  final AppPalette palette;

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
          color: widget.palette.primaryContainer,
          borderRadius: BorderRadius.circular(2),
        ),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.15 + _controller.value * 0.7,
          child: Container(
            decoration: BoxDecoration(
              color: widget.palette.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}
