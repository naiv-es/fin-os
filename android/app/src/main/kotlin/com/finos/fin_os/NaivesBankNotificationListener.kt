package com.finos.fin_os

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/**
 * Opt-in on-device Android NotificationListenerService.
 * Strictly whitelisted to Indonesian bank/e-wallet packages; never reads other apps.
 * Persists alerts into a bounded SharedPreferences queue when Flutter UI is closed/backgrounded,
 * and forwards live alerts immediately to MainActivity -> Flutter MethodChannel -> pending_captures inbox.
 */
class NaivesBankNotificationListener : NotificationListenerService() {
    companion object {
        private const val PREFS_NAME = "naives_auto_capture_prefs"
        private const val KEY_CAPTURE_ENABLED = "capture_enabled"
        private const val KEY_QUEUED_ALERTS = "queued_alerts"
        private const val MAX_QUEUED_ALERTS = 50
        private const val DEDUPE_WINDOW_MS = 60_000L

        private val queueLock = Any()

        private val WHITELIST = setOf(
            "id.co.bri.brimo",
            "com.bri.creditcard",
            "id.co.bri.creditcard",
            "com.bca.mybca.omni.android",
            "com.bca",
            "id.bmri.livin",
            "id.krom.android",
            "com.jago.digitalBanking",
            "id.co.bankbkemobile.digitalbank",
            "com.gojek.gopay",
            "com.gojek.app",
            "com.shopee.id",
            "com.shopeepay.id",
            "ovo.id",
            "id.dana",
        )

        @Volatile
        var onAlert: ((pkg: String, title: String, body: String) -> Unit)? = null

        fun isCaptureEnabled(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getBoolean(KEY_CAPTURE_ENABLED, false)
        }

        fun setCaptureEnabled(context: Context, enabled: Boolean) {
            synchronized(queueLock) {
                val editor = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_CAPTURE_ENABLED, enabled)
                if (!enabled) {
                    editor.remove(KEY_QUEUED_ALERTS)
                }
                editor.apply()
            }
        }

        fun enqueueAlert(context: Context, pkg: String, title: String, body: String) {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUED_ALERTS, "[]").orEmpty()
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    JSONArray()
                }
                val nowMs = System.currentTimeMillis()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val prevTs = obj.optLong("tsMs", 0L)
                    if (nowMs - prevTs <= DEDUPE_WINDOW_MS &&
                        obj.optString("package") == pkg &&
                        obj.optString("title") == title &&
                        obj.optString("body") == body
                    ) {
                        return
                    }
                }
                val entry = JSONObject().apply {
                    put("package", pkg)
                    put("title", title)
                    put("body", body)
                    put("tsMs", nowMs)
                }
                arr.put(entry)
                val trimmed = if (arr.length() > MAX_QUEUED_ALERTS) {
                    val start = arr.length() - MAX_QUEUED_ALERTS
                    val out = JSONArray()
                    for (i in start until arr.length()) {
                        out.put(arr.get(i))
                    }
                    out
                } else {
                    arr
                }
                prefs.edit().putString(KEY_QUEUED_ALERTS, trimmed.toString()).apply()
            }
        }

        fun drainQueuedAlerts(context: Context): List<Map<String, Any>> {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUED_ALERTS, "[]").orEmpty()
                prefs.edit().remove(KEY_QUEUED_ALERTS).apply()
                val arr = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    return emptyList()
                }
                val out = ArrayList<Map<String, Any>>(arr.length())
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val pkg = obj.optString("package")
                    val title = obj.optString("title")
                    val body = obj.optString("body")
                    val tsMs = obj.optLong("tsMs", 0L)
                    if (pkg.isEmpty() || body.isEmpty()) continue
                    out.add(
                        mapOf(
                            "package" to pkg,
                            "title" to title,
                            "body" to body,
                            "tsMs" to tsMs,
                        ),
                    )
                }
                return out
            }
        }

        fun queuedAlertCount(context: Context): Int {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUED_ALERTS, "[]").orEmpty()
                return try {
                    JSONArray(raw).length()
                } catch (_: Exception) {
                    0
                }
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (sbn.isOngoing) return
        val pkg = sbn.packageName ?: return
        if (!WHITELIST.contains(pkg)) return
        if (!isCaptureEnabled(applicationContext)) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val textLines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim()?.takeIf(String::isNotEmpty) }
            ?.joinToString(" | ")
            .orEmpty()
        val body = when {
            bigText.isNotEmpty() -> bigText
            textLines.isNotEmpty() && (text.isEmpty() || textLines.length > text.length) -> textLines
            else -> text
        }
        if (body.isEmpty()) return

        val listener = onAlert
        if (listener != null) {
            listener.invoke(pkg, title, body)
        } else {
            enqueueAlert(applicationContext, pkg, title, body)
        }
    }
}
