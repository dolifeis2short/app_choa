import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';
import '../services/health_connect_bridge.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

/// Native Choa Me screen (me.choa.info + Android Health Connect).
/// Reads ALL Garmin Connect & Samsung Health records from Android Health
/// Connect (23 data types: steps, distance, floors, elevation, calories,
/// sleep stages, HR min/avg/max, resting HR, HRV, SpO2, respiratory rate,
/// VO2 Max, BP, glucose, weight, body fat, height, BMR, hydration, nutrition,
/// and workouts), displays them immediately on-device, and auto-syncs to
/// `me.choa.info` DB (10-min foreground timer + 15-min background WorkManager).
class MeHomeTab extends StatefulWidget {
  const MeHomeTab({
    super.key,
    required this.api,
    required this.isActive,
    this.healthBridge = const HealthConnectBridge(),
  });

  final ChoaApiClient api;
  final bool isActive;
  final HealthConnectBridge healthBridge;

  @override
  State<MeHomeTab> createState() => _MeHomeTabState();
}

class _MeHomeTabState extends State<MeHomeTab> {
  static const Color _accent = ChoaColors.primary;
  static const int _stepGoal = 10000;
  static const Duration _foregroundSyncInterval = Duration(minutes: 10);

  bool _loadedOnce = false;
  bool _loading = false;
  bool _requestingPermission = false;
  bool _syncingToServer = false;
  bool _syncingGarmin = false;
  bool _autoSyncEnabled = true;
  String? _notice;
  bool? _lastDbSyncOk;
  String? _lastDbSyncMessage;

  Timer? _foregroundTimer;
  HealthConnectStatus? _hcStatus;
  HealthConnectSnapshot? _hcSnapshot;
  HealthAutoSyncState _syncState = const HealthAutoSyncState(enabled: true);

  Map<String, dynamic>? _serverStatus;
  Map<String, dynamic>? _serverSummary;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _refreshAll();
    }
  }

  @override
  void dispose() {
    _foregroundTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MeHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      if (!_loadedOnce) {
        _refreshAll();
      }
      _syncForegroundTimer();
    } else if (!widget.isActive && oldWidget.isActive) {
      _foregroundTimer?.cancel();
      _foregroundTimer = null;
    }
  }

  void _syncForegroundTimer() {
    _foregroundTimer?.cancel();
    _foregroundTimer = null;
    if (!widget.isActive || !_autoSyncEnabled) return;
    _foregroundTimer = Timer.periodic(_foregroundSyncInterval, (_) {
      if (!mounted || !widget.isActive) return;
      _autoReadAndPush();
    });
  }

  Future<void> _pushTokenToNativeSync({bool? enabled}) async {
    try {
      await widget.api.init();
      final state = await widget.healthBridge.configureAutoSync(
        enabled: enabled,
        endpointUrl: '${widget.api.meBaseUrl}/api/me/health/sync',
        sessionToken: widget.api.sessionToken,
      );
      if (!mounted) return;
      setState(() {
        _syncState = state;
        _autoSyncEnabled = state.enabled;
      });
      _syncForegroundTimer();
    } catch (_) {
      // ignore in non-Android test environments
    }
  }

  Future<void> _autoReadAndPush() async {
    await _refreshHealthConnect();
    if (_hcSnapshot != null && _hcSnapshot!.ok) {
      await _syncSnapshotToServer(silent: true);
    }
  }

  Future<void> _refreshAll({bool forceToday = false}) async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _notice = null;
    });

    await Future.wait([
      _refreshHealthConnect(),
      _refreshServerData(forceToday: forceToday),
    ]);

    if (!mounted) return;
    setState(() => _loading = false);

    // Whenever Health Connect data is received on-device, automatically save it to
    // me.choa.info PostgreSQL DB so web reflects the latest Garmin data right away.
    if (_hcStatus?.hasPermissions == true) {
      await _pushTokenToNativeSync();
      if (_hcSnapshot != null && _hcSnapshot!.ok) {
        await _syncSnapshotToServer(silent: true);
      }
    }
  }

  Future<void> _refreshHealthConnect() async {
    try {
      final status = await widget.healthBridge.getStatus();
      HealthConnectSnapshot? snap;
      if (status.isAvailable && status.hasPermissions) {
        snap = await widget.healthBridge.readSnapshot(days: 14);
      }
      if (!mounted) return;
      setState(() {
        _hcStatus = status;
        _syncState = status.syncState;
        _autoSyncEnabled = status.syncState.enabled;
        if (snap != null && snap.ok) {
          _hcSnapshot = snap;
        }
      });
      _syncForegroundTimer();
    } catch (_) {
      // Keep UI resilient on non-Android/test environments.
    }
  }

  Future<void> _refreshServerData({bool forceToday = false}) async {
    try {
      final results = await Future.wait([
        widget.api.getMeServiceStatus(),
        widget.api.getMeHealthSummary(days: 14, forceToday: forceToday),
      ]);
      if (!mounted) return;
      setState(() {
        _serverStatus = results[0];
        _serverSummary = results[1];
      });
    } catch (_) {
      // Server may not be deployed yet — local Health Connect data still displays!
    }
  }

  Future<void> _syncGarminFromApi() async {
    if (_syncingGarmin) return;
    setState(() {
      _syncingGarmin = true;
      _notice = null;
    });
    try {
      final res = await widget.api.syncMeGarmin(days: 14);
      if (!mounted) return;
      if (res['ok'] == true) {
        final mode = res['syncMode']?.toString() ?? '';
        final pastCnt = res['backfilledPastDays'] ?? 0;
        final todayDate = res['todayDate']?.toString() ?? '오늘';
        await _refreshServerData(forceToday: false);
        if (!mounted) return;
        setState(() {
          _notice = mode == 'today_only'
              ? '과거 데이터는 DB 사용 · 오늘($todayDate) 실시간 데이터만 갱신 완료!'
              : '과거 $pastCnt일 DB 저장 + 오늘($todayDate) 실시간 조회 완료!';
        });
      } else {
        setState(() {
          _notice = 'Garmin 동기화 실패: ${res['message'] ?? '알 수 없는 오류'}';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Garmin 동기화 오류: $e');
    } finally {
      if (mounted) setState(() => _syncingGarmin = false);
    }
  }

  Future<void> _connectHealthConnect() async {
    if (_requestingPermission) return;
    setState(() {
      _requestingPermission = true;
      _notice = null;
    });
    try {
      final status = await widget.healthBridge.requestPermissions();
      HealthConnectSnapshot? snap;
      if (status.isAvailable && status.hasPermissions) {
        snap = await widget.healthBridge.readSnapshot(days: 14);
      }
      if (!mounted) return;
      setState(() {
        _hcStatus = status;
        _syncState = status.syncState;
        if (snap != null && snap.ok) {
          _hcSnapshot = snap;
          _notice =
              'Health Connect 전체 항목 연결 완료 (${status.grantedCount}/${status.totalCount})! 일별 ${snap.dailyMetrics.length}일 · 운동 ${snap.workouts.length}건을 불러왔습니다.';
        } else if (!status.isAvailable) {
          _notice = status.sdkStatus == 'update_required'
              ? 'Health Connect 앱 업데이트가 필요합니다.'
              : '이 기기에서 Health Connect를 사용할 수 없습니다.';
        } else if (!status.hasPermissions) {
          _notice =
              '권한이 허용되지 않았습니다. [헬스 커넥트 설정]에서 Choa 읽기 권한을 모두 켜주세요.';
        } else {
          _notice = snap?.message ?? '권한 연결은 완료되었지만 저장된 건강 데이터가 아직 없습니다.';
        }
      });

      // Automatically enable periodic sync once permissions are granted.
      if (status.isAvailable && status.hasPermissions) {
        await _pushTokenToNativeSync(enabled: true);
        if (snap != null && snap.ok) {
          await _syncSnapshotToServer(silent: true);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Health Connect 권한 요청 실패: $e');
    } finally {
      if (mounted) setState(() => _requestingPermission = false);
    }
  }

  Future<void> _requestBackgroundPermission() async {
    if (_requestingPermission) return;
    setState(() {
      _requestingPermission = true;
      _notice = null;
    });
    try {
      final status = await widget.healthBridge.requestBackgroundPermission();
      if (!mounted) return;
      setState(() {
        _hcStatus = status;
        _notice = status.backgroundReadGranted
            ? '백그라운드 읽기 권한이 허용되었습니다. 앱을 닫아도 15분마다 DB에 자동 동기화됩니다.'
            : '백그라운드 읽기 권한은 [헬스 커넥트 설정 → 앱 권한 → Choa → 추가 액세스]에서도 켤 수 있습니다.';
      });
    } finally {
      if (mounted) setState(() => _requestingPermission = false);
    }
  }

  Future<void> _toggleAutoSync(bool value) async {
    setState(() => _autoSyncEnabled = value);
    await _pushTokenToNativeSync(enabled: value);
    if (value && _hcSnapshot != null && _hcSnapshot!.ok) {
      await _syncSnapshotToServer(silent: true);
    }
  }

  Future<void> _syncSnapshotToServer({bool silent = false}) async {
    if (_syncingToServer) return;
    setState(() {
      _syncingToServer = true;
      if (!silent) _notice = null;
    });
    try {
      var snap = _hcSnapshot;
      if (snap == null && (_hcStatus?.hasPermissions ?? false)) {
        snap = await widget.healthBridge.readSnapshot(days: 14);
      }
      if (snap == null || !snap.ok) {
        if (!mounted) return;
        setState(() {
          _syncingToServer = false;
          if (!silent) {
            _notice = '먼저 [Health Connect 전체 연결]로 기기의 건강 데이터를 불러와 주세요.';
          }
        });
        return;
      }

      final metricsPayload = snap.dailyMetrics
          .where((m) => m['source'] != 'samsung_health')
          .map(
            (m) => <String, Object?>{
              'metricDate': m['metricDate'] ?? m['metric_date'],
              'source': m['source'] ?? 'health_connect',
              'steps': m['steps'],
              'sleepMinutes': m['sleepMinutes'] ?? m['sleep_minutes'],
              'restingHr': m['restingHr'] ?? m['resting_hr'],
              'avgHr': m['avgHr'] ?? m['avg_hr'],
              'activeKcal': m['activeKcal'] ?? m['active_kcal'],
              'weightKg': m['weightKg'] ?? m['weight_kg'],
              'bodyFatPct': m['bodyFatPct'] ?? m['body_fat_pct'],
              'rawMeta': m['rawMeta'] ?? m['raw_meta'] ?? const <String, Object?>{},
            },
          )
          .toList();

      final workoutsPayload = snap.workouts
          .where((w) => w['source'] != 'samsung_health')
          .map(
            (w) => <String, Object?>{
              'externalId': w['externalId'] ?? w['external_id'],
              'source': w['source'] ?? 'health_connect',
              'workoutType': w['workoutType'] ?? w['workout_type'] ?? 'general',
              'title': w['title'] ?? '운동',
              'startedAt': w['startedAt'] ?? w['started_at'],
              'durationMinutes':
                  w['durationMinutes'] ?? w['duration_minutes'] ?? 0,
              'distanceKm': w['distanceKm'] ?? w['distance_km'],
              'caloriesKcal': w['caloriesKcal'] ?? w['calories_kcal'],
              'avgHr': w['avgHr'] ?? w['avg_hr'],
              'notes': w['notes'],
            },
          )
          .toList();

      if (metricsPayload.isEmpty && workoutsPayload.isEmpty) {
        if (!mounted) return;
        setState(() {
          _syncingToServer = false;
          _lastDbSyncOk = true;
          _lastDbSyncMessage = '저장할 신규 Garmin 데이터가 없습니다.';
          if (!silent) {
            _notice = '저장할 신규 Garmin 데이터가 없습니다.';
          }
        });
        return;
      }

      final res = await widget.api.syncMeHealthData(
        source: 'health_connect',
        dailyMetrics: metricsPayload,
        workouts: workoutsPayload,
      );
      final syncedM = res['syncedMetrics'] ?? metricsPayload.length;
      final syncedW = res['syncedWorkouts'] ?? workoutsPayload.length;
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      final ss = now.second.toString().padLeft(2, '0');
      final syncSummary =
          'DB 저장 완료 ($hh:$mm:$ss · 일별 $syncedM건 · 운동 $syncedW건 → me.choa.info 반영)';
      if (!mounted) return;
      setState(() {
        _syncingToServer = false;
        _lastDbSyncOk = true;
        _lastDbSyncMessage = syncSummary;
        if (!silent) {
          _notice = syncSummary;
        }
      });
      await _refreshServerData();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncingToServer = false;
        _lastDbSyncOk = false;
        _lastDbSyncMessage = 'DB 저장 실패: $e';
        if (!silent) {
          _notice = '서버 동기화 실패 (me.choa.info 배포 전이라면 기기 데이터만 먼저 표시됩니다): $e';
        }
      });
    }
  }

  Map<String, dynamic> _metaOf(Map<String, dynamic>? row) {
    final raw = row?['rawMeta'] ?? row?['raw_meta'];
    if (raw is Map<String, dynamic>) return raw;
    return const {};
  }

  String _formatSleep(dynamic minutes) {
    if (minutes is! num) return '-';
    final total = minutes.round();
    final h = total ~/ 60;
    final m = total % 60;
    return '$h시간 $m분';
  }

  String _sourceLabel(String? source) {
    return switch (source) {
      'garmin' => 'Garmin',
      'samsung_health' => '삼성 헬스',
      'health_connect' => 'Health Connect',
      _ => source ?? 'Health Connect',
    };
  }

  IconData _workoutIcon(String? type) {
    return switch (type) {
      'running' => Icons.directions_run_rounded,
      'walking' => Icons.directions_walk_rounded,
      'hiking' => Icons.terrain_rounded,
      'cycling' => Icons.directions_bike_rounded,
      'swimming' => Icons.pool_rounded,
      'strength' => Icons.fitness_center_rounded,
      'yoga' || 'pilates' => Icons.self_improvement_rounded,
      'golf' => Icons.golf_course_rounded,
      _ => Icons.sports_score_rounded,
    };
  }

  String _formatNumber(num n) {
    final s = n.round().toString();
    return s.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final hcAvailable = _hcStatus?.isAvailable == true;
    final hcConnected = _hcStatus?.hasPermissions == true;
    final hcGranted = _hcStatus?.grantedCount ?? 0;
    final hcTotal = _hcStatus?.totalCount ?? 23;
    final bgSupported = _hcStatus?.backgroundReadSupported == true;
    final bgGranted = _hcStatus?.backgroundReadGranted == true;

    final serverOk = _serverStatus?['ok'] == true;
    final serverDbOk = _serverStatus?['dbConnected'] == true;
    final garminApiConfigured =
        _serverStatus?['garminApiConfigured'] == true ||
        _serverSummary?['garminApiConfigured'] == true;

    final serverMetrics =
        (((_serverSummary?['dailyMetrics'] as List<dynamic>?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .where((m) => m['source'] != 'samsung_health')
                .toList());
    final serverWorkouts =
        (((_serverSummary?['workouts'] as List<dynamic>?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .where((w) => w['source'] != 'samsung_health')
                .toList());

    final hasLocalHc = _hcSnapshot != null && _hcSnapshot!.ok;
    // Prefer server Garmin Personal API rows when available because they carry
    // rich Garmin-only fields (Body Battery, Stress, Sleep Score, HRV, etc.).
    final preferServerGarmin =
        garminApiConfigured && serverMetrics.isNotEmpty;
    final usingLocalHc = hasLocalHc && !preferServerGarmin;

    final stats = usingLocalHc
        ? _hcSnapshot!.stats
        : ((_serverSummary?['stats'] as Map<String, dynamic>?) ?? const {});
    final rawDailyMetrics =
        usingLocalHc ? _hcSnapshot!.dailyMetrics : serverMetrics;
    final dailyMetrics = rawDailyMetrics
        .where((m) => m['source'] != 'samsung_health')
        .toList();
    final rawWorkouts = usingLocalHc
        ? _hcSnapshot!.workouts
        : (serverWorkouts.isNotEmpty
            ? serverWorkouts
            : (_hcSnapshot?.workouts ?? const []));
    final workouts = rawWorkouts
        .where((w) => w['source'] != 'samsung_health')
        .toList();
    final rawTodayMetric = usingLocalHc
        ? _hcSnapshot!.todayMetric
        : ((_serverSummary?['todayMetric'] as Map<String, dynamic>?) ??
            (dailyMetrics.isNotEmpty ? dailyMetrics.first : null));
    final todayMetric =
        rawTodayMetric?['source'] == 'samsung_health' ? null : rawTodayMetric;
    final todayMeta = _metaOf(todayMetric);
    final detectedSources = usingLocalHc
        ? _hcSnapshot!.detectedSources
            .where((s) => s != 'samsung_health')
            .toList()
        : (garminApiConfigured ? const <String>['garmin'] : const <String>[]);

    // Pick latest non-null extended metrics across recent days for dashboard display
    Map<String, dynamic>? latestSleepRow;
    for (final m in dailyMetrics) {
      if ((m['sleepMinutes'] ?? m['sleep_minutes']) is num) {
        latestSleepRow = m;
        break;
      }
    }
    final sleepMeta = _metaOf(latestSleepRow);
    final sleepTotalMin =
        (latestSleepRow?['sleepMinutes'] ?? latestSleepRow?['sleep_minutes'])
            as num?;
    final sleepDeep = (sleepMeta['sleepDeepMin'] as num?)?.toInt() ?? 0;
    final sleepLight = (sleepMeta['sleepLightMin'] as num?)?.toInt() ?? 0;
    final sleepRem = (sleepMeta['sleepRemMin'] as num?)?.toInt() ?? 0;
    final sleepAwake = (sleepMeta['sleepAwakeMin'] as num?)?.toInt() ?? 0;
    final hasSleepStages =
        (sleepDeep + sleepLight + sleepRem + sleepAwake) > 0;

    dynamic findLatestMeta(String key) {
      for (final m in dailyMetrics) {
        final v = _metaOf(m)[key];
        if (v != null) return v;
      }
      for (final m in serverMetrics) {
        final v = _metaOf(m)[key];
        if (v != null) return v;
      }
      return null;
    }

    final todaySteps = (todayMetric?['steps'] as num?)?.toInt();
    final stepProgress =
        todaySteps != null ? (todaySteps / _stepGoal).clamp(0.0, 1.0) : 0.0;
    final todayKcal =
        (todayMetric?['activeKcal'] ?? todayMetric?['active_kcal']) as num?;
    final todayTotalKcal = todayMeta['totalKcal'] as num?;
    final todayDistKm = todayMeta['distanceKm'] as num?;
    final todayFloors = todayMeta['floorsClimbed'] as num?;
    final todayElevM = todayMeta['elevationGainedM'] as num?;

    final latestRestingHr = todayMetric?['restingHr'] ??
        todayMetric?['resting_hr'] ??
        stats['latestRestingHr'];
    final latestAvgHr = todayMetric?['avgHr'] ?? todayMetric?['avg_hr'];
    final latestMinHr = todayMeta['minHr'] ?? findLatestMeta('minHr');
    final latestMaxHr = todayMeta['maxHr'] ?? findLatestMeta('maxHr');
    final latestSpo2 = findLatestMeta('spo2Pct');
    final latestHrv = findLatestMeta('hrvMs');
    final latestHrvStatus = findLatestMeta('hrvStatus');
    final latestResp = findLatestMeta('respiratoryRate');
    final latestVo2 = findLatestMeta('vo2Max');
    final latestBpSys = findLatestMeta('bpSys');
    final latestBpDia = findLatestMeta('bpDia');
    final latestGlucose = findLatestMeta('bloodGlucoseMgDl');
    final latestBbCurrent =
        findLatestMeta('bodyBatteryCurrent') ?? findLatestMeta('bodyBatteryHighest');
    final latestBbHigh = findLatestMeta('bodyBatteryHighest');
    final latestBbLow = findLatestMeta('bodyBatteryLowest');
    final latestStressAvg = findLatestMeta('stressAvg');
    final latestStressMax = findLatestMeta('stressMax');
    final latestSleepScore = findLatestMeta('sleepScore');
    final latestFitnessAge = findLatestMeta('fitnessAge');
    final latestModMin = findLatestMeta('intensityModerateMin');
    final latestVigMin = findLatestMeta('intensityVigorousMin');
    final latestBmi = findLatestMeta('bmi');
    final latestMuscleKg = findLatestMeta('muscleMassKg');
    final latestBodyWater = findLatestMeta('bodyWaterPct');

    final latestWeight = todayMetric?['weightKg'] ??
        todayMetric?['weight_kg'] ??
        stats['latestWeightKg'];
    final latestBodyFat = todayMetric?['bodyFatPct'] ??
        todayMetric?['body_fat_pct'] ??
        stats['latestBodyFatPct'];
    final latestBmr = findLatestMeta('bmrKcal');
    final latestHydration = todayMeta['hydrationL'] ?? findLatestMeta('hydrationL');

    final statusPillText = _loading
        ? '불러오는 중...'
        : garminApiConfigured
            ? '● Garmin Personal API'
            : hcConnected
                ? '● Health Connect ($hcGranted/$hcTotal)'
                : serverOk && serverDbOk
                    ? '● me.choa.info 정상'
                    : hcAvailable
                        ? 'Health Connect 권한 필요'
                        : 'me.choa.info';
    final statusPillGreen =
        garminApiConfigured || hcConnected || (serverOk && serverDbOk);

    // Build extra vitals chips (only shown when data exists)
    final vitalChips = <(String, String)>[
      if (latestBbCurrent is num)
        (
          'Body Battery',
          '${latestBbCurrent.round()}${latestBbHigh is num && latestBbLow is num ? ' (${latestBbLow.round()}~${latestBbHigh.round()})' : ''}',
        ),
      if (latestStressAvg is num)
        (
          '스트레스',
          '평균 ${latestStressAvg.round()}${latestStressMax is num ? ' · 최대 ${latestStressMax.round()}' : ''}',
        ),
      if (latestSleepScore is num) ('수면 점수', '${latestSleepScore.round()}점'),
      if (latestRestingHr is num) ('안정시 심박', '${latestRestingHr.round()} bpm'),
      if (latestAvgHr is num) ('평균 심박', '${latestAvgHr.round()} bpm'),
      if (latestMinHr is num && latestMaxHr is num)
        ('심박 범위', '${latestMinHr.round()}~${latestMaxHr.round()} bpm'),
      if (latestSpo2 is num) ('혈중산소 SpO2', '${latestSpo2.toStringAsFixed(1)}%'),
      if (latestHrv is num)
        (
          'HRV',
          '${latestHrv.toStringAsFixed(1)} ms${latestHrvStatus is String && latestHrvStatus.isNotEmpty ? ' ($latestHrvStatus)' : ''}',
        ),
      if (latestResp is num) ('호흡수', '${latestResp.toStringAsFixed(1)}/분'),
      if (latestVo2 is num) ('VO2 Max', latestVo2.toStringAsFixed(1)),
      if (latestFitnessAge is num)
        ('피트니스 나이', '${latestFitnessAge.toStringAsFixed(1)}세'),
      if (latestModMin is num || latestVigMin is num)
        (
          '활동 강도',
          '중 ${latestModMin is num ? latestModMin.round() : 0}분 · 고 ${latestVigMin is num ? latestVigMin.round() : 0}분',
        ),
      if (latestBpSys is num && latestBpDia is num)
        ('혈압', '${latestBpSys.round()}/${latestBpDia.round()} mmHg'),
      if (latestGlucose is num)
        ('혈당', '${latestGlucose.toStringAsFixed(0)} mg/dL'),
      if (latestBodyFat is num) ('체지방률', '${latestBodyFat.toStringAsFixed(1)}%'),
      if (latestBmi is num) ('BMI', latestBmi.toStringAsFixed(1)),
      if (latestMuscleKg is num)
        ('근육량', '${latestMuscleKg.toStringAsFixed(1)} kg'),
      if (latestBodyWater is num)
        ('체수분', '${latestBodyWater.toStringAsFixed(1)}%'),
      if (latestBmr is num) ('기초대사량', '${_formatNumber(latestBmr)} kcal'),
      if (latestHydration is num)
        ('수분 섭취', '${latestHydration.toStringAsFixed(2)} L'),
    ];

    final brightness = theme.brightness;

    return RefreshIndicator(
      color: cs.primary,
      onRefresh: () => _refreshAll(forceToday: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          // Header Card (Forui)
          ChoaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Choa Me',
                                style: theme.textTheme.titleMedium,
                              ),
                              ChoaStatusPill(
                                label: statusPillText,
                                color: statusPillGreen
                                    ? ChoaColors.success(brightness)
                                    : cs.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            garminApiConfigured
                                ? 'Garmin Personal API · 과거 DB 보관 / 오늘 실시간'
                                : usingLocalHc
                                    ? 'Garmin 시계 전체 지표 · 삼성 헬스 제외 (${_hcSnapshot?.today ?? '오늘'})'
                                    : 'Garmin Connect · Health Connect (삼성 헬스 제외)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: '새로고침',
                      onPressed: _loading
                          ? null
                          : () => _refreshAll(forceToday: true),
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (garminApiConfigured)
                      FilledButton.icon(
                        key: const ValueKey<String>('me_garmin_api_sync_btn'),
                        icon: const Icon(Icons.watch_rounded, size: 17),
                        onPressed: _syncingGarmin ? null : _syncGarminFromApi,
                        label: Text(
                          _syncingGarmin ? 'Garmin 동기화 중...' : 'Garmin API 동기화',
                        ),
                      ),
                    FilledButton.icon(
                      key: const ValueKey<String>('me_hc_connect_btn'),
                      icon: Icon(
                        hcConnected
                            ? Icons.sync_rounded
                            : Icons.monitor_heart_outlined,
                        size: 17,
                      ),
                      onPressed: _requestingPermission
                          ? null
                          : (hcConnected ? _refreshAll : _connectHealthConnect),
                      label: Text(
                        _requestingPermission
                            ? '권한 확인 중...'
                            : (hcConnected
                                ? '폰 전체 데이터 새로고침'
                                : 'Health Connect 전체 권한 연결'),
                      ),
                    ),
                    if (hcConnected)
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>('me_hc_sync_server_btn'),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                        onPressed: _syncingToServer
                            ? null
                            : () => _syncSnapshotToServer(silent: false),
                        label: Text(
                          _syncingToServer ? '동기화 중...' : 'DB 즉시 동기화',
                        ),
                      ),
                    if (hcConnected && bgSupported && !bgGranted)
                      OutlinedButton(
                        onPressed: _requestingPermission
                            ? null
                            : _requestBackgroundPermission,
                        child: const Text('백그라운드 권한 허용'),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      onPressed: () => widget.healthBridge.openSettings(),
                      label: const Text('헬스 커넥트 설정'),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      onPressed: () {
                        final uri = Uri.parse(widget.api.meBaseUrl);
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                      label: const Text('웹 열기'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_notice != null) ...[
            const SizedBox(height: 10),
            StatusBanner(message: _notice!),
          ],

          const SizedBox(height: 12),

          // Auto-Sync Control Card (Material 3)
          ChoaSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.sync_rounded, size: 18, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '자동 DB 동기화 (웹 연동)',
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            '앱 실행 중 10분 · 백그라운드 15분마다 me.choa.info DB에 자동 적재',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      key: const ValueKey<String>('me_auto_sync_switch'),
                      value: _autoSyncEnabled,
                      onChanged: _toggleAutoSync,
                    ),
                  ],
                ),
                if (_lastDbSyncMessage != null) ...[
                  const SizedBox(height: 5),
                  Text(
                    _lastDbSyncMessage!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: _lastDbSyncOk == true
                          ? const Color(0xFF16A34A)
                          : _accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (_syncState.lastSyncAt != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '최근 백그라운드 동기화: ${_syncState.lastSyncAt} · ${_syncState.lastSyncMessage ?? (_syncState.lastSyncOk ? '성공' : '실패')}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: _syncState.lastSyncOk
                          ? const Color(0xFF16A34A)
                          : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Today Activity Hero Card (Steps + Distance + Floors + Calories)
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _accent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.directions_walk_rounded,
                      size: 19,
                      color: _accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        todayMetric != null
                            ? '오늘 활동 (${todayMetric['metricDate'] ?? todayMetric['metric_date'] ?? ''})'
                            : '오늘 활동',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '목표 ${_formatNumber(_stepGoal)}보',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      todaySteps != null ? '${_formatNumber(todaySteps)}보' : '-',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (todayKcal != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '활동 ${_formatNumber(todayKcal)} kcal',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _accent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    if (todayTotalKcal != null && todayTotalKcal != todayKcal)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '총 ${_formatNumber(todayTotalKcal)} kcal',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: stepProgress,
                    minHeight: 8,
                    color: _accent,
                    backgroundColor: _accent.withValues(alpha: 0.14),
                  ),
                ),
                if (todayDistKm != null ||
                    todayFloors != null ||
                    todayElevM != null ||
                    detectedSources.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      if (todayDistKm != null)
                        _MiniChip(label: '거리 ${todayDistKm.toStringAsFixed(2)} km'),
                      if (todayFloors != null)
                        _MiniChip(label: '오른 층수 ${todayFloors.toStringAsFixed(0)}층'),
                      if (todayElevM != null)
                        _MiniChip(label: '상승고도 ${todayElevM.round()} m'),
                      for (final src in detectedSources)
                        _MiniChip(
                          label: '● ${_sourceLabel(src)}',
                          highlight: true,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 4 Core Health KPI Boxes
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.85,
            children: [
              _KpiBox(
                icon: Icons.bedtime_outlined,
                label: '최근 수면',
                value: _formatSleep(sleepTotalMin ?? stats['avgSleepMinutes7d']),
              ),
              _KpiBox(
                icon: Icons.favorite_outline_rounded,
                label: '심박수',
                value: (latestRestingHr ?? latestAvgHr) is num
                    ? '${((latestRestingHr ?? latestAvgHr) as num).round()} bpm'
                    : '-',
              ),
              _KpiBox(
                icon: Icons.monitor_weight_outlined,
                label: '체중 · 체지방',
                value: latestWeight is num
                    ? '${latestWeight.toStringAsFixed(1)}kg${latestBodyFat is num ? ' (${latestBodyFat.toStringAsFixed(1)}%)' : ''}'
                    : '-',
              ),
              _KpiBox(
                icon: Icons.show_chart_rounded,
                label: '7일 평균 걸음',
                value: stats['avgSteps7d'] is num
                    ? '${_formatNumber(stats['avgSteps7d'] as num)}보'
                    : '-',
              ),
            ],
          ),

          // Sleep Stages Breakdown Card (Garmin / Samsung Health)
          if (hasSleepStages) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.nights_stay_outlined,
                        size: 17,
                        color: Color(0xFF4F46E5),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '수면 단계 분석 (${latestSleepRow?['metricDate'] ?? latestSleepRow?['metric_date'] ?? ''})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        _formatSleep(sleepTotalMin),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF4F46E5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 9,
                      child: Row(
                        children: [
                          if (sleepDeep > 0)
                            Expanded(
                              flex: sleepDeep,
                              child: Container(color: const Color(0xFF312E81)),
                            ),
                          if (sleepLight > 0)
                            Expanded(
                              flex: sleepLight,
                              child: Container(color: const Color(0xFF6366F1)),
                            ),
                          if (sleepRem > 0)
                            Expanded(
                              flex: sleepRem,
                              child: Container(color: const Color(0xFF06B6D4)),
                            ),
                          if (sleepAwake > 0)
                            Expanded(
                              flex: sleepAwake,
                              child: Container(color: const Color(0xFFF59E0B)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      if (sleepDeep > 0)
                        _StageLegend(
                          color: const Color(0xFF312E81),
                          label: '깊은 수면 $sleepDeep분',
                        ),
                      if (sleepLight > 0)
                        _StageLegend(
                          color: const Color(0xFF6366F1),
                          label: '얕은 수면 $sleepLight분',
                        ),
                      if (sleepRem > 0)
                        _StageLegend(
                          color: const Color(0xFF06B6D4),
                          label: 'REM $sleepRem분',
                        ),
                      if (sleepAwake > 0)
                        _StageLegend(
                          color: const Color(0xFFF59E0B),
                          label: '깸 $sleepAwake분',
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          // Extended Vitals & Body Metrics Chips
          if (vitalChips.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '심박 · 활력징후 · 신체 지표',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final (label, val) in vitalChips)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            '$label $val',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Connection Summary Cards
          _StatusTile(
            icon: Icons.health_and_safety_outlined,
            title: 'Android Health Connect',
            badge: hcConnected
                ? '● 허용 ($hcGranted/$hcTotal)${bgGranted ? ' · 백그라운드 ON' : ''}'
                : (hcAvailable ? '권한 필요' : '기기 확인'),
            badgeColor: hcConnected ? const Color(0xFF16A34A) : _accent,
            subtitle: hcConnected
                ? 'Garmin 시계 데이터 수집 · 삼성 헬스 데이터 제외 (23개 지표)'
                : 'Garmin Connect에서 Health Connect 공유를 켠 뒤 [전체 권한 연결]을 눌러주세요. (삼성 헬스 데이터 자동 제외)',
          ),
          const SizedBox(height: 8),
          _StatusTile(
            icon: Icons.cloud_done_outlined,
            title: 'me.choa.info 서버 DB',
            badge: serverOk && serverDbOk
                ? '● 연결됨'
                : (serverOk ? 'DB 대기' : '오프라인'),
            badgeColor:
                serverOk && serverDbOk ? const Color(0xFF16A34A) : _accent,
            subtitle: serverOk && serverDbOk
                ? 'me 스키마 정상 (일별 ${_serverStatus?['metricsCount'] ?? 0}건 · 운동 ${_serverStatus?['workoutsCount'] ?? 0}건)'
                : '서버 배포 후 자동 동기화가 켜져 있으면 웹(me.choa.info)에 실시간 반영됩니다.',
          ),

          const SizedBox(height: 18),

          // Daily Metrics List
          Row(
            children: [
              Expanded(
                child: Text(
                  '일별 건강 기록 (${dailyMetrics.length}일)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                usingLocalHc ? '기기 Health Connect' : '서버 DB',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (dailyMetrics.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Text(
                hcConnected
                    ? '최근 14일간 Garmin(또는 비삼성) Health Connect 데이터가 없습니다. Garmin Connect(설정 → 연결된 앱 → Health Connect)에서 공유를 켜주세요.'
                    : '상단의 [Health Connect 전체 권한 연결] 버튼을 눌러 Garmin 시계 데이터를 불러오세요. (삼성 헬스 데이터 자동 제외)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            )
          else
            for (final m in dailyMetrics.take(14)) ...[
              Builder(
                builder: (context) {
                  final meta = _metaOf(m);
                  final parts = <String>[
                    if (m['steps'] is num)
                      '👣 ${_formatNumber(m['steps'] as num)}보',
                    if (meta['distanceKm'] is num)
                      '📏 ${(meta['distanceKm'] as num).toStringAsFixed(2)}km',
                    if (meta['floorsClimbed'] is num)
                      '🏢 ${(meta['floorsClimbed'] as num).toStringAsFixed(0)}층',
                    if ((m['sleepMinutes'] ?? m['sleep_minutes']) is num)
                      '🌙 ${_formatSleep(m['sleepMinutes'] ?? m['sleep_minutes'])}',
                    if ((m['restingHr'] ??
                            m['resting_hr'] ??
                            m['avgHr'] ??
                            m['avg_hr'])
                        is num)
                      '❤️ ${(m['restingHr'] ?? m['resting_hr'] ?? m['avgHr'] ?? m['avg_hr'])}bpm',
                    if ((m['activeKcal'] ?? m['active_kcal']) is num)
                      '🔥 ${_formatNumber((m['activeKcal'] ?? m['active_kcal']) as num)}kcal',
                    if ((m['weightKg'] ?? m['weight_kg']) is num)
                      '⚖️ ${((m['weightKg'] ?? m['weight_kg']) as num).toStringAsFixed(1)}kg',
                  ];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (m['metricDate'] ?? m['metric_date'] ?? '-')
                                    .toString(),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                parts.isEmpty ? '기록됨' : parts.join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _sourceLabel(m['source'] as String?),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: _accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],

          const SizedBox(height: 14),

          // Workouts List
          Text(
            '최근 운동 기록 (${workouts.length}건)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          if (workouts.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Text(
                '최근 14일간 기록된 운동 세션이 없습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final w in workouts.take(15)) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _workoutIcon(
                          (w['workoutType'] ?? w['workout_type']) as String?,
                        ),
                        size: 18,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (w['title'] as String?) ?? '운동',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (((w['startedAt'] ?? w['started_at'])
                                          as String? ??
                                      '')
                                  .length >=
                                  10)
                                ((w['startedAt'] ?? w['started_at']) as String)
                                    .substring(0, 10),
                              '${w['durationMinutes'] ?? w['duration_minutes'] ?? 0}분',
                              if ((w['distanceKm'] ?? w['distance_km']) != null)
                                '${w['distanceKm'] ?? w['distance_km']}km',
                              if ((w['caloriesKcal'] ?? w['calories_kcal']) !=
                                  null)
                                '${w['caloriesKcal'] ?? w['calories_kcal']}kcal',
                              if ((w['avgHr'] ?? w['avg_hr']) != null)
                                '평균 ${w['avgHr'] ?? w['avg_hr']}bpm',
                            ].join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _sourceLabel(w['source'] as String?),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: _accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label, this.highlight = false});

  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight ? cs.primaryContainer : cs.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlight
              ? cs.primary.withValues(alpha: 0.35)
              : cs.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: highlight ? cs.onPrimaryContainer : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _StageLegend extends StatelessWidget {
  const _StageLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.icon,
    required this.title,
    required this.badge,
    required this.badgeColor,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String badge;
  final Color badgeColor;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: badgeColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiBox extends StatelessWidget {
  const _KpiBox({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: cs.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
