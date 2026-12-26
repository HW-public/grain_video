import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/update_check.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/features/me/routes.dart' show MeRoutes;
import 'package:grain_video/features/me/widgets/me_list_card.dart';
import 'package:grain_video/features/me/widgets/me_list_row.dart';
import 'package:grain_video/core/widgets/sprout_logo.dart';
import 'package:grain_video/core/constants/urls.dart';

/// 关于页（spec 02）：品牌区 + 功能列表组 + 底部小字。
///
/// 检查更新 / GitHub / 反馈 / 许可 / 分享 全部接真实逻辑。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  Widget _buildLandscape(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 0,
        title: Text(
          FlutterI18n.translate(context, 'me.aboutTitle'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppTokens.mint.primaryContainer,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Center(child: SproutLogo(size: Size(56, 47))),
                ),
                const SizedBox(height: 16),
                Text(
                  FlutterI18n.translate(context, 'appTitle'),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                FutureBuilder<String>(
                  future: AppUpdater.currentVersion(),
                  builder: (context, snapshot) {
                    final version = snapshot.data ?? AppUpdater.cachedVersion;
                    return Text(
                      version.isEmpty ? '' : 'v$version',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTokens.textTertiary,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _LandscapeAboutCard(
                  rows: [
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        manualUpdateChecking,
                        availableUpdate,
                      ]),
                      builder: (context, _) {
                        final checking = manualUpdateChecking.value;
                        final update = availableUpdate.value;
                        final hasUpdate = !checking && update != null;
                        return _LandscapeAboutRow(
                          key: const Key('about-check-update'),
                          icon: Icons.sync,
                          title: FlutterI18n.translate(
                            context,
                            'me.aboutCheckUpdate',
                          ),
                          value: FlutterI18n.translate(
                            context,
                            checking
                                ? 'me.aboutChecking'
                                : hasUpdate
                                ? 'me.aboutUpdateAvailable'
                                : 'me.aboutUpToDate',
                            translationParams: {
                              'version': update?.version ?? '',
                            },
                          ),
                          valueColor: hasUpdate ? AppTokens.brandDeep : null,
                          valueLoading: checking,
                          onTap: () => unawaited(checkAppUpdate(context)),
                        );
                      },
                    ),
                    _LandscapeAboutRow(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: FlutterI18n.translate(context, 'me.aboutFeedback'),
                      onTap: () => context.push(MeRoutes.feedback),
                    ),
                    _LandscapeAboutRow(
                      icon: Icons.share_outlined,
                      title: FlutterI18n.translate(context, 'me.aboutShare'),
                      onTap: () => unawaited(
                        Share.share('禾禾影视 · 追番一个 App 就够了 ${AppUrls.repo}'),
                      ),
                    ),
                    _LandscapeAboutRow(
                      key: const Key('about-help'),
                      icon: Icons.help_outline,
                      title: FlutterI18n.translate(context, 'me.aboutHelp'),
                      onTap: () => context.push(MeRoutes.help),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: _LandscapeAboutCard(
                  rows: [
                    _LandscapeAboutRow(
                      icon: Icons.code,
                      title: FlutterI18n.translate(context, 'me.aboutGithub'),
                      value: AppUrls.repoSlug,
                      onTap: () => unawaited(
                        launchUrl(
                          Uri.parse(AppUrls.repo),
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                    ),
                    _LandscapeAboutRow(
                      icon: Icons.description_outlined,
                      title: FlutterI18n.translate(context, 'me.aboutLicense'),
                      onTap: () => context.push(MeRoutes.licenses),
                    ),
                    _LandscapeAboutRow(
                      icon: Icons.receipt_long_outlined,
                      title: FlutterI18n.translate(context, 'me.aboutLogs'),
                      onTap: () => context.push(MeRoutes.logs),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 48),
          Text(
            FlutterI18n.translate(context, 'me.aboutSlogan'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppTokens.textTertiary),
          ),
          const SizedBox(height: 8),
          Text(
            FlutterI18n.translate(context, 'me.aboutCopyright'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: AppTokens.controlBorder,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isTabletLandscape(context)) return _buildLandscape(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.aboutTitle')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          AppTokens.space6,
          AppTokens.space4,
          AppTokens.space6,
        ),
        children: [
          _buildBrand(context),
          const SizedBox(height: AppTokens.space6),
          MeListCard(
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([
                  manualUpdateChecking,
                  availableUpdate,
                ]),
                builder: (context, _) {
                  final checking = manualUpdateChecking.value;
                  final update = availableUpdate.value;
                  final hasUpdate = !checking && update != null;
                  return MeListRow(
                    key: const Key('about-check-update'),
                    icon: Icons.sync,
                    title: FlutterI18n.translate(
                      context,
                      'me.aboutCheckUpdate',
                    ),
                    subtitle: FlutterI18n.translate(
                      context,
                      checking
                          ? 'me.aboutChecking'
                          : hasUpdate
                          ? 'me.aboutUpdateAvailable'
                          : 'me.aboutUpToDate',
                      translationParams: {'version': update?.version ?? ''},
                    ),
                    subtitleColor: hasUpdate ? cs.primary : null,
                    trailing: checking
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: cs.primary,
                            ),
                          )
                        : null,
                    onTap: () => unawaited(checkAppUpdate(context)),
                  );
                },
              ),
              MeListRow(
                icon: Icons.code,
                title: FlutterI18n.translate(context, 'me.aboutGithub'),
                subtitle: AppUrls.repoSlug,
                showChevron: false,
                onTap: () => unawaited(
                  launchUrl(
                    Uri.parse(AppUrls.repo),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
              MeListRow(
                key: const Key('about-help'),
                icon: Icons.help_outline,
                title: FlutterI18n.translate(context, 'me.aboutHelp'),
                onTap: () => context.push(MeRoutes.help),
              ),
              MeListRow(
                icon: Icons.feedback_outlined,
                title: FlutterI18n.translate(context, 'me.aboutFeedback'),
                // 帧 142:99：应用内反馈表单（提交跳 GitHub 预填 issue）。
                onTap: () => context.push(MeRoutes.feedback),
              ),
              MeListRow(
                icon: Icons.description_outlined,
                title: FlutterI18n.translate(context, 'me.aboutLicense'),
                onTap: () => context.push(MeRoutes.licenses),
              ),
              MeListRow(
                icon: Icons.receipt_long_outlined,
                title: FlutterI18n.translate(context, 'me.aboutLogs'),
                onTap: () => context.push(MeRoutes.logs),
              ),
              MeListRow(
                icon: Icons.share_outlined,
                title: FlutterI18n.translate(context, 'me.aboutShare'),
                onTap: () => unawaited(
                  Share.share(
                    '禾禾影视 · 追番一个 App 就够了 '
                    '${AppUrls.repo}',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space6),
          Text(
            FlutterI18n.translate(context, 'me.aboutSlogan'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.45),
            ),
          ),
          const SizedBox(height: AppTokens.space1),
          Text(
            FlutterI18n.translate(context, 'me.aboutCopyright'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: cs.onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }

  /// 品牌区（帧 131:96~131:139）：品牌浅绿托 #E4F1EC r24 + 小禾苗矢量，
  /// 应用名 20/700 + 版本号 12 灰。
  Widget _buildBrand(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            // 品牌色托：两主题保持品牌浅绿（品牌识别，不随暗夜反转）。
            color: const Color(0xFFE4F1EC),
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Center(child: SproutLogo()),
        ),
        const SizedBox(height: AppTokens.space4),
        Text(
          FlutterI18n.translate(context, 'appTitle'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: AppTokens.space1),
        // 版本号唯一来源 = pubspec（package_info，main 预载已预热缓存）。
        FutureBuilder<String>(
          future: AppUpdater.currentVersion(),
          builder: (context, snapshot) {
            final version = snapshot.data ?? AppUpdater.cachedVersion;
            return Text(
              version.isEmpty ? '' : 'v$version',
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.45),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _LandscapeAboutCard extends StatelessWidget {
  const _LandscapeAboutCard({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: AppTokens.divider,
                ),
              ),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _LandscapeAboutRow extends StatelessWidget {
  const _LandscapeAboutRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
    this.valueColor,
    this.valueLoading = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? value;
  final Color? valueColor;
  final bool valueLoading;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppTokens.brandDeep),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 17 / 14,
                    fontWeight: FontWeight.w500,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                Flexible(
                  flex: 0,
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: valueColor ?? AppTokens.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (valueLoading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTokens.brandDeep,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: AppTokens.textTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
