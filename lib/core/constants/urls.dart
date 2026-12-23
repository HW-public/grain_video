/// 应用外部地址（GitHub 仓库 / Release / Issue）单一来源。
///
/// 仓库改名或迁移时只需改这里；展示用的 `owner/repo` 也由常量拼出。
abstract final class AppUrls {
  static const String repoOwner = 'HW-public';
  static const String repoName = 'grain_video';

  /// 展示用仓库名（关于页副标题与分享文案）。
  static const String repoSlug = '$repoOwner/$repoName';

  /// 仓库主页。
  static const String repo = 'https://github.com/$repoSlug';

  /// Releases latest API（更新检查）。
  static const String releasesApi =
      'https://api.github.com/repos/$repoSlug/releases/latest';

  /// Release 标签页前缀（更新日志外链）。
  static const String releasesTagBase = '$repo/releases/tag';

  /// Issues 列表页。
  static const String issues = '$repo/issues';

  /// 新建 Issue 页（反馈页预填 title/body）。
  static const String issuesNew = '$repo/issues/new';

  /// 插件分发仓库（grain_plugins）最新正式版本清单。
  static const String pluginManifest =
      'https://github.com/HW-public/grain_plugins/releases/latest/download/manifest.json';

  /// 新建 Issue 的 GitHub 地址（含 query 参数）。
  static Uri issuesNewUri([Map<String, String> queryParameters = const {}]) =>
      Uri.https('github.com', '/$repoSlug/issues/new', queryParameters);

  /// 指定 tag 的 Release 页面地址。
  static String releaseTag(String tagName) => '$releasesTagBase/$tagName';
}
