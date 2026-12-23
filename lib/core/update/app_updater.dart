import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/net/github_mirror.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/urls.dart';

/// App 自升级：远端检查（GitHub Releases，镜像链兜底）→ 下载 APK → 系统安装器。
///
/// 强制更新标记：release body 以 `[force]` 行开头（CI 发版时写）。
abstract final class AppUpdater {
  static const _repoApi = AppUrls.releasesApi;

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

  /// 静默检查本地缓存时长：减少冷启动镜像轮询与 GitHub API 限流（60 次/时）。
  static const Duration _cacheTtl = Duration(hours: 12);
  static const _cacheAtKey = 'update_latest_at';
  static const _cacheBodyKey = 'update_latest_body';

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

  /// 拉取最新 release（镜像链首个成功者，仓库尚无发布返回 null）。
  /// [forceRefresh]=false 时优先读 12h 内的静默检查缓存（含“无发布”结果）。
  @visibleForTesting
  static Future<AppRelease?> Function()? debugFetchOverride;

  static Future<({bool hit, AppRelease? release})> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final at = prefs.getInt(_cacheAtKey) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - at;
      if (age < 0 || age >= _cacheTtl.inMilliseconds) {
        return (hit: false, release: null);
      }
      final body = prefs.getString(_cacheBodyKey) ?? '';
      if (body.isEmpty) return (hit: false, release: null);
      if (body == 'null') return (hit: true, release: null);
      final release = AppRelease.fromGitHubJson(
        jsonDecode(body) as Map<String, dynamic>,
      );
      if (release != null) {
        AppLogger.i(LogTag.update, 'latest <- cache tag=${release.tagName}');
      }
      return (hit: true, release: release);
    } on Object {
      // 无插件（测试环境）/缓存损坏：视为未命中。
      return (hit: false, release: null);
    }
  }

  static Future<void> _writeCache(String body) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_cacheAtKey, DateTime.now().millisecondsSinceEpoch);
      await prefs.setString(_cacheBodyKey, body);
    } on Object {
      // 持久化失败不影响本次检查结果。
    }
  }

  static Future<AppRelease?> fetchLatestRelease({
    bool forceRefresh = false,
  }) async {
    final override = debugFetchOverride;
    if (override != null) return override();
    if (!forceRefresh) {
      final cached = await _readCache();
      if (cached.hit) return cached.release;
    }
    Object? lastError;
    for (final prefix in _mirrorPrefixes) {
      final host = prefix.isEmpty ? 'api.github.com' : Uri.parse(prefix).host;
      try {
        final res = await _dio
            .get<Map<String, dynamic>>(prefix + _repoApi)
            .timeout(_requestTimeout);
        final release = AppRelease.fromGitHubJson(res.data!);
        if (release != null) {
          AppLogger.i(LogTag.update, 'latest <- $host tag=${release.tagName}');
          await _writeCache(jsonEncode(res.data));
          return release;
        }
        // 有响应但挑不出 APK 资产：可能是镜像缓存了残缺数据，继续下一源。
        lastError = StateError('$host: release 无 APK 资产');
        AppLogger.w(LogTag.update, 'latest <- $host 无 APK 资产');
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        // 只有官方源 404 才代表仓库尚无发布；镜像 404 是路由不支持。
        if (status == 404 && prefix.isEmpty) {
          AppLogger.i(LogTag.update, 'no release yet (404)');
          await _writeCache('null');
          return null;
        }
        lastError = e;
        AppLogger.w(
          LogTag.update,
          'check via $host failed (${status ?? e.type.name})',
        );
      } on Object catch (e) {
        lastError = e;
        AppLogger.w(LogTag.update, 'check via $host failed', e);
      }
    }
    throw StateError('检查更新失败: $lastError');
  }

  /// 判断 release 是否为可升级的新版本（结果入日志便于真机排查）。
  static Future<bool> isUpdateAvailable(AppRelease release) async {
    final current = await currentVersion();
    final newer = isNewerVersion(current: current, latest: release.version);
    AppLogger.i(
      LogTag.update,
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
        AppLogger.i(LogTag.update, 'apk download via $host');
        // 先归零：换源时进度条不能停在上一源的数值，连接阶段也要有反馈。
        onProgress?.call(0);
        // 绝对截止：即便 onReceiveProgress 不再回调（对端停发/涓流），
        // 计时器仍会取消请求，不让该源无限续命。
        deadlineTimer = Timer(_perSourceDownloadBudget, () {
          if (!cancel.isCancelled) {
            AppLogger.w(
              LogTag.update,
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
                LogTag.update,
                'apk $host $milestone% (${sourceWatch.elapsed.inSeconds}s)',
              );
            }
            onProgress?.call(progress);
          },
        );
        if (await file.exists() && await file.length() > 0) {
          AppLogger.i(LogTag.update, 'apk <- $host ${await file.length()}B');
          return file;
        }
        lastError = StateError('$host: 下载文件为空');
      } on Object catch (e) {
        lastError = e;
        AppLogger.w(LogTag.update, 'apk download via $host failed', e);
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
    AppLogger.e(LogTag.update, 'apk download failed', lastError);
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
