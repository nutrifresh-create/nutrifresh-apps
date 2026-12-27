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

NF_UPDATER_PATHS_XML = '''<?xml version="1.0" encoding="utf-8"?>
<paths>
    <cache-path name="apk_updates" path="updates/" />
    <external-cache-path name="ext_apk_updates" path="updates/" />
</paths>
'''

NF_NOTIF_HELPER_KT = r'''__PKG_LINE__import android.app.NotificationChannel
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
import kotlin.math.abs

object NfNotifHelper {
    const val CHANNEL_ID = "nutrifresh_alerts"
    const val CHANNEL_NAME = "Notifikasi & Chat NutriFresh"
    const val CHANNEL_LIVE_ID = "nutrifresh_alerts_live"
    const val CHANNEL_LIVE_NAME = "Status Pesanan Aktif (Live)"
    const val LIVE_ORDER_NOTIF_ID = 904200
    const val REPLY_KEY = "nf_direct_reply_text"
    const val DEFAULT_REPLY_URL = "https://dsidhlpgdanmgndrbksx.supabase.co/functions/v1/send-push"
    const val DEFAULT_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o"
    val ACCENT_COLOR: Int = 0xFF7CB342.toInt()

    private const val PREFS_NAME = "nf_push_native_prefs"
    private const val KEY_DEDUPE = "recent_dedupe_keys"
    private const val KEY_PENDING_INBOX = "pending_bg_inbox"
    private val activeChatNotifIds = LinkedHashSet<Int>()

    private fun isTerminalOrderStatus(status: String): Boolean {
        val s = status.trim()
        return s.equals("Selesai", ignoreCase = true) ||
            s.contains("batal", ignoreCase = true) ||
            s.contains("void", ignoreCase = true)
    }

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
                    description = "Status pesanan, chat kasir/kurir, dan promo NutriFresh"
                    enableVibration(true)
                    enableLights(true)
                    setShowBadge(true)
                    setSound(soundUri, audioAttrs)
                }
                mgr.createNotificationChannel(ch)
            }
            if (mgr.getNotificationChannel(CHANNEL_LIVE_ID) == null) {
                val chLive = NotificationChannel(CHANNEL_LIVE_ID, CHANNEL_LIVE_NAME, NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Kartu progres pesanan aktif (Tahap 1/5 - 5/5) saat di luar aplikasi"
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                }
                mgr.createNotificationChannel(chLive)
            }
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

    fun resolveSmallIcon(context: Context): Int {
        val statId = context.resources.getIdentifier("ic_stat_nutrifresh", "drawable", context.packageName)
        if (statId != 0) return statId
        return context.applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
    }

    private fun buildLaunchPendingIntent(
        context: Context,
        reqCode: Int,
        orderCode: String,
        eventType: String = ""
    ): PendingIntent {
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
        return PendingIntent.getActivity(context, reqCode, launchIntent, pendingFlags)
    }

    fun saveLiveOrderState(context: Context, jsonStr: String?) {
        if (jsonStr.isNullOrBlank()) return
        try {
            val obj = JSONObject(jsonStr)
            val active = obj.optBoolean("active", false)
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!active) {
                sp.edit().putBoolean("live_active", false).apply()
                cancelLiveOrderNotification(context)
                return
            }
            val oid = obj.optString("orderId", "").trim()
            val tok = obj.optString("receiptToken", "").trim()
            val ed = sp.edit()
                .putBoolean("live_active", true)
                .putString("live_order_id", oid)
                .putString("live_order_code", obj.optString("orderCode", oid))
                .putString("live_receipt_token", tok)
                .putString("live_customer_name", obj.optString("customerName", "Pelanggan"))
                .putString("live_status", obj.optString("status", "Menunggu Timbang"))
                .putInt("live_step", obj.optInt("step", 1).coerceIn(1, 5))
                .putString("live_items_summary", obj.optString("itemsSummary", "Pesanan buah segar NutriFresh"))
                .putString("live_total_text", obj.optString("totalText", "Rp 0"))
                .putString("live_courier_name", obj.optString("courierName", ""))
                .putString("live_delivery_mode", obj.optString("deliveryMode", "Kirim ke Rumah"))
            if (oid.isNotEmpty() && tok.isNotEmpty()) {
                ed.putString("tok_$oid", tok)
            }
            ed.apply()
            if (!MainActivity.isForeground) {
                showLiveOrderIfActive(context)
            }
        } catch (_: Throwable) {}
    }

    fun updateLiveOrderFromExtras(context: Context, extras: Bundle) {
        try {
            if (extras.getString("skip_live_order") == "1") return
            var orderId = (extras.getString("order_id") ?: extras.getString("ref_id") ?: "").replace("#", "").trim()
            if (!orderId.startsWith("ORD-") && !orderId.startsWith("PO-")) return

            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val rTok = (extras.getString("receipt_token") ?: "").trim()
            val apiKey = (extras.getString("reply_apikey") ?: "").trim()
            val ed = sp.edit()
            if (rTok.isNotEmpty()) {
                ed.putString("tok_$orderId", rTok)
                ed.putString("live_receipt_token", rTok)
            }
            if (apiKey.isNotEmpty()) {
                ed.putString("reply_apikey", apiKey)
            }

            val status = (extras.getString("order_status") ?: "").trim()
            if (status.isEmpty()) {
                ed.apply()
                return
            }

            if (isTerminalOrderStatus(status)) {
                ed.putBoolean("live_active", false).apply()
                cancelLiveOrderNotification(context)
                return
            }

            val step = (extras.getString("step")?.toIntOrNull() ?: 1).coerceIn(1, 5)
            val orderCode = (extras.getString("order_code") ?: "").trim().ifEmpty {
                sp.getString("live_order_code", "")?.takeIf { it.isNotEmpty() } ?: orderId
            }
            ed.putBoolean("live_active", true)
                .putString("live_order_id", orderId)
                .putString("live_order_code", orderCode)
                .putString("live_status", status)
                .putInt("live_step", step)

            val custName = (extras.getString("customer_name") ?: "").trim()
            if (custName.isNotEmpty()) ed.putString("live_customer_name", custName)
            val itemsSum = (extras.getString("items_summary") ?: "").trim()
            if (itemsSum.isNotEmpty()) ed.putString("live_items_summary", itemsSum)
            val totalTxt = (extras.getString("total_text") ?: "").trim()
            if (totalTxt.isNotEmpty()) ed.putString("live_total_text", totalTxt)
            val courierNm = (extras.getString("courier_name") ?: "").trim()
            if (courierNm.isNotEmpty()) ed.putString("live_courier_name", courierNm)
            val delMode = (extras.getString("delivery_mode") ?: "").trim()
            if (delMode.isNotEmpty()) ed.putString("live_delivery_mode", delMode)
            ed.apply()

            if (!MainActivity.isForeground) {
                showLiveOrderIfActive(context)
            }
        } catch (_: Throwable) {}
    }

    fun cancelLiveOrderNotification(context: Context) {
        try {
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            mgr.cancel(LIVE_ORDER_NOTIF_ID)
        } catch (_: Throwable) {}
    }

    @Synchronized
    fun clearTrackedChatNotifications(context: Context) {
        try {
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            if (mgr != null) {
                for (id in activeChatNotifIds) {
                    mgr.cancel(id)
                }
            }
            activeChatNotifIds.clear()
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val ed = sp.edit()
            var changed = false
            for (k in sp.all.keys) {
                if (k.startsWith("chat_hist_")) {
                    ed.remove(k)
                    changed = true
                }
            }
            if (changed) ed.apply()
        } catch (_: Throwable) {}
    }

    fun showLiveOrderIfActive(context: Context) {
        if (MainActivity.isForeground) return
        try {
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!sp.getBoolean("live_active", false)) {
                cancelLiveOrderNotification(context)
                return
            }
            val status = sp.getString("live_status", "Menunggu Timbang") ?: "Menunggu Timbang"
            if (isTerminalOrderStatus(status)) {
                sp.edit().putBoolean("live_active", false).apply()
                cancelLiveOrderNotification(context)
                return
            }
            ensureChannel(context)
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            val orderId = sp.getString("live_order_id", "") ?: ""
            val orderCode = (sp.getString("live_order_code", "") ?: "").ifEmpty { orderId }
            val step = sp.getInt("live_step", 1).coerceIn(1, 5)
            val itemsSummary = sp.getString("live_items_summary", "Pesanan buah segar NutriFresh") ?: "Pesanan buah segar NutriFresh"
            val totalText = sp.getString("live_total_text", "Rp 0") ?: "Rp 0"
            val courierName = sp.getString("live_courier_name", "") ?: ""

            val emoji = when {
                step >= 5 || status.startsWith("Pesanan Diterima") || status.startsWith("Terkirim") -> "✅"
                step == 4 -> "🛵"
                step == 3 -> if (status.contains("Persetujuan") || status.contains("Konfirmasi")) "⚖️" else "💳"
                step == 2 -> "⚖️"
                else -> "🍐"
            }
            val title = "$emoji $status • #$orderCode"
            val shortLine = "$totalText • $itemsSummary"
            val big = StringBuilder()
                .append("Tahap $step/5: $status")
                .append("\nBuah: $itemsSummary")
                .append("\nTotal: $totalText")
            if (courierName.isNotEmpty()) {
                big.append("\nKurir: $courierName")
            }

            val pi = buildLaunchPendingIntent(context, LIVE_ORDER_NOTIF_ID, orderId.ifEmpty { orderCode }, "order_status")
            val notif = NotificationCompat.Builder(context, CHANNEL_LIVE_ID)
                .setSmallIcon(resolveSmallIcon(context))
                .setColor(ACCENT_COLOR)
                .setContentTitle(title)
                .setContentText(shortLine)
                .setStyle(NotificationCompat.BigTextStyle().bigText(big.toString()))
                .setProgress(5, step, false)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setAutoCancel(false)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(pi)
                .build()
            mgr.notify(LIVE_ORDER_NOTIF_ID, notif)
        } catch (_: Throwable) {}
    }

    fun appendChatHistoryLine(context: Context, orderId: String, senderName: String, text: String, isSelf: Boolean) {
        try {
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val key = "chat_hist_$orderId"
            val arr = try {
                JSONArray(sp.getString(key, "[]") ?: "[]")
            } catch (_: Throwable) {
                JSONArray()
            }
            val item = JSONObject().apply {
                put("sender", senderName)
                put("text", text)
                put("ts", System.currentTimeMillis())
                put("self", isSelf)
            }
            arr.put(item)
            val trimmed = JSONArray()
            val start = (arr.length() - 6).coerceAtLeast(0)
            for (i in start until arr.length()) {
                trimmed.put(arr.get(i))
            }
            sp.edit().putString(key, trimmed.toString()).apply()
        } catch (_: Throwable) {}
    }

    fun showChatNotification(
        context: Context,
        notifId: Int,
        orderId: String,
        convTitle: String,
        receiptToken: String,
        customerName: String,
        replyApiKey: String,
        silentUpdate: Boolean
    ) {
        try {
            ensureChannel(context)
            val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            synchronized(activeChatNotifIds) {
                activeChatNotifIds.add(notifId)
            }

            val me = Person.Builder().setName("Anda").build()
            val safeTitle = convTitle.ifBlank { "Chat #$orderId" }
            val style = NotificationCompat.MessagingStyle(me).setConversationTitle(safeTitle)

            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try {
                JSONArray(sp.getString("chat_hist_$orderId", "[]") ?: "[]")
            } catch (_: Throwable) {
                JSONArray()
            }
            var lastText = ""
            for (i in 0 until arr.length()) {
                val it = arr.optJSONObject(i) ?: continue
                val isSelf = it.optBoolean("self", false)
                val txt = it.optString("text", "")
                val ts = it.optLong("ts", System.currentTimeMillis())
                lastText = txt
                val p = if (isSelf) me else Person.Builder().setName(it.optString("sender", "Toko NutriFresh")).build()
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
                    .setLabel("Tulis balasan cepat...")
                    .build()
                val replyIntent = Intent(context, NfDirectReplyReceiver::class.java).apply {
                    putExtra("order_id", orderId)
                    putExtra("receipt_token", receiptToken)
                    putExtra("sender_name", customerName.ifBlank { "Pelanggan" })
                    putExtra("reply_apikey", replyApiKey.ifBlank { DEFAULT_ANON_KEY })
                    putExtra("notif_id", notifId)
                }
                val replyFlags = if (Build.VERSION.SDK_INT >= 31) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val replyReqCode = 800000 + (notifId % 100000)
                val replyPi = PendingIntent.getBroadcast(context, replyReqCode, replyIntent, replyFlags)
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
        orderCode: String,
        eventType: String = "",
        extras: Bundle? = null
    ) {
        ensureChannel(context)
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val cleanRef = orderCode.replace("#", "").trim()
        val isChat = eventType.equals("chat", ignoreCase = true) ||
            title.contains("💬") || title.contains("Pesan dari") || title.contains("Chat dari")

        if (isChat && cleanRef.isNotEmpty()) {
            val notifId = 700000 + positiveHashBucket(cleanRef)
            val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val senderName = (extras?.getString("sender_name") ?: "").trim().ifEmpty { "Toko NutriFresh" }
            val chatText = (extras?.getString("chat_text") ?: "").trim().ifEmpty { body }
            var receiptToken = (extras?.getString("receipt_token") ?: "").trim()
            if (receiptToken.isNotEmpty()) {
                sp.edit().putString("tok_$cleanRef", receiptToken).apply()
            } else {
                receiptToken = sp.getString("tok_$cleanRef", "") ?: ""
                if (receiptToken.isEmpty() && cleanRef == (sp.getString("live_order_id", "") ?: "")) {
                    receiptToken = sp.getString("live_receipt_token", "") ?: ""
                }
            }
            val apiKey = (extras?.getString("reply_apikey") ?: "").trim().ifEmpty {
                sp.getString("reply_apikey", DEFAULT_ANON_KEY) ?: DEFAULT_ANON_KEY
            }
            val custName = (extras?.getString("customer_name") ?: "").trim().ifEmpty {
                sp.getString("live_customer_name", "Pelanggan") ?: "Pelanggan"
            }
            appendChatHistoryLine(context, cleanRef, senderName, chatText, false)
            showChatNotification(context, notifId, cleanRef, title, receiptToken, custName, apiKey, false)
            return
        }

        val notifId = when {
            cleanRef.isNotEmpty() -> 600000 + positiveHashBucket(cleanRef)
            else -> 500000 + positiveHashBucket("$title|$body")
        }
        val pi = buildLaunchPendingIntent(context, notifId, orderCode, eventType)
        val safeTitle = title.ifBlank { "NutriFresh" }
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
 * Menangkap pesan FCM di background/terminated secara instan:
 * - Memperbarui Kartu Live Order Progress Bar (`Tahap 1/5` - `5/5`).
 * - Menampilkan notifikasi chat MessagingStyle + tombol Balas (Direct Reply) & notifikasi status pesanan.
 * - Mencatat ringkasan ke Inbox in-app tanpa duplikat.
 */
class NfPushDataReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val extras = intent?.extras ?: return

        // Selalu perbarui kartu Live Order Progress Bar terlebih dahulu (sekalipun silent_live_only)
        NfNotifHelper.updateLiveOrderFromExtras(context, extras)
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

        NfNotifHelper.enqueueInbox(context, title, body, orderCode, eventType)

        // Bila payload sudah membawa blok `notification` FCM (mis. Broadcast Promo), sistem Android menampilkannya sendiri.
        // Bila data-only (update status & chat dari send-push), tampilkan lewat NfNotifHelper lengkap dengan Direct Reply!
        val hasSystemNotif = extras.getString("gcm.notification.e") == "1" ||
            !extras.getString("gcm.notification.title").isNullOrBlank() ||
            !extras.getString("gcm.notification.body").isNullOrBlank()
        if (!hasSystemNotif) {
            NfNotifHelper.showNotification(context, title, body, orderCode, eventType, extras)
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
 * Mengirim balasan chat langsung dari tombol "Balas" di notifikasi Android
 * tanpa perlu membuka aplikasi (terverifikasi receipt_token ke send-push).
 */
class NfDirectReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val remoteInput = RemoteInput.getResultsFromIntent(intent) ?: return
        val replyText = remoteInput.getCharSequence(NfNotifHelper.REPLY_KEY)?.toString()?.trim() ?: ""
        if (replyText.isEmpty()) return

        val orderId = (intent.getStringExtra("order_id") ?: "").replace("#", "").trim()
        val receiptToken = (intent.getStringExtra("receipt_token") ?: "").trim()
        val senderName = (intent.getStringExtra("sender_name") ?: "Pelanggan").trim()
        val apiKey = (intent.getStringExtra("reply_apikey") ?: NfNotifHelper.DEFAULT_ANON_KEY).trim().ifEmpty {
            NfNotifHelper.DEFAULT_ANON_KEY
        }
        val notifId = intent.getIntExtra("notif_id", 700001)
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
                    put("sender_role", "customer")
                    put("sender_name", senderName.ifEmpty { "Pelanggan" })
                    put("message", replyText)
                }
                val c = (URL(NfNotifHelper.DEFAULT_REPLY_URL).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 4000
                    readTimeout = 4500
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
                    NfNotifHelper.appendChatHistoryLine(context, orderId, "Anda", "$replyText ✓", true)
                    NfNotifHelper.showChatNotification(
                        context, notifId, orderId, "Chat Pesanan #$orderId",
                        receiptToken, senderName, apiKey, true
                    )
                } else {
                    val errTitle = if (httpCode > 0) "Gagal kirim ($httpCode) • Coba lagi" else "Gagal kirim (Jaringan) • Coba lagi"
                    NfNotifHelper.showChatNotification(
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

MAIN_ACTIVITY_KT = r'''__PKG_LINE__// NF_FCM_V4_OTA
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "id.my.nutrifresh.app/notif"
        private const val UPDATER_CHANNEL = "id.my.nutrifresh.app/updater"
        private const val SETTINGS_CHANNEL = "id.my.nutrifresh/settings"
        @Volatile
        var isForeground: Boolean = false
    }

    private var notifChannel: MethodChannel? = null
    private var dartReady: Boolean = false
    private var pendingInitialTap: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NfNotifHelper.ensureChannel(this)
        captureTapFromIntent(intent, emitImmediately = false)
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
        NfNotifHelper.cancelLiveOrderNotification(this)
        NfNotifHelper.clearTrackedChatNotifications(this)
    }

    override fun onPause() {
        super.onPause()
    }

    override fun onStop() {
        isForeground = false
        NfNotifHelper.showLiveOrderIfActive(this)
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NfNotifHelper.ensureChannel(this)
        dartReady = false
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
        notifChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "dartReady" -> {
                    dartReady = true
                    result.success(true)
                }
                "ensureChannel" -> {
                    NfNotifHelper.ensureChannel(this)
                    result.success(true)
                }
                "showLocal" -> {
                    val title = call.argument<String>("title") ?: "NutriFresh"
                    val body = call.argument<String>("body") ?: ""
                    val orderCode = call.argument<String>("orderCode") ?: ""
                    val eventType = call.argument<String>("eventType") ?: ""
                    val extras = Bundle().apply {
                        call.argument<String>("senderName")?.takeIf { it.isNotBlank() }?.let { putString("sender_name", it) }
                        call.argument<String>("chatText")?.takeIf { it.isNotBlank() }?.let { putString("chat_text", it) }
                        call.argument<String>("receiptToken")?.takeIf { it.isNotBlank() }?.let { putString("receipt_token", it) }
                        call.argument<String>("replyApiKey")?.takeIf { it.isNotBlank() }?.let { putString("reply_apikey", it) }
                    }
                    NfNotifHelper.showNotification(this, title, body, orderCode, eventType, extras)
                    result.success(true)
                }
                "syncLiveOrder" -> {
                    val jsonStr = call.arguments as? String
                    NfNotifHelper.saveLiveOrderState(this, jsonStr)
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

        val updCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
        updCh.setMethodCallHandler { call, result ->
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
                        result.success(
                            mapOf(
                                "versionName" to (pInfo.versionName ?: ""),
                                "versionCode" to vCode.toInt()
                            )
                        )
                    } catch (e: Throwable) {
                        result.error("VER_ERR", e.message ?: "Gagal membaca versi aplikasi", null)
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
                    } else {
                        true
                    }
                    result.success(allowed)
                }
                "openUnknownSourcesSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val i = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(i)
                        }
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("SETTINGS_ERR", e.message ?: "Gagal membuka pengaturan izin", null)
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
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.nf_updater_provider",
                            file
                        )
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SETTINGS_CHANNEL).setMethodCallHandler { call, result ->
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
                // Xiaomi / Redmi / POCO (MIUI & HyperOS): lompat langsung ke daftar Perizinan aplikasi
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
        if (emitImmediately && dartReady && notifChannel != null) {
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
    xml_dir = res_dir / "xml"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    values_dir.mkdir(parents=True, exist_ok=True)
    xml_dir.mkdir(parents=True, exist_ok=True)
    (drawable_dir / "ic_stat_nutrifresh.xml").write_text(NOTIF_ICON_XML, encoding="utf-8")
    (values_dir / "nf_notif_colors.xml").write_text(NOTIF_COLORS_XML, encoding="utf-8")
    (xml_dir / "nf_updater_paths.xml").write_text(NF_UPDATER_PATHS_XML, encoding="utf-8")
    print("[fcm] Wrote monochrome ic_stat_nutrifresh.xml, nf_notif_colors.xml & nf_updater_paths.xml")


def patch_native_kotlin_push(android_dir: Path) -> tuple[str, str]:
    """Tulis NfNotifHelper.kt, NfPushDataReceiver.kt, NfDirectReplyReceiver.kt, dan patch MainActivity.kt."""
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
        return "", ""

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
    (pkg_dir / "NfDirectReplyReceiver.kt").write_text(
        NF_DIRECT_REPLY_RECEIVER_KT.replace("__PKG_LINE__", pkg_line),
        encoding="utf-8",
    )
    kt_file.write_text(
        MAIN_ACTIVITY_KT.replace("__PKG_LINE__", pkg_line),
        encoding="utf-8",
    )
    print(f"[fcm] Patched MainActivity.kt + NfNotifHelper.kt + NfPushDataReceiver.kt + NfDirectReplyReceiver.kt in {pkg_dir}")
    push_fqn = f"{kt_pkg}.NfPushDataReceiver" if kt_pkg else ".NfPushDataReceiver"
    reply_fqn = f"{kt_pkg}.NfDirectReplyReceiver" if kt_pkg else ".NfDirectReplyReceiver"
    return push_fqn, reply_fqn


def ensure_official_package_id(app_dir: Path, android_dir: Path) -> None:
    """Pastikan aplikasi Flutter resmi memakai Package ID produksi `id.my.nutrifresh.app`."""
    official_id = "id.my.nutrifresh.app"
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if not gp.exists():
            continue
        txt = gp.read_text(encoding="utf-8")
        new_txt = re.sub(
            r'(applicationId\s*=\s*")[^"]+(")',
            rf'\g<1>{official_id}\2',
            txt,
        )
        new_txt = re.sub(
            r'(applicationId\s+")[^"]+(")',
            rf'\g<1>{official_id}\2',
            new_txt,
        )
        if new_txt != txt:
            gp.write_text(new_txt, encoding="utf-8")
            print(f"[fcm] Switched Gradle applicationId -> {official_id} in {gp.name}")

    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if manifest.exists():
        mt = manifest.read_text(encoding="utf-8")
        new_mt = mt.replace('android:scheme="id.my.nutrifresh.customer"', f'android:scheme="{official_id}"')
        if new_mt != mt:
            manifest.write_text(new_mt, encoding="utf-8")
            print(f"[fcm] Switched AndroidManifest OAuth scheme -> {official_id}")

    plist = app_dir / "ios" / "Runner" / "Info.plist"
    if plist.exists():
        pt = plist.read_text(encoding="utf-8")
        new_pt = pt.replace("id.my.nutrifresh.customer", official_id)
        if "<string>nutrifresh</string>" not in new_pt and f"<string>{official_id}</string>" in new_pt:
            new_pt = new_pt.replace(
                f"<string>{official_id}</string>",
                f"<string>{official_id}</string>\n\t\t\t\t<string>nutrifresh</string>",
                1,
            )
        if new_pt != pt:
            plist.write_text(new_pt, encoding="utf-8")
            print(f"[fcm] Switched iOS Info.plist URL scheme -> {official_id} + nutrifresh")


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[fcm] android/ directory not found, skipping.")
        return 0

    ensure_official_package_id(app_dir, android_dir)
    patch_android_resources(android_dir)
    receiver_fqn, reply_fqn = patch_native_kotlin_push(android_dir)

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

        if "android.permission.REQUEST_INSTALL_PACKAGES" not in mt and "<application" in mt:
            mt = mt.replace(
                "<application",
                '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />\n\n    <application',
                1,
            )
            changed = True
            print("[fcm] Ensured REQUEST_INSTALL_PACKAGES permission for in-app APK updates.")

        if 'android:allowBackup=' not in mt and '<application' in mt:
            mt = mt.replace(
                '<application',
                '<application\n        android:allowBackup="false"',
                1,
            )
            changed = True
            print("[fcm] Hardened android:allowBackup=\"false\" in AndroidManifest.xml.")

        if 'android:scheme="https"' not in mt and '</manifest>' in mt:
            queries_block = (
                '\n    <queries>\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.VIEW" />\n'
                '            <data android:scheme="https" />\n'
                '        </intent>\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.VIEW" />\n'
                '            <data android:scheme="http" />\n'
                '        </intent>\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.DIAL" />\n'
                '            <data android:scheme="tel" />\n'
                '        </intent>\n'
                '    </queries>'
            )
            mt = mt.replace('</manifest>', queries_block + '\n</manifest>', 1)
            changed = True
            print("[fcm] Added Android 11+ <queries> (https/http/tel) to AndroidManifest.xml.")

        if 'android:launchMode="singleTop"' in mt:
            mt = mt.replace('android:launchMode="singleTop"', 'android:launchMode="singleTask"', 1)
            changed = True
            print("[fcm] Switched MainActivity launchMode -> singleTask (seamless WA deep-link resume).")

        if 'flutter_deeplinking_enabled' not in mt and '</activity>' in mt:
            mt = mt.replace(
                '</activity>',
                '\n            <meta-data android:name="flutter_deeplinking_enabled" android:value="false" />\n        </activity>',
                1,
            )
            changed = True
            print("[fcm] Disabled Flutter Navigator auto-route override for /open deep links.")

        if 'android:host="nutrifresh.my.id"' not in mt and '</activity>' in mt:
            web_intent = (
                '\n            <intent-filter android:autoVerify="true">\n'
                '                <action android:name="android.intent.action.VIEW" />\n'
                '                <category android:name="android.intent.category.DEFAULT" />\n'
                '                <category android:name="android.intent.category.BROWSABLE" />\n'
                '                <data android:scheme="https" android:host="nutrifresh.my.id" android:pathPrefix="/open" />\n'
                '            </intent-filter>\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.VIEW" />\n'
                '                <category android:name="android.intent.category.DEFAULT" />\n'
                '                <category android:name="android.intent.category.BROWSABLE" />\n'
                '                <data android:scheme="nutrifresh" android:host="open" />\n'
                '            </intent-filter>'
            )
            mt = mt.replace('</activity>', web_intent + '\n        </activity>', 1)
            changed = True
            print("[fcm] Added verified Android App Links (/open) + nutrifresh://open intent-filters.")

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
        if reply_fqn and "NfDirectReplyReceiver" not in mt:
            meta_blocks.append(
                '        <receiver\n'
                f'            android:name="{reply_fqn}"\n'
                '            android:exported="false" />'
            )
        if "nf_updater_provider" not in mt:
            meta_blocks.append(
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

        if meta_blocks and "</application>" in mt:
            inject = "\n" + "\n".join(meta_blocks) + "\n    </application>"
            mt = mt.replace("</application>", inject, 1)
            changed = True
            print(f"[fcm] Injected {len(meta_blocks)} FCM manifest entries (channel/icon/color/receivers).")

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

    pkg_id = "id.my.nutrifresh.app"
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if gp.exists():
            m = re.search(r'applicationId\s*=?\s*"([^"]+)"', gp.read_text(encoding="utf-8"))
            if m:
                pkg_id = m.group(1)
                break

    clients = parsed.get("client")
    if isinstance(clients, list) and clients:
        has_pkg = any(
            (c.get("client_info", {}).get("android_client_info", {}).get("package_name") == pkg_id)
            for c in clients
            if isinstance(c, dict)
        )
        if not has_pkg:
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
