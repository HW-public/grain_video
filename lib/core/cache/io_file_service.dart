import 'dart:async';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:grain_video/core/net/cdn_proxy.dart';

/// 基于 dart:io [HttpClient] 的 FileService 替代。
///
/// 背景：flutter_cache_manager 默认 HttpFileService（package:http）在部分
/// 国内图床（imgzy360/youkupic 等）上请求会无限挂起，而裸 HttpClient
/// 实测正常（200 全量 body）。仅替换传输层，缓存元数据/LRU/过期
/// 仍走 cache_manager 原机制。
class IOFileService extends FileService {
  // 连接/空闲超时：否则图床黑洞连接会让封面请求无限挂起（永远占位图）。
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30);

  /// 浏览器 UA：部分图床（豆瓣 418 / 各种反盗链）拒绝非浏览器 UA 的裸请求。
  static const _browserUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// 反盗链 Referer 例外表：host（后缀匹配） → 期望 Referer。
  /// 只存「要求跨域 referer」的图床（如豆瓣要求 referer 来自豆瓣域）；
  /// 其余图床自动走同源兜底（见 [_refererFor]），新源零配置。
  static const _referers = {'doubanio.com': 'https://www.douban.com/'};

  /// Referer 决策：例外表命中用表值，否则自动同源
  /// （https://图床自身域/）——大部分反盗链查同源即放行。
  static String _refererFor(Uri uri) {
    for (final entry in _referers.entries) {
      if (uri.host.endsWith(entry.key)) return entry.value;
    }
    return '${uri.scheme}://${uri.host}/';
  }

  /// 国内网络不可达的图床域名（后缀匹配）：插件源常从搜索结果页直接
  /// 抓 `gstatic.com` 缩略图，这些请求必然等满超时才失败（实测 15s），
  /// 期间封面一直是占位图。直接抛错跳过，让调用方立刻落回占位图。
  static const _unreachableHosts = {'gstatic.com', 'googleusercontent.com'};

  /// 站点已更换资源域名：历史记录/已安装旧版插件里仍存旧绝对 URL，
  /// 发请求前换成新主域；缓存 key 仍用原 URL，不影响已有缓存命中。
  ///
  /// `fffgood.com` / `pic.feifeixiang.com` 与 `web.feifeiacc.vip` 是同一套
  /// maccms 后台的镜像池：前两个国内不可达（连接超时 / TLS 被重置），
  /// 同 `/upload/vod/...` 路径在后者全量可取，故直接改域。
  static const _movedHosts = {
    'vres.jzxjlj.com': 'vres.crw279.com',
    'fffgood.com': 'web.feifeiacc.vip',
    'pic.feifeixiang.com': 'web.feifeiacc.vip',
  };

  static Uri normalizeMovedHost(Uri uri) {
    final target = _movedHosts[uri.host];
    return target == null ? uri : uri.replace(host: target);
  }

  /// 被确认存在 DNS 污染的图床域名（后缀匹配）。
  ///
  /// 实测 `fffgood.com` / `pic.feifeixiang.com` 的系统 DNS 返回
  /// 31.13.95.x、157.240.0.x 等 Facebook 网段假地址，真实图床在
  /// 172.247.x / 162.209.x。只对这些域名做交叉验证解析：其它图床维持
  /// 原有「按域名直连」行为，不额外增加解析开销，也不改变 CDN 就近调度。
  /// 这两个域名现已被 [_movedHosts] 改到 `web.feifeiacc.vip`，保留在此
  /// 作为「残留直连请求」的兜底。
  static const _poisonedHosts = {'fffgood.com', 'pic.feifeixiang.com'};

  /// 本次运行中实际失败的域名（host → 时间）：即便不在已知名单里，
  /// 超时/连不上过一次也纳入污染解析，避免新出现的污染源永远加载不出。
  /// 上限 [maxFailedHosts]，防止长期运行无限累积。
  final Map<String, DateTime> _failedHosts = {};
  static const _maxFailedHosts = 64;

  bool _needsTrustedResolve(String host) {
    if (_poisonedHosts.any(host.endsWith)) return true;
    final failedAt = _failedHosts[host];
    return failedAt != null;
  }

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = normalizeMovedHost(Uri.parse(url));
    if (_unreachableHosts.any(uri.host.endsWith)) {
      throw HttpException('host unreachable from CN network', uri: uri);
    }
    final host = uri.host;
    // 已知/曾失败的污染域名：直接按交叉验证出的可信 IP 连接。
    if (_needsTrustedResolve(host)) {
      final response = await _getTrusted(uri, headers);
      if (response != null) return response;
    }
    // 默认路径：与改动前完全一致（系统 DNS，按域名连接）。
    try {
      return await _getByHost(uri, headers);
    } on Object {
      // 首次失败：若是 DNS 污染导致的超时，记下来并改用可信 IP 再试一次。
      if (_needsTrustedResolve(host)) rethrow;
      if (_failedHosts.length >= _maxFailedHosts) _failedHosts.clear();
      _failedHosts[host] = DateTime.now();
      final response = await _getTrusted(uri, headers);
      if (response != null) return response;
      rethrow;
    }
  }

  /// 交叉验证解析后按可信 IP 连接；无可信候选或全部失败返回 null。
  Future<FileServiceResponse?> _getTrusted(
    Uri uri,
    Map<String, String>? headers,
  ) async {
    Set<String> ips;
    try {
      ips = await CdnProxy.instance.resolveTrusted(uri.host);
    } on Object {
      return null;
    }
    if (ips.isEmpty) return null;
    return _getByIp(uri, ips, headers);
  }

  /// 按可信 IP 逐个尝试，返回首个成功响应。
  ///
  /// 用 `connectionFactory` 把底层连接指向指定 IP，而 URI 保持原域名——
  /// 这样 TLS 的 SNI、证书校验、Host 头全部按域名走，只有 DNS 解析结果
  /// 被我们锁定（直接把 host 换成 IP 会让 SNI 变成 IP，握手必失败）。
  Future<FileServiceResponse?> _getByIp(
    Uri uri,
    Set<String> ips,
    Map<String, String>? headers,
  ) async {
    final port = uri.port != 0 ? uri.port : (uri.scheme == 'https' ? 443 : 80);
    for (final ip in ips) {
      final client = HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionTimeout = const Duration(seconds: 6)
        ..idleTimeout = const Duration(seconds: 30)
        ..connectionFactory = ((url, proxyHost, proxyPort) async {
          final Future<Socket> pending = () async {
            final raw = await Socket.connect(
              ip,
              port,
              timeout: const Duration(seconds: 6),
            );
            if (url.scheme != 'https') return raw;
            // SNI 仍用原域名；证书校验也按域名进行。
            return SecureSocket.secure(
              raw,
              host: url.host,
            ).timeout(const Duration(seconds: 6));
          }();
          return ConnectionTask.fromSocket<Socket>(pending, () {});
        });
      var handedOff = false;
      try {
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 6));
        _applyHeaders(request, uri, headers);
        final response = await request.close().timeout(
          const Duration(seconds: 15),
        );
        if (response.statusCode >= 500) {
          await response.drain<void>();
          continue;
        }
        // 每个候选节点一个独立 HttpClient：响应体消费完（或失败/取消）
        // 后由 _IOGetResponse 一并强制关闭，避免连接与 client 泄漏。
        handedOff = true;
        return _IOGetResponse(response, uri, owner: client);
      } on Object {
        // 该节点不可用，试下一个。
      } finally {
        if (!handedOff) client.close(force: true);
      }
    }
    return null;
  }

  Future<FileServiceResponse> _getByHost(
    Uri uri,
    Map<String, String>? headers,
  ) async {
    final request = await _client
        .getUrl(uri)
        .timeout(const Duration(seconds: 20));
    _applyHeaders(request, uri, headers);
    final response = await request.close().timeout(const Duration(seconds: 30));
    return _IOGetResponse(response, uri);
  }

  void _applyHeaders(
    HttpClientRequest request,
    Uri uri,
    Map<String, String>? headers,
  ) {
    request.headers.set(HttpHeaders.userAgentHeader, _browserUa);
    request.headers.set(HttpHeaders.refererHeader, _refererFor(uri));
    headers?.forEach(request.headers.add);
  }
}

class _IOGetResponse implements FileServiceResponse {
  _IOGetResponse(this._response, this._uri, {this.owner})
    : _deadline = DateTime.now().add(_bodyBudget);

  /// 响应体总时限（从收到响应头起算）。超时只覆盖响应头：服务端发完头
  /// 停发 body 时，图片解码流永不结束，占位永久不消失。
  static const _bodyBudget = Duration(seconds: 20);

  final HttpClientResponse _response;
  final Uri _uri;

  /// 专门为该响应创建的 HttpClient（[_getByIp] 路径）；body 结束时强关。
  final HttpClient? owner;
  final DateTime _deadline;
  final DateTime _receivedTime = DateTime.now();

  @override
  Stream<List<int>> get content => _withDeadline(_response);

  /// 给响应体加整体截止：`Stream.timeout` 约束的是事件间隔，慢速涓流
  /// 可以无限续命，必须按「开始消费起的总耗时」判断。正常结束、错误、
  /// 取消三条路径都会取消底层订阅并关闭 [owner]。
  Stream<List<int>> _withDeadline(Stream<List<int>> source) {
    final controller = StreamController<List<int>>();
    StreamSubscription<List<int>>? sub;
    Timer? timer;
    var finished = false;

    void stop({Object? error, StackTrace? stackTrace}) {
      if (finished) return;
      finished = true;
      timer?.cancel();
      if (error != null) controller.addError(error, stackTrace);
      final pending = sub;
      sub = null;
      unawaited(pending?.cancel());
      unawaited(controller.close());
      owner?.close(force: true);
    }

    controller.onListen = () {
      sub = source.listen(
        (chunk) {
          if (!finished) controller.add(chunk);
        },
        onError: (Object e, StackTrace st) => stop(error: e, stackTrace: st),
        onDone: stop,
        cancelOnError: true,
      );
      final remaining = _deadline.difference(DateTime.now());
      timer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
        stop(
          error: TimeoutException(
            'image body exceeded ${_bodyBudget.inSeconds}s',
            _bodyBudget,
          ),
        );
      });
    };
    controller.onPause = () => sub?.pause();
    controller.onResume = () => sub?.resume();
    controller.onCancel = () {
      finished = true;
      timer?.cancel();
      final pending = sub;
      sub = null;
      owner?.close(force: true);
      return pending?.cancel();
    };
    return controller.stream;
  }

  @override
  // dart:io 对 chunked 响应（无 Content-Length）返回 -1；直接透传会让
  // cache_manager 把负数当 expectedTotalBytes 传给 Flutter 图片解码，
  // 触发 `expectedTotalBytes >= 0` 断言（实测 360zy/vdm8 图标即此情形）。
  // 归一为 null 表示「长度未知」。
  int? get contentLength {
    final length = _response.contentLength;
    return length < 0 ? null : length;
  }

  @override
  int get statusCode => _response.statusCode;

  @override
  DateTime get validTill {
    // 无 cache-control 时默认保留 7 天（与默认 HttpGetResponse 一致）。
    var age = const Duration(days: 7);
    final control = _response.headers.value(HttpHeaders.cacheControlHeader);
    if (control != null) {
      for (final setting in control.split(',')) {
        final s = setting.trim().toLowerCase();
        if (s == 'no-cache') age = Duration.zero;
        if (s.startsWith('max-age=')) {
          final seconds = int.tryParse(s.split('=')[1]) ?? 0;
          if (seconds > 0) age = Duration(seconds: seconds);
        }
      }
    }
    return _receivedTime.add(age);
  }

  @override
  String? get eTag => _response.headers.value(HttpHeaders.etagHeader);

  @override
  String get fileExtension {
    const typeMap = {
      'image/jpeg': '.jpeg',
      'image/jpg': '.jpg',
      'image/png': '.png',
      'image/gif': '.gif',
      'image/webp': '.webp',
      'image/bmp': '.bmp',
      'image/svg+xml': '.svg',
    };
    final type = _response.headers.value(HttpHeaders.contentTypeHeader);
    if (type != null && typeMap.containsKey(type.toLowerCase())) {
      return typeMap[type.toLowerCase()]!;
    }
    final path = _uri.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot >= 0 && dot < path.length - 1) {
      final ext = path.substring(dot);
      if (ext.length <= 5) return ext;
    }
    return '.file';
  }
}
