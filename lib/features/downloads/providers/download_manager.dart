import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/services/notification_service.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/download_gateway.dart';
import 'package:grain_video/data/db/downloads_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/downloads/providers/hls_engine.dart';
import 'package:grain_video/core/constants/download_status.dart';
import 'package:grain_video/core/constants/route_queries.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 下载引擎（riverpod 3 Notifier）：队列 + HLS 分段/直连文件双模式 +
/// 暂停/续下/重试/删除 + 全部暂停/开始。文件存应用文档 downloads/。
///
/// 续传为整任务重下（不做 Range 断点）；HLS 输出拼接 .ts（mpv 可直放）。
/// 进度写库做 300ms 节流。
/// HLS 分段暂停阈值（用户拍板 2026-12-01）：当前分段已下过半时暂停只做
/// 软暂停——等本段完整落盘再停；不足一半立即取消，整段作废重下。
const double kSoftPauseSegmentThreshold = 0.5;

/// 暂停决策：分段进度 ≥ 阈值（或总长未知但已过半）返回 true。
/// 总长未知（null 由调用方传入 0）按 0 处理，一律立即取消。
bool shouldSoftPauseSegment(double? segmentFraction) =>
    segmentFraction != null && segmentFraction >= kSoftPauseSegmentThreshold;

/// 任务期望态：用户最近一次明确意图。pause/resume/remove 只改这里，
/// 下载循环写终态前再与代际比对，过期写入一律丢弃（R2-03）。
enum _Desired { run, stop }

/// HLS 循环的收尾事实：是否在分段边界主动停下、实际完成的分段数。
/// 完成度只信这个快照，不读可能被后续进度写覆盖的共享状态。
typedef _HlsOutcome = ({bool softStopped, int done, int total});

class DownloadManager extends Notifier<List<Download>> {
  // 连接阶段也要有超时：仅设 receiveTimeout 时，被丢包/黑洞的连接会
  // 卡在 0% 数分钟（走系统默认超时）。
  final _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
  final _tokens = <int, CancelToken>{};

  /// 正在尝试启动的任务：在进入串行闸之前同步占位，防止两次 resume
  /// 都通过 `_tokens` 检查后并发启动同一个任务（双写同一文件）。
  final _starting = <int>{};

  /// 每任务期望态（run/stop）。软暂停只登记 stop，由下载循环在分段边界
  /// 自行停下；resume 改回 run，两者不再共用同一个集合。
  final _desired = <int, _Desired>{};

  /// 每任务代际：pause/resume/remove 各 +1。下载循环启动时快照，
  /// 所有终态写入（paused/done/failed）落库前比对，不一致即丢弃——
  /// 防止收尾窗口内的旧循环用过期判定覆盖用户新意图（R2-03）。
  final _epoch = <int, int>{};

  /// 当前分段下载进度（0~1）；总长未知时为 0。
  final _segmentFraction = <int, double>{};

  var _activeCount = 0;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  /// K-03：正文流的块间空闲超时。dio 的 receiveTimeout 只覆盖响应头，
  /// 对端发完头后断流/慢滴时该段 awaited 会永不返回，并发位不归还。
  static const _segmentIdleTimeout = Duration(seconds: 20);

  /// 单段网络失败重试次数（总尝试 = 1 + 2，指数退避 1s/2s）。
  static const _segmentRetries = 2;

  /// 直连文件下载的空闲看门狗与重试次数（同 K-03）。
  static const _fileIdleTimeout = Duration(seconds: 30);
  static const _fileRetries = 2;

  DownloadsRepository get _repo => ref.read(downloadsRepositoryProvider);

  @override
  List<Download> build() {
    // 注册跨 feature 入队网关（播放器选集弹层经此触发，见 DownloadGateway）。
    DownloadGateway.enqueue = enqueueFromQuery;
    DownloadGateway.isEnqueued = _isEnqueued;
    DownloadGateway.count = _enqueuedCount;
    // 容器销毁时摘掉静态回调，避免后续读取落到已失效的 notifier 上。
    ref.onDispose(() {
      if (DownloadGateway.enqueue == enqueueFromQuery) {
        DownloadGateway.enqueue = null;
      }
      if (DownloadGateway.isEnqueued == _isEnqueued) {
        DownloadGateway.isEnqueued = null;
      }
      if (DownloadGateway.count == _enqueuedCount) {
        DownloadGateway.count = null;
      }
    });
    Future<void>.microtask(_restoreInterruptedTasks);
    return const [];
  }

  bool _isEnqueued(String package, String episodeUrl) => state.any(
    (d) =>
        d.sourcePackage == package &&
        d.episodeUrl == episodeUrl &&
        d.status != DownloadStatus.failed.name,
  );

  // 「我的」入口卡数量：读当前记录数（配合 version 触发重建）。
  // 与下载页一致按已安装插件过滤；调用时读（非 build 时快照），
  // 插件装卸由「我的」页 watch 的内容 provider 触发整卡重建刷新。
  int _enqueuedCount() {
    final installed = ref.read(installedPluginPackagesProvider);
    return state.where((d) => installed.contains(d.sourcePackage)).length;
  }

  /// 进程重启恢复：queued/downloading 都是内存运行态，进程结束后并不存在
  /// 真实下载循环。恢复为 paused，保留字节/分段/路径，由用户点继续续传；
  /// 不自动启动，避免 App 刚启动就消耗流量。
  Future<void> _restoreInterruptedTasks() async {
    try {
      final rows = await _repo.list();
      state = rows;
      final interrupted = rows.where(
        (d) => DownloadStatus.parse(d.status).isActive,
      );
      var recovered = 0;
      for (final row in interrupted) {
        await _repo.updateStatus(row.id, DownloadStatus.paused);
        _patch(row.id, status: DownloadStatus.paused);
        recovered++;
      }
      if (recovered > 0) {
        AppLogger.i(
          LogTag.download,
          'recovered $recovered interrupted task(s)',
        );
      }
    } on Object catch (e) {
      // 启动恢复失败不能让「下载」页永远空白：留痕并继续发布版本号。
      AppLogger.e(LogTag.download, 'restore interrupted tasks failed', e);
    }
    DownloadGateway.version.value++; // 首载/恢复完成：入口卡等监听方重建
  }

  /// 终态写入许可：代际未变，说明本循环启动后用户没有 pause/resume/remove。
  /// 不满足时本循环的一切终态写入（paused/done/failed）都必须丢弃。
  bool _ownsLoop(int id, int epoch) => (_epoch[id] ?? 0) == epoch;

  /// 暂停收尾的写入许可：代际未变，或用户停顿意图仍未撤销。
  /// 后者让软暂停的循环能在分段边界自行写 paused，但绝不写 done/failed。
  bool _mayWritePaused(int id, int epoch) =>
      _ownsLoop(id, epoch) || _desired[id] == _Desired.stop;

  Future<void> _fail(int id, String message, {int? epoch}) async {
    // 过期循环的失败不能盖掉用户新意图（已点继续/已删除）。
    if (epoch != null && !_ownsLoop(id, epoch)) {
      if (_desired[id] == _Desired.stop && state.any((d) => d.id == id)) {
        // 用户恰好点了暂停：按暂停收尾，不把主动停止报成失败。
        AppLogger.i(LogTag.download, '#$id stop wins over failure: $message');
        _patch(id, status: DownloadStatus.paused, errorMsg: '');
        try {
          await _repo.updateStatus(id, DownloadStatus.paused, errorMsg: '');
        } on Object catch (e) {
          AppLogger.e(LogTag.download, '#$id persist pause failed', e);
        }
      } else {
        AppLogger.i(LogTag.download, '#$id stale failure dropped: $message');
      }
      return;
    }
    AppLogger.e(LogTag.download, '#$id failed: $message');
    // 先更新内存态：DB 写失败也要让 UI 离开「下载中」，避免永久卡住。
    _patch(id, status: DownloadStatus.failed, errorMsg: message);
    try {
      await _repo.updateStatus(id, DownloadStatus.failed, errorMsg: message);
    } on Object catch (e) {
      AppLogger.e(LogTag.download, '#$id persist failure state failed', e);
    }
  }

  void _patch(
    int id, {
    DownloadStatus? status,
    String? errorMsg,
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
    String? localPath,
  }) {
    state = [
      for (final d in state)
        if (d.id == id)
          Download(
            id: d.id,
            sourcePackage: d.sourcePackage,
            bangumiUrl: d.bangumiUrl,
            episodeUrl: d.episodeUrl,
            title: d.title,
            cover: d.cover,
            episodeTitle: d.episodeTitle,
            streamUrl: d.streamUrl,
            headersJson: d.headersJson,
            localPath: localPath ?? d.localPath,
            status: status?.name ?? d.status,
            totalBytes: totalBytes ?? d.totalBytes,
            receivedBytes: receivedBytes ?? d.receivedBytes,
            totalSegments: totalSegments ?? d.totalSegments,
            doneSegments: doneSegments ?? d.doneSegments,
            createdAt: d.createdAt,
            errorMsg: errorMsg ?? d.errorMsg,
          )
        else
          d,
    ];
    DownloadGateway.version.value++;
  }

  Future<void> _throttledProgress(
    int id, {
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
  }) {
    final now = DateTime.now();
    if (now.difference(_lastWrite).inMilliseconds < 300) {
      _patch(
        id,
        receivedBytes: receivedBytes,
        totalBytes: totalBytes,
        doneSegments: doneSegments,
        totalSegments: totalSegments,
      );
      return Future.value();
    }
    _lastWrite = now;
    return _repo.updateProgress(
      id: id,
      receivedBytes: receivedBytes,
      totalBytes: totalBytes,
      doneSegments: doneSegments,
      totalSegments: totalSegments,
    );
  }

  /// 入队：已存在则按状态续下/忽略；否则 callWatch 解析后入库并开下。
  Future<void> enqueue({
    required String sourcePackage,
    required String bangumiUrl,
    required String episodeUrl,
    required String title,
    String cover = '',
    String episodeTitle = '',
  }) async {
    final existing = await _repo.findByEpisode(sourcePackage, episodeUrl);
    if (existing != null) {
      if (DownloadStatus.parse(existing.status) == DownloadStatus.paused ||
          DownloadStatus.parse(existing.status) == DownloadStatus.failed) {
        return resume(existing.id);
      }
      return; // queued/downloading/done 直接去列表。
    }
    final entries = ref.read(pluginManagerProvider);
    final entry = entries
        .where((e) => e.info.package == sourcePackage)
        .firstOrNull;
    if (entry == null) throw const PluginException('plugin not installed');
    final stream = await ref
        .read(pluginManagerProvider.notifier)
        .callWatch(entry, episodeUrl);
    if (stream == null) {
      throw const SourceException('plugin returned no stream');
    }
    final row = await _repo.insert(
      sourcePackage: sourcePackage,
      bangumiUrl: bangumiUrl,
      episodeUrl: episodeUrl,
      title: title,
      cover: cover,
      episodeTitle: episodeTitle,
      streamUrl: stream.url,
      headersJson: jsonEncode(stream.headers),
    );
    state = [row, ...state];
    DownloadGateway.version.value++;
    // 首次入队请求通知权限（Android 13+；拒绝也只是没通知）。
    unawaited(NotificationService.requestPermissionIfNeeded());
    AppLogger.i(LogTag.download, '#${row.id} enqueued: ${row.streamUrl}');
    unawaited(_start(row));
  }

  /// 动作路由入口：播放器选集弹层带参跳入时由页面调用。
  Future<void> enqueueFromQuery(Map<String, String> query) async {
    await enqueue(
      sourcePackage: query[RouteQueryKeys.pkg] ?? '',
      bangumiUrl: query[RouteQueryKeys.bangumi] ?? '',
      episodeUrl: query[RouteQueryKeys.ep] ?? '',
      title: query[RouteQueryKeys.title] ?? '',
      cover: query[RouteQueryKeys.cover] ?? '',
      episodeTitle: query[RouteQueryKeys.eptitle] ?? '',
    );
  }

  Future<void> _start(Download row) async {
    // 同步占位：两次 resume 若都通过 `_tokens` 检查，会在串行闸等待期间
    // 并发启动同一任务，双写同一文件并各自发完成通知。
    if (_tokens.containsKey(row.id) || !_starting.add(row.id)) return;
    // 简单并发闸：同时只下 2 个，其余排队等待。
    try {
      while (_activeCount >= 2) {
        // 排队期间点了暂停：立即退出，不再占名额也不开下。
        if (_desired[row.id] == _Desired.stop) return;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final latest = await _byId(row.id);
        if (latest == null || !DownloadStatus.parse(latest.status).isActive) {
          return;
        }
      }
    } on Object catch (e) {
      // K-07：闸内 DB 读取异常若逸出，unawaited(_start) 会静默丢弃，
      // 任务永久停在 queued 且不占槽位。这里显式落 failed 给用户出口。
      AppLogger.e(LogTag.download, '#${row.id} queue gate failed', e);
      await _fail(row.id, 'queue wait failed: $e', epoch: _epoch[row.id] ?? 0);
      return;
    } finally {
      _starting.remove(row.id);
    }
    // 闸尾再确认一次：await 期间用户可能已点暂停（pause 只改期望态）。
    if (_desired[row.id] == _Desired.stop) return;
    _activeCount++;
    final token = CancelToken();
    _tokens[row.id] = token;
    // 代际必须在同步段内快照：此后 pause/resume/remove 自增，本循环的
    // 终态写入据此判断是否过期（R2-03）。
    final epoch = _epoch[row.id] ?? 0;
    // 状态更新失败也必须归还并发名额，否则队列永久卡在「排队中」。
    try {
      await _repo.updateStatus(row.id, DownloadStatus.downloading);
      _patch(row.id, status: DownloadStatus.downloading);
    } on Object catch (e) {
      _tokens.remove(row.id);
      _activeCount--;
      await _fail(row.id, 'status update failed: $e', epoch: epoch);
      return;
    }
    try {
      final dir = Directory(
        '${(await getApplicationDocumentsDirectory()).path}/downloads',
      )..createSync(recursive: true);
      final isHls = await _looksLikeHls(row.streamUrl, token);
      String ext;
      if (isHls) {
        ext = 'ts';
      } else {
        final p = Uri.parse(row.streamUrl).path;
        final dot = p.lastIndexOf('.');
        ext = dot >= 0 && dot < p.length - 1 ? p.substring(dot + 1) : 'mp4';
      }
      final file = File('${dir.path}/${row.id}.$ext');
      // 起下即落本地路径：下载中/暂停/失败的半成品也能在下载管理里试播。
      if (row.localPath != file.path) {
        await _repo.setLocalPath(row.id, file.path);
        _patch(row.id, localPath: file.path);
      }
      final headers =
          (jsonDecode(row.headersJson.isEmpty ? '{}' : row.headersJson) as Map)
              .cast<String, String>();
      AppLogger.i(
        LogTag.download,
        '#${row.id} start (${isHls ? 'hls' : 'file'})-> ${file.path}',
      );
      // HLS 返回收尾快照（是否在分段边界软停、实际完成分段数）；直连文件
      // 正常返回即完整，无需快照。
      final _HlsOutcome? outcome;
      if (isHls) {
        outcome = await _downloadHls(row, file, headers, token);
      } else {
        await _downloadFile(row, file, headers, token);
        outcome = null;
      }
      // 完成度只信循环自己的快照，绝不读可能被 resume 改写的共享标记。
      final complete =
          outcome == null ||
          (outcome.total > 0 && outcome.done >= outcome.total);
      final exists = state.any((d) => d.id == row.id);
      // 用户当前意图仍是「继续」且数据完整：即使收尾期间 epoch 变了也写 done
      // （完成的文件就是预期结果，不会产生半截离线文件）。
      if (complete && exists && _desired[row.id] != _Desired.stop) {
        await _repo.markDone(row.id, file.path);
        _patch(row.id, status: DownloadStatus.done, localPath: file.path);
        unawaited(
          NotificationService.showDownloadDone(
            row.id,
            row.episodeTitle.isEmpty
                ? row.title
                : '${row.title} · ${row.episodeTitle}',
            openParams: {
              RouteQueryKeys.ep: file.path,
              RouteQueryKeys.src: row.sourcePackage,
              RouteQueryKeys.title: row.title,
              RouteQueryKeys.bangumi: row.bangumiUrl,
              RouteQueryKeys.cover: row.cover,
            },
          ),
        );
        AppLogger.i(
          LogTag.download,
          '#${row.id} done: ${file.lengthSync()} bytes',
        );
        _desired.remove(row.id);
        _epoch.remove(row.id);
        return;
      }
      // 所有终态写入（paused/done/failed）先过代际闸：代际变了说明本循环
      // 启动后用户又 pause/resume/remove 过，这次判定已经过期，整笔丢弃。
      // 唯一例外是用户当前明确要停——此时写 paused 正是其意图（软暂停就是
      // 靠这个在分段边界落库），但绝不可能写 done/failed。
      if (!_mayWritePaused(row.id, epoch) || !exists) {
        AppLogger.i(LogTag.download, '#${row.id} stale terminal write dropped');
        return;
      }
      // 收尾：软暂停降级为 paused 不报错；分段不全（不应发生）也降级 paused
      // 并留下原因，绝不让半截 HLS 冒充完成。
      final message = complete
          ? null
          : (outcome.softStopped ? null : '分段不完整，已暂停');
      AppLogger.i(
        LogTag.download,
        '#${row.id} paused (${outcome == null ? 'file' : '${outcome.done}/${outcome.total} segments'})',
      );
      await _repo.updateStatus(
        row.id,
        DownloadStatus.paused,
        errorMsg: message ?? '',
      );
      _patch(row.id, status: DownloadStatus.paused, errorMsg: message ?? '');
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        // 硬暂停（取消请求）：代际未变或用户仍要停才落 paused。
        if (_mayWritePaused(row.id, epoch) &&
            state.any((d) => d.id == row.id)) {
          AppLogger.i(LogTag.download, '#${row.id} paused');
          await _repo.updateStatus(row.id, DownloadStatus.paused, errorMsg: '');
          _patch(row.id, status: DownloadStatus.paused, errorMsg: '');
        } else {
          AppLogger.i(LogTag.download, '#${row.id} stale cancel dropped');
        }
      } else {
        await _fail(row.id, 'network: ${e.message}', epoch: epoch);
      }
    } on Object catch (e) {
      await _fail(row.id, '$e', epoch: epoch);
    } finally {
      _tokens.remove(row.id);
      _activeCount--;
      final latest = state.where((d) => d.id == row.id).firstOrNull;
      if (latest == null) {
        // 任务已删除：清掉本任务的内存态，避免 map 无界增长。
        _desired.remove(row.id);
        _epoch.remove(row.id);
        _segmentFraction.remove(row.id);
      } else if (_desired[row.id] == _Desired.run &&
          DownloadStatus.parse(latest.status).isActive) {
        // 收尾窗口内点了继续：本次终态写入已被代际闸丢弃，但状态仍停留在
        // downloading（resume 写的）。这里无条件续跑一遍，避免半截任务
        // 永久挂在「下载中」；若新循环已占位，_starting/_tokens 会让它空转退出。
        AppLogger.i(LogTag.download, '#${row.id} repump after stale loop');
        unawaited(_start(latest));
      }
    }
  }

  /// 判断直链是否为 HLS：先看 URL 字面量，再 HEAD 看 content-type /
  /// 重定向后的最终 URL（有些源返回 /playlist?token= 或 302 到 m3u8）。
  /// HEAD 挂任务 token：点暂停后不必再等满 10s 超时。
  Future<bool> _looksLikeHls(String url, CancelToken token) async {
    if (url.contains('.m3u8')) return true;
    try {
      final res = await _dio.head<void>(
        url,
        options: Options(
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (status) => status != null && status < 500,
        ),
        cancelToken: token,
      );
      final contentType =
          res.headers.value(Headers.contentTypeHeader)?.toLowerCase() ?? '';
      if (contentType.contains('mpegurl')) return true;
      if (res.realUri.toString().contains('.m3u8')) return true;
    } on Object {
      // 用户暂停导致的可取消异常必须上抛：否则会被当成「不是 HLS」，
      // 用一个已取消的 token 去走文件下载并为 m3u8 算出错误扩展名。
      if (token.isCancelled) rethrow;
      // HEAD 不被支持/网络失败：退回 URL 判断，由下载失败兜底。
    }
    return false;
  }

  Future<void> _downloadFile(
    Download row,
    File file,
    Map<String, String> headers,
    CancelToken token,
  ) async {
    // Range 断点续传：按已有文件长度请求续段；服务器不支持（200≠206）
    // 则删文件整下一次。K-03：dio 的 receiveTimeout 管不住「发完头停发
    // body」的半死连接（onReceiveProgress 不再回调、future 永不完成）。
    // 这里加空闲看门狗：30s 没有新字节就取消**本次尝试**的 token（不能
    // 掐任务 token，那会被上层当成用户硬暂停），按失败重试。
    var start = file.existsSync() ? file.lengthSync() : 0;
    var retries = 0;
    var rangeFallbackUsed = false;
    while (true) {
      final reqHeaders = Map<String, String>.of(headers);
      if (start > 0) reqHeaders['range'] = 'bytes=$start-';
      final attemptToken = CancelToken();
      var finished = false;
      var lastActivity = DateTime.now();
      // 任务被硬暂停：连带取消本次尝试，让 dio 走 cancel 分支（→ paused）。
      unawaited(
        token.whenCancel.then((_) {
          if (!finished && !attemptToken.isCancelled) {
            attemptToken.cancel('task cancelled');
          }
        }),
      );
      final idleWatch = Timer.periodic(const Duration(seconds: 5), (_) {
        if (finished || attemptToken.isCancelled) return;
        if (DateTime.now().difference(lastActivity) >= _fileIdleTimeout) {
          AppLogger.w(LogTag.download, '#${row.id} file download idle timeout');
          attemptToken.cancel('idle timeout');
        }
      });
      try {
        final response = await _dio.download(
          row.streamUrl,
          file.path,
          fileAccessMode: start > 0
              ? FileAccessMode.append
              : FileAccessMode.write,
          options: Options(
            headers: reqHeaders,
            receiveTimeout: const Duration(minutes: 2),
          ),
          cancelToken: attemptToken,
          onReceiveProgress: (received, total) {
            lastActivity = DateTime.now();
            unawaited(
              _throttledProgress(
                row.id,
                receivedBytes: start + received,
                totalBytes: total > 0 ? start + total : null,
              ),
            );
          },
        );
        if (start > 0 && response.statusCode != 206) {
          // 服务器不支持 Range（回 200）：dio 已把整个 body 追加到半截
          // 文件后面——必须整下，否则拼出损坏文件。只允许一次无 Range
          // 重启；重启后仍出现说明文件被写脏，按失败退出。
          try {
            await file.delete();
          } on Object {
            // 文件已不存在可忽略。
          }
          start = 0;
          if (rangeFallbackUsed || retries >= _fileRetries) {
            throw const SourceException('服务器不支持断点续传，请重试');
          }
          rangeFallbackUsed = true;
          continue;
        }
        break;
      } on DioException catch (e) {
        // 用户硬暂停优先：交给上层按 paused 处理，不重试。
        if (token.isCancelled) rethrow;
        if (retries >= _fileRetries) {
          // 空闲看门狗取消的是本次尝试 token：转成 receiveTimeout 落到
          // failed，而不是被上层误当成用户暂停写成 paused。
          throw _timeoutAsFailure(e, token, _fileIdleTimeout);
        }
        final backoff = Duration(seconds: 1 << retries);
        retries++;
        AppLogger.w(
          LogTag.download,
          '#${row.id} file download retry $retries/$_fileRetries '
          'in ${backoff.inSeconds}s: ${e.message}',
        );
        await Future<void>.delayed(backoff);
        // 续段：从当前已落盘长度继续。
        start = file.existsSync() ? file.lengthSync() : 0;
        continue;
      } finally {
        finished = true;
        idleWatch.cancel();
      }
    }
    final length = file.lengthSync();
    if (length == 0) {
      throw const SourceException('下载内容为空');
    }
    // 200 HTML 错误页 / 未被识别出的 m3u8 清单不能当媒体文件标「已完成」。
    final headLength = length < 512 ? length : 512;
    final raf = file.openSync();
    final headBytes = raf.readSync(headLength);
    raf.closeSync();
    final head = String.fromCharCodes(headBytes).trimLeft().toLowerCase();
    if (head.startsWith('<') || head.startsWith('#extm3u')) {
      await file.delete();
      throw const SourceException('下载内容不是媒体文件（可能是错误页或播放清单）');
    }
    await _repo.updateProgress(id: row.id, receivedBytes: length);
    _patch(row.id, receivedBytes: length);
  }

  /// HLS：拉播放列表（master 取首个变体）→ 顺序下载分段（AES-128 解密）拼接。
  ///
  /// 清单按行有序解析：#EXT-X-KEY 推进当前密钥状态（METHOD=NONE 解除），
  /// 分段仅在其声明的密钥区间内解密；IV 缺省用分段序号（HLS 规范）。
  ///
  /// 返回收尾快照：软停只在本分段完整落盘后置位，与用户 resume 修改的
  /// 期望态物理分离，旧循环读完即用，不存在共享标记被中途改写的问题。
  Future<_HlsOutcome> _downloadHls(
    Download row,
    File file,
    Map<String, String> headers,
    CancelToken token,
  ) async {
    var playlistUrl = row.streamUrl;
    var playlist = (await _dio.get<String>(
      playlistUrl,
      options: Options(
        headers: headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 30),
      ),
      cancelToken: token,
    )).data!;
    if (!playlist.contains('#EXTM3U')) {
      throw StateError('playlist fetch returned non-m3u8 content');
    }
    if (playlist.contains('#EXT-X-STREAM-INF')) {
      final variant = RegExp(
        r'^(?!#).+$',
        multiLine: true,
      ).firstMatch(playlist)?.group(0);
      if (variant == null) throw StateError('empty master playlist');
      playlistUrl = Uri.parse(playlistUrl).resolve(variant).toString();
      playlist = (await _dio.get<String>(
        playlistUrl,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 30),
        ),
        cancelToken: token,
      )).data!;
    }
    final base = Uri.parse(playlistUrl);
    // 清单解析走纯函数引擎（hls_engine.dart，表驱动单测覆盖）。
    final plan = parseMediaPlaylist(playlist, base);
    final segments = plan.segments;
    AppLogger.d(LogTag.download, '#${row.id} hls: ${segments.length} segments');
    // 断点续传：文件在则跳过已下分段追加，文件丢则整下。
    var skip = row.doneSegments;
    if (!file.existsSync()) skip = 0;
    await _repo.updateProgress(
      id: row.id,
      totalSegments: segments.length,
      totalBytes: 0,
    );
    _patch(row.id, totalSegments: segments.length);

    final keyCache = <String, Uint8List>{};
    Future<Uint8List> keyOf(String uri) async {
      final cached = keyCache[uri];
      if (cached != null) return cached;
      final key = (await _dio.get<List<int>>(
        uri,
        options: Options(
          headers: headers,
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 30),
        ),
        cancelToken: token,
      )).data!;
      if (key.length != 16) {
        throw StateError('bad AES key length ${key.length}');
      }
      final fixed = Uint8List.fromList(key);
      keyCache[uri] = fixed;
      return fixed;
    }

    // fMP4：EXT-X-MAP init 段必须前置。
    final mapInit = plan.mapInitUri;

    final sink = file.openWrite(mode: FileMode.writeOnlyAppend);
    var received = skip > 0 ? file.lengthSync() : 0;
    var done = skip;
    // 软停只在本分段完整落盘后置 true，且是循环局部变量：用户 resume
    // 无论如何都改不到它，旧循环只能按自己看到的真实完成度收尾。
    var softStopped = false;
    try {
      if (mapInit != null && skip == 0) {
        final initBytes = (await _dio.get<List<int>>(
          base.resolve(mapInit).toString(),
          options: Options(
            headers: headers,
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(minutes: 2),
          ),
          cancelToken: token,
        )).data!;
        sink.add(initBytes);
        received += initBytes.length;
      }
      for (var i = skip; i < segments.length; i++) {
        var bytes = await _fetchSegmentWithRetry(
          segments[i].url,
          headers,
          token,
          row.id,
        );
        if (bytes.isEmpty) throw StateError('empty segment #${i + 1}');
        if (segments[i].keyUri != null) {
          final key = await keyOf(segments[i].keyUri!);
          // IV 缺省 = 分段序号 16 字节大端（HLS 规范）。
          final iv = segments[i].iv ?? seqIv(i);
          bytes = Uint8List.fromList(decryptAes128(bytes, key, iv));
        } else if (i == 0 && !looksLikeMediaSegment(bytes)) {
          final head = bytes[0];
          final hex = bytes
              .take(32)
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join(' ');
          throw StateError(
            'segment #1 not ts/mp4 (head 0x${head.toRadixString(16)}): '
            'hex[$hex] url[${segments[i].url}]',
          );
        }
        sink.add(bytes);
        received += bytes.length;
        done = i + 1;
        await _throttledProgress(
          row.id,
          doneSegments: done,
          receivedBytes: received,
        );
        // 软暂停：本段已完整落盘，停在这里不再发下一个分段请求。
        if (_desired[row.id] == _Desired.stop) {
          softStopped = true;
          break;
        }
      }
      await sink.flush();
    } finally {
      // finally 里的收尾失败不能覆盖原始异常（如用户暂停的 cancel）：
      // 否则暂停会被显示成「失败」，真实错因丢失。
      try {
        await sink.close();
      } on Object catch (e) {
        AppLogger.w(LogTag.download, '#${row.id} sink close failed', e);
      }
      try {
        // 暂停/失败也要落精确分段数（不走节流）：续传按 doneSegments 跳段，
        // 节流滞后会重复追加已写分段，拼出的 ts 时间戳回跳、时长只剩断点前。
        await _repo.updateProgress(
          id: row.id,
          doneSegments: done,
          receivedBytes: received,
        );
      } on Object catch (e) {
        AppLogger.w(LogTag.download, '#${row.id} persist progress failed', e);
      }
      _patch(row.id, doneSegments: done, receivedBytes: received);
    }
    return (softStopped: softStopped, done: done, total: segments.length);
  }

  /// 超时/断流导致的取消与用户硬暂停的取消共用 DioExceptionType.cancel，
  /// 上层按 cancel 会写成 paused。重试用尽后必须把「非用户」的 cancel
  /// 转成 receiveTimeout，让任务正确落到 failed。
  Object _timeoutAsFailure(Object e, CancelToken taskToken, Duration timeout) {
    if (e is DioException &&
        e.type == DioExceptionType.cancel &&
        !taskToken.isCancelled) {
      return DioException.receiveTimeout(
        timeout: timeout,
        requestOptions: e.requestOptions,
        error: e,
      );
    }
    return e;
  }

  /// 单段下载 + 重试（K-03）：CDN 半死连接下单个分段失败不应让整条
  /// HLS 任务立刻失败——按 1s/2s 指数退避重试 2 次，仍失败才上抛，
  /// 由 [_start] 统一落 failed 并归还并发位。用户暂停（取消任务 token）
  /// 一律不重试，直接上抛走 paused 分支。
  ///
  /// 每次尝试用独立的 [CancelToken]，并把它挂到任务 token 上：块间空闲
  /// 超时需要取消本次请求（否则响应体/连接泄漏），但又不能取消任务 token
  /// ——那会被上层当成用户硬暂停。重试判定只看任务 token。
  Future<Uint8List> _fetchSegmentWithRetry(
    String url,
    Map<String, String> headers,
    CancelToken token,
    int rowId,
  ) async {
    var attempts = 0;
    while (true) {
      final attemptToken = CancelToken();
      unawaited(
        token.whenCancel.then((_) {
          if (!attemptToken.isCancelled) {
            attemptToken.cancel('task cancelled');
          }
        }),
      );
      try {
        return await _fetchSegment(url, headers, attemptToken, rowId);
      } on Object catch (e) {
        // 先取消本次尝试：块间空闲超时只是抛了 TimeoutException，底层
        // 响应流仍开着——不取消 token 会留下半死连接。
        if (!attemptToken.isCancelled) attemptToken.cancel('segment aborted');
        if (token.isCancelled) rethrow;
        if (attempts >= _segmentRetries) {
          throw _timeoutAsFailure(e, token, _segmentIdleTimeout);
        }
        final backoff = Duration(seconds: 1 << attempts);
        attempts++;
        AppLogger.w(
          LogTag.download,
          '#$rowId segment retry $attempts/$_segmentRetries '
          'in ${backoff.inSeconds}s: $e',
        );
        await Future<void>.delayed(backoff);
        if (token.isCancelled) rethrow;
      }
    }
  }

  /// 流式取单个分段：整段收齐才返回（内存缓冲），期间按 content-length
  /// 回报进度供暂停判断。取消/中断时缓冲丢弃——分段要么完整落盘，
  /// 要么整段作废重下，不会把半段写进拼接文件。
  ///
  /// K-03：`body.stream` 用 [Stream.timeout] 做**块间空闲**超时——对端发
  /// 完响应头后不再发数据时 `await for` 永不返回。超时抛
  /// TimeoutException，由 [_fetchSegmentWithRetry] 取消本次请求并重试。
  Future<Uint8List> _fetchSegment(
    String url,
    Map<String, String> headers,
    CancelToken token,
    int rowId,
  ) async {
    final response = await _dio.get<ResponseBody>(
      url,
      options: Options(
        headers: headers,
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(minutes: 2),
      ),
      cancelToken: token,
    );
    final body = response.data!;
    final total = body.contentLength > 0
        ? body.contentLength
        : int.tryParse(
                response.headers.value(Headers.contentLengthHeader) ?? '',
              ) ??
              0;
    final builder = BytesBuilder(copy: false);
    var received = 0;
    _segmentFraction[rowId] = 0;
    try {
      await for (final chunk in body.stream.timeout(_segmentIdleTimeout)) {
        builder.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _segmentFraction[rowId] = (received / total).clamp(0.0, 1.0);
        }
      }
    } finally {
      _segmentFraction.remove(rowId);
    }
    return builder.takeBytes();
  }

  Future<Download?> _byId(int id) async {
    final all = await _repo.list();
    for (final d in all) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// 暂停：HLS 当前分段已过半 → 软暂停（只登记 stop，不掐请求，等本段
  /// 写完由下载循环自己停）；不足一半或非 HLS → 立即取消（dio 抛 cancel
  /// 走 paused）。并发闸排队中/热重启残留的任务没有 token，直接落 paused。
  /// 无论走哪条分支，都先自增代际：旧循环随后的终态写入一律作废。
  void pause(int id) {
    _epoch[id] = (_epoch[id] ?? 0) + 1;
    _desired[id] = _Desired.stop;
    final token = _tokens[id];
    if (token != null) {
      if (shouldSoftPauseSegment(_segmentFraction[id])) return;
      token.cancel();
      return;
    }
    unawaited(_repo.updateStatus(id, DownloadStatus.paused, errorMsg: ''));
    _patch(id, status: DownloadStatus.paused, errorMsg: '');
  }

  Future<void> resume(int id) async {
    // 必须先改期望态与代际，再做任何 await：否则旧循环可能趁 _byId 的
    // 窗口写终态，而下面的 row 又是在那之前读出的旧进度，续传会重复追加
    // 已写分段（ts 时间戳回跳、时长只剩断点前）。
    _epoch[id] = (_epoch[id] ?? 0) + 1;
    _desired[id] = _Desired.run;
    final row = await _byId(id);
    if (row == null ||
        DownloadStatus.parse(row.status) == DownloadStatus.done) {
      return;
    }
    if (_tokens.containsKey(id)) {
      // 循环仍在跑：软暂停的 break 会因期望态变回 run 而不发生；已在收尾
      // 的循环则由 finally 自行重启。这里不重开，避免双开下载循环。
      await _repo.updateStatus(id, DownloadStatus.downloading, errorMsg: '');
      _patch(id, status: DownloadStatus.downloading, errorMsg: '');
      return;
    }
    // 断点续传：保留进度，_download* 按文件长度/已下分段续下。
    await _repo.updateStatus(id, DownloadStatus.queued, errorMsg: '');
    _patch(id, status: DownloadStatus.queued, errorMsg: '');
    unawaited(_start(row));
  }

  Future<void> retry(int id) => resume(id);

  Future<void> remove(int id) async {
    // 先让正在收尾的旧循环失效，再删文件/记录；它的终态写入会被代际拦下。
    _epoch[id] = (_epoch[id] ?? 0) + 1;
    _desired[id] = _Desired.stop;
    _tokens[id]?.cancel();
    final row = state.where((d) => d.id == id).firstOrNull;
    // 先落 DB/UI，再删文件（顺序不可倒置：删文件失败也不影响记录移除）。
    await _repo.remove(id);
    state = state.where((d) => d.id != id).toList();
    DownloadGateway.version.value++;
    // 没有存活循环时才回收内存态；有循环则由其 finally 在 !exists 时清理，
    // 提前删 _epoch 会让旧循环误判代际未变。
    if (!_tokens.containsKey(id) && !_starting.contains(id)) {
      _desired.remove(id);
      _epoch.remove(id);
      _segmentFraction.remove(id);
    }
    // K-19：整部视频可达 GB 级，deleteSync 会阻塞主 isolate。记录已移除，
    // 文件异步删；失败只留痕（用户看不到孤儿文件，但记录确实已删）。
    if (row != null && row.localPath.isNotEmpty) {
      try {
        await File(row.localPath).delete();
      } on Object catch (e) {
        // 文件已不存在可忽略；其余失败留痕。
        AppLogger.w(
          LogTag.download,
          '#$id delete file failed: ${row.localPath}',
          e,
        );
      }
    }
  }

  Future<void> pauseAll() async {
    // 覆盖三种「活跃」：有 token 的正在跑、在串行闸排队的、热重启后残留的
    // downloading/queued 行。排队中的任务没有 token，也必须登记 stop，
    // 否则闸内会继续开下（R2-03 的 pause 只改期望态）。
    final ids = <int>{
      ..._tokens.keys,
      ..._starting,
      for (final d in state)
        if (DownloadStatus.parse(d.status).isActive) d.id,
    };
    for (final id in ids) {
      pause(id);
    }
  }

  Future<void> startAll() async {
    for (final d in state.where(
      (d) =>
          DownloadStatus.parse(d.status) == DownloadStatus.paused ||
          DownloadStatus.parse(d.status) == DownloadStatus.failed,
    )) {
      await resume(d.id);
    }
  }

  Future<void> refresh() async {
    state = await _repo.list();
    DownloadGateway.version.value++;
  }
}

final downloadManagerProvider =
    NotifierProvider<DownloadManager, List<Download>>(DownloadManager.new);
