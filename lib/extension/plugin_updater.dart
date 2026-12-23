import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

import 'package:grain_video/core/constants/urls.dart';
import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/net/github_mirror.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 在线插件更新：拉清单 → 校验 sha256 + Ed25519 签名 → 安全替换安装。
///
/// 清单来源为 grain_plugins 仓库的 Release 资产（见该仓库 README）；
/// 签名消息固定为 UTF-8 字符串 `{package}|{version}|{sha256}`，
/// 公钥 [defaultPublicKeyHex] 内置宿主，不随清单下发。
class PluginUpdater {
  PluginUpdater({
    this.manifestUrl = defaultManifestUrl,
    this.publicKeyHex = defaultPublicKeyHex,
    Dio? dio,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               // 逐源短超时：镜像链本身即冗余，单源失败快速切下一源，
               // 避免「一直转圈」（不再叠加 RetryInterceptor）。
               connectTimeout: const Duration(seconds: 5),
               receiveTimeout: const Duration(seconds: 10),
             ),
           );

  /// 插件清单地址：GitHub 的 `releases/latest/download` 会 302 到最新一次
  /// **正式版本**（`v*` tag）的附件，宿主无需知道具体版本号。
  ///
  /// grain_plugins 已取消 `plugins-latest` 滚动发布，发插件版本一律打 `v*`
  /// tag；清单里每条插件的 `url` 也随之固化为该版本地址，因此「清单是哪个
  /// 版本、wasm 就下哪个版本」天然一致，不会出现清单与产物错配。
  static const String defaultManifestUrl = AppUrls.pluginManifest;

  /// 由官方 Release URL 生成镜像链（可用镜像前缀 + 官方直连兜底）。
  /// jsDelivr 只代理仓库文件，不代理 Release 附件，故不使用。
  static List<String> mirrorUrls(String url) => GithubMirror.urls(url);

  /// grain_plugins 签名公钥（Ed25519, 32 字节 hex）。
  static const String defaultPublicKeyHex =
      '0280177a17a8e5bab6b77f36108f21054e9b5be46c064da961ccdd0eb636d867';

  final String manifestUrl;
  final String publicKeyHex;
  final Dio _dio;

  /// 拉取并解析清单（网络/格式错误抛 [PluginUpdateException]）。
  ///
  /// 镜像链：GitHub 加速前缀 → 官方 Release 直连；单源短超时，总预算 40s。
  /// 每个来源再套一层总时限（K-18）：dio 的 `receiveTimeout` 只是分块间隔，
  /// 涓流镜像可以无限续命——超过剩余预算即用 [CancelToken] 取消请求，
  /// Future 以 [TimeoutException] 结束而不是挂住。
  Future<List<PluginRelease>> fetchManifest({Duration? timeout}) async {
    final deadline = DateTime.now().add(const Duration(seconds: 40));
    // K-18：单来源硬上限 20s（镜像链是冗余，一个来源不该吃掉全部预算）。
    const perSource = Duration(seconds: 20);
    final errors = <String>[];
    for (final url in mirrorUrls(manifestUrl)) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) break;
      final budget = remaining < perSource ? remaining : perSource;
      final host = Uri.tryParse(url)?.host ?? url;
      try {
        final releases = await _withBudget(
          budget,
          (cancelToken) => _fetchManifestFrom(
            url,
            timeout: timeout,
            cancelToken: cancelToken,
          ),
        );
        AppLogger.i(LogTag.plugin, 'manifest <- $host');
        return releases;
      } on Object catch (e) {
        errors.add('$host: $e');
      }
    }
    AppLogger.w(LogTag.plugin, 'manifest failed: ${errors.join(' | ')}');
    throw PluginUpdateException(
      '拉取插件清单失败（${errors.length} 个来源均不可用）'
      '${errors.isEmpty ? '' : ': ${errors.first}'}',
    );
  }

  Future<List<PluginRelease>> _fetchManifestFrom(
    String url, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    final resp = await _dio.get<dynamic>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        followRedirects: true,
        receiveTimeout: timeout ?? const Duration(seconds: 20),
      ),
    );
    final data = resp.data;
    final json = data is String ? jsonDecode(data) : data;
    if (json is! Map || json['plugins'] is! List) {
      throw const PluginUpdateException('清单格式无效');
    }
    final releases = <PluginRelease>[];
    for (final e in json['plugins'] as List) {
      final r = PluginRelease.fromJson(e);
      if (r != null) releases.add(r);
    }
    return releases;
  }

  /// 给单个网络请求加总时限（K-18）：到点 `cancel` 掉 dio 请求，
  /// Future 以 [TimeoutException] 结束（不抛 dio 的取消类型，调用方统一
  /// 当作该来源失败处理即可）。
  ///
  /// 另加 `.timeout` 硬闸：dio 的取消只在连接建立后才 abort，DNS 解析
  /// 卡住时 CancelToken 不生效，靠它保证单源不会吃穿总预算。
  static Future<T> _withBudget<T>(
    Duration budget,
    Future<T> Function(CancelToken cancelToken) run,
  ) async {
    if (budget <= Duration.zero) {
      throw TimeoutException('网络请求超出总预算', Duration.zero);
    }
    final cancelToken = CancelToken();
    final timer = Timer(budget, () {
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('超时（${budget.inSeconds}s 总预算）');
      }
    });
    try {
      return await run(cancelToken).timeout(
        budget,
        onTimeout: () {
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('超时（${budget.inSeconds}s 总预算）');
          }
          throw TimeoutException('网络请求超出总预算（${budget.inSeconds}s）');
        },
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw TimeoutException('网络请求超出总预算（${budget.inSeconds}s）');
      }
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  /// 校验下载字节：sha256 匹配清单，且签名对
  /// `{package}|{version}|{sha256}` 验签通过。
  Future<bool> verifyBytes(PluginRelease release, List<int> bytes) async {
    final sha = crypto.sha256.convert(bytes).toString();
    if (sha != release.sha256.toLowerCase()) return false;
    return verifySignature(release, sha);
  }

  /// 只验签（sha256 已独立核对的场景，如测试）。
  Future<bool> verifySignature(PluginRelease release, String sha256Hex) async {
    try {
      final message = utf8.encode(
        '${release.package}|${release.version}|${sha256Hex.toLowerCase()}',
      );
      final signatureBytes = _hexToBytes(release.signature);
      final publicKey = SimplePublicKey(
        _hexToBytes(publicKeyHex),
        type: KeyPairType.ed25519,
      );
      return await Ed25519().verify(
        message,
        signature: Signature(signatureBytes, publicKey: publicKey),
      );
    } catch (_) {
      return false;
    }
  }

  /// 下载 → 校验 → 安装/更新（失败不改变已安装版本）。
  Future<PluginEntry> installOrUpdate(
    PluginManager manager,
    PluginRelease release, {
    Directory? dir,
    Duration? timeout,
  }) async {
    final List<int> bytes;
    try {
      bytes = await _downloadWasm(release, timeout: timeout);
    } catch (e) {
      throw PluginUpdateException('下载 ${release.file} 失败: $e');
    }
    if (bytes.isEmpty) {
      throw PluginUpdateException('下载 ${release.file} 失败: 空响应');
    }
    if (!await verifyBytes(release, bytes)) {
      throw PluginUpdateException(
        '${release.package} 校验失败（sha256 或签名不匹配），已拒绝安装',
      );
    }
    try {
      return await manager.installBytes(
        bytes,
        fileName: release.file,
        dir: dir,
      );
    } catch (e) {
      throw PluginUpdateException('${release.package} 装载失败: $e');
    }
  }

  /// 按内容源站点分组（同一站点的多语言实现归为一组）。
  ///
  /// 清单条目带 `site`（内容源）与 `impl`（语言实现）；旧清单无 `site`
  /// 时回退按 package 分组。UI 据此一个站点一行、展开选实现。
  static Map<String, List<PluginRelease>> groupBySite(
    List<PluginRelease> releases,
  ) {
    final groups = <String, List<PluginRelease>>{};
    for (final r in releases) {
      final key = r.site.isEmpty ? r.package : r.site;
      groups.putIfAbsent(key, () => []).add(r);
    }
    return groups;
  }

  /// 从清单里筛出比已安装版本新的条目（按 package 匹配）。
  static List<PluginRelease> pendingUpdates(
    List<PluginRelease> releases,
    List<PluginEntry> installed,
  ) {
    return pendingFromVersions(releases, {
      for (final e in installed)
        if (e.info.package.isNotEmpty) e.info.package: e.info.version,
    });
  }

  /// [pendingUpdates] 的版本表版本（未安装的 package 也算待安装）。
  ///
  /// 已安装但本地版本为空（metadata 缺 version）时不判「可更新」：
  /// 拿空串去比较只会得到「清单版本更新」，每次进页面都误报更新。
  /// 条目仍在表里（值为空串），UI 据此显示「版本未知」。
  static List<PluginRelease> pendingFromVersions(
    List<PluginRelease> releases,
    Map<String, String> installedVersions,
  ) {
    return releases.where((r) {
      final local = installedVersions[r.package];
      if (local == null) return true; // 未安装 → 待安装
      if (local.trim().isEmpty) return false; // 版本未知 → 不提示更新
      return compareVersions(r.version, local) > 0;
    }).toList();
  }

  /// 下载 wasm：与清单同一条镜像链（jsDelivr 多边缘 → 加速前缀 → 官方源），
  /// 总预算 60s；每个来源再用 [CancelToken] 套剩余预算做硬截止（K-18）——
  /// 涓流镜像无限续命时，到点取消并切下一源，不会永久转圈。
  Future<List<int>> _downloadWasm(
    PluginRelease release, {
    Duration? timeout,
  }) async {
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    // K-18：单来源硬上限 30s；涓流镜像不能在总预算内无限续命。
    const perSource = Duration(seconds: 30);
    final errors = <String>[];
    for (final url in mirrorUrls(release.url)) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) break;
      final budget = remaining < perSource ? remaining : perSource;
      final host = Uri.tryParse(url)?.host ?? url;
      try {
        final bytes = await _withBudget(
          budget,
          (cancelToken) =>
              _downloadFrom(url, timeout: timeout, cancelToken: cancelToken),
        );
        if (bytes.isNotEmpty) {
          AppLogger.i(LogTag.plugin, 'wasm ${release.file} <- $host');
          return bytes;
        }
        errors.add('$host: 空响应');
      } catch (e) {
        errors.add('$host: $e');
      }
    }
    AppLogger.w(
      LogTag.plugin,
      'wasm ${release.file} failed: ${errors.join(' | ')}',
    );
    throw PluginUpdateException(
      '下载 ${release.file} 失败（${errors.length} 个来源均不可用）',
    );
  }

  Future<List<int>> _downloadFrom(
    String url, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    final resp = await _dio.get<List<int>>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: true,
        receiveTimeout: timeout ?? const Duration(seconds: 30),
      ),
    );
    return resp.data ?? const <int>[];
  }

  /// 显示用版本号：统一补 `v` 前缀。
  ///
  /// 两个来源不一致——插件 metadata 自带 `v`（v0.0.3），而清单由
  /// build_dist 剥掉 `v`（grain_plugins/scripts/meta_row.py）。UI 一律
  /// 经此格式化，既不会出现 `vv0.0.3`，也不会在更新提示里出现
  /// `v0.0.2 → 0.0.3` 这种前后不一致。
  static String displayVersion(String version) {
    final v = version.trim();
    if (v.isEmpty) return v;
    return v.startsWith('v') || v.startsWith('V') ? v : 'v$v';
  }

  /// 版本比较（宽松语义版本）：`v1.2.3` 与 `1.2.3` 等价；
  /// 数字段逐段比较，缺段视为 0；非数字后缀（-beta 等）只参与
  /// 兜底字符串比较。无法解析时按字符串比较。
  static int compareVersions(String a, String b) {
    final pa = _segments(a);
    final pb = _segments(b);
    if (pa == null || pb == null) return a.compareTo(b);
    final n = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < n; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    // 预发布后缀：`1.0.0-beta` < `1.0.0`
    final sa = _suffix(a);
    final sb = _suffix(b);
    if (sa.isEmpty && sb.isEmpty) return 0;
    if (sa.isEmpty) return 1;
    if (sb.isEmpty) return -1;
    return sa.compareTo(sb);
  }

  static List<int>? _segments(String version) {
    final core = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final main = core.split(RegExp(r'[-+]')).first;
    final parts = main.split('.');
    final out = <int>[];
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null) return null;
      out.add(n);
    }
    return out;
  }

  static String _suffix(String version) {
    final core = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final i = core.indexOf(RegExp(r'[-+]'));
    return i < 0 ? '' : core.substring(i + 1);
  }

  static Uint8List _hexToBytes(String hex) {
    final h = hex.trim();
    if (h.length.isOdd) throw const FormatException('odd hex length');
    final out = Uint8List(h.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(h.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

/// 清单中的一条插件发布记录。
class PluginRelease {
  const PluginRelease({
    required this.package,
    required this.name,
    required this.version,
    required this.file,
    required this.url,
    required this.sha256,
    required this.signature,
    this.site = '',
    this.impl = '',
    this.icon = '',
  });

  static PluginRelease? fromJson(Object? json) {
    if (json is! Map) return null;
    String s(String k) => json[k] is String ? json[k] as String : '';
    final pkg = s('package');
    final file = s('file');
    final url = s('url');
    final version = s('version');
    final sha = s('sha256');
    final sig = s('signature');
    if (pkg.isEmpty ||
        file.isEmpty ||
        url.isEmpty ||
        version.isEmpty ||
        sha.isEmpty ||
        sig.isEmpty ||
        !PluginManager.isSafeFileName(file)) {
      return null;
    }
    return PluginRelease(
      package: pkg,
      name: s('name'),
      version: version,
      file: file,
      url: url,
      sha256: sha.toLowerCase(),
      signature: sig.toLowerCase(),
      site: s('site'),
      impl: s('impl'),
      icon: s('icon'),
    );
  }

  final String package;
  final String name;
  final String version;
  final String file;
  final String url;
  final String sha256;
  final String signature;

  /// 内容源站点（如 `360zy.com`）；同站点可有多语言实现。
  final String site;

  /// 实现语言标识（如 `rust` / `ts`）。
  final String impl;

  /// 插件图标在线地址（插件 metadata 声明，可为空）。
  final String icon;

  @override
  String toString() => 'PluginRelease($package $version)';
}

// 更新流程异常（PluginUpdateException）已归入 core/exceptions 的异常体系，
// 由 friendlyError 统一映射用户文案。
