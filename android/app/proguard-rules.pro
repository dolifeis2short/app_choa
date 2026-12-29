# Keep app_choa native Android components (e.g., CardNotificationListenerService)
-keep class info.choa.app_choa.** { *; }

# Keep Flutter embedding fragment/activity classes instantiated via reflection
-keep class io.flutter.embedding.android.FlutterFragment { *; }
-keep class io.flutter.embedding.android.FlutterFragmentActivity { *; }
-keep class io.flutter.plugins.** { *; }
