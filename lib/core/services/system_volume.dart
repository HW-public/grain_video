import 'package:flutter/services.dart';

/// 系统媒体音量（Android AudioManager，原生通道）。
///
/// 播放页音量手势按用户要求直接作用到系统媒体音量，退出/切后台再由
/// Dart 侧恢复初始值。非 Android 平台无此通道：get 返回 null、set 返回
/// false，调用方回退到播放器内部音量。
abstract final class SystemVolume {
  static const _channel = MethodChannel('top.wprop.grain_video/volume');

  /// 当前系统媒体音量（0..1）；不可用时返回 null。
  static Future<double?> get() async {
    try {
      return await _channel.invokeMethod<double>('getVolume');
    } on Object {
      return null;
    }
  }

  /// 设置系统媒体音量（0..1）；成功返回 true。
  static Future<bool> set(double value) async {
    try {
      await _channel.invokeMethod<void>('setVolume', {
        'value': value.clamp(0.0, 1.0),
      });
      return true;
    } on Object {
      return false;
    }
  }
}
