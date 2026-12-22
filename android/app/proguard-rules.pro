# Flutter wrapper & native bridges
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep Naives Accountant opt-in NotificationListenerService & MainActivity
-keep class com.finos.fin_os.** { *; }

# Critical for flutter_local_notifications scheduled alarms under R8
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepattributes Signature
-keepattributes *Annotation*

# Google Tink / flutter_secure_storage Keystore encryption
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**

# AndroidX Biometric / local_auth
-keep class androidx.biometric.** { *; }

# Flutter optional deferred-components references (unused in standard Play AAB)
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

