import 'dart:convert';
import 'dart:isolate';

/// 超过该字节数的插件响应走后台 isolate 解码（K-19：大 JSON 不占主 isolate）。
const int pluginJsonIsolateThreshold = 64 * 1024;

/// 解码插件 JSON：小响应同步；大响应在 `Isolate.run` 后台解码。
/// 只返回原始 JSON 结构，对象映射仍由当前 isolate 的 `parseJson` 完成
/// （自定义对象跨 isolate 需 deep copy，得不偿失）。
Future<Object?> decodePluginJsonAsync(String raw) async {
  if (raw.length <= pluginJsonIsolateThreshold) return decodePluginJson(raw);
  return Isolate.run(() => decodePluginJson(raw));
}

/// 解析插件 JSON（同步）：非 JSON 抛 FormatException（带插件域前缀）。
Object? decodePluginJson(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException catch (e) {
    throw FormatException('plugin returned invalid JSON: ${e.message}');
  }
}
