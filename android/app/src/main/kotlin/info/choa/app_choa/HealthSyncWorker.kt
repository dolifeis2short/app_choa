package info.choa.app_choa

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters

/**
 * Periodic WorkManager worker (every 15 minutes) that reads all Health Connect
 * records (Garmin Connect / Samsung Health) in the background and uploads them
 * to me.choa.info (`POST /api/me/health/sync`).
 */
class HealthSyncWorker(
    appContext: Context,
    params: WorkerParameters,
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val state = HealthSyncStore.getSyncStateMap(applicationContext)
        if (state["enabled"] != true) {
            return Result.success()
        }
        val res = HealthSyncStore.runSyncNow(applicationContext, days = 7)
        val ok = res["ok"] == true
        val statusCode = res["statusCode"] as? Int
        return when {
            ok -> Result.success()
            // Do not endlessly retry auth/permission errors; wait for next periodic cycle.
            statusCode == 401 || statusCode == 403 -> Result.success()
            else -> Result.retry()
        }
    }
}
