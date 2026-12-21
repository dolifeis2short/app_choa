package info.choa.app_choa

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.speech.RecognizerIntent
import android.util.Base64
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.PermissionController
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val SPEECH_CHANNEL = "choa.info/speech"
        private const val CARD_NOTIF_CHANNEL = "choa.info/card_notifications"
        private const val SHARE_CHANNEL = "choa.info/share"
        private const val HEALTH_CONNECT_CHANNEL = "choa.info/health_connect"
        private const val REQ_CODE_SPEECH = 4091
        private const val MAX_SHARED_IMAGE_BYTES = 8 * 1024 * 1024
    }

    private var pendingSpeechResult: MethodChannel.Result? = null
    private var pendingHealthPermissionResult: MethodChannel.Result? = null
    private var shareChannel: MethodChannel? = null
    private var pendingSharePayload: Map<String, Any?>? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val activityScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var healthPermissionLauncher: ActivityResultLauncher<Set<String>>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        healthPermissionLauncher = try {
            registerForActivityResult(
                PermissionController.createRequestPermissionResultContract()
            ) { _ ->
                val callback = pendingHealthPermissionResult
                pendingHealthPermissionResult = null
                if (callback != null) {
                    activityScope.launch {
                        val status = withContext(Dispatchers.IO) {
                            HealthConnectManager.getStatusMap(applicationContext)
                        }
                        callback.success(status)
                    }
                }
            }
        } catch (_: Throwable) {
            null
        }
        handleIncomingShareIntent(intent, notifyFlutter = false)
    }

    override fun onDestroy() {
        activityScope.cancel()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingShareIntent(intent, notifyFlutter = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SPEECH_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "listen") {
                    if (pendingSpeechResult != null) {
                        result.error("BUSY", "이미 음성 입력이 진행 중입니다.", null)
                        return@setMethodCallHandler
                    }
                    val locale = call.argument<String>("locale") ?: "ko-KR"
                    val prompt = call.argument<String>("prompt") ?: "말씀해 주세요..."
                    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                        putExtra(
                            RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                            RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                        )
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                        putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                    }
                    try {
                        pendingSpeechResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_CODE_SPEECH)
                    } catch (_: ActivityNotFoundException) {
                        pendingSpeechResult = null
                        result.error(
                            "UNAVAILABLE",
                            "이 기기에서 음성 인식 앱을 찾을 수 없습니다.",
                            null
                        )
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CARD_NOTIF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> {
                        result.success(CardNotificationStore.getStatusMap(applicationContext))
                    }
                    "configure" -> {
                        val enabled = call.argument<Boolean>("enabled")
                        val endpointUrl = call.argument<String>("endpointUrl")
                        val ingestToken = call.argument<String>("ingestToken")
                        val includeSms = call.argument<Boolean>("includeSms")
                        CardNotificationStore.configure(
                            context = applicationContext,
                            enabled = enabled,
                            endpointUrl = endpointUrl,
                            ingestToken = ingestToken,
                            includeSms = includeSms,
                        )
                        if (enabled == true) {
                            CardNotificationStore.flushPendingAsync(applicationContext)
                        }
                        result.success(CardNotificationStore.getStatusMap(applicationContext))
                    }
                    "openPermissionSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppDetailsSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", packageName, null)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "flushQueue" -> {
                        CardNotificationStore.flushPendingAsync(applicationContext) { updated ->
                            mainHandler.post { result.success(updated) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
        shareChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingShare" -> {
                    val payload = pendingSharePayload
                    pendingSharePayload = null
                    result.success(payload)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HEALTH_CONNECT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> {
                        activityScope.launch {
                            val status = withContext(Dispatchers.IO) {
                                HealthConnectManager.getStatusMap(applicationContext)
                            }
                            result.success(status)
                        }
                    }
                    "requestPermissions" -> {
                        val sdkStatus = HealthConnectManager.getSdkStatusString(applicationContext)
                        if (sdkStatus != "available") {
                            result.success(
                                mapOf(
                                    "sdkStatus" to sdkStatus,
                                    "hasPermissions" to false,
                                    "grantedCount" to 0,
                                    "totalCount" to HealthConnectManager.DATA_READ_PERMISSIONS.size,
                                    "backgroundReadSupported" to false,
                                    "backgroundReadGranted" to false,
                                )
                            )
                            return@setMethodCallHandler
                        }
                        if (pendingHealthPermissionResult != null) {
                            result.error("BUSY", "이미 Health Connect 권한 요청이 진행 중입니다.", null)
                            return@setMethodCallHandler
                        }
                        val launcher = healthPermissionLauncher
                        if (launcher == null) {
                            result.error("UNAVAILABLE", "이 기기에서 Health Connect 권한 요청기를 초기화할 수 없습니다.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            pendingHealthPermissionResult = result
                            val perms = HealthConnectManager.getRequestablePermissions(applicationContext)
                            launcher.launch(perms)
                        } catch (e: Exception) {
                            pendingHealthPermissionResult = null
                            result.error("LAUNCH_FAILED", e.message ?: "권한 화면을 열지 못했습니다.", null)
                        }
                    }
                    "requestBackgroundPermission" -> {
                        if (pendingHealthPermissionResult != null) {
                            result.error("BUSY", "이미 권한 요청이 진행 중입니다.", null)
                            return@setMethodCallHandler
                        }
                        val launcher = healthPermissionLauncher
                        if (launcher == null) {
                            result.error("UNAVAILABLE", "이 기기에서 Health Connect 권한 요청기를 초기화할 수 없습니다.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            pendingHealthPermissionResult = result
                            launcher.launch(
                                setOf(androidx.health.connect.client.permission.HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)
                            )
                        } catch (e: Exception) {
                            pendingHealthPermissionResult = null
                            result.error("LAUNCH_FAILED", e.message ?: "백그라운드 권한 요청 실패", null)
                        }
                    }
                    "configureAutoSync" -> {
                        val enabled = call.argument<Boolean>("enabled")
                        val endpointUrl = call.argument<String>("endpointUrl")
                        val sessionToken = call.argument<String>("sessionToken")
                        val state = HealthSyncStore.configure(
                            context = applicationContext,
                            enabled = enabled,
                            endpointUrl = endpointUrl,
                            sessionToken = sessionToken,
                        )
                        result.success(state)
                    }
                    "syncNow" -> {
                        val days = call.argument<Int>("days") ?: 14
                        activityScope.launch {
                            val res = withContext(Dispatchers.IO) {
                                HealthSyncStore.runSyncNow(applicationContext, days)
                            }
                            result.success(res)
                        }
                    }
                    "openSettings" -> {
                        result.success(HealthConnectManager.openSettings(this))
                    }
                    "readSnapshot" -> {
                        val days = call.argument<Int>("days") ?: 14
                        activityScope.launch {
                            try {
                                val snapshot = withContext(Dispatchers.IO) {
                                    HealthConnectManager.readHealthSnapshot(applicationContext, days)
                                }
                                result.success(snapshot)
                            } catch (e: Exception) {
                                result.error("READ_FAILED", e.message ?: "Health Connect 데이터 조회 실패", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleIncomingShareIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        val type = intent.type.orEmpty()
        val subject = (intent.getStringExtra(Intent.EXTRA_SUBJECT)
            ?: intent.getStringExtra(Intent.EXTRA_TITLE)
            ?: "").trim()
        val text = (intent.getStringExtra(Intent.EXTRA_TEXT) ?: "").trim()

        var imageFilename: String? = null
        var imageMimeType: String? = null
        var imageBase64: String? = null

        if (type.startsWith("image/")) {
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri != null) {
                val img = readSharedImage(uri, type)
                if (img != null) {
                    imageFilename = img.first
                    imageMimeType = img.second
                    imageBase64 = img.third
                }
            }
        }

        if (subject.isEmpty() && text.isEmpty() && imageBase64 == null) return

        val payload = mapOf<String, Any?>(
            "subject" to subject,
            "text" to text,
            "mimeType" to type,
            "imageFilename" to imageFilename,
            "imageMimeType" to imageMimeType,
            "imageBase64" to imageBase64,
            "receivedAtMs" to System.currentTimeMillis(),
        )
        pendingSharePayload = payload

        if (notifyFlutter && shareChannel != null) {
            mainHandler.post {
                shareChannel?.invokeMethod("onShareReceived", payload)
            }
        }
    }

    private fun readSharedImage(uri: Uri, fallbackMime: String): Triple<String, String, String>? {
        return try {
            val mime = contentResolver.getType(uri)?.takeIf { it.startsWith("image/") }
                ?: fallbackMime.takeIf { it.startsWith("image/") }
                ?: "image/jpeg"
            var filename = ""
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) filename = cursor.getString(idx)?.trim().orEmpty()
                }
            }
            if (filename.isEmpty()) {
                val ext = when {
                    mime.contains("png") -> "png"
                    mime.contains("webp") -> "webp"
                    mime.contains("gif") -> "gif"
                    else -> "jpg"
                }
                filename = "shared_${System.currentTimeMillis()}.$ext"
            }

            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(16 * 1024)
                var total = 0
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    total += n
                    if (total > MAX_SHARED_IMAGE_BYTES) return null
                    out.write(buf, 0, n)
                }
                out.toByteArray()
            } ?: return null

            if (bytes.isEmpty()) return null
            Triple(filename, mime, Base64.encodeToString(bytes, Base64.NO_WRAP))
        } catch (_: Exception) {
            null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CODE_SPEECH) {
            val callback = pendingSpeechResult
            pendingSpeechResult = null
            if (callback != null) {
                if (resultCode == Activity.RESULT_OK && data != null) {
                    val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                    val text = matches?.firstOrNull()?.trim() ?: ""
                    callback.success(text)
                } else {
                    callback.success("")
                }
            }
        }
    }
}
