package info.choa.app_choa

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodGlucoseRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.AggregateRequest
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
 * Full-spectrum Android Jetpack Health Connect helper for Choa Me.
 * Reads ALL supported Garmin Connect & Samsung Health records:
 * steps, distance, floors, elevation, total/active calories, exercise sessions
 * (with per-session distance/calories/avg HR), speed, VO2 Max, sleep + stages
 * (deep/light/REM/awake), HR (min/avg/max), resting HR, HRV, SpO2, respiratory
 * rate, blood pressure, blood glucose, weight, body fat, height, BMR,
 * hydration, and nutrition.
 */
object HealthConnectManager {
    private val KST_ZONE: ZoneId = ZoneId.of("Asia/Seoul")
    private val DATE_FMT: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

    val DATA_READ_PERMISSIONS: Set<String> = setOf(
        HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(DistanceRecord::class),
        HealthPermission.getReadPermission(FloorsClimbedRecord::class),
        HealthPermission.getReadPermission(ElevationGainedRecord::class),
        HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class),
        HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class),
        HealthPermission.getReadPermission(ExerciseSessionRecord::class),
        HealthPermission.getReadPermission(SpeedRecord::class),
        HealthPermission.getReadPermission(Vo2MaxRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class),
        HealthPermission.getReadPermission(HeartRateRecord::class),
        HealthPermission.getReadPermission(RestingHeartRateRecord::class),
        HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class),
        HealthPermission.getReadPermission(OxygenSaturationRecord::class),
        HealthPermission.getReadPermission(RespiratoryRateRecord::class),
        HealthPermission.getReadPermission(BloodPressureRecord::class),
        HealthPermission.getReadPermission(BloodGlucoseRecord::class),
        HealthPermission.getReadPermission(WeightRecord::class),
        HealthPermission.getReadPermission(BodyFatRecord::class),
        HealthPermission.getReadPermission(HeightRecord::class),
        HealthPermission.getReadPermission(BasalMetabolicRateRecord::class),
        HealthPermission.getReadPermission(HydrationRecord::class),
        HealthPermission.getReadPermission(NutritionRecord::class),
    )

    val READ_PERMISSIONS: Set<String> = DATA_READ_PERMISSIONS

    fun getRequestablePermissions(context: Context): Set<String> {
        val perms = DATA_READ_PERMISSIONS.toMutableSet()
        try {
            val client = HealthConnectClient.getOrCreate(context)
            if (client.features.getFeatureStatus(
                    HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND
                ) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
            ) {
                perms.add(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)
            }
            if (client.features.getFeatureStatus(
                    HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_HISTORY
                ) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
            ) {
                perms.add(HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY)
            }
        } catch (_: Exception) {
            // Keep base data read permissions if feature check unavailable
        }
        return perms
    }

    fun getSdkStatusString(context: Context): String {
        return when (HealthConnectClient.getSdkStatus(context)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "update_required"
            else -> "unavailable"
        }
    }

    suspend fun getStatusMap(context: Context): Map<String, Any?> {
        val sdkStatus = getSdkStatusString(context)
        val syncState = HealthSyncStore.getSyncStateMap(context)
        if (sdkStatus != "available") {
            return mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to false,
                "allGranted" to false,
                "grantedCount" to 0,
                "totalCount" to DATA_READ_PERMISSIONS.size,
                "backgroundReadSupported" to false,
                "backgroundReadGranted" to false,
                "grantedPermissions" to emptyList<String>(),
                "syncState" to syncState,
            )
        }
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val granted = client.permissionController.getGrantedPermissions()
            val matched = granted.intersect(DATA_READ_PERMISSIONS)
            val bgSupported = try {
                client.features.getFeatureStatus(
                    HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND
                ) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
            } catch (_: Exception) {
                false
            }
            val bgGranted = granted.contains(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)
            mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to matched.isNotEmpty(),
                "allGranted" to (matched.size == DATA_READ_PERMISSIONS.size),
                "grantedCount" to matched.size,
                "totalCount" to DATA_READ_PERMISSIONS.size,
                "backgroundReadSupported" to bgSupported,
                "backgroundReadGranted" to bgGranted,
                "grantedPermissions" to matched.sorted(),
                "syncState" to syncState,
            )
        } catch (e: Exception) {
            mapOf(
                "sdkStatus" to sdkStatus,
                "hasPermissions" to false,
                "allGranted" to false,
                "grantedCount" to 0,
                "totalCount" to DATA_READ_PERMISSIONS.size,
                "backgroundReadSupported" to false,
                "backgroundReadGranted" to false,
                "grantedPermissions" to emptyList<String>(),
                "error" to (e.message ?: e.toString()),
                "syncState" to syncState,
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
            pkg.contains("garmin") -> "garmin"
            pkg.contains("shealth") || pkg.contains("samsung") -> "samsung_health"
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

    private fun round1(v: Double): Double = (v * 10.0).roundToInt() / 10.0
    private fun round2(v: Double): Double = (v * 100.0).roundToInt() / 100.0

    private data class DailyBucket(
        val date: String,
        var steps: Int? = null,
        var distanceKm: Double = 0.0,
        var floorsClimbed: Double = 0.0,
        var elevationGainedM: Double = 0.0,
        var activeKcal: Double = 0.0,
        var totalKcal: Double = 0.0,
        var sleepMinutes: Int? = null,
        var sleepDeepMin: Int = 0,
        var sleepLightMin: Int = 0,
        var sleepRemMin: Int = 0,
        var sleepAwakeMin: Int = 0,
        var restingHrSum: Int = 0,
        var restingHrCount: Int = 0,
        var hrSum: Long = 0,
        var hrCount: Int = 0,
        var minHr: Int? = null,
        var maxHr: Int? = null,
        var hrvSum: Double = 0.0,
        var hrvCount: Int = 0,
        var spo2Sum: Double = 0.0,
        var spo2Count: Int = 0,
        var respSum: Double = 0.0,
        var respCount: Int = 0,
        var vo2Max: Double? = null,
        var bpSys: Int? = null,
        var bpDia: Int? = null,
        var bloodGlucoseMgDl: Double? = null,
        var weightKg: Double? = null,
        var bodyFatPct: Double? = null,
        var heightCm: Double? = null,
        var bmrKcal: Int? = null,
        var hydrationL: Double = 0.0,
        var nutritionKcal: Double = 0.0,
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
        val matched = granted.intersect(DATA_READ_PERMISSIONS)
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
        fun recordOrigin(bucket: DailyBucket, pkg: String?) {
            val src = mapSource(pkg)
            bucket.sources.add(src)
            detectedSources.add(src)
        }

        // 1. Steps (deduplicated daily aggregate)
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
                            recordOrigin(bucket, origin.packageName)
                        }
                    }
                }
            } catch (_: Exception) {
                try {
                    val resp = client.readRecords(
                        ReadRecordsRequest(StepsRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                    )
                    for (r in resp.records) {
                        val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.steps = (bucket.steps ?: 0) + r.count.toInt()
                        recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                    }
                } catch (_: Exception) {}
            }
        }

        // 2. Distance (deduplicated daily aggregate)
        if (granted.contains(HealthPermission.getReadPermission(DistanceRecord::class))) {
            try {
                val distBuckets = client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        metrics = setOf(DistanceRecord.DISTANCE_TOTAL),
                        timeRangeFilter = TimeRangeFilter.between(startLocal, endLocal),
                        timeRangeSlicer = Period.ofDays(1),
                    )
                )
                for (b in distBuckets) {
                    val km = b.result[DistanceRecord.DISTANCE_TOTAL]?.inKilometers
                    if (km != null && km > 0.0) {
                        val d = b.startTime.toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.distanceKm = km
                        for (origin in b.result.dataOrigins) recordOrigin(bucket, origin.packageName)
                    }
                }
            } catch (_: Exception) {}
        }

        // 3. Floors Climbed & Elevation Gained (Garmin Watch!)
        if (granted.contains(HealthPermission.getReadPermission(FloorsClimbedRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(FloorsClimbedRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.floorsClimbed += r.floors
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(ElevationGainedRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(ElevationGainedRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.elevationGainedM += r.elevation.inMeters
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }

        // 4. Active & Total Calories (deduplicated daily aggregate)
        if (granted.contains(HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class))) {
            try {
                val calBuckets = client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        metrics = setOf(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL),
                        timeRangeFilter = TimeRangeFilter.between(startLocal, endLocal),
                        timeRangeSlicer = Period.ofDays(1),
                    )
                )
                for (b in calBuckets) {
                    val kcal = b.result[ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL]?.inKilocalories
                    if (kcal != null && kcal > 0.0) {
                        val d = b.startTime.toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.activeKcal = kcal
                        for (origin in b.result.dataOrigins) recordOrigin(bucket, origin.packageName)
                    }
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class))) {
            try {
                val calBuckets = client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        metrics = setOf(TotalCaloriesBurnedRecord.ENERGY_TOTAL),
                        timeRangeFilter = TimeRangeFilter.between(startLocal, endLocal),
                        timeRangeSlicer = Period.ofDays(1),
                    )
                )
                for (b in calBuckets) {
                    val kcal = b.result[TotalCaloriesBurnedRecord.ENERGY_TOTAL]?.inKilocalories
                    if (kcal != null && kcal > 0.0) {
                        val d = b.startTime.toLocalDate().format(DATE_FMT)
                        val bucket = bucketOf(d)
                        bucket.totalKcal = kcal
                        for (origin in b.result.dataOrigins) recordOrigin(bucket, origin.packageName)
                    }
                }
            } catch (_: Exception) {}
        }

        // 5. Sleep Sessions + Stages (Deep / Light / REM / Awake)
        if (granted.contains(HealthPermission.getReadPermission(SleepSessionRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(
                        SleepSessionRecord::class,
                        TimeRangeFilter.between(startInstant.minusSeconds(12 * 3600), endInstant),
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
                    for (stage in r.stages) {
                        val sMin = Duration.between(stage.startTime, stage.endTime).toMinutes().toInt().coerceAtLeast(0)
                        when (stage.stage) {
                            SleepSessionRecord.STAGE_TYPE_DEEP -> bucket.sleepDeepMin += sMin
                            SleepSessionRecord.STAGE_TYPE_LIGHT -> bucket.sleepLightMin += sMin
                            SleepSessionRecord.STAGE_TYPE_REM -> bucket.sleepRemMin += sMin
                            SleepSessionRecord.STAGE_TYPE_AWAKE,
                            SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED -> bucket.sleepAwakeMin += sMin
                        }
                    }
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }

        // 6. Heart Rate (avg/min/max), Resting HR, HRV, SpO2, Respiratory Rate, VO2 Max
        if (granted.contains(HealthPermission.getReadPermission(RestingHeartRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(RestingHeartRateRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.restingHrSum += r.beatsPerMinute.toInt()
                    bucket.restingHrCount += 1
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(HeartRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(HeartRateRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    if (r.samples.isEmpty()) continue
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    for (s in r.samples) {
                        val bpm = s.beatsPerMinute.toInt()
                        bucket.hrSum += bpm
                        bucket.hrCount += 1
                        if (bucket.minHr == null || bpm < bucket.minHr!!) bucket.minHr = bpm
                        if (bucket.maxHr == null || bpm > bucket.maxHr!!) bucket.maxHr = bpm
                    }
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(HeartRateVariabilityRmssdRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.hrvSum += r.heartRateVariabilityMillis
                    bucket.hrvCount += 1
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(OxygenSaturationRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(OxygenSaturationRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.spo2Sum += r.percentage.value
                    bucket.spo2Count += 1
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(RespiratoryRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(RespiratoryRateRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.respSum += r.rate
                    bucket.respCount += 1
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(Vo2MaxRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(Vo2MaxRecord::class, TimeRangeFilter.between(startInstant.minusSeconds(30L * 86400L), endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.vo2Max = round1(r.vo2MillilitersPerMinuteKilogram)
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }

        // 7. Blood Pressure & Blood Glucose
        if (granted.contains(HealthPermission.getReadPermission(BloodPressureRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(BloodPressureRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.bpSys = r.systolic.inMillimetersOfMercury.roundToInt()
                    bucket.bpDia = r.diastolic.inMillimetersOfMercury.roundToInt()
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(BloodGlucoseRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(BloodGlucoseRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.bloodGlucoseMgDl = round1(r.level.inMilligramsPerDeciliter)
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }

        // 8. Body measurements (Weight, Body Fat, Height, BMR) + Hydration + Nutrition
        val bodyLookback = startInstant.minusSeconds(45L * 86400L)
        if (granted.contains(HealthPermission.getReadPermission(WeightRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(WeightRecord::class, TimeRangeFilter.between(bodyLookback, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.weightKg = round2(r.weight.inKilograms)
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(BodyFatRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(BodyFatRecord::class, TimeRangeFilter.between(bodyLookback, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.bodyFatPct = round1(r.percentage.value)
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(HeightRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(HeightRecord::class, TimeRangeFilter.between(bodyLookback, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.heightCm = round1(r.height.inMeters * 100.0)
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(BasalMetabolicRateRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(BasalMetabolicRateRecord::class, TimeRangeFilter.between(bodyLookback, endInstant))
                )
                for (r in resp.records.sortedBy { it.time }) {
                    val d = r.time.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.bmrKcal = r.basalMetabolicRate.inKilocaloriesPerDay.roundToInt()
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(HydrationRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(HydrationRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.hydrationL += r.volume.inLiters
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }
        if (granted.contains(HealthPermission.getReadPermission(NutritionRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(NutritionRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records) {
                    val kcal = r.energy?.inKilocalories ?: continue
                    val d = r.startTime.atZone(KST_ZONE).toLocalDate().format(DATE_FMT)
                    val bucket = bucketOf(d)
                    bucket.nutritionKcal += kcal
                    recordOrigin(bucket, r.metadata.dataOrigin.packageName)
                }
            } catch (_: Exception) {}
        }

        // 9. Workouts (ExerciseSessionRecord) enriched with per-session distance, calories, avg HR
        val workoutsList = mutableListOf<Map<String, Any?>>()
        if (granted.contains(HealthPermission.getReadPermission(ExerciseSessionRecord::class))) {
            try {
                val resp = client.readRecords(
                    ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(startInstant, endInstant))
                )
                for (r in resp.records.sortedByDescending { it.startTime }.take(25)) {
                    val (typeCode, defaultKoTitle) = mapExerciseType(r.exerciseType)
                    val src = mapSource(r.metadata.dataOrigin.packageName)
                    detectedSources.add(src)
                    val durationMins = Duration.between(r.startTime, r.endTime).toMinutes().toInt().coerceAtLeast(1)
                    val title = r.title?.trim().takeIf { !it.isNullOrEmpty() } ?: defaultKoTitle

                    var distanceKm: Double? = null
                    var caloriesKcal: Int? = null
                    var avgHr: Int? = null
                    try {
                        val metrics = mutableSetOf<androidx.health.connect.client.aggregate.AggregateMetric<*>>()
                        if (granted.contains(HealthPermission.getReadPermission(DistanceRecord::class))) {
                            metrics.add(DistanceRecord.DISTANCE_TOTAL)
                        }
                        if (granted.contains(HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class))) {
                            metrics.add(TotalCaloriesBurnedRecord.ENERGY_TOTAL)
                        }
                        if (granted.contains(HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class))) {
                            metrics.add(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL)
                        }
                        if (granted.contains(HealthPermission.getReadPermission(HeartRateRecord::class))) {
                            metrics.add(HeartRateRecord.BPM_AVG)
                        }
                        if (metrics.isNotEmpty()) {
                            val agg = client.aggregate(
                                AggregateRequest(
                                    metrics = metrics,
                                    timeRangeFilter = TimeRangeFilter.between(r.startTime, r.endTime),
                                )
                            )
                            val dKm = agg[DistanceRecord.DISTANCE_TOTAL]?.inKilometers
                            if (dKm != null && dKm > 0.0) distanceKm = round2(dKm)
                            val cal = agg[ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL]?.inKilocalories
                                ?: agg[TotalCaloriesBurnedRecord.ENERGY_TOTAL]?.inKilocalories
                            if (cal != null && cal > 0.0) caloriesKcal = cal.roundToInt()
                            val hr = agg[HeartRateRecord.BPM_AVG]
                            if (hr != null && hr > 0L) avgHr = hr.toInt()
                        }
                    } catch (_: Exception) {}

                    workoutsList.add(
                        mapOf(
                            "externalId" to (r.metadata.id.ifEmpty { "hc-${r.startTime.toEpochMilli()}" }),
                            "source" to src,
                            "workoutType" to typeCode,
                            "title" to title,
                            "startedAt" to r.startTime.toString(),
                            "durationMinutes" to durationMins,
                            "distanceKm" to distanceKm,
                            "caloriesKcal" to caloriesKcal,
                            "avgHr" to avgHr,
                            "notes" to r.notes,
                        )
                    )
                }
            } catch (_: Exception) {}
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
            val totalKcalInt = if (b.totalKcal > 0.0) b.totalKcal.roundToInt() else null
            val restingHr = if (b.restingHrCount > 0) b.restingHrSum / b.restingHrCount else null
            val avgHr = if (b.hrCount > 0) (b.hrSum / b.hrCount).toInt() else null
            val hrvMs = if (b.hrvCount > 0) round1(b.hrvSum / b.hrvCount) else null
            val spo2Pct = if (b.spo2Count > 0) round1(b.spo2Sum / b.spo2Count) else null
            val respRate = if (b.respCount > 0) round1(b.respSum / b.respCount) else null

            val rawMeta = linkedMapOf<String, Any?>(
                "sources" to b.sources.sorted(),
            )
            if (b.distanceKm > 0.0) rawMeta["distanceKm"] = round2(b.distanceKm)
            if (b.floorsClimbed > 0.0) rawMeta["floorsClimbed"] = round1(b.floorsClimbed)
            if (b.elevationGainedM > 0.0) rawMeta["elevationGainedM"] = b.elevationGainedM.roundToInt()
            if (totalKcalInt != null) rawMeta["totalKcal"] = totalKcalInt
            if (b.minHr != null) rawMeta["minHr"] = b.minHr
            if (b.maxHr != null) rawMeta["maxHr"] = b.maxHr
            if (b.sleepDeepMin > 0) rawMeta["sleepDeepMin"] = b.sleepDeepMin
            if (b.sleepLightMin > 0) rawMeta["sleepLightMin"] = b.sleepLightMin
            if (b.sleepRemMin > 0) rawMeta["sleepRemMin"] = b.sleepRemMin
            if (b.sleepAwakeMin > 0) rawMeta["sleepAwakeMin"] = b.sleepAwakeMin
            if (hrvMs != null) rawMeta["hrvMs"] = hrvMs
            if (spo2Pct != null) rawMeta["spo2Pct"] = spo2Pct
            if (respRate != null) rawMeta["respiratoryRate"] = respRate
            if (b.vo2Max != null) rawMeta["vo2Max"] = b.vo2Max
            if (b.bpSys != null && b.bpDia != null) {
                rawMeta["bpSys"] = b.bpSys
                rawMeta["bpDia"] = b.bpDia
            }
            if (b.bloodGlucoseMgDl != null) rawMeta["bloodGlucoseMgDl"] = b.bloodGlucoseMgDl
            if (b.heightCm != null) rawMeta["heightCm"] = b.heightCm
            if (b.bmrKcal != null) rawMeta["bmrKcal"] = b.bmrKcal
            if (b.hydrationL > 0.0) rawMeta["hydrationL"] = round2(b.hydrationL)
            if (b.nutritionKcal > 0.0) rawMeta["nutritionKcal"] = b.nutritionKcal.roundToInt()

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
                "rawMeta" to rawMeta,
                "raw_meta" to rawMeta,
            )
        }

        val todayStr = todayKst.format(DATE_FMT)
        val todayMetric = dailyMetrics.firstOrNull { it["metricDate"] == todayStr }
        val recent7 = dailyMetrics.take(7)
        val steps7 = recent7.mapNotNull { it["steps"] as? Int }
        val sleep7 = recent7.mapNotNull { it["sleepMinutes"] as? Int }
        val latestWeight = dailyMetrics.firstOrNull { it["weightKg"] != null }?.get("weightKg")
        val latestBodyFat = dailyMetrics.firstOrNull { it["bodyFatPct"] != null }?.get("bodyFatPct")
        val latestRestingHr = dailyMetrics.firstOrNull { it["restingHr"] != null }?.get("restingHr")
            ?: dailyMetrics.firstOrNull { it["avgHr"] != null }?.get("avgHr")

        return mapOf(
            "ok" to true,
            "sdkStatus" to sdkStatus,
            "hasPermissions" to true,
            "grantedCount" to matched.size,
            "totalCount" to DATA_READ_PERMISSIONS.size,
            "backgroundReadGranted" to granted.contains(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND),
            "today" to todayStr,
            "readAt" to LocalDateTime.now(KST_ZONE).toString(),
            "detectedSources" to detectedSources.sorted(),
            "todayMetric" to todayMetric,
            "stats" to mapOf(
                "avgSteps7d" to if (steps7.isNotEmpty()) steps7.average().roundToInt() else null,
                "avgSleepMinutes7d" to if (sleep7.isNotEmpty()) sleep7.average().roundToInt() else null,
                "latestRestingHr" to latestRestingHr,
                "latestWeightKg" to latestWeight,
                "latestBodyFatPct" to latestBodyFat,
                "totalWorkouts30d" to workoutsList.size,
            ),
            "dailyMetrics" to dailyMetrics,
            "workouts" to workoutsList,
            "syncState" to HealthSyncStore.getSyncStateMap(context),
        )
    }
}
