import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.strongvpn.client.strongvpn_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.strongvpn.client.strongvpn_free"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        getByName("debug") {
            val localDebugKeystore = file("/home/dev/.android/debug.keystore")
            if (localDebugKeystore.exists()) {
                storeFile = localDebugKeystore
            }
        }
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                val storePath = keystoreProperties.getProperty("storeFile")
                storeFile = if (storePath != null) rootProject.file(storePath) else null
                storePassword = keystoreProperties.getProperty("storePassword")
            }
            // Sign with every scheme the installer/Play Protect checks for.
            // v2-only APKs trip scanner warnings on Android 11+ and break key
            // rotation; v1 keeps installs working on old devices.
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
            enableV4Signing = true
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }
}

gradle.taskGraph.whenReady {
    val aarFile = file("libs/xraymobile.aar")
    if (hasTask(":app:assembleRelease") || hasTask(":app:bundleRelease")) {
        if (!keystorePropertiesFile.exists()) {
            throw GradleException(
                "Release build requires signing configuration.\n" +
                "Please create 'android/key.properties' containing:\n" +
                "  storePassword=...\n" +
                "  keyPassword=...\n" +
                "  keyAlias=...\n" +
                "  storeFile=path/to/keystore.jks"
            )
        }
    }
    if (hasTask(":app:assembleDebug") || hasTask(":app:assembleRelease") || hasTask(":app:bundleRelease")) {
        if (!aarFile.exists()) {
            throw GradleException(
                "Missing required native library: android/app/libs/xraymobile.aar.\n" +
                "Please read android/app/libs/README.md for instructions on building or placing xraymobile.aar."
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// In-process Xray-core (gomobile binding).
dependencies {
    implementation(files("libs/xraymobile.aar"))
}
