# Flutter specific rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Flutter Background Service
-keep class id.flutter.flutter_background_service.** { *; }

# Geolocator
-keep class com.baseflow.geolocator.** { *; }

# Google Play Services Location
-keep class com.google.android.gms.location.** { *; }

# Keep Kotlin metadata
-keep class kotlin.Metadata { *; }

# Keep our BootReceiver
-keep class com.exectracker.app.BootReceiver { *; }

# Keep our MainActivity
-keep class com.exectracker.app.MainActivity { *; }

# HTTP client
-keepattributes Signature
-keepattributes *Annotation*
-keep class sun.misc.Unsafe { *; }
-keep class com.google.gson.** { *; }

# Flutter Secure Storage
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# SQFlite
-keep class com.tekartik.sqflite.** { *; }

# Connectivity Plus
-keep class dev.fluttercommunity.plus.connectivity.** { *; }

# WorkManager
-keep class androidx.work.** { *; }
-keepclassmembers class * extends androidx.work.Worker {
    public <init>(android.content.Context,androidx.work.WorkerParameters);
}
