import json
import os
import re
import sys
from pathlib import Path

OFFICIAL_PACKAGE_ID = "id.my.nutrifresh.staff"
APP_LABEL = "NutriFresh Staff"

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
</paths>
'''

NF_STAFF_NOTIF_HELPER_KT = r'''__PKG_LINE__import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import org.json.JSONArray
import org.json.JSONObject

object NfStaffNotifHelper {
    const val CHANNEL_ID = "nutrifresh_staff_alerts"
    const val CHANNEL_NAME = "Notifikasi Staff, Antaran & Pengingat"
    const val REPLY_KEY = "nf_staff_direct_reply_text"
    const val DEFAULT_REPLY_URL = "https://dsidhlpgdanmgndrbksx.supabase.co/functions/v1/send-push"
    const val DEFAULT_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o"
    val ACCENT_COLOR: Int = 0xFF0F766E.toInt()

    private const val PREFS_NAME = "nf_staff_push_prefs"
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
                    description = "Tugas antaran baru, chat pelanggan, pengingat shift, dan dzikir NutriFresh Staff"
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

    fun resolveSmallIcon(context: Context): Int {
        val statId = context.resources.getIdentifier("ic_stat_nutrifresh", "drawable", context.packageName)
        if (statId != 0) return statId
        return context.applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
    }

    fun buildLaunchPendingIntent(
        context: Context,
        reqCode: Int,
        refId: String = "",
        eventType: String = ""
    ): PendingIntent {
        val launchIntent = (context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            if (refId.isNotEmpty()) {
                putExtra("order_id", refId)
                putExtra("ref_id", refId)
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
        return PendingIntent.getActivity(context, reqCode, launchIntent, pendingFlags)
    }

    fun appendChatHistory(context: Context, orderId: String, senderName: String, text: String, isSelf: Boolean) {
        try {
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val key = "chat_hist_$orderId"
            val arr = try { JSONArray(sp.getString(key, "[]") ?: "[]") } catch (_: Throwable) { JSONArray() }
            arr.put(JSONObject().apply {
                put("sender", senderName)
                put("text", text)
                put("ts", System.currentTimeMillis())
                put("self", isSelf)
            })
            val trimmed = JSONArray()
            val start = (arr.length() - 6).coerceAtLeast(0)
            for (i in start until arr.length()) trimmed.put(arr.get(i))
            sp.edit().putString(key, trimmed.toString()).apply()
        } catch (_: Throwable) {}
    }

    fun showChatNotification(
        context: Context,
        notifId: Int,
        orderId: String,
        convTitle: String,
        receiptToken: String,
        courierName: String,
        replyApiKey: String,
        silentUpdate: Boolean
    ) {
        try {
            ensureChannel(context)
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val me = Person.Builder().setName("Anda (Kurir)").build()
            val safeTitle = convTitle.ifBlank { "Chat Pesanan #$orderId" }
            val style = NotificationCompat.MessagingStyle(me).setConversationTitle(safeTitle)
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try { JSONArray(sp.getString("chat_hist_$orderId", "[]") ?: "[]") } catch (_: Throwable) { JSONArray() }
            var lastText = ""
            for (i in 0 until arr.length()) {
                val it = arr.optJSONObject(i) ?: continue
                val isSelf = it.optBoolean("self", false)
                val txt = it.optString("text", "")
                val ts = it.optLong("ts", System.currentTimeMillis())
                lastText = txt
                val p = if (isSelf) me else Person.Builder().setName(it.optString("sender", "Pelanggan")).build()
                style.addMessage(txt, ts, p)
            }

            val pi = buildLaunchPendingIntent(context, notifId, orderId, "chat")
            val b = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(resolveSmallIcon(context))
                .setColor(ACCENT_COLOR)
                .setContentTitle(safeTitle)
                .setContentText(lastText)
                .setStyle(style)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(pi)

            if (silentUpdate) {
                b.setSilent(true).setOnlyAlertOnce(true)
            } else {
                b.setDefaults(NotificationCompat.DEFAULT_ALL)
            }

            if (orderId.isNotEmpty() && receiptToken.isNotEmpty()) {
                val remoteInput = RemoteInput.Builder(REPLY_KEY)
                    .setLabel("Balas pelanggan...")
                    .build()
                val replyIntent = Intent(context, NfDirectReplyReceiver::class.java).apply {
                    putExtra("order_id", orderId)
                    putExtra("receipt_token", receiptToken)
                    putExtra("sender_name", courierName.ifBlank { "Kurir NutriFresh" })
                    putExtra("reply_apikey", replyApiKey.ifBlank { DEFAULT_ANON_KEY })
                    putExtra("notif_id", notifId)
                }
                val replyFlags = if (Build.VERSION.SDK_INT >= 31) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val replyPi = PendingIntent.getBroadcast(context, 810000 + (notifId % 100000), replyIntent, replyFlags)
                val action = NotificationCompat.Action.Builder(
                    android.R.drawable.ic_menu_send,
                    "Balas",
                    replyPi
                ).addRemoteInput(remoteInput).setAllowGeneratedReplies(true).build()
                b.addAction(action)
            }

            mgr.notify(notifId, b.build())
        } catch (_: Throwable) {}
    }

    fun showNotification(
        context: Context,
        title: String,
        body: String,
        refId: String = "",
        eventType: String = "",
        extras: Bundle? = null,
        fixedId: Int? = null
    ) {
        ensureChannel(context)
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val cleanRef = refId.replace("#", "").trim()
        val isChat = eventType.equals("chat", ignoreCase = true) ||
            title.contains("💬") || title.contains("Pesan dari") || title.contains("Chat dari")

        if (isChat && cleanRef.isNotEmpty() && fixedId == null) {
            val notifId = 710000 + positiveHashBucket(cleanRef)
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val senderName = (extras?.getString("sender_name") ?: "").trim().ifEmpty { "Pelanggan" }
            val chatText = (extras?.getString("chat_text") ?: "").trim().ifEmpty { body }
            var receiptToken = (extras?.getString("receipt_token") ?: "").trim()
            if (receiptToken.isNotEmpty()) {
                sp.edit().putString("tok_$cleanRef", receiptToken).apply()
            } else {
                receiptToken = sp.getString("tok_$cleanRef", "") ?: ""
            }
            val apiKey = (extras?.getString("reply_apikey") ?: "").trim().ifEmpty { DEFAULT_ANON_KEY }
            val courierName = (extras?.getString("courier_name") ?: "").trim().ifEmpty { "Kurir NutriFresh" }
            appendChatHistory(context, cleanRef, senderName, chatText, false)
            showChatNotification(context, notifId, cleanRef, title, receiptToken, courierName, apiKey, false)
            return
        }

        val notifId = fixedId ?: when {
            cleanRef.isNotEmpty() -> 610000 + positiveHashBucket(cleanRef)
            else -> 510000 + positiveHashBucket("$title|$body")
        }
        val pi = buildLaunchPendingIntent(context, notifId, cleanRef, eventType)
        val safeTitle = title.ifBlank { "NutriFresh Staff" }
        val notif = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(resolveSmallIcon(context))
            .setColor(ACCENT_COLOR)
            .setContentTitle(safeTitle)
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

NF_PUSH_RECEIVER_KT = r'''__PKG_LINE__import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Menangkap pesan data-only FCM NutriFresh Staff saat background/terminated
 * (tugas antaran baru, chat pelanggan + Direct Reply kurir, status ACC/pengumuman).
 */
class NfPushDataReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val extras = intent?.extras ?: return
        if (MainActivity.isForeground) return

        val title = (extras.getString("title")
            ?: extras.getString("gcm.notification.title")
            ?: "").trim()
        val body = (extras.getString("body")
            ?: extras.getString("gcm.notification.body")
            ?: "").trim()
        if (title.isEmpty() && body.isEmpty()) return

        val refId = (extras.getString("order_id")
            ?: extras.getString("ref_id")
            ?: extras.getString("order_code")
            ?: "").trim()
        val eventType = (extras.getString("event_type") ?: "").trim()
        val dedupeKey = (extras.getString("dedupe_key")
            ?: extras.getString("outbox_id")
            ?: extras.getString("google.message_id")
            ?: "").trim()

        if (NfStaffNotifHelper.isDuplicate(context, dedupeKey)) return

        val hasSystemNotif = extras.getString("gcm.notification.e") == "1" ||
            !extras.getString("gcm.notification.title").isNullOrBlank() ||
            !extras.getString("gcm.notification.body").isNullOrBlank()
        if (!hasSystemNotif) {
            NfStaffNotifHelper.showNotification(context, title, body, refId, eventType, extras)
        }
    }
}
'''

NF_DIRECT_REPLY_RECEIVER_KT = r'''__PKG_LINE__import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.RemoteInput
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Balasan chat cepat kurir langsung dari notifikasi Android (`sender_role: "courier"`).
 */
class NfDirectReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val remoteInput = RemoteInput.getResultsFromIntent(intent) ?: return
        val replyText = remoteInput.getCharSequence(NfStaffNotifHelper.REPLY_KEY)?.toString()?.trim() ?: ""
        if (replyText.isEmpty()) return

        val orderId = (intent.getStringExtra("order_id") ?: "").replace("#", "").trim()
        val receiptToken = (intent.getStringExtra("receipt_token") ?: "").trim()
        val senderName = (intent.getStringExtra("sender_name") ?: "Kurir NutriFresh").trim()
        val apiKey = (intent.getStringExtra("reply_apikey") ?: NfStaffNotifHelper.DEFAULT_ANON_KEY)
            .trim()
            .ifEmpty { NfStaffNotifHelper.DEFAULT_ANON_KEY }
        val notifId = intent.getIntExtra("notif_id", 710001)
        if (orderId.isEmpty() || receiptToken.isEmpty()) return

        val pendingResult = goAsync()
        Thread {
            var ok = false
            var httpCode = 0
            var conn: HttpURLConnection? = null
            try {
                val body = JSONObject().apply {
                    put("action", "direct_reply")
                    put("order_id", orderId)
                    put("receipt_token", receiptToken)
                    put("sender_role", "courier")
                    put("sender_name", senderName.ifEmpty { "Kurir NutriFresh" })
                    put("message", replyText)
                }
                val c = (URL(NfStaffNotifHelper.DEFAULT_REPLY_URL).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 4500
                    readTimeout = 5000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                    setRequestProperty("apikey", apiKey)
                    setRequestProperty("Authorization", "Bearer $apiKey")
                }
                conn = c
                c.outputStream.use { os ->
                    os.write(body.toString().toByteArray(Charsets.UTF_8))
                    os.flush()
                }
                httpCode = c.responseCode
                ok = httpCode in 200..299
            } catch (_: Throwable) {
                ok = false
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }

            try {
                if (ok) {
                    NfStaffNotifHelper.appendChatHistory(context, orderId, "Anda (Kurir)", "$replyText ✓", true)
                    NfStaffNotifHelper.showChatNotification(
                        context, notifId, orderId, "Chat Pesanan #$orderId",
                        receiptToken, senderName, apiKey, true
                    )
                } else {
                    val errTitle = if (httpCode > 0) "Gagal kirim ($httpCode) • Coba lagi" else "Gagal kirim (Jaringan) • Coba lagi"
                    NfStaffNotifHelper.showChatNotification(
                        context, notifId, orderId, errTitle,
                        receiptToken, senderName, apiKey, true
                    )
                }
            } catch (_: Throwable) {}

            try { pendingResult.finish() } catch (_: Throwable) {}
        }.start()
    }
}
'''

NF_REMINDER_RECEIVER_KT = r'''__PKG_LINE__import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.util.Calendar

/**
 * Pengingat Offline AlarmManager untuk Dzikir Pagi (1101), Dzikir Petang (1102),
 * dan hingga 30 jadwal Shift mendatang (2000..2030). Tetap hidup setelah HP restart / update APK!
 */
class NfReminderReceiver : BroadcastReceiver() {
    companion object {
        private const val PREFS = "nf_staff_reminders"
        const val ACTION_FIRE = "id.my.nutrifresh.staff.ACTION_REMINDER"

        private fun parseHm(raw: String?, defH: Int, defM: Int): Pair<Int, Int> {
            val s = (raw ?: "").trim()
            val p = s.split(":")
            if (p.size >= 2) {
                val hh = p[0].toIntOrNull()
                val mm = p[1].toIntOrNull()
                if (hh != null && mm != null && hh in 0..23 && mm in 0..59) {
                    return Pair(hh, mm)
                }
            }
            return Pair(defH, defM)
        }

        fun scheduleOneShotAlarm(context: Context, reqId: Int, triggerAtMillis: Long, title: String, body: String) {
            try {
                if (triggerAtMillis <= System.currentTimeMillis() + 5000L) return
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val i = Intent(context, NfReminderReceiver::class.java).apply {
                    action = ACTION_FIRE
                    putExtra("req_id", reqId)
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("daily", false)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                val pi = PendingIntent.getBroadcast(context, reqId, i, flags)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
            } catch (_: Throwable) {}
        }

        fun scheduleDailyAlarm(
            context: Context,
            reqId: Int,
            hour: Int,
            minute: Int,
            title: String,
            body: String,
            forceNextDay: Boolean
        ) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val cal = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, hour)
                    set(Calendar.MINUTE, minute)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                    if (forceNextDay || timeInMillis <= System.currentTimeMillis() + 5000L) {
                        add(Calendar.DAY_OF_MONTH, 1)
                    }
                }
                val i = Intent(context, NfReminderReceiver::class.java).apply {
                    action = ACTION_FIRE
                    putExtra("req_id", reqId)
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("daily", true)
                    putExtra("hour", hour)
                    putExtra("minute", minute)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                val pi = PendingIntent.getBroadcast(context, reqId, i, flags)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cal.timeInMillis, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, cal.timeInMillis, pi)
                }
            } catch (_: Throwable) {}
        }

        fun cancelAlarm(context: Context, reqId: Int) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val i = Intent(context, NfReminderReceiver::class.java).apply { action = ACTION_FIRE }
                val pi = PendingIntent.getBroadcast(
                    context,
                    reqId,
                    i,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.cancel(pi)
            } catch (_: Throwable) {}
        }

        fun saveAndApplyPlan(context: Context, planJson: String?) {
            try {
                val sp = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                for (k in 2000..2030) cancelAlarm(context, k)
                cancelAlarm(context, 1101)
                cancelAlarm(context, 1102)
                sp.edit().putString("plan_json", planJson ?: "{}").apply()
                rescheduleAllFromPrefs(context)
            } catch (_: Throwable) {}
        }

        fun rescheduleAllFromPrefs(context: Context) {
            try {
                val sp = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val raw = sp.getString("plan_json", "")?.trim() ?: ""
                if (raw.isEmpty()) return
                val obj = JSONObject(raw)
                val enabled = if (obj.has("enabled")) obj.optBoolean("enabled", true) else obj.optBoolean("dzikirEnabled", true)
                if (!enabled) return

                val (pagiH, pagiM) = if (obj.has("pagi")) {
                    parseHm(obj.optString("pagi", "06:00"), 6, 0)
                } else {
                    Pair(obj.optInt("pagiHour", 6), obj.optInt("pagiMin", 0))
                }
                val (petangH, petangM) = if (obj.has("petang")) {
                    parseHm(obj.optString("petang", "16:30"), 16, 30)
                } else {
                    Pair(obj.optInt("petangHour", 16), obj.optInt("petangMin", 30))
                }

                scheduleDailyAlarm(
                    context, 1101, pagiH, pagiM,
                    "☀️ Waktunya Dzikir Pagi",
                    "Awali hari penuh berkah. Jangan lupa baca Dzikir Pagi & ceklis di Absensi NutriFresh Staff.",
                    false
                )
                scheduleDailyAlarm(
                    context, 1102, petangH, petangM,
                    "🌆 Waktunya Dzikir Petang",
                    "Luangkan sejenak untuk membaca Dzikir Petang & ceklis di Absensi NutriFresh Staff.",
                    false
                )

                val shifts = obj.optJSONArray("shifts") ?: return
                val maxCount = minOf(shifts.length(), 30)
                for (i in 0 until maxCount) {
                    val s = shifts.optJSONObject(i) ?: continue
                    val ts = if (s.has("triggerAtMs")) s.optLong("triggerAtMs", 0L) else s.optLong("triggerAt", 0L)
                    val title = s.optString("title", "⏰ Persiapan Berangkat Shift")
                    val body = s.optString("body", "Jadwal shift Anda sebentar lagi dimulai.")
                    scheduleOneShotAlarm(context, 2000 + i, ts, title, body)
                }
            } catch (_: Throwable) {}
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (Intent.ACTION_BOOT_COMPLETED == action || Intent.ACTION_MY_PACKAGE_REPLACED == action) {
            rescheduleAllFromPrefs(context)
            return
        }
        val reqId = intent.getIntExtra("req_id", 1101)
        val title = intent.getStringExtra("title") ?: "NutriFresh Staff"
        val body = intent.getStringExtra("body") ?: ""
        val daily = intent.getBooleanExtra("daily", false)
        val hour = intent.getIntExtra("hour", -1)
        val minute = intent.getIntExtra("minute", -1)

        NfStaffNotifHelper.showNotification(
            context,
            title = title,
            body = body,
            eventType = "reminder",
            fixedId = reqId
        )

        if (daily && hour >= 0 && minute >= 0) {
            scheduleDailyAlarm(context, reqId, hour, minute, title, body, true)
        }
    }
}
'''

NF_COURIER_LOC_SERVICE_KT = r'''__PKG_LINE__import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/**
 * Foreground Service Live GPS Kurir: mengirim lokasi kurir ke pelanggan lewat `send-push`
 * (`action: "courier_live_location"`) bahkan saat layar HP terkunci, dan mati otomatis saat selesai antar!
 */
class NfCourierLocationService : Service() {
    companion object {
        const val ACTION_START = "id.my.nutrifresh.staff.LIVE_LOC_START"
        const val ACTION_STOP = "id.my.nutrifresh.staff.LIVE_LOC_STOP"
        private const val CH_ID = "nutrifresh_courier_live_v1"
        private const val NOTIF_ID = 94102

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var locManager: LocationManager? = null
    private var locListener: LocationListener? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val netExec = Executors.newSingleThreadExecutor()

    private var activeOrderId: String = ""
    private var activeCourierName: String = "Kurir"
    private var accessToken: String = ""
    private var supabaseUrl: String = "https://dsidhlpgdanmgndrbksx.supabase.co"
    private var anonKey: String = NfStaffNotifHelper.DEFAULT_ANON_KEY
    private var tenantId: String = "nutrifresh"

    private var lastSentAtMs: Long = 0L
    private var lastSentLat: Double = Double.NaN
    private var lastSentLng: Double = Double.NaN

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            stopTrackingAndSelf()
            return START_NOT_STICKY
        }
        val oid = (intent.getStringExtra("order_id") ?: "").trim()
        if (oid.isEmpty()) {
            stopTrackingAndSelf()
            return START_NOT_STICKY
        }
        activeOrderId = oid
        activeCourierName = (intent.getStringExtra("courier_name") ?: "Kurir").trim().ifEmpty { "Kurir" }
        intent.getStringExtra("access_token")?.trim()?.takeIf { it.isNotEmpty() }?.let { accessToken = it }
        intent.getStringExtra("supabase_url")?.trim()?.takeIf { it.startsWith("http") }?.let {
            supabaseUrl = it.trimEnd('/')
        }
        intent.getStringExtra("anon_key")?.trim()?.takeIf { it.isNotEmpty() }?.let { anonKey = it }
        intent.getStringExtra("tenant_id")?.trim()?.takeIf { it.isNotEmpty() }?.let { tenantId = it }

        startForegroundSafely()
        startGpsStreaming()
        isRunning = true
        return START_STICKY
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (mgr.getNotificationChannel(CH_ID) == null) {
                val ch = NotificationChannel(CH_ID, "Pelacakan Pengantaran Aktif", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Menjaga lokasi GPS kurir aktif saat mengantar pesanan ke pelanggan."
                }
                mgr.createNotificationChannel(ch)
            }
        }
    }

    private fun startForegroundSafely() {
        ensureChannel()
        val openApp = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("order_id", activeOrderId)
            putExtra("event_type", "live_delivery")
        }
        val pi = PendingIntent.getActivity(
            this,
            NOTIF_ID,
            openApp,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(this, CH_ID)
            .setSmallIcon(NfStaffNotifHelper.resolveSmallIcon(this))
            .setColor(NfStaffNotifHelper.ACCENT_COLOR)
            .setContentTitle("🛵 NutriFresh Kurir • Live Lokasi Aktif")
            .setContentText("Mengantar #$activeOrderId ($activeCourierName) • GPS otomatis mati setelah selesai")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pi)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIF_ID, notif)
        }
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null && (wakeLock == null || wakeLock?.isHeld != true)) {
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NutriFresh:CourierLiveGps").apply {
                    acquire(3 * 60 * 60 * 1000L)
                }
            }
        } catch (_: Throwable) {}
    }

    private fun startGpsStreaming() {
        val hasFine = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) return

        stopGpsListenerOnly()
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        locManager = lm

        val listener = object : LocationListener {
            override fun onLocationChanged(loc: Location) {
                handleNewLocation(loc)
            }
            @Deprecated("Deprecated in Android API")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }
        locListener = listener

        try {
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2500L, 5.0f, listener, Looper.getMainLooper())
            }
            if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 6000L, 12.0f, listener, Looper.getMainLooper())
            }
            val last = lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                ?: lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
            if (last != null) handleNewLocation(last)
        } catch (_: Throwable) {}
    }

    private fun handleNewLocation(loc: Location) {
        if (activeOrderId.isEmpty()) return
        val lat = loc.latitude
        val lng = loc.longitude
        val now = System.currentTimeMillis()

        var movedM = 9999f
        if (!lastSentLat.isNaN() && !lastSentLng.isNaN()) {
            val res = FloatArray(1)
            Location.distanceBetween(lastSentLat, lastSentLng, lat, lng, res)
            movedM = res[0]
        }
        val dt = now - lastSentAtMs
        if (dt < 2400L) return
        if (movedM < 5.0f && dt < 25000L) return

        lastSentAtMs = now
        lastSentLat = lat
        lastSentLng = lng

        val oid = activeOrderId
        val tok = accessToken.ifEmpty { anonKey }
        val baseUrl = supabaseUrl
        val ak = anonKey
        val tid = tenantId
        val acc = if (loc.hasAccuracy()) loc.accuracy else -1f
        val spd = if (loc.hasSpeed()) loc.speed else -1f
        val brg = if (loc.hasBearing()) loc.bearing else -1f

        netExec.execute {
            var conn: HttpURLConnection? = null
            try {
                val c = (URL("$baseUrl/functions/v1/send-push").openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 9000
                    readTimeout = 9000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                    if (ak.isNotEmpty()) setRequestProperty("apikey", ak)
                    if (tok.isNotEmpty()) setRequestProperty("Authorization", "Bearer $tok")
                }
                conn = c
                val body = JSONObject().apply {
                    put("action", "courier_live_location")
                    put("tenant_id", tid)
                    put("order_id", oid)
                    put("lat", lat)
                    put("lng", lng)
                    if (acc >= 0f) put("accuracy", acc.roundToInt())
                    if (spd >= 0f) put("speed", spd)
                    if (brg >= 0f) put("heading", brg.roundToInt())
                }
                c.outputStream.use { os ->
                    os.write(body.toString().toByteArray(Charsets.UTF_8))
                    os.flush()
                }
                if (c.responseCode in 200..299) {
                    val resp = c.inputStream?.bufferedReader()?.use { it.readText() } ?: ""
                    if (resp.contains("\"stopped\":true")) {
                        stopTrackingAndSelf()
                    }
                }
            } catch (_: Throwable) {
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }
    }

    private fun stopGpsListenerOnly() {
        try {
            val l = locListener
            if (l != null) locManager?.removeUpdates(l)
        } catch (_: Throwable) {}
        locListener = null
    }

    private fun stopTrackingAndSelf() {
        isRunning = false
        stopGpsListenerOnly()
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {}
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {}
        stopSelf()
    }

    override fun onDestroy() {
        isRunning = false
        stopGpsListenerOnly()
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {}
        super.onDestroy()
    }
}
'''

MAIN_ACTIVITY_KT = r'''__PKG_LINE__// NF_STAFF_NATIVE_V1
import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val NOTIF_CHANNEL = "id.my.nutrifresh.staff/notif"
        private const val GPS_CHANNEL = "id.my.nutrifresh.staff/courier_gps"
        private const val REMINDER_CHANNEL = "id.my.nutrifresh.staff/reminders"
        private const val UPDATER_CHANNEL = "id.my.nutrifresh.staff/updater"
        private const val SETTINGS_CHANNEL = "id.my.nutrifresh/settings"

        @Volatile
        var isForeground: Boolean = false
    }

    private var notifChannel: MethodChannel? = null
    private var pendingInitialTap: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NfStaffNotifHelper.ensureChannel(this)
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

    @SuppressLint("BatteryLife")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NfStaffNotifHelper.ensureChannel(this)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. Channel Push & Notifikasi Lokal
        val nCh = MethodChannel(messenger, NOTIF_CHANNEL)
        notifChannel = nCh
        nCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureChannel" -> {
                    NfStaffNotifHelper.ensureChannel(this)
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh Staff"
                    val body = call.argument<String>("body") ?: ""
                    val refId = call.argument<String>("refId") ?: call.argument<String>("orderId") ?: ""
                    val evt = call.argument<String>("eventType") ?: ""
                    NfStaffNotifHelper.showNotification(this, title, body, refId, evt)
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

        // 2. Channel Foreground Service Live GPS Kurir
        MethodChannel(messenger, GPS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startLiveTracking" -> {
                    try {
                        val hasLoc =
                            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                                ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        if (!hasLoc) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val orderId = (call.argument<String>("orderId") ?: "").trim()
                        if (orderId.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val svc = Intent(this, NfCourierLocationService::class.java).apply {
                            action = NfCourierLocationService.ACTION_START
                            putExtra("order_id", orderId)
                            putExtra("courier_name", call.argument<String>("courierName") ?: "Kurir")
                            putExtra("supabase_url", call.argument<String>("supabaseUrl") ?: "")
                            putExtra("anon_key", call.argument<String>("anonKey") ?: "")
                            putExtra("access_token", call.argument<String>("accessToken") ?: "")
                            putExtra("tenant_id", call.argument<String>("tenantId") ?: "nutrifresh")
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(svc)
                        } else {
                            startService(svc)
                        }
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "stopLiveTracking" -> {
                    try {
                        val svc = Intent(this, NfCourierLocationService::class.java).apply {
                            action = NfCourierLocationService.ACTION_STOP
                        }
                        startService(svc)
                    } catch (_: Throwable) {
                        try { stopService(Intent(this, NfCourierLocationService::class.java)) } catch (_: Throwable) {}
                    }
                    result.success(true)
                }
                "isLiveTrackingActive" -> result.success(NfCourierLocationService.isRunning)
                else -> result.notImplemented()
            }
        }

        // 3. Channel Pengingat Offline AlarmManager (Dzikir & Shift)
        MethodChannel(messenger, REMINDER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "schedulePlan" -> {
                    val planJson = call.argument<String>("planJson") ?: "{}"
                    NfReminderReceiver.saveAndApplyPlan(this, planJson)
                    result.success(true)
                }
                "showTestReminder" -> {
                    NfStaffNotifHelper.showNotification(
                        this,
                        title = "🔔 Tes Pengingat NutriFresh Staff",
                        body = "Notifikasi Dzikir, Shift & Tugas Antaran aktif dan siap berbunyi di HP ini!",
                        eventType = "reminder",
                        fixedId = 1199
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // 4. Channel In-App OTA Updater + Anti-Delay Optimasi Baterai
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
                        try {
                            val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(fallback)
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                }
                "installApk" -> {
                    val path = (call.argument<String>("path") ?: "").trim()
                    if (path.isEmpty()) {
                        result.error("BAD_PATH", "Path file APK kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        if (!file.exists() || file.length() < 100000L) {
                            result.error("INVALID_APK", "File APK tidak lengkap atau rusak", null)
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

        // 5. Channel Lompat Langsung ke Saklar Izin Perangkat Android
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
        val ref = (intent.getStringExtra("order_id")
            ?: intent.getStringExtra("ref_id")
            ?: intent.getStringExtra("order_code")
            ?: "").trim()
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
    for sub in ("drawable", "values", "xml"):
        (res_dir / sub).mkdir(parents=True, exist_ok=True)
    (res_dir / "drawable" / "ic_stat_nutrifresh.xml").write_text(NOTIF_ICON_XML, encoding="utf-8")
    (res_dir / "values" / "nf_notif_colors.xml").write_text(NOTIF_COLORS_XML, encoding="utf-8")
    (res_dir / "xml" / "nf_updater_paths.xml").write_text(NF_UPDATER_PATHS_XML, encoding="utf-8")
    print("[staff-native] Wrote ic_stat_nutrifresh.xml, nf_notif_colors.xml (#0F766E) & nf_updater_paths.xml")


def patch_native_kotlin(android_dir: Path) -> str:
    src_root = android_dir / "app" / "src" / "main"
    kt_candidates = [
        p
        for base in (src_root / "kotlin", src_root / "java")
        if base.exists()
        for p in base.rglob("MainActivity.kt")
    ]
    if not kt_candidates:
        print("[staff-native] WARNING: MainActivity.kt not found; creating under kotlin/id/my/nutrifresh/staff.")
        pkg_dir = src_root / "kotlin" / "id" / "my" / "nutrifresh" / "staff"
        pkg_dir.mkdir(parents=True, exist_ok=True)
        kt_file = pkg_dir / "MainActivity.kt"
        kt_pkg = OFFICIAL_PACKAGE_ID
    else:
        kt_file = kt_candidates[0]
        raw = kt_file.read_text(encoding="utf-8")
        pkg_match = re.search(r"^\s*package\s+([A-Za-z0-9_.]+)", raw, flags=re.MULTILINE)
        kt_pkg = pkg_match.group(1) if pkg_match else OFFICIAL_PACKAGE_ID
        pkg_dir = kt_file.parent

    pkg_line = f"package {kt_pkg}\n\n"
    for fname, tpl in [
        ("NfStaffNotifHelper.kt", NF_STAFF_NOTIF_HELPER_KT),
        ("NfPushDataReceiver.kt", NF_PUSH_RECEIVER_KT),
        ("NfDirectReplyReceiver.kt", NF_DIRECT_REPLY_RECEIVER_KT),
        ("NfReminderReceiver.kt", NF_REMINDER_RECEIVER_KT),
        ("NfCourierLocationService.kt", NF_COURIER_LOC_SERVICE_KT),
        ("MainActivity.kt", MAIN_ACTIVITY_KT),
    ]:
        (pkg_dir / fname).write_text(tpl.replace("__PKG_LINE__", pkg_line), encoding="utf-8")
    print(f"[staff-native] Wrote 6 Kotlin native files in {pkg_dir} (package {kt_pkg})")
    return kt_pkg


def ensure_official_package_id(android_dir: Path) -> None:
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if not gp.exists():
            continue
        txt = gp.read_text(encoding="utf-8")
        new_txt = re.sub(r'(applicationId\s*=\s*")[^"]+(")', rf'\g<1>{OFFICIAL_PACKAGE_ID}\2', txt)
        new_txt = re.sub(r'(applicationId\s+")[^"]+(")', rf'\g<1>{OFFICIAL_PACKAGE_ID}\2', new_txt)
        if new_txt != txt:
            gp.write_text(new_txt, encoding="utf-8")
            print(f"[staff-native] Ensured applicationId = {OFFICIAL_PACKAGE_ID} in {gp.name}")


def patch_manifest(android_dir: Path, kt_pkg: str) -> None:
    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        print("[staff-native] AndroidManifest.xml not found, skipping.")
        return

    mt = manifest.read_text(encoding="utf-8")

    # App label & singleTask launch mode
    mt = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', mt, count=1)
    if 'android:launchMode=' in mt:
        mt = re.sub(r'android:launchMode="[^"]*"', 'android:launchMode="singleTask"', mt, count=1)

    perms = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.CAMERA",
        "android.permission.READ_MEDIA_IMAGES",
        "android.permission.ACCESS_FINE_LOCATION",
        "android.permission.ACCESS_COARSE_LOCATION",
        "android.permission.POST_NOTIFICATIONS",
        "android.permission.VIBRATE",
        "android.permission.RECEIVE_BOOT_COMPLETED",
        "android.permission.WAKE_LOCK",
        "android.permission.FOREGROUND_SERVICE",
        "android.permission.FOREGROUND_SERVICE_LOCATION",
        "android.permission.REQUEST_INSTALL_PACKAGES",
        "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
    ]
    missing_perms = [f'    <uses-permission android:name="{p}" />' for p in perms if p not in mt]
    if missing_perms and "<application" in mt:
        mt = mt.replace("<application", "\n".join(missing_perms) + "\n\n    <application", 1)

    if "READ_EXTERNAL_STORAGE" not in mt and "<application" in mt:
        mt = mt.replace(
            "<application",
            '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />\n'
            '    <uses-feature android:name="android.hardware.camera" android:required="false" />\n\n    <application',
            1,
        )

    if 'android:usesCleartextTraffic=' not in mt and "<application" in mt:
        mt = mt.replace("<application", '<application\n        android:usesCleartextTraffic="false"', 1)

    if 'android:allowBackup=' not in mt and "<application" in mt:
        mt = mt.replace("<application", '<application\n        android:allowBackup="false"', 1)

    # OAuth Deep Link id.my.nutrifresh.staff://login-callback
    if f'android:scheme="{OFFICIAL_PACKAGE_ID}"' not in mt and "</activity>" in mt:
        oauth_intent = (
            "\n            <intent-filter>\n"
            '                <action android:name="android.intent.action.VIEW" />\n'
            '                <category android:name="android.intent.category.DEFAULT" />\n'
            '                <category android:name="android.intent.category.BROWSABLE" />\n'
            f'                <data android:scheme="{OFFICIAL_PACKAGE_ID}" android:host="login-callback" />\n'
            "            </intent-filter>"
        )
        mt = mt.replace("</activity>", oauth_intent + "\n        </activity>", 1)

    if 'android:scheme="https"' not in mt and "</manifest>" in mt:
        queries = (
            "\n    <queries>\n"
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="http" /></intent>\n'
            '        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>\n'
            '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="whatsapp" /></intent>\n'
            "    </queries>"
        )
        mt = mt.replace("</manifest>", queries + "\n</manifest>", 1)

    prefix = f"{kt_pkg}." if kt_pkg else "."
    blocks = []
    if "default_notification_channel_id" not in mt:
        blocks.append(
            '        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
            '            android:value="nutrifresh_staff_alerts" />'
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
    if "NfPushDataReceiver" not in mt:
        blocks.append(
            '        <receiver\n'
            f'            android:name="{prefix}NfPushDataReceiver"\n'
            '            android:exported="true"\n'
            '            android:permission="com.google.android.c2dm.permission.SEND">\n'
            '            <intent-filter>\n'
            '                <action android:name="com.google.android.c2dm.intent.RECEIVE" />\n'
            '            </intent-filter>\n'
            '        </receiver>'
        )
    if "NfDirectReplyReceiver" not in mt:
        blocks.append(
            '        <receiver\n'
            f'            android:name="{prefix}NfDirectReplyReceiver"\n'
            '            android:exported="false" />'
        )
    if "NfReminderReceiver" not in mt:
        blocks.append(
            '        <receiver\n'
            f'            android:name="{prefix}NfReminderReceiver"\n'
            '            android:exported="false">\n'
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.BOOT_COMPLETED" />\n'
            '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />\n'
            '                <action android:name="id.my.nutrifresh.staff.ACTION_REMINDER" />\n'
            '            </intent-filter>\n'
            '        </receiver>'
        )
    if "NfCourierLocationService" not in mt:
        blocks.append(
            '        <service\n'
            f'            android:name="{prefix}NfCourierLocationService"\n'
            '            android:exported="false"\n'
            '            android:foregroundServiceType="location" />'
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
    print(f"[staff-native] Updated AndroidManifest.xml ({len(missing_perms)} perms, {len(blocks)} native components).")


def patch_google_services(android_dir: Path) -> int:
    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[staff-native] FIREBASE_GOOGLE_SERVICES_JSON not set -> google-services.json skipped.")
        return 0
    try:
        parsed = json.loads(raw_gs)
    except json.JSONDecodeError as exc:
        print(f"[staff-native] ERROR: Invalid JSON in FIREBASE_GOOGLE_SERVICES_JSON: {exc}")
        return 1

    clients = parsed.get("client")
    if isinstance(clients, list) and clients:
        has_staff = any(
            isinstance(c, dict)
            and c.get("client_info", {}).get("android_client_info", {}).get("package_name") == OFFICIAL_PACKAGE_ID
            for c in clients
        )
        if not has_staff:
            clone = json.loads(json.dumps(clients[0]))
            clone.setdefault("client_info", {}).setdefault("android_client_info", {})["package_name"] = OFFICIAL_PACKAGE_ID
            clients.append(clone)
            print(f"[staff-native] Added client alias '{OFFICIAL_PACKAGE_ID}' into google-services.json.")

    gs_out = android_dir / "app" / "google-services.json"
    gs_out.parent.mkdir(parents=True, exist_ok=True)
    gs_out.write_text(json.dumps(parsed, indent=2), encoding="utf-8")
    print(f"[staff-native] Wrote {gs_out}")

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

    app_gr = android_dir / "app" / "build.gradle"
    if app_gr.exists() and not app_kts.exists():
        gt = app_gr.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in gt:
            gt = gt.rstrip() + "\napply plugin: 'com.google.gms.google-services'\n"
            app_gr.write_text(gt, encoding="utf-8")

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
    if OFFICIAL_PACKAGE_ID not in p:
        url_types = (
            "\t<key>CFBundleURLTypes</key>\n"
            "\t<array>\n"
            "\t\t<dict>\n"
            "\t\t\t<key>CFBundleTypeRole</key>\n"
            "\t\t\t<string>Editor</string>\n"
            "\t\t\t<key>CFBundleURLSchemes</key>\n"
            "\t\t\t<array>\n"
            f"\t\t\t\t<string>{OFFICIAL_PACKAGE_ID}</string>\n"
            "\t\t\t</array>\n"
            "\t\t</dict>\n"
            "\t</array>\n"
            "</dict>"
        )
        idx = p.rfind("</dict>")
        if idx != -1:
            p = p[:idx] + url_types + p[idx + 7 :]
    ios_keys = (
        "\t<key>NSLocationWhenInUseUsageDescription</key>\n"
        "\t<string>Digunakan untuk validasi radius absensi GPS dan peta navigasi antar kurir NutriFresh.</string>\n"
        "\t<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>\n"
        "\t<string>Digunakan untuk menjaga pelacakan lokasi kurir tetap aktif saat mengantar pesanan ke pelanggan.</string>\n"
        "\t<key>NSCameraUsageDescription</key>\n"
        "\t<string>Digunakan untuk foto selfie absensi dan bukti serah terima antaran.</string>\n"
        "\t<key>NSPhotoLibraryUsageDescription</key>\n"
        "\t<string>Digunakan untuk melampirkan foto bukti antaran atau pesan chat pelanggan.</string>\n"
    )
    if "NSLocationWhenInUseUsageDescription" not in p:
        idx = p.rfind("</dict>")
        if idx != -1:
            p = p[:idx] + ios_keys + p[idx:]
    plist.write_text(p, encoding="utf-8")
    print(f"[staff-native] Updated iOS Info.plist ({OFFICIAL_PACKAGE_ID})")


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    patch_ios_plist(app_dir)
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[staff-native] android/ directory not found, skipping.")
        return 0

    ensure_official_package_id(android_dir)
    patch_android_resources(android_dir)
    kt_pkg = patch_native_kotlin(android_dir)
    patch_manifest(android_dir, kt_pkg)
    return patch_google_services(android_dir)


if __name__ == "__main__":
    raise SystemExit(main())
