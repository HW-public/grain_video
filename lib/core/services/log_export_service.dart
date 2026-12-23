import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 运行日志导出：写入临时文件后调系统分享面板。
///
/// 放在 core/services，页面不直接触碰 `dart:io` 与临时目录。
abstract final class LogExportService {
  static Future<void> shareLogs(String text, {required String subject}) async {
    if (text.isEmpty) return;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/hehe-logs.txt');
      await file.writeAsString(text);
      await Share.shareXFiles([XFile(file.path)], subject: subject);
    } on Object {
      // 分享取消/失败静默。
    }
  }
}
