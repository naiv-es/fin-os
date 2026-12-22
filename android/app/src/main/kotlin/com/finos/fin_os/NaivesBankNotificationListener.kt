package com.finos.fin_os

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Opt-in on-device Android NotificationListenerService for Milestone 4.
 * Strictly whitelisted to Indonesian bank/e-wallet packages; never reads other apps.
 * Forwards raw alert text to MainActivity -> Flutter MethodChannel -> pending_captures inbox.
 */
class NaivesBankNotificationListener : NotificationListenerService() {
    companion object {
        private val WHITELIST = setOf(
            "id.co.bri.brimo",
            "com.bri.creditcard",
            "id.co.bri.creditcard",
            "com.bca.mybca.omni.android",
            "com.bca",
            "id.bmri.livin",
            "id.krom.android",
            "com.gojek.gopay",
            "com.gojek.app",
            "com.shopee.id",
            "com.shopeepay.id",
        )

        @Volatile
        var onAlert: ((pkg: String, title: String, body: String) -> Unit)? = null
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (!WHITELIST.contains(pkg)) return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val body = if (bigText.isNotEmpty()) bigText else text
        if (body.isEmpty()) return

        onAlert?.invoke(pkg, title, body)
    }
}
