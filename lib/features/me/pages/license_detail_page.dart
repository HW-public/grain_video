import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/features/me/data/license_entries.dart';
import 'package:grain_video/features/me/widgets/license_style.dart';

/// 开源许可详情（Figma 320:16413）：
/// 组件信息卡（托 + 名称/版本/许可徽标 + 语言/来源/版权）→
/// 许可权限摘要 → 许可证全文卡（可滚动 + 复制）→ 底部操作栏
/// （上游仓库 / 复制许可证全文）。
class LicenseDetailPage extends StatelessWidget {
  const LicenseDetailPage({super.key, required this.entry});

  final LicenseEntry entry;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: entry.text));
    if (!context.mounted) return;
    showAppToast(context, FlutterI18n.translate(context, 'me.licenseCopied'));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          FlutterI18n.translate(context, 'me.licenseDetailTitle'),
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppTokens.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          AppTokens.space1,
          AppTokens.space4,
          AppTokens.space4,
        ),
        children: [
          _ComponentCard(entry: entry, surface: cs.surface),
          const SizedBox(height: 10),
          Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Row(
              children: [
                Expanded(
                  child: _PermItem(labelKey: 'me.licensePermCommercial'),
                ),
                Expanded(child: _PermItem(labelKey: 'me.licensePermModify')),
                Expanded(
                  child: _PermItem(labelKey: 'me.licensePermDistribute'),
                ),
                Expanded(
                  child: _PermItem(
                    labelKey: 'me.licensePermNotice',
                    notice: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _LicenseCard(
            entry: entry,
            surface: cs.surface,
            onCopy: () => unawaited(_copy(context)),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Container(
            height: 68,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTokens.licenseCardBorder),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 118,
                  height: 42,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: cs.surface,
                      foregroundColor: AppTokens.textSecondary,
                      side: const BorderSide(
                        color: AppTokens.licenseCardBorder,
                      ),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => unawaited(
                      launchUrl(
                        Uri.parse(entry.homepage),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.public_rounded,
                          size: 15,
                          color: AppTokens.licenseMintInk,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          FlutterI18n.translate(context, 'me.licenseUpstream'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTokens.defaultPalette.primary,
                        foregroundColor: AppTokens.textPrimary,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => unawaited(_copy(context)),
                      child: Text(
                        FlutterI18n.translate(context, 'me.licenseCopyFull'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ComponentCard extends StatelessWidget {
  const _ComponentCard({required this.entry, required this.surface});

  final LicenseEntry entry;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final tone = licenseToneColors(entry.tone, detail: true);
    final family = licenseFamilyColors(entry.licenseFamily);
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tone.tile,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  entry.mark,
                  style: TextStyle(
                    fontSize: 22,
                    height: 27 / 22,
                    fontWeight: FontWeight.w700,
                    color: tone.ink,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    entry.name,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      height: 22 / 18,
                                      fontWeight: FontWeight.w700,
                                      color: AppTokens.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                constraints: const BoxConstraints(minWidth: 62),
                                height: 20,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppTokens.licenseCodeBg,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppTokens.licenseCardBorder,
                                  ),
                                ),
                                child: Text(
                                  FlutterI18n.translate(
                                    context,
                                    'me.licenseVersion',
                                    translationParams: {
                                      'version': entry.version,
                                    },
                                  ),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    height: 13 / 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: AppTokens.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          constraints: const BoxConstraints(minWidth: 108),
                          height: 24,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: family.bg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            entry.licenseLabel,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11,
                              height: 13 / 11,
                              fontWeight: FontWeight.w600,
                              color: family.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      FlutterI18n.translate(context, entry.descKey),
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 15 / 12.5,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Container(height: 1, color: AppTokens.licenseCardBorder),
          const SizedBox(height: 13),
          Row(
            children: [
              _MetaText(
                label: FlutterI18n.translate(context, 'me.licenseMetaLanguage'),
                value: entry.language,
              ),
              const SizedBox(width: 14),
              _MetaText(
                label: FlutterI18n.translate(context, 'me.licenseMetaSource'),
                value: entry.source,
              ),
            ],
          ),
          if (entry.copyright.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              entry.copyright,
              style: const TextStyle(
                fontSize: 11,
                height: 13 / 11,
                color: AppTokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label  $value',
      style: const TextStyle(
        fontSize: 11.5,
        height: 14 / 11.5,
        color: AppTokens.textTertiary,
      ),
    );
  }
}

class _PermItem extends StatelessWidget {
  const _PermItem({required this.labelKey, this.notice = false});

  final String labelKey;
  final bool notice;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            notice ? Icons.error_rounded : Icons.check_circle_rounded,
            size: 16,
            color: notice
                ? AppTokens.licenseNoticeAmber
                : AppTokens.licenseMintInk,
          ),
          const SizedBox(width: 4),
          Text(
            FlutterI18n.translate(context, labelKey),
            style: TextStyle(
              fontSize: 11.5,
              height: 14 / 11.5,
              fontWeight: FontWeight.w500,
              color: notice ? AppTokens.textSecondary : AppTokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LicenseCard extends StatelessWidget {
  const _LicenseCard({
    required this.entry,
    required this.surface,
    required this.onCopy,
  });

  final LicenseEntry entry;
  final Color surface;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    FlutterI18n.translate(
                      context,
                      'me.licenseFullTitle',
                      translationParams: {'name': entry.licenseLabel},
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 17 / 14,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: onCopy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.copy_rounded,
                          size: 15,
                          color: AppTokens.licenseMintInk,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          FlutterI18n.translate(context, 'me.licenseCopy'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            height: 14 / 11.5,
                            fontWeight: FontWeight.w500,
                            color: AppTokens.licenseMintInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          Container(
            height: 350,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppTokens.licenseCodeBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Text(
                entry.text,
                style: const TextStyle(
                  fontSize: 9,
                  height: 14 / 9,
                  fontFamily: 'monospace',
                  color: AppTokens.licenseCodeText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
