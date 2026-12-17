import os
import re
import shutil
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
ANDROID_DIR = BASE_DIR / "android"
ICONS_SRC = BASE_DIR / "icons"

REMINDER_RECEIVER_JAVA = r"""package id.my.nutrifresh.staff;

import android.app.AlarmManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import androidx.core.app.NotificationCompat;
import java.util.Calendar;
import org.json.JSONArray;
import org.json.JSONObject;

public class NfReminderReceiver extends BroadcastReceiver {
    public static final String CH_ID = "nutrifresh_staff_alerts";
    public static final String PREFS = "nf_staff_reminders";
    public static final String ACTION_FIRE = "id.my.nutrifresh.staff.ACTION_REMINDER";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (context == null || intent == null) return;
        String action = intent.getAction();

        if (Intent.ACTION_BOOT_COMPLETED.equals(action) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            rescheduleAllFromPrefs(context);
            return;
        }

        int reqId = intent.getIntExtra("req_id", 1001);
        String title = intent.getStringExtra("title");
        String body = intent.getStringExtra("body");
        boolean daily = intent.getBooleanExtra("daily", false);
        int hour = intent.getIntExtra("hour", -1);
        int minute = intent.getIntExtra("minute", -1);

        showNotification(context, reqId, title != null ? title : "NutriFresh Staff", body != null ? body : "");

        // Jika pengingat harian (Zikir Pagi / Petang), otomatis jadwalkan ulang untuk besok di jam yang sama!
        if (daily && hour >= 0 && minute >= 0) {
            scheduleDailyAlarm(context, reqId, hour, minute, title, body, true);
        }
    }

    public static void showNotification(Context context, int id, String title, String body) {
        try {
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm == null) return;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                NotificationChannel ch = new NotificationChannel(
                    CH_ID,
                    "Pengingat Shift, Dzikir & Antaran",
                    NotificationManager.IMPORTANCE_HIGH
                );
                ch.setDescription("Pengingat keberangkatan shift, zikir pagi/petang, dan antaran kurir NutriFresh");
                ch.enableVibration(true);
                nm.createNotificationChannel(ch);
            }
            Intent launch = new Intent(context, MainActivity.class);
            launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            PendingIntent pi = PendingIntent.getActivity(
                context, id, launch,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
            );
            NotificationCompat.Builder b = new NotificationCompat.Builder(context, CH_ID)
                .setSmallIcon(context.getApplicationInfo().icon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setAutoCancel(true)
                .setContentIntent(pi);
            nm.notify(id, b.build());
        } catch (Exception ignored) {}
    }

    public static void scheduleOneShotAlarm(Context context, int reqId, long triggerAtMillis, String title, String body) {
        try {
            if (triggerAtMillis <= System.currentTimeMillis() + 5000L) return;
            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;
            Intent i = new Intent(context, NfReminderReceiver.class);
            i.setAction(ACTION_FIRE);
            i.putExtra("req_id", reqId);
            i.putExtra("title", title);
            i.putExtra("body", body);
            i.putExtra("daily", false);
            PendingIntent pi = PendingIntent.getBroadcast(
                context, reqId, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
            );
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi);
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi);
            }
        } catch (Exception ignored) {}
    }

    public static void scheduleDailyAlarm(Context context, int reqId, int hour, int minute, String title, String body, boolean forceNextDay) {
        try {
            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;
            Calendar cal = Calendar.getInstance();
            cal.set(Calendar.HOUR_OF_DAY, hour);
            cal.set(Calendar.MINUTE, minute);
            cal.set(Calendar.SECOND, 0);
            cal.set(Calendar.MILLISECOND, 0);
            if (forceNextDay || cal.getTimeInMillis() <= System.currentTimeMillis() + 5000L) {
                cal.add(Calendar.DAY_OF_MONTH, 1);
            }
            Intent i = new Intent(context, NfReminderReceiver.class);
            i.setAction(ACTION_FIRE);
            i.putExtra("req_id", reqId);
            i.putExtra("title", title);
            i.putExtra("body", body);
            i.putExtra("daily", true);
            i.putExtra("hour", hour);
            i.putExtra("minute", minute);
            PendingIntent pi = PendingIntent.getBroadcast(
                context, reqId, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
            );
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cal.getTimeInMillis(), pi);
            } else {
                am.set(AlarmManager.RTC_WAKEUP, cal.getTimeInMillis(), pi);
            }
        } catch (Exception ignored) {}
    }

    public static void cancelAlarm(Context context, int reqId) {
        try {
            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;
            Intent i = new Intent(context, NfReminderReceiver.class);
            i.setAction(ACTION_FIRE);
            PendingIntent pi = PendingIntent.getBroadcast(
                context, reqId, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
            );
            am.cancel(pi);
        } catch (Exception ignored) {}
    }

    public static void saveAndApplyPlan(Context context, String planJson) {
        try {
            SharedPreferences sp = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            // Batalkan alarm shift lama (slot 2000..2030) sebelum menjadwalkan yang baru
            for (int k = 2000; k <= 2030; k++) {
                cancelAlarm(context, k);
            }
            cancelAlarm(context, 1101);
            cancelAlarm(context, 1102);

            sp.edit().putString("plan_json", planJson != null ? planJson : "{}").apply();
            rescheduleAllFromPrefs(context);
        } catch (Exception ignored) {}
    }

    public static void rescheduleAllFromPrefs(Context context) {
        try {
            SharedPreferences sp = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            String raw = sp.getString("plan_json", "");
            if (raw == null || raw.trim().isEmpty()) return;
            JSONObject obj = new JSONObject(raw);

            if (obj.optBoolean("dzikirEnabled", true)) {
                int pagiH = obj.optInt("pagiHour", 6);
                int pagiM = obj.optInt("pagiMin", 0);
                int petangH = obj.optInt("petangHour", 16);
                int petangM = obj.optInt("petangMin", 30);
                scheduleDailyAlarm(
                    context, 1101, pagiH, pagiM,
                    "☀️ Waktunya Dzikir Pagi",
                    "Awali hari penuh berkah. Jangan lupa baca Dzikir Pagi & ceklis di Absensi NutriFresh Staff.",
                    false
                );
                scheduleDailyAlarm(
                    context, 1102, petangH, petangM,
                    "🌆 Waktunya Dzikir Petang",
                    "Luangkan sejenak untuk membaca Dzikir Petang & ceklis di Absensi NutriFresh Staff.",
                    false
                );
            }

            JSONArray shifts = obj.optJSONArray("shifts");
            if (shifts != null) {
                int max = Math.min(shifts.length(), 30);
                for (int i = 0; i < max; i++) {
                    JSONObject s = shifts.optJSONObject(i);
                    if (s == null) continue;
                    long ts = s.optLong("triggerAt", 0L);
                    String title = s.optString("title", "⏰ Persiapan Berangkat Shift");
                    String body = s.optString("body", "Jadwal shift Anda sebentar lagi dimulai.");
                    scheduleOneShotAlarm(context, 2000 + i, ts, title, body);
                }
            }
        } catch (Exception ignored) {}
    }
}
"""

MAIN_ACTIVITY_JAVA = r"""package id.my.nutrifresh.staff;

import android.Manifest;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.webkit.GeolocationPermissions;
import android.webkit.JavascriptInterface;
import android.webkit.PermissionRequest;
import android.webkit.WebView;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebChromeClient;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONObject;

public class MainActivity extends BridgeActivity {
    private static final int REQ_CAM_PERM = 5381;
    private static final int REQ_GEO_PERM = 5382;
    private static final int REQ_NOTIF_PERM = 5383;
    private String pendingOAuthUrl = null;
    private PermissionRequest pendingWebPermReq = null;
    private GeolocationPermissions.Callback pendingGeoCallback = null;
    private String pendingGeoOrigin = null;
    private int notifCounter = 300;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        createNotificationChannel();
        captureOAuthIntent(getIntent());
        setupNativeBridge();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        captureOAuthIntent(intent);
        deliverPendingOAuth();
    }

    @Override
    public void onBackPressed() {
        if (this.bridge != null && this.bridge.getWebView() != null) {
            final WebView wv = this.bridge.getWebView();
            String cur = wv.getUrl();
            if (cur != null && cur.contains("localhost") && !cur.endsWith("/") && !cur.contains("index.html") && !cur.contains("staff.html")) {
                wv.loadUrl("https://localhost/index.html");
                return;
            }
            wv.evaluateJavascript(
                "(function(){return window.__nfHandleHardwareBack ? window.__nfHandleHardwareBack() : 'EXIT';})();",
                val -> {
                    String clean = val != null ? val.replace("\"", "").trim() : "EXIT";
                    if ("EXIT".equals(clean)) {
                        runOnUiThread(() -> MainActivity.super.onBackPressed());
                    }
                }
            );
            return;
        }
        super.onBackPressed();
    }

    private void createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel ch = new NotificationChannel(
                NfReminderReceiver.CH_ID,
                "Pengingat Shift, Dzikir & Antaran",
                NotificationManager.IMPORTANCE_HIGH
            );
            ch.setDescription("Pengingat jadwal shift, zikir pagi/petang, dan antaran kurir NutriFresh");
            ch.enableVibration(true);
            NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
            if (nm != null) nm.createNotificationChannel(ch);
        }
    }

    private void captureOAuthIntent(Intent intent) {
        if (intent == null) return;
        Uri data = intent.getData();
        if (data != null && "id.my.nutrifresh.staff".equalsIgnoreCase(data.getScheme())) {
            pendingOAuthUrl = data.toString();
        }
    }

    private void deliverPendingOAuth() {
        if (pendingOAuthUrl == null || this.bridge == null || this.bridge.getWebView() == null) return;
        final String url = pendingOAuthUrl;
        pendingOAuthUrl = null;
        final String js = "if(window.__nfHandleNativeOAuthUrl){window.__nfHandleNativeOAuthUrl(" + JSONObject.quote(url) + ");}";
        runOnUiThread(() -> {
            WebView wv = this.bridge.getWebView();
            if (wv != null) wv.evaluateJavascript(js, null);
        });
    }

    private void setupNativeBridge() {
        if (this.bridge == null || this.bridge.getWebView() == null) return;
        WebView wv = this.bridge.getWebView();
        wv.getSettings().setMediaPlaybackRequiresUserGesture(false);
        wv.getSettings().setGeolocationEnabled(true);
        wv.addJavascriptInterface(new NfAndroidNativeBridge(), "NfAndroidNative");

        wv.setWebChromeClient(new BridgeWebChromeClient(this.bridge) {
            @Override
            public void onPermissionRequest(final PermissionRequest request) {
                runOnUiThread(() -> {
                    if (ContextCompat.checkSelfPermission(MainActivity.this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                        request.grant(request.getResources());
                    } else {
                        pendingWebPermReq = request;
                        ensureCameraPermission();
                    }
                });
            }

            @Override
            public void onGeolocationPermissionsShowPrompt(final String origin, final GeolocationPermissions.Callback callback) {
                runOnUiThread(() -> {
                    if (hasLocationPermissionInternal()) {
                        callback.invoke(origin, true, false);
                    } else {
                        pendingGeoOrigin = origin;
                        pendingGeoCallback = callback;
                        ensureLocationPermissions();
                    }
                });
            }

            @Override
            public void onProgressChanged(WebView view, int newProgress) {
                super.onProgressChanged(view, newProgress);
                if (newProgress == 100 && pendingOAuthUrl != null) {
                    deliverPendingOAuth();
                }
            }
        });
    }

    private boolean hasLocationPermissionInternal() {
        return ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
            || ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    private boolean hasNotifPermissionInternal() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true;
        return ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
    }

    private void ensureCameraPermission() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(this, new String[]{Manifest.permission.CAMERA}, REQ_CAM_PERM);
        }
    }

    private void ensureLocationPermissions() {
        List<String> need = new ArrayList<>();
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            need.add(Manifest.permission.ACCESS_FINE_LOCATION);
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            need.add(Manifest.permission.ACCESS_COARSE_LOCATION);
        }
        if (!need.isEmpty()) {
            ActivityCompat.requestPermissions(this, need.toArray(new String[0]), REQ_GEO_PERM);
        }
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQ_CAM_PERM && pendingWebPermReq != null) {
            final PermissionRequest req = pendingWebPermReq;
            pendingWebPermReq = null;
            if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                runOnUiThread(() -> req.grant(req.getResources()));
            } else {
                runOnUiThread(req::deny);
            }
        }
        if (requestCode == REQ_GEO_PERM && pendingGeoCallback != null) {
            final GeolocationPermissions.Callback cb = pendingGeoCallback;
            final String orig = pendingGeoOrigin;
            pendingGeoCallback = null;
            pendingGeoOrigin = null;
            boolean ok = hasLocationPermissionInternal();
            runOnUiThread(() -> cb.invoke(orig, ok, false));
        }
    }

    public class NfAndroidNativeBridge {
        @JavascriptInterface
        public boolean hasCameraPermission() {
            return ContextCompat.checkSelfPermission(MainActivity.this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED;
        }

        @JavascriptInterface
        public void requestCameraPermission() {
            runOnUiThread(() -> ensureCameraPermission());
        }

        @JavascriptInterface
        public boolean hasLocationPermission() {
            return hasLocationPermissionInternal();
        }

        @JavascriptInterface
        public void requestLocationPermission() {
            runOnUiThread(() -> ensureLocationPermissions());
        }

        @JavascriptInterface
        public boolean hasNotificationPermission() {
            return hasNotifPermissionInternal();
        }

        @JavascriptInterface
        public void requestNotificationPermission() {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !hasNotifPermissionInternal()) {
                runOnUiThread(() -> ActivityCompat.requestPermissions(
                    MainActivity.this,
                    new String[]{Manifest.permission.POST_NOTIFICATIONS},
                    REQ_NOTIF_PERM
                ));
            }
        }

        @JavascriptInterface
        public void showLocalNotification(String title, String body) {
            if (!hasNotifPermissionInternal()) return;
            runOnUiThread(() -> NfReminderReceiver.showNotification(
                MainActivity.this,
                ++notifCounter,
                title != null ? title : "NutriFresh Staff",
                body != null ? body : ""
            ));
        }

        @JavascriptInterface
        public String syncStaffReminderPlan(String planJson) {
            try {
                NfReminderReceiver.saveAndApplyPlan(MainActivity.this, planJson);
                return "OK";
            } catch (Exception e) {
                return "ERR:" + e.getMessage();
            }
        }

        @JavascriptInterface
        public String startCourierLiveTracking(String orderId, String orderCode, String jwtToken, String supabaseUrl, String anonKey) {
            try {
                if (!hasLocationPermissionInternal()) {
                    runOnUiThread(() -> ensureLocationPermissions());
                    return "ERR:PERMISSION_NEEDED";
                }
                Intent svc = new Intent(MainActivity.this, NfCourierLocationService.class);
                svc.setAction(NfCourierLocationService.ACTION_START);
                svc.putExtra("order_id", orderId != null ? orderId : "");
                svc.putExtra("order_code", orderCode != null ? orderCode : "");
                svc.putExtra("jwt_token", jwtToken != null ? jwtToken : "");
                svc.putExtra("supabase_url", supabaseUrl != null ? supabaseUrl : "");
                svc.putExtra("anon_key", anonKey != null ? anonKey : "");
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    MainActivity.this.startForegroundService(svc);
                } else {
                    MainActivity.this.startService(svc);
                }
                return "OK";
            } catch (Exception e) {
                return "ERR:" + e.getMessage();
            }
        }

        @JavascriptInterface
        public String stopCourierLiveTracking() {
            try {
                Intent svc = new Intent(MainActivity.this, NfCourierLocationService.class);
                svc.setAction(NfCourierLocationService.ACTION_STOP);
                MainActivity.this.startService(svc);
                return "OK";
            } catch (Exception e) {
                try {
                    MainActivity.this.stopService(new Intent(MainActivity.this, NfCourierLocationService.class));
                } catch (Exception ignored) {}
                return "OK";
            }
        }

        @JavascriptInterface
        public boolean isCourierLiveTrackingActive() {
            return NfCourierLocationService.isRunning();
        }

        @JavascriptInterface
        public void openExternalAuth(String url) {
            openExternalUrl(url);
        }

        @JavascriptInterface
        public void openExternalUrl(String url) {
            if (url == null || url.trim().isEmpty()) return;
            final String cleanUrl = url.trim();
            final String low = cleanUrl.toLowerCase(java.util.Locale.ROOT);
            if (!(low.startsWith("https://") || low.startsWith("http://") || low.startsWith("mailto:") || low.startsWith("tel:") || low.startsWith("whatsapp:"))) return;
            runOnUiThread(() -> {
                try {
                    Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(cleanUrl));
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(i);
                } catch (Exception ignored) {}
            });
        }
    }
}
"""


COURIER_LOCATION_SERVICE_JAVA = """package id.my.nutrifresh.staff;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Build;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONObject;

public class NfCourierLocationService extends Service {
    public static final String ACTION_START = "id.my.nutrifresh.staff.LIVE_LOC_START";
    public static final String ACTION_STOP = "id.my.nutrifresh.staff.LIVE_LOC_STOP";
    private static final String CH_ID = "nutrifresh_courier_live_v1";
    private static final int NOTIF_ID = 94102;

    private static volatile boolean running = false;
    private LocationManager locManager;
    private LocationListener locListener;
    private PowerManager.WakeLock wakeLock;
    private final ExecutorService netExec = Executors.newSingleThreadExecutor();

    private String activeOrderId = "";
    private String activeOrderCode = "";
    private String jwtToken = "";
    private String supabaseUrl = "https://dsidhlpgdanmgndrbksx.supabase.co";
    private String anonKey = "";

    private long lastSentAtMs = 0L;
    private double lastSentLat = Double.NaN;
    private double lastSentLng = Double.NaN;

    public static boolean isRunning() {
        return running;
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || ACTION_STOP.equals(intent.getAction())) {
            stopTrackingAndSelf();
            return START_NOT_STICKY;
        }
        String oid = intent.getStringExtra("order_id");
        if (oid == null || oid.trim().isEmpty()) {
            stopTrackingAndSelf();
            return START_NOT_STICKY;
        }
        activeOrderId = oid.trim();
        String oc = intent.getStringExtra("order_code");
        activeOrderCode = (oc != null && !oc.trim().isEmpty()) ? oc.trim() : activeOrderId;
        String tok = intent.getStringExtra("jwt_token");
        if (tok != null && !tok.trim().isEmpty()) jwtToken = tok.trim();
        String url = intent.getStringExtra("supabase_url");
        if (url != null && url.startsWith("http")) supabaseUrl = url.replaceAll("/+$", "");
        String ak = intent.getStringExtra("anon_key");
        if (ak != null && !ak.trim().isEmpty()) anonKey = ak.trim();

        startForegroundSafely();
        startGpsStreaming();
        running = true;
        return START_STICKY;
    }

    private void ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel ch = new NotificationChannel(
                CH_ID,
                "Pelacakan Pengantaran Aktif",
                NotificationManager.IMPORTANCE_LOW
            );
            ch.setDescription("Menjaga lokasi GPS kurir aktif saat mengantar pesanan ke pelanggan.");
            NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) nm.createNotificationChannel(ch);
        }
    }

    private void startForegroundSafely() {
        ensureChannel();
        Intent openApp = new Intent(this, MainActivity.class);
        openApp.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pi = PendingIntent.getActivity(
            this,
            NOTIF_ID,
            openApp,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
        Notification notif = new NotificationCompat.Builder(this, CH_ID)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle("NutriFresh Kurir • Live Lokasi Aktif")
            .setContentText("Mengantar #" + activeOrderCode + " • GPS otomatis mati setelah selesai antar")
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pi)
            .build();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
        } else {
            startForeground(NOTIF_ID, notif);
        }
        try {
            PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
            if (pm != null && (wakeLock == null || !wakeLock.isHeld())) {
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NutriFresh:CourierLiveGps");
                wakeLock.acquire(3 * 60 * 60 * 1000L);
            }
        } catch (Exception ignored) {}
    }

    private void startGpsStreaming() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED
            && ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            return;
        }
        stopGpsListenerOnly();
        locManager = (LocationManager) getSystemService(Context.LOCATION_SERVICE);
        if (locManager == null) return;

        locListener = new LocationListener() {
            @Override
            public void onLocationChanged(Location loc) {
                handleNewLocation(loc);
            }
            @Override
            public void onStatusChanged(String provider, int status, Bundle extras) {}
            @Override
            public void onProviderEnabled(String provider) {}
            @Override
            public void onProviderDisabled(String provider) {}
        };

        try {
            // WhatsApp-style continuous tracking: update on >= 5 meter movement (min 2.5s), quiet when stopped!
            if (locManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                locManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2500L, 5.0f, locListener, Looper.getMainLooper());
            }
            if (locManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                locManager.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 6000L, 12.0f, locListener, Looper.getMainLooper());
            }
            Location last = locManager.getLastKnownLocation(LocationManager.GPS_PROVIDER);
            if (last == null) last = locManager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER);
            if (last != null) handleNewLocation(last);
        } catch (Exception ignored) {}
    }

    private void handleNewLocation(Location loc) {
        if (loc == null || activeOrderId.isEmpty()) return;
        final double lat = loc.getLatitude();
        final double lng = loc.getLongitude();
        final long now = System.currentTimeMillis();

        // Filter pintar: kirim jika pindah >= 5 meter (min jeda 2.5 dtk) ATAU heartbeat tiap 25 dtk
        float movedM = 9999f;
        if (!Double.isNaN(lastSentLat) && !Double.isNaN(lastSentLng)) {
            float[] res = new float[1];
            Location.distanceBetween(lastSentLat, lastSentLng, lat, lng, res);
            movedM = res[0];
        }
        long dt = now - lastSentAtMs;
        if (dt < 2400L) return;
        if (movedM < 5.0f && dt < 25000L) return;

        lastSentAtMs = now;
        lastSentLat = lat;
        lastSentLng = lng;

        final String oid = activeOrderId;
        final String tok = jwtToken;
        final String baseUrl = supabaseUrl;
        final String ak = anonKey;
        final float acc = loc.hasAccuracy() ? loc.getAccuracy() : -1f;
        final float spd = loc.hasSpeed() ? loc.getSpeed() : -1f;
        final float brg = loc.hasBearing() ? loc.getBearing() : -1f;

        netExec.execute(() -> {
            HttpURLConnection conn = null;
            try {
                URL url = new URL(baseUrl + "/functions/v1/send-push");
                conn = (HttpURLConnection) url.openConnection();
                conn.setRequestMethod("POST");
                conn.setConnectTimeout(9000);
                conn.setReadTimeout(9000);
                conn.setDoOutput(true);
                conn.setRequestProperty("Content-Type", "application/json");
                if (ak != null && !ak.isEmpty()) conn.setRequestProperty("apikey", ak);
                if (tok != null && !tok.isEmpty()) conn.setRequestProperty("Authorization", "Bearer " + tok);

                JSONObject body = new JSONObject();
                body.put("action", "courier_live_location");
                body.put("tenant_id", "nutrifresh");
                body.put("order_id", oid);
                body.put("lat", lat);
                body.put("lng", lng);
                if (acc >= 0f) body.put("accuracy", Math.round(acc));
                if (spd >= 0f) body.put("speed", spd);
                if (brg >= 0f) body.put("heading", Math.round(brg));

                byte[] bytes = body.toString().getBytes(StandardCharsets.UTF_8);
                try (OutputStream os = conn.getOutputStream()) {
                    os.write(bytes);
                }
                int code = conn.getResponseCode();
                if (code == 200) {
                    // Jika server memberi tahu order sudah selesai, matikan service otomatis!
                    java.io.InputStream is = conn.getInputStream();
                    if (is != null) {
                        byte[] buf = new byte[512];
                        int n = is.read(buf);
                        if (n > 0) {
                            String resp = new String(buf, 0, n, StandardCharsets.UTF_8);
                            if (resp.contains("\\"stopped\\":true")) {
                                stopTrackingAndSelf();
                            }
                        }
                    }
                }
            } catch (Exception ignored) {
            } finally {
                if (conn != null) conn.disconnect();
            }
        });
    }

    private void stopGpsListenerOnly() {
        try {
            if (locManager != null && locListener != null) {
                locManager.removeUpdates(locListener);
            }
        } catch (Exception ignored) {}
        locListener = null;
    }

    private void stopTrackingAndSelf() {
        running = false;
        stopGpsListenerOnly();
        try {
            if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        } catch (Exception ignored) {}
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE);
            } else {
                stopForeground(true);
            }
        } catch (Exception ignored) {}
        stopSelf();
    }

    @Override
    public void onDestroy() {
        running = false;
        stopGpsListenerOnly();
        try {
            if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        } catch (Exception ignored) {}
        super.onDestroy();
    }
}
"""

def configure():
    manifest = ANDROID_DIR / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        raise FileNotFoundError(f"AndroidManifest.xml tidak ditemukan di {manifest}")

    txt = manifest.read_text(encoding="utf-8")

    perms = [
        '<uses-permission android:name="android.permission.INTERNET" />',
        '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
        '<uses-permission android:name="android.permission.CAMERA" />',
        '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />',
        '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />',
        '<uses-permission android:name="android.permission.VIBRATE" />',
        '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />',
        '<uses-permission android:name="android.permission.WAKE_LOCK" />',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />',
    ]
    missing = [p for p in perms if p.split('"')[1] not in txt]
    if missing:
        txt = txt.replace("<application", "\n    ".join(missing) + "\n    <application", 1)

    txt = re.sub(r'android:launchMode="[^"]*"', 'android:launchMode="singleTask"', txt)

    if 'android:scheme="id.my.nutrifresh.staff"' not in txt:
        oauth_filter = """
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="id.my.nutrifresh.staff" android:host="login-callback" />
            </intent-filter>
        </activity>"""
        txt = txt.replace("</activity>", oauth_filter, 1)

    if "NfReminderReceiver" not in txt:
        recv_xml = """
        <receiver
            android:name=".NfReminderReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="id.my.nutrifresh.staff.ACTION_REMINDER" />
            </intent-filter>
        </receiver>
        <service
            android:name=".NfCourierLocationService"
            android:exported="false"
            android:foregroundServiceType="location" />
    </application>"""
        txt = txt.replace("</application>", recv_xml, 1)

    manifest.write_text(txt, encoding="utf-8")
    print("[android-staff] AndroidManifest.xml updated OK (Notifications + Alarm Receiver).")

    res_dir = ANDROID_DIR / "app" / "src" / "main" / "res"
    anydpi = res_dir / "mipmap-anydpi-v26"
    if anydpi.exists():
        shutil.rmtree(anydpi)
    for d in ICONS_SRC.iterdir():
        if d.is_dir():
            target = res_dir / d.name
            target.mkdir(parents=True, exist_ok=True)
            for png in d.glob("*.png"):
                shutil.copy2(png, target / png.name)
    print("[android-staff] NutriFresh Staff launcher icons installed across all DPIs.")

    pkg_dir = ANDROID_DIR / "app" / "src" / "main" / "java" / "id" / "my" / "nutrifresh" / "staff"
    pkg_dir.mkdir(parents=True, exist_ok=True)
    (pkg_dir / "NfReminderReceiver.java").write_text(REMINDER_RECEIVER_JAVA.lstrip("\n"), encoding="utf-8")
    (pkg_dir / "NfCourierLocationService.java").write_text(COURIER_LOCATION_SERVICE_JAVA.lstrip("\n"), encoding="utf-8")
    (pkg_dir / "MainActivity.java").write_text(MAIN_ACTIVITY_JAVA.lstrip("\n"), encoding="utf-8")
    print(f"[android-staff] MainActivity.java + NfReminderReceiver.java injected OK at {pkg_dir}")

if __name__ == "__main__":
    configure()
