import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/net/github_mirror.dart';
import 'package:grain_video/extension/plugin_updater.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('version comparison', () {
    expect(PluginUpdater.compareVersions('v1.2.3', '1.2.3'), 0);
    expect(PluginUpdater.compareVersions('1.2.10', '1.2.9'), greaterThan(0));
    expect(PluginUpdater.compareVersions('v0.0.2', '0.0.10'), lessThan(0));
    expect(PluginUpdater.compareVersions('1.0.0-beta', '1.0.0'), lessThan(0));
    expect(PluginUpdater.compareVersions('1.0', '1.0.0'), 0);
  });

  test('displayVersion adds v only when missing', () {
    // 清单版本被 build_dist 剥掉 v，metadata 版本自带 v，显示层要统一。
    expect(PluginUpdater.displayVersion('0.0.3'), 'v0.0.3');
    expect(PluginUpdater.displayVersion('v0.0.3'), 'v0.0.3');
    expect(PluginUpdater.displayVersion('V1.2.0'), 'V1.2.0');
    expect(PluginUpdater.displayVersion(' 0.0.3 '), 'v0.0.3');
    expect(PluginUpdater.displayVersion(''), '');
  });

  test('pendingFromVersions filters installed up-to-date packages', () {
    const releases = [
      PluginRelease(
        package: 'a',
        name: 'A',
        version: 'v2.0.0',
        file: 'a.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
      ),
      PluginRelease(
        package: 'b',
        name: 'B',
        version: 'v1.0.0',
        file: 'b.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
      ),
      PluginRelease(
        package: 'c',
        name: 'C',
        version: 'v1.0.0',
        file: 'c.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
      ),
    ];
    final pending = PluginUpdater.pendingFromVersions(releases, {
      'a': 'v1.0.0', // 有新版本
      'b': 'v1.0.0', // 已最新
      // c 未安装 → 待安装
    });
    expect(pending.map((r) => r.package), ['a', 'c']);
  });

  test(
    'Ed25519 signature verification accepts valid, rejects tampered',
    () async {
      final algorithm = Ed25519();
      final keyPair = await algorithm.newKeyPair();
      final publicKey = await keyPair.extractPublicKey();
      final updater = PluginUpdater(publicKeyHex: _hex(publicKey.bytes));

      final bytes = utf8.encode('fake-wasm-content');
      final sha = crypto.sha256.convert(bytes).toString();
      final message = utf8.encode('pkg.example|v1.0.0|$sha');
      final signature = await algorithm.sign(message, keyPair: keyPair);

      final release = PluginRelease(
        package: 'pkg.example',
        name: 'P',
        version: 'v1.0.0',
        file: 'p.wasm',
        url: 'https://example.com/p.wasm',
        sha256: sha,
        signature: _hex(signature.bytes),
      );

      expect(await updater.verifyBytes(release, bytes), isTrue);

      // 篡改内容 → sha256 不匹配
      expect(
        await updater.verifyBytes(release, utf8.encode('fake-wasm-content!')),
        isFalse,
      );

      // 签名错误 → 拒绝
      final bad = PluginRelease(
        package: release.package,
        name: release.name,
        version: release.version,
        file: release.file,
        url: release.url,
        sha256: sha,
        signature: '00' * 64,
      );
      expect(await updater.verifyBytes(bad, bytes), isFalse);

      // 换公钥（模拟未授权发布者）→ 拒绝
      final otherKey = await algorithm.newKeyPair();
      final otherPub = await otherKey.extractPublicKey();
      final otherUpdater = PluginUpdater(publicKeyHex: _hex(otherPub.bytes));
      expect(await otherUpdater.verifyBytes(release, bytes), isFalse);
    },
  );

  test('groupBySite groups language variants of the same site', () {
    const releases = [
      PluginRelease(
        package: '360zy.com',
        name: '360资源',
        version: 'v0.0.2',
        file: 'a.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
        site: '360zy.com',
        impl: 'rust',
      ),
      PluginRelease(
        package: '360zy.com.ts',
        name: '360资源 (TS)',
        version: 'v0.0.2',
        file: 'b.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
        site: '360zy.com',
        impl: 'ts',
      ),
      PluginRelease(
        package: 'bilibili.com.wbi',
        name: 'B',
        version: 'v0.1.0',
        file: 'c.wasm',
        url: 'u',
        sha256: 's',
        signature: 'g',
        site: 'bilibili.com',
        impl: 'rust',
      ),
    ];
    final groups = PluginUpdater.groupBySite(releases);
    expect(groups.keys.toSet(), {'360zy.com', 'bilibili.com'});
    expect(groups['360zy.com'], hasLength(2));
    expect(
      groups['360zy.com']!.map((r) => r.impl),
      containsAll(['rust', 'ts']),
    );
  });

  test('manifest parsing rejects incomplete entries', () {
    expect(PluginRelease.fromJson({'package': 'p'}), isNull);
    final ok = PluginRelease.fromJson({
      'package': 'p',
      'name': 'n',
      'version': 'v1.0.0',
      'file': 'p.wasm',
      'url': 'https://x/p.wasm',
      'sha256': 'AB' * 32,
      'signature': 'CD' * 64,
    });
    expect(ok, isNotNull);
    expect(ok!.sha256, 'ab' * 32); // 归一为小写
  });

  test('manifest parsing reads optional icon url', () {
    PluginRelease? parse(Map<String, Object?> extra) => PluginRelease.fromJson({
      'package': 'p',
      'name': 'n',
      'version': 'v1.0.0',
      'file': 'p.wasm',
      'url': 'https://x/p.wasm',
      'sha256': 'AB' * 32,
      'signature': 'CD' * 64,
      ...extra,
    });

    // 声明了图标：原样读出。
    expect(parse({'icon': 'https://x/i.png'})!.icon, 'https://x/i.png');
    // 未声明：空串（不阻塞解析，UI 回落矢量图标）。
    expect(parse({})!.icon, '');
    // 类型不对：按空串处理，不抛。
    expect(parse({'icon': 42})!.icon, '');
  });

  test('默认清单地址跟随最新正式版本', () {
    // grain_plugins 已取消 plugins-latest 滚动发布，改由 releases/latest
    // 302 到最新 v* 版本；写死 tag 会让 App 永远停在旧清单。
    expect(
      PluginUpdater.defaultManifestUrl,
      'https://github.com/HW-public/grain_plugins/releases/latest/download/'
      'manifest.json',
    );
    // 镜像链是「前缀 + 完整 URL」：latest 地址必须原样参与拼接。
    final urls = PluginUpdater.mirrorUrls(PluginUpdater.defaultManifestUrl);
    expect(urls.last, PluginUpdater.defaultManifestUrl); // 官方直连兜底
    expect(
      urls.first,
      '${GithubMirror.prefixes.first}${PluginUpdater.defaultManifestUrl}',
    );
    expect(urls.length, GithubMirror.prefixes.length);
  });

  test('镜像链优先走镜像、官方直连兜底；直连优先顺序仅反转优先级', () {
    expect(GithubMirror.prefixes.first, isNot(''));
    expect(GithubMirror.prefixes.last, '');
    expect(GithubMirror.prefixes.where((p) => p.isEmpty), hasLength(1));
    final direct = GithubMirror.directFirstPrefixes();
    expect(direct.first, '');
    expect(direct.toSet(), GithubMirror.prefixes.toSet());
    expect(direct.length, GithubMirror.prefixes.length);
  });

  test('版本化清单的额外顶层字段不影响条目解析', () {
    // v* 版本发布新增 distVersion/versioned/commit 等字段；
    // 宿主只读 plugins[]，多余字段必须被忽略。
    final json = <String, Object?>{
      'schema': 1,
      'distVersion': 'v0.0.1',
      'versioned': true,
      'commit': 'a' * 40,
      'commitShort': 'aaaaaaa',
      'branch': 'HEAD',
      'subject': 'feat: x',
      'generatedAt': '2026-12-13T13:38:39Z',
      'plugins': [
        {
          'package': 'p',
          'name': 'P',
          'version': '0.1.0',
          'file': 'p.wasm',
          'url': 'https://x/v0.0.1/p.wasm',
          'sha256': 'ab' * 32,
          'signature': 'cd' * 64,
        },
      ],
    };
    final releases = [
      for (final e in json['plugins'] as List) PluginRelease.fromJson(e),
    ].whereType<PluginRelease>().toList();
    expect(releases, hasLength(1));
    expect(releases.single.version, '0.1.0');
    expect(releases.single.url, 'https://x/v0.0.1/p.wasm');
  });

  test('fromJson rejects unsafe plugin file names', () {
    Map<String, dynamic> entry(String file) => {
      'package': 'p',
      'name': 'P',
      'version': '1.0.0',
      'file': file,
      'url': 'https://x/p.wasm',
      'sha256': 'ab' * 32,
      'signature': 'cd' * 64,
    };
    expect(PluginRelease.fromJson(entry('../evil.wasm')), isNull);
    expect(PluginRelease.fromJson(entry('sub/evil.wasm')), isNull);
    expect(PluginRelease.fromJson(entry('a\b.wasm')), isNull);
    expect(PluginRelease.fromJson(entry('evil.exe')), isNull);
    expect(PluginRelease.fromJson(entry('ok.wasm')), isNotNull);
  });

  test('manifest parsing reads delisted list and tolerates its absence', () {
    Map<String, Object?> release(String pkg) => {
      'package': pkg,
      'name': pkg,
      'version': '1.0.0',
      'file': '$pkg.wasm',
      'url': 'https://x/$pkg.wasm',
      'sha256': 'ab' * 32,
      'signature': 'cd' * 64,
    };

    // 新清单：delisted[] 与 plugins[] 一起解析。
    final withDelisted = PluginManifest.fromJson({
      'schema': 1,
      'plugins': [release('a.ts')],
      'delisted': [
        {'package': 'qqys01.com', 'name': '千千影视', 'reason': '站点域名失效'},
        {'package': '', 'name': '缺包名-丢弃'},
        'not-a-map',
      ],
    });
    expect(withDelisted, isNotNull);
    expect(withDelisted!.releases.map((r) => r.package), ['a.ts']);
    expect(withDelisted.delisted, hasLength(1));
    expect(withDelisted.delisted.single.package, 'qqys01.com');
    expect(withDelisted.delisted.single.name, '千千影视');
    expect(withDelisted.delisted.single.reason, '站点域名失效');

    // 旧清单没有 delisted 字段：视为空表，绝不能让已装插件被误判为下架。
    final legacy = PluginManifest.fromJson({
      'schema': 1,
      'plugins': [release('a.ts')],
    });
    expect(legacy, isNotNull);
    expect(legacy!.releases, hasLength(1));
    expect(legacy.delisted, isEmpty);

    // 字段类型不对（非数组）同样按空表处理，不抛异常。
    expect(
      PluginManifest.fromJson({
        'plugins': <Object?>[],
        'delisted': 'qqys01.com',
      })!.delisted,
      isEmpty,
    );

    // plugins 缺失/类型错误仍是无效清单。
    expect(PluginManifest.fromJson({'delisted': []}), isNull);
    expect(PluginManifest.fromJson({'plugins': 'x'}), isNull);
    expect(PluginManifest.fromJson(null), isNull);
  });
}
