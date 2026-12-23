import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 分区错误态：友好文案（D5 分层）+ 重试。
class SectionError extends StatelessWidget {
  const SectionError({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 130,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              friendlyError(context, error),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppTokens.danger),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                child: Text(FlutterI18n.translate(context, 'common.retry')),
              ),
          ],
        ),
      ),
    );
  }
}
