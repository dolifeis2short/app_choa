import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';
import '../services/health_connect_bridge.dart';

/// Native Choa Me screen (me.choa.info + Android Health Connect).
/// Reads Samsung Health & Garmin Connect records directly from Android Health
/// Connect on-device, displays today & 14-day health metrics + workouts, and
/// optionally syncs them up to me.choa.info DB (`POST /api/me/health/sync`).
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
  static const Color _accent = Color(0xFFE11D48);
  static const int _stepGoal = 10000;

  bool _loadedOnce = false;
  bool _loading = false;
  bool _requestingPermission = false;
  bool _syncingToServer = false;
  String? _notice;

  HealthConnectStatus? _hcStatus;
  HealthConnectSnapshot? _hcSnapshot;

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
  void didUpdateWidget(covariant MeHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _refreshAll();
    }
  }

  Future<void> _refreshAll() async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _notice = null;
    });

    await Future.wait([
      _refreshHealthConnect(),
      _refreshServerData(),
    ]);

    if (mounted) {
      setState(() => _loading = false);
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
        if (snap != null && snap.ok) {
          _hcSnapshot = snap;
        }
      });
    } catch (_) {
      // Keep UI resilient on non-Android/test environments.
    }
  }

  Future<void> _refreshServerData() async {
    try {
      final results = await Future.wait([
        widget.api.getMeServiceStatus(),
        widget.api.getMeHealthSummary(days: 14),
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
        if (snap != null && snap.ok) {
          _hcSnapshot = snap;
          _notice =
              'Health Connect 연결 완료! 일별 기록 ${snap.dailyMetrics.length}건 · 운동 ${snap.workouts.length}건을 불러왔습니다.';
        } else if (!status.isAvailable) {
          _notice = status.sdkStatus == 'update_required'
              ? 'Health Connect 앱 업데이트가 필요합니다.'
              : '이 기기에서 Health Connect를 사용할 수 없습니다.';
        } else if (!status.hasPermissions) {
          _notice =
              '권한이 허용되지 않았습니다. [헬스 커넥트 설정]에서 Choa 읽기 권한을 켜주세요.';
        } else {
          _notice = snap?.message ?? '권한 연결은 완료되었지만 저장된 건강 데이터가 아직 없습니다.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Health Connect 권한 요청 실패: $e');
    } finally {
      if (mounted) setState(() => _requestingPermission = false);
    }
  }

  Future<void> _syncSnapshotToServer() async {
    if (_syncingToServer) return;
    setState(() {
      _syncingToServer = true;
      _notice = null;
    });
    try {
      var snap = _hcSnapshot;
      if (snap == null && (_hcStatus?.hasPermissions ?? false)) {
        snap = await widget.healthBridge.readSnapshot(days: 14);
      }
      if (snap == null || (!snap.ok)) {
        if (!mounted) return;
        setState(() {
          _syncingToServer = false;
          _notice = '먼저 [Health Connect 연결]로 기기의 건강 데이터를 불러와 주세요.';
        });
        return;
      }

      final metricsPayload = snap.dailyMetrics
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
              'rawMeta': m['rawMeta'] ?? const <String, Object?>{},
            },
          )
          .toList();

      final workoutsPayload = snap.workouts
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

      final res = await widget.api.syncMeHealthData(
        source: 'health_connect',
        dailyMetrics: metricsPayload,
        workouts: workoutsPayload,
      );
      if (!mounted) return;
      setState(() {
        _syncingToServer = false;
        _notice =
            'me.choa.info 서버 DB 동기화 완료 (일별 ${res['syncedMetrics'] ?? metricsPayload.length}건 · 운동 ${res['syncedWorkouts'] ?? workoutsPayload.length}건)';
      });
      await _refreshServerData();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncingToServer = false;
        _notice = '서버 동기화 실패 (me.choa.info 배포 전이라면 기기 데이터만 먼저 표시됩니다): $e';
      });
    }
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
      'samsung_health' => '삼성 헬스',
      'garmin' => 'Garmin',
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
    final hcTotal = _hcStatus?.totalCount ?? 10;

    final serverOk = _serverStatus?['ok'] == true;
    final serverDbOk = _serverStatus?['dbConnected'] == true;

    // Prefer live on-device Health Connect data when available; fall back to server DB.
    final usingLocalHc = _hcSnapshot != null && _hcSnapshot!.ok;
    final stats = usingLocalHc
        ? _hcSnapshot!.stats
        : ((_serverSummary?['stats'] as Map<String, dynamic>?) ?? const {});
    final dailyMetrics = usingLocalHc
        ? _hcSnapshot!.dailyMetrics
        : (((_serverSummary?['dailyMetrics'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList());
    final workouts = usingLocalHc
        ? _hcSnapshot!.workouts
        : (((_serverSummary?['workouts'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList());
    final todayMetric = usingLocalHc
        ? _hcSnapshot!.todayMetric
        : (dailyMetrics.isNotEmpty ? dailyMetrics.first : null);
    final detectedSources = usingLocalHc
        ? _hcSnapshot!.detectedSources
        : const <String>[];

    final todaySteps = (todayMetric?['steps'] as num?)?.toInt();
    final stepProgress =
        todaySteps != null ? (todaySteps / _stepGoal).clamp(0.0, 1.0) : 0.0;
    final todayKcal =
        (todayMetric?['activeKcal'] ?? todayMetric?['active_kcal']) as num?;
    final latestSleep = todayMetric?['sleepMinutes'] ??
        todayMetric?['sleep_minutes'] ??
        stats['avgSleepMinutes7d'];
    final latestHr = todayMetric?['restingHr'] ??
        todayMetric?['resting_hr'] ??
        todayMetric?['avgHr'] ??
        todayMetric?['avg_hr'] ??
        stats['latestRestingHr'];
    final latestWeight = todayMetric?['weightKg'] ??
        todayMetric?['weight_kg'] ??
        stats['latestWeightKg'];

    final statusPillText = _loading
        ? '불러오는 중...'
        : hcConnected
            ? '● Health Connect 연결 ($hcGranted/$hcTotal)'
            : serverOk && serverDbOk
                ? '● me.choa.info 정상'
                : hcAvailable
                    ? 'Health Connect 권한 필요'
                    : 'me.choa.info';
    final statusPillGreen = hcConnected || (serverOk && serverDbOk);

    return RefreshIndicator(
      color: _accent,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          // Header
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
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (statusPillGreen
                                    ? const Color(0xFF16A34A)
                                    : _accent)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            statusPillText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: statusPillGreen
                                  ? const Color(0xFF16A34A)
                                  : _accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      usingLocalHc
                          ? '기기 Health Connect 실시간 데이터 (${_hcSnapshot?.today ?? '오늘'})'
                          : '삼성 헬스 · Garmin Connect · Health Connect',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '새로고침',
                onPressed: _loading ? null : _refreshAll,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Primary Actions
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey<String>('me_hc_connect_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _requestingPermission
                    ? null
                    : (hcConnected ? _refreshAll : _connectHealthConnect),
                icon: Icon(
                  hcConnected
                      ? Icons.sync_rounded
                      : Icons.health_and_safety_outlined,
                  size: 18,
                ),
                label: Text(
                  _requestingPermission
                      ? '권한 확인 중...'
                      : (hcConnected
                          ? '폰 건강 데이터 새로고침'
                          : 'Health Connect 권한 연결'),
                ),
              ),
              if (hcConnected)
                OutlinedButton.icon(
                  key: const ValueKey<String>('me_hc_sync_server_btn'),
                  onPressed: _syncingToServer ? null : _syncSnapshotToServer,
                  icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                  label: Text(_syncingToServer ? '동기화 중...' : '서버 DB 동기화'),
                ),
              OutlinedButton.icon(
                onPressed: () => widget.healthBridge.openSettings(),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('헬스 커넥트 설정'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final uri = Uri.parse(widget.api.meBaseUrl);
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('웹 열기'),
              ),
            ],
          ),

          if (_notice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _accent.withValues(alpha: 0.35)),
              ),
              child: Text(
                _notice!,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Today Hero Steps Card
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _accent.withValues(alpha: 0.35),
              ),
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
                            ? '오늘 걸음수 (${todayMetric['metricDate'] ?? todayMetric['metric_date'] ?? ''})'
                            : '오늘 걸음수',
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
                if (detectedSources.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final src in detectedSources)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _accent.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '● ${_sourceLabel(src)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _accent,
                            ),
                          ),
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
                value: _formatSleep(latestSleep),
              ),
              _KpiBox(
                icon: Icons.favorite_outline_rounded,
                label: '심박수',
                value: latestHr is num ? '${latestHr.round()} bpm' : '-',
              ),
              _KpiBox(
                icon: Icons.monitor_weight_outlined,
                label: '최근 체중',
                value: latestWeight is num
                    ? '${latestWeight.toStringAsFixed(1)} kg'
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

          const SizedBox(height: 16),

          // Connection Summary Card
          _StatusTile(
            icon: Icons.health_and_safety_outlined,
            title: 'Android Health Connect',
            badge: hcConnected
                ? '● 허용 ($hcGranted/$hcTotal)'
                : (hcAvailable ? '권한 필요' : '기기 확인'),
            badgeColor: hcConnected ? const Color(0xFF16A34A) : _accent,
            subtitle: hcConnected
                ? '삼성 헬스 · Garmin Connect 데이터를 기기에서 바로 불러옵니다.'
                : '삼성 헬스 / Garmin 앱에서 Health Connect 연결을 켠 뒤 [권한 연결]을 눌러주세요.',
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
                : '서버 미연결 시에도 폰의 Health Connect 데이터는 정상 표시됩니다.',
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
                usingLocalHc ? '기기 데이터' : '서버 DB',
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
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Text(
                hcConnected
                    ? '최근 14일간 Health Connect에 기록된 데이터가 없습니다. 삼성 헬스 또는 Garmin Connect 설정에서 Health Connect 동기화를 켜주세요.'
                    : '상단의 [Health Connect 권한 연결] 버튼을 눌러 삼성 헬스 · 가민 건강 데이터를 불러오세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            )
          else
            for (final m in dailyMetrics.take(14)) ...[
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
                            [
                              if (m['steps'] is num)
                                '👣 ${_formatNumber(m['steps'] as num)}보',
                              if ((m['sleepMinutes'] ?? m['sleep_minutes'])
                                  is num)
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
                            ].join(' · '),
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
                borderRadius: BorderRadius.circular(13),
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: const Color(0xFFE11D48)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10.5,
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
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: const Color(0xFFE11D48)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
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
    );
  }
}
