import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/downloads_repository.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';
import 'package:grain_video/core/constants/download_status.dart';

void main() {
  test('重启后中断任务转为暂停，进度保留且完成任务不受影响', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);

    final downloading = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg-1',
      episodeUrl: 'ep-1',
      title: '下载中',
    );
    await repo.updateStatus(downloading.id, DownloadStatus.downloading);
    await repo.updateProgress(
      id: downloading.id,
      receivedBytes: 12345,
      totalBytes: 99999,
      doneSegments: 7,
      totalSegments: 20,
    );

    final queued = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg-2',
      episodeUrl: 'ep-2',
      title: '排队中',
    );

    final done = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'bg-3',
      episodeUrl: 'ep-3',
      title: '已完成',
    );
    await repo.markDone(done.id, '/tmp/done.ts');

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    container.read(downloadManagerProvider.notifier);

    // build 的恢复在微任务/异步 DB 中进行，等待首载完成。
    for (var i = 0; i < 100; i++) {
      if (container.read(downloadManagerProvider).length == 3) break;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final rows = container.read(downloadManagerProvider);
    expect(rows, hasLength(3));
    expect(
      rows.firstWhere((d) => d.id == downloading.id).status,
      DownloadStatus.paused.name,
    );
    expect(
      rows.firstWhere((d) => d.id == queued.id).status,
      DownloadStatus.paused.name,
    );
    expect(
      rows.firstWhere((d) => d.id == done.id).status,
      DownloadStatus.done.name,
    );

    final restored = await repo.findByEpisode('pkg', 'ep-1');
    expect(restored!.status, DownloadStatus.paused.name);
    expect(restored.receivedBytes, 12345);
    expect(restored.doneSegments, 7);
    expect(restored.totalSegments, 20);
    expect(
      (await repo.findByEpisode('pkg', 'ep-2'))!.status,
      DownloadStatus.paused.name,
    );
    expect(
      (await repo.findByEpisode('pkg', 'ep-3'))!.status,
      DownloadStatus.done.name,
    );
  });
}
