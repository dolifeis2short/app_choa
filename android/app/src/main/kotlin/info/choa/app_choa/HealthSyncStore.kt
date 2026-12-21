package info.choa.app_choa

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit

/**
 * Persists Health Connect auto-sync settings, schedules 15-minute WorkManager
 * background sync (Android OS minimum periodic interval), and uploads snapshots
 * directly to me.choa.info (`POST /api/me/health/sync`) with CHOA_SESSION_TOKEN.
 */
object HealthSyncStore {
    private const val PREFS_NAME = "choa_health_sync_prefs"
    private const val KEY_ENABLED = "auto_sync_enabled"
    private const val KEY_ENABLED_SET = "auto_sync_enabled_explicitly_set"
    private const val KEY_ENDPOINT = "endpoint_url"
    private const val KEY_SESSION_TOKEN = "session_token"
    private const val KEY_LAST_SYNC_AT = "last_sync_at"
    private const val KEY_LAST_SYNC_OK = "last_sync_ok"
    private const val KEY_LAST_SYNC_MSG = "last_sync_msg"
    private const val KEY_LAST_METRICS_COUNT = "last_metrics_count"
    private const val KEY_LAST_WORKOUTS_COUNT = "last_workouts_count"

    private const val WORK_NAME_PERIODIC = "choa_health_connect_periodic_sync"
    private const val DEFAULT_ENDPOINT = "https://me.choa.info/api/me/health/sync"
    private val KST_FMT: DateTimeFormatter =
        DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss").withZone(ZoneId.of("Asia/Seoul"))

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun configure(
        context: Context,
        enabled: Boolean?,
        endpointUrl: String?,
        sessionToken: String?,
    ): Map<String, Any?> {
        val p = prefs(context)
        val ed = p.edit()
        if (enabled != null) {
            ed.putBoolean(KEY_ENABLED, enabled)
            ed.putBoolean(KEY_ENABLED_SET, true)
        } else if (!p.getBoolean(KEY_ENABLED_SET, false)) {
            // Enable periodic DB sync by default once the app configures Health Connect
            ed.putBoolean(KEY_ENABLED, true)
        }
        if (!endpointUrl.isNullOrBlank()) ed.putString(KEY_ENDPOINT, endpointUrl.trim())
        if (sessionToken != null) ed.putString(KEY_SESSION_TOKEN, sessionToken.trim())
        ed.apply()

        val effectiveEnabled = p.getBoolean(KEY_ENABLED, true)
        if (effectiveEnabled) {
            schedulePeriodicSync(context)
        } else {
            cancelPeriodicSync(context)
        }
        return getSyncStateMap(context)
    }

    fun getSyncStateMap(context: Context): Map<String, Any?> {
        val p = prefs(context)
        return mapOf(
            "enabled" to p.getBoolean(KEY_ENABLED, !p.getBoolean(KEY_ENABLED_SET, false)),
            "intervalMinutes" to 15,
            "foregroundIntervalMinutes" to 10,
            "endpointUrl" to (p.getString(KEY_ENDPOINT, DEFAULT_ENDPOINT) ?: DEFAULT_ENDPOINT),
            "hasSessionToken" to !p.getString(KEY_SESSION_TOKEN, "").isNullOrBlank(),
            "lastSyncAt" to p.getString(KEY_LAST_SYNC_AT, null),
            "lastSyncOk" to p.getBoolean(KEY_LAST_SYNC_OK, false),
            "lastSyncMessage" to p.getString(KEY_LAST_SYNC_MSG, null),
            "lastMetricsCount" to p.getInt(KEY_LAST_METRICS_COUNT, 0),
            "lastWorkoutsCount" to p.getInt(KEY_LAST_WORKOUTS_COUNT, 0),
        )
    }

    fun schedulePeriodicSync(context: Context) {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val request = PeriodicWorkRequestBuilder<HealthSyncWorker>(15, TimeUnit.MINUTES)
            .setConstraints(constraints)
            .build()
        WorkManager.getInstance(context.applicationContext).enqueueUniquePeriodicWork(
            WORK_NAME_PERIODIC,
            ExistingPeriodicWorkPolicy.UPDATE,
            request,
        )
    }

    fun enqueueImmediateSync(context: Context) {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val request = OneTimeWorkRequestBuilder<HealthSyncWorker>()
            .setConstraints(constraints)
            .build()
        WorkManager.getInstance(context.applicationContext).enqueue(request)
    }

    fun cancelPeriodicSync(context: Context) {
        WorkManager.getInstance(context.applicationContext).cancelUniqueWork(WORK_NAME_PERIODIC)
    }

    private fun recordResult(
        context: Context,
        ok: Boolean,
        message: String,
        metricsCount: Int = 0,
        workoutsCount: Int = 0,
    ) {
        prefs(context).edit()
            .putString(KEY_LAST_SYNC_AT, KST_FMT.format(Instant.now()))
            .putBoolean(KEY_LAST_SYNC_OK, ok)
            .putString(KEY_LAST_SYNC_MSG, message)
            .putInt(KEY_LAST_METRICS_COUNT, metricsCount)
            .putInt(KEY_LAST_WORKOUTS_COUNT, workoutsCount)
            .apply()
    }

    private fun toJsonValue(value: Any?): Any? {
        return when (value) {
            null -> JSONObject.NULL
            is Map<*, *> -> {
                val obj = JSONObject()
                for ((k, v) in value.entries) {
                    if (k != null) obj.put(k.toString(), toJsonValue(v))
                }
                obj
            }
            is Iterable<*> -> {
                val arr = JSONArray()
                for (item in value) arr.put(toJsonValue(item))
                arr
            }
            else -> value
        }
    }

    suspend fun runSyncNow(context: Context, days: Int = 14): Map<String, Any?> {
        val p = prefs(context)
        val endpoint = p.getString(KEY_ENDPOINT, DEFAULT_ENDPOINT)?.trim().takeIf { !it.isNullOrEmpty() }
            ?: DEFAULT_ENDPOINT
        val token = p.getString(KEY_SESSION_TOKEN, "")?.trim().orEmpty()
        if (token.isEmpty()) {
            val msg = "Choa 로그인 세션 토큰이 없어 서버 동기화를 건너뛰었습니다."
            recordResult(context, false, msg)
            return mapOf("ok" to false, "message" to msg, "syncState" to getSyncStateMap(context))
        }

        val snapshot = try {
            HealthConnectManager.readHealthSnapshot(context, days)
        } catch (e: Exception) {
            val msg = "Health Connect 읽기 실패 (백그라운드 권한 확인 필요): ${e.message ?: e}"
            recordResult(context, false, msg)
            return mapOf("ok" to false, "message" to msg, "syncState" to getSyncStateMap(context))
        }

        if (snapshot["ok"] != true) {
            val msg = snapshot["message"]?.toString() ?: "Health Connect 데이터를 읽을 수 없습니다."
            recordResult(context, false, msg)
            return mapOf("ok" to false, "message" to msg, "syncState" to getSyncStateMap(context))
        }

        val dailyMetrics = ((snapshot["dailyMetrics"] as? List<*>) ?: emptyList<Any>())
            .filterNot { (it as? Map<*, *>)?.get("source") == "samsung_health" }
        val workouts = ((snapshot["workouts"] as? List<*>) ?: emptyList<Any>())
            .filterNot { (it as? Map<*, *>)?.get("source") == "samsung_health" }

        val payload = JSONObject().apply {
            put("source", "health_connect")
            put("dailyMetrics", toJsonValue(dailyMetrics))
            put("workouts", toJsonValue(workouts))
        }

        return try {
            val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 12_000
                readTimeout = 20_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Cookie", "CHOA_SESSION_TOKEN=$token")
            }
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload.toString())
            }
            val statusCode = conn.responseCode
            val responseText = try {
                val stream = if (statusCode in 200..299) conn.inputStream else conn.errorStream
                stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            } catch (_: Exception) {
                ""
            } finally {
                conn.disconnect()
            }

            if (statusCode in 200..299) {
                var savedMetrics = dailyMetrics.size
                var savedWorkouts = workouts.size
                try {
                    val parsed = JSONObject(responseText)
                    if (parsed.has("syncedMetrics")) savedMetrics = parsed.optInt("syncedMetrics", savedMetrics)
                    if (parsed.has("syncedWorkouts")) savedWorkouts = parsed.optInt("syncedWorkouts", savedWorkouts)
                } catch (_: Exception) {}
                val msg = "DB 저장 완료 (일별 ${savedMetrics}건 · 운동 ${savedWorkouts}건)"
                recordResult(context, true, msg, savedMetrics, savedWorkouts)
                mapOf(
                    "ok" to true,
                    "statusCode" to statusCode,
                    "syncedMetrics" to savedMetrics,
                    "syncedWorkouts" to savedWorkouts,
                    "message" to msg,
                    "syncState" to getSyncStateMap(context),
                )
            } else {
                val msg = "서버 동기화 실패 (HTTP $statusCode)"
                recordResult(context, false, "$msg $responseText".take(180))
                mapOf(
                    "ok" to false,
                    "statusCode" to statusCode,
                    "message" to msg,
                    "syncState" to getSyncStateMap(context),
                )
            }
        } catch (e: Exception) {
            val msg = "서버 연결 오류: ${e.message ?: e}"
            recordResult(context, false, msg.take(180))
            mapOf("ok" to false, "message" to msg, "syncState" to getSyncStateMap(context))
        }
    }
}
