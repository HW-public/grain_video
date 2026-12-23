import 'dart:convert';
import 'dart:typed_data';

int headerEnd(List<int> bytes) {
  for (var i = 3; i < bytes.length; i++) {
    if (bytes[i - 3] == 13 &&
        bytes[i - 2] == 10 &&
        bytes[i - 1] == 13 &&
        bytes[i] == 10) {
      return i + 1;
    }
  }
  return -1;
}

bool isLoopbackHost(String host) {
  final value = host.toLowerCase();
  return value == '127.0.0.1' || value == 'localhost' || value == '::1';
}

/// 优选缓存键：同一 host 的 http/https 可能落在不同节点与不同端口，
/// 只按 host 缓存会让后写入的结果覆盖先前的（探测用的端口也会错）。
String cdnCacheKey(String host, int port) => '$host:$port';

/// 交叉验证：只保留被至少 [minAgreement] 个**不同解析来源**同时返回的 IP。
/// 输入按来源分组（每组是一次独立解析的结果）。国内这类源被 DNS 污染时，
/// 被污染的几个来源会给出一整组假地址、真实来源给出真实地址，二者几乎
/// 不会重合，因此「多源一致」是识别假 IP 的有效信号。
Set<String> confirmByAgreement(Iterable<Set<String>> groups, int minAgreement) {
  final votes = <String, int>{};
  for (final group in groups) {
    for (final ip in group) {
      votes[ip] = (votes[ip] ?? 0) + 1;
    }
  }
  return votes.entries
      .where((e) => e.value >= minAgreement)
      .map((e) => e.key)
      .toSet();
}

/// 是否属于已知的 DNS 投毒落地网段（Facebook/Dropbox/黑洞）。
///
/// 这些网段的地址不可能为影视源域名出示有效证书，TLS 验证前直接剔除，
/// 省掉一次 3s 的连接/握手超时。
bool isPoisonedSubnet(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]) ?? -1;
  final b = int.tryParse(parts[1]) ?? -1;
  if (a <= 0) return true; // 0.0.0.0 / 非法
  if (a == 31 && b == 13) return true; // Facebook
  if (a == 157 && b == 240) return true; // Facebook
  if (a == 69 && b == 63) return true; // Facebook
  if (a == 173 && b == 252) return true; // Facebook
  if (a == 66 && b == 220) return true; // Facebook
  if (a == 108 && b == 160) return true; // Dropbox
  return false;
}

bool isIPv4(String s) {
  final parts = s.split('.');
  if (parts.length != 4) return false;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}

/// 解析 CONNECT 的 authority 形式（`host:port` / `[v6]:port`）。
({String host, int port})? parseAuthority(String value) {
  if (value.startsWith('[')) {
    final close = value.indexOf(']');
    if (close < 0 || close + 1 >= value.length) return null;
    if (value[close + 1] != ':') return null;
    final port = int.tryParse(value.substring(close + 2));
    if (port == null) return null;
    return (host: value.substring(1, close), port: port);
  }
  final colon = value.lastIndexOf(':');
  if (colon <= 0) return null;
  final port = int.tryParse(value.substring(colon + 1));
  if (port == null) return null;
  return (host: value.substring(0, colon), port: port);
}

/// 构造 DNS A 查询报文（标准 12 字节头 + 单问题）。
Uint8List buildDnsQueryA(int id, String host) {
  final builder = BytesBuilder();
  builder.addByte(id >> 8);
  builder.addByte(id & 0xff);
  builder.add(const [0x01, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
  for (final label in host.split('.')) {
    if (label.isEmpty) continue;
    final bytes = ascii.encode(label);
    if (bytes.length > 63) continue;
    builder.addByte(bytes.length);
    builder.add(bytes);
  }
  builder.addByte(0);
  builder.add(const [0x00, 0x01, 0x00, 0x01]); // TYPE=A, CLASS=IN
  return builder.toBytes();
}

/// 解析 DNS 响应里的 A 记录（忽略 CNAME 等其它类型）。
List<String> parseDnsAResponse(Uint8List data) {
  if (data.length < 12) return const [];
  final questions = (data[4] << 8) | data[5];
  final answers = (data[6] << 8) | data[7];
  var offset = 12;
  for (var i = 0; i < questions; i++) {
    offset = _skipName(data, offset);
    if (offset < 0 || offset + 4 > data.length) return const [];
    offset += 4;
  }
  final result = <String>[];
  for (var i = 0; i < answers; i++) {
    offset = _skipName(data, offset);
    if (offset < 0 || offset + 10 > data.length) break;
    final type = (data[offset] << 8) | data[offset + 1];
    final length = (data[offset + 8] << 8) | data[offset + 9];
    offset += 10;
    if (offset + length > data.length) break;
    if (type == 1 && length == 4) {
      result.add(
        '${data[offset]}.${data[offset + 1]}.'
        '${data[offset + 2]}.${data[offset + 3]}',
      );
    }
    offset += length;
  }
  return result;
}

int _skipName(Uint8List data, int offset) {
  var cursor = offset;
  while (cursor < data.length) {
    final length = data[cursor];
    if (length == 0) return cursor + 1;
    if ((length & 0xc0) == 0xc0) return cursor + 2;
    cursor += 1 + length;
  }
  return -1;
}
