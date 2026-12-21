import json
import os
import re
import sys
from pathlib import Path


def patch_main_activity(android_dir: Path) -> None:
    """Patch MainActivity.kt agar NotificationChannel('nutrifresh_alerts', IMPORTANCE_HIGH)
    dibuat di Android 8+ dan MethodChannel('id.my.nutrifresh.customer/notif') aktif untuk
    menampilkan heads-up notification saat aplikasi dibuka."""
    src_root = android_dir / "app" / "src" / "main"
    kt_candidates = [
        p
        for base in (src_root / "kotlin", src_root / "java")
        if base.exists()
        for p in base.rglob("MainActivity.kt")
    ]
    if not kt_candidates:
        java_candidates = [
            p
            for base in (src_root / "java", src_root / "kotlin")
            if base.exists()
            for p in base.rglob("MainActivity.java")
        ]
        if java_candidates:
            print(f"[fcm] WARNING: Found Java MainActivity ({java_candidates[0]}); skipping Kotlin patch.")
        else:
            print("[fcm] WARNING: MainActivity.kt not found; skipping native channel patch.")
        return

    kt_file = kt_candidates[0]
    raw = kt_file.read_text(encoding="utf-8")
    if 'id.my.nutrifresh.customer/notif' in raw:
        print(f"[fcm] MainActivity.kt already patched: {kt_file}")
        return

    pkg_match = re.search(r'^\s*package\s+([A-Za-z0-9_.]+)', raw, flags=re.MULTILINE)
    pkg_line = f"package {pkg_match.group(1)}\n\n" if pkg_match else ""

    patched = (
        pkg_line
        + '''import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_ID = "nutrifresh_alerts"
        private const val CHANNEL_NAME = "Notifikasi & Chat NutriFresh"
        private const val METHOD_CHANNEL = "id.my.nutrifresh.customer/notif"
    }

    private var notifChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureNotificationChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureNotificationChannel()
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
        notifChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureChannel" -> {
                    ensureNotificationChannel()
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh"
                    val body = call.argument<String>("body") ?: ""
                    val orderCode = call.argument<String>("orderCode") ?: ""
                    showLocalNotification(title, body, orderCode)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val ref = intent.getStringExtra("nf_open_order_id")
            ?: intent.getStringExtra("ref_id")
            ?: ""
        if (ref.isNotEmpty()) {
            try {
                notifChannel?.invokeMethod("onNotifTap", ref)
            } catch (_: Throwable) {}
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (mgr.getNotificationChannel(CHANNEL_ID) != null) return
            val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val ch = NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Status pesanan, chat kasir/kurir, dan promo NutriFresh"
                enableVibration(true)
                enableLights(true)
                setShowBadge(true)
                setSound(soundUri, audioAttrs)
            }
            mgr.createNotificationChannel(ch)
        }
    }

    @Suppress("DEPRECATION")
    private fun showLocalNotification(title: String, body: String, orderCode: String) {
        ensureNotificationChannel()
        val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (orderCode.isNotEmpty()) {
                putExtra("nf_open_order_id", orderCode)
                putExtra("ref_id", orderCode)
            }
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val reqCode = ((System.currentTimeMillis() / 100) and 0x7fffffffL).toInt()
        val pending = PendingIntent.getActivity(this, reqCode, intent, pendingFlags)
        val smallIcon = applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val notif = builder
            .setSmallIcon(smallIcon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        mgr.notify(reqCode, notif)
    }
}
'''
    )
    kt_file.write_text(patched, encoding="utf-8")
    print(f"[fcm] Patched MainActivity.kt with notification channel & MethodChannel: {kt_file}")


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[fcm] android/ directory not found, skipping.")
        return 0

    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[fcm] FIREBASE_GOOGLE_SERVICES_JSON not set -> FCM background push skipped.")
        return 0

    try:
        parsed = json.loads(raw_gs)
    except json.JSONDecodeError as exc:
        print(f"[fcm] WARNING: Invalid JSON in FIREBASE_GOOGLE_SERVICES_JSON: {exc}")
        return 1

    # Deteksi package name aktif dari build.gradle.kts / build.gradle
    pkg_id = "id.my.nutrifresh.customer"
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if gp.exists():
            m = re.search(r'applicationId\s*=?\s*"([^"]+)"', gp.read_text(encoding="utf-8"))
            if m:
                pkg_id = m.group(1)
                break

    # Pastikan entri client untuk package ID Flutter tersedia agar plugin google-services tidak gagal
    clients = parsed.get("client")
    if isinstance(clients, list) and clients:
        has_pkg = any(
            (c.get("client_info", {}).get("android_client_info", {}).get("package_name") == pkg_id)
            for c in clients
            if isinstance(c, dict)
        )
        if not has_pkg:
            clone = json.loads(json.dumps(clients[0]))
            clone.setdefault("client_info", {}).setdefault("android_client_info", {})["package_name"] = pkg_id
            clients.append(clone)
            print(f"[fcm] Added package alias '{pkg_id}' into google-services.json (temporary until official ID switch).")

    gs_out = android_dir / "app" / "google-services.json"
    gs_out.parent.mkdir(parents=True, exist_ok=True)
    gs_out.write_text(json.dumps(parsed, indent=2), encoding="utf-8")
    print(f"[fcm] Wrote {gs_out}")

    # Tambah default notification channel metadata & POST_NOTIFICATIONS di AndroidManifest.xml
    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if manifest.exists():
        mt = manifest.read_text(encoding="utf-8")
        changed = False
        if "android.permission.POST_NOTIFICATIONS" not in mt and "<application" in mt:
            mt = mt.replace(
                "<application",
                '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n\n    <application',
                1,
            )
            changed = True
            print("[fcm] Ensured POST_NOTIFICATIONS permission in AndroidManifest.xml.")
        meta = (
            '\n        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
            '            android:value="nutrifresh_alerts" />\n'
        )
        if "default_notification_channel_id" not in mt:
            mt = mt.replace("</application>", meta + "    </application>", 1)
            changed = True
            print("[fcm] Added default FCM notification channel 'nutrifresh_alerts'.")
        if changed:
            manifest.write_text(mt, encoding="utf-8")

    # Patch MainActivity.kt agar NotificationChannel('nutrifresh_alerts', IMPORTANCE_HIGH)
    # benar-benar dibuat di Android 8+ dan foreground notif dapat ditampilkan lewat MethodChannel.
    patch_main_activity(android_dir)

    # Tambah plugin com.google.gms.google-services di settings.gradle.kts / build.gradle.kts
    settings_kts = android_dir / "settings.gradle.kts"
    if settings_kts.exists():
        st = settings_kts.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in st:
            st = re.sub(
                r'(id\("com\.android\.application"\)[^\n]*)',
                r'\1\n    id("com.google.gms.google-services") version "4.4.2" apply false',
                st,
                count=1,
            )
            settings_kts.write_text(st, encoding="utf-8")
            print("[fcm] Added google-services classpath plugin to settings.gradle.kts")

    app_kts = android_dir / "app" / "build.gradle.kts"
    if app_kts.exists():
        at = app_kts.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in at:
            at = re.sub(
                r'(id\("com\.android\.application"\))',
                r'\1\n    id("com.google.gms.google-services")',
                at,
                count=1,
            )
            app_kts.write_text(at, encoding="utf-8")
            print("[fcm] Applied com.google.gms.google-services in app/build.gradle.kts")

    # Fallback Groovy
    root_gr = android_dir / "build.gradle"
    if root_gr.exists() and not settings_kts.exists():
        rt = root_gr.read_text(encoding="utf-8")
        if "com.google.gms:google-services" not in rt:
            rt = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n        classpath 'com.google.gms:google-services:4.4.2'",
                rt,
                count=1,
            )
            root_gr.write_text(rt, encoding="utf-8")
            print("[fcm] Added google-services classpath to build.gradle")

    app_gr = android_dir / "app" / "build.gradle"
    if app_gr.exists() and not app_kts.exists():
        gt = app_gr.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in gt:
            gt = gt.rstrip() + "\napply plugin: 'com.google.gms.google-services'\n"
            app_gr.write_text(gt, encoding="utf-8")
            print("[fcm] Applied com.google.gms.google-services in app/build.gradle")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
