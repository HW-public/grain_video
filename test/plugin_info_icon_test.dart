import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/extension/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PluginInfo metadata', () {
    test('reads icon when declared', () {
      const raw =
          '{"name":"毒蛇电影","version":"v0.3.0","package":"dushe3.app",'
          '"webSite":"https://www.dushe3.app",'
          '"icon":"https://vf.jzxjlj.com/images/p/logo.png"}';
      final info = PluginInfo.fromMetadata('/p.wasm', raw);
      expect(info.icon, 'https://vf.jzxjlj.com/images/p/logo.png');
    });

    test('icon defaults to empty when absent', () {
      const raw = '{"name":"x","version":"v1","package":"a.b"}';
      expect(PluginInfo.fromMetadata('/p.wasm', raw).icon, '');
    });

    test('icon defaults to empty when wrong type', () {
      const raw = '{"name":"x","version":"v1","package":"a.b","icon":123}';
      expect(PluginInfo.fromMetadata('/p.wasm', raw).icon, '');
    });
  });
}
