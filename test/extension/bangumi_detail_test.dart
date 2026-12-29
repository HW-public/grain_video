import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/extension/models.dart';

void main() {
  test('BangumiDetail.parse 解析 playlines，保留线路名与各自剧集', () {
    final raw =
        '{"title":"测试","cover":"","description":"","episodes":['
        '{"title":"第1集","url":"ep-1"},{"title":"第2集","url":"ep-2"}],'
        '"playlines":['
        '{"name":"秒播","episodes":[{"title":"第1集","url":"a-1"},{"title":"第2集","url":"a-2"}]},'
        '{"name":"4K","episodes":[{"title":"第1集","url":"b-1"}]}]}';
    final detail = BangumiDetail.parse(raw)!;
    expect(detail.episodes, hasLength(2));
    expect(detail.playLines, hasLength(2));
    expect(detail.playLines[0].name, '秒播');
    expect(detail.playLines[0].episodes.map((e) => e.url), ['a-1', 'a-2']);
    expect(detail.playLines[1].name, '4K');
    expect(detail.playLines[1].episodes, hasLength(1));
  });

  test('缺省或不合法 playlines 回退为空，损坏线路被丢弃', () {
    expect(
      BangumiDetail.parse('{"title":"t","episodes":[]}')!.playLines,
      isEmpty,
    );
    final detail = BangumiDetail.parse(
      '{"title":"t","episodes":[],"playlines":['
      '{"name":"空线路","episodes":[]},'
      '{"name":"","episodes":[{"title":"1","url":"x-1"}]},'
      '"bad",{"episodes":[{"title":"1","url":"y-1"}]}]}',
    )!;
    expect(detail.playLines, hasLength(2));
    expect(detail.playLines[0].name, '');
    expect(detail.playLines[1].name, '');
    expect(detail.playLines[0].episodes.single.url, 'x-1');
  });
}
