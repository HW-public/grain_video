/// GitHub Release 加速镜像前缀链（前缀 + 完整 GitHub URL）。
///
/// 统一顺序：先走当前可用的加速镜像，全部失败再回退官方直连（空前缀）。
/// 镜像可用性随网络环境变化，2026-12-17 真机实测：
/// gh.ddlc.top / gh.dpik.top / v6.gh-proxy.com / ghfile.geekertao.top /
/// gh-proxy.com 可拉取 Release 附件；ghfast.top、mirror.ghproxy.com、
/// ghproxy.net、hub.gitmirror.com 已失效（DNS 解析失败）。
abstract final class GithubMirror {
  /// 镜像前缀（由快到慢）+ 官方直连兜底。
  static const List<String> prefixes = [
    'https://gh.ddlc.top/',
    'https://gh.dpik.top/',
    'https://v6.gh-proxy.com/',
    'https://ghfile.geekertao.top/',
    'https://gh-proxy.com/',
    '', // 官方直连兜底
  ];

  /// 由官方 GitHub URL 生成镜像链。
  static List<String> urls(String url) => [
    for (final prefix in prefixes) '$prefix$url',
  ];

  /// 官方直连优先、镜像兜底的顺序（用户手动选「官方直连优先」下载时用）。
  static List<String> directFirstPrefixes() => [
    '',
    for (final prefix in prefixes)
      if (prefix.isNotEmpty) prefix,
  ];
}
