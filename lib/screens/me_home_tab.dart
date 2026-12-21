import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';

/// Native test tab for me.choa.info (Personal Health & Life Hub:
/// Android Health Connect / Samsung Health / Garmin Connect).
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
  static const Color _accent = Color(0xFFE11D48);

  bool _loadedOnce = false;
  bool _loading = false;
  bool _savingSample = false;
  String? _notice;

  Map<String, dynamic>? _statusData;
  Map<String, dynamic>? _summaryData;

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
    try {
      final results = await Future.wait([
        widget.api.getMeServiceStatus(),
        widget.api.getMeHealthSummary(days: 14),
      ]);
      if (!mounted) return;
      setState(() {
        _statusData = results[0];
        _summaryData = results[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _notice = 'me.choa.info 서버 연결 대기 중 또는 조회 실패: $e';
      });
    }
  }

  Future<void> _saveTestSample() async {
    if (_savingSample) return;
    setState(() {
      _savingSample = true;
      _notice = null;
    });
    try {
      final res = await widget.api.createMeHealthSample();
      if (!mounted) return;
      setState(() {
        _savingSample = false;
        _notice = (res['message'] as String?) ?? '테스트 샘플 데이터가 저장되었습니다.';
      });
      await _refreshAll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingSample = false;
        _notice = '테스트 샘플 저장 실패: $e';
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
      _ => source ?? '기타',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final apiOk = _statusData?['ok'] == true;
    final dbConnected = _statusData?['dbConnected'] == true;
    final dbConfigured = _statusData?['dbConfigured'] == true;
    final metricsCount = (_statusData?['metricsCount'] as num?)?.toInt() ?? 0;
    final workoutsCount = (_statusData?['workoutsCount'] as num?)?.toInt() ?? 0;

    final stats =
        (_summaryData?['stats'] as Map<String, dynamic>?) ?? const {};
    final dailyMetrics =
        ((_summaryData?['dailyMetrics'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    final workouts =
        ((_summaryData?['workouts'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();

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
                            color: (apiOk && dbConnected
                                    ? const Color(0xFF16A34A)
                                    : _accent)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _loading
                                ? '연결 확인 중...'
                                : apiOk
                                    ? (dbConnected
                                        ? '● me.choa.info 정상'
                                        : '웹 정상 · DB 대기')
                                    : '테스트 페이지',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: apiOk && dbConnected
                                  ? const Color(0xFF16A34A)
                                  : _accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '삼성 헬스 · Garmin Connect · Health Connect 테스트 허브',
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

          // Actions
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _savingSample ? null : _saveTestSample,
                icon: const Icon(Icons.science_outlined, size: 17),
                label: Text(_savingSample ? '저장 중...' : '테스트 샘플 저장'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _refreshAll,
                icon: const Icon(Icons.sync_rounded, size: 17),
                label: const Text('연결 테스트'),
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

          // Status Cards
          Text(
            'me.choa.info 연동 상태',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          _StatusTile(
            icon: Icons.cloud_done_outlined,
            title: 'me.choa.info API',
            badge: apiOk ? '● 정상' : (_loading ? '확인 중' : '대기'),
            badgeColor: apiOk ? const Color(0xFF16A34A) : _accent,
            subtitle: apiOk
                ? 'SSO 인증 확인됨 · 기준일 ${_statusData?['today'] ?? '-'}'
                : '서버 배포 후 자동으로 연결 상태가 표시됩니다.',
          ),
          const SizedBox(height: 8),
          _StatusTile(
            icon: Icons.storage_rounded,
            title: 'PostgreSQL (me 스키마)',
            badge: dbConnected
                ? '● 연결됨'
                : (dbConfigured ? '오류' : '대기'),
            badgeColor: dbConnected ? const Color(0xFF16A34A) : _accent,
            subtitle: dbConnected
                ? '일별 지표 $metricsCount건 · 운동 기록 $workoutsCount건 저장됨'
                : 'me.daily_health_metrics · me.workouts 스키마 준비 완료',
          ),
          const SizedBox(height: 8),
          const _StatusTile(
            icon: Icons.favorite_outline_rounded,
            title: 'Android Health Connect',
            badge: '연동 준비',
            badgeColor: Color(0xFF16A34A),
            subtitle: '삼성 헬스 · Garmin Connect 데이터를 /api/me/health/sync 로 적재',
          ),

          const SizedBox(height: 16),

          // KPI Grid
          Text(
            '최근 7일 헬스 요약',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.9,
            children: [
              _KpiBox(
                label: '평균 걸음수',
                value: stats['avgSteps7d'] is num
                    ? '${(stats['avgSteps7d'] as num).round()}보'
                    : '-',
              ),
              _KpiBox(
                label: '평균 수면',
                value: _formatSleep(stats['avgSleepMinutes7d']),
              ),
              _KpiBox(
                label: '안정시 심박',
                value: stats['latestRestingHr'] is num
                    ? '${stats['latestRestingHr']} bpm'
                    : '-',
              ),
              _KpiBox(
                label: '최근 체중',
                value: stats['latestWeightKg'] is num
                    ? '${(stats['latestWeightKg'] as num).toStringAsFixed(1)} kg'
                    : '-',
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Daily Metrics
          Text(
            '일별 헬스 기록 (${dailyMetrics.length}건)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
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
                '동기화된 헬스 데이터가 없습니다. [테스트 샘플 저장] 버튼으로 DB 저장을 테스트해 보세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final m in dailyMetrics.take(10)) ...[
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
                            (m['metric_date'] as String?) ?? '-',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '걸음 ${m['steps'] ?? '-'} · 수면 ${_formatSleep(m['sleep_minutes'])} · 심박 ${m['resting_hr'] ?? '-'}bpm',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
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

          if (workouts.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '최근 운동 기록 (${workouts.length}건)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            for (final w in workouts.take(10)) ...[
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
                            (w['title'] as String?) ?? '운동',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '${w['duration_minutes'] ?? 0}분',
                              if (w['distance_km'] != null)
                                '${w['distance_km']}km',
                              if (w['calories_kcal'] != null)
                                '${w['calories_kcal']}kcal',
                              if (w['avg_hr'] != null) '평균 ${w['avg_hr']}bpm',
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
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
  const _KpiBox({required this.label, required this.value});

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
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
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
