/// CDN 选路状态：每个 `host:port` 的优选结果、劣化/失败记录、
/// 系统 DNS 声明与解析候选缓存。纯内存状态，无 IO，便于单测。
///
/// 所有操作按 `host:port` 键隔离：切换一路播放只影响当前域名，
/// 不会清掉其他域名（图片预取/后台任务）的解析策略。
class CdnRoutingPolicy {
  static const Duration cacheTtl = Duration(minutes: 10);
  static const Duration stallWindow = Duration(seconds: 60);
  static const int stallLimit = 3;
  static const Duration stallCooldown = Duration(minutes: 2);
  static const int failLimit = 2;
  static const Duration failTtl = Duration(seconds: 30);
  static const Duration resolveTtl = Duration(minutes: 3);
  static const Duration negativeTtl = Duration(seconds: 30);

  final Map<String, _Choice> _cache = {};
  final Map<String, _StallSignal> _stalls = {};
  final Map<String, String> _avoid = {};
  final Set<String> _systemDns = {};
  final Map<String, _FailStreak> _failStreak = {};
  final Map<String, _CandidateSet> _resolved = {};
  final Map<String, Future<Set<String>>> _resolving = {};

  String? cachedIp(String key, DateTime now) {
    final cached = _cache[key];
    if (cached == null || now.difference(cached.at) >= cacheTtl) return null;
    return cached.ip;
  }

  bool hasCachedIp(String key) => _cache.containsKey(key);

  String? ipOf(String key) => _cache[key]?.ip;

  void cacheChoice(String key, String ip, DateTime now) {
    _cache[key] = _Choice(ip, now);
    _avoid.remove(key);
  }

  void removeChoice(String key) => _cache.remove(key);

  String? avoidIp(String key) => _avoid[key];

  void setAvoid(String key, String ip) => _avoid[key] = ip;

  void removeAvoid(String key) => _avoid.remove(key);

  bool isSystemDns(String key) => _systemDns.contains(key);

  /// 设置/取消某个播放地址的系统 DNS 策略；只动当前 `host:port` 键。
  ///
  /// 声明系统 DNS 时作废该键已有的优选/劣化记录；取消时仅移除该键，
  /// 其他域名的策略保持原样（全局 clear 会误伤并行请求）。
  void setSystemDns(String key, {required bool enabled}) {
    if (enabled) {
      _systemDns.add(key);
      _cache.remove(key);
      _avoid.remove(key);
    } else {
      _systemDns.remove(key);
    }
  }

  void removeSystemDns(String key) => _systemDns.remove(key);

  bool isFastFailing(String host, DateTime now) {
    final streak = _failStreak[host];
    if (streak == null) return false;
    if (now.difference(streak.at) > failTtl) {
      _failStreak.remove(host);
      return false;
    }
    return streak.count >= failLimit;
  }

  void noteFailure(String host, DateTime now) {
    final prev = _failStreak[host];
    final count = (prev == null || now.difference(prev.at) > failTtl)
        ? 1
        : prev.count + 1;
    _failStreak[host] = _FailStreak(count, now);
  }

  void clearFailure(String host) => _failStreak.remove(host);

  /// 记录一次播放卡顿。返回是否达到换节点阈值（并清缓存、标劣化）。
  ({int count, String? bad, bool reselect}) noteStall(
    String key,
    DateTime now,
  ) {
    final prev = _stalls[key];
    if (prev != null &&
        prev.lastRetry != null &&
        now.difference(prev.lastRetry!) < stallCooldown) {
      return (count: prev.count, bad: null, reselect: false);
    }
    final count = (prev == null || now.difference(prev.at) > stallWindow)
        ? 1
        : prev.count + 1;
    if (count < stallLimit) {
      _stalls[key] = _StallSignal(count, now, prev?.lastRetry);
      return (count: count, bad: null, reselect: false);
    }
    final bad = _cache[key]?.ip;
    _stalls[key] = _StallSignal(0, now, now);
    _cache.remove(key);
    if (bad != null) _avoid[key] = bad;
    return (count: count, bad: bad, reselect: true);
  }

  Set<String>? cachedCandidates(String key, DateTime now) {
    final cached = _resolved[key];
    if (cached == null) return null;
    final ttl = cached.ips.isEmpty ? negativeTtl : resolveTtl;
    if (now.difference(cached.at) < ttl) return cached.ips;
    return null;
  }

  void cacheCandidates(String key, Set<String> ips, DateTime now) {
    _resolved[key] = _CandidateSet(ips, now);
  }

  Future<Set<String>>? pendingResolve(String key) => _resolving[key];

  Future<Set<String>> trackResolve(
    String key,
    Future<Set<String>> Function() run,
  ) {
    return _resolving[key] ??= () async {
      try {
        return await run();
      } finally {
        _resolving.remove(key);
      }
    }();
  }
}

class _Choice {
  const _Choice(this.ip, this.at);

  final String ip;
  final DateTime at;
}

class _FailStreak {
  const _FailStreak(this.count, this.at);

  final int count;
  final DateTime at;
}

class _StallSignal {
  const _StallSignal(this.count, this.at, this.lastRetry);

  final int count;
  final DateTime at;
  final DateTime? lastRetry;
}

class _CandidateSet {
  const _CandidateSet(this.ips, this.at);

  final Set<String> ips;
  final DateTime at;
}
