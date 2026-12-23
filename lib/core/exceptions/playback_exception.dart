part of 'app_exception.dart';

/// 播放类：mpv 起播/解码失败。
final class PlaybackException extends AppException {
  const PlaybackException(super.message, [super.cause]);
}
