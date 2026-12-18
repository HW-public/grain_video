import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _releaseJson = {
  'tag_name': 'v9.9.9',
  'body': 'cached notes',
  'published_at': '2026-12-18T00:00:00Z',
  'assets': [
    {
      'name': 'grainVideo-9.9.9-android-arm64-v8a.apk',
      'browser_download_url': 'https://example.com/arm64.apk',
    },
    {
      'name': 'grainVideo-9.9.9-android-universal.apk',
      'browser_download_url': 'https://example.com/universal.apk',
    },
  ],
};

class _FakeHttpOverrides extends HttpOverrides {
  // Dio 的 IOHttpClientAdapter 跨用例复用同一个 HttpClient，
  // 响应配置与计数须静态共享，每个用例开始时重新 configure。
  static int statusCode = 200;
  static String body = '';
  static int requests = 0;

  static void configure(int status, String jsonBody) {
    statusCode = status;
    body = jsonBody;
    requests = 0;
    HttpOverrides.global = _FakeHttpOverrides();
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient extends Fake implements HttpClient {
  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Object? noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    return super.noSuchMethod(invocation);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    _FakeHttpOverrides.requests++;
    return _FakeHttpRequest();
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
}

class _FakeHttpRequest extends Fake implements HttpClientRequest {
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();

  @override
  HttpHeaders get headers => _headers;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  Object? noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    return super.noSuchMethod(invocation);
  }

  @override
  Future<HttpClientResponse> close() async => _FakeHttpResponse(
    _FakeHttpOverrides.statusCode,
    _FakeHttpOverrides.statusCode == 404
        ? '{"message":"Not Found"}'
        : _FakeHttpOverrides.body,
  );
}

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  final Map<String, String> _values = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach((name, value) => action(name, [value]));
  }

  @override
  List<String>? operator [](String name) {
    final v = _values[name.toLowerCase()];
    return v == null ? null : [v];
  }
}

class _FakeHttpResponse extends Stream<List<int>>
    with Fake
    implements HttpClientResponse {
  _FakeHttpResponse(this.statusCode, String body)
    : _stream = Stream.fromIterable([utf8.encode(body)]);

  final Stream<List<int>> _stream;

  @override
  final int statusCode;

  @override
  String get reasonPhrase => statusCode == 200 ? 'OK' : 'Not Found';

  @override
  HttpHeaders get headers =>
      _FakeHttpHeaders()
        ..set('content-type', 'application/json; charset=utf-8');

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

void main() {
  tearDown(() {
    HttpOverrides.global = null;
    AppUpdater.debugFetchOverride = null;
  });

  test('静默检查命中 12h 内缓存时不发网络请求', () async {
    SharedPreferences.setMockInitialValues({
      'update_latest_at': DateTime.now().millisecondsSinceEpoch,
      'update_latest_body': jsonEncode(_releaseJson),
    });
    _FakeHttpOverrides.configure(500, 'should not be called');

    final release = await AppUpdater.fetchLatestRelease();
    expect(release?.tagName, 'v9.9.9');
    expect(release?.apkUrl, 'https://example.com/arm64.apk');
    expect(_FakeHttpOverrides.requests, 0);
  });

  test('强制刷新绕过缓存请求网络，官方 404 写入“无发布”缓存', () async {
    SharedPreferences.setMockInitialValues({
      'update_latest_at': DateTime.now().millisecondsSinceEpoch,
      'update_latest_body': jsonEncode(_releaseJson),
    });
    _FakeHttpOverrides.configure(404, '');

    final release = await AppUpdater.fetchLatestRelease(forceRefresh: true);
    expect(release, isNull);
    expect(_FakeHttpOverrides.requests, greaterThan(0));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('update_latest_body'), 'null');
  });

  test('缓存为“无发布”且未过期时同样不发网络请求', () async {
    SharedPreferences.setMockInitialValues({
      'update_latest_at': DateTime.now().millisecondsSinceEpoch,
      'update_latest_body': 'null',
    });
    _FakeHttpOverrides.configure(500, 'should not be called');

    expect(await AppUpdater.fetchLatestRelease(), isNull);
    expect(_FakeHttpOverrides.requests, 0);
  });

  test('过期缓存重新拉取并写回最新 Release JSON', () async {
    SharedPreferences.setMockInitialValues({
      'update_latest_at': DateTime.now()
          .subtract(const Duration(hours: 13))
          .millisecondsSinceEpoch,
      'update_latest_body': jsonEncode(_releaseJson),
    });
    _FakeHttpOverrides.configure(200, jsonEncode(_releaseJson));

    final release = await AppUpdater.fetchLatestRelease();
    expect(release?.tagName, 'v9.9.9');
    expect(_FakeHttpOverrides.requests, greaterThan(0));

    final prefs = await SharedPreferences.getInstance();
    final savedAt = prefs.getInt('update_latest_at')!;
    expect(
      DateTime.now().millisecondsSinceEpoch - savedAt,
      lessThan(const Duration(minutes: 1).inMilliseconds),
    );
  });
}
