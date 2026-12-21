import json
import os
import re
import sys
from pathlib import Path

NOTIF_ICON_XML = '''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M13.2,5.6 C13.5,3.2 15.8,1.8 18.4,2.1 C18.1,4.6 15.9,6.1 13.2,5.6 Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M11.3,3.2 C11.3,2.6 11.7,2.2 12.2,2.2 C12.7,2.2 13.0,2.7 12.9,3.3 L12.5,6.4 L11.5,6.4 Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M12.0,6.2 C9.6,6.2 8.2,7.9 8.0,10.2 C7.8,11.9 6.2,13.4 6.2,16.1 C6.2,19.4 8.7,21.8 12.0,21.8 C15.3,21.8 17.8,19.4 17.8,16.1 C17.8,13.4 16.2,11.9 16.0,10.2 C15.8,7.9 14.4,6.2 12.0,6.2 Z" />
</vector>
'''

NOTIF_COLORS_XML = '''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="nf_notif_accent">#7CB342</color>
</resources>
'''

NF_NOTIF_HELPER_KT = r'''__PKG_LINE__import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

object NfNotifHelper {
    const val CHANNEL_ID = "nutrifresh_alerts"
    const val CHANNEL_NAME = "Notifikasi & Chat NutriFresh"
    val ACCENT_COLOR: Int = 0xFF7CB342.toInt()
    private const val PREFS_NAME = "nf_push_native_prefs"
    private const val KEY_DEDUPE = "recent_dedupe_keys"
    private const val KEY_PENDING_INBOX = "pending_bg_inbox"

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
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

    @Synchronized
    fun isDuplicate(context: Context, key: String): Boolean {
        val clean = key.trim()
        if (clean.isEmpty()) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_DEDUPE, "") ?: ""
        val list: MutableList<String> = if (raw.isEmpty()) {
            mutableListOf()
        } else {
            raw.split("\n").filter { it.isNotEmpty() }.toMutableList()
        }
        if (list.contains(clean)) return true
        list.add(clean)
        while (list.size > 60) {
            list.removeAt(0)
        }
        prefs.edit().putString(KEY_DEDUPE, list.joinToString("\n")).apply()
        return false
    }

    @Synchronized
    fun enqueueInbox(context: Context, title: String, body: String, orderCode: String, eventType: String) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try {
                JSONArray(prefs.getString(KEY_PENDING_INBOX, "[]") ?: "[]")
            } catch (_: Throwable) {
                JSONArray()
            }
            val item = JSONObject().apply {
                put("id", "bg_${System.currentTimeMillis()}_${(title + body).hashCode()}")
                put("title", title.ifBlank { "NutriFresh" })
                put("body", body)
                put("orderCode", orderCode)
                put("eventType", eventType)
                put("createdAtMs", System.currentTimeMillis())
            }
            arr.put(item)
            val trimmed = JSONArray()
            val start = (arr.length() - 30).coerceAtLeast(0)
            for (i in start until arr.length()) {
                trimmed.put(arr.get(i))
            }
            prefs.edit().putString(KEY_PENDING_INBOX, trimmed.toString()).apply()
        } catch (_: Throwable) {}
    }

    @Synchronized
    fun drainPendingInbox(context: Context): String {
        return try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_INBOX, "[]") ?: "[]"
            if (raw != "[]") {
                prefs.edit().putString(KEY_PENDING_INBOX, "[]").apply()
            }
            raw
        } catch (_: Throwable) {
            "[]"
        }
    }

    private fun resolveSmallIcon(context: Context): Int {
        val statId = context.resources.getIdentifier("ic_stat_nutrifresh", "drawable", context.packageName)
        if (statId != 0) return statId
        return context.applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
    }

    @Suppress("DEPRECATION")
    fun showNotification(
        context: Context,
        title: String,
        body: String,
        orderCode: String,
        eventType: String = ""
    ) {
        ensureChannel(context)
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val launchIntent = (context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            if (orderCode.isNotEmpty()) {
                putExtra("nf_open_order_id", orderCode)
                putExtra("ref_id", orderCode)
            }
            if (eventType.isNotEmpty()) {
                putExtra("event_type", eventType)
            }
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val reqCode = ((System.currentTimeMillis() / 100) and 0x7fffffffL).toInt()
        val pending = PendingIntent.getActivity(context, reqCode, launchIntent, pendingFlags)
        val smallIcon = resolveSmallIcon(context)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val safeTitle = title.ifBlank { "NutriFresh" }
        val notif = builder
            .setSmallIcon(smallIcon)
            .setColor(ACCENT_COLOR)
            .setContentTitle(safeTitle)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        val notifId = if (orderCode.isNotEmpty() && eventType != "chat") {
            (orderCode.hashCode() and 0x7fffffff)
        } else {
            reqCode
        }
        mgr.notify(notifId, notif)
    }
}
'''

NF_PUSH_RECEIVER_KT = r'''__PKG_LINE__import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Menangkap pesan FCM data-only di background/terminated (kompatibel 100% dengan
 * Edge Function send-push v160.21 maupun versi notification+data terbaru tanpa duplikat).
 */
class NfPushDataReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val extras = intent?.extras ?: return
        if (extras.getString("silent_live_only") == "1") return

        // Jika aplikasi sedang dibuka di foreground, biarkan FirebaseMessaging.onMessage Flutter yang menangani.
        if (MainActivity.isForeground) return

        val title = (extras.getString("title")
            ?: extras.getString("gcm.notification.title")
            ?: "").trim()
        val body = (extras.getString("body")
            ?: extras.getString("gcm.notification.body")
            ?: "").trim()
        if (title.isEmpty() && body.isEmpty()) return

        val orderCode = (extras.getString("ref_id")
            ?: extras.getString("nf_open_order_id")
            ?: extras.getString("order_code")
            ?: extras.getString("order_id")
            ?: "").trim()
        val eventType = (extras.getString("event_type") ?: "").trim()
        val dedupeKey = (extras.getString("dedupe_key")
            ?: extras.getString("outbox_id")
            ?: extras.getString("google.message_id")
            ?: "").trim()

        if (NfNotifHelper.isDuplicate(context, dedupeKey)) return

        // Catat ke antrean Inbox lokal agar saat user membuka aplikasi, riwayat notifikasi tetap lengkap.
        NfNotifHelper.enqueueInbox(context, title, body, orderCode, eventType)

        // Bila payload sudah membawa blok `notification` FCM, sistem Android akan menampilkannya sendiri.
        // Bila payload data-only (seperti update status pesanan & chat dari send-push v160.21), tampilkan langsung!
        val hasSystemNotif = extras.getString("gcm.notification.e") == "1" ||
            !extras.getString("gcm.notification.title").isNullOrBlank() ||
            !extras.getString("gcm.notification.body").isNullOrBlank()
        if (!hasSystemNotif) {
            NfNotifHelper.showNotification(context, title, body, orderCode, eventType)
        }
    }
}
'''

MAIN_ACTIVITY_KT = r'''__PKG_LINE__// NF_FCM_V2
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "id.my.nutrifresh.customer/notif"
        @Volatile
        var isForeground: Boolean = false
    }

    private var notifChannel: MethodChannel? = null
    private var pendingInitialTap: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NfNotifHelper.ensureChannel(this)
        captureTapFromIntent(intent, emitImmediately = false)
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
    }

    override fun onPause() {
        isForeground = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NfNotifHelper.ensureChannel(this)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
        notifChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureChannel" -> {
                    NfNotifHelper.ensureChannel(this)
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh"
                    val body = call.argument<String>("body") ?: ""
                    val orderCode = call.argument<String>("orderCode") ?: ""
                    val eventType = call.argument<String>("eventType") ?: ""
                    NfNotifHelper.showNotification(this, title, body, orderCode, eventType)
                    result.success(true)
                }
                "consumeInitialTap" -> {
                    val data = pendingInitialTap
                    pendingInitialTap = null
                    result.success(data)
                }
                "drainBgInbox" -> {
                    result.success(NfNotifHelper.drainPendingInbox(this))
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureTapFromIntent(intent, emitImmediately = true)
    }

    private fun captureTapFromIntent(intent: Intent?, emitImmediately: Boolean) {
        if (intent == null) return
        val ref = (intent.getStringExtra("nf_open_order_id")
            ?: intent.getStringExtra("ref_id")
            ?: intent.getStringExtra("order_code")
            ?: intent.getStringExtra("order_id")
            ?: "").trim()
        val evt = (intent.getStringExtra("event_type") ?: "").trim()
        if (ref.isEmpty() && evt.isEmpty()) return
        val payload = mapOf("orderCode" to ref, "eventType" to evt)
        if (emitImmediately && notifChannel != null) {
            try {
                notifChannel?.invokeMethod("onNotifTap", payload)
                return
            } catch (_: Throwable) {}
        }
        pendingInitialTap = payload
    }
}
'''


def patch_android_resources(android_dir: Path) -> None:
    res_dir = android_dir / "app" / "src" / "main" / "res"
    drawable_dir = res_dir / "drawable"
    values_dir = res_dir / "values"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    values_dir.mkdir(parents=True, exist_ok=True)
    (drawable_dir / "ic_stat_nutrifresh.xml").write_text(NOTIF_ICON_XML, encoding="utf-8")
    (values_dir / "nf_notif_colors.xml").write_text(NOTIF_COLORS_XML, encoding="utf-8")
    print("[fcm] Wrote monochrome ic_stat_nutrifresh.xml & nf_notif_colors.xml")


def patch_native_kotlin_push(android_dir: Path) -> str:
    """Tulis NfNotifHelper.kt, NfPushDataReceiver.kt, dan patch MainActivity.kt.
    Mengembalikan FQN receiver untuk AndroidManifest.xml (mis. id.my.nutrifresh.nutrifresh_customer.NfPushDataReceiver)."""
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
            print("[fcm] WARNING: MainActivity.kt not found; skipping native push patch.")
        return ""

    kt_file = kt_candidates[0]
    raw = kt_file.read_text(encoding="utf-8")
    pkg_match = re.search(r'^\s*package\s+([A-Za-z0-9_.]+)', raw, flags=re.MULTILINE)
    kt_pkg = pkg_match.group(1) if pkg_match else ""
    pkg_line = f"package {kt_pkg}\n\n" if kt_pkg else ""

    pkg_dir = kt_file.parent
    (pkg_dir / "NfNotifHelper.kt").write_text(
        NF_NOTIF_HELPER_KT.replace("__PKG_LINE__", pkg_line),
        encoding="utf-8",
    )
    (pkg_dir / "NfPushDataReceiver.kt").write_text(
        NF_PUSH_RECEIVER_KT.replace("__PKG_LINE__", pkg_line),
        encoding="utf-8",
    )
    kt_file.write_text(
        MAIN_ACTIVITY_KT.replace("__PKG_LINE__", pkg_line),
        encoding="utf-8",
    )
    print(f"[fcm] Patched MainActivity.kt + NfNotifHelper.kt + NfPushDataReceiver.kt in {pkg_dir}")
    return f"{kt_pkg}.NfPushDataReceiver" if kt_pkg else ".NfPushDataReceiver"


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[fcm] android/ directory not found, skipping.")
        return 0

    # Sumber daya ikon status bar + Kotlin channel & receiver tetap dipasang walau env secret kosong
    patch_android_resources(android_dir)
    receiver_fqn = patch_native_kotlin_push(android_dir)

    # Pastikan izin, default FCM channel/icon/color, dan NfPushDataReceiver terdaftar di AndroidManifest.xml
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

        meta_blocks = []
        if "default_notification_channel_id" not in mt:
            meta_blocks.append(
                '        <meta-data\n'
                '            android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
                '            android:value="nutrifresh_alerts" />'
            )
        if "default_notification_icon" not in mt:
            meta_blocks.append(
                '        <meta-data\n'
                '            android:name="com.google.firebase.messaging.default_notification_icon"\n'
                '            android:resource="@drawable/ic_stat_nutrifresh" />'
            )
        if "default_notification_color" not in mt:
            meta_blocks.append(
                '        <meta-data\n'
                '            android:name="com.google.firebase.messaging.default_notification_color"\n'
                '            android:resource="@color/nf_notif_accent" />'
            )
        if receiver_fqn and "NfPushDataReceiver" not in mt:
            meta_blocks.append(
                '        <receiver\n'
                f'            android:name="{receiver_fqn}"\n'
                '            android:exported="true"\n'
                '            android:permission="com.google.android.c2dm.permission.SEND">\n'
                '            <intent-filter>\n'
                '                <action android:name="com.google.android.c2dm.intent.RECEIVE" />\n'
                '            </intent-filter>\n'
                '        </receiver>'
            )

        if meta_blocks and "</application>" in mt:
            inject = "\n" + "\n".join(meta_blocks) + "\n    </application>"
            mt = mt.replace("</application>", inject, 1)
            changed = True
            print(f"[fcm] Injected {len(meta_blocks)} FCM manifest entries (channel/icon/color/receiver).")

        if changed:
            manifest.write_text(mt, encoding="utf-8")

    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[fcm] FIREBASE_GOOGLE_SERVICES_JSON not set -> google-services.json skipped.")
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
            # Pilih client id.my.nutrifresh.app sebagai template utama bila tersedia
            template = clients[0]
            for c in clients:
                if isinstance(c, dict) and c.get("client_info", {}).get("android_client_info", {}).get("package_name") == "id.my.nutrifresh.app":
                    template = c
                    break
            clone = json.loads(json.dumps(template))
            clone.setdefault("client_info", {}).setdefault("android_client_info", {})["package_name"] = pkg_id
            clients.append(clone)
            print(f"[fcm] Added package alias '{pkg_id}' into google-services.json (temporary until official ID switch).")

    gs_out = android_dir / "app" / "google-services.json"
    gs_out.parent.mkdir(parents=True, exist_ok=True)
    gs_out.write_text(json.dumps(parsed, indent=2), encoding="utf-8")
    print(f"[fcm] Wrote {gs_out}")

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
