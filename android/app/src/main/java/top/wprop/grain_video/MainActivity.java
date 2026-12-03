package top.wprop.grain_video;

import android.media.AudioManager;
import android.os.Bundle;

import androidx.core.view.WindowCompat;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    /// 系统媒体音量通道：播放页音量手势直接调系统媒体音量（用户要求
    /// 音量手势作用到系统级别），退出/切后台由 Dart 侧恢复初始值。
    private static final String VOLUME_CHANNEL = "top.wprop.grain_video/volume";

    private AudioManager audioManager;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // Android 15+ 忽略 statusBarColor，页面须自行铺到状态栏下方。
        // 个别真机（如 Android 17）仍按旧版「状态栏不覆盖内容」布局运行，
        // 此时 Flutter 侧 MediaQuery.padding.top 为 0，播放页黑条画不出来。
        // 在原生侧显式关闭 decorFits，保证窗口始终边到边、insets 正常下发。
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
    }

    @Override
    public void configureFlutterEngine(FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        audioManager = (AudioManager) getSystemService(AUDIO_SERVICE);
        new MethodChannel(
                flutterEngine.getDartExecutor().getBinaryMessenger(),
                VOLUME_CHANNEL
        ).setMethodCallHandler((call, result) -> {
            if (audioManager == null) {
                result.error("no_audio", "AudioManager unavailable", null);
                return;
            }
            switch (call.method) {
                case "getVolume": {
                    final int max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
                    final int current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC);
                    result.success(max > 0 ? (double) current / (double) max : 0.0);
                    break;
                }
                case "setVolume": {
                    final Double value = call.argument("value");
                    if (value == null) {
                        result.error("bad_args", "missing value", null);
                        return;
                    }
                    final int max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
                    final int index = (int) Math.round(value * max);
                    audioManager.setStreamVolume(
                            AudioManager.STREAM_MUSIC,
                            Math.max(0, Math.min(max, index)),
                            0
                    );
                    result.success(null);
                    break;
                }
                default:
                    result.notImplemented();
                    break;
            }
        });
    }
}
