import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/settings/proxy_config.dart';
import 'package:grain_video/core/settings/proxy_setting.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 设置-网络代理（Figma 320:13504）：
/// 副标题 → 代理配置白卡（启用开关 + 类型单选 + 服务器/端口输入）
/// → 连接状态卡（按 proxyProvider.active 实时展示）。
/// 保存即生效（dart:io 全局指令每次请求现读；mpv 每次 open 前下发）。
class NetworkProxyPage extends ConsumerStatefulWidget {
  const NetworkProxyPage({super.key});

  @override
  ConsumerState<NetworkProxyPage> createState() => _NetworkProxyPageState();
}

class _NetworkProxyPageState extends ConsumerState<NetworkProxyPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(proxyProvider);
    _host = TextEditingController(text: cfg.host);
    _port = TextEditingController(text: cfg.port > 0 ? '${cfg.port}' : '');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  void _save({bool? enabled, String? mode}) {
    final cfg = ref.read(proxyProvider);
    ref
        .read(proxyProvider.notifier)
        .save(
          enabled: enabled ?? cfg.enabled,
          mode: mode ?? cfg.mode,
          host: _host.text.trim(),
          port: int.tryParse(_port.text.trim()) ?? 0,
        );
  }

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  Widget _buildProxyCard(
    BuildContext context,
    AppPalette palette,
    ProxyConfig cfg,
  ) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      FlutterI18n.translate(context, 'me.proxyEnable'),
                      style: const TextStyle(
                        fontSize: 15,
                        height: 18 / 15,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                  ),
                  SwitchTheme(
                    data: SwitchThemeData(
                      trackOutlineColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      trackColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? palette.primary
                            : AppTokens.wireTrack,
                      ),
                      thumbColor: const WidgetStatePropertyAll(
                        AppTokens.surface,
                      ),
                    ),
                    child: Switch(
                      value: cfg.enabled,
                      onChanged: (v) => _save(enabled: v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 1, color: AppTokens.divider),
            const SizedBox(height: 20),
            _FieldLabel(FlutterI18n.translate(context, 'me.proxyType')),
            const SizedBox(height: 12),
            _TypeRow(
              label: 'HTTP',
              selected: cfg.mode == 'http',
              onTap: () => _save(mode: 'http'),
            ),
            const SizedBox(height: 14),
            _TypeRow(
              label: 'SOCKS5',
              selected: cfg.mode == 'socks5',
              onTap: () => _save(mode: 'socks5'),
            ),
            const SizedBox(height: 24),
            _FieldLabel(FlutterI18n.translate(context, 'me.proxyHost')),
            const SizedBox(height: 10),
            _ProxyInput(
              controller: _host,
              hint: '10.43.28.12',
              pageBg: palette.pageBg,
              keyboardType: TextInputType.url,
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 20),
            _FieldLabel(FlutterI18n.translate(context, 'me.proxyPort')),
            const SizedBox(height: 10),
            _ProxyInput(
              controller: _port,
              hint: '7890',
              pageBg: palette.pageBg,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => _save(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLandscapeBody(
    BuildContext context,
    AppPalette palette,
    ProxyConfig cfg,
  ) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Text(
          FlutterI18n.translate(context, 'me.proxySubtitle'),
          style: const TextStyle(
            fontSize: 13,
            height: 16 / 13,
            color: AppTokens.textTertiary,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 430,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 700,
                child: _buildProxyCard(context, palette, cfg),
              ),
              const SizedBox(width: 24),
              Expanded(
                flex: 422,
                child: _StatusCard(cfg: cfg, palette: palette, landscape: true),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = ref.watch(paletteProvider);
    final cfg = ref.watch(proxyProvider);

    if (_isTabletLandscape(context)) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          toolbarHeight: 52,
          titleSpacing: 0,
          title: Text(
            FlutterI18n.translate(context, 'me.proxyTitle'),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        body: _buildLandscapeBody(context, palette, cfg),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.proxyTitle')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          AppTokens.space1,
          AppTokens.space4,
          AppTokens.space6,
        ),
        children: [
          Text(
            FlutterI18n.translate(context, 'me.proxySubtitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 24),
          _buildProxyCard(context, palette, cfg),
          const SizedBox(height: 20),
          _StatusCard(cfg: cfg, palette: palette),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        height: 16 / 13,
        fontWeight: FontWeight.w600,
        color: AppTokens.textPrimary,
      ),
    );
  }
}

/// 单选行（Figma 320:13523~13527）：20 外圈 + 选中 10 品牌绿内点 + 14 文字。
class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusChip),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: AppTokens.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppTokens.brandDeep : AppTokens.controlBorder,
                width: 1.5,
              ),
            ),
            child: selected
                ? const Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTokens.brandDeep,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(dimension: 10),
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              height: 17 / 14,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: selected ? AppTokens.textPrimary : AppTokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 输入框（Figma 320:13529/13532）：页面浅底、r10、1px 描边、高 48。
class _ProxyInput extends StatelessWidget {
  const _ProxyInput({
    required this.controller,
    required this.hint,
    required this.pageBg,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final Color pageBg;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AppTokens.divider),
    );
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        onChanged: onChanged,
        style: const TextStyle(
          fontSize: 14,
          height: 17 / 14,
          color: AppTokens.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
            fontSize: 14,
            color: AppTokens.textTertiary,
          ),
          filled: true,
          fillColor: pageBg,
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppTokens.brandDeep),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppTokens.space4,
            vertical: 15,
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.cfg,
    required this.palette,
    this.landscape = false,
  });

  final ProxyConfig cfg;
  final AppPalette palette;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final active = cfg.active;
    final statusText = active
        ? FlutterI18n.translate(
            context,
            'me.proxyStatusOn',
            translationParams: {
              'detail': '${cfg.mode.toUpperCase()} ${cfg.host}:${cfg.port}',
            },
          )
        : FlutterI18n.translate(
            context,
            cfg.enabled ? 'me.proxyStatusInvalid' : 'me.proxyStatusOff',
          );
    final statusRow = Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: active ? palette.primary : AppTokens.controlBorder,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              statusText,
              style: TextStyle(
                fontSize: 13,
                height: 16 / 13,
                fontWeight: FontWeight.w500,
                color: active ? AppTokens.brandDeep : AppTokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      padding: EdgeInsets.fromLTRB(24, 24, landscape ? 24 : 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CustomPaint(painter: _GlobePainter()),
              ),
              const SizedBox(width: 12),
              Text(
                FlutterI18n.translate(context, 'me.proxyStatusTitle'),
                style: const TextStyle(
                  fontSize: 15,
                  height: 18 / 15,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: landscape ? 22 : 20),
          statusRow,
          if (landscape) ...[
            const SizedBox(height: 30),
            const Divider(height: 1, thickness: 1, color: AppTokens.divider),
            const SizedBox(height: 23),
            Text(
              FlutterI18n.translate(context, 'me.proxyScopeHint'),
              style: const TextStyle(
                fontSize: 12.5,
                height: 15 / 12.5,
                color: AppTokens.textSecondary,
              ),
            ),
          ] else ...[
            const SizedBox(height: 14),
            Text(
              FlutterI18n.translate(context, 'me.proxyScopeHint'),
              style: const TextStyle(
                fontSize: 11,
                height: 14 / 11,
                color: AppTokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 连接状态标题左侧的 24×24 线框地球图标（Figma 320:13535）。
class _GlobePainter extends CustomPainter {
  const _GlobePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: 9);
    canvas.drawCircle(rect.center, 9, paint);
    canvas.drawOval(
      Rect.fromCenter(center: rect.center, width: 9, height: 18),
      paint,
    );
    canvas.drawLine(
      Offset(rect.left, rect.center.dy),
      Offset(rect.right, rect.center.dy),
      paint,
    );
  }

  @override
  bool shouldRepaint(_GlobePainter oldDelegate) => false;
}
