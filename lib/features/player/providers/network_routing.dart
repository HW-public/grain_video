import 'package:grain_video/extension/models.dart';

/// 一次 open 该对播放地址做哪种选路动作。
///
/// 由扩展 `network` 声明决定，见 docs/plugin-network-contract.md。
enum NetworkAction {
  /// 用扩展声明的 IP（过 TLS 验证后）替换解析结果。
  adoptDeclared,

  /// 宿主多源解析 + 吞吐优选。
  prefer,

  /// 按系统 DNS 连接，但代理照常转发分片。
  systemDns,

  /// 全直连：不选路、不注代理。
  direct,
}

/// 计算本次 open 的选路动作。
///
/// 优先级：
/// 1. `resolve = none` → 全直连。没有代理就没有「按 IP 连接」的通道，
///    此时 `hosts` 也无从生效，不再浪费 TLS 验证；
/// 2. `hosts` 命中当前播放域名 → 用声明的 IP（TLS 验证在 CdnProxy 内做）；
///    全部验不过时调用方按 `resolve` 回落（`trusted` 再补一次优选）；
/// 3. `resolve = system` → 系统 DNS；
/// 4. 其余（含无法识别的取值）→ `trusted` 优选；只在 [refreshCdn] 为真时
///    才真的去探测（seek 重开复用已选节点）。
NetworkAction networkActionFor(StreamInfo stream, {required bool refreshCdn}) {
  if (stream.resolve == StreamResolve.none) return NetworkAction.direct;
  if (stream.declaredHosts.isNotEmpty) return NetworkAction.adoptDeclared;
  if (stream.resolve == StreamResolve.system) return NetworkAction.systemDns;
  return refreshCdn ? NetworkAction.prefer : NetworkAction.direct;
}
