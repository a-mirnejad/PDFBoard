package io.github.a_mirnejad.pdfboard;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Insets;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaMuxer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.util.Base64;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.PermissionRequest;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.window.OnBackInvokedDispatcher;

import org.json.JSONObject;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.util.Collections;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/** Shows the web app from the APK and gives it what a page cannot do alone: the gallery, full screen, files from other apps. */
public final class MainActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net"; // reserved by Android for pages inside an app
    private static final String HOME = "https://" + HOST + "/";
    private static final int PICK = 1, MIC = 2;

    private FrameLayout frame;
    private WebView web;
    private boolean full, loaded;
    private ValueCallback<Uri[]> picking;
    private PermissionRequest asking;
    private Uri waiting;
    private final Map<String, Uri> incoming = new ConcurrentHashMap<>();

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG);
        frame = new FrameLayout(this);
        frame.setBackgroundColor(getColor(R.color.back));
        setContentView(frame);
        if (Build.VERSION.SDK_INT >= 30) getWindow().setDecorFitsSystemWindows(false);
        frame.setOnApplyWindowInsetsListener((view, insets) -> {
            pad(insets);
            return Build.VERSION.SDK_INT >= 30 ? WindowInsets.CONSUMED : insets.consumeSystemWindowInsets();
        });
        for (File old : saveDir().listFiles()) old.delete(); // left behind if a save was cut short
        makeWeb();
        if (Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
        if (state == null) take(getIntent());
    }

    private void makeWeb() {
        loaded = false;
        web = new PenWebView(this);
        web.setBackgroundColor(Color.TRANSPARENT);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.setHapticFeedbackEnabled(false);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setTextZoom(100);
        s.setSupportZoom(false);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        web.addJavascriptInterface(new Services(), "BoardApp");
        web.setWebViewClient(new Pages());
        web.setWebChromeClient(new Chrome());
        frame.addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        web.loadUrl(HOME);
    }

    /** Hands stylus samples to the page at once instead of once per screen frame. */
    private static final class PenWebView extends WebView {
        PenWebView(Context c) { super(c); }

        @Override
        public boolean onTouchEvent(MotionEvent e) {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN && e.getToolType(0) != MotionEvent.TOOL_TYPE_FINGER) requestUnbufferedDispatch(e);
            return super.onTouchEvent(e);
        }
    }

    // ---------- bars ----------

    private void pad(WindowInsets in) {
        if (full) {
            frame.setPadding(0, 0, 0, 0);
        } else if (Build.VERSION.SDK_INT >= 30) {
            Insets i = in.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            frame.setPadding(i.left, i.top, i.right, i.bottom);
        } else {
            frame.setPadding(in.getSystemWindowInsetLeft(), in.getSystemWindowInsetTop(), in.getSystemWindowInsetRight(), in.getSystemWindowInsetBottom());
        }
    }

    @SuppressWarnings("deprecation")
    private void showBars() {
        boolean night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        View decor = getWindow().getDecorView();
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = decor.getWindowInsetsController();
            if (c == null) return;
            int light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            c.setSystemBarsAppearance(night ? 0 : light, light);
            c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            if (full) c.hide(WindowInsets.Type.systemBars()); else c.show(WindowInsets.Type.systemBars());
        } else {
            int f = View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
            if (!night) f |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            if (full) f |= View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY;
            decor.setSystemUiVisibility(f);
        }
        if (Build.VERSION.SDK_INT < 35) {
            getWindow().setStatusBarColor(Color.TRANSPARENT);
            getWindow().setNavigationBarColor(Color.TRANSPARENT);
        }
        frame.requestApplyInsets();
    }

    @Override
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) showBars();
    }

    private void back() {
        web.evaluateJavascript("window.boardBack?.()", done -> { if (!"true".equals(done)) moveTaskToBack(true); });
    }

    /** Before Android 13. Later versions use the callback set in onCreate; an app made for Android 16 is no longer asked here. */
    @SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() {
        back();
    }

    // ---------- the page ----------

    private final class Pages extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            Uri url = request.getUrl();
            if (!HOST.equals(url.getHost())) return null;
            String path = url.getPath() == null || url.getPath().equals("/") ? "index.html" : url.getPath().substring(1);
            try {
                if (path.startsWith("incoming/")) {
                    Uri file = incoming.get(path.substring(9));
                    if (file != null) return answer(200, "application/pdf", getContentResolver().openInputStream(file));
                } else {
                    return answer(200, type(path), getAssets().open(path));
                }
            } catch (Exception ignored) { }
            return answer(404, "text/plain", new ByteArrayInputStream(new byte[0]));
        }

        private WebResourceResponse answer(int code, String type, InputStream body) {
            return new WebResourceResponse(type, type.startsWith("text/") || type.endsWith("json") ? "utf-8" : null, code,
                    code == 200 ? "OK" : "Not Found", Collections.singletonMap("Cache-Control", "no-store"), body);
        }

        private String type(String path) {
            switch (path.substring(path.lastIndexOf('.') + 1)) {
                case "html": return "text/html";
                case "js": return "text/javascript";
                case "json": return "application/json";
                case "png": return "image/png";
                case "ico": return "image/x-icon";
                case "woff2": return "font/woff2";
                default: return "application/octet-stream";
            }
        }

        /** Nothing but the app's own page is ever shown here. */
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            return !HOST.equals(request.getUrl().getHost());
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            loaded = true;
            showBars();
            if (waiting != null) { Uri w = waiting; waiting = null; open(w); }
        }

        @Override
        public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            frame.removeAllViews();
            view.destroy();
            full = false;
            makeWeb(); // the document itself is safe in storage
            return true;
        }
    }

    private final class Chrome extends WebChromeClient {
        /** Without this, a video shows Android's grey play picture before it starts. */
        @Override
        public Bitmap getDefaultVideoPoster() {
            return Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888);
        }

        @Override
        public void onPermissionRequest(PermissionRequest request) {
            runOnUiThread(() -> {
                boolean sound = java.util.Arrays.asList(request.getResources()).contains(PermissionRequest.RESOURCE_AUDIO_CAPTURE);
                if (!sound || !HOST.equals(request.getOrigin().getHost())) { request.deny(); return; }
                if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                    request.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE});
                } else {
                    asking = request;
                    requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, MIC);
                }
            });
        }

        @Override
        public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> done, FileChooserParams params) {
            if (picking != null) picking.onReceiveValue(null);
            picking = done;
            try {
                startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/pdf"), PICK);
            } catch (ActivityNotFoundException e) {
                picking = null;
                return false;
            }
            return true;
        }
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] names, int[] results) {
        if (code != MIC || asking == null) return;
        if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) asking.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE});
        else asking.deny();
        asking = null;
    }

    @Override
    protected void onActivityResult(int code, int result, Intent data) {
        if (code != PICK || picking == null) return;
        Uri file = result == RESULT_OK && data != null ? data.getData() : null;
        picking.onReceiveValue(file == null ? null : new Uri[]{file});
        picking = null;
    }

    // ---------- a PDF from another app ----------

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        take(intent);
    }

    @SuppressWarnings("deprecation")
    private void take(Intent intent) {
        Uri file = Intent.ACTION_VIEW.equals(intent.getAction()) ? intent.getData()
                : Intent.ACTION_SEND.equals(intent.getAction()) ? (Uri) intent.getParcelableExtra(Intent.EXTRA_STREAM) : null;
        // Only files another app offers. A file: address could point into this app's own storage.
        if (file == null || !"content".equals(file.getScheme())) return;
        if (loaded) open(file); else waiting = file;
    }

    private void open(Uri file) {
        String name = "Document.pdf", id = UUID.randomUUID().toString();
        try (Cursor c = getContentResolver().query(file, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst() && c.getString(0) != null) name = c.getString(0);
        } catch (Exception ignored) { }
        incoming.clear();
        incoming.put(id, file);
        web.evaluateJavascript("window.boardOpen(" + JSONObject.quote(name) + "," + JSONObject.quote("/incoming/" + id) + ")", null);
    }

    // ---------- services for the page ----------

    private File saveDir() {
        File d = new File(getCacheDir(), "saving");
        d.mkdirs();
        return d;
    }

    private final class Services {
        private final Map<String, String[]> saving = new ConcurrentHashMap<>();

        @JavascriptInterface
        public String call(String op, String json) throws Exception {
            JSONObject a = new JSONObject(json);
            switch (op) {
                case "begin": {
                    String id = UUID.randomUUID().toString();
                    saving.put(id, new String[]{a.getString("name"), a.getString("type")});
                    return new JSONObject().put("id", id).toString();
                }
                case "part":
                    if (!saving.containsKey(a.getString("id"))) throw new IllegalStateException();
                    try (OutputStream o = new FileOutputStream(new File(saveDir(), a.getString("id")), true)) {
                        o.write(Base64.decode(a.getString("data"), Base64.DEFAULT));
                    }
                    return "true";
                case "end": {
                    String[] what = saving.remove(a.getString("id"));
                    if (what == null) throw new IllegalStateException();
                    File f = new File(saveDir(), a.getString("id"));
                    try {
                        boolean video = what[1].startsWith("video/");
                        File better = video ? tidy(f, what[1]) : null;
                        try { store(better == null ? f : better, what[0], what[1], video); } finally { if (better != null) better.delete(); }
                        return new JSONObject().put("ok", true).put("note", video ? "" : "Saved in Downloads, folder PDF Board.").toString();
                    } catch (Exception e) {
                        return new JSONObject().put("ok", false).put("note", "Not saved. Is there enough free space?").toString();
                    } finally {
                        f.delete();
                    }
                }
                case "full": {
                    boolean on = a.getBoolean("on");
                    runOnUiThread(() -> { if (full != on) { full = on; showBars(); } });
                    return "true";
                }
                case "bars": {
                    int color = Color.parseColor(a.getString("color"));
                    runOnUiThread(() -> frame.setBackgroundColor(color));
                    return "true";
                }
                case "awake": {
                    boolean on = a.getBoolean("on");
                    runOnUiThread(() -> {
                        if (on) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                        else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    });
                    return "true";
                }
                default: return "null";
            }
        }

        /** A recording made live has no length or index in it. Written again, without encoding, it can be searched in the gallery. */
        private File tidy(File from, String type) {
            File to = new File(from.getPath() + ".tidy");
            MediaExtractor in = new MediaExtractor();
            MediaMuxer out = null;
            try {
                in.setDataSource(from.getPath());
                out = new MediaMuxer(to.getPath(), type.contains("webm") ? MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM : MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
                for (int i = 0; i < in.getTrackCount(); i++) {
                    out.addTrack(in.getTrackFormat(i));
                    in.selectTrack(i);
                }
                out.start();
                ByteBuffer data = ByteBuffer.allocateDirect(8 << 20);
                MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
                for (int n; (n = in.readSampleData(data, 0)) >= 0; in.advance()) {
                    info.set(0, n, in.getSampleTime(), (in.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_SYNC) != 0 ? MediaCodec.BUFFER_FLAG_KEY_FRAME : 0);
                    out.writeSampleData(in.getSampleTrackIndex(), data, info);
                }
                out.stop();
                out.release();
                return to;
            } catch (Exception e) { // the original is still good
                android.util.Log.w("pdfboard", "tidy", e);
                try { if (out != null) out.release(); } catch (Exception ignored) { }
                to.delete();
                return null;
            } finally {
                in.release();
            }
        }

        private void store(File from, String name, String type, boolean video) throws Exception {
            Uri table = video ? MediaStore.Video.Media.EXTERNAL_CONTENT_URI : MediaStore.Downloads.EXTERNAL_CONTENT_URI;
            ContentValues v = new ContentValues();
            v.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            v.put(MediaStore.MediaColumns.MIME_TYPE, type);
            v.put(MediaStore.MediaColumns.RELATIVE_PATH, (video ? "Movies" : "Download") + "/PDF Board");
            v.put(MediaStore.MediaColumns.IS_PENDING, 1);
            Uri row = getContentResolver().insert(table, v);
            if (row == null) throw new IllegalStateException();
            try (InputStream i = new FileInputStream(from); OutputStream o = getContentResolver().openOutputStream(row)) {
                byte[] b = new byte[1 << 16];
                for (int n; (n = i.read(b)) > 0; ) o.write(b, 0, n);
            } catch (Exception e) {
                getContentResolver().delete(row, null, null);
                throw e;
            }
            v.clear();
            v.put(MediaStore.MediaColumns.IS_PENDING, 0);
            getContentResolver().update(row, v, null, null);
        }
    }
}
