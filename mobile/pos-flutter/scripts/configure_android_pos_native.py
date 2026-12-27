import json
import os
import re
import sys
from pathlib import Path

# Package ID permanen resmi NutriFresh POS (menggantikan WebView POS lama).
PACKAGE_ID = "id.my.nutrifresh.pos"
APP_LABEL = "NutriFresh POS"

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
    <color name="nf_notif_accent">#0F766E</color>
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
            <solid android:color="#0F766E" />
        </shape>
    </item>
</layer-list>
'''

PROGUARD_RULES = '''# Preserve Google ML Kit Barcode Scanner & AndroidX CameraX classes in Release R8 builds
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class androidx.camera.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn androidx.camera.**
-dontwarn com.google.android.gms.**
'''

NF_POS_NOTIF_HELPER_KT = r'''__PKG_LINE__import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat

object NfPosNotifHelper {
    const val CHANNEL_ID = "nutrifresh_pos_alerts"
    const val CHANNEL_NAME = "Notifikasi Pesanan & Kasir POS"
    val ACCENT_COLOR: Int = 0xFF0F766E.toInt()
    private const val PREFS_NAME = "nf_pos_push_prefs"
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
                    description = "Pesanan online baru, bukti bayar, chat pelanggan & info kasir NutriFresh POS"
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
            630000 + positiveHashBucket(cleanRef)
        } else {
            530000 + positiveHashBucket("$title|$body")
        }
        val launchIntent = (context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            if (cleanRef.isNotEmpty()) {
                putExtra("order_id", cleanRef)
                putExtra("ref_id", cleanRef)
            }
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
            .setContentTitle(title.ifBlank { "NutriFresh POS" })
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

NF_POS_PUSH_RECEIVER_KT = r'''__PKG_LINE__import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NfPosPushDataReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val extras = intent?.extras ?: return
        if (MainActivity.isForeground) return
        val title = (extras.getString("title") ?: extras.getString("gcm.notification.title") ?: "").trim()
        val body = (extras.getString("body") ?: extras.getString("gcm.notification.body") ?: "").trim()
        if (title.isEmpty() && body.isEmpty()) return
        val dedupe = (extras.getString("dedupe_key") ?: extras.getString("outbox_id") ?: "$title|$body").trim()
        if (NfPosNotifHelper.isDuplicate(context, dedupe)) return
        val refId = (extras.getString("order_id") ?: extras.getString("order_code") ?: "").trim()
        val evt = (extras.getString("event_type") ?: "order").trim()
        NfPosNotifHelper.showNotification(context, title, body, refId, evt)
    }
}
'''

MAIN_ACTIVITY_KT = r'''__PKG_LINE__import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val PRINTER_CHANNEL = "id.my.nutrifresh.pos/printer"
        private const val AUDIO_CHANNEL = "id.my.nutrifresh.pos/audio"
        private const val NOTIF_CHANNEL = "id.my.nutrifresh.pos/notif"
        private const val UPDATER_CHANNEL = "id.my.nutrifresh.pos/updater"
        private const val FILES_CHANNEL = "id.my.nutrifresh.pos/files"
        private const val SETTINGS_CHANNEL = "id.my.nutrifresh/settings"
        private const val REQ_BT_PERMS = 9412
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

        @Volatile
        var isForeground: Boolean = false
    }

    private val printExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var notifChannel: MethodChannel? = null
    private var pendingInitialTap: Map<String, String>? = null
    private var pendingBtPermResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NfPosNotifHelper.ensureChannel(this)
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
        printExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun hasBluetoothPerms(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_BT_PERMS) {
            val granted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingBtPermResult?.success(granted || hasBluetoothPerms())
            pendingBtPermResult = null
        }
    }

    private fun resolveBluetoothAdapter(): BluetoothAdapter? {
        return try {
            val mgr = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            mgr?.adapter
        } catch (_: Throwable) {
            null
        }
    }

    @SuppressLint("MissingPermission")
    private fun openRfcommSocket(device: BluetoothDevice): BluetoothSocket {
        val primary = device.createRfcommSocketToServiceRecord(SPP_UUID)
        return try {
            primary.connect()
            primary
        } catch (firstErr: Throwable) {
            try { primary.close() } catch (_: Throwable) {}
            try {
                val m = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                val fallback = m.invoke(device, 1) as BluetoothSocket
                fallback.connect()
                fallback
            } catch (_: Throwable) {
                throw firstErr
            }
        }
    }

    @SuppressLint("MissingPermission", "BatteryLife")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NfPosNotifHelper.ensureChannel(this)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. Printer Thermal Bluetooth SPP Channel (background thread, chunked flush 512B)
        MethodChannel(messenger, PRINTER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasBluetoothPermissions" -> result.success(hasBluetoothPerms())
                "requestBluetoothPermissions" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !hasBluetoothPerms()) {
                        pendingBtPermResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.BLUETOOTH_CONNECT,
                                Manifest.permission.BLUETOOTH_SCAN
                            ),
                            REQ_BT_PERMS
                        )
                    } else {
                        result.success(true)
                    }
                }
                "isBluetoothEnabled" -> {
                    val adapter = resolveBluetoothAdapter()
                    result.success(adapter != null && adapter.isEnabled)
                }
                "listBondedPrinters" -> {
                    if (!hasBluetoothPerms()) {
                        result.success("[]")
                        return@setMethodCallHandler
                    }
                    try {
                        val adapter = resolveBluetoothAdapter()
                        val arr = JSONArray()
                        adapter?.bondedDevices?.forEach { dev ->
                            arr.put(JSONObject().apply {
                                put("name", dev.name ?: "Perangkat Bluetooth")
                                put("address", dev.address ?: "")
                                put("majorClass", dev.bluetoothClass?.majorDeviceClass ?: 0)
                            })
                        }
                        result.success(arr.toString())
                    } catch (_: Throwable) {
                        result.success("[]")
                    }
                }
                "testConnect" -> {
                    val address = (call.argument<String>("address") ?: "").trim()
                    if (address.isEmpty()) {
                        result.success("Alamat Bluetooth printer tidak valid.")
                        return@setMethodCallHandler
                    }
                    if (!hasBluetoothPerms()) {
                        result.success("Izin Bluetooth belum diberikan. Aktifkan di Pengaturan Printer.")
                        return@setMethodCallHandler
                    }
                    printExecutor.execute {
                        var outcome = "OK"
                        try {
                            val adapter = resolveBluetoothAdapter()
                            if (adapter == null || !adapter.isEnabled) {
                                outcome = "Bluetooth HP/Tablet sedang mati. Nyalakan Bluetooth terlebih dahulu."
                            } else {
                                try { adapter.cancelDiscovery() } catch (_: Throwable) {}
                                val device = adapter.getRemoteDevice(address)
                                val socket = openRfcommSocket(device)
                                try {
                                    Thread.sleep(80)
                                } finally {
                                    try { socket.close() } catch (_: Throwable) {}
                                }
                            }
                        } catch (_: Throwable) {
                            outcome = "Printer tidak merespons (mati / di luar jangkauan). Pastikan printer menyala & dekat perangkat."
                        }
                        mainHandler.post { result.success(outcome) }
                    }
                }
                "printBase64" -> {
                    val address = (call.argument<String>("address") ?: "").trim()
                    val b64 = (call.argument<String>("base64") ?: "").trim()
                    if (address.isEmpty() || b64.isEmpty()) {
                        result.success("Alamat printer atau data cetak kosong.")
                        return@setMethodCallHandler
                    }
                    if (!hasBluetoothPerms()) {
                        result.success("Izin Bluetooth belum diberikan. Aktifkan di Pengaturan Printer.")
                        return@setMethodCallHandler
                    }
                    printExecutor.execute {
                        var outcome = "OK"
                        try {
                            val rawBytes = Base64.decode(b64, Base64.DEFAULT)
                            val adapter = resolveBluetoothAdapter()
                            if (adapter == null || !adapter.isEnabled) {
                                outcome = "Bluetooth HP/Tablet sedang mati. Nyalakan Bluetooth terlebih dahulu."
                            } else {
                                try { adapter.cancelDiscovery() } catch (_: Throwable) {}
                                val device = adapter.getRemoteDevice(address)
                                val socket = openRfcommSocket(device)
                                try {
                                    val out = socket.outputStream
                                    val chunkSize = 512
                                    var offset = 0
                                    while (offset < rawBytes.size) {
                                        val len = minOf(chunkSize, rawBytes.size - offset)
                                        out.write(rawBytes, offset, len)
                                        out.flush()
                                        offset += len
                                        Thread.sleep(16)
                                    }
                                    Thread.sleep(260)
                                    out.close()
                                } finally {
                                    try { socket.close() } catch (_: Throwable) {}
                                }
                            }
                        } catch (_: Throwable) {
                            outcome = "Gagal mencetak: printer tidak merespons. Pastikan printer menyala & berada di dekat perangkat."
                        }
                        mainHandler.post { result.success(outcome) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 2. Audio Chime Channel (Alarm Order Masuk & Sukses Bayar)
        MethodChannel(messenger, AUDIO_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "playOrderChime" -> {
                    printExecutor.execute {
                        try {
                            val tg = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 90)
                            tg.startTone(ToneGenerator.TONE_PROP_BEEP2, 220)
                            Thread.sleep(260)
                            tg.startTone(ToneGenerator.TONE_PROP_ACK, 260)
                            Thread.sleep(300)
                            tg.release()
                        } catch (_: Throwable) {}
                    }
                    result.success(true)
                }
                "playSuccessBeep" -> {
                    printExecutor.execute {
                        try {
                            val tg = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 75)
                            tg.startTone(ToneGenerator.TONE_PROP_ACK, 150)
                            Thread.sleep(180)
                            tg.release()
                        } catch (_: Throwable) {}
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // 3. Notif Channel
        val nCh = MethodChannel(messenger, NOTIF_CHANNEL)
        notifChannel = nCh
        nCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureChannel" -> {
                    NfPosNotifHelper.ensureChannel(this)
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh POS"
                    val body = call.argument<String>("body") ?: ""
                    val refId = call.argument<String>("refId") ?: ""
                    val evt = call.argument<String>("eventType") ?: "order"
                    NfPosNotifHelper.showNotification(this, title, body, refId, evt)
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

        // 4. In-App OTA APK Updater + Battery Channel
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

        // 5. Native Download ke Folder Publik Download/NutriFresh (MediaStore API 29+ tanpa izin runtime)
        MethodChannel(messenger, FILES_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val rawName = (call.argument<String>("fileName") ?: "NutriFresh_File.xlsx").trim()
                    val mime = (call.argument<String>("mimeType") ?: "application/octet-stream").trim()
                    val rawSub = (call.argument<String>("subFolder") ?: "NutriFresh").trim()
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("EMPTY_BYTES", "Isi file kosong.", null)
                        return@setMethodCallHandler
                    }
                    val safeName = rawName.replace(Regex("[^A-Za-z0-9._\\- ()]"), "_").ifBlank { "NutriFresh_File" }
                    val cleanSub = rawSub.replace(Regex("[^A-Za-z0-9_\\-]"), "")
                    printExecutor.execute {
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
                                    val doneVals = ContentValues().apply {
                                        put(MediaStore.Downloads.IS_PENDING, 0)
                                    }
                                    resolver.update(uri, doneVals, null, null)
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
                                    MediaScannerConnection.scanFile(this, arrayOf(outFile.absolutePath), arrayOf(mime), null)
                                } catch (_: Throwable) {}
                                val uriStr = try {
                                    FileProvider.getUriForFile(this, "$packageName.nf_updater_provider", outFile).toString()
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

        // 6. Channel Lompat Langsung ke Saklar Izin Perangkat Android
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
            "bluetooth_service" -> {
                try {
                    val i = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(i)
                    return "direct_toggle"
                } catch (_: Throwable) {}
                openAppDetails(true)
            }
            "location", "camera", "photos", "bluetooth" -> {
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
        val ref = (intent.getStringExtra("order_id") ?: intent.getStringExtra("ref_id") ?: "").trim()
        val evt = (intent.getStringExtra("event_type") ?: "").trim()
        if (ref.isEmpty() && evt.isEmpty()) return
        val payload = mapOf("orderId" to ref, "refId" to ref, "eventType" to evt)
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
    print("[pos-native] Wrote notification icon, emerald launch_background (#0F766E), colors & updater paths.")


def patch_native_kotlin(android_dir: Path) -> str:
    src_root = android_dir / "app" / "src" / "main"
    kt_candidates = [
        p
        for base in (src_root / "kotlin", src_root / "java")
        if base.exists()
        for p in base.rglob("MainActivity.kt")
    ]
    if not kt_candidates:
        pkg_dir = src_root / "kotlin" / "id" / "my" / "nutrifresh" / "pos"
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
        ("NfPosNotifHelper.kt", NF_POS_NOTIF_HELPER_KT),
        ("NfPosPushDataReceiver.kt", NF_POS_PUSH_RECEIVER_KT),
        ("MainActivity.kt", MAIN_ACTIVITY_KT),
    ]:
        (pkg_dir / fname).write_text(tpl.replace("__PKG_LINE__", pkg_line), encoding="utf-8")
    print(f"[pos-native] Wrote 3 Kotlin native files in {pkg_dir} (package {kt_pkg})")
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
            print(f"[pos-native] Ensured applicationId = {PACKAGE_ID} in {gp.name}")


def patch_manifest(android_dir: Path, kt_pkg: str) -> None:
    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        return
    mt = manifest.read_text(encoding="utf-8")
    mt = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', mt, count=1)
    if 'android:launchMode=' in mt:
        mt = re.sub(r'android:launchMode="[^"]*"', 'android:launchMode="singleTask"', mt, count=1)

    perms = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.ACCESS_FINE_LOCATION",
        "android.permission.ACCESS_COARSE_LOCATION",
        "android.permission.CAMERA",
        "android.permission.READ_MEDIA_IMAGES",
        "android.permission.POST_NOTIFICATIONS",
        "android.permission.VIBRATE",
        "android.permission.WAKE_LOCK",
        "android.permission.BLUETOOTH",
        "android.permission.BLUETOOTH_ADMIN",
        "android.permission.BLUETOOTH_CONNECT",
        "android.permission.BLUETOOTH_SCAN",
        "android.permission.REQUEST_INSTALL_PACKAGES",
        "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
    ]
    missing = [f'    <uses-permission android:name="{p}" />' for p in perms if p not in mt]
    if missing and "<application" in mt:
        mt = mt.replace("<application", "\n".join(missing) + "\n\n    <application", 1)

    if "READ_EXTERNAL_STORAGE" not in mt and "<application" in mt:
        mt = mt.replace(
            "<application",
            '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />\n'
            '    <uses-feature android:name="android.hardware.camera" android:required="false" />\n'
            '    <uses-feature android:name="android.hardware.bluetooth" android:required="false" />\n\n    <application',
            1,
        )

    if 'android:usesCleartextTraffic=' not in mt and "<application" in mt:
        mt = mt.replace("<application", '<application\n        android:usesCleartextTraffic="false"', 1)
    if 'android:allowBackup=' not in mt and "<application" in mt:
        mt = mt.replace("<application", '<application\n        android:allowBackup="false"', 1)

    if f'android:scheme="{PACKAGE_ID}"' not in mt and "</activity>" in mt:
        oauth = (
            "\n            <intent-filter>\n"
            '                <action android:name="android.intent.action.VIEW" />\n'
            '                <category android:name="android.intent.category.DEFAULT" />\n'
            '                <category android:name="android.intent.category.BROWSABLE" />\n'
            f'                <data android:scheme="{PACKAGE_ID}" android:host="login-callback" />\n'
            "            </intent-filter>"
        )
        mt = mt.replace("</activity>", oauth + "\n        </activity>", 1)

    if 'android:scheme="whatsapp"' not in mt and "</manifest>" in mt:
        queries = (
            "\n    <queries>\n"
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="http" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="whatsapp" /></intent>\n'
            '        <package android:name="com.whatsapp" />\n'
            '        <package android:name="com.whatsapp.w4b" />\n'
            "    </queries>"
        )
        mt = mt.replace("</manifest>", queries + "\n</manifest>", 1)

    prefix = f"{kt_pkg}." if kt_pkg else "."
    blocks = []
    if "default_notification_channel_id" not in mt:
        blocks.append(
            '        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
            '            android:value="nutrifresh_pos_alerts" />'
        )
    if "default_notification_icon" not in mt:
        blocks.append(
            '        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_icon"\n'
            '            android:resource="@drawable/ic_stat_nutrifresh" />'
        )
    if "default_notification_color" not in mt:
        blocks.append(
            '        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_color"\n'
            '            android:resource="@color/nf_notif_accent" />'
        )
    if "NfPosPushDataReceiver" not in mt:
        blocks.append(
            '        <receiver\n'
            f'            android:name="{prefix}NfPosPushDataReceiver"\n'
            '            android:exported="true"\n'
            '            android:permission="com.google.android.c2dm.permission.SEND">\n'
            '            <intent-filter>\n'
            '                <action android:name="com.google.android.c2dm.intent.RECEIVE" />\n'
            '            </intent-filter>\n'
            '        </receiver>'
        )
    if "nf_updater_provider" not in mt:
        blocks.append(
            '        <provider\n'
            '            android:name="androidx.core.content.FileProvider"\n'
            '            android:authorities="${applicationId}.nf_updater_provider"\n'
            '            android:exported="false"\n'
            '            android:grantUriPermissions="true">\n'
            '            <meta-data\n'
            '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
            '                android:resource="@xml/nf_updater_paths" />\n'
            '        </provider>'
        )
    if blocks and "</application>" in mt:
        mt = mt.replace("</application>", "\n" + "\n".join(blocks) + "\n    </application>", 1)

    manifest.write_text(mt, encoding="utf-8")
    print(f"[pos-native] Updated AndroidManifest.xml ({len(missing)} perms, {len(blocks)} components).")


def patch_google_services(android_dir: Path) -> int:
    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[pos-native] FIREBASE_GOOGLE_SERVICES_JSON not set -> skipped.")
        return 0
    try:
        parsed = json.loads(raw_gs)
    except json.JSONDecodeError as exc:
        print(f"[pos-native] Invalid FIREBASE_GOOGLE_SERVICES_JSON: {exc}")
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
            print(f"[pos-native] Added client alias '{PACKAGE_ID}' into google-services.json.")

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
    ios_keys = (
        "\t<key>NSCameraUsageDescription</key>\n"
        "\t<string>Digunakan untuk memindai barcode timbangan, QR Member, dan foto bukti pembayaran.</string>\n"
        "\t<key>NSPhotoLibraryUsageDescription</key>\n"
        "\t<string>Digunakan untuk melampirkan bukti transfer QRIS atau foto produk.</string>\n"
        "\t<key>NSBluetoothAlwaysUsageDescription</key>\n"
        "\t<string>Digunakan untuk mencetak struk ke printer thermal Bluetooth.</string>\n"
    )
    if "NSCameraUsageDescription" not in p:
        idx = p.rfind("</dict>")
        if idx != -1:
            p = p[:idx] + ios_keys + p[idx:]
    plist.write_text(p, encoding="utf-8")


def patch_proguard(android_dir: Path) -> None:
    rules = android_dir / "app" / "proguard-rules.pro"
    rules.parent.mkdir(parents=True, exist_ok=True)
    rules.write_text(PROGUARD_RULES, encoding="utf-8")

    kts = android_dir / "app" / "build.gradle.kts"
    if kts.exists():
        txt = kts.read_text(encoding="utf-8")
        if "proguard-rules.pro" not in txt:
            txt = re.sub(
                r"(release\s*\{)",
                r'\1\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                txt,
                count=1,
            )
            kts.write_text(txt, encoding="utf-8")
    groovy = android_dir / "app" / "build.gradle"
    if groovy.exists():
        txt = groovy.read_text(encoding="utf-8")
        if "proguard-rules.pro" not in txt:
            txt = re.sub(
                r"(release\s*\{)",
                r"\1\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
                txt,
                count=1,
            )
            groovy.write_text(txt, encoding="utf-8")
    print("[pos-native] Wrote proguard-rules.pro for ML Kit Barcode Scanner & CameraX.")


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_ios_plist(app_dir)
    android_dir = app_dir / "android"
    if not android_dir.exists():
        return 0
    ensure_package_id(android_dir)
    patch_proguard(android_dir)
    patch_android_resources(android_dir)
    kt_pkg = patch_native_kotlin(android_dir)
    patch_manifest(android_dir, kt_pkg)
    return patch_google_services(android_dir)


if __name__ == "__main__":
    raise SystemExit(main())
