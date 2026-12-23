/// 网络代理配置（值对象：enabled/mode/host/port）。
class ProxyConfig {
  const ProxyConfig({
    this.enabled = false,
    this.mode = 'http',
    this.host = '',
    this.port = 0,
  });

  /// 启用开关（帧 27:212 独立开关，关闭时保留填写值）。
  final bool enabled;

  /// http / socks5（SOCKS4 底层网络栈不支持，设计稿已移除）。
  final String mode;
  final String host;
  final int port;

  bool get valid => host.isNotEmpty && port > 0;

  /// 实际生效 = 开关开 + 地址完整。
  bool get active => enabled && valid;

  /// dio/mpv 通用的代理 URL（http://host:port 或 socks5://host:port）。
  /// 未生效返回 null。
  String? get url => active ? '$mode://$host:$port' : null;
}
