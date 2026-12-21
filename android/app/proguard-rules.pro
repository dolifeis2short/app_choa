# Keep WorkManager & Room database implementations instantiated via reflection at app startup.
# Without these explicit rules, R8 full mode (AGP 9+) strips WorkDatabase_Impl.<init>()
# and causes WorkManagerInitializer to crash inside InitializationProvider.onCreate()
# before MainActivity even launches.
-keep class androidx.work.** { *; }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
    public *;
}
-keep class * extends androidx.work.CoroutineWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
    public *;
}
-keep class androidx.room.** { *; }
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
    *;
}
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl {
    public <init>();
    *;
}

# Keep AndroidX App Startup initializers instantiated via reflection
-keep class * implements androidx.startup.Initializer {
    public <init>();
    *;
}

# Keep app_choa native Android components, Health Connect manager, and WorkManager workers
-keep class info.choa.app_choa.** { *; }

# Keep Jetpack Health Connect SDK records, contracts, protobufs, and IPC services
-keep class androidx.health.connect.** { *; }
-keep class androidx.health.platform.** { *; }

# Keep Flutter embedding fragment/activity classes instantiated via reflection
-keep class io.flutter.embedding.android.FlutterFragment { *; }
-keep class io.flutter.embedding.android.FlutterFragmentActivity { *; }
-keep class io.flutter.plugins.** { *; }

# Keep Kotlin Coroutines Android Main dispatcher ServiceLoader classes
-keep class kotlinx.coroutines.android.** { *; }
