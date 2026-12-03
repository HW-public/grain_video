/// 播放页音量/亮度手势会话标记。
///
/// 手势在 [PlayerGestures] 里改系统音量/亮度，恢复逻辑在播放页生命周期里；
/// 只有本次会话真的用手势调过，退出/切后台时才写回初始值——避免覆盖用户
/// 用硬件音量键或其它 App 做的调整。
abstract final class PlayerAvSession {
  static bool volumeTouched = false;
  static bool brightnessTouched = false;

  static void reset() {
    volumeTouched = false;
    brightnessTouched = false;
  }
}
