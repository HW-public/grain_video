/// 节点解析策略（扩展 `watch` 返回值 `network.resolve`）。
///
/// 只决定「域名如何变成连接」与「是否注入代理」；HLS 广告过滤不受它影响，
/// 见 docs/plugin-network-contract.md。
enum StreamResolve {
  /// 多源交叉验证 + TLS 实证 + 吞吐优选（默认）。
  trusted,

  /// 跳过优选，按系统 DNS 连接；仍注入代理用于分片转发。
  system,

  /// 同上且不注入任何代理。
  none;

  static StreamResolve parse(Object? raw) {
    return switch (raw) {
      'system' => StreamResolve.system,
      'none' => StreamResolve.none,
      _ => StreamResolve.trusted,
    };
  }
}
