import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';

void main() {
  group('无 ep 入口自动选集', () {
    const episodes = [
      Episode(title: '第1集', url: 'ep-1'),
      Episode(title: '第2集', url: 'ep-2'),
      Episode(title: '第3集', url: 'ep-3'),
    ];

    test('无历史时选择第一集', () {
      expect(
        selectInitialEpisodeUrl(
          episodes: episodes,
          recentEpisodeUrls: const [],
        ),
        'ep-1',
      );
    });

    test('优先最近历史中仍存在的集', () {
      expect(
        selectInitialEpisodeUrl(
          episodes: episodes,
          // 倒序历史：先命中 ep-3 即最近观看，不能再退回第一集。
          recentEpisodeUrls: const ['removed-ep', 'ep-3', 'ep-2'],
        ),
        'ep-3',
      );
    });

    test('历史均已失效时回退第一集', () {
      expect(
        selectInitialEpisodeUrl(
          episodes: episodes,
          recentEpisodeUrls: const ['old-1', 'old-2'],
        ),
        'ep-1',
      );
    });

    test('无选集返回空串，由页面进入错误态', () {
      expect(
        selectInitialEpisodeUrl(
          episodes: const [],
          recentEpisodeUrls: const ['ep-1'],
        ),
        isEmpty,
      );
    });
  });

  group('全屏方向与路由参数', () {
    test('src+bangumi 即可进页；ep 缺失时不可直接取流', () {
      const args = PlayerArgs(src: 'pkg', bangumi: 'bg');
      expect(args.isEntryValid, isTrue);
      expect(args.isValid, isFalse);
      expect(args.copyWith(ep: 'ep-1').isValid, isTrue);
    });

    test('copyWith 换集保留封面与 Hero tag', () {
      const args = PlayerArgs(
        src: 'pkg',
        bangumi: 'bg',
        cover: 'cover.jpg',
        heroTag: 'home:1',
      );
      final next = args.copyWith(ep: 'ep-2', title: '标题');
      expect(next.src, 'pkg');
      expect(next.bangumi, 'bg');
      expect(next.cover, 'cover.jpg');
      expect(next.heroTag, 'home:1');
      expect(next.ep, 'ep-2');
      expect(next.title, '标题');
    });

    test('仅竖屏源（高>宽）进入竖屏全屏', () {
      expect(const PlayerViewState().isPortraitSource, isFalse);
      expect(
        const PlayerViewState(
          videoWidth: 1920,
          videoHeight: 1080,
        ).isPortraitSource,
        isFalse,
      );
      expect(
        const PlayerViewState(
          videoWidth: 1080,
          videoHeight: 1080,
        ).isPortraitSource,
        isFalse,
      );
      expect(
        const PlayerViewState(
          videoWidth: 1080,
          videoHeight: 1920,
        ).isPortraitSource,
        isTrue,
      );
    });

    test('尺寸未知/换集时可通过 copyWith 正确更新', () {
      const initial = PlayerViewState();
      final landscape = initial.copyWith(videoWidth: 1920, videoHeight: 1080);
      expect(landscape.isPortraitSource, isFalse);
      final portrait = landscape.copyWith(videoWidth: 1080, videoHeight: 1920);
      expect(portrait.isPortraitSource, isTrue);
    });
  });
}
