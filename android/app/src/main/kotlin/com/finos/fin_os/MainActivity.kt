package com.finos.fin_os

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.naives.accountant/auto_capture"
    private val mainHandler = Handler(Looper.getMainLooper())

    private fun isServiceDeclared(): Boolean {
        val intent = Intent(NotificationListenerService.SERVICE_INTERFACE).setPackage(packageName)
        val services = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.queryIntentServices(
                intent,
                PackageManager.ResolveInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.queryIntentServices(intent, PackageManager.GET_META_DATA)
        }
        return services.any {
            it.serviceInfo?.name == NaivesBankNotificationListener::class.java.name
        }
    }

    private fun isListenerGranted(): Boolean {
        val enabled = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners",
        ).orEmpty()
        if (enabled.isEmpty()) return false
        val expectedClass = NaivesBankNotificationListener::class.java.name
        return enabled.split(':').any { raw ->
            val entry = raw.trim()
            if (entry.isEmpty()) return@any false
            val cn = ComponentName.unflattenFromString(entry)
            if (cn != null) {
                cn.packageName == packageName &&
                    (cn.className == expectedClass ||
                        cn.className.endsWith(".NaivesBankNotificationListener"))
            } else {
                entry.startsWith("$packageName/") &&
                    entry.contains("NaivesBankNotificationListener")
            }
        }
    }

    private fun tryRequestRebind() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            isServiceDeclared() &&
            isListenerGranted()
        ) {
            try {
                NotificationListenerService.requestRebind(
                    ComponentName(this, NaivesBankNotificationListener::class.java),
                )
            } catch (_: Exception) {
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isListenerEnabled" -> {
                    result.success(isListenerGranted())
                }
                "isServiceDeclared" -> {
                    result.success(isServiceDeclared())
                }
                "getListenerStatus" -> {
                    val declared = isServiceDeclared()
                    val granted = isListenerGranted()
                    val captureEnabled = NaivesBankNotificationListener.isCaptureEnabled(this)
                    val queuedCount = NaivesBankNotificationListener.queuedAlertCount(this)
                    if (captureEnabled && declared && granted) {
                        tryRequestRebind()
                    }
                    result.success(
                        mapOf(
                            "declared" to declared,
                            "granted" to granted,
                            "captureEnabled" to captureEnabled,
                            "queuedCount" to queuedCount,
                        ),
                    )
                }
                "setCaptureEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    NaivesBankNotificationListener.setCaptureEnabled(this, enabled)
                    if (enabled) {
                        tryRequestRebind()
                    }
                    result.success(null)
                }
                "drainQueuedAlerts" -> {
                    result.success(NaivesBankNotificationListener.drainQueuedAlerts(this))
                }
                "openListenerSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }
                "openAppDetailsSettings" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        )
                        startActivity(intent)
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        NaivesBankNotificationListener.onAlert = { pkg, title, body ->
            mainHandler.post {
                try {
                    channel.invokeMethod(
                        "onBankNotification",
                        mapOf("package" to pkg, "title" to title, "body" to body),
                    )
                } catch (_: Exception) {
                    NaivesBankNotificationListener.enqueueAlert(applicationContext, pkg, title, body)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (NaivesBankNotificationListener.isCaptureEnabled(this)) {
            tryRequestRebind()
        }
    }

    override fun onDestroy() {
        NaivesBankNotificationListener.onAlert = null
        super.onDestroy()
    }
}
