import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../exceptions/app_exception.dart';
import '../net/github_mirror.dart';
import '../services/app_logger.dart';
import 'app_release.dart';

/// App 自升级：远端检查（GitHub Releases，镜像链兜底）→ 下载 APK → 系统安装器。
///
/// 强制更新标记：release body 以 `[force]` 行开头（CI 发版时写）。
abstract final class AppUpdater {
  static const _repoApi =
      'https://api.github.com/repos/HW-public/grain_video/releases/latest';

  /// 走镜像链（可用镜像优先，官方直连兜底）。注意：镜像站对 api.github.com
  /// 的路由常回 404/403 —— 不能当作「无发布」，官方源 404 才算无发布
  /// （见 [fetchLatestRelease] 中的 `prefix.isEmpty` 判断）。
  static const _mirrorPrefixes = GithubMirror.prefixes;

  // 检查/下载都要有超时：镜像站传到一半停滞时不能永久卡住下载弹窗。
  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
    ),
  );

  /// 单次检查请求的总时限（镜像涓流续命时 connect/receive 超时都不触发）。
  static const Duration _requestTimeout = Duration(seconds: 20);

  /// 发版时随 Release 发布的元数据文件（tag + 是否强制）。
  /// `/releases/latest/download/...` 不消耗 GitHub API 配额，
  /// 可绕开匿名 API 每小时 60 次的限流（真机 403 实测）。
  static const _latestJsonUrl =
      'https://github.com/HW-public/grain_video/releases/latest/download/latest.json';

  static const _releaseDownloadBase =
      'https://github.com/HW-public/grain_video/releases/download/';

  /// 发布资产命名（与 CI 一致）：grainVideo-{版本号}-android-{架构}.apk。
  static List<String> _assetNamesFor(String tag) {
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    return [
      'grainVideo-$version-android-arm64-v8a.apk',
      'grainVideo-$version-android-armeabi-v7a.apk',
      'grainVideo-$version-android-x86_64.apk',
      'grainVideo-$version-android-universal.apk',
    ];
  }

  /// 走 latest.json（无 API 配额）；不存在/解析失败返回 null 交由 API 链兜底。
  static Future<AppRelease?> _fetchViaLatestJson() async {
    for (final prefix in _mirrorPrefixes) {
      final host = prefix.isEmpty ? 'github.com' : Uri.parse(prefix).host;
      try {
        final res = await _dio
            .get<String>(
              prefix + _latestJsonUrl,
              options: Options(responseType: ResponseType.plain),
            )
            .timeout(_requestTimeout);
        final map = jsonDecode(res.data ?? '') as Map<String, dynamic>;
        final tag = (map['tag'] as String? ?? '').trim();
        if (tag.isEmpty) continue;
        final assets = {
          for (final name in _assetNamesFor(tag))
            name: '$_releaseDownloadBase$tag/$name',
        };
        final apkUrl = AppRelease.pickApkAsset(assets);
        if (apkUrl == null) continue;
        final force = map['force'] == true;
        // 更新日志与日期随 latest.json 下发（CI 写入），不再依赖 GitHub API。
        // 旧元数据缺字段时回退 API 取正文/发布日期。
        var notes = (map['notes'] as String? ?? '').trim();
        var date = (map['date'] as String? ?? '').trim();
        if (notes.isEmpty || date.isEmpty) {
          final details = await _fetchReleaseDetails(tag);
          if (notes.isEmpty) notes = details.notes;
          if (date.isEmpty) date = details.date ?? '';
        }
        AppLogger.i(
          'update',
          'latest.json <- $host tag=$tag force=$force '
              'notes=${notes.length} date=${date.isEmpty ? '-' : date}',
        );
        return AppRelease(
          tagName: tag,
          notes: notes,
          apkUrl: apkUrl,
          force: force,
          date: date.isEmpty ? null : date,
        );
      } on Object catch (e) {
        AppLogger.w('update', 'latest.json via $host failed', e);
      }
    }
    return null;
  }

  /// 兜底：从 GitHub API 取指定 tag 的 Release 正文与发布日期。
  /// 仅在 latest.json 缺 notes/date 字段（旧元数据）时调用；失败返回空值。
  static Future<({String notes, String? date})> _fetchReleaseDetails(
    String tag,
  ) async {
    try {
      final res = await _dio
          .get<Map<String, dynamic>>(
            'https://api.github.com/repos/HW-public/grain_video/releases/tags/$tag',
          )
          .timeout(_requestTimeout);
      var body = (res.data?['body'] as String? ?? '').trim();
      if (body.startsWith('[force]')) body = body.substring(7).trimLeft();
      final published = (res.data?['published_at'] as String? ?? '').trim();
      return (
        notes: body,
        date: published.length >= 10 ? published.substring(0, 10) : null,
      );
    } on Object catch (e) {
      AppLogger.w('update', 'fetch release details failed', e);
      return (notes: '', date: null);
    }
  }

  /// 已读取的版本号（x.y.z）；未预载时为空串。
  /// 版本唯一来源 = pubspec，禁止在页面里写死常量。
  static String get cachedVersion => _cachedVersion;
  static String _cachedVersion = '';

  /// 当前应用版本（x.y.z）。首次读取后缓存，重复调用零开销；
  /// main 预载阶段会提前调用，页面构建时可直接读 [cachedVersion]。
  static Future<String> currentVersion() async {
    if (_cachedVersion.isNotEmpty) return _cachedVersion;
    final info = await PackageInfo.fromPlatform();
    _cachedVersion = info.version;
    return _cachedVersion;
  }

  /// 拉取最新 release（镜像链首个成功者）。
  /// 拉最新 release（镜像链）；仓库尚无发布（404）返回 null——
  /// 那不是失败，是「无更新」。
  @visibleForTesting
  static Future<AppRelease?> Function()? debugFetchOverride;

  static Future<AppRelease?> fetchLatestRelease() async {
    final override = debugFetchOverride;
    if (override != null) return override();
    // 首选 latest.json（不吃 API 配额）；失败再走 API 镜像链。
    final viaJson = await _fetchViaLatestJson();
    if (viaJson != null) return viaJson;
    Object? lastError;
    for (final prefix in _mirrorPrefixes) {
      final host = prefix.isEmpty ? 'api.github.com' : Uri.parse(prefix).host;
      try {
        final res = await _dio
            .get<Map<String, dynamic>>(prefix + _repoApi)
            .timeout(_requestTimeout);
        final release = AppRelease.fromGitHubJson(res.data!);
        if (release != null) {
          AppLogger.i('update', 'latest <- $host tag=${release.tagName}');
          return release;
        }
        // 有响应但挑不出 APK 资产：可能是镜像缓存了残缺数据，继续下一源。
        lastError = StateError('$host: release 无 APK 资产');
        AppLogger.w('update', 'latest <- $host 无 APK 资产');
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        // 只有官方源 404 才代表仓库尚无发布；镜像 404 是路由不支持。
        if (status == 404 && prefix.isEmpty) {
          AppLogger.i('update', 'no release yet (404)');
          return null;
        }
        lastError = e;
        AppLogger.w(
          'update',
          'check via $host failed (${status ?? e.type.name})',
        );
      } on Object catch (e) {
        lastError = e;
        AppLogger.w('update', 'check via $host failed', e);
      }
    }
    throw StateError('检查更新失败: $lastError');
  }

  /// 判断 release 是否为可升级的新版本（结果入日志便于真机排查）。
  static Future<bool> isUpdateAvailable(AppRelease release) async {
    final current = await currentVersion();
    final newer = isNewerVersion(current: current, latest: release.version);
    AppLogger.i(
      'update',
      'current=$current latest=${release.version} newer=$newer',
    );
    return newer;
  }

  static Future<Directory> _apkDir() async {
    final cache = await getTemporaryDirectory();
    final dir = Directory('${cache.path}${Platform.pathSeparator}apk_updates');
    await dir.create(recursive: true);
    return dir;
  }

  /// APK 下载源顺序：加速镜像优先（GitHub 直连在国内常超时/龟速），
  /// 官方地址兜底。
  static const _downloadPrefixes = GithubMirror.prefixes;

  /// 单源下载总时限。receiveTimeout 只是**块间隔**：镜像以 1B/秒涓流
  /// 续命时永远不触发。用块间回调里的 Stopwatch 判总预算（K-18）。
  static const Duration _perSourceDownloadBudget = Duration(minutes: 3);

  /// 下载 APK（镜像链同上），[onProgress] 回调 0~1。
  /// 每源独立计时总预算，超时取消该源（CancelToken）并换下一个。
  static Future<File> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
    bool preferMirror = true,
  }) async {
    final dir = await _apkDir();
    final file = File(
      '${dir.path}${Platform.pathSeparator}grain_video_${release.version}.apk',
    );
    final prefixes = preferMirror
        ? _downloadPrefixes
        : GithubMirror.directFirstPrefixes();
    Object? lastError;
    for (final prefix in prefixes) {
      final host = prefix.isEmpty ? 'github.com' : Uri.parse(prefix).host;
      final cancel = CancelToken();
      final sourceWatch = Stopwatch()..start();
      Timer? deadlineTimer;
      try {
        AppLogger.i('update', 'apk download via $host');
        // 先归零：换源时进度条不能停在上一源的数值，连接阶段也要有反馈。
        onProgress?.call(0);
        // 绝对截止：即便 onReceiveProgress 不再回调（对端停发/涓流），
        // 计时器仍会取消请求，不让该源无限续命。
        deadlineTimer = Timer(_perSourceDownloadBudget, () {
          if (!cancel.isCancelled) {
            AppLogger.w(
              'update',
              'apk $host exceeded ${_perSourceDownloadBudget.inMinutes}min, cancel',
            );
            cancel.cancel('per-source timeout');
          }
        });
        var lastMilestone = -1;
        await _dio.download(
          prefix + release.apkUrl,
          file.path,
          cancelToken: cancel,
          // 单块间隔超时：镜像卡住时尽快换下一个源（全局 receiveTimeout 30s 太钝）。
          options: Options(receiveTimeout: const Duration(seconds: 15)),
          onReceiveProgress: (received, total) {
            if (sourceWatch.elapsed > _perSourceDownloadBudget) {
              if (!cancel.isCancelled) cancel.cancel('per-source timeout');
              return;
            }
            if (total <= 0) return;
            final progress = received / total;
            final milestone = ((progress * 100) ~/ 10) * 10;
            if (milestone != lastMilestone) {
              lastMilestone = milestone;
              AppLogger.i(
                'update',
                'apk $host $milestone% (${sourceWatch.elapsed.inSeconds}s)',
              );
            }
            onProgress?.call(progress);
          },
        );
        if (await file.exists() && await file.length() > 0) {
          AppLogger.i('update', 'apk <- $host ${await file.length()}B');
          return file;
        }
        lastError = StateError('$host: 下载文件为空');
      } on Object catch (e) {
        lastError = e;
        AppLogger.w('update', 'apk download via $host failed', e);
        // 取消后残留的半截文件必须清掉，否则下一源拿它当完整产物校验。
        try {
          if (await file.exists()) await file.delete();
        } on Object {
          // 清理失败不阻塞换源。
        }
      } finally {
        deadlineTimer?.cancel();
      }
    }
    AppLogger.e('update', 'apk download failed', lastError);
    // 类型化异常：UI 走 friendlyError，不再把 "Bad state: ..." 原文抛给用户。
    throw NetworkException('下载失败', lastError);
  }

  /// 调系统安装器安装 APK；用户需授予「安装未知应用」权限。
  static Future<OpenResult> installApk(File apk) {
    return OpenFilex.open(apk.path);
  }

  /// 安装包缓存占用（字节）。
  static Future<int> apkCacheBytes() async {
    try {
      final cache = await getTemporaryDirectory();
      final dir = Directory(
        '${cache.path}${Platform.pathSeparator}apk_updates',
      );
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is File) total += await entity.length();
      }
      return total;
    } on Object {
      return 0;
    }
  }

  /// 清空安装包缓存。
  static Future<void> clearApkCache() async {
    try {
      final cache = await getTemporaryDirectory();
      final dir = Directory(
        '${cache.path}${Platform.pathSeparator}apk_updates',
      );
      if (await dir.exists()) await dir.delete(recursive: true);
    } on Object {
      // 清理失败不阻塞。
    }
  }

  /// 安装包与临时目录残留（不含图片缓存目录）。
  static Future<int> tempCacheBytes() async {
    try {
      final cache = await getTemporaryDirectory();
      var total = await apkCacheBytes();
      await for (final entity in cache.list()) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name == 'app_image_cache') continue;
        if (entity is File) {
          total += await entity.length().catchError((Object _) => 0);
        }
      }
      return total;
    } on Object {
      return 0;
    }
  }

  /// 清空安装包与临时目录残留（不含图片缓存目录）。
  static Future<void> clearTempCache() async {
    try {
      final cache = await getTemporaryDirectory();
      await for (final entity in cache.list()) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name == 'app_image_cache') continue;
        await entity.delete(recursive: true);
      }
    } on Object {
      // 清理失败不阻塞。
    }
  }
}
