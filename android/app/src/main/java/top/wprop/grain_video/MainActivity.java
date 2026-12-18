package top.wprop.grain_video;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.media.AudioManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;

import androidx.core.content.FileProvider;
import androidx.core.view.WindowCompat;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

public class MainActivity extends FlutterActivity {
    /// 系统媒体音量通道：播放页音量手势直接调系统媒体音量（用户要求
    /// 音量手势作用到系统级别），退出/切后台由 Dart 侧恢复初始值。
    private static final String VOLUME_CHANNEL = "top.wprop.grain_video/volume";

    /// 问题反馈通道：设备型号/系统版本（诊断信息）、系统选图、截图放剪贴板。
    private static final String FEEDBACK_CHANNEL = "top.wprop.grain_video/feedback";
    private static final int REQ_PICK_IMAGES = 4107;
    private static final long MAX_IMAGE_BYTES = 5L * 1024 * 1024;

    private AudioManager audioManager;
    private MethodChannel.Result pendingPickResult;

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
        new MethodChannel(
                flutterEngine.getDartExecutor().getBinaryMessenger(),
                FEEDBACK_CHANNEL
        ).setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "getDeviceInfo": {
                    result.success(deviceInfo());
                    break;
                }
                case "pickImages": {
                    final Integer max = call.argument("max");
                    pickImages(max == null ? 3 : max, result);
                    break;
                }
                case "copyImagesToClipboard": {
                    final List<String> paths = call.argument("paths");
                    result.success(copyImagesToClipboard(paths));
                    break;
                }
                default:
                    result.notImplemented();
                    break;
            }
        });
    }

    private java.util.Map<String, Object> deviceInfo() {
        final java.util.Map<String, Object> info = new java.util.HashMap<>();
        info.put("model", Build.MANUFACTURER + " " + Build.MODEL);
        info.put("os", "Android " + Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + ")");
        return info;
    }

    /// 系统文件选择器（仅图片、多选）；回包拷贝到 cache/feedback_shots 并校验
    /// 扩展名 JPG/PNG 与单张 ≤ 5MB，返回本地绝对路径（超限/非图片的条目被跳过）。
    private void pickImages(int max, MethodChannel.Result result) {
        if (pendingPickResult != null) {
            result.error("busy", "Another picker is already open", null);
            return;
        }
        final Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("image/*");
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/jpeg", "image/png"});
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, max > 1);
        try {
            pendingPickResult = result;
            startActivityForResult(Intent.createChooser(intent, null), REQ_PICK_IMAGES);
        } catch (Exception e) {
            pendingPickResult = null;
            result.error("pick_failed", e.getMessage(), null);
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode == REQ_PICK_IMAGES && pendingPickResult != null) {
            final MethodChannel.Result result = pendingPickResult;
            pendingPickResult = null;
            final java.util.Map<String, Object> out = new java.util.HashMap<>();
            final List<String> savedPaths = new ArrayList<>();
            out.put("paths", savedPaths);
            out.put("skipped", 0);
            if (resultCode != Activity.RESULT_OK || data == null) {
                result.success(out);
                return;
            }
            final List<Uri> uris = new ArrayList<>();
            final ClipData clip = data.getClipData();
            if (clip != null) {
                for (int i = 0; i < clip.getItemCount(); i++) {
                    final Uri uri = clip.getItemAt(i).getUri();
                    if (uri != null) uris.add(uri);
                }
            } else if (data.getData() != null) {
                uris.add(data.getData());
            }
            int skipped = 0;
            final File dir = new File(getCacheDir(), "feedback_shots");
            dir.mkdirs();
            for (Uri uri : uris) {
                final String saved = copyPickedImage(uri, dir);
                if (saved != null) {
                    savedPaths.add(saved);
                } else {
                    skipped++;
                }
            }
            out.put("skipped", skipped);
            result.success(out);
            return;
        }
        super.onActivityResult(requestCode, resultCode, data);
    }

    private String copyPickedImage(Uri uri, File dir) {
        final String mime = getContentResolver().getType(uri);
        if (mime != null && !mime.equals("image/jpeg") && !mime.equals("image/png")) {
            return null;
        }
        String ext = mime == null ? null : MimeTypeMap.getSingleton().getExtensionFromMimeType(mime);
        String name = null;
        long size = -1;
        try (Cursor c = getContentResolver().query(uri, null, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                final int nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                final int sizeIdx = c.getColumnIndex(OpenableColumns.SIZE);
                if (nameIdx >= 0) name = c.getString(nameIdx);
                if (sizeIdx >= 0 && !c.isNull(sizeIdx)) size = c.getLong(sizeIdx);
            }
        } catch (Exception ignored) {
            // 查询失败不影响拷贝，按流字节数校验大小。
        }
        if (ext == null && name != null) {
            final int dot = name.lastIndexOf('.');
            if (dot >= 0) {
                final String lower = name.substring(dot + 1).toLowerCase();
                if (lower.equals("jpg") || lower.equals("jpeg")) ext = "jpg";
                else if (lower.equals("png")) ext = "png";
            }
        }
        if (ext == null) return null;
        if (size > MAX_IMAGE_BYTES) return null;
        final File target = new File(dir, UUID.randomUUID().toString() + "." + ext);
        long total = 0;
        boolean tooLarge = false;
        try (InputStream in = getContentResolver().openInputStream(uri);
             FileOutputStream out = new FileOutputStream(target)) {
            if (in == null) return null;
            final byte[] buf = new byte[16 * 1024];
            int n;
            while ((n = in.read(buf)) > 0) {
                total += n;
                if (total > MAX_IMAGE_BYTES) {
                    tooLarge = true;
                    break;
                }
                out.write(buf, 0, n);
            }
        } catch (Exception e) {
            target.delete();
            return null;
        }
        if (tooLarge) {
            target.delete();
            return null;
        }
        return target.getAbsolutePath();
    }

    /// 把截图写成 content:// URI（FileProvider）放进剪贴板，
    /// 用户切到浏览器 GitHub 反馈页可直接粘贴成图片附件。
    private boolean copyImagesToClipboard(List<String> paths) {
        if (paths == null || paths.isEmpty()) return false;
        final ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm == null) return false;
        final ClipData clip = ClipData.newUri(getContentResolver(), "screenshots", uriFor(paths.get(0)));
        for (int i = 1; i < paths.size(); i++) {
            clip.addItem(new ClipData.Item(uriFor(paths.get(i))));
        }
        cm.setPrimaryClip(clip);
        return true;
    }

    private Uri uriFor(String path) {
        final File file = new File(path);
        return FileProvider.getUriForFile(this, getPackageName() + ".fileprovider", file);
    }
}
