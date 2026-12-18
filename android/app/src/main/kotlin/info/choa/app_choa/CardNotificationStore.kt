package info.choa.app_choa

import android.content.Context
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

object CardNotificationStore {
    private const val PREFS_NAME = "choa_card_notif_prefs"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_ENDPOINT_URL = "endpoint_url"
    private const val KEY_INGEST_TOKEN = "ingest_token"
    private const val KEY_INCLUDE_SMS = "include_sms"
    private const val KEY_PENDING_QUEUE = "pending_queue"
    private const val KEY_LAST_EVENT_AT = "last_event_at"
    private const val KEY_LAST_EVENT_TITLE = "last_event_title"
    private const val KEY_LAST_EVENT_RESULT = "last_event_result"
    private const val KEY_TOTAL_SENT = "total_sent"

    const val DEFAULT_ENDPOINT_URL = "https://fin.choa.info/api/fin/notifications/ingest"
    private const val MAX_QUEUE_SIZE = 80

    val HANA_PACKAGES = setOf(
        "com.hanaskcard.paycla",       // 하나페이 (구 원큐페이)
        "com.hanaskcard.rocomo.potal", // 하나카드
    )

    val SMS_PACKAGES = setOf(
        "com.samsung.android.messaging",
        "com.google.android.apps.messaging",
    )

    private val queueLock = Any()
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun isEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLED, false)

    fun hasToken(context: Context): Boolean =
        prefs(context).getString(KEY_INGEST_TOKEN, "").orEmpty().isNotBlank()

    fun getEndpointUrl(context: Context): String =
        prefs(context).getString(KEY_ENDPOINT_URL, DEFAULT_ENDPOINT_URL)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: DEFAULT_ENDPOINT_URL

    fun isIncludeSms(context: Context): Boolean = prefs(context).getBoolean(KEY_INCLUDE_SMS, false)

    fun isAllowedPackage(context: Context, packageName: String): Boolean {
        if (HANA_PACKAGES.contains(packageName)) return true
        if (isIncludeSms(context) && SMS_PACKAGES.contains(packageName)) return true
        return false
    }

    fun isSmsPackage(packageName: String): Boolean = SMS_PACKAGES.contains(packageName)

    fun isPermissionGranted(context: Context): Boolean {
        val enabledListeners = Settings.Secure.getString(
            context.applicationContext.contentResolver,
            "enabled_notification_listeners"
        ) ?: return false
        val pkg = context.applicationContext.packageName
        return enabledListeners.split(":").any { it.contains(pkg) }
    }

    fun configure(
        context: Context,
        enabled: Boolean?,
        endpointUrl: String?,
        ingestToken: String?,
        includeSms: Boolean?,
    ) {
        val editor = prefs(context).edit()
        if (enabled != null) editor.putBoolean(KEY_ENABLED, enabled)
        if (!endpointUrl.isNullOrBlank()) editor.putString(KEY_ENDPOINT_URL, endpointUrl.trim())
        if (ingestToken != null) editor.putString(KEY_INGEST_TOKEN, ingestToken.trim())
        if (includeSms != null) editor.putBoolean(KEY_INCLUDE_SMS, includeSms)
        editor.apply()
    }

    fun getStatusMap(context: Context): Map<String, Any?> {
        val p = prefs(context)
        val pendingCount = synchronized(queueLock) { readQueue(context).length() }
        return mapOf(
            "supported" to true,
            "permissionGranted" to isPermissionGranted(context),
            "enabled" to p.getBoolean(KEY_ENABLED, false),
            "hasToken" to hasToken(context),
            "endpointUrl" to getEndpointUrl(context),
            "includeSms" to p.getBoolean(KEY_INCLUDE_SMS, false),
            "pendingCount" to pendingCount,
            "lastEventAt" to p.getLong(KEY_LAST_EVENT_AT, 0L),
            "lastEventTitle" to p.getString(KEY_LAST_EVENT_TITLE, "").orEmpty(),
            "lastEventResult" to p.getString(KEY_LAST_EVENT_RESULT, "").orEmpty(),
            "totalSent" to p.getInt(KEY_TOTAL_SENT, 0),
            "allowedPackages" to HANA_PACKAGES.toList(),
        )
    }

    fun enqueueAndFlush(context: Context, item: JSONObject) {
        val appContext = context.applicationContext
        synchronized(queueLock) {
            val queue = readQueue(appContext)
            queue.put(item)
            while (queue.length() > MAX_QUEUE_SIZE) {
                queue.remove(0)
            }
            writeQueue(appContext, queue)
        }
        flushPendingAsync(appContext)
    }

    fun flushPendingAsync(context: Context, onComplete: ((Map<String, Any?>) -> Unit)? = null) {
        val appContext = context.applicationContext
        ioExecutor.execute {
            flushPendingBlocking(appContext)
            onComplete?.invoke(getStatusMap(appContext))
        }
    }

    private fun readQueue(context: Context): JSONArray {
        val raw = prefs(context).getString(KEY_PENDING_QUEUE, "[]").orEmpty()
        return try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun writeQueue(context: Context, queue: JSONArray) {
        prefs(context).edit().putString(KEY_PENDING_QUEUE, queue.toString()).apply()
    }

    private fun flushPendingBlocking(context: Context) {
        val p = prefs(context)
        val token = p.getString(KEY_INGEST_TOKEN, "").orEmpty().trim()
        val endpoint = getEndpointUrl(context)
        if (token.isEmpty()) return

        while (true) {
            val nextItem: JSONObject = synchronized(queueLock) {
                val queue = readQueue(context)
                if (queue.length() == 0) return
                queue.optJSONObject(0) ?: run {
                    queue.remove(0)
                    writeQueue(context, queue)
                    return@flushPendingBlocking
                }
            }

            val result = postJson(endpoint, token, nextItem)
            val title = nextItem.optString("title", "")

            if (result.isSuccess) {
                synchronized(queueLock) {
                    val queue = readQueue(context)
                    if (queue.length() > 0) {
                        queue.remove(0)
                        writeQueue(context, queue)
                    }
                }
                p.edit()
                    .putLong(KEY_LAST_EVENT_AT, System.currentTimeMillis())
                    .putString(KEY_LAST_EVENT_TITLE, title)
                    .putString(KEY_LAST_EVENT_RESULT, result.message)
                    .putInt(KEY_TOTAL_SENT, p.getInt(KEY_TOTAL_SENT, 0) + 1)
                    .apply()
            } else if (result.dropItem) {
                synchronized(queueLock) {
                    val queue = readQueue(context)
                    if (queue.length() > 0) {
                        queue.remove(0)
                        writeQueue(context, queue)
                    }
                }
                p.edit()
                    .putLong(KEY_LAST_EVENT_AT, System.currentTimeMillis())
                    .putString(KEY_LAST_EVENT_TITLE, title)
                    .putString(KEY_LAST_EVENT_RESULT, result.message)
                    .apply()
            } else {
                // Keep item in queue for automatic retry (network error, 5xx, or 401 token refresh)
                p.edit()
                    .putLong(KEY_LAST_EVENT_AT, System.currentTimeMillis())
                    .putString(KEY_LAST_EVENT_TITLE, title)
                    .putString(KEY_LAST_EVENT_RESULT, result.message)
                    .apply()
                return
            }
        }
    }

    private data class PostOutcome(
        val isSuccess: Boolean,
        val dropItem: Boolean,
        val message: String,
    )

    private fun postJson(endpoint: String, token: String, payload: JSONObject): PostOutcome {
        var conn: HttpURLConnection? = null
        return try {
            val url = URL(endpoint)
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10_000
                readTimeout = 15_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("X-Fin-Ingest-Token", token)
            }
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload.toString())
                writer.flush()
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val bodyText = if (stream != null) {
                BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
            } else {
                ""
            }
            val json = try {
                if (bodyText.isNotBlank()) JSONObject(bodyText) else JSONObject()
            } catch (_: Exception) {
                JSONObject()
            }
            val msg = json.optString("message").takeIf { it.isNotBlank() }
                ?: json.optString("status").takeIf { it.isNotBlank() }
                ?: "HTTP $code"

            when {
                code in 200..299 -> PostOutcome(isSuccess = true, dropItem = false, message = msg)
                code == 400 -> PostOutcome(isSuccess = false, dropItem = true, message = "요청 오류($code): $msg")
                code == 401 || code == 403 -> PostOutcome(
                    isSuccess = false,
                    dropItem = false,
                    message = "토큰 재인증 필요($code): $msg"
                )
                else -> PostOutcome(isSuccess = false, dropItem = false, message = "서버 재시도 대기($code): $msg")
            }
        } catch (ex: Exception) {
            PostOutcome(
                isSuccess = false,
                dropItem = false,
                message = "오프라인 대기: ${ex.localizedMessage ?: "네트워크 오류"}"
            )
        } finally {
            conn?.disconnect()
        }
    }
}
