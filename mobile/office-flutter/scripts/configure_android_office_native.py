#!/usr/bin/env python3
"""Konfigurasi Android Native NutriFresh Office Flutter:
- Package ID permanen resmi: id.my.nutrifresh.office
- App Label: NutriFresh Office
- OAuth Deep Link: id.my.nutrifresh.office://login-callback
- Firebase FCM Push (nutrifresh_office_alerts) + Data-only Receiver + Diamond Pear status icon (#38BDF8)
- In-App OTA APK Updater + Native MediaStore Downloader ke Download/NutriFresh/
"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

PACKAGE_ID = "id.my.nutrifresh.office"
APP_LABEL = "NutriFresh Office"

NOTIF_ICON_XML = '''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M11.6,5.2 C11.9,3.0 14.0,1.7 16.4,2.0 C16.1,4.3 14.1,5.7 11.6,5.2 Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M9.9,3.1 C9.9,2.5 10.3,2.1 10.8,2.1 C11.3,2.1 11.6,2.6 11.5,3.2 L11.1,6.0 L10.2,6.0 Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M10.5,5.9 C8.3,5.9 7.0,7.5 6.8,9.6 C6.6,11.1 5.2,12.5 5.2,15.0 C5.2,18.1 7.5,20.3 10.5,20.3 C12.5,20.3 14.2,19.3 15.0,17.7 L13.4,16.1 L15.9,13.6 C15.7,12.4 14.7,11.2 14.5,9.6 C14.3,7.5 12.9,5.9 10.5,5.9 Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M18.2,13.6 L21.4,16.8 L18.2,20.0 L15.0,16.8 Z" />
</vector>
'''

NOTIF_COLORS_XML = '''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="nf_notif_accent">#38BDF8</color>
</resources>
'''

NF_UPDATER_PATHS_XML = '''<?xml version="1.0" encoding="utf-8"?>
<paths>
    <cache-path name="apk_updates" path="updates/" />
    <external-cache-path name="ext_apk_updates" path="updates/" />
    <external-path name="ext_downloads" path="Download/" />
    <external-files-path name="ext_app_files" path="." />
</paths>
'''

LAUNCH_BG_XML = '''<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item>
        <shape android:shape="rectangle">
            <solid android:color="#0F172A" />
        </shape>
    </item>
</layer-list>
'''

NF_OFFICE_NOTIF_HELPER_KT = r'''__PKG_LINE__import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat

object NfOfficeNotifHelper {
    const val CHANNEL_ID = "nutrifresh_office_alerts"
    const val CHANNEL_NAME = "Notifikasi NutriFresh Office"
    val ACCENT_COLOR: Int = 0xFF38BDF8.toInt()
    private const val PREFS_NAME = "nf_office_push_prefs"
    private const val KEY_DEDUPE = "recent_dedupe_keys"

    private fun positiveHashBucket(raw: String): Int =
        (raw.hashCode() and 0x7fffffff) % 100000

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
                val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                val audioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                val ch = NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Pengajuan HR, setoran kas, persetujuan payroll & info penting NutriFresh Office"
                    enableVibration(true)
                    enableLights(true)
                    setShowBadge(true)
                    setSound(soundUri, audioAttrs)
                }
                mgr.createNotificationChannel(ch)
            }
        }
    }

    @Synchronized
    fun isDuplicate(context: Context, key: String): Boolean {
        val clean = key.trim()
        if (clean.isEmpty()) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_DEDUPE, "") ?: ""
        val list = if (raw.isEmpty()) mutableListOf() else raw.split("\n").filter { it.isNotEmpty() }.toMutableList()
        if (list.contains(clean)) return true
        list.add(clean)
        while (list.size > 60) list.removeAt(0)
        prefs.edit().putString(KEY_DEDUPE, list.joinToString("\n")).apply()
        return false
    }

    fun showNotification(
        context: Context,
        title: String,
        body: String,
        refId: String = "",
        eventType: String = ""
    ) {
        ensureChannel(context)
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val cleanRef = refId.replace("#", "").trim()
        val notifId = if (cleanRef.isNotEmpty()) {
            730000 + positiveHashBucket(cleanRef)
        } else {
            630000 + positiveHashBucket("$title|$body")
        }
        val launchIntent = (context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            if (cleanRef.isNotEmpty()) putExtra("ref_id", cleanRef)
            if (eventType.isNotEmpty()) putExtra("event_type", eventType)
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(context, notifId, launchIntent, piFlags)
        val statIcon = context.resources.getIdentifier("ic_stat_nutrifresh", "drawable", context.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info

        val notif = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(statIcon)
            .setColor(ACCENT_COLOR)
            .setContentTitle(title.ifBlank { "NutriFresh Office" })
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        mgr.notify(notifId, notif)
    }
}
'''

NF_OFFICE_PUSH_RECEIVER_KT = r'''__PKG_LINE__import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NfOfficePushDataReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val extras = intent?.extras ?: return
        if (MainActivity.isForeground) return
        val title = (extras.getString("title") ?: extras.getString("gcm.notification.title") ?: "").trim()
        val body = (extras.getString("body") ?: extras.getString("gcm.notification.body") ?: "").trim()
        if (title.isEmpty() && body.isEmpty()) return
        val dedupe = (extras.getString("dedupe_key") ?: extras.getString("outbox_id") ?: "$title|$body").trim()
        if (NfOfficeNotifHelper.isDuplicate(context, dedupe)) return
        val refId = (extras.getString("ref_id") ?: extras.getString("order_id") ?: "").trim()
        val evt = (extras.getString("event_type") ?: "office").trim()
        NfOfficeNotifHelper.showNotification(context, title, body, refId, evt)
    }
}
'''

MAIN_ACTIVITY_KT = r'''__PKG_LINE__import android.annotation.SuppressLint
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val NOTIF_CHANNEL = "id.my.nutrifresh.office/notif"
        private const val UPDATER_CHANNEL = "id.my.nutrifresh.office/updater"
        private const val FILES_CHANNEL = "id.my.nutrifresh.office/files"
        private const val SETTINGS_CHANNEL = "id.my.nutrifresh/settings"

        @Volatile
        var isForeground: Boolean = false
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var notifChannel: MethodChannel? = null
    private var pendingInitialTap: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NfOfficeNotifHelper.ensureChannel(this)
        captureTapFromIntent(intent, emitImmediately = false)
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
    }

    override fun onStop() {
        isForeground = false
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureTapFromIntent(intent, emitImmediately = true)
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    @SuppressLint("BatteryLife")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NfOfficeNotifHelper.ensureChannel(this)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. Notification Channel
        val nCh = MethodChannel(messenger, NOTIF_CHANNEL)
        notifChannel = nCh
        nCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureChannel" -> {
                    NfOfficeNotifHelper.ensureChannel(this)
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh Office"
                    val body = call.argument<String>("body") ?: ""
                    val refId = call.argument<String>("refId") ?: ""
                    val evt = call.argument<String>("eventType") ?: "office"
                    NfOfficeNotifHelper.showNotification(this, title, body, refId, evt)
                    result.success(true)
                }
                "consumeInitialTap" -> {
                    val data = pendingInitialTap
                    pendingInitialTap = null
                    result.success(data)
                }
                else -> result.notImplemented()
            }
        }

        // 2. In-App OTA Updater + Battery Channel
        MethodChannel(messenger, UPDATER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppVersionInfo" -> {
                    try {
                        val pInfo = packageManager.getPackageInfo(packageName, 0)
                        val vCode: Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pInfo.versionCode.toLong()
                        }
                        result.success(mapOf("versionName" to (pInfo.versionName ?: ""), "versionCode" to vCode.toInt()))
                    } catch (e: Throwable) {
                        result.error("VER_ERR", e.message ?: "Gagal membaca versi", null)
                    }
                }
                "getUpdateCacheDir" -> {
                    try {
                        val dir = File(cacheDir, "updates")
                        if (!dir.exists()) dir.mkdirs()
                        result.success(dir.absolutePath)
                    } catch (e: Throwable) {
                        result.error("DIR_ERR", e.message ?: "Gagal menyiapkan folder update", null)
                    }
                }
                "canRequestPackageInstalls" -> {
                    val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else true
                    result.success(allowed)
                }
                "openUnknownSourcesSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(i)
                        }
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("SETTINGS_ERR", e.message ?: "Gagal membuka pengaturan izin", null)
                    }
                }
                "isIgnoringBatteryOptimizations" -> {
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                    } else true
                    result.success(ok)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(i)
                        }
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(true)
                    }
                }
                "installApk" -> {
                    val path = (call.argument<String>("path") ?: "").trim()
                    try {
                        val file = File(path)
                        if (!file.exists() || file.length() < 100000L) {
                            result.error("INVALID_APK", "File APK tidak lengkap", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(this, "$packageName.nf_updater_provider", file)
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("INSTALL_ERR", e.message ?: "Gagal membuka pemasang APK", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 3. Native MediaStore Downloader ke Download/NutriFresh
        MethodChannel(messenger, FILES_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val rawName = (call.argument<String>("fileName") ?: "NutriFresh_Office.xlsx").trim()
                    val mime = (call.argument<String>("mimeType") ?: "application/octet-stream").trim()
                    val rawSub = (call.argument<String>("subFolder") ?: "NutriFresh").trim()
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("EMPTY_BYTES", "Isi file kosong.", null)
                        return@setMethodCallHandler
                    }
                    val safeName = rawName.replace(Regex("[^A-Za-z0-9._\\- ()]"), "_").ifBlank { "NutriFresh_Office" }
                    val cleanSub = rawSub.replace(Regex("[^A-Za-z0-9_\\-]"), "")
                    ioExecutor.execute {
                        try {
                            val outMap: Map<String, Any> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val relPath = if (cleanSub.isNotEmpty()) {
                                    "${Environment.DIRECTORY_DOWNLOADS}/$cleanSub"
                                } else {
                                    Environment.DIRECTORY_DOWNLOADS
                                }
                                val values = ContentValues().apply {
                                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                                    put(MediaStore.Downloads.MIME_TYPE, mime)
                                    put(MediaStore.Downloads.RELATIVE_PATH, relPath)
                                    put(MediaStore.Downloads.IS_PENDING, 1)
                                }
                                val resolver = contentResolver
                                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                    ?: throw IllegalStateException("Gagal membuat berkas di folder Download.")
                                try {
                                    resolver.openOutputStream(uri)?.use { out ->
                                        out.write(bytes)
                                        out.flush()
                                    } ?: throw IllegalStateException("Gagal menulis stream berkas.")
                                    resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
                                    var finalName = safeName
                                    try {
                                        resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c ->
                                            if (c.moveToFirst()) {
                                                val n = c.getString(0)
                                                if (!n.isNullOrBlank()) finalName = n
                                            }
                                        }
                                    } catch (_: Throwable) {}
                                    mapOf(
                                        "uri" to uri.toString(),
                                        "displayPath" to "$relPath/$finalName",
                                        "fileName" to finalName,
                                        "savedDirectly" to true
                                    )
                                } catch (wErr: Throwable) {
                                    try { resolver.delete(uri, null, null) } catch (_: Throwable) {}
                                    throw wErr
                                }
                            } else {
                                @Suppress("DEPRECATION")
                                val pubDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                                var targetDir = if (cleanSub.isNotEmpty()) File(pubDir, cleanSub) else pubDir
                                if (!targetDir.exists()) targetDir.mkdirs()
                                if (!targetDir.canWrite()) {
                                    val appDl = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: cacheDir
                                    targetDir = if (cleanSub.isNotEmpty()) File(appDl, cleanSub) else appDl
                                    if (!targetDir.exists()) targetDir.mkdirs()
                                }
                                val outFile = File(targetDir, safeName)
                                outFile.writeBytes(bytes)
                                try {
                                    MediaScannerConnection.scanFile(this@MainActivity, arrayOf(outFile.absolutePath), arrayOf(mime), null)
                                } catch (_: Throwable) {}
                                val uriStr = try {
                                    FileProvider.getUriForFile(this@MainActivity, "$packageName.nf_updater_provider", outFile).toString()
                                } catch (_: Throwable) {
                                    Uri.fromFile(outFile).toString()
                                }
                                mapOf(
                                    "uri" to uriStr,
                                    "displayPath" to "Download/${if (cleanSub.isNotEmpty()) "$cleanSub/" else ""}$safeName",
                                    "fileName" to safeName,
                                    "savedDirectly" to true
                                )
                            }
                            mainHandler.post { result.success(outMap) }
                        } catch (e: Throwable) {
                            mainHandler.post {
                                result.error("SAVE_ERR", e.message ?: "Gagal menyimpan file ke Download", null)
                            }
                        }
                    }
                }
                "openDownloadedUri" -> {
                    val uriStr = (call.argument<String>("uri") ?: "").trim()
                    val mime = (call.argument<String>("mimeType") ?: "*/*").trim()
                    if (uriStr.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(Uri.parse(uriStr), mime)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(viewIntent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 4. Channel Lompat Langsung ke Saklar Izin Perangkat Android
        MethodChannel(messenger, SETTINGS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openDirectSetting" -> {
                    val target = (call.argument<String>("target") ?: "app_details").trim().lowercase()
                    result.success(openDirectSetting(target))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openDirectSetting(target: String): String {
        fun openAppDetails(highlightPerm: Boolean): String {
            return try {
                val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", packageName, null)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (highlightPerm) {
                        putExtra(":settings:fragment_args_key", "permission_settings")
                        val b = Bundle().apply {
                            putString(":settings:fragment_args_key", "permission_settings")
                        }
                        putExtra(":settings:show_fragment_args", b)
                    }
                }
                startActivity(i)
                "app_details"
            } catch (_: Throwable) {
                "failed"
            }
        }

        return when (target) {
            "notification" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    try {
                        val i = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            putExtra("app_package", packageName)
                            putExtra("app_uid", applicationInfo.uid)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(i)
                        return "direct_toggle"
                    } catch (_: Throwable) {}
                }
                openAppDetails(false)
            }
            "location_service" -> {
                try {
                    val i = Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(i)
                    return "direct_toggle"
                } catch (_: Throwable) {}
                openAppDetails(true)
            }
            "location", "camera", "photos" -> {
                try {
                    val miui = Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                        putExtra("extra_pkgname", packageName)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(miui)
                    return "direct_permissions"
                } catch (_: Throwable) {}
                openAppDetails(true)
            }
            else -> openAppDetails(true)
        }
    }

    private fun captureTapFromIntent(intent: Intent?, emitImmediately: Boolean) {
        if (intent == null) return
        val ref = (intent.getStringExtra("ref_id") ?: intent.getStringExtra("order_id") ?: "").trim()
        val evt = (intent.getStringExtra("event_type") ?: "").trim()
        if (ref.isEmpty() && evt.isEmpty()) return
        val payload = mapOf("refId" to ref, "eventType" to evt)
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
    for sub in ("drawable", "drawable-v21", "values", "xml"):
        (res_dir / sub).mkdir(parents=True, exist_ok=True)
    (res_dir / "drawable" / "ic_stat_nutrifresh.xml").write_text(NOTIF_ICON_XML, encoding="utf-8")
    (res_dir / "drawable" / "launch_background.xml").write_text(LAUNCH_BG_XML, encoding="utf-8")
    (res_dir / "drawable-v21" / "launch_background.xml").write_text(LAUNCH_BG_XML, encoding="utf-8")
    (res_dir / "values" / "nf_notif_colors.xml").write_text(NOTIF_COLORS_XML, encoding="utf-8")
    (res_dir / "xml" / "nf_updater_paths.xml").write_text(NF_UPDATER_PATHS_XML, encoding="utf-8")


def patch_native_kotlin(android_dir: Path) -> str:
    src_root = android_dir / "app" / "src" / "main"
    kt_candidates = [
        p
        for base in (src_root / "kotlin", src_root / "java")
        if base.exists()
        for p in base.rglob("MainActivity.kt")
    ]
    if not kt_candidates:
        pkg_dir = src_root / "kotlin" / "id" / "my" / "nutrifresh" / "office"
        pkg_dir.mkdir(parents=True, exist_ok=True)
        kt_pkg = PACKAGE_ID
    else:
        kt_file = kt_candidates[0]
        raw = kt_file.read_text(encoding="utf-8")
        pkg_match = re.search(r"^\s*package\s+([A-Za-z0-9_.]+)", raw, flags=re.MULTILINE)
        kt_pkg = pkg_match.group(1) if pkg_match else PACKAGE_ID
        pkg_dir = kt_file.parent

    pkg_line = f"package {kt_pkg}\n\n"
    for fname, tpl in [
        ("NfOfficeNotifHelper.kt", NF_OFFICE_NOTIF_HELPER_KT),
        ("NfOfficePushDataReceiver.kt", NF_OFFICE_PUSH_RECEIVER_KT),
        ("MainActivity.kt", MAIN_ACTIVITY_KT),
    ]:
        (pkg_dir / fname).write_text(tpl.replace("__PKG_LINE__", pkg_line), encoding="utf-8")
    print(f"[office-native] Wrote 3 Kotlin files in {pkg_dir} (package {kt_pkg})")
    return kt_pkg


def ensure_package_id(android_dir: Path) -> None:
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if not gp.exists():
            continue
        txt = gp.read_text(encoding="utf-8")
        new_txt = re.sub(r'(applicationId\s*=\s*")[^"]+(")', rf'\g<1>{PACKAGE_ID}\2', txt)
        new_txt = re.sub(r'(applicationId\s+")[^"]+(")', rf'\g<1>{PACKAGE_ID}\2', new_txt)
        if new_txt != txt:
            gp.write_text(new_txt, encoding="utf-8")


def patch_google_services(android_dir: Path) -> int:
    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[office-native] FIREBASE_GOOGLE_SERVICES_JSON not set — skipping google-services.json")
        return 0
    try:
        parsed = json.loads(raw_gs)
    except json.JSONDecodeError as exc:
        print(f"[office-native] Invalid FIREBASE_GOOGLE_SERVICES_JSON: {exc}", file=sys.stderr)
        return 1

    clients = parsed.get("client")
    if isinstance(clients, list) and clients:
        has_pkg = any(
            isinstance(c, dict)
            and c.get("client_info", {}).get("android_client_info", {}).get("package_name") == PACKAGE_ID
            for c in clients
        )
        if not has_pkg:
            clone = json.loads(json.dumps(clients[0]))
            clone.setdefault("client_info", {}).setdefault("android_client_info", {})["package_name"] = PACKAGE_ID
            clients.append(clone)
            print(f"[office-native] Added client alias '{PACKAGE_ID}' into google-services.json.")

    gs_out = android_dir / "app" / "google-services.json"
    gs_out.parent.mkdir(parents=True, exist_ok=True)
    gs_out.write_text(json.dumps(parsed, indent=2), encoding="utf-8")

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
    print("[office-native] Configured google-services.json + Gradle plugin.")
    return 0


def patch_ios_plist(app_dir: Path) -> None:
    plist = app_dir / "ios" / "Runner" / "Info.plist"
    if not plist.exists():
        return
    p = plist.read_text(encoding="utf-8")
    p = re.sub(
        r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)",
        rf"\g<1>{APP_LABEL}\2",
        p,
    )
    if PACKAGE_ID not in p:
        url_types = (
            "\t<key>CFBundleURLTypes</key>\n"
            "\t<array>\n"
            "\t\t<dict>\n"
            "\t\t\t<key>CFBundleTypeRole</key>\n"
            "\t\t\t<string>Editor</string>\n"
            "\t\t\t<key>CFBundleURLSchemes</key>\n"
            "\t\t\t<array>\n"
            f"\t\t\t\t<string>{PACKAGE_ID}</string>\n"
            "\t\t\t</array>\n"
            "\t\t</dict>\n"
            "\t</array>\n"
            "</dict>"
        )
        idx = p.rfind("</dict>")
        if idx != -1:
            p = p[:idx] + url_types + p[idx + 7:]
    plist.write_text(p, encoding="utf-8")


def patch_manifest(android_dir: Path, kt_pkg: str) -> None:
    manifest_path = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.exists():
        return
    m = manifest_path.read_text(encoding="utf-8")
    m = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', m, count=1)
    if 'android:launchMode=' in m:
        m = re.sub(r'android:launchMode="[^"]*"', 'android:launchMode="singleTask"', m, count=1)

    perms = [
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.VIBRATE"/>',
        '<uses-permission android:name="android.permission.WAKE_LOCK"/>',
        '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>',
        '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>',
        '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>',
        '<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>',
    ]
    for tag in perms:
        key = tag.split('android:name="')[1].split('"')[0]
        if key not in m:
            m = m.replace("<application", f"    {tag}\n    <application", 1)

    if 'android:usesCleartextTraffic=' not in m:
        m = m.replace("<application", '<application\n        android:usesCleartextTraffic="false"', 1)
    if 'android:allowBackup=' not in m:
        m = m.replace("<application", '<application\n        android:allowBackup="false"', 1)

    if f'android:scheme="{PACKAGE_ID}"' not in m:
        intent_block = f"""
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="{PACKAGE_ID}" android:host="login-callback" />
            </intent-filter>"""
        m = m.replace("</activity>", intent_block + "\n        </activity>", 1)

    if 'android:scheme="whatsapp"' not in m and "</manifest>" in m:
        queries = (
            "\n    <queries>\n"
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="http" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="whatsapp" /></intent>\n'
            '        <package android:name="com.whatsapp" />\n'
            '        <package android:name="com.whatsapp.w4b" />\n'
            "    </queries>"
        )
        m = m.replace("</manifest>", queries + "\n</manifest>", 1)

    extras = []
    if "nf_updater_provider" not in m:
        extras.append(
            """        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.nf_updater_provider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/nf_updater_paths" />
        </provider>"""
        )
    if "NfOfficePushDataReceiver" not in m:
        extras.append(
            f"""        <receiver
            android:name="{kt_pkg}.NfOfficePushDataReceiver"
            android:exported="true"
            android:permission="com.google.android.c2dm.permission.SEND">
            <intent-filter android:priority="999">
                <action android:name="com.google.android.c2dm.intent.RECEIVE" />
            </intent-filter>
        </receiver>"""
        )
    if "default_notification_channel_id" not in m:
        extras.append(
            """        <meta-data
            android:name="com.google.firebase.messaging.default_notification_channel_id"
            android:value="nutrifresh_office_alerts" />
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_icon"
            android:resource="@drawable/ic_stat_nutrifresh" />
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_color"
            android:resource="@color/nf_notif_accent" />"""
        )
    if extras:
        m = m.replace("</application>", "\n" + "\n".join(extras) + "\n    </application>", 1)

    manifest_path.write_text(m, encoding="utf-8")
    print("[office-native] Patched AndroidManifest.xml cleanly.")


def main() -> int:
    proj = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_ios_plist(proj)
    android_dir = proj / "android"
    if not android_dir.exists():
        print(f"[office-native] ERROR: {android_dir} not found", file=sys.stderr)
        return 1
    patch_android_resources(android_dir)
    kt_pkg = patch_native_kotlin(android_dir)
    ensure_package_id(android_dir)
    patch_manifest(android_dir, kt_pkg)
    return patch_google_services(android_dir)


if __name__ == "__main__":
    raise SystemExit(main())
