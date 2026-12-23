import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/exceptions/app_exception.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/downloads/providers/hls_engine.dart';
import 'package:grain_video/features/downloads/providers/hls_outcome.dart';

/// 下载网络传输层：直链文件下载（Range 续传 + 空闲看门狗）与 HLS 分段下载
/// （播放列表解析、AES-128 解密、fMP4 init 前置、断点跳过）。
///
/// 只做传输与落盘，队列调度/暂停/状态落库由 [DownloadManager] 经回调驱动。
class DownloadFetcher {
  DownloadFetcher({
    required Future<void> Function(
      int id, {
      int? receivedBytes,
      int? totalBytes,
      int? doneSegments,
      int? totalSegments,
    })
    persist,
    required Future<void> Function(
      int id, {
      int? receivedBytes,
      int? totalBytes,
      int? doneSegments,
      int? totalSegments,
    })
    throttled,
    required void Function(
      int id, {
      int? receivedBytes,
      int? totalBytes,
      int? doneSegments,
      int? totalSegments,
    })
    patch,
    required bool Function(int id) stopRequested,
    required Map<int, double> segmentFractions,
  }) : _persist = persist,
       _throttled = throttled,
       _patch = patch,
       _stopRequested = stopRequested,
       _segmentFractions = segmentFractions;

  final Future<void> Function(
    int id, {
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
  })
  _persist;
  final Future<void> Function(
    int id, {
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
  })
  _throttled;
  final void Function(
    int id, {
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
  })
  _patch;
  final bool Function(int id) _stopRequested;
  final Map<int, double> _segmentFractions;

  // 连接阶段也要有超时：仅设 receiveTimeout 时，被丢包/黑洞的连接会
  // 卡在 0% 数分钟（走系统默认超时）。
  final _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));

  /// K-03：正文流的块间空闲超时。dio 的 receiveTimeout 只覆盖响应头，
  /// 对端发完头后断流/慢滴时该段 awaited 会永不返回，并发位不归还。
  static const _segmentIdleTimeout = Duration(seconds: 20);

  /// 单段网络失败重试次数（总尝试 = 1 + 2，指数退避 1s/2s）。
  static const _segmentRetries = 2;

  /// 直连文件下载的空闲看门狗与重试次数（同 K-03）。
  static const _fileIdleTimeout = Duration(seconds: 30);
  static const _fileRetries = 2;

  /// 判断直链是否为 HLS：先看 URL 字面量，再 HEAD 看 content-type /
  /// 重定向后的最终 URL（有些源返回 /playlist?token= 或 302 到 m3u8）。
  /// HEAD 挂任务 token：点暂停后不必再等满 10s 超时。
  Future<bool> looksLikeHls(String url, CancelToken token) async {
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

  Future<void> downloadFile(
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
              _throttled(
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
    await _persist(row.id, receivedBytes: length);
    _patch(row.id, receivedBytes: length);
  }

  /// HLS：拉播放列表（master 取首个变体）→ 顺序下载分段（AES-128 解密）拼接。
  ///
  /// 清单按行有序解析：#EXT-X-KEY 推进当前密钥状态（METHOD=NONE 解除），
  /// 分段仅在其声明的密钥区间内解密；IV 缺省用分段序号（HLS 规范）。
  ///
  /// 返回收尾快照：软停只在本分段完整落盘后置位，与用户 resume 修改的
  /// 期望态物理分离，旧循环读完即用，不存在共享标记被中途改写的问题。
  Future<HlsOutcome> downloadHls(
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
    await _persist(row.id, totalSegments: segments.length, totalBytes: 0);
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
        await _throttled(row.id, doneSegments: done, receivedBytes: received);
        // 软暂停：本段已完整落盘，停在这里不再发下一个分段请求。
        if (_stopRequested(row.id)) {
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
        await _persist(row.id, doneSegments: done, receivedBytes: received);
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
  static Object _timeoutAsFailure(
    Object e,
    CancelToken taskToken,
    Duration timeout,
  ) {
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
    _segmentFractions[rowId] = 0;
    try {
      await for (final chunk in body.stream.timeout(_segmentIdleTimeout)) {
        builder.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _segmentFractions[rowId] = (received / total).clamp(0.0, 1.0);
        }
      }
    } finally {
      _segmentFractions.remove(rowId);
    }
    return builder.takeBytes();
  }
}
