import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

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

  @override
  Widget build(BuildContext context) {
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
