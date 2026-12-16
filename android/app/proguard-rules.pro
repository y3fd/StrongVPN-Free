# Flutter ProGuard Rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.**  { *; }

# GoMobile Xraymobile bindings: preserve JNI exported packages, classes, and native methods
-keep class go.** { *; }
-keep class xraymobile.** { *; }
-keep class com.strongvpn.xraycore.xraymobile.** { *; }
-keep class com.strongvpn.client.strongvpn_app.** { *; }

-keepclasseswithmembernames class * {
    native <methods>;
}

# Suppress warnings for optional Play Core split install deferred components
-dontwarn com.google.android.play.core.**
