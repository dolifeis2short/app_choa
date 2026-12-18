package info.choa.app_choa

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val SPEECH_CHANNEL = "choa.info/speech"
        private const val REQ_CODE_SPEECH = 4091
    }

    private var pendingSpeechResult: MethodChannel.Result? = null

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
