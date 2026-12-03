import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/exceptions/app_exception.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/app_logger.dart';
import '../../../data/db/database.dart';
import '../../../core/services/download_gateway.dart';
import '../../../data/db/repositories.dart';
import '../../../extension/plugin_manager.dart';
import 'hls_engine.dart';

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

class DownloadManager extends Notifier<List<Download>> {
  // 连接阶段也要有超时：仅设 receiveTimeout 时，被丢包/黑洞的连接会
  // 卡在 0% 数分钟（走系统默认超时）。
  final _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
  final _tokens = <int, CancelToken>{};

  /// 正在尝试启动的任务：在进入串行闸之前同步占位，防止两次 resume
  /// 都通过 `_tokens` 检查后并发启动同一个任务（双写同一文件）。
  final _starting = <int>{};

  /// 软暂停集合：当前 HLS 分段已过半时暂停不掐请求，等本段完整落盘
  /// 再停（用户拍板 2026-12-01：过半续完这一段，不足一半直接丢弃）。
  final _softPause = <int>{};

  /// 当前分段下载进度（0~1）；总长未知时为 0。
  final _segmentFraction = <int, double>{};

  var _activeCount = 0;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  static const _activeStates = {'queued', 'downloading'};

  DownloadsRepository get _repo => ref.read(downloadsRepositoryProvider);

  @override
  List<Download> build() {
    // 注册跨 feature 入队网关（播放器选集弹层经此触发，见 DownloadGateway）。
    DownloadGateway.enqueue = enqueueFromQuery;
    DownloadGateway.isEnqueued = (package, episodeUrl) => state.any(
      (d) =>
          d.sourcePackage == package &&
          d.episodeUrl == episodeUrl &&
          d.status != 'failed',
    );
    // 「我的」入口卡数量：读当前记录数（配合 version 触发重建）。
    DownloadGateway.count = () => state.length;
    Future<void>.microtask(_restoreInterruptedTasks);
    return const [];
  }

  /// 进程重启恢复：queued/downloading 都是内存运行态，进程结束后并不存在
  /// 真实下载循环。恢复为 paused，保留字节/分段/路径，由用户点继续续传；
  /// 不自动启动，避免 App 刚启动就消耗流量。
  Future<void> _restoreInterruptedTasks() async {
    try {
      final rows = await _repo.list();
      state = rows;
      final interrupted = rows.where((d) => _activeStates.contains(d.status));
      var recovered = 0;
      for (final row in interrupted) {
        await _repo.updateStatus(row.id, 'paused');
        _patch(row.id, status: 'paused');
        recovered++;
      }
      if (recovered > 0) {
        AppLogger.i('download', 'recovered $recovered interrupted task(s)');
      }
    } on Object catch (e) {
      // 启动恢复失败不能让「下载」页永远空白：留痕并继续发布版本号。
      AppLogger.e('download', 'restore interrupted tasks failed', e);
    }
    DownloadGateway.version.value++; // 首载/恢复完成：入口卡等监听方重建
  }

  Future<void> _fail(int id, String message) async {
    AppLogger.e('download', '#$id failed: $message');
    // 先更新内存态：DB 写失败也要让 UI 离开「下载中」，避免永久卡住。
    _patch(id, status: 'failed', errorMsg: message);
    try {
      await _repo.updateStatus(id, 'failed', errorMsg: message);
    } on Object catch (e) {
      AppLogger.e('download', '#$id persist failure state failed', e);
    }
  }

  void _patch(
    int id, {
    String? status,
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
            status: status ?? d.status,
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
      if (existing.status == 'paused' || existing.status == 'failed') {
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
    AppLogger.i('download', '#${row.id} enqueued: ${row.streamUrl}');
    unawaited(_start(row));
  }

  /// 动作路由入口：播放器选集弹层带参跳入时由页面调用。
  Future<void> enqueueFromQuery(Map<String, String> query) async {
    await enqueue(
      sourcePackage: query['pkg'] ?? '',
      bangumiUrl: query['bangumi'] ?? '',
      episodeUrl: query['ep'] ?? '',
      title: query['title'] ?? '',
      cover: query['cover'] ?? '',
      episodeTitle: query['eptitle'] ?? '',
    );
  }

  Future<void> _start(Download row) async {
    // 同步占位：两次 resume 若都通过 `_tokens` 检查，会在串行闸等待期间
    // 并发启动同一任务，双写同一文件并各自发完成通知。
    if (_tokens.containsKey(row.id) || !_starting.add(row.id)) return;
    // 简单并发闸：同时只下 2 个，其余排队等待。
    try {
      while (_activeCount >= 2) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final latest = await _byId(row.id);
        if (latest == null || !_activeStates.contains(latest.status)) return;
      }
    } finally {
      _starting.remove(row.id);
    }
    _activeCount++;
    final token = CancelToken();
    _tokens[row.id] = token;
    // 状态更新失败也必须归还并发名额，否则队列永久卡在「排队中」。
    try {
      await _repo.updateStatus(row.id, 'downloading');
      _patch(row.id, status: 'downloading');
    } on Object catch (e) {
      _tokens.remove(row.id);
      _activeCount--;
      await _fail(row.id, 'status update failed: $e');
      return;
    }
    try {
      final dir = Directory(
        '${(await getApplicationDocumentsDirectory()).path}/downloads',
      )..createSync(recursive: true);
      final isHls = await _looksLikeHls(row.streamUrl);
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
        'download',
        '#${row.id} start (${isHls ? 'hls' : 'file'})-> ${file.path}',
      );
      if (isHls) {
        await _downloadHls(row, file, headers, token);
      } else {
        await _downloadFile(row, file, headers, token);
      }
      // 软暂停：分段循环已完整写完当前段并主动停下，按暂停收尾。
      final softPaused = _softPause.remove(row.id);
      if (softPaused) {
        AppLogger.i('download', '#${row.id} paused after segment');
        await _repo.updateStatus(row.id, 'paused');
        _patch(row.id, status: 'paused');
        return;
      }
      if (!token.isCancelled) {
        await _repo.markDone(row.id, file.path);
        _patch(row.id, status: 'done', localPath: file.path);
        unawaited(
          NotificationService.showDownloadDone(
            row.id,
            row.episodeTitle.isEmpty
                ? row.title
                : '${row.title} · ${row.episodeTitle}',
            openParams: {
              'ep': file.path,
              'src': row.sourcePackage,
              'title': row.title,
              'bangumi': row.bangumiUrl,
              'cover': row.cover,
            },
          ),
        );
        AppLogger.i('download', '#${row.id} done: ${file.lengthSync()} bytes');
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        AppLogger.i('download', '#${row.id} paused');
        await _repo.updateStatus(row.id, 'paused');
        _patch(row.id, status: 'paused');
      } else {
        await _fail(row.id, 'network: ${e.message}');
      }
    } on Object catch (e) {
      await _fail(row.id, '$e');
    } finally {
      _tokens.remove(row.id);
      _activeCount--;
    }
  }

  /// 判断直链是否为 HLS：先看 URL 字面量，再 HEAD 看 content-type /
  /// 重定向后的最终 URL（有些源返回 /playlist?token= 或 302 到 m3u8）。
  Future<bool> _looksLikeHls(String url) async {
    if (url.contains('.m3u8')) return true;
    try {
      final res = await _dio.head<void>(
        url,
        options: Options(
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final contentType =
          res.headers.value(Headers.contentTypeHeader)?.toLowerCase() ?? '';
      if (contentType.contains('mpegurl')) return true;
      if (res.realUri.toString().contains('.m3u8')) return true;
    } on Object {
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
    // 则删文件整下重试一次。
    var start = file.existsSync() ? file.lengthSync() : 0;
    for (var attempt = 0; attempt < 2; attempt++) {
      final reqHeaders = Map<String, String>.of(headers);
      if (start > 0) reqHeaders['range'] = 'bytes=$start-';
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
        cancelToken: token,
        onReceiveProgress: (received, total) => unawaited(
          _throttledProgress(
            row.id,
            receivedBytes: start + received,
            totalBytes: total > 0 ? start + total : null,
          ),
        ),
      );
      if (start > 0 && response.statusCode != 206) {
        file.deleteSync();
        start = 0;
        continue;
      }
      break;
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
      file.deleteSync();
      throw const SourceException('下载内容不是媒体文件（可能是错误页或播放清单）');
    }
    await _repo.updateProgress(id: row.id, receivedBytes: length);
    _patch(row.id, receivedBytes: length);
  }

  /// HLS：拉播放列表（master 取首个变体）→ 顺序下载分段（AES-128 解密）拼接。
  ///
  /// 清单按行有序解析：#EXT-X-KEY 推进当前密钥状态（METHOD=NONE 解除），
  /// 分段仅在其声明的密钥区间内解密；IV 缺省用分段序号（HLS 规范）。
  Future<void> _downloadHls(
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
    AppLogger.d('download', '#${row.id} hls: ${segments.length} segments');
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
        var bytes = await _fetchSegment(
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
        if (_softPause.contains(row.id)) break;
      }
      // 全部分段已完成时，忽略过程中产生的软暂停标记（应正常完成）。
      if (done >= segments.length) _softPause.remove(row.id);
      await sink.flush();
    } finally {
      // finally 里的收尾失败不能覆盖原始异常（如用户暂停的 cancel）：
      // 否则暂停会被显示成「失败」，真实错因丢失。
      try {
        await sink.close();
      } on Object catch (e) {
        AppLogger.w('download', '#${row.id} sink close failed', e);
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
        AppLogger.w('download', '#${row.id} persist progress failed', e);
      }
      _patch(row.id, doneSegments: done, receivedBytes: received);
    }
  }

  /// 流式取单个分段：整段收齐才返回（内存缓冲），期间按 content-length
  /// 回报进度供暂停判断。取消/中断时缓冲丢弃——分段要么完整落盘，
  /// 要么整段作废重下，不会把半段写进拼接文件。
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
      await for (final chunk in body.stream) {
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

  /// 暂停：HLS 当前分段已过半 → 软暂停（不掐请求，等本段写完再停）；
  /// 不足一半或非 HLS → 立即取消（dio 抛 cancel 走 paused）。
  /// 并发闸排队中/热重启残留的任务没有 token，直接落 paused——
  /// 闸内轮询发现状态非活跃会自行退出，不会开下（真机抓包：点暂停无效）。
  void pause(int id) {
    final token = _tokens[id];
    if (token != null) {
      if (shouldSoftPauseSegment(_segmentFraction[id])) {
        _softPause.add(id);
        return;
      }
      token.cancel();
      return;
    }
    unawaited(_repo.updateStatus(id, 'paused'));
    _patch(id, status: 'paused');
  }

  Future<void> resume(int id) async {
    final row = await _byId(id);
    if (row == null || row.status == 'done') return;
    if (_tokens.containsKey(id)) {
      // 软暂停收尾中直接续跑：撤销标记即可，避免双开下载循环。
      _softPause.remove(id);
      await _repo.updateStatus(id, 'downloading');
      _patch(id, status: 'downloading');
      return;
    }
    // 断点续传：保留进度，_download* 按文件长度/已下分段续下。
    await _repo.updateStatus(id, 'queued', errorMsg: '');
    _patch(id, status: 'queued', errorMsg: '');
    unawaited(_start(row));
  }

  Future<void> retry(int id) => resume(id);

  Future<void> remove(int id) async {
    _tokens[id]?.cancel();
    _softPause.remove(id);
    final row = state.where((d) => d.id == id).firstOrNull;
    if (row != null && row.localPath.isNotEmpty) {
      try {
        File(row.localPath).deleteSync();
      } on Object {
        // 文件已不存在可忽略。
      }
    }
    await _repo.remove(id);
    state = state.where((d) => d.id != id).toList();
    DownloadGateway.version.value++;
  }

  Future<void> pauseAll() async {
    for (final id in _tokens.keys.toList()) {
      pause(id);
    }
    for (final d in state.where((d) => _activeStates.contains(d.status))) {
      if (_softPause.contains(d.id)) continue; // 软暂停由下载循环收尾
      await _repo.updateStatus(d.id, 'paused');
      _patch(d.id, status: 'paused');
    }
  }

  Future<void> startAll() async {
    for (final d in state.where(
      (d) => d.status == 'paused' || d.status == 'failed',
    )) {
      await resume(d.id);
    }
  }

  Future<void> refresh() async {
    state = await _repo.list();
  }
}

final downloadManagerProvider =
    NotifierProvider<DownloadManager, List<Download>>(DownloadManager.new);
