import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';
import 'main_shell_screen.dart';

/// Native Google Workspace & Calendar tab for work.choa.info.
class WorkHomeTab extends StatefulWidget {
  const WorkHomeTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectService,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<ChoaService> onSelectService;

  @override
  State<WorkHomeTab> createState() => _WorkHomeTabState();
}

class _WorkHomeTabState extends State<WorkHomeTab> {
  static const Color _accent = Color(0xFFD97706);

  bool _loadedOnce = false;
  bool _loading = false;
  bool _calLoading = false;
  bool _connectingGoogle = false;
  String? _notice;

  late DateTime _calMonth;
  Map<String, dynamic>? _checkReport;
  List<Map<String, dynamic>> _calendarEvents = const [];
  String _calendarSummary = '기본 캘린더';
  String? _calendarError;
  final Map<String, Map<String, dynamic>> _routeCache = {};
  final Set<String> _routeLoading = {};

  @override
  void initState() {
    super.initState();
    final nowKst = DateTime.now().toUtc().add(const Duration(hours: 9));
    _calMonth = DateTime(nowKst.year, nowKst.month, 1);
    if (widget.isActive) {
      _refreshAll();
    }
  }

  @override
  void didUpdateWidget(covariant WorkHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _refreshAll();
    }
  }

  String _ymString(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  Future<void> _refreshAll() async {
    await Future.wait([
      _runGoogleCheck(),
      _loadCalendarMonth(),
    ]);
  }

  Future<void> _runGoogleCheck() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final report = await widget.api.getWorkGoogleCheck();
      if (!mounted) return;
      setState(() {
        _checkReport = report;
        _loadedOnce = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadedOnce = true;
        _loading = false;
        _notice = 'Google 연동 상태 확인 실패: $e';
      });
    }
  }

  Future<void> _loadCalendarMonth() async {
    if (_calLoading) return;
    setState(() {
      _calLoading = true;
      _calendarError = null;
    });
    try {
      final data = await widget.api.getWorkCalendar(month: _ymString(_calMonth));
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['events'] as List<dynamic>?) ?? const [];
        setState(() {
          _calendarEvents = raw.whereType<Map<String, dynamic>>().toList();
          _calendarSummary = (data['calendarSummary'] as String?) ?? '기본 캘린더';
          _calLoading = false;
        });
      } else {
        setState(() {
          _calendarEvents = const [];
          _calendarError = (data['message'] as String?) ??
              'Google Calendar 권한을 연결한 뒤 다시 확인해 주세요.';
          _calLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _calendarEvents = const [];
        _calendarError = 'Google Calendar 일정을 불러오지 못했습니다.';
        _calLoading = false;
      });
    }
  }

  Future<void> _connectGoogle() async {
    if (_connectingGoogle) return;
    setState(() {
      _connectingGoogle = true;
      _notice = null;
    });
    try {
      final authUrl = await widget.api.getAgentGoogleAuthUrl();
      final uri = Uri.tryParse(authUrl);
      if (uri == null) {
        throw const ChoaApiException(
          statusCode: 500,
          message: '유효하지 않은 Google 인증 URL입니다.',
        );
      }
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      setState(() {
        _notice = launched
            ? '브라우저에서 Google 권한(Calendar · Todo · Drive · Gmail)을 승인한 뒤 돌아와 새로고침해 주세요.'
            : '외부 브라우저를 열지 못했습니다.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Google 연결 시작 실패: $e');
    } finally {
      if (mounted) setState(() => _connectingGoogle = false);
    }
  }

  void _stepMonth(int delta) {
    setState(() {
      _calMonth = DateTime(_calMonth.year, _calMonth.month + delta, 1);
    });
    _loadCalendarMonth();
  }

  void _goTodayMonth() {
    final nowKst = DateTime.now().toUtc().add(const Duration(hours: 9));
    setState(() {
      _calMonth = DateTime(nowKst.year, nowKst.month, 1);
    });
    _loadCalendarMonth();
  }

  String _formatKstToday() {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final dow = weekdays[(kst.weekday - 1).clamp(0, 6)];
    return '${kst.year}년 ${kst.month}월 ${kst.day}일 ($dow)';
  }

  String _formatEventTime(Map<String, dynamic> ev) {
    if (ev['allDay'] == true) return '종일';
    final s = (ev['start'] as String?) ?? '';
    final e = (ev['end'] as String?) ?? '';
    final m1 = RegExp(r'T(\d{2}:\d{2})').firstMatch(s)?.group(1);
    final m2 = RegExp(r'T(\d{2}:\d{2})').firstMatch(e)?.group(1);
    if (m1 != null && m2 != null) return '$m1–$m2';
    if (m1 != null) return m1;
    return (ev['date'] as String?) ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final status =
        (_checkReport?['status'] as Map<String, dynamic>?) ?? const {};
    final services =
        (_checkReport?['services'] as Map<String, dynamic>?) ?? const {};
    final connected = status['connected'] == true;
    final email = status['email'] as String?;
    final missingServices =
        ((status['missingServices'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList();

    int okCount = 0;
    for (final k in const ['calendar', 'tasks', 'drive', 'gmail']) {
      final s = services[k];
      if (s is Map<String, dynamic> && s['ok'] == true) okCount += 1;
    }

    final probeItems = [
      (
        key: 'calendar',
        title: 'Calendar',
        icon: Icons.calendar_month_rounded,
      ),
      (
        key: 'tasks',
        title: 'Todo',
        icon: Icons.check_circle_outline_rounded,
      ),
      (
        key: 'drive',
        title: 'Drive',
        icon: Icons.folder_outlined,
      ),
      (
        key: 'gmail',
        title: 'Gmail',
        icon: Icons.mail_outline_rounded,
      ),
    ];

    final tasksSvc = services['tasks'] as Map<String, dynamic>?;
    final driveSvc = services['drive'] as Map<String, dynamic>?;
    final gmailSvc = services['gmail'] as Map<String, dynamic>?;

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
                          'Choa Work',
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
                            color: okCount == 4
                                ? const Color(0xFF16A34A)
                                    .withValues(alpha: 0.14)
                                : _accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _loading
                                ? '테스트 중...'
                                : (okCount == 4
                                    ? '● 4/4 연동 정상'
                                    : '연동 $okCount/4'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: okCount == 4
                                  ? const Color(0xFF16A34A)
                                  : _accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatKstToday()} · ${connected ? (email ?? 'Google 연결됨') : 'Google 미연결'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '4개 서비스 다시 테스트',
                onPressed: _loading ? null : _refreshAll,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Action Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _connectingGoogle ? null : _connectGoogle,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: Text(
                  missingServices.isNotEmpty
                      ? 'Google 권한 추가 (재연결)'
                      : (connected ? 'Google 계정 다시 연결' : 'Google 계정 연결'),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _refreshAll,
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('4개 서비스 테스트'),
              ),
            ],
          ),

          if (_notice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.12),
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

          // 4-Service Connectivity Grid
          Text(
            'Google 4개 서비스 연동 확인',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.48,
            ),
            itemCount: probeItems.length,
            itemBuilder: (context, idx) {
              final item = probeItems[idx];
              final svc = services[item.key] as Map<String, dynamic>?;
              final isOk = svc?['ok'] == true;
              final code = (svc?['code'] as String?) ?? '';
              final badgeText = svc == null
                  ? (_loading ? '확인 중' : '대기')
                  : isOk
                      ? '● 정상'
                      : (code == 'MISSING_SCOPE'
                          ? '권한 필요'
                          : (code == 'API_DISABLED' ? 'API 비활성' : '미연결'));
              final badgeColor = isOk
                  ? const Color(0xFF16A34A)
                  : (code == 'MISSING_SCOPE'
                      ? _accent
                      : const Color(0xFFDC2626));
              final desc = isOk
                  ? ((svc?['summary'] as String?) ?? '연결됨')
                  : ((svc?['message'] as String?) ?? '연결 확인 필요');

              return Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(item.icon, size: 16, color: _accent),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Text(
                        desc,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 18),

          // Google Calendar Section
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    const Icon(
                      Icons.calendar_month_rounded,
                      size: 18,
                      color: _accent,
                    ),
                    Text(
                      'Google Calendar',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      _calendarSummary,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _calLoading ? null : () => _stepMonth(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          '${_calMonth.year}년 ${_calMonth.month}월 (${_calendarEvents.length}건)',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _calLoading ? null : () => _stepMonth(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    TextButton(
                      onPressed: _calLoading ? null : _goTodayMonth,
                      child: const Text('오늘'),
                    ),
                  ],
                ),
                const Divider(height: 16),
                if (_calLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else if (_calendarError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _calendarError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                else if (_calendarEvents.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '이번 달 등록된 구글 캘린더 일정이 없습니다.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final ev in _calendarEvents.take(12)) ...[
                    Builder(
                      builder: (context) {
                        final location =
                            ((ev['location'] as String?) ?? '').trim();
                        final routeInfo =
                            location.isNotEmpty ? _routeCache[location] : null;
                        final routeBusy = location.isNotEmpty &&
                            _routeLoading.contains(location);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.surface,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: _accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  ((ev['date'] as String?) ?? '').length >= 10
                                      ? (ev['date'] as String).substring(5, 10)
                                      : '--',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: _accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (ev['summary'] as String?) ?? '(제목 없음)',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        _formatEventTime(ev),
                                        if (location.isNotEmpty) location,
                                      ].join(' · '),
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                    if (location.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          ActionChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            avatar: const Icon(
                                              Icons.map_outlined,
                                              size: 15,
                                            ),
                                            label: const Text(
                                              '지도',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            onPressed: () {
                                              final uri = Uri.parse(
                                                'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(location)}',
                                              );
                                              launchUrl(
                                                uri,
                                                mode: LaunchMode
                                                    .externalApplication,
                                              );
                                            },
                                          ),
                                          ActionChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            avatar: Icon(
                                              routeBusy
                                                  ? Icons
                                                      .hourglass_top_rounded
                                                  : Icons
                                                      .directions_transit_outlined,
                                              size: 15,
                                            ),
                                            label: Text(
                                              routeBusy
                                                  ? '계산 중...'
                                                  : '예상 이동시간',
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                            onPressed: routeBusy
                                                ? null
                                                : () async {
                                                    setState(() {
                                                      _routeLoading
                                                          .add(location);
                                                    });
                                                    try {
                                                      final data = await widget
                                                          .api
                                                          .getAgentMapsRoute(
                                                        destination: location,
                                                      );
                                                      if (!mounted) return;
                                                      setState(() {
                                                        _routeCache[location] =
                                                            data;
                                                      });
                                                    } catch (e) {
                                                      if (!mounted) return;
                                                      setState(() {
                                                        _routeCache[location] =
                                                            {
                                                          'ok': false,
                                                          'note':
                                                              '이동시간 조회 실패: $e',
                                                          'directionsUrl':
                                                              'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(location)}&travelmode=transit',
                                                        };
                                                      });
                                                    } finally {
                                                      if (mounted) {
                                                        setState(() {
                                                          _routeLoading
                                                              .remove(location);
                                                        });
                                                      }
                                                    }
                                                  },
                                          ),
                                        ],
                                      ),
                                      if (routeInfo != null) ...[
                                        const SizedBox(height: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.primaryContainer
                                                .withValues(alpha: 0.45),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  routeInfo['found'] == true &&
                                                          routeInfo[
                                                                  'durationText'] !=
                                                              null
                                                      ? '🚇 ${routeInfo['origin'] ?? '출발지'} → ${routeInfo['durationText']} (${routeInfo['distanceText'] ?? ''})'
                                                      : (routeInfo['note'] ??
                                                              routeInfo[
                                                                  'message'] ??
                                                              'Google 지도에서 길찾기를 확인하세요.')
                                                          .toString(),
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                    fontSize: 12,
                                                    color: cs.onSurface,
                                                  ),
                                                ),
                                              ),
                                              if (((routeInfo['directionsUrl']
                                                          as String?) ??
                                                      '')
                                                  .isNotEmpty)
                                                TextButton(
                                                  style: TextButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                    ),
                                                  ),
                                                  onPressed: () {
                                                    final uri = Uri.tryParse(
                                                      routeInfo['directionsUrl']
                                                          as String,
                                                    );
                                                    if (uri != null) {
                                                      launchUrl(
                                                        uri,
                                                        mode: LaunchMode
                                                            .externalApplication,
                                                      );
                                                    }
                                                  },
                                                  child: const Text(
                                                    '길찾기 ↗',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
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

          const SizedBox(height: 16),

          // Live Preview Cards for Todo / Drive / Gmail
          _PreviewSectionCard(
            icon: Icons.check_circle_outline_rounded,
            title: 'Google Todo (Tasks)',
            serviceData: tasksSvc,
            itemTitleBuilder: (m) => (m['title'] as String?) ?? '(할 일)',
            itemSubtitleBuilder: (m) =>
                '${m['listTitle'] ?? '할 일'} · ${m['due'] != null ? m['due'].toString().substring(0, 10) : '기한 없음'}',
          ),
          const SizedBox(height: 10),
          _PreviewSectionCard(
            icon: Icons.folder_outlined,
            title: 'Google Drive 최근 파일',
            serviceData: driveSvc,
            itemTitleBuilder: (m) => (m['name'] as String?) ?? '(파일)',
            itemSubtitleBuilder: (m) => (m['owner'] as String?) ?? '내 드라이브',
          ),
          const SizedBox(height: 10),
          _PreviewSectionCard(
            icon: Icons.mail_outline_rounded,
            title: 'Gmail 최근 메일',
            serviceData: gmailSvc,
            itemTitleBuilder: (m) => (m['subject'] as String?) ?? '(제목 없음)',
            itemSubtitleBuilder: (m) => (m['from'] as String?) ?? '',
          ),
        ],
      ),
    );
  }
}

class _PreviewSectionCard extends StatelessWidget {
  const _PreviewSectionCard({
    required this.icon,
    required this.title,
    required this.serviceData,
    required this.itemTitleBuilder,
    required this.itemSubtitleBuilder,
  });

  final IconData icon;
  final String title;
  final Map<String, dynamic>? serviceData;
  final String Function(Map<String, dynamic>) itemTitleBuilder;
  final String Function(Map<String, dynamic>) itemSubtitleBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isOk = serviceData?['ok'] == true;
    final items = ((serviceData?['items'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: const Color(0xFFD97706)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isOk)
                Text(
                  '${items.length}건',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!isOk)
            Text(
              (serviceData?['message'] as String?) ?? '연결 상태를 확인해 주세요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else if (items.isEmpty)
            Text(
              '표시할 항목이 없습니다. (연동 정상)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else
            for (final item in items.take(4)) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemTitleBuilder(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      itemSubtitleBuilder(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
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
