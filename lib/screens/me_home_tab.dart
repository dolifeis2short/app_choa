import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';

enum _TrendMetric {
  bodyBattery,
  stress,
  hrv,
  restingHr,
  weight,
}

class _TargetDef {
  const _TargetDef({
    required this.key,
    required this.label,
    required this.unit,
    required this.decimals,
    this.isHours = false,
    this.placeholder = '',
  });

  final String key;
  final String label;
  final String unit;
  final int decimals;
  final bool isHours;
  final String placeholder;
}

class _EditFieldDef {
  const _EditFieldDef({
    required this.name,
    required this.label,
    this.isText = false,
    this.isMultiline = false,
    this.isDecimal = false,
  });

  final String name;
  final String label;
  final bool isText;
  final bool isMultiline;
  final bool isDecimal;
}

class _EditSectionDef {
  const _EditSectionDef({required this.title, required this.fields});

  final String title;
  final List<_EditFieldDef> fields;
}

/// Native Choa Me screen (me.choa.info — Garmin Connect Personal API).
/// Supports date-by-date drilldown, editable daily health detail sheet,
/// per-metric custom target/baseline lines on trend charts, and 7/14/30d trends.
class MeHomeTab extends StatefulWidget {
  const MeHomeTab({
    super.key,
    required this.api,
    required this.isActive,
  });

  final ChoaApiClient api;
  final bool isActive;

  @override
  State<MeHomeTab> createState() => _MeHomeTabState();
}

class _MeHomeTabState extends State<MeHomeTab> {
  static const int _defaultStepGoal = 10000;
  static const int _defaultSleepGoalMin = 420;
  static const List<String> _dowKo = ['일', '월', '화', '수', '목', '금', '토'];
  static const Color _deepColor = Color(0xFF3949AB);
  static const Color _lightColor = Color(0xFF42A5F5);
  static const Color _remColor = Color(0xFFAB47BC);
  static const Color _awakeColor = Color(0xFFFFA726);
  static const Color _bbTeal = Color(0xFF26A69A);

  static const List<_TargetDef> _targetDefs = [
    _TargetDef(
      key: 'steps',
      label: '목표 걸음수',
      unit: '보',
      decimals: 0,
      placeholder: '10000',
    ),
    _TargetDef(
      key: 'sleepMinutes',
      label: '목표 수면 시간',
      unit: '시간',
      decimals: 1,
      isHours: true,
      placeholder: '7.0',
    ),
    _TargetDef(
      key: 'weight',
      label: '목표 체중',
      unit: 'kg',
      decimals: 1,
      placeholder: '70.0',
    ),
    _TargetDef(
      key: 'bodyBattery',
      label: '기준 Body Battery',
      unit: '점',
      decimals: 0,
      placeholder: '75',
    ),
    _TargetDef(
      key: 'stress',
      label: '기준 스트레스',
      unit: '점',
      decimals: 0,
      placeholder: '30',
    ),
    _TargetDef(
      key: 'hrv',
      label: '기준 HRV',
      unit: 'ms',
      decimals: 0,
      placeholder: '60',
    ),
    _TargetDef(
      key: 'restingHr',
      label: '기준 안정시 심박',
      unit: 'bpm',
      decimals: 0,
      placeholder: '55',
    ),
    _TargetDef(
      key: 'spo2',
      label: '기준 SpO2',
      unit: '%',
      decimals: 1,
      placeholder: '97.5',
    ),
    _TargetDef(
      key: 'bodyFat',
      label: '목표 체지방률',
      unit: '%',
      decimals: 1,
      placeholder: '15.0',
    ),
  ];

  static const List<_EditSectionDef> _editSections = [
    _EditSectionDef(
      title: '활동 · 에너지',
      fields: [
        _EditFieldDef(name: 'steps', label: '걸음수 (보)'),
        _EditFieldDef(name: 'meta.stepGoal', label: '일일 걸음 목표'),
        _EditFieldDef(
          name: 'meta.distanceKm',
          label: '이동거리 (km)',
          isDecimal: true,
        ),
        _EditFieldDef(name: 'activeKcal', label: '활동 칼로리 (kcal)'),
        _EditFieldDef(name: 'meta.totalKcal', label: '총 칼로리 (kcal)'),
        _EditFieldDef(name: 'meta.floorsClimbed', label: '오른 층수'),
        _EditFieldDef(name: 'meta.elevationGainedM', label: '상승고도 (m)'),
        _EditFieldDef(name: 'meta.intensityModerateMin', label: '중강도 (분)'),
        _EditFieldDef(name: 'meta.intensityVigorousMin', label: '고강도 (분)'),
      ],
    ),
    _EditSectionDef(
      title: '회복 · Body Battery · 스트레스 · 심박',
      fields: [
        _EditFieldDef(name: 'meta.bodyBatteryCurrent', label: 'BB 현재'),
        _EditFieldDef(name: 'meta.bodyBatteryHighest', label: 'BB 최고'),
        _EditFieldDef(name: 'meta.bodyBatteryLowest', label: 'BB 최저'),
        _EditFieldDef(name: 'meta.bodyBatteryCharged', label: 'BB 충전(+)'),
        _EditFieldDef(name: 'meta.bodyBatteryDrained', label: 'BB 소모(-)'),
        _EditFieldDef(name: 'meta.stressAvg', label: '스트레스 평균'),
        _EditFieldDef(name: 'meta.stressMax', label: '스트레스 최대'),
        _EditFieldDef(name: 'restingHr', label: '안정시 심박 (bpm)'),
        _EditFieldDef(name: 'avgHr', label: '평균 심박 (bpm)'),
        _EditFieldDef(name: 'meta.minHr', label: '최저 심박'),
        _EditFieldDef(name: 'meta.maxHr', label: '최고 심박'),
        _EditFieldDef(name: 'meta.hrvMs', label: 'HRV (ms)', isDecimal: true),
        _EditFieldDef(
          name: 'meta.hrvWeeklyAvgMs',
          label: 'HRV 주간 평균',
          isDecimal: true,
        ),
        _EditFieldDef(
          name: 'meta.hrvStatus',
          label: 'HRV 상태',
          isText: true,
        ),
      ],
    ),
    _EditSectionDef(
      title: '수면 · 단계',
      fields: [
        _EditFieldDef(name: 'sleepMinutes', label: '총 수면 (분)'),
        _EditFieldDef(name: 'meta.sleepScore', label: '수면 점수'),
        _EditFieldDef(name: 'meta.sleepDeepMin', label: '깊은 수면 (분)'),
        _EditFieldDef(name: 'meta.sleepLightMin', label: '얕은 수면 (분)'),
        _EditFieldDef(name: 'meta.sleepRemMin', label: 'REM 수면 (분)'),
        _EditFieldDef(name: 'meta.sleepAwakeMin', label: '깸 (분)'),
      ],
    ),
    _EditSectionDef(
      title: '체성분 · 기타 생체 지표',
      fields: [
        _EditFieldDef(name: 'weightKg', label: '체중 (kg)', isDecimal: true),
        _EditFieldDef(
          name: 'bodyFatPct',
          label: '체지방률 (%)',
          isDecimal: true,
        ),
        _EditFieldDef(name: 'meta.bmi', label: 'BMI', isDecimal: true),
        _EditFieldDef(
          name: 'meta.muscleMassKg',
          label: '근육량 (kg)',
          isDecimal: true,
        ),
        _EditFieldDef(
          name: 'meta.bodyWaterPct',
          label: '체수분 (%)',
          isDecimal: true,
        ),
        _EditFieldDef(
          name: 'meta.spo2Pct',
          label: 'SpO2 (%)',
          isDecimal: true,
        ),
        _EditFieldDef(
          name: 'meta.respiratoryRate',
          label: '호흡수 (/분)',
          isDecimal: true,
        ),
        _EditFieldDef(name: 'meta.vo2Max', label: 'VO2 Max', isDecimal: true),
        _EditFieldDef(
          name: 'meta.fitnessAge',
          label: '피트니스 나이',
          isDecimal: true,
        ),
        _EditFieldDef(
          name: 'meta.hydrationL',
          label: '수분 섭취 (L)',
          isDecimal: true,
        ),
        _EditFieldDef(name: 'meta.bmrKcal', label: '기초대사량 (kcal)'),
      ],
    ),
    _EditSectionDef(
      title: '메모',
      fields: [
        _EditFieldDef(
          name: 'meta.notes',
          label: '컨디션 / 메모',
          isText: true,
          isMultiline: true,
        ),
      ],
    ),
  ];

  bool _loadedOnce = false;
  bool _loading = false;
  int _loadSeq = 0;
  bool _syncingGarmin = false;
  int _selectedDays = 7;
  String? _selectedDate;
  _TrendMetric _selectedMetric = _TrendMetric.bodyBattery;
  Map<String, double> _targets = {};
  String? _notice;

  Map<String, dynamic>? _serverStatus;
  Map<String, dynamic>? _serverSummary;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadedOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshAll());
    }
  }

  @override
  void didUpdateWidget(covariant MeHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _loadedOnce = true;
      _refreshAll();
    }
  }

  Future<void> _refreshAll({
    bool forceToday = false,
    bool clearNotice = true,
    bool includeStatus = true,
  }) async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      if (clearNotice) _notice = null;
    });
    try {
      Map<String, dynamic>? status = _serverStatus;
      late final Map<String, dynamic> summary;
      if (includeStatus || status == null) {
        final results = await Future.wait<Map<String, dynamic>>([
          widget.api.getMeServiceStatus(),
          widget.api.getMeHealthSummary(
            days: _selectedDays,
            forceToday: forceToday,
            forceRefresh: forceToday,
          ),
        ]);
        status = results[0];
        summary = results[1];
      } else {
        summary = await widget.api.getMeHealthSummary(
          days: _selectedDays,
          forceToday: forceToday,
          forceRefresh: forceToday,
        );
      }
      if (!mounted || seq != _loadSeq) return;
      final metrics = _extractMetrics(summary);
      String? nextSelected = _selectedDate;
      final exists = nextSelected != null &&
          metrics.any((m) => _str(m['metric_date']) == nextSelected);
      if (!exists) {
        final todayRow = _asMap(summary['todayMetric']);
        nextSelected = _str(todayRow?['metric_date']) ??
            (metrics.isNotEmpty ? _str(metrics.first['metric_date']) : null);
      }
      setState(() {
        _serverStatus = status;
        _serverSummary = summary;
        _selectedDate = nextSelected;
        _targets = _parseTargetsMap(summary['targets']);
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _notice = 'me.choa.info 조회 실패: $e';
      });
    } finally {
      if (mounted && seq == _loadSeq) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _changePeriod(int days) async {
    if (_selectedDays == days) return;
    setState(() => _selectedDays = days);
    await _refreshAll(forceToday: false, includeStatus: false);
  }

  Future<void> _syncGarminNow() async {
    if (_syncingGarmin) return;
    setState(() {
      _syncingGarmin = true;
      _notice = null;
    });
    try {
      final syncDays = math.min(28, _selectedDays);
      final res = await widget.api.syncMeGarmin(days: syncDays);
      if (!mounted) return;
      if (res['ok'] == true) {
        final syncMode = _str(res['syncMode']);
        final todayDate = _str(res['todayDate']) ?? '오늘';
        final backfilled = _asInt(res['backfilledPastDays']) ?? 0;
        final msg = syncMode == 'today_only'
            ? '과거 데이터는 DB 사용 · 오늘($todayDate) 실시간 데이터만 갱신 완료!'
            : '과거 $backfilled일 DB 저장 + 오늘($todayDate) 실시간 조회 완료!';
        setState(() => _notice = msg);
        await _refreshAll(forceToday: false, clearNotice: false);
      } else {
        setState(() {
          _notice = _str(res['message']) ?? 'Garmin 동기화에 실패했습니다.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Garmin 동기화 오류: $e');
    } finally {
      if (mounted) setState(() => _syncingGarmin = false);
    }
  }

  Future<void> _openWebMe() async {
    final uri = Uri.parse(widget.api.meBaseUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  // ---- Data Helpers ----

  Map<String, dynamic>? _asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  Map<String, double> _parseTargetsMap(Object? raw) {
    final m = _asMap(raw);
    if (m == null) return {};
    final out = <String, double>{};
    for (final entry in m.entries) {
      final v = _asDouble(entry.value);
      if (v != null) out[entry.key] = v;
    }
    return out;
  }

  int _effectiveStepGoal([Map<String, dynamic>? rowMeta]) {
    final t = _targets['steps'];
    if (t != null && t > 0) return t.round();
    final m = _asInt(rowMeta?['stepGoal']);
    if (m != null && m > 0) return m;
    return _defaultStepGoal;
  }

  int _effectiveSleepGoalMin() {
    final t = _targets['sleepMinutes'];
    if (t != null && t > 0) return t.round();
    return _defaultSleepGoalMin;
  }

  String? _str(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  int? _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.round();
    if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.round();
    return null;
  }

  double? _asDouble(Object? v) {
    if (v is double) return v.isFinite ? v : null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  List<Map<String, dynamic>> _extractMetrics(Map<String, dynamic>? summary) {
    final raw = summary?['dailyMetrics'];
    if (raw is! List) return const [];
    return raw.map(_asMap).whereType<Map<String, dynamic>>().toList();
  }

  List<Map<String, dynamic>> _extractWorkouts(Map<String, dynamic>? summary) {
    final raw = summary?['workouts'];
    if (raw is! List) return const [];
    return raw.map(_asMap).whereType<Map<String, dynamic>>().toList();
  }

  List<Map<String, dynamic>> _chronologicalMetrics(
    List<Map<String, dynamic>> metrics,
  ) {
    final copy = List<Map<String, dynamic>>.from(metrics);
    copy.sort(
      (a, b) =>
          (_str(a['metric_date']) ?? '').compareTo(_str(b['metric_date']) ?? ''),
    );
    return copy;
  }

  double? _avgOf(Iterable<double?> values) {
    double sum = 0;
    int count = 0;
    for (final v in values) {
      if (v != null && v.isFinite) {
        sum += v;
        count++;
      }
    }
    return count > 0 ? sum / count : null;
  }

  Map<String, double?> _periodAverages(List<Map<String, dynamic>> metrics) {
    return {
      'steps': _avgOf(metrics.map((m) => _asDouble(m['steps']))),
      'sleepMinutes': _avgOf(metrics.map((m) => _asDouble(m['sleep_minutes']))),
      'weight': _avgOf(metrics.map((m) => _asDouble(m['weight_kg']))),
      'bodyBattery': _avgOf(
        metrics.map(
          (m) =>
              _asDouble(_asMap(m['raw_meta'])?['bodyBatteryCurrent']) ??
              _asDouble(_asMap(m['raw_meta'])?['bodyBatteryHighest']),
        ),
      ),
      'stress': _avgOf(
        metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['stressAvg'])),
      ),
      'hrv': _avgOf(
        metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['hrvMs'])),
      ),
      'restingHr': _avgOf(metrics.map((m) => _asDouble(m['resting_hr']))),
      'spo2': _avgOf(
        metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['spo2Pct'])),
      ),
      'bodyFat': _avgOf(metrics.map((m) => _asDouble(m['body_fat_pct']))),
    };
  }

  Object? _findLatestMeta(List<Map<String, dynamic>> metrics, String key) {
    for (final row in metrics) {
      final meta = _asMap(row['raw_meta']);
      if (meta != null && meta[key] != null) return meta[key];
    }
    return null;
  }

  String _formatInt(int? v) {
    if (v == null) return '-';
    final s = v.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final rev = s.length - i;
      buf.write(s[i]);
      if (rev > 1 && rev % 3 == 1) buf.write(',');
    }
    return v < 0 ? '-$buf' : buf.toString();
  }

  String _formatSleep(int? minutes) {
    if (minutes == null) return '-';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '$h시간 $m분';
  }

  String _shortDate(String isoDate) {
    if (isoDate.length < 10) return isoDate;
    final m = int.tryParse(isoDate.substring(5, 7));
    final d = int.tryParse(isoDate.substring(8, 10));
    if (m == null || d == null) return isoDate;
    return '$m/$d';
  }

  String _dowLabel(String isoDate) {
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return '';
    return _dowKo[dt.weekday % 7];
  }

  String _formatSource(Map<String, dynamic> row) {
    final meta = _asMap(row['raw_meta']);
    if (meta?['userEdited'] == true) return '직접 수정';
    if (meta?['liveToday'] == true) return 'Garmin 실시간';
    if (meta?['garminFinalized'] == true) return 'Garmin DB';
    final src = _str(row['source']);
    if (src == 'garmin') return 'Garmin';
    return src ?? 'Garmin';
  }

  String _formatKoreanTime(String? iso) {
    if (iso == null) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    final kst = dt.toUtc().add(const Duration(hours: 9));
    final hh = kst.hour.toString().padLeft(2, '0');
    final mm = kst.minute.toString().padLeft(2, '0');
    return '${kst.month}/${kst.day} $hh:$mm';
  }

  String _readRowField(Map<String, dynamic> row, String name) {
    final meta = _asMap(row['raw_meta']) ?? const <String, dynamic>{};
    Object? raw;
    if (name.startsWith('meta.')) {
      raw = meta[name.substring(5)];
    } else {
      raw = switch (name) {
        'steps' => row['steps'],
        'sleepMinutes' => row['sleep_minutes'],
        'restingHr' => row['resting_hr'],
        'avgHr' => row['avg_hr'],
        'activeKcal' => row['active_kcal'],
        'weightKg' => row['weight_kg'],
        'bodyFatPct' => row['body_fat_pct'],
        _ => null,
      };
    }
    return raw == null ? '' : raw.toString();
  }

  // ---- Interactive Sheets (Daily Detail/Edit & Targets) ----

  Future<void> _openDailyEditSheet(Map<String, dynamic> row) async {
    final dateStr = _str(row['metric_date']);
    if (dateStr == null) return;

    final initialValues = <String, String>{};
    for (final sec in _editSections) {
      for (final f in sec.fields) {
        initialValues[f.name] = _readRowField(row, f.name);
      }
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MeDailyEditSheet(
        dateStr: dateStr,
        dowLabel: _dowLabel(dateStr),
        sourceLabel: _formatSource(row),
        sections: _editSections,
        initialValues: initialValues,
        onSubmit: (payload) => widget.api.updateMeDailyMetric(dateStr, payload),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _selectedDate = dateStr;
        _notice = '$dateStr 일일 헬스 기록이 저장되었습니다.';
      });
      await _refreshAll(forceToday: false, clearNotice: false);
    }
  }

  Future<void> _openTargetsSheet({String? focusKey}) async {
    final metrics = _extractMetrics(_serverSummary);
    final avgs = _periodAverages(metrics);

    final updated = await showModalBottomSheet<Map<String, double>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MeTargetsSheet(
        selectedDays: _selectedDays,
        focusKey: focusKey,
        defs: _targetDefs,
        initialTargets: _targets,
        averages: avgs,
        onSubmit: (next) async {
          final res = await widget.api.updateMeHealthTargets(
            next,
            replace: true,
          );
          if (res['ok'] == true) {
            return (_parseTargetsMap(res['targets']), null);
          }
          return (null, _str(res['message']) ?? '목표 저장 실패');
        },
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _targets = updated;
        _notice = '지표별 목표 · 기준선이 저장되어 차트에 반영되었습니다.';
      });
    }
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = ChoaColors.accent(context);

    final metrics = _extractMetrics(_serverSummary);
    final chrono = _chronologicalMetrics(metrics);
    final workouts = _extractWorkouts(_serverSummary);
    final todayStr =
        _str(_serverSummary?['today']) ?? _str(_serverStatus?['today']);
    final garminConfigured =
        _serverStatus?['garminApiConfigured'] == true ||
            _serverSummary?['garminApiConfigured'] == true;
    final garminTodayLive = _serverSummary?['garminTodayLive'] == true;

    Map<String, dynamic>? selectedRow;
    if (_selectedDate != null) {
      for (final row in metrics) {
        if (_str(row['metric_date']) == _selectedDate) {
          selectedRow = row;
          break;
        }
      }
    }
    selectedRow ??= metrics.isNotEmpty ? metrics.first : null;
    final activeDate = _str(selectedRow?['metric_date']);

    return RefreshIndicator(
      onRefresh: () => _refreshAll(forceToday: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          _buildHeaderCard(
            context: context,
            cs: cs,
            isDark: isDark,
            accent: accent,
            garminConfigured: garminConfigured,
            garminTodayLive: garminTodayLive,
          ),
          if (_notice != null && _notice!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.18 : 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Text(
                _notice!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _buildPeriodKpiSection(
            context: context,
            cs: cs,
            isDark: isDark,
            accent: accent,
            metrics: metrics,
          ),
          if (selectedRow != null && chrono.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildDayDrilldownSection(
              context: context,
              cs: cs,
              isDark: isDark,
              accent: accent,
              chrono: chrono,
              selectedRow: selectedRow,
              todayStr: todayStr,
            ),
            const SizedBox(height: 16),
            _buildTrendChartsSection(
              context: context,
              cs: cs,
              isDark: isDark,
              accent: accent,
              chrono: chrono,
              activeDate: activeDate,
            ),
          ] else if (!_loading) ...[
            const SizedBox(height: 16),
            _buildEmptyStateCard(context, cs, garminConfigured),
          ],
          const SizedBox(height: 16),
          _buildWorkoutsSection(
            context: context,
            cs: cs,
            isDark: isDark,
            accent: accent,
            workouts: workouts,
          ),
          const SizedBox(height: 16),
          _buildDailyRecordsList(
            context: context,
            cs: cs,
            isDark: isDark,
            accent: accent,
            metrics: metrics,
            activeDate: activeDate,
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required bool garminConfigured,
    required bool garminTodayLive,
  }) {
    final theme = Theme.of(context);
    final dbConnected = _serverStatus?['dbConnected'] == true;
    final metricsCount = _asInt(_serverStatus?['metricsCount']) ?? 0;
    final workoutsCount = _asInt(_serverStatus?['workoutsCount']) ?? 0;
    final statusColor = garminConfigured && dbConnected
        ? ChoaColors.success(theme.brightness)
        : ChoaColors.warning(theme.brightness);
    final statusLabel = garminTodayLive
        ? '● 오늘 실시간'
        : (garminConfigured ? '● Garmin 연동됨' : '연결 확인 중');

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.watch_rounded, color: accent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Choa Me',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Garmin Personal API · 과거 DB $metricsCount일 · 운동 $workoutsCount건',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '새로고침',
                  onPressed:
                      _loading ? null : () => _refreshAll(forceToday: true),
                  icon: _loading
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded, size: 20),
                ),
                IconButton(
                  tooltip: '웹에서 열기',
                  onPressed: _openWebMe,
                  icon: const Icon(Icons.open_in_new_rounded, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 6,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: const [7, 14, 30, 90, 365].map((d) {
                      final active = _selectedDays == d;
                      return ChoiceChip(
                        label: Text(_mePeriodLabel(d)),
                        selected: active,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => _changePeriod(d),
                      );
                    }).toList(),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey<String>('me_open_targets_btn'),
                        onPressed: () => _openTargetsSheet(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 34),
                        ),
                        icon: const Icon(Icons.flag_rounded, size: 15),
                        label: const Text(
                          '목표 설정',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      if (garminConfigured)
                        FilledButton.icon(
                          onPressed: _syncingGarmin ? null : _syncGarminNow,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 34),
                          ),
                          icon: _syncingGarmin
                              ? const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 15),
                          label: Text(
                            _syncingGarmin ? '동기화 중...' : 'Garmin 동기화',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodKpiSection({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required List<Map<String, dynamic>> metrics,
  }) {
    final theme = Theme.of(context);
    final stepGoal = _effectiveStepGoal();
    final stepAvg = _avgOf(metrics.map((m) => _asDouble(m['steps'])));
    int goalDays = 0;
    int maxSteps = -1;
    for (final m in metrics) {
      final s = _asInt(m['steps']);
      if (s != null) {
        if (s > maxSteps) maxSteps = s;
        if (s >= stepGoal) goalDays++;
      }
    }

    final sleepGoalMin = _effectiveSleepGoalMin();
    final sleepAvg = _avgOf(metrics.map((m) => _asDouble(m['sleep_minutes'])));
    final sleepScoreAvg = _avgOf(
      metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['sleepScore'])),
    );

    final bbCurrent = _asInt(_findLatestMeta(metrics, 'bodyBatteryCurrent')) ??
        _asInt(_findLatestMeta(metrics, 'bodyBatteryHighest'));
    final bbHighAvg = _avgOf(
      metrics.map(
        (m) => _asDouble(_asMap(m['raw_meta'])?['bodyBatteryHighest']),
      ),
    );
    final bbLowAvg = _avgOf(
      metrics.map(
        (m) => _asDouble(_asMap(m['raw_meta'])?['bodyBatteryLowest']),
      ),
    );

    final stressAvg = _avgOf(
      metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['stressAvg'])),
    );
    int maxStress = -1;
    for (final m in metrics) {
      final v = _asInt(_asMap(m['raw_meta'])?['stressMax']);
      if (v != null && v > maxStress) maxStress = v;
    }

    final hrvAvg = _avgOf(
      metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['hrvMs'])),
    );
    final hrvStatus = _str(_findLatestMeta(metrics, 'hrvStatus'));

    final hrAvg = _avgOf(metrics.map((m) => _asDouble(m['resting_hr'])));
    int? latestHr;
    for (final m in metrics) {
      final v = _asInt(m['resting_hr']);
      if (v != null) {
        latestHr = v;
        break;
      }
    }

    final spo2Latest = _asDouble(_findLatestMeta(metrics, 'spo2Pct'));
    final spo2Avg = _avgOf(
      metrics.map((m) => _asDouble(_asMap(m['raw_meta'])?['spo2Pct'])),
    );

    final weightList = metrics
        .map((m) => _asDouble(m['weight_kg']))
        .whereType<double>()
        .toList();
    final latestWeight = weightList.isNotEmpty ? weightList.first : null;
    final targetWeight = _targets['weight'];
    String weightSub = 'kg';
    if (targetWeight != null && latestWeight != null) {
      final gap = latestWeight - targetWeight;
      final sign = gap > 0 ? '+' : '';
      weightSub =
          '목표 ${targetWeight.toStringAsFixed(1)}kg ($sign${gap.toStringAsFixed(1)})';
    } else if (targetWeight != null) {
      weightSub = '목표 ${targetWeight.toStringAsFixed(1)}kg';
    } else if (weightList.length >= 2) {
      final diff = weightList.first - weightList.last;
      final sign = diff > 0 ? '+' : '';
      weightSub = 'kg · 변화 $sign${diff.toStringAsFixed(1)}kg';
    }

    final items = [
      (
        '평균 걸음수',
        stepAvg != null ? _formatInt(stepAvg.round()) : '-',
        maxSteps >= 0
            ? '목표 ${_formatInt(stepGoal)} · 달성 $goalDays일'
            : '목표 ${_formatInt(stepGoal)}보',
        accent,
      ),
      (
        '평균 수면',
        sleepAvg != null ? _formatSleep(sleepAvg.round()) : '-',
        sleepScoreAvg != null
            ? '목표 ${(sleepGoalMin / 60).toStringAsFixed(1)}h · ${sleepScoreAvg.round()}점'
            : '목표 ${(sleepGoalMin / 60).toStringAsFixed(1)}시간',
        _deepColor,
      ),
      (
        'Body Battery',
        bbCurrent != null ? '$bbCurrent' : '-',
        _targets['bodyBattery'] != null
            ? '기준 ${_targets['bodyBattery']!.round()}점'
            : (bbHighAvg != null && bbLowAvg != null
                ? '평균 ${bbLowAvg.round()}~${bbHighAvg.round()}'
                : 'Garmin 회복 지수'),
        _bbTeal,
      ),
      (
        '평균 스트레스',
        stressAvg != null ? '${stressAvg.round()}' : '-',
        _targets['stress'] != null
            ? '기준 ${_targets['stress']!.round()} 이하'
            : (maxStress >= 0 ? '기간 최대 $maxStress / 100' : '0–100'),
        ChoaColors.warning(theme.brightness),
      ),
      (
        'HRV',
        hrvAvg != null ? '${hrvAvg.round()}ms' : '-',
        _targets['hrv'] != null
            ? '기준 ${_targets['hrv']!.round()}ms'
            : (hrvStatus ?? '기간 평균'),
        _remColor,
      ),
      (
        '안정시 심박',
        latestHr != null ? '${latestHr}bpm' : '-',
        _targets['restingHr'] != null
            ? '기준 ${_targets['restingHr']!.round()}bpm'
            : (hrAvg != null ? '기간 평균 ${hrAvg.round()}bpm' : 'bpm'),
        ChoaColors.danger(theme.brightness),
      ),
      (
        '혈중산소 SpO2',
        spo2Latest != null ? '${spo2Latest.toStringAsFixed(1)}%' : '-',
        _targets['spo2'] != null
            ? '기준 ${_targets['spo2']!.toStringAsFixed(1)}%'
            : (spo2Avg != null ? '평균 ${spo2Avg.toStringAsFixed(1)}%' : '%'),
        _lightColor,
      ),
      (
        '최근 체중',
        latestWeight != null ? latestWeight.toStringAsFixed(1) : '-',
        weightSub,
        cs.primary,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                '기간 요약 (최근 ${_mePeriodLabel(_selectedDays)})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${metrics.length}일 · 삼성 헬스 제외',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.05,
          ),
          itemBuilder: (context, i) {
            final item = items[i];
            return Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: item.$4,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      item.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      item.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildDayDrilldownSection({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required List<Map<String, dynamic>> chrono,
    required Map<String, dynamic> selectedRow,
    required String? todayStr,
  }) {
    final theme = Theme.of(context);
    final dateStr = _str(selectedRow['metric_date']) ?? '-';
    final meta = _asMap(selectedRow['raw_meta']) ?? const <String, dynamic>{};
    final isToday = dateStr == todayStr;
    final selectedIdx =
        chrono.indexWhere((m) => _str(m['metric_date']) == dateStr);

    final steps = _asInt(selectedRow['steps']);
    final stepGoal = _effectiveStepGoal(meta);
    final goalPct =
        steps != null && stepGoal > 0 ? ((steps / stepGoal) * 100).round() : 0;
    final activeKcal = _asInt(selectedRow['active_kcal']);
    final totalKcal = _asInt(meta['totalKcal']);
    final distKm = _asDouble(meta['distanceKm']);
    final floors = _asDouble(meta['floorsClimbed']);
    final modMin = _asInt(meta['intensityModerateMin']);
    final vigMin = _asInt(meta['intensityVigorousMin']);

    final bbCur = _asInt(meta['bodyBatteryCurrent']);
    final bbHigh = _asInt(meta['bodyBatteryHighest']);
    final bbLow = _asInt(meta['bodyBatteryLowest']);
    final bbChg = _asInt(meta['bodyBatteryCharged']);
    final bbDrn = _asInt(meta['bodyBatteryDrained']);
    final bbHeadline = bbCur ?? bbHigh;

    final stressAvg = _asInt(meta['stressAvg']);
    final stressMax = _asInt(meta['stressMax']);
    final hrvMs = _asDouble(meta['hrvMs']);
    final hrvStatus = _str(meta['hrvStatus']);

    final sleepMin = _asInt(selectedRow['sleep_minutes']);
    final sleepGoalMin = _effectiveSleepGoalMin();
    final sleepScore = _asInt(meta['sleepScore']);
    final deepMin = _asInt(meta['sleepDeepMin']) ?? 0;
    final lightMin = _asInt(meta['sleepLightMin']) ?? 0;
    final remMin = _asInt(meta['sleepRemMin']) ?? 0;
    final awakeMin = _asInt(meta['sleepAwakeMin']) ?? 0;
    final stageTotal = deepMin + lightMin + remMin + awakeMin;

    final syncTime = _formatKoreanTime(
      meta['liveToday'] == true
          ? _str(_serverSummary?['garminLastSyncedAt'])
          : (_str(selectedRow['updated_at']) ??
              _str(_serverSummary?['lastSyncedAt'])),
    );

    final vitalChips = <(String, String)>[];
    final rhr = _asInt(selectedRow['resting_hr']);
    if (rhr != null) vitalChips.add(('안정시 심박', '${rhr}bpm'));
    final avgHr = _asInt(selectedRow['avg_hr']);
    if (avgHr != null) vitalChips.add(('평균 심박', '${avgHr}bpm'));
    final minHr = _asInt(meta['minHr']);
    final maxHr = _asInt(meta['maxHr']);
    if (minHr != null && maxHr != null) {
      vitalChips.add(('심박 범위', '$minHr~$maxHr bpm'));
    }
    final hrvWeekly = _asDouble(meta['hrvWeeklyAvgMs']);
    if (hrvWeekly != null) {
      vitalChips.add(('HRV 주간', '${hrvWeekly.round()}ms'));
    }
    final spo2 = _asDouble(meta['spo2Pct']);
    if (spo2 != null) vitalChips.add(('SpO2', '${spo2.toStringAsFixed(1)}%'));
    final resp = _asDouble(meta['respiratoryRate']);
    if (resp != null) vitalChips.add(('호흡수', '${resp.toStringAsFixed(1)}/분'));
    final vo2 = _asDouble(meta['vo2Max']);
    if (vo2 != null) vitalChips.add(('VO2 Max', vo2.toStringAsFixed(1)));
    final fitAge = _asDouble(meta['fitnessAge']);
    if (fitAge != null) {
      vitalChips.add(('피트니스 나이', '${fitAge.toStringAsFixed(1)}세'));
    }
    final wt = _asDouble(selectedRow['weight_kg']);
    if (wt != null) vitalChips.add(('체중', '${wt.toStringAsFixed(1)}kg'));
    final bf = _asDouble(selectedRow['body_fat_pct']);
    if (bf != null) vitalChips.add(('체지방률', '${bf.toStringAsFixed(1)}%'));
    final bmi = _asDouble(meta['bmi']);
    if (bmi != null) vitalChips.add(('BMI', bmi.toStringAsFixed(1)));
    final muscle = _asDouble(meta['muscleMassKg']);
    if (muscle != null) vitalChips.add(('근육량', '${muscle.toStringAsFixed(1)}kg'));
    final water = _asDouble(meta['bodyWaterPct']);
    if (water != null) vitalChips.add(('체수분', '${water.toStringAsFixed(1)}%'));
    final hydr = _asDouble(meta['hydrationL']);
    if (hydr != null) vitalChips.add(('수분 섭취', '${hydr.toStringAsFixed(2)}L'));
    final notes = _str(meta['notes']);
    if (notes != null) vitalChips.add(('메모', notes));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '날짜별 상세',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _formatSource(selectedRow),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton.icon(
                    key: const ValueKey<String>('me_edit_selected_day_btn'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                    ),
                    onPressed: () => _openDailyEditSheet(selectedRow),
                    icon: const Icon(Icons.edit_rounded, size: 14),
                    label: const Text('수정', style: TextStyle(fontSize: 11.5)),
                  ),
                  IconButton(
                    tooltip: '이전 날짜',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: selectedIdx > 0
                        ? () => setState(
                              () => _selectedDate =
                                  _str(chrono[selectedIdx - 1]['metric_date']),
                            )
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  ),
                  Text(
                    '${_shortDate(dateStr)} (${_dowLabel(dateStr)})${isToday ? '·오늘' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  IconButton(
                    tooltip: '다음 날짜',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: selectedIdx >= 0 && selectedIdx < chrono.length - 1
                        ? () => setState(
                              () => _selectedDate =
                                  _str(chrono[selectedIdx + 1]['metric_date']),
                            )
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 80,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            reverse: true,
            itemCount: chrono.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, revIdx) {
              final row = chrono[chrono.length - 1 - revIdx];
              final d = _str(row['metric_date']) ?? '';
              final active = d == dateStr;
              final rowToday = d == todayStr;
              final rowSteps = _asInt(row['steps']);
              final sub = rowSteps != null
                  ? '${(rowSteps / 1000).toStringAsFixed(1)}k'
                  : '-';
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _selectedDate = d),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 66,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: active ? accent : cs.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active
                          ? accent
                          : (rowToday
                              ? accent.withValues(alpha: 0.55)
                              : cs.outlineVariant),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rowToday ? '오늘' : _dowLabel(d),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: active
                              ? Colors.white.withValues(alpha: 0.9)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _shortDate(d),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: active ? Colors.white : cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: active
                              ? Colors.white.withValues(alpha: 0.85)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        // Activity & Steps Detail Card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '활동 · 걸음수',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (syncTime.isNotEmpty)
                      Text(
                        syncTime,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    const SizedBox(width: 6),
                    _MiniPill(
                      label: steps != null ? '목표 $goalPct%' : '-',
                      color: goalPct >= 100
                          ? ChoaColors.success(theme.brightness)
                          : accent,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      steps != null ? '${_formatInt(steps)}보' : '-',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        [
                          if (activeKcal != null)
                            '활동 ${_formatInt(activeKcal)}kcal',
                          if (totalKcal != null && totalKcal != activeKcal)
                            '총 ${_formatInt(totalKcal)}kcal',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: accent,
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
                    value: (goalPct / 100).clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: accent.withValues(alpha: 0.15),
                    color: goalPct >= 100
                        ? ChoaColors.success(theme.brightness)
                        : accent,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _SubStatBox(
                      label: '이동거리',
                      value: distKm != null
                          ? '${distKm.toStringAsFixed(2)}km'
                          : '-',
                    ),
                    const SizedBox(width: 8),
                    _SubStatBox(
                      label: '오른 층수',
                      value: floors != null ? '${floors.round()}층' : '-',
                    ),
                    const SizedBox(width: 8),
                    _SubStatBox(
                      label: '활동 강도',
                      value: (modMin != null || vigMin != null)
                          ? '중${modMin ?? 0}·고${vigMin ?? 0}분'
                          : '-',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Recovery Card: Body Battery + Stress + HRV
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '회복 · Body Battery & 스트레스',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MiniPill(
                      label: hrvMs != null
                          ? 'HRV ${hrvMs.round()}ms${hrvStatus != null ? ' · $hrvStatus' : ''}'
                          : 'HRV -',
                      color: _remColor,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Body Battery',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      bbHeadline != null ? '$bbHeadline / 100' : '-',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _BodyBatteryBar(
                  lowest: bbLow,
                  highest: bbHigh,
                  current: bbCur,
                  accent: accent,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (bbLow != null) '최저 $bbLow',
                    if (bbHigh != null) '최고 $bbHigh',
                    if (bbChg != null) '충전 +$bbChg',
                    if (bbDrn != null) '소모 -$bbDrn',
                  ].join(' · ').ifEmpty('Body Battery 데이터 없음'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '스트레스',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      stressAvg != null
                          ? '평균 $stressAvg (${stressAvg >= 60 ? '높음' : stressAvg >= 35 ? '보통' : '낮음'})'
                          : '-',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: stressAvg != null
                        ? (stressAvg / 100).clamp(0.0, 1.0)
                        : 0,
                    minHeight: 8,
                    backgroundColor: cs.surfaceContainerHighest,
                    color: stressAvg == null
                        ? cs.outline
                        : (stressAvg >= 60
                            ? ChoaColors.danger(theme.brightness)
                            : stressAvg >= 35
                                ? ChoaColors.warning(theme.brightness)
                                : ChoaColors.success(theme.brightness)),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  stressMax != null ? '최대 $stressMax / 100' : '스트레스 데이터 없음',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Sleep Stages Card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '수면 단계 분석',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _MiniPill(
                      label: sleepScore != null ? '점수 $sleepScore점' : '점수 -',
                      color: (sleepScore ?? 0) >= 75
                          ? ChoaColors.success(theme.brightness)
                          : _deepColor,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _formatSleep(sleepMin),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (sleepMin != null)
                      Text(
                        sleepMin >= sleepGoalMin
                            ? '목표 ${(sleepGoalMin / 60).toStringAsFixed(1)}시간 달성'
                            : '목표 대비 -${sleepGoalMin - sleepMin}분',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 11,
                    child: stageTotal > 0
                        ? Row(
                            children: [
                              if (deepMin > 0)
                                Expanded(
                                  flex: deepMin,
                                  child: Container(color: _deepColor),
                                ),
                              if (lightMin > 0)
                                Expanded(
                                  flex: lightMin,
                                  child: Container(color: _lightColor),
                                ),
                              if (remMin > 0)
                                Expanded(
                                  flex: remMin,
                                  child: Container(color: _remColor),
                                ),
                              if (awakeMin > 0)
                                Expanded(
                                  flex: awakeMin,
                                  child: Container(color: _awakeColor),
                                ),
                            ],
                          )
                        : Container(
                            color: sleepMin != null && sleepMin > 0
                                ? _lightColor
                                : cs.surfaceContainerHighest,
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                if (stageTotal > 0)
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _LegendDot(
                        color: _deepColor,
                        text:
                            '깊은 $deepMin분 (${((deepMin / stageTotal) * 100).round()}%)',
                      ),
                      _LegendDot(
                        color: _lightColor,
                        text:
                            '얕은 $lightMin분 (${((lightMin / stageTotal) * 100).round()}%)',
                      ),
                      _LegendDot(
                        color: _remColor,
                        text:
                            'REM $remMin분 (${((remMin / stageTotal) * 100).round()}%)',
                      ),
                      _LegendDot(
                        color: _awakeColor,
                        text:
                            '깸 $awakeMin분 (${((awakeMin / stageTotal) * 100).round()}%)',
                      ),
                    ],
                  )
                else
                  Text(
                    sleepMin != null && sleepMin > 0
                        ? '총 수면 $sleepMin분 (단계 상세 없음)'
                        : '수면 기록이 없습니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (vitalChips.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: vitalChips
                .map(
                  (c) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${c.$1} ',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          TextSpan(
                            text: c.$2,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildTrendChartsSection({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required List<Map<String, dynamic>> chrono,
    required String? activeDate,
  }) {
    final theme = Theme.of(context);
    final successColor = ChoaColors.success(theme.brightness);
    final warnColor = ChoaColors.warning(theme.brightness);
    final dangerColor = ChoaColors.danger(theme.brightness);

    // Steps data
    final stepGoal = _effectiveStepGoal();
    final stepValues = chrono.map((m) => _asDouble(m['steps'])).toList();
    final stepAvg = _avgOf(stepValues);

    // Sleep data
    final sleepGoalMin = _effectiveSleepGoalMin();
    final sleepTotals =
        chrono.map((m) => _asDouble(m['sleep_minutes'])).toList();
    final sleepAvg = _avgOf(sleepTotals);

    // Recovery metric config
    late final String metricTargetKey;
    late final String metricTitle;
    late final String metricUnit;
    late final Color metricColor;
    double? fixedMin;
    double? fixedMax;
    int decimals = 0;
    final List<double?> primaryVals = [];
    final List<double?> lowVals = [];
    final List<double?> highVals = [];

    switch (_selectedMetric) {
      case _TrendMetric.bodyBattery:
        metricTargetKey = 'bodyBattery';
        metricTitle = 'Body Battery 추세';
        metricUnit = '';
        metricColor = _bbTeal;
        fixedMin = 0;
        fixedMax = 100;
        for (final m in chrono) {
          final meta = _asMap(m['raw_meta']);
          primaryVals.add(
            _asDouble(meta?['bodyBatteryCurrent']) ??
                _asDouble(meta?['bodyBatteryHighest']),
          );
          lowVals.add(_asDouble(meta?['bodyBatteryLowest']));
          highVals.add(_asDouble(meta?['bodyBatteryHighest']));
        }
      case _TrendMetric.stress:
        metricTargetKey = 'stress';
        metricTitle = '평균 스트레스 추세';
        metricUnit = '';
        metricColor = warnColor;
        fixedMin = 0;
        fixedMax = 100;
        for (final m in chrono) {
          final meta = _asMap(m['raw_meta']);
          primaryVals.add(_asDouble(meta?['stressAvg']));
          lowVals.add(null);
          highVals.add(_asDouble(meta?['stressMax']));
        }
      case _TrendMetric.hrv:
        metricTargetKey = 'hrv';
        metricTitle = 'HRV (심박변이도) 추세';
        metricUnit = 'ms';
        metricColor = _remColor;
        for (final m in chrono) {
          primaryVals.add(_asDouble(_asMap(m['raw_meta'])?['hrvMs']));
          lowVals.add(null);
          highVals.add(null);
        }
      case _TrendMetric.restingHr:
        metricTargetKey = 'restingHr';
        metricTitle = '안정시 심박 추세';
        metricUnit = 'bpm';
        metricColor = dangerColor;
        for (final m in chrono) {
          primaryVals.add(_asDouble(m['resting_hr']));
          lowVals.add(null);
          highVals.add(null);
        }
      case _TrendMetric.weight:
        metricTargetKey = 'weight';
        metricTitle = '체중 추세';
        metricUnit = 'kg';
        metricColor = accent;
        decimals = 1;
        for (final m in chrono) {
          primaryVals.add(_asDouble(m['weight_kg']));
          lowVals.add(null);
          highVals.add(null);
        }
    }

    final metricTarget = _targets[metricTargetKey];
    final targetFormatted = metricTarget != null
        ? '${metricTarget.toStringAsFixed(decimals)}$metricUnit'
        : null;

    final validPrimary = primaryVals.whereType<double>().toList();
    String recoverySummary = targetFormatted != null
        ? '목표 $targetFormatted · 기록 없음'
        : '기록 없음';
    if (validPrimary.isNotEmpty) {
      final mn = validPrimary.reduce(math.min);
      final mx = validPrimary.reduce(math.max);
      final av = validPrimary.reduce((a, b) => a + b) / validPrimary.length;
      recoverySummary =
          '최저 ${mn.toStringAsFixed(decimals)}$metricUnit · 평균 ${av.toStringAsFixed(decimals)}$metricUnit · 최고 ${mx.toStringAsFixed(decimals)}$metricUnit${targetFormatted != null ? ' · 목표 $targetFormatted' : ''}';
    }

    final dates = chrono.map((m) => _str(m['metric_date']) ?? '').toList();
    final selectedIdx =
        activeDate != null ? dates.indexOf(activeDate) : dates.length - 1;

    void handleTapIndex(int idx) {
      if (idx >= 0 && idx < dates.length) {
        setState(() => _selectedDate = dates[idx]);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                '추세 분석 (최근 ${_mePeriodLabel(_selectedDays)})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '차트별 목표선 설정 가능',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 1. Steps Bar Chart
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        '걸음수 추세',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MiniPill(
                            label: stepAvg != null
                                ? '평균 ${_formatInt(stepAvg.round())}보'
                                : '-',
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          _TargetPillButton(
                            label: '목표 ${_formatInt(stepGoal)}',
                            active: _targets.containsKey('steps'),
                            color: successColor,
                            onTap: () => _openTargetsSheet(focusKey: 'steps'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _InteractiveChartBox(
                  height: 168,
                  count: chrono.length,
                  onTapIndex: handleTapIndex,
                  painter: _StepsBarPainter(
                    dates: dates.map(_shortDate).toList(),
                    values: stepValues,
                    selectedIndex: selectedIdx,
                    goalValue: stepGoal.toDouble(),
                    goalLabel: '목표 ${_formatInt(stepGoal)}',
                    barColor: accent,
                    goalColor: successColor,
                    gridColor: cs.outlineVariant,
                    labelColor: cs.onSurfaceVariant,
                    textColor: cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // 2. Sleep Stages Stacked Bar Chart
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        '수면 시간 · 단계 추세',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MiniPill(
                            label: sleepAvg != null
                                ? '평균 ${_formatSleep(sleepAvg.round())}'
                                : '-',
                            color: _deepColor,
                          ),
                          const SizedBox(width: 6),
                          _TargetPillButton(
                            label:
                                '목표 ${(sleepGoalMin / 60).toStringAsFixed(1)}h',
                            active: _targets.containsKey('sleepMinutes'),
                            color: successColor,
                            onTap: () =>
                                _openTargetsSheet(focusKey: 'sleepMinutes'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _InteractiveChartBox(
                  height: 168,
                  count: chrono.length,
                  onTapIndex: handleTapIndex,
                  painter: _SleepStackedPainter(
                    dates: dates.map(_shortDate).toList(),
                    totals: sleepTotals,
                    deeps: chrono
                        .map(
                          (m) =>
                              _asDouble(_asMap(m['raw_meta'])?['sleepDeepMin']) ??
                              0,
                        )
                        .toList(),
                    lights: chrono
                        .map(
                          (m) =>
                              _asDouble(
                                _asMap(m['raw_meta'])?['sleepLightMin'],
                              ) ??
                              0,
                        )
                        .toList(),
                    rems: chrono
                        .map(
                          (m) =>
                              _asDouble(_asMap(m['raw_meta'])?['sleepRemMin']) ??
                              0,
                        )
                        .toList(),
                    selectedIndex: selectedIdx,
                    goalMinutes: sleepGoalMin.toDouble(),
                    goalColor: successColor,
                    gridColor: cs.outlineVariant,
                    labelColor: cs.onSurfaceVariant,
                    textColor: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  children: [
                    const _LegendDot(color: _deepColor, text: '깊은'),
                    const _LegendDot(color: _lightColor, text: '얕은'),
                    const _LegendDot(color: _remColor, text: 'REM'),
                    _LegendDot(
                      color: successColor,
                      text: '${(sleepGoalMin / 60).toStringAsFixed(1)}시간 기준',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // 3. Switchable Recovery & Vitals Line Chart
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        metricTitle,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _TargetPillButton(
                        key: const ValueKey<String>('me_recovery_target_btn'),
                        label: targetFormatted != null
                            ? '목표 $targetFormatted'
                            : '기준선 설정',
                        active: targetFormatted != null,
                        color: successColor,
                        onTap: () =>
                            _openTargetsSheet(focusKey: metricTargetKey),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  recoverySummary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      (_TrendMetric.bodyBattery, 'Body Battery'),
                      (_TrendMetric.stress, '스트레스'),
                      (_TrendMetric.hrv, 'HRV'),
                      (_TrendMetric.restingHr, '안정시 심박'),
                      (_TrendMetric.weight, '체중'),
                    ].map((opt) {
                      final selected = _selectedMetric == opt.$1;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            opt.$2,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setState(() => _selectedMetric = opt.$1),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 10),
                if (validPrimary.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        '$metricTitle 데이터가 없습니다.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  _InteractiveChartBox(
                    height: 176,
                    count: chrono.length,
                    onTapIndex: handleTapIndex,
                    painter: _RecoveryLinePainter(
                      dates: dates.map(_shortDate).toList(),
                      values: primaryVals,
                      lows: lowVals,
                      highs: highVals,
                      showRangeBars:
                          _selectedMetric == _TrendMetric.bodyBattery,
                      showHighDots: _selectedMetric == _TrendMetric.stress,
                      selectedIndex: selectedIdx,
                      targetValue: metricTarget,
                      targetLabel: targetFormatted != null
                          ? '목표 $targetFormatted'
                          : null,
                      targetColor: successColor,
                      lineColor: metricColor,
                      highDotColor: dangerColor,
                      surfaceColor: cs.surface,
                      gridColor: cs.outlineVariant,
                      labelColor: cs.onSurfaceVariant,
                      textColor: cs.onSurface,
                      fixedMin: fixedMin,
                      fixedMax: fixedMax,
                      decimals: decimals,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyStateCard(
    BuildContext context,
    ColorScheme cs,
    bool garminConfigured,
  ) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.watch_off_rounded, size: 36, color: cs.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              garminConfigured
                  ? '동기화된 Garmin 헬스 데이터가 아직 없습니다.'
                  : '서버에 Garmin Personal API 키가 설정되지 않았습니다.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (garminConfigured) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _syncingGarmin ? null : _syncGarminNow,
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('지금 Garmin 동기화'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWorkoutsSection({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required List<Map<String, dynamic>> workouts,
  }) {
    final theme = Theme.of(context);
    final stats = _asMap(_serverSummary?['stats']);
    final totalMin = _asInt(stats?['workoutTotalMinutes']) ??
        workouts.fold<int>(
          0,
          (s, w) => s + (_asInt(w['duration_minutes']) ?? 0),
        );
    final totalKm = _asDouble(stats?['workoutTotalDistanceKm']) ??
        workouts.fold<double>(
          0,
          (s, w) => s + (_asDouble(w['distance_km']) ?? 0),
        );
    final totalKcal = _asInt(stats?['workoutTotalCaloriesKcal']) ??
        workouts.fold<int>(
          0,
          (s, w) => s + (_asInt(w['calories_kcal']) ?? 0),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '최근 운동 기록',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  '${workouts.length}건',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (workouts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      '총 ${workouts.length}회',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    Text(
                      '${_formatInt(totalMin)}분',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    Text(
                      '${totalKm.toStringAsFixed(1)} km',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    Text(
                      '${_formatInt(totalKcal)} kcal',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ...workouts.take(12).map((w) {
                final dur = _asInt(w['duration_minutes']) ?? 0;
                final km = _asDouble(w['distance_km']);
                final kcal = _asInt(w['calories_kcal']);
                final avgHr = _asInt(w['avg_hr']);
                final notes = _str(w['notes']);
                final sub = [
                  '$dur분',
                  if (km != null) '${km.toStringAsFixed(2)}km',
                  if (kcal != null) '${kcal}kcal',
                  if (avgHr != null) '평균 ${avgHr}bpm',
                  ?notes,
                ].join(' · ');
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _str(w['title']) ?? '운동',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              sub,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MiniPill(label: 'Garmin', color: accent),
                    ],
                  ),
                );
              }),
            ] else ...[
              const SizedBox(height: 12),
              Center(
                child: Text(
                  '등록된 운동 기록이 없습니다.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDailyRecordsList({
    required BuildContext context,
    required ColorScheme cs,
    required bool isDark,
    required Color accent,
    required List<Map<String, dynamic>> metrics,
    required String? activeDate,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text(
                    '일별 헬스 기록',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${metrics.length}건 · 탭하여 상세/수정',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (metrics.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    '일별 헬스 데이터가 없습니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              ...metrics.map((m) {
                final d = _str(m['metric_date']) ?? '';
                final meta = _asMap(m['raw_meta']) ?? const <String, dynamic>{};
                final selected = d == activeDate;
                final steps = _asInt(m['steps']);
                final sleepMin = _asInt(m['sleep_minutes']);
                final sleepScore = _asInt(meta['sleepScore']);
                final rhr = _asInt(m['resting_hr']);
                final bb = _asInt(meta['bodyBatteryCurrent']) ??
                    _asInt(meta['bodyBatteryHighest']);
                final stress = _asInt(meta['stressAvg']);
                final hrv = _asDouble(meta['hrvMs']);
                final wt = _asDouble(m['weight_kg']);
                final parts = [
                  '걸음 ${_formatInt(steps)}',
                  if (sleepMin != null)
                    '수면 ${_formatSleep(sleepMin)}${sleepScore != null ? '($sleepScore점)' : ''}',
                  if (rhr != null) '심박 ${rhr}bpm',
                  if (bb != null) 'BB $bb',
                  if (stress != null) '스트레스 $stress',
                  if (hrv != null) 'HRV ${hrv.round()}ms',
                  if (wt != null) '${wt.toStringAsFixed(1)}kg',
                ].join(' · ');

                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    key: ValueKey<String>('me_daily_row_$d'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      setState(() => _selectedDate = d);
                      _openDailyEditSheet(m);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: isDark ? 0.2 : 0.1)
                            : cs.surfaceContainerHighest.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? accent : Colors.transparent,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$d (${_dowLabel(d)})',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  parts,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _MiniPill(label: _formatSource(m), color: accent),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_outlined,
                            size: 15,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// ---- Reusable Dashboard Micro-Widgets & Chart Painters ----

extension _StringEmptyFallback on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _TargetPillButton extends StatelessWidget {
  const _TargetPillButton({
    super.key,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = active ? color : ChoaColors.accent(context);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.flag_rounded, size: 11, color: accent),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubStatBox extends StatelessWidget {
  const _SubStatBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 1),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.text});

  final Color color;
  final String text;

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
          text,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _BodyBatteryBar extends StatelessWidget {
  const _BodyBatteryBar({
    required this.lowest,
    required this.highest,
    required this.current,
    required this.accent,
  });

  final int? lowest;
  final int? highest;
  final int? current;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final lo = (lowest ?? 0).clamp(0, 100) / 100.0;
        final hi = (highest ?? current ?? 0).clamp(0, 100) / 100.0;
        final left = math.min(lo, hi) * w;
        final barW = math.max(6.0, (hi - lo).abs() * w);
        final curX =
            current != null ? (current!.clamp(0, 100) / 100.0) * w : null;

        return SizedBox(
          height: 14,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 9,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              if (highest != null || current != null)
                Positioned(
                  left: left.clamp(0, math.max(0, w - barW)),
                  width: barW.clamp(0, w),
                  child: Container(
                    height: 9,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF42A5F5), Color(0xFF26A69A)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              if (curX != null)
                Positioned(
                  left: (curX - 7).clamp(0, math.max(0, w - 14)),
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: cs.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 3),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InteractiveChartBox extends StatelessWidget {
  const _InteractiveChartBox({
    required this.height,
    required this.count,
    required this.onTapIndex,
    required this.painter,
  });

  final double height;
  final int count;
  final ValueChanged<int> onTapIndex;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalW = constraints.maxWidth;
        const leftPad = 36.0;
        const rightPad = 8.0;
        final plotW = math.max(1.0, totalW - leftPad - rightPad);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            if (count <= 0) return;
            final relX = (details.localPosition.dx - leftPad).clamp(0.0, plotW);
            final idx = ((relX / plotW) * count).floor().clamp(0, count - 1);
            onTapIndex(idx);
          },
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: CustomPaint(painter: painter),
          ),
        );
      },
    );
  }
}

void _drawText(
  Canvas canvas,
  String text,
  Offset offset,
  TextStyle style, {
  TextAlign align = TextAlign.center,
}) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout();
  double dx = offset.dx;
  if (align == TextAlign.center) {
    dx -= tp.width / 2;
  } else if (align == TextAlign.right) {
    dx -= tp.width;
  }
  tp.paint(canvas, Offset(dx, offset.dy - tp.height / 2));
}

void _drawDashedLine(
  Canvas canvas,
  Offset p1,
  Offset p2,
  Paint paint, {
  double dash = 4,
  double gap = 3,
}) {
  final total = (p2 - p1).distance;
  if (total <= 0) return;
  final dir = (p2 - p1) / total;
  double pos = 0;
  while (pos < total) {
    final end = math.min(pos + dash, total);
    canvas.drawLine(p1 + dir * pos, p1 + dir * end, paint);
    pos += dash + gap;
  }
}

class _StepsBarPainter extends CustomPainter {
  _StepsBarPainter({
    required this.dates,
    required this.values,
    required this.selectedIndex,
    required this.goalValue,
    required this.goalLabel,
    required this.barColor,
    required this.goalColor,
    required this.gridColor,
    required this.labelColor,
    required this.textColor,
  });

  final List<String> dates;
  final List<double?> values;
  final int selectedIndex;
  final double goalValue;
  final String goalLabel;
  final Color barColor;
  final Color goalColor;
  final Color gridColor;
  final Color labelColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 8.0;
    const topPad = 18.0;
    const bottomPad = 22.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    if (plotW <= 0 || plotH <= 0 || values.isEmpty) return;

    final maxData = values
        .whereType<double>()
        .fold<double>(0, (mx, v) => v > mx ? v : mx);
    final yMax =
        math.max(goalValue * 1.15, (maxData * 1.15 / 2000).ceil() * 2000.0);
    double yFor(double v) => topPad + plotH - (v.clamp(0, yMax) / yMax) * plotH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.9;
    final axisStyle = TextStyle(fontSize: 9.5, color: labelColor);

    for (final tick in [0.0, yMax / 2, yMax]) {
      final y = yFor(tick);
      _drawDashedLine(
        canvas,
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
        dash: 3,
        gap: 3,
      );
      final lbl = tick >= 1000 ? '${(tick / 1000).round()}k' : '${tick.round()}';
      _drawText(
        canvas,
        lbl,
        Offset(leftPad - 5, y),
        axisStyle,
        align: TextAlign.right,
      );
    }

    final n = values.length;
    final slotW = plotW / n;
    final barW = (slotW * 0.64).clamp(1.5, 22.0);
    final stride = _meChartStride(n);

    for (var i = 0; i < n; i++) {
      final cx = leftPad + slotW * i + slotW / 2;
      final v = values[i] ?? 0;
      final selected = i == selectedIndex;
      final yTop = yFor(v);
      final h = math.max(v > 0 ? 2.5 : 0.0, topPad + plotH - yTop);

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - barW / 2, yTop, barW, h),
        Radius.circular(barW >= 5.0 ? 3.5 : 1.0),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = (v >= goalValue ? goalColor : barColor)
              .withValues(alpha: selected ? 1.0 : 0.72),
      );
      if (selected && v > 0) {
        canvas.drawRRect(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = textColor,
        );
        _drawText(
          canvas,
          '${(v / 1000).toStringAsFixed(1)}k',
          Offset(cx, math.max(8, yTop - 8)),
          TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        );
      }
      if (i % stride == 0 || i == n - 1 || selected) {
        _drawText(
          canvas,
          dates[i],
          Offset(cx, size.height - 8),
          TextStyle(
            fontSize: 9.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? barColor : labelColor,
          ),
        );
      }
    }

    final goalY = yFor(goalValue);
    _drawDashedLine(
      canvas,
      Offset(leftPad, goalY),
      Offset(size.width - rightPad, goalY),
      Paint()
        ..color = goalColor
        ..strokeWidth = 1.4,
      dash: 5,
      gap: 3,
    );
    _drawText(
      canvas,
      goalLabel,
      Offset(size.width - rightPad - 2, math.max(9, goalY - 8)),
      TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: goalColor),
      align: TextAlign.right,
    );
  }

  @override
  bool shouldRepaint(covariant _StepsBarPainter oldDelegate) => true;
}

class _SleepStackedPainter extends CustomPainter {
  _SleepStackedPainter({
    required this.dates,
    required this.totals,
    required this.deeps,
    required this.lights,
    required this.rems,
    required this.selectedIndex,
    required this.goalMinutes,
    required this.goalColor,
    required this.gridColor,
    required this.labelColor,
    required this.textColor,
  });

  final List<String> dates;
  final List<double?> totals;
  final List<double> deeps;
  final List<double> lights;
  final List<double> rems;
  final int selectedIndex;
  final double goalMinutes;
  final Color goalColor;
  final Color gridColor;
  final Color labelColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 8.0;
    const topPad = 18.0;
    const bottomPad = 22.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    if (plotW <= 0 || plotH <= 0 || totals.isEmpty) return;

    final maxMin = totals
        .whereType<double>()
        .fold<double>(0, (mx, v) => v > mx ? v : mx);
    final yMax = math.max(
      540.0,
      ((math.max(maxMin, goalMinutes) + 45) / 60).ceil() * 60.0,
    );
    double yFor(double min) =>
        topPad + plotH - (min.clamp(0, yMax) / yMax) * plotH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.9;
    final axisStyle = TextStyle(fontSize: 9.5, color: labelColor);
    for (final tick in [0.0, 240.0, 420.0, yMax]) {
      final y = yFor(tick);
      _drawDashedLine(
        canvas,
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
        dash: 3,
        gap: 3,
      );
      _drawText(
        canvas,
        '${(tick / 60).round()}h',
        Offset(leftPad - 5, y),
        axisStyle,
        align: TextAlign.right,
      );
    }

    final n = totals.length;
    final slotW = plotW / n;
    final barW = (slotW * 0.64).clamp(1.5, 22.0);
    final stride = _meChartStride(n);
    final baseY = topPad + plotH;

    for (var i = 0; i < n; i++) {
      final cx = leftPad + slotW * i + slotW / 2;
      final x = cx - barW / 2;
      final total = totals[i] ?? 0;
      final selected = i == selectedIndex;
      final alpha = selected ? 1.0 : 0.8;
      final stageSum = deeps[i] + lights[i] + rems[i];
      double topY = yFor(total);

      if (stageSum > 0) {
        final scale = total > 0 ? total / stageSum : 1.0;
        final dH = ((deeps[i] * scale) / yMax) * plotH;
        final lH = ((lights[i] * scale) / yMax) * plotH;
        final rH = ((rems[i] * scale) / yMax) * plotH;
        final yDeep = baseY - dH;
        final yLight = yDeep - lH;
        final yRem = yLight - rH;
        topY = yRem;
        if (dH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, yDeep, barW, dH),
            Paint()..color = const Color(0xFF3949AB).withValues(alpha: alpha),
          );
        }
        if (lH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, yLight, barW, lH),
            Paint()..color = const Color(0xFF42A5F5).withValues(alpha: alpha),
          );
        }
        if (rH > 0) {
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x, yRem, barW, rH),
              topLeft: Radius.circular(barW >= 5.0 ? 3 : 1),
              topRight: Radius.circular(barW >= 5.0 ? 3 : 1),
            ),
            Paint()..color = const Color(0xFFAB47BC).withValues(alpha: alpha),
          );
        }
      } else if (total > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, topY, barW, baseY - topY),
            Radius.circular(barW >= 5.0 ? 3.5 : 1.0),
          ),
          Paint()..color = const Color(0xFF42A5F5).withValues(alpha: alpha),
        );
      }

      if (selected && total > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, topY, barW, baseY - topY),
            Radius.circular(barW >= 5.0 ? 3.5 : 1.0),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = textColor,
        );
        _drawText(
          canvas,
          '${(total / 60).toStringAsFixed(1)}h',
          Offset(cx, math.max(8, topY - 8)),
          TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        );
      }

      if (i % stride == 0 || i == n - 1 || selected) {
        _drawText(
          canvas,
          dates[i],
          Offset(cx, size.height - 8),
          TextStyle(
            fontSize: 9.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? const Color(0xFF3949AB) : labelColor,
          ),
        );
      }
    }

    final goalY = yFor(goalMinutes);
    _drawDashedLine(
      canvas,
      Offset(leftPad, goalY),
      Offset(size.width - rightPad, goalY),
      Paint()
        ..color = goalColor
        ..strokeWidth = 1.4,
      dash: 5,
      gap: 3,
    );
    _drawText(
      canvas,
      '목표 ${(goalMinutes / 60).toStringAsFixed(1)}h',
      Offset(size.width - rightPad - 2, math.max(9, goalY - 8)),
      TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: goalColor),
      align: TextAlign.right,
    );
  }

  @override
  bool shouldRepaint(covariant _SleepStackedPainter oldDelegate) => true;
}

class _RecoveryLinePainter extends CustomPainter {
  _RecoveryLinePainter({
    required this.dates,
    required this.values,
    required this.lows,
    required this.highs,
    required this.showRangeBars,
    required this.showHighDots,
    required this.selectedIndex,
    required this.lineColor,
    required this.highDotColor,
    required this.surfaceColor,
    required this.gridColor,
    required this.labelColor,
    required this.textColor,
    this.targetValue,
    this.targetLabel,
    this.targetColor,
    this.fixedMin,
    this.fixedMax,
    this.decimals = 0,
  });

  final List<String> dates;
  final List<double?> values;
  final List<double?> lows;
  final List<double?> highs;
  final bool showRangeBars;
  final bool showHighDots;
  final int selectedIndex;
  final Color lineColor;
  final Color highDotColor;
  final Color surfaceColor;
  final Color gridColor;
  final Color labelColor;
  final Color textColor;
  final double? targetValue;
  final String? targetLabel;
  final Color? targetColor;
  final double? fixedMin;
  final double? fixedMax;
  final int decimals;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 12.0;
    const topPad = 20.0;
    const bottomPad = 22.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    final valid = values.whereType<double>().toList();
    if (plotW <= 0 || plotH <= 0 || valid.isEmpty) return;

    final domain = targetValue != null ? [...valid, targetValue!] : valid;
    final mn = domain.reduce(math.min);
    final mx = domain.reduce(math.max);
    final span = math.max(1.5, (mx - mn) * 0.22);
    double yMin = fixedMin ?? (mn - span).floorToDouble();
    double yMax = fixedMax ?? (mx + span).ceilToDouble();
    if (yMax <= yMin) {
      yMin -= 5;
      yMax += 5;
    }

    final n = values.length;
    double xFor(int idx) =>
        n == 1 ? leftPad + plotW / 2 : leftPad + (idx / (n - 1)) * plotW;
    double yFor(double v) =>
        topPad + plotH - ((v - yMin) / (yMax - yMin)).clamp(0.0, 1.0) * plotH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.9;
    final axisStyle = TextStyle(fontSize: 9.5, color: labelColor);
    for (final tick in [yMin, (yMin + yMax) / 2, yMax]) {
      final y = yFor(tick);
      _drawDashedLine(
        canvas,
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
        dash: 3,
        gap: 3,
      );
      _drawText(
        canvas,
        tick.toStringAsFixed(decimals),
        Offset(leftPad - 5, y),
        axisStyle,
        align: TextAlign.right,
      );
    }

    final pts = <(int, Offset, double)>[];
    for (var i = 0; i < n; i++) {
      final v = values[i];
      if (v != null) {
        pts.add((i, Offset(xFor(i), yFor(v)), v));
      }
    }

    if (pts.length >= 2) {
      final linePath = Path()..moveTo(pts.first.$2.dx, pts.first.$2.dy);
      for (var i = 1; i < pts.length; i++) {
        linePath.lineTo(pts[i].$2.dx, pts[i].$2.dy);
      }
      final areaPath = Path.from(linePath)
        ..lineTo(pts.last.$2.dx, topPad + plotH)
        ..lineTo(pts.first.$2.dx, topPad + plotH)
        ..close();
      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              lineColor.withValues(alpha: 0.24),
              lineColor.withValues(alpha: 0.02),
            ],
          ).createShader(Rect.fromLTWH(leftPad, topPad, plotW, plotH)),
      );

      if (showRangeBars) {
        final rangePaint = Paint()
          ..color = lineColor.withValues(alpha: 0.28)
          ..strokeWidth = n > 45 ? 2.5 : 6
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < n; i++) {
          final lo = lows[i];
          final hi = highs[i];
          if (lo != null && hi != null) {
            final cx = xFor(i);
            canvas.drawLine(
              Offset(cx, yFor(hi)),
              Offset(cx, yFor(lo)),
              rangePaint,
            );
          }
        }
      }

      canvas.drawPath(
        linePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = lineColor,
      );
    }

    if (targetValue != null && targetColor != null) {
      final ty = yFor(targetValue!);
      _drawDashedLine(
        canvas,
        Offset(leftPad, ty),
        Offset(size.width - rightPad, ty),
        Paint()
          ..color = targetColor!
          ..strokeWidth = 1.5,
        dash: 5,
        gap: 3,
      );
      if (targetLabel != null) {
        _drawText(
          canvas,
          targetLabel!,
          Offset(size.width - rightPad - 2, math.max(9, ty - 8)),
          TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: targetColor!,
          ),
          align: TextAlign.right,
        );
      }
    }

    if (showHighDots) {
      final dotPaint = Paint()..color = highDotColor.withValues(alpha: 0.65);
      for (var i = 0; i < n; i++) {
        final hi = highs[i];
        if (hi != null) {
          canvas.drawCircle(
            Offset(xFor(i), yFor(hi)),
            n > 45 ? 1.5 : 2.5,
            dotPaint,
          );
        }
      }
    }

    final stride = _meChartStride(n);
    for (var i = 0; i < n; i++) {
      final cx = xFor(i);
      final selected = i == selectedIndex;
      if (i % stride == 0 || i == n - 1 || selected) {
        _drawText(
          canvas,
          dates[i],
          Offset(cx, size.height - 8),
          TextStyle(
            fontSize: 9.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? lineColor : labelColor,
          ),
        );
      }
    }

    for (final p in pts) {
      final selected = p.$1 == selectedIndex;
      if (selected) {
        _drawDashedLine(
          canvas,
          Offset(p.$2.dx, topPad),
          Offset(p.$2.dx, topPad + plotH),
          Paint()
            ..color = lineColor.withValues(alpha: 0.5)
            ..strokeWidth = 1,
          dash: 3,
          gap: 3,
        );
      }
      canvas.drawCircle(
        p.$2,
        selected ? 5.0 : 3.2,
        Paint()..color = selected ? surfaceColor : lineColor,
      );
      if (selected) {
        canvas.drawCircle(
          p.$2,
          5.0,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..color = lineColor,
        );
        _drawText(
          canvas,
          p.$3.toStringAsFixed(decimals),
          Offset(p.$2.dx, math.max(9, p.$2.dy - 11)),
          TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RecoveryLinePainter oldDelegate) => true;
}

class _MeDailyEditSheet extends StatefulWidget {
  const _MeDailyEditSheet({
    required this.dateStr,
    required this.dowLabel,
    required this.sourceLabel,
    required this.sections,
    required this.initialValues,
    required this.onSubmit,
  });

  final String dateStr;
  final String dowLabel;
  final String sourceLabel;
  final List<_EditSectionDef> sections;
  final Map<String, String> initialValues;
  final Future<Map<String, dynamic>> Function(Map<String, Object?> payload)
      onSubmit;

  @override
  State<_MeDailyEditSheet> createState() => _MeDailyEditSheetState();
}

class _MeDailyEditSheetState extends State<_MeDailyEditSheet> {
  final Map<String, TextEditingController> _controllers = {};
  bool _saving = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    for (final sec in widget.sections) {
      for (final f in sec.fields) {
        _controllers[f.name] = TextEditingController(
          text: widget.initialValues[f.name] ?? '',
        );
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _onSave() async {
    final payload = <String, Object?>{};
    final rawMeta = <String, Object?>{};
    for (final sec in widget.sections) {
      for (final f in sec.fields) {
        final text = _controllers[f.name]!.text.trim();
        Object? val;
        if (text.isEmpty) {
          val = null;
        } else if (f.isText) {
          val = text;
        } else {
          final parsed = double.tryParse(text);
          if (parsed == null || !parsed.isFinite) {
            setState(() => _errorMsg = "'${f.label}'에 올바른 숫자를 입력해 주세요.");
            return;
          }
          val = f.isDecimal ? parsed : parsed.round();
        }
        if (f.name.startsWith('meta.')) {
          rawMeta[f.name.substring(5)] = val;
        } else {
          payload[f.name] = val;
        }
      }
    }
    payload['rawMeta'] = rawMeta;

    setState(() {
      _saving = true;
      _errorMsg = null;
    });
    try {
      final res = await widget.onSubmit(payload);
      if (!mounted) return;
      if (res['ok'] == true) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _saving = false;
          _errorMsg = res['message']?.toString() ?? '저장에 실패했습니다.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = '저장 오류: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${widget.dateStr} (${widget.dowLabel}) 상세 · 수정',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '출처: ${widget.sourceLabel} · 빈 칸으로 두면 항목을 삭제합니다.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  if (_errorMsg != null) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: TextStyle(
                          color: cs.onErrorContainer,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  for (final sec in widget.sections) ...[
                    Text(
                      sec.title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: ChoaColors.accent(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: sec.fields.map((f) {
                        return SizedBox(
                          width: f.isMultiline ? double.infinity : 156,
                          child: TextField(
                            key: ValueKey<String>('edit_${f.name}'),
                            controller: _controllers[f.name],
                            maxLines: f.isMultiline ? 3 : 1,
                            keyboardType: f.isText
                                ? TextInputType.text
                                : TextInputType.numberWithOptions(
                                    decimal: f.isDecimal,
                                  ),
                            decoration: InputDecoration(
                              labelText: f.label,
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(false),
                      child: const Text('취소'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('me_daily_save_btn'),
                      onPressed: _saving ? null : _onSave,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_rounded, size: 18),
                      label: Text(_saving ? '저장 중...' : '저장'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeTargetsSheet extends StatefulWidget {
  const _MeTargetsSheet({
    required this.selectedDays,
    required this.focusKey,
    required this.defs,
    required this.initialTargets,
    required this.averages,
    required this.onSubmit,
  });

  final int selectedDays;
  final String? focusKey;
  final List<_TargetDef> defs;
  final Map<String, double> initialTargets;
  final Map<String, double?> averages;
  final Future<(Map<String, double>?, String?)> Function(
    Map<String, Object?> next,
  ) onSubmit;

  @override
  State<_MeTargetsSheet> createState() => _MeTargetsSheetState();
}

class _MeTargetsSheetState extends State<_MeTargetsSheet> {
  final Map<String, TextEditingController> _controllers = {};
  bool _saving = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    for (final def in widget.defs) {
      final saved = widget.initialTargets[def.key];
      final initial = saved == null
          ? ''
          : (def.isHours
              ? (saved / 60).toStringAsFixed(1)
              : saved.toStringAsFixed(def.decimals));
      _controllers[def.key] = TextEditingController(text: initial);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _onSave() async {
    final next = <String, Object?>{};
    for (final def in widget.defs) {
      final raw = _controllers[def.key]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = double.tryParse(raw);
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        setState(() => _errorMsg = "'${def.label}'에 올바른 숫자를 입력해 주세요.");
        return;
      }
      next[def.key] = def.isHours
          ? (parsed * 60).round()
          : double.parse(parsed.toStringAsFixed(def.decimals));
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
    });
    try {
      final (updated, err) = await widget.onSubmit(next);
      if (!mounted) return;
      if (updated != null) {
        Navigator.of(context).pop(updated);
      } else {
        setState(() {
          _saving = false;
          _errorMsg = err ?? '목표 저장 실패';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = '목표 저장 오류: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = ChoaColors.accent(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        minChildSize: 0.5,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '지표별 목표 · 기준선 설정',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '설정한 목표값이 모든 추세 차트에 기준선으로 표시됩니다.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  if (_errorMsg != null) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: TextStyle(
                          color: cs.onErrorContainer,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  for (final def in widget.defs) ...[
                    Builder(
                      builder: (_) {
                        final avgRaw = widget.averages[def.key];
                        final avgStr = avgRaw == null
                            ? null
                            : (def.isHours
                                ? (avgRaw / 60).toStringAsFixed(1)
                                : avgRaw.toStringAsFixed(def.decimals));
                        final isFocused = widget.focusKey == def.key;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isFocused
                                ? accent.withValues(alpha: 0.1)
                                : cs.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isFocused ? accent : cs.outlineVariant,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${def.label} (${def.unit})',
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      avgStr != null
                                          ? '최근 ${_mePeriodLabel(widget.selectedDays)} 평균 $avgStr${def.unit}'
                                          : '최근 기간 평균 없음',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 82,
                                child: TextField(
                                  key: ValueKey<String>('target_${def.key}'),
                                  controller: _controllers[def.key],
                                  keyboardType:
                                      TextInputType.numberWithOptions(
                                    decimal: def.decimals > 0 || def.isHours,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: def.placeholder,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(0, 32),
                                ),
                                onPressed: avgStr == null
                                    ? null
                                    : () {
                                        _controllers[def.key]!.text = avgStr;
                                      },
                                child: const Text(
                                  '평균',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                              IconButton(
                                tooltip: '지우기',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                onPressed: () {
                                  _controllers[def.key]!.clear();
                                },
                                icon: const Icon(Icons.clear_rounded, size: 16),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () {
                            for (final c in _controllers.values) {
                              c.clear();
                            }
                          },
                    child: const Text('초기화'),
                  ),
                  const Spacer(),
                  OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('취소'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey<String>('me_targets_save_btn'),
                    onPressed: _saving ? null : _onSave,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.flag_rounded, size: 17),
                    label: Text(_saving ? '저장 중...' : '목표 저장'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _mePeriodLabel(int days) {
  switch (days) {
    case 7:
      return '1주일';
    case 14:
      return '2주일';
    case 30:
      return '1달';
    case 90:
      return '3달';
    case 365:
      return '1년';
    default:
      return '$days일';
  }
}

int _meChartStride(int count) {
  if (count <= 8) return 1;
  if (count <= 16) return 2;
  if (count <= 35) return 5;
  if (count <= 100) return (count / 7).ceil();
  return (count / 6).ceil();
}
