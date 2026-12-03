package top.wprop.grain_video;

import android.os.Bundle;

import androidx.core.view.WindowCompat;

import io.flutter.embedding.android.FlutterActivity;

public class MainActivity extends FlutterActivity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // Android 15+ 忽略 statusBarColor，页面须自行铺到状态栏下方。
        // 个别真机（如 Android 17）仍按旧版「状态栏不覆盖内容」布局运行，
        // 此时 Flutter 侧 MediaQuery.padding.top 为 0，播放页黑条画不出来。
        // 在原生侧显式关闭 decorFits，保证窗口始终边到边、insets 正常下发。
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
    }
}
