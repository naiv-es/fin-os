import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val appIdOverride = providers.gradleProperty("appId").orNull?.trim().orEmpty()
val enableAutoCapture =
    providers.gradleProperty("enableAutoCapture").orNull?.toBooleanStrictOrNull()
        ?: System.getenv("ENABLE_AUTO_CAPTURE")?.toBooleanStrictOrNull()
        ?: true

android {
    namespace = "com.finos.fin_os"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Fresh package ID so Google's $0 Limited Distribution console accepts registration
        // (com.finos.fin_os was already sideloaded). Keep `namespace` unchanged so Kotlin
        // classes and ProGuard rules remain 100% intact. Override via `-PappId=...` if needed.
        applicationId = if (appIdOverride.isNotEmpty()) appIdOverride else "id.vian.naivesaccountant"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets {
        if (!enableAutoCapture) {
            // Optional clean APK overlay removing NotificationListenerService when
            // -PenableAutoCapture=false or ENABLE_AUTO_CAPTURE=false is explicitly requested.
            getByName("release") {
                manifest.srcFile("src/noautocapture/AndroidManifest.xml")
            }
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Uses production upload keystore when android/key.properties is present;
            // falls back to debug signing strictly for local sideload/CI verification.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
