import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/settings/theme_mode_setting.dart';
import 'package:grain_video/core/settings/font_scale_setting.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';
import 'package:grain_video/router.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

/// 应用根组件：外观设置（主题色板/显示模式/字号）从这里全局生效。
class HeHeApp extends ConsumerStatefulWidget {
  const HeHeApp({super.key, this.initialLocation});

  /// 首启引导：main 依 AppSettings.onboardingDone 决定是否指向 /onboarding。
  final String? initialLocation;

  @override
  ConsumerState<HeHeApp> createState() => _HeHeAppState();
}

class _HeHeAppState extends ConsumerState<HeHeApp> {
  /// 路由器只建一次：build 重建若重新 buildAppRouter 会重置导航栈并
  /// 替换全局 appRootNavigatorKey（全局弹窗/Toast 指向旧 key）。
  late final _router = widget.initialLocation == null
      ? appRouter
      : buildAppRouter(initialLocation: widget.initialLocation);

  static final _i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = ref.watch(paletteProvider);
    // 常驻：提前实例化下载管理器，注册 下载网关（播放器入队依赖）。
    ref.watch(downloadManagerProvider);
    final mode = ref.watch(themeModeProvider);
    final fontIndex = ref
        .watch(fontScaleProvider)
        .clamp(0, AppSettings.fontScaleValues.length - 1);
    final textScaler = TextScaler.linear(
      AppSettings.fontScaleValues[fontIndex],
    );
    return MaterialApp.router(
      onGenerateTitle: (context) => FlutterI18n.translate(context, 'appTitle'),
      theme: AppTheme.light(palette),
      darkTheme: AppTheme.dark(palette),
      themeMode: mode,
      builder: (context, child) {
        // 外观-字号：全局文字缩放（帧 27:211 界面区字号条）。
        final data = MediaQuery.of(context);
        // 边到边：系统栏透明，由各页自己绘制到状态栏下方；图标亮度随主题
        // 切换（播放页等深色页面在页内用 AnnotatedRegion 覆盖）。
        final brightness = Theme.of(context).brightness;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: brightness == Brightness.light
                ? Brightness.dark
                : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: brightness == Brightness.light
                ? Brightness.dark
                : Brightness.light,
          ),
          child: MediaQuery(
            data: data.copyWith(textScaler: textScaler),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      routerConfig: _router,
      localizationsDelegates: [
        _i18nDelegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
    );
  }
}
