import 'package:flutter/widgets.dart';

/// 设计 token 单一来源。
///
/// 色值来自 Figma「禾禾影视」设计稿与桌面设计工作区的规格文件
/// （specs/01/06/08/09/10），
/// 与 Figma 本地变量集合（粉橘 2:2 / 珊瑚橙 2:3 / 薄荷绿 2:4 / 中性色 2:5）一致。
/// 任何页面/组件禁止自行硬编码色值，一律引用本文件。
abstract final class AppTokens {
  // ---- 主题色板（设置-外观页三主题，薄荷绿为默认） ----

  /// 粉橘 Sakura：暖春粉橘，柔和治愈（预览顶条 #FDAFA6）。
  static const AppPalette sakura = AppPalette(
    id: 'sakura',
    labelKey: 'me.themeSakuraName',
    primary: Color(0xFFFDAFA6),
    primarySoft: Color(0xFFF6CFC4),
    primaryContainer: Color(0xFFFBE0D8),
    secondary: Color(0xFF7CB342),
    pageBg: Color(0xFFFFF9F7),
  );

  /// 珊瑚橙 Coral：活力珊瑚，暖阳氛围（预览顶条 #FA8469）。
  static const AppPalette coral = AppPalette(
    id: 'coral',
    labelKey: 'me.themeCoralName',
    primary: Color(0xFFFA8469),
    primarySoft: Color(0xFFF5C4B2),
    primaryContainer: Color(0xFFFBD9CC),
    secondary: Color(0xFF7CB342),
    pageBg: Color(0xFFFFF8F5),
  );

  /// 薄荷绿 Mint：清新薄荷，默认主题（预览顶条 #6DE4B4）。
  static const AppPalette mint = AppPalette(
    id: 'mint',
    labelKey: 'me.themeMintName',
    primary: Color(0xFF6DE4B4),
    primarySoft: Color(0xFF6CE5B0),
    primaryContainer: Color(0xFFD5F5E7),
    secondary: Color(0xFFE8A33D),
    pageBg: Color(0xFFF4FCF8),
  );

  /// 默认色板。
  static const AppPalette defaultPalette = mint;

  // ---- 中性色（所有主题共享，Figma 变量 3:24~3:29） ----

  /// 主文字（Figma 变量 3:24 text）。
  static const Color textPrimary = Color(0xFF202725);

  /// 次文字：图标、副文案。
  static const Color textSecondary = Color(0xFF6E6373);

  /// 弱文字：时间戳、辅助信息。
  static const Color textTertiary = Color(0xFF9C93A1);

  /// 分隔线（Figma 变量 3:27，规格要求 50~60% 透明度使用）。
  static const Color divider = Color(0xFFE8E0EC);

  /// 危险/删除/失败。
  static const Color danger = Color(0xFFE0624C);

  // ---- 表面（中性色集合） ----

  /// 卡片/浮层表面。
  static const Color surface = Color(0xFFFFFFFF);

  /// 次级表面：菜单组底、浅灰紫块。
  static const Color surfaceAlt = Color(0xFFF6F1FA);

  /// 外观页主题骨架线 / 显示模式预览窗底色（Figma 320:11305/11329）。
  static const Color wireTrack = Color(0xFFF1ECF3);

  /// 未选中单选圈等控件描边（Figma 320:13526）。
  static const Color controlBorder = Color(0xFFC4BCC9);

  // ---- 启动页（Figma 320:14190 启动页，薄荷绿稿） ----

  /// 启动页页面底。
  static const Color splashBg = Color(0xFFF1FBF6);

  /// 启动页右上装饰光斑。
  static const Color splashBlobTop = Color(0xFFE0F6EC);

  /// 启动页左下装饰光斑。
  static const Color splashBlobBottom = Color(0xFFEAF4F0);

  /// 启动页光环描边。
  static const Color splashHalo = Color(0xFFCFF0E2);

  /// 启动页加载条轨道。
  static const Color splashTrack = Color(0xFFE1F7ED);

  /// 启动页版本号文字。
  static const Color splashVersion = Color(0xFFC4BCC9);

  // ---- 缓存清理页（Figma 320:11802） ----

  /// 缓存分类卡片描边 / 行分隔线。
  static const Color cacheCardBorder = Color(0xFFE4EAE7);

  /// 占比条轨道。
  static const Color cacheBarTrack = Color(0xFFEFF4F2);

  /// 环形图轨道。
  static const Color cacheDonutTrack = Color(0xFFEDF3EF);

  /// 智能建议卡底 / 薄荷分类图标底。
  static const Color cacheMintSoft = Color(0xFFE5F8EF);

  /// 未勾选复选圈描边。
  static const Color cacheCheckIdle = Color(0xFFC6D2CC);

  static const Color cacheBlue = Color(0xFF5EA8DE);
  static const Color cacheBlueTile = Color(0xFFEAF4FD);
  static const Color cacheBlueIcon = Color(0xFF3B82C4);
  static const Color cacheAmberTile = Color(0xFFFEF5E5);
  static const Color cacheAmberIcon = Color(0xFFC9821E);
  static const Color cacheTagText = Color(0xFFCA801A);
  static const Color cachePurple = Color(0xFF9A8CC4);
  static const Color cachePurpleTile = Color(0xFFF3F1FA);
  static const Color cachePurpleIcon = Color(0xFF7A6FA8);
  static const Color cacheSlate = Color(0xFF7E968C);
  static const Color cacheSlateTile = Color(0xFFF0F4F2);
  static const Color cacheSlateIcon = Color(0xFF5F7A70);

  // ---- 升级对话框（Figma 320:13892 / 320:14623） ----

  /// 普通升级卡片描边。
  static const Color updateCardBorder = Color(0xFFE6EFEA);

  /// 普通升级日志卡底色。
  static const Color updateNotesBg = Color(0xFFF8FCFA);

  /// 强制更新卡片描边。
  static const Color updateForceBorder = Color(0xFFF1E6DF);

  /// 强制更新图标底 / 徽标底。
  static const Color updateForceSoft = Color(0xFFFEF2E6);

  /// 强制更新警示图标色。
  static const Color updateForceIcon = Color(0xFFD96B4A);

  /// 强制更新徽标文字色。
  static const Color updateForceTag = Color(0xFFD96A3A);

  /// 强制更新日志卡底色 / 描边。
  static const Color updateForceNotesBg = Color(0xFFFEFAF7);
  static const Color updateForceNotesBorder = Color(0xFFF2E8E1);

  // ---- 开源许可页（Figma 320:15162 / 320:16413） ----

  /// 卡片描边 / 列表行分隔线 / 详情版本胶囊描边。
  static const Color licenseCardBorder = Color(0xFFE4EAE7);

  /// 薄荷组：汇总卡图标底、MIT 徽标底、详情页许可徽标。
  static const Color licenseMintTile = Color(0xFFE5F8EF);
  static const Color licenseMintInk = Color(0xFF1F9E6E);

  /// 蓝色组：BSD 徽标底 / 列表字母托。
  static const Color licenseBlueTile = Color(0xFFEAF4FD);
  static const Color licenseBlueInk = Color(0xFF3B82C4);

  /// 琥珀组：列表字母托，及 tag 文字色（GPL 家族徽标）。
  static const Color licenseAmberTile = Color(0xFFFEF5E5);
  static const Color licenseAmberInk = Color(0xFFC9821E);
  static const Color licenseTagAmberInk = Color(0xFFCA801A);

  /// 详情页组件托（琥珀深一档，Figma 320:16429）。
  static const Color licenseDetailAmberTile = Color(0xFFFBF3DF);
  static const Color licenseDetailAmberInk = Color(0xFFD99B32);

  /// 粉色组：列表字母托。
  static const Color licensePinkTile = Color(0xFFFCEEF2);
  static const Color licensePinkInk = Color(0xFFD96B8C);

  /// 紫色组：列表字母托。
  static const Color licensePurpleTile = Color(0xFFF3F1FA);
  static const Color licensePurpleInk = Color(0xFF7A6FA8);

  /// 灰绿组：列表字母托。
  static const Color licenseSlateTile = Color(0xFFEFF4F2);
  static const Color licenseSlateInk = Color(0xFF5F7A70);

  /// 列表行右侧箭头。
  static const Color licenseChevron = Color(0xFFB7B0BA);

  /// 详情页版本胶囊底 / 许可证代码区底。
  static const Color licenseCodeBg = Color(0xFFF6F9F7);

  /// 详情页许可证正文文字。
  static const Color licenseCodeText = Color(0xFF38423D);

  /// 详情页「保留声明」提示图标。
  static const Color licenseNoticeAmber = Color(0xFFE4A23A);

  // ---- 问题反馈页（Figma 320:15470） ----

  /// 诊断信息卡底 / 上传加号托底 / 选中类型行底。
  static const Color feedbackDiagBg = Color(0xFFE5F8EF);

  /// 诊断信息标题 / 选中类型标题 / 勾选圆 / 加号描边。
  static const Color feedbackMintInk = Color(0xFF1F9E6E);

  /// 诊断开关关闭态轨道。
  static const Color feedbackToggleOff = Color(0xFFC6D2CC);

  /// 表单白卡描边 / 输入框描边 / 底部分隔线。
  static const Color feedbackCardBorder = Color(0xFFE4EAE7);

  /// 表单卡片底。
  static const Color feedbackCardBg = Color(0xFFFFFFFF);

  /// 输入框 / 未选中类型行底。
  static const Color feedbackFieldBg = Color(0xFFF8FBFA);

  /// 上传框底。
  static const Color feedbackUploadBg = Color(0xFFFAFCFB);

  /// 上传框虚线描边。
  static const Color feedbackDashBorder = Color(0xFFCBD8D1);

  /// 类型图标托底：Bug 浅粉、功能浅黄、界面浅蓝、其他浅灰绿。
  static const Color feedbackTileBug = Color(0xFFFDF0ED);
  static const Color feedbackTileFeature = Color(0xFFFEF7E6);
  static const Color feedbackTileUi = Color(0xFFEDF4FE);
  static const Color feedbackTileOther = Color(0xFFEFF4F2);

  /// 类型图标描边：功能琥珀、界面蓝、其他紫。
  static const Color feedbackAmberInk = Color(0xFFC9821E);
  static const Color feedbackBlueInk = Color(0xFF3B82C4);
  static const Color feedbackPurpleInk = Color(0xFF7A6FA8);

  // ---- 帮助中心页（Figma 320:14544） ----

  /// 页面底色。
  static const Color helpPageBg = Color(0xFFF4FAF7);

  /// 搜索框、未选中分类胶囊、FAQ 卡描边 / 行分隔线。
  static const Color helpBorder = Color(0xFFE4EAE7);

  /// 选中分类胶囊、步骤序号圆托、底部反馈卡底色。
  static const Color helpMintSoft = Color(0xFFE5F8EF);

  /// 选中分类胶囊 / 反馈按钮描边。
  static const Color helpMintBorder = Color(0xFF6DE4B4);

  /// 展开问答底 / 未展开分类标签胶囊底。
  static const Color helpTintBg = Color(0xFFF8FCFA);

  /// 选中文字 / 展开问题与标签 / 反馈标题与按钮文字。
  static const Color helpMintInk = Color(0xFF1F9E6E);

  // ---- 运行日志页（Figma 320:15888） ----

  /// 页面底色。
  static const Color logsPageBg = Color(0xFFF4FAF7);

  /// 搜索框 / 胶囊 / 表格卡 / 底部卡描边与行内分隔线。
  static const Color logsBorder = Color(0xFFEBF0ED);

  /// 未选中级别胶囊 / 表头 / 偶数行 / 错误行底色。
  static const Color logsChipBg = Color(0xFFF2F6F4);
  static const Color logsHeaderBg = Color(0xFFF7FAF8);
  static const Color logsRowAltBg = Color(0xFFFCFDFC);
  static const Color logsErrorRowBg = Color(0xFFFFF8F8);

  /// 四级徽标文字色与底色。
  static const Color logsErrorInk = Color(0xFFD94F4F);
  static const Color logsErrorBg = Color(0xFFFDECEC);
  static const Color logsWarnInk = Color(0xFFCA801A);
  static const Color logsWarnBg = Color(0xFFFEF5E5);
  static const Color logsWarnDot = Color(0xFFE09A2E);
  static const Color logsInfoInk = Color(0xFF1F9E6E);
  static const Color logsInfoBg = Color(0xFFE4F7EE);
  static const Color logsDebugInk = Color(0xFF6E7974);
  static const Color logsDebugBg = Color(0xFFF0F3F2);

  /// 品牌深绿：启动页品牌名/标语胶囊/特性图标/光环圆点。
  static const Color brandDeep = Color(0xFF1F9E6E);

  /// 启动页特性卡描边。
  static const Color brandCardBorder = Color(0xFFE4F1EC);

  // ---- 全局 Toast（Figma 317:10153 平板端-全局Toast） ----

  /// 深墨绿胶囊底、9% 白描边、14% 白分隔线、12% 白进度轨道。
  static const Color toastBg = Color(0xFF1D2723);
  static const Color toastBorder = Color(0x17FFFFFF);
  static const Color toastDivider = Color(0x24FFFFFF);
  static const Color toastTrack = Color(0x1FFFFFFF);

  /// 成功 / 进度 / 操作按钮薄荷绿。
  static const Color toastMint = Color(0xFF6DE4B4);

  /// 错误态：浅珊瑚红描边 + 18% 珊瑚红圆底。
  static const Color toastErrorInk = Color(0xFFF08A78);
  static const Color toastErrorBg = Color(0x2EE0624C);

  /// 警告态：浅琥珀描边 + 18% 琥珀圆底。
  static const Color toastWarnInk = Color(0xFFF2C069);
  static const Color toastWarnBg = Color(0x2EE8A33D);

  // ---- 暗夜（规格 07/09 播放器暗夜稿，各主题共用） ----

  /// 暗夜页面/视频留黑底。
  static const Color darkBg = Color(0xFF16241F);

  /// 暗夜表面：选集抽屉、弹层。
  static const Color darkSurface = Color(0xFF1B2B25);

  /// 暗夜分隔线（#FFFFFF 12%）。
  static const Color darkDivider = Color(0x1FFFFFFF);

  // ---- 竖屏播放器（Figma 320:13366） ----

  /// 竖屏播放页浅底。
  static const Color playerPageBg = Color(0xFFF4FAF7);

  /// 选集格默认底 / 选中底 / 分组与当前集描边。
  static const Color playerCellBg = Color(0xFFF6FAF8);
  static const Color playerMintSoft = Color(0xFFD5F5E7);
  static const Color playerLine = Color(0xFFE8EBE9);

  /// 菜单弹层倍速轨道 / 徽标底（Figma 320:11203 speed-track）。
  static const Color playerTrackBg = Color(0xFFF4F8F6);

  // ---- 圆角 ----

  /// 卡片圆角。
  static const double radiusCard = 12;

  /// 按钮圆角。
  static const double radiusButton = 12;

  /// chip / 胶囊圆角。
  static const double radiusChip = 999;

  // ---- 间距阶梯 ----

  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;

  // ---- 封面比例 ----

  /// 视频封面 16:9。
  static const double coverRatioVideo = 16 / 9;

  /// 漫画封面 2:3（宽/高）。
  static const double coverRatioComic = 2 / 3;
}

/// 单套主题色板：设置-外观页三主题各自的家族色。
///
/// 中性色/暗夜色所有主题共享（见 [AppTokens]）。
class AppPalette {
  const AppPalette({
    required this.id,
    required this.labelKey,
    required this.primary,
    required this.primarySoft,
    required this.primaryContainer,
    required this.secondary,
    required this.pageBg,
  });

  /// 稳定标识（持久化键，不随语言/显示名变化）。
  final String id;

  /// 显示名 l10n key（粉橘/珊瑚橙/薄荷绿，随语言切换）。
  final String labelKey;

  /// 深主色：激活文字、图标、进度 100%、主题卡预览顶条。
  final Color primary;

  /// 软色：强调填充、进度条填充、chip 选中描边、暗夜模式主色。
  final Color primarySoft;

  /// 浅底：空态底托、浅色块。
  final Color primaryContainer;

  /// 第二强调色（Figma 变量 secondary）。
  final Color secondary;

  /// 页面底。
  final Color pageBg;
}
