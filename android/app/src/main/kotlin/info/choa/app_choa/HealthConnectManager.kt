package info.choa.app_choa

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt

/**
 * Native Android Jetpack Health Connect helper for Choa Me.
 * Reads steps, distance, calories, sleep, heart rate, weight, body fat, and
 * exercise sessions synced from Samsung Health & Garmin Connect.
 */
object HealthConnectManager {
    private val KST_ZONE: ZoneId = ZoneId.of("Asia/Seoul")
    private val DATE_FMT: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

    val READ_PERMISSIONS: Set<String> = setOf(
        HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(DistanceRecord::class),
        HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class),
        HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class),
        HealthPermission.getReadPermission(HeartRateRecord::class),
        HealthPermission.getReadPermission(RestingHeartRateRecord::class),
        HealthPermission.getReadPermission(WeightRecord::class),
        HealthPermission.getReadPermission(BodyFatRecord::class),
        HealthPermission.getReadPermission(ExerciseSessionRecord::class),
    )

    fun getSdkStatusString(context: Context): String {
        return when (HealthConnectClient.getSdkStatus(context)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "update_required"
            else -> "unavailable"
        }
    }

    suspend fun getStatusMap(context: Context): Map<String, Any?> {
        val sdkStatus = getSdkStatusString(context)
        if (sdkStatus != "available") {
            return mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to false,
                "grantedCount" to 0,
                "totalCount" to READ_PERMISSIONS.size,
                "grantedPermissions" to emptyList<String>(),
            )
        }
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val granted = client.permissionController.getGrantedPermissions()
            val matched = granted.intersect(READ_PERMISSIONS)
            mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to matched.isNotEmpty(),
                "allGranted" to (matched.size == READ_PERMISSIONS.size),
                "grantedCount" to matched.size,
                "totalCount" to READ_PERMISSIONS.size,
                "grantedPermissions" to matched.sorted(),
            )
        } catch (e: Exception) {
            mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to false,
                "grantedCount" to 0,
                "totalCount" to READ_PERMISSIONS.size,
                "grantedPermissions" to emptyList<String>(),
                "error" to (e.message ?: e.toString()),
            )
        }
    }

    fun openSettings(context: Context): Boolean {
        val candidates = listOf(
            Intent("androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"),
            Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS),
            Intent(Settings.ACTION_SECURITY_SETTINGS),
        )
        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                return true
            } catch (_: Exception) {
                // try next candidate
            }
        }
        return false
    }

    private fun mapSource(packageName: String?): String {
        val pkg = packageName?.lowercase().orEmpty()
        return when {
            pkg.contains("shealth") || pkg.contains("samsung") -> "samsung_health"
            pkg.contains("garmin") -> "garmin"
            else -> "health_connect"
        }
    }

    private fun mapExerciseType(type: Int): Pair<String, String> {
        return when (type) {
            ExerciseSessionRecord.EXERCISE_TYPE_RUNNING,
            ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL -> "running" to "러닝"
            ExerciseSessionRecord.EXERCISE_TYPE_WALKING -> "walking" to "걷기"
            ExerciseSessionRecord.EXERCISE_TYPE_HIKING -> "hiking" to "등산"
            ExerciseSessionRecord.EXERCISE_TYPE_BIKING,
            ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY -> "cycling" to "사이클"
            ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER,
            ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL -> "swimming" to "수영"
            ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING,
            ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING -> "strength" to "근력 운동"
            ExerciseSessionRecord.EXERCISE_TYPE_YOGA -> "yoga" to "요가"
            ExerciseSessionRecord.EXERCISE_TYPE_PILATES -> "pilates" to "필라테스"
            ExerciseSessionRecord.EXERCISE_TYPE_GOLF -> "golf" to "골프"
            ExerciseSessionRecord.EXERCISE_TYPE_BADMINTON -> "badminton" to "배드민턴"
            ExerciseSessionRecord.EXERCISE_TYPE_TENNIS -> "tennis" to "테니스"
            else -> "general" to "운동"
        }
    }

    private data class DailyBucket(
        val date: String,
        var steps: Int? = null,
        var sleepMinutes: Int? = null,
        var restingHrSum: Int = 0,
        var restingHrCount: Int = 0,
        var avgHrSum: Long = 0,
        var avgHrCount: Int = 0,
        var activeKcal: Double = 0.0,
        var totalKcal: Double = 0.0,
        var distanceKm: Double = 0.0,
        var weightKg: Double? = null,
        var bodyFatPct: Double? = null,
        val sources: MutableSet<String> = mutableSetOf(),
    )

    suspend fun readHealthSnapshot(context: Context, days: Int = 14): Map<String, Any?> {
        val sdkStatus = getSdkStatusString(context)
        if (sdkStatus != "available") {
            return mapOf(
                "ok" to false,
                "sdkStatus" to sdkStatus,
                "message" to "이 기기에서 Health Connect를 사용할 수 없습니다 ($sdkStatus).",
            )
        }

        val client = HealthConnectClient.getOrCreate(context)
        val granted = client.permissionController.getGrantedPermissions()
        val matched = granted.intersect(READ_PERMISSIONS)
        if (matched.isEmpty()) {
            return mapOf(
                "ok" to false,
                "sdkStatus" to sdkStatus,
                "hasPermissions" to false,
                "message" to "Health Connect 읽기 권한이 필요합니다.",
            )
        }

        val safeDays = days.coerceIn(1, 30)
        val todayKst = LocalDate.now(KST_ZONE)
        val startDate = todayKst.minusDays((safeDays - 1).toLong())
        val startLocal = startDate.atStartOfDay()
        val endLocal = todayKst.plusDays(1).atStartOfDay()
        val startInstant = startLocal.atZone(KST_ZONE).toInstant()
        val endInstant = Instant.now()

        val buckets = LinkedHashMap<String, DailyBucket>()
        fun bucketOf(dateStr: String): DailyBucket =
            buckets.getOrPut(dateStr) { DailyBucket(date = dateStr) }

        val detectedSources = mutableSetOf<String>()

        // 1. Aggregated Steps per day (automatically deduplicated across Samsung Health / Garmin)
        if (granted.contains(HealthPermission.getReadPermission(StepsRecord::class))) {
            try {
                val stepBuckets = client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        metrics = setOf(StepsRecord.COUNT_TOTAL),
                        timeRangeFilter = TimeRangeFilter.between(startLocal, endLocal),
                        timeRangeSlicer = Period.ofDays(1),
                    )
                )
                for (b in stepBuckets) {
                    val count = b.result[StepsRecord.COUNT_TOTAL]?.toInt()
                    if (count != null && count > 0) {
                        val d = b.startTime.toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.steps = count
                        for (origin in b.result.dataOrigins) {
                            val src = mapSource(origin.packageName)
                            bucket.sources.add(src)
                            detectedSources.add(src)
                        }
                    }
                }
            } catch (_: Exception) {
                // Fallback: raw steps records if period aggregation fails on device
                try {
                    val resp = client.readRecords(
                        ReadRecordsRequest(
                            StepsRecord::class,
                            timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                        )
                    )
                    for (r in resp.records) {
                        val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.steps = (bucket.steps ?: 0) + r.count.toInt()
                        val src = mapSource(r.metadata.dataOrigin.packageName)
                        bucket.sources.add(src)
                        detectedSources.add(src)
                    }
                } catch (_: Exception) {
                    // ignore
                }
            }
        }

        // 2. Distance
        if (granted.contains(HealthPermission.getReadPermission(DistanceRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        DistanceRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.distanceKm += r.distance.inKilometers
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // 3. Active & Total Calories
        if (granted.contains(HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        ActiveCaloriesBurnedRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.activeKcal += r.energy.inKilocalories
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }
        if (granted.contains(HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        TotalCaloriesBurnedRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.totalKcal += r.energy.inKilocalories
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // 4. Sleep Sessions (grouped by wake-up KST date)
        if (granted.contains(HealthPermission.getReadPermission(SleepSessionRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        SleepSessionRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant.minusSeconds(12 * 3600), endInstant),
                    )
                )
                for (r in resp.records) {
                    val wakeDate = r.endTime.atZone(KST_ZONE).toLocalDate()
                    if (wakeDate.isBefore(startDate)) continue
                    val d = wakeDate.format(DATE_FMT)
                    val mins = Duration.between(r.startTime, r.endTime).toMinutes().toInt()
                    if (mins <= 0) continue
                    val bucket = bucketOf(d)
                    bucket.sleepMinutes = (bucket.sleepMinutes ?: 0) + mins
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // 5. Heart Rate & Resting Heart Rate
        if (granted.contains(HealthPermission.getReadPermission(RestingHeartRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        RestingHeartRateRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.restingHrSum += r.beatsPerMinute.toInt()
                    bucket.restingHrCount += 1
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }
        if (granted.contains(HealthPermission.getReadPermission(HeartRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        HeartRateRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records) {
                    if (r.samples.isEmpty()) continue
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    for (s in r.samples) {
                        bucket.avgHrSum += s.beatsPerMinute
                        bucket.avgHrCount += 1
                    }
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // 6. Weight & Body Fat (look back 60 days for latest values too)
        if (granted.contains(HealthPermission.getReadPermission(WeightRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        WeightRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(
                            startInstant.minusSeconds(45L * 86400L),
                            endInstant,
                        ),
                    )
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.weightKg = (r.weight.inKilograms * 100.0).roundToInt() / 100.0
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }
        if (granted.contains(HealthPermission.getReadPermission(BodyFatRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        BodyFatRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(
                            startInstant.minusSeconds(45L * 86400L),
                            endInstant,
                        ),
                    )
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.bodyFatPct = (r.percentage.value * 10.0).roundToInt() / 10.0
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    bucket.sources.add(src)
                    detectedSources.add(src)
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // 7. Workouts (ExerciseSessionRecord)
        val workoutsList = mutableListOf<Map<String, Any?>>()
        if (granted.contains(HealthPermission.getReadPermission(ExerciseSessionRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        ExerciseSessionRecord::class,
                        timeRangeFilter = TimeRangeFilter.between(startInstant, endInstant),
                    )
                )
                for (r in resp.records.sortedByDescending { it.startTime }.take(25)) {
                    val (typeCode, defaultKoTitle) = mapExerciseType(r.exerciseType)
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    detectedSources.add(src)
                    val durationMins = Duration.between(r.startTime, r.endTime).toMinutes().toInt().coerceAtLeast(1)
                    val title = r.title?.trim().takeIf { !it.isNullOrEmpty() } ?: defaultKoTitle
                    workoutsList.add(
                        mapOf(
                            "externalId" to (r.metadata.id.ifEmpty { "hc-${r.startTime.toEpochMilli()}" }),
                            "source" to src,
                            "workoutType" to typeCode,
                            "title" to title,
                            "startedAt" to r.startTime.toString(),
                            "durationMinutes" to durationMins,
                            "notes" to r.notes,
                        )
                    )
                }
            } catch (_: Exception) {
                // ignore
            }
        }

        // Convert daily buckets sorted newest-first
        val sortedDates = buckets.keys.sortedDescending()
        val dailyMetrics = sortedDates.map { dateStr ->
            val b = buckets.getValue(dateStr)
            val primarySource = when {
                b.sources.contains("garmin") && !b.sources.contains("samsung_health") -> "garmin"
                b.sources.contains("samsung_health") && !b.sources.contains("garmin") -> "samsung_health"
                else -> "health_connect"
            }
            val effectiveKcal = when {
                b.activeKcal > 0.0 -> b.activeKcal.roundToInt()
                b.totalKcal > 0.0 -> b.totalKcal.roundToInt()
                else -> null
            }
            val restingHr = if (b.restingHrCount > 0) b.restingHrSum / b.restingHrCount else null
            val avgHr = if (b.avgHrCount > 0) (b.avgHrSum / b.avgHrCount).toInt() else null
            val distanceKmRounded = if (b.distanceKm > 0.0) ((b.distanceKm * 100.0).roundToInt() / 100.0) else null
            mapOf(
                "metricDate" to b.date,
                "metric_date" to b.date,
                "source" to primarySource,
                "steps" to b.steps,
                "sleepMinutes" to b.sleepMinutes,
                "sleep_minutes" to b.sleepMinutes,
                "restingHr" to restingHr,
                "resting_hr" to restingHr,
                "avgHr" to avgHr,
                "avg_hr" to avgHr,
                "activeKcal" to effectiveKcal,
                "active_kcal" to effectiveKcal,
                "weightKg" to b.weightKg,
                "weight_kg" to b.weightKg,
                "bodyFatPct" to b.bodyFatPct,
                "body_fat_pct" to b.bodyFatPct,
                "rawMeta" to mapOf(
                    "sources" to b.sources.sorted(),
                    "distanceKm" to distanceKmRounded,
                ),
            )
        }

        val todayStr = todayKst.format(DATE_FMT)
        val todayMetric = dailyMetrics.firstOrNull { it["metricDate"] == todayStr }
        val recent7 = dailyMetrics.take(7)
        val steps7 = recent7.mapNotNull { it["steps"] as? Int }
        val sleep7 = recent7.mapNotNull { it["sleepMinutes"] as? Int }
        val latestWeight = dailyMetrics.firstOrNull { it["weightKg"] != null }?.get("weightKg")
        val latestRestingHr = dailyMetrics.firstOrNull { it["restingHr"] != null }?.get("restingHr")
            ?: dailyMetrics.firstOrNull { it["avgHr"] != null }?.get("avgHr")

        return mapOf(
            "ok" to true,
            "sdkStatus" to sdkStatus,
            "hasPermissions" to true,
            "grantedCount" to matched.size,
            "totalCount" to READ_PERMISSIONS.size,
            "today" to todayStr,
            "readAt" to LocalDateTime.now(KST_ZONE).toString(),
            "detectedSources" to detectedSources.sorted(),
            "todayMetric" to todayMetric,
            "stats" to mapOf(
                "avgSteps7d" to if (steps7.isNotEmpty()) steps7.average().roundToInt() else null,
                "avgSleepMinutes7d" to if (sleep7.isNotEmpty()) sleep7.average().roundToInt() else null,
                "latestRestingHr" to latestRestingHr,
                "latestWeightKg" to latestWeight,
                "totalWorkouts30d" to workoutsList.size,
            ),
            "dailyMetrics" to dailyMetrics,
            "workouts" to workoutsList,
        )
    }
}
