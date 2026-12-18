import 'dart:io';

import 'package:flutter/services.dart';

/// 问题反馈的平台能力（Android 原生通道 `top.wprop.grain_video/feedback`）：
/// - [getDeviceInfo]：设备型号 / 系统版本（诊断信息）；
/// - [pickImages]：调系统文件选择器挑图，拷贝到应用缓存后返回本地路径；
/// - [copyImagesToClipboard]：把截图内容 URI 放入剪贴板（GitHub 反馈页粘贴上传）。
///
/// 非 Android 平台无原生通道：设备信息回退到 Dart 侧系统信息，
/// 选图返回 null（调用方提示不支持），剪贴板返回 false。
abstract final class FeedbackPlatform {
  static const MethodChannel _channel = MethodChannel(
    'top.wprop.grain_video/feedback',
  );

  /// 设备型号与系统版本；无原生通道时回退为系统名 / 系统版本串。
  static Future<({String model, String os})> getDeviceInfo() async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'getDeviceInfo',
      );
      if (map != null) {
        return (model: '${map['model'] ?? ''}', os: '${map['os'] ?? ''}');
      }
    } on Object {
      // 测试 / 桌面平台无通道：走 Dart 回退。
    }
    return (
      model: Platform.operatingSystem,
      os: Platform.operatingSystemVersion,
    );
  }

  /// 打开系统文件选择器（图片多选，仅 JPG/PNG、单张 ≤ 5MB）。
  /// 返回缓存目录里的有效路径与被跳过的文件数；用户取消返回空列表；
  /// 不可用 / 失败返回 null。
  static Future<({List<String> paths, int skipped})?> pickImages({
    required int maxCount,
  }) async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'pickImages',
        {'max': maxCount},
      );
      if (map == null) return null;
      final raw = map['paths'];
      return (
        paths: [
          if (raw is List)
            for (final p in raw)
              if (p is String) p,
        ],
        skipped: (map['skipped'] as num?)?.toInt() ?? 0,
      );
    } on Object {
      return null;
    }
  }

  /// 把截图文件以内容 URI 放入剪贴板；成功返回 true。
  static Future<bool> copyImagesToClipboard(List<String> paths) async {
    try {
      final ok = await _channel.invokeMethod<bool>('copyImagesToClipboard', {
        'paths': paths,
      });
      return ok ?? false;
    } on Object {
      return false;
    }
  }
}
