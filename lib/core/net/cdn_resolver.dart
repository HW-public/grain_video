import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/net/cdn_net_helpers.dart';
import 'package:grain_video/core/net/cdn_routing_policy.dart';
import 'package:grain_video/core/services/app_logger.dart';

/// CDN 优选解析器：多源 DNS/DoH 交叉验证 + TLS 实证 + TCP RTT 探测。
/// 选路结果与解析缓存写入传入的 [CdnRoutingPolicy]。
class CdnResolver {
  CdnResolver(this._policy);

  final CdnRoutingPolicy _policy;

  /// 补充解析源：114/百度。实测这两家会返回离用户最近的 gccdn 节点，
  /// 而部分公共 DNS 会返回跨网/海外节点。系统 DNS 也一起作为候选。
  static const _dnsServers = ['114.114.114.114', '180.76.76.76'];

  /// DoH 解析端点（走 443，不受污染 DNS 影响）。
  ///
  /// 这类影视源域名在国内被污染成 Facebook 网段（实测
  /// `svip.feifei-play.com` 的系统 DNS/阿里 DNS 返回 31.13.95.x、
  /// 157.240.1.9，全部连不通，真实 CDN 是 216.180.x）。明文 UDP DNS 一律
  /// 不可信，必须另取一路加密解析做交叉验证。doh.pub 与 1.12.12.12 实测
  /// 返回真实答案，阿里 DoH 同样被污染，不采用。
  static const _dohEndpoints = [
    'https://doh.pub/dns-query',
    'https://1.12.12.12/dns-query',
  ];

  /// 解析源可信度：至少这么多个**独立**来源同时给出同一 IP 才采信。
  /// 污染 DNS 给出的是同一组假地址（多家上游共用污染结果），DoH 给出真实
  /// 地址，二者几乎不会重合。
  static const _minAgreement = 2;

  static const _probeTimeout = Duration(milliseconds: 700);
  static const _dnsTimeout = Duration(milliseconds: 1200);
  static const _dohTimeout = Duration(milliseconds: 2500);

  /// 系统 DNS 解析超时。`InternetAddress.lookup` 本身没有超时，链路黑洞时
  /// 会无限挂住，而这正是每个新域名首连必经的第一段。
  static const _systemDnsTimeout = Duration(seconds: 2);

  /// 解析链总预算。三路来源并行后正常约 2.5s，TLS 实证再加 3s；给 6s
  /// 留余量，超时就用已拿到的来源继续，不能把首连拖到十秒以上。
  static const _resolveBudget = Duration(seconds: 6);

  /// TLS 实证的总预算：每个候选内部还有 3s 建连 + 4s 握手，不加总预算
  /// 时一批候选最坏要等 7s。
  static const _tlsBudget = Duration(seconds: 3);

  /// TLS 实证的并发上限：解析结果偶尔带几十个污染地址，不设上限会同时
  /// 开几十个握手。
  static const _verifyConcurrency = 8;

  /// 客户端读写（首包、flush）的最长等待：半开对端否则会让每条连接
  /// 永久占着 socket。
  /// 收集候选 IP（带缓存与并发合并）：缓存 10 分钟，空结果负缓存 30s。
  Future<Set<String>> candidates(String host, int port) {
    final key = cdnCacheKey(host, port);
    final cached = _policy.cachedCandidates(key, DateTime.now());
    if (cached != null) return Future.value(cached);
    return _policy.trackResolve(key, () async {
      final ips = await resolveCandidates(host, port);
      _policy.cacheCandidates(key, ips, DateTime.now());
      return ips;
    });
  }

  /// 只做 TCP 连通性判断（http 源无证书可验）。
  Future<Set<String>> verifyTcp(int port, List<String> candidates) async {
    final results = await Future.wait(
      candidates.map((ip) async {
        Socket? socket;
        try {
          socket = await Socket.connect(
            ip,
            port,
            timeout: const Duration(seconds: 3),
          );
          return ip;
        } on Object {
          return null;
        } finally {
          socket?.destroy();
        }
      }),
    );
    return results.whereType<String>().toSet();
  }

  Future<Set<String>> resolveCandidates(String host, int port) async {
    final watch = Stopwatch()..start();
    // 每个来源一个集合（集合内部去重），来源之间独立。
    final groups = <Set<String>>[];
    // 来源先回来先记：总预算超时后仍可用已拿到的 groups 继续判定。
    // 预算到点后关闸：迟到的来源不再写入，避免与下方的判定并发读写。
    var open = true;
    void addIfAny(List<String> list) {
      if (open && list.isNotEmpty) groups.add(list.toSet());
    }

    // 系统 DNS、UDP、DoH 三路并行：串行时 1.2s + 2.5s 会叠加，并行只取
    // 最慢的一路。系统 lookup 自身无超时，这里显式补 2s。
    final sources = <Future<void>>[
      lookupSystem(host).then(addIfAny),
      for (final server in _dnsServers) queryOne(server, host).then(addIfAny),
      for (final endpoint in _dohEndpoints)
        queryDoh(endpoint, host).then(addIfAny),
    ];
    // 总预算：任一路异常挂住时不能把首连拖死；超时就用已拿到的来源。
    // 未完成的来源仍在后台自清理（各自都有超时），此处不再等待。
    try {
      await Future.wait(sources).timeout(_resolveBudget);
    } on TimeoutException {
      AppLogger.d(LogTag.cdnProxy, '$host: resolve budget exceeded, partial');
    } finally {
      open = false;
    }

    if (groups.isEmpty) return {};
    final snapshot = groups.toList();

    // 判据 1：多源一致。
    final agreed = confirmByAgreement(snapshot, _minAgreement);
    // 判据 2：TLS 实证。对「未被多源确认」的候选做一次真实握手（SNI=域名），
    // 能成功握手的就是真节点。假地址（Facebook/Dropbox 等）不会为本域名
    // 出示证书，握手必定失败；TCP 黑路由也会在这一步超时。
    final all = <String>{for (final g in snapshot) ...g};
    final unconfirmed = all.difference(agreed);
    // TLS 与来源收集共享同一个总预算，避免 6s + 3s 叠加。
    final remaining = _resolveBudget - watch.elapsed;
    final budget = remaining < _tlsBudget ? remaining : _tlsBudget;
    final verified = budget <= Duration.zero
        ? <String>{}
        : await verifyTls(host, port, unconfirmed, budget: budget);

    final trusted = {...agreed, ...verified};
    if (trusted.isEmpty) {
      AppLogger.w(
        LogTag.cdnProxy,
        '$host: no IP passed agreement or TLS verify '
        '(${groups.length} sources, ${all.length} candidates)',
      );
    } else {
      AppLogger.i(
        LogTag.cdnProxy,
        '$host: trusted ${trusted.length}/${all.length} '
        '(agreed=${agreed.length}, tls=${verified.length})',
      );
    }
    return trusted;
  }

  /// 系统 DNS 解析（带超时；失败返回空列表，不抛）。
  Future<List<String>> lookupSystem(String host) async {
    try {
      final result = <String>[];
      for (final address in await InternetAddress.lookup(
        host,
      ).timeout(_systemDnsTimeout)) {
        if (address.type == InternetAddressType.IPv4) {
          result.add(address.address);
        }
      }
      return result;
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'system lookup $host failed: $e');
      return const [];
    }
  }

  /// 已确认被污染的网段（DNS 投毒返回的常见落地）。
  ///
  /// `31.13.x` / `157.240.x` / `69.63.180.x` / `173.252.x` 等是 Facebook
  /// 的地址，`108.160.x` 是 Dropbox，`0.0.0.0` 是黑洞。这类地址不可能
  /// 为影视源域名提供证书，直接排除，省掉一次 3s 的握手超时。
  /// 并发验证候选 IP 能否用 [host] 完成 TLS 握手（SNI 正确、证书有效）。
  ///
  /// 只测 https 端口；http 源（端口 80）无法做 TLS 验证，只能靠多源一致。
  /// [budget] 为整批的总时限（默认 [_tlsBudget]），到时丢弃未完成的结果；
  /// 单个候选仍保留自己的建连/握手超时。
  Future<Set<String>> verifyTls(
    String host,
    int port,
    Set<String> candidates, {
    Duration budget = _tlsBudget,
  }) async {
    if (port != 443 || candidates.isEmpty) return {};
    final probes = candidates.where((ip) => !isPoisonedSubnet(ip)).toList();
    if (probes.isEmpty) return {};
    Future<String?> probe(String ip) async {
      Socket? raw;
      try {
        raw = await Socket.connect(
          ip,
          port,
          timeout: const Duration(seconds: 3),
        );
        final secure = await SecureSocket.secure(
          raw,
          host: host, // SNI + 证书校验按原域名
        ).timeout(const Duration(seconds: 4));
        secure.destroy();
        return ip;
      } on Object {
        return null;
      } finally {
        raw?.destroy();
      }
    }

    // 分批限并发（避免几十个污染地址同时握手），整批共享 [budget]：
    // 每批只等「剩余预算」，用掉的时间从下一批扣。
    final watch = Stopwatch()..start();
    final results = <String>[];
    for (var i = 0; i < probes.length; i += _verifyConcurrency) {
      final left = budget - watch.elapsed;
      if (left <= Duration.zero) break;
      final end = i + _verifyConcurrency;
      final batch = probes.sublist(
        i,
        end > probes.length ? probes.length : end,
      );
      try {
        final done = await Future.wait(batch.map(probe)).timeout(left);
        results.addAll(done.whereType<String>());
      } on TimeoutException {
        break;
      }
    }
    return results.toSet();
  }

  /// DoH JSON 查询（RFC 8484 的 JSON 变体）：返回 A 记录。
  /// 走 443 加密通道，不受本地污染 DNS 影响；失败按空结果处理。
  Future<List<String>> queryDoh(String endpoint, String host) async {
    // 必须 DIRECT：全局 HttpOverrides 会把 HttpClient 接到用户代理上，
    // 而部分代理对 DoH 端点直接 RST（实测设备上 1.12.12.12/doh.pub 被重置，
    // 同一网络里系统 curl 却是 200）。这里绕过 HttpOverrides 取裸客户端。
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse(
        endpoint,
      ).replace(queryParameters: {'name': host, 'type': 'A'});
      final request = await client.getUrl(uri).timeout(_dohTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(_dohTimeout);
      if (response.statusCode != 200) {
        await response.drain<void>();
        return const [];
      }
      final body = await utf8.decodeStream(response).timeout(_dohTimeout);
      final json = jsonDecode(body);
      if (json is! Map) return const [];
      final answers = json['Answer'];
      if (answers is! List) return const [];
      final result = <String>[];
      for (final answer in answers) {
        if (answer is! Map) continue;
        // type 1 = A；CNAME 等其它类型跳过。
        if (answer['type'] != 1) continue;
        final data = answer['data'];
        if (data is String && isIPv4(data)) result.add(data);
      }
      return result;
    } on Object catch (e) {
      AppLogger.d(LogTag.cdnProxy, 'doh $endpoint failed: $e');
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<String>> queryOne(String server, String host) async {
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final id = Random().nextInt(0x10000);
      final completer = Completer<Uint8List?>();
      // send 失败（无网络路由时 errno 101）在 Dart 里走 socket 的 stream
      // error 通道而不是同步抛出；必须监听 onError，否则会变成 zone 级
      // 未捕获异常（真机日志实测）。
      sub = socket.listen(
        (event) {
          if (event != RawSocketEvent.read || completer.isCompleted) return;
          final datagram = socket?.receive();
          if (datagram == null) return;
          final data = datagram.data;
          if (data.length < 12) return;
          if (((data[0] << 8) | data[1]) != id) return;
          completer.complete(data);
        },
        onError: (Object _) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );
      socket.send(buildDnsQueryA(id, host), InternetAddress(server), 53);
      final data = await completer.future.timeout(
        _dnsTimeout,
        onTimeout: () => null,
      );
      return data == null ? const [] : parseDnsAResponse(data);
    } on Object {
      return const [];
    } finally {
      await sub?.cancel();
      socket?.close();
    }
  }

  /// 并行 TCP 探测（握手 RTT），返回最快的 IP；全部失败返回 null。
  Future<String?> fastest(Iterable<String> ips, int port) async {
    final results = await Future.wait(
      ips.map((ip) async {
        final watch = Stopwatch()..start();
        Socket? socket;
        try {
          socket = await Socket.connect(ip, port, timeout: _probeTimeout);
          watch.stop();
          return (ip, watch.elapsedMicroseconds);
        } on Object {
          return (ip, -1);
        } finally {
          socket?.destroy();
        }
      }),
    );
    final valid = results.where((r) => r.$2 >= 0).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return valid.isEmpty ? null : valid.first.$1;
  }
}
