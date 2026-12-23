import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/constants/download_status.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/downloads_repository.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';

/// DownloadManager 运行时回归（测试缺口 2）：并发闸 ≤2、同任务双 resume 只开
/// 一个循环、pause/resume 竞态（代际闸）、进度节流语义、HLS doneSegments 与
/// 落盘顺序（soft pause 断点续传）。
///
/// 传输层走真实 loopback HttpServer（DownloadFetcher 内部自建 Dio，无注入点）。
const _docsChannel = MethodChannel('plugins.flutter.io/path_provider');

/// 一个片段文件：ts 头 0x47 + 指定长度填充。
List<int> _tsBytes(int size, int seed) =>
    List<int>.generate(size, (i) => i == 0 ? 0x47 : (seed + i) & 0xff);

String _playlist(int count) {
  final b = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:3')
    ..writeln('#EXT-X-TARGETDURATION:5');
  for (var i = 0; i < count; i++) {
    b
      ..writeln('#EXTINF:5,')
      ..writeln('seg$i.ts');
  }
  b.writeln('#EXT-X-ENDLIST');
  return b.toString();
}

class _Server {
  _Server(this._server, this.base);
  final HttpServer _server;
  final String base;

  /// 实际下载请求计数（GET）：排除 looksLikeHls 的 HEAD 探活。
  final hits = <String, int>{};

  Future<void> close() => _server.close(force: true);

  /// 慢速响应：每 30ms 发一块，直到发完或对端断开。
  static void slowBody(
    HttpResponse res,
    List<int> bytes, {
    int chunk = 4096,
    Duration gap = const Duration(milliseconds: 30),
  }) {
    var offset = 0;
    Timer? timer;
    timer = Timer.periodic(gap, (_) {
      if (offset >= bytes.length) {
        timer?.cancel();
        res.close().ignore();
        return;
      }
      final end = (offset + chunk).clamp(0, bytes.length);
      try {
        res.add(bytes.sublist(offset, end));
        offset = end;
      } on Object {
        timer?.cancel();
      }
    });
    res.done.catchError((Object _) {
      timer?.cancel();
      return null;
    });
  }
}

Future<_Server> _serve(
  Future<void> Function(HttpRequest req, _Server server) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final s = _Server(server, 'http://127.0.0.1:${server.port}');
  server.listen((req) async {
    final path = req.uri.path;
    if (req.method != 'HEAD') {
      s.hits[path] = (s.hits[path] ?? 0) + 1;
    }
    try {
      await handler(req, s);
    } on Object {
      // 客户端取消/断开：忽略。
    }
  });
  return s;
}

class _Harness {
  _Harness(this.container, this.db, this.dir);
  final ProviderContainer container;
  final AppDatabase db;
  final Directory dir;

  DownloadManager get manager =>
      container.read(downloadManagerProvider.notifier);
  List<Download> get rows => container.read(downloadManagerProvider);
  DownloadsRepository get repo => DownloadsRepository(db);

  Future<Download> row(int id) async {
    final all = await repo.list();
    return all.firstWhere((d) => d.id == id);
  }
}

Future<_Harness> _harness() async {
  final dir = await Directory.systemTemp.createTemp('grain_dl_mgr_');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_docsChannel, (call) async => dir.path);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  final h = _Harness(container, db, dir);
  // 触发 build（恢复任务走 microtask）。
  container.read(downloadManagerProvider.notifier);
  await _until(() => true);
  addTearDown(() async {
    container.dispose();
    await db.close();
    messenger.setMockMethodCallHandler(_docsChannel, null);
    // 释放文件占用后再删临时目录（Windows 删除占用文件会抛错）。
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await dir.delete(recursive: true);
    } on Object {
      // 清理失败不影响断言。
    }
  });
  return h;
}

Future<void> _until(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 15),
  Duration step = const Duration(milliseconds: 20),
}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) {
      throw TimeoutException('condition not met in $timeout');
    }
    await Future<void>.delayed(step);
  }
}

DownloadStatus _statusOf(_Harness h, int id) =>
    DownloadStatus.parse(h.rows.firstWhere((d) => d.id == id).status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // TestWidgetsFlutterBinding 默认把 HttpClient 全拦成 400；这里改回真实
  // 客户端以访问 loopback HttpServer。测试结束恢复原值。
  final savedOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = savedOverrides);

  test('并发闸：同时只下 2 个，其余排队；前两个完成后排队任务自动开下', () async {
    final gate = Completer<void>();
    final body = _tsBytes(64 * 1024, 1);
    final server = await _serve((req, s) async {
      if (req.uri.path == '/v1.mp4' ||
          req.uri.path == '/v2.mp4' ||
          req.uri.path == '/v3.mp4') {
        req.response.headers.contentLength = body.length;
        if (req.uri.path == '/v1.mp4') {
          // 第一个任务卡在闸门后，直到测试释放。
          await gate.future;
        }
        req.response.add(body);
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
    final h = await _harness();
    final ids = <int>[];
    for (var i = 1; i <= 3; i++) {
      final row = await h.repo.insert(
        sourcePackage: 'pkg',
        bangumiUrl: 'bg-$i',
        episodeUrl: 'ep-$i',
        title: '任务$i',
        streamUrl: '${server.base}/v$i.mp4',
      );
      ids.add(row.id);
    }
    // 三个都先置 paused 再 resume（绕过 enqueue 需要插件 callWatch）。
    for (final id in ids) {
      await h.repo.updateStatus(id, DownloadStatus.paused);
    }
    await h.manager.refresh();
    for (final id in ids) {
      unawaited(h.manager.resume(id));
    }
    // 前两个进 downloading（#1 卡住、#2 完成），第三个必须仍在 queued 等待。
    await _until(() => _statusOf(h, ids[0]) == DownloadStatus.downloading);
    await _until(() => _statusOf(h, ids[1]) == DownloadStatus.done);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(_statusOf(h, ids[2]), DownloadStatus.queued);
    expect(server.hits['/v3.mp4'], isNull, reason: '排队中的任务不能发请求');

    // 释放第一个：它完成后队列闸放行第三个。
    gate.complete();
    await _until(() => _statusOf(h, ids[0]) == DownloadStatus.done);
    await _until(() => _statusOf(h, ids[2]) == DownloadStatus.done);
    expect((await h.row(ids[2])).localPath, endsWith('${ids[2]}.mp4'));
    await server.close();
  });

  test('同任务双 resume 只开一个下载循环（不双写同一文件）', () async {
    final body = _tsBytes(32 * 1024, 2);
    final server = await _serve((req, s) async {
      req.response.headers.contentLength = body.length;
      _Server.slowBody(req.response, body, chunk: 2048);
    });
    final h = await _harness();
    final row = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-dup',
      title: '重复续下',
      streamUrl: '${server.base}/file.mp4',
    );
    await h.repo.updateStatus(row.id, DownloadStatus.paused);
    await h.manager.refresh();
    // 同一时刻两次 resume（双点「继续」）。
    unawaited(h.manager.resume(row.id));
    unawaited(h.manager.resume(row.id));
    await _until(() => _statusOf(h, row.id) == DownloadStatus.done);
    // 第二个 resume 落到 _tokens.containsKey 分支（不再启动）：只请求一次。
    expect(server.hits['/file.mp4'], 1);
    final file = File((await h.row(row.id)).localPath);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), body.length);
    await server.close();
  });

  test('pause/resume 竞态：软暂停在本段边界停下，续传从断点续下且不重复追加', () async {
    final seg = _tsBytes(64 * 1024, 3);
    final server = await _serve((req, s) async {
      if (req.uri.path == '/hls/index.m3u8') {
        req.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        req.response.write(_playlist(3));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/hls/seg')) {
        req.response.headers.contentLength = seg.length;
        _Server.slowBody(req.response, seg, chunk: 2048);
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
    final h = await _harness();
    final row = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-hls',
      title: 'HLS 任务',
      streamUrl: '${server.base}/hls/index.m3u8',
    );
    await h.repo.updateStatus(row.id, DownloadStatus.paused);
    await h.manager.refresh();
    unawaited(h.manager.resume(row.id));

    // 等首段下到过半 → 触发软暂停（不取消请求，等本段落盘）。
    await _until(() => (h.manager.debugSegmentFractions[row.id] ?? 0) >= 0.6);
    h.manager.pause(row.id);
    // 本轮循环在本段写完即停：落库 paused，doneSegments=1。
    await _until(() => _statusOf(h, row.id) == DownloadStatus.paused);
    var dbRow = await h.row(row.id);
    expect(dbRow.doneSegments, 1);
    expect(dbRow.receivedBytes, seg.length);
    expect(server.hits['/hls/seg0.ts'], 1);
    expect(server.hits['/hls/seg1.ts'], isNull, reason: '软停后不得发下一段请求');
    final file = File(dbRow.localPath);
    expect(file.lengthSync(), seg.length);

    // 续下：跳过已下第一段，只拉第 2/3 段并追加。
    unawaited(h.manager.resume(row.id));
    await _until(() => _statusOf(h, row.id) == DownloadStatus.done);
    dbRow = await h.row(row.id);
    expect(dbRow.doneSegments, 3);
    expect(dbRow.receivedBytes, seg.length * 3);
    expect(server.hits['/hls/seg0.ts'], 1, reason: '断点跳过已下分段');
    expect(server.hits['/hls/seg1.ts'], 1);
    expect(server.hits['/hls/seg2.ts'], 1);
    expect(file.lengthSync(), seg.length * 3);
    await server.close();
  });

  test('硬暂停：不足半段立即取消，回到 paused 且续下从头重下该段', () async {
    final seg = _tsBytes(64 * 1024, 4);
    final server = await _serve((req, s) async {
      if (req.uri.path == '/hls/index.m3u8') {
        req.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        req.response.write(_playlist(2));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/hls/seg')) {
        req.response.headers.contentLength = seg.length;
        _Server.slowBody(req.response, seg, chunk: 1024);
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
    final h = await _harness();
    final row = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-hls-hard',
      title: 'HLS 硬暂停',
      streamUrl: '${server.base}/hls/index.m3u8',
    );
    await h.repo.updateStatus(row.id, DownloadStatus.paused);
    await h.manager.refresh();
    unawaited(h.manager.resume(row.id));

    await _until(() => (h.manager.debugSegmentFractions[row.id] ?? 0) > 0.02);
    // 分段进度远低于 50%：pause 立刻 cancel。
    h.manager.pause(row.id);
    await _until(() => _statusOf(h, row.id) == DownloadStatus.paused);
    final dbRow = await h.row(row.id);
    expect(dbRow.doneSegments, 0, reason: '被取消的半段作废，不得记入断点');
    final file = File(dbRow.localPath);
    expect(file.lengthSync(), 0, reason: '半段缓冲不入盘');

    // 续下：完整重下并写出全部数据。
    unawaited(h.manager.resume(row.id));
    await _until(() => _statusOf(h, row.id) == DownloadStatus.done);
    expect(file.lengthSync(), seg.length * 2);
    expect((await h.row(row.id)).doneSegments, 2);
    await server.close();
  });

  test('网络失败：直连任务按状态机落 failed 并释放并发位', () async {
    final server = await _serve((req, s) async {
      req.response.statusCode = 404;
      req.response.write('not found');
      await req.response.close();
    });
    final h = await _harness();
    // 解析结果非 HLS（404 的 HEAD 退回按 URL 判定 → .mp4）。
    final row = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-404',
      title: '失败任务',
      streamUrl: '${server.base}/missing.mp4',
    );
    await h.repo.updateStatus(row.id, DownloadStatus.paused);
    await h.manager.refresh();
    unawaited(h.manager.resume(row.id));
    await _until(() => _statusOf(h, row.id) == DownloadStatus.failed);
    expect((await h.row(row.id)).errorMsg, contains('network'));

    // 释放的并发位可立即再开新任务（这里用第二个失败任务验证闸未卡死）。
    final row2 = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-404-2',
      title: '失败任务2',
      streamUrl: '${server.base}/missing2.mp4',
    );
    await h.repo.updateStatus(row2.id, DownloadStatus.paused);
    await h.manager.refresh();
    unawaited(h.manager.resume(row2.id));
    await _until(() => _statusOf(h, row2.id) == DownloadStatus.failed);
    await server.close();
  });

  test('进度节流语义：300ms 内的进度只更新内存态，落库按窗口节流', () async {
    final body = _tsBytes(128 * 1024, 5);
    final server = await _serve((req, s) async {
      req.response.headers.contentLength = body.length;
      _Server.slowBody(
        req.response,
        body,
        chunk: 2048,
        gap: const Duration(milliseconds: 25),
      );
    });
    final h = await _harness();
    final row = await h.repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg',
      episodeUrl: 'ep-throttle',
      title: '节流任务',
      streamUrl: '${server.base}/file.mp4',
    );
    await h.repo.updateStatus(row.id, DownloadStatus.paused);
    await h.manager.refresh();
    unawaited(h.manager.resume(row.id));
    // 下载期间：内存态 receivedBytes 持续单调推进（每块都 _patch）。
    await _until(
      () => (h.rows.firstWhere((d) => d.id == row.id).receivedBytes) > 0,
    );
    final mid = h.rows.firstWhere((d) => d.id == row.id).receivedBytes;
    // 落库值不会超过内存值，且窗口内落后于内存值（节流生效）。
    final dbMid = (await h.row(row.id)).receivedBytes;
    expect(dbMid, lessThanOrEqualTo(mid));
    await _until(() => _statusOf(h, row.id) == DownloadStatus.done);
    // 完成时最终进度落库到完整长度。
    expect((await h.row(row.id)).receivedBytes, body.length);
    expect((await h.row(row.id)).localPath, isNotEmpty);
    await server.close();
  });
}
