import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:grain_video/core/routes.dart';

/// 本地下载完成通知（Android 限定；桌面端/失败静默跳过）。
///
/// 长任务下完用户不一定守在下载页——系统通知一条「下载完成」，
/// 点击直接打开该集的本地播放页。Android 13+ 需 POST_NOTIFICATIONS
/// 运行时权限，在首次入队下载时请求（不在启动时骚扰）。
abstract final class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static var _initialized = false;

  /// 通知点击处理器，由页面壳注册为当前 GoRouter 的 push。
  /// 冷启动时回调尚未注册，payload 会先暂存，注册后立即补发。
  static void Function(String location)? _onOpenDownload;
  static String? _pendingPayload;

  static bool get _supported =>
      !kIsWeb && Platform.isAndroid; // 通知仅 Android 有意义

  /// 注册通知点击处理；若有冷启动暂存的通知，注册后立即消费。
  static void registerDownloadHandler(void Function(String location) handler) {
    _onOpenDownload = handler;
    final pending = _pendingPayload;
    if (pending == null) return;
    _pendingPayload = null;
    handler(locationForPayload(pending));
  }

  /// 下载任务参数 → 播放页地址；参数经 Uri 统一编码，本地路径安全透传。
  static String locationForPayload(String payload) =>
      payload.isEmpty ? '' : '${AppRoutes.player}?$payload';

  static void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    final handler = _onOpenDownload;
    if (handler == null) {
      _pendingPayload = payload;
      return;
    }
    handler(locationForPayload(payload));
  }

  static Future<void> init() async {
    if (!_supported || _initialized) return;
    try {
      const channel = AndroidNotificationChannel(
        'downloads',
        '下载',
        description: '下载完成通知',
        importance: Importance.defaultImportance,
      );
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) {
          if (response.notificationResponseType ==
              NotificationResponseType.selectedNotification) {
            _openPayload(response.payload);
          }
        },
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
      _initialized = true;

      // 冷启动：用户点通知拉起进程时，initialize 的点击回调不会补发，
      // 需主动读取 launch details，等页面壳注册处理器后再消费。
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _openPayload(launch!.notificationResponse?.payload);
      }
    } on Object {
      // 初始化失败：通知不可用，下载功能不受影响。
    }
  }

  /// 首次入队时请求通知权限（Android 13+；低版本无此方法调用也无害）。
  static Future<void> requestPermissionIfNeeded() async {
    if (!_supported) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } on Object {
      // 权限请求失败静默：通知不显示而已。
    }
  }

  /// 下载完成通知（id 用下载任务 id，同任务重下覆盖旧通知）。
  /// [openParams] 为播放页 query 参数（ep/src/title/bangumi/cover）。
  static Future<void> showDownloadDone(
    int id,
    String title, {
    Map<String, String> openParams = const {},
  }) async {
    if (!_supported || !_initialized) return;
    try {
      await _plugin.show(
        id,
        '下载完成',
        title,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'downloads',
            '下载',
            channelDescription: '下载完成通知',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
        payload: openParams.isEmpty
            ? null
            : Uri(queryParameters: openParams).query,
      );
    } on Object {
      // 通知失败静默。
    }
  }
}
