import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// 本地下载完成通知（Android 限定；桌面端/失败静默跳过）。
///
/// 长任务下完用户不一定守在下载页——系统通知一条「下载完成」，
/// 点击回到应用。Android 13+ 需 POST_NOTIFICATIONS 运行时权限，
/// 在首次入队下载时请求（不在启动时骚扰）。
abstract final class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static var _initialized = false;

  static bool get _supported =>
      !kIsWeb && Platform.isAndroid; // 通知仅 Android 有意义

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
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
      _initialized = true;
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
  static Future<void> showDownloadDone(int id, String title) async {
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
      );
    } on Object {
      // 通知失败静默。
    }
  }
}
