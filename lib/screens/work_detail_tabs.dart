import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';

const Color _kWorkAccent = ChoaColors.primary;

Future<void> _openExternalUrl(String? rawUrl) async {
  if (rawUrl == null || rawUrl.trim().isEmpty) return;
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

// =============================================================================
// Tab 1: 일정 · 할 일 (Google Calendar + Google Tasks)
// =============================================================================
class WorkCalendarTodoTab extends StatefulWidget {
  const WorkCalendarTodoTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onOpenLocationInMaps,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<String> onOpenLocationInMaps;

  @override
  State<WorkCalendarTodoTab> createState() => _WorkCalendarTodoTabState();
}

class _WorkCalendarTodoTabState extends State<WorkCalendarTodoTab> {
  bool _loadedOnce = false;
  bool _calLoading = false;
  bool _tasksLoading = false;
  bool _includeCompleted = false;

  late DateTime _calMonth;
  String _calendarSummary = '기본 캘린더';
  List<Map<String, dynamic>> _events = const [];
  String? _calError;

  List<Map<String, dynamic>> _tasks = const [];
  String? _tasksError;

  final Map<String, String> _eventEtaCache = {};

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
  void didUpdateWidget(covariant WorkCalendarTodoTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _refreshAll();
    }
  }

  String _ymString(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  Future<void> _refreshAll() async {
    _loadedOnce = true;
    await Future.wait([
      _loadCalendar(),
      _loadTasks(),
    ]);
  }

  Future<void> _loadCalendar() async {
    if (_calLoading) return;
    setState(() {
      _calLoading = true;
      _calError = null;
    });
    try {
      final data = await widget.api.getWorkCalendar(month: _ymString(_calMonth));
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['events'] as List<dynamic>?) ?? const [];
        setState(() {
          _events = raw.whereType<Map<String, dynamic>>().toList();
          _calendarSummary = (data['calendarSummary'] as String?) ?? '기본 캘린더';
          _calLoading = false;
        });
      } else {
        setState(() {
          _events = const [];
          _calError =
              (data['message'] as String?) ?? 'Google Calendar를 먼저 연결해 주세요.';
          _calLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _events = const [];
        _calError = '캘린더 일정을 불러오지 못했습니다: $e';
        _calLoading = false;
      });
    }
  }

  Future<void> _loadTasks() async {
    if (_tasksLoading) return;
    setState(() {
      _tasksLoading = true;
      _tasksError = null;
    });
    try {
      final data = await widget.api.getWorkTasks(
        includeCompleted: _includeCompleted,
        limit: 40,
      );
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['tasks'] as List<dynamic>?) ?? const [];
        setState(() {
          _tasks = raw.whereType<Map<String, dynamic>>().toList();
          _tasksLoading = false;
        });
      } else {
        setState(() {
          _tasks = const [];
          _tasksError =
              (data['message'] as String?) ?? 'Google Tasks를 먼저 연결해 주세요.';
          _tasksLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tasks = const [];
        _tasksError = '할 일 목록을 불러오지 못했습니다: $e';
        _tasksLoading = false;
      });
    }
  }

  Future<void> _lookupEventEta(String eventKey, String location) async {
    setState(() => _eventEtaCache[eventKey] = '이동시간 계산 중...');
    try {
      final data = await widget.api.computeWorkMapsRoute(
        destination: location,
        mode: 'TRANSIT',
      );
      if (!mounted) return;
      if (data['ok'] == true &&
          data['found'] == true &&
          data['durationText'] != null) {
        setState(() {
          _eventEtaCache[eventKey] =
              '${data['origin'] ?? '출발지'} → ${data['durationText']} (${data['distanceText'] ?? ''})';
        });
      } else {
        setState(() {
          _eventEtaCache[eventKey] = (data['note'] as String?) ??
              (data['message'] as String?) ??
              'Google 지도에서 확인해 주세요.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _eventEtaCache[eventKey] = '이동시간 조회 실패: $e');
    }
  }

  void _stepMonth(int delta) {
    setState(() {
      _calMonth = DateTime(_calMonth.year, _calMonth.month + delta, 1);
    });
    _loadCalendar();
  }

  void _goTodayMonth() {
    final nowKst = DateTime.now().toUtc().add(const Duration(hours: 9));
    setState(() {
      _calMonth = DateTime(nowKst.year, nowKst.month, 1);
    });
    _loadCalendar();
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

    return RefreshIndicator(
      color: _kWorkAccent,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          // Calendar Card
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
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_month_rounded,
                      size: 18,
                      color: _kWorkAccent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Google Calendar · $_calendarSummary',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '캘린더 새로고침',
                      onPressed: _calLoading ? null : _loadCalendar,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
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
                          '${_calMonth.year}년 ${_calMonth.month}월 (${_events.length}건)',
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
                else if (_calError != null)
                  Text(
                    _calError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  )
                else if (_events.isEmpty)
                  Text(
                    '이번 달 등록된 구글 캘린더 일정이 없습니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  )
                else
                  for (final ev in _events) ...[
                    Container(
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
                              color: _kWorkAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              ((ev['date'] as String?) ?? '').length >= 10
                                  ? (ev['date'] as String).substring(5, 10)
                                  : '--',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: _kWorkAccent,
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
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    _formatEventTime(ev),
                                    if (((ev['location'] as String?) ?? '')
                                        .isNotEmpty)
                                      ev['location'] as String,
                                  ].join(' · '),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                if (((ev['location'] as String?) ?? '')
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        label: const Text(
                                          '🗺️ 지도 탭',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                        onPressed: () =>
                                            widget.onOpenLocationInMaps(
                                          ev['location'] as String,
                                        ),
                                      ),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        label: const Text(
                                          '🚇 이동시간',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                        onPressed: () => _lookupEventEta(
                                          (ev['id'] as String?) ??
                                              (ev['summary'] as String? ?? 'ev'),
                                          ev['location'] as String,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_eventEtaCache[
                                          (ev['id'] as String?) ??
                                              (ev['summary'] as String? ??
                                                  'ev')] !=
                                      null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      _eventEtaCache[(ev['id'] as String?) ??
                                          (ev['summary'] as String? ?? 'ev')]!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF2563EB),
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Google Tasks (Todo) Card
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
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 18,
                      color: _kWorkAccent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '할 일 (Google Tasks · ${_tasks.length}건)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      selected: _includeCompleted,
                      label: const Text('완료 포함', style: TextStyle(fontSize: 11)),
                      onSelected: (v) {
                        setState(() => _includeCompleted = v);
                        _loadTasks();
                      },
                    ),
                  ],
                ),
                const Divider(height: 16),
                if (_tasksLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else if (_tasksError != null)
                  Text(
                    _tasksError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  )
                else if (_tasks.isEmpty)
                  Text(
                    '표시할 할 일이 없습니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  )
                else
                  for (final t in _tasks) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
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
                          Icon(
                            t['status'] == 'completed'
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 18,
                            color: t['status'] == 'completed'
                                ? const Color(0xFF16A34A)
                                : _kWorkAccent,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (t['title'] as String?) ?? '(제목 없음)',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    decoration: t['status'] == 'completed'
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (((t['listTitle'] as String?) ?? '')
                                        .isNotEmpty)
                                      t['listTitle'] as String,
                                    if (((t['due'] as String?) ?? '').length >=
                                        10)
                                      '마감 ${(t['due'] as String).substring(0, 10)}',
                                  ].join(' · '),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Tab 2: 메일 (Gmail)
// =============================================================================
class WorkGmailTab extends StatefulWidget {
  const WorkGmailTab({
    super.key,
    required this.api,
    required this.isActive,
  });

  final ChoaApiClient api;
  final bool isActive;

  @override
  State<WorkGmailTab> createState() => _WorkGmailTabState();
}

class _WorkGmailTabState extends State<WorkGmailTab> {
  final _searchCtrl = TextEditingController();
  bool _loadedOnce = false;
  bool _loading = false;
  bool _unreadOnly = false;
  List<Map<String, dynamic>> _messages = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadGmail();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WorkGmailTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _loadGmail();
    }
  }

  Future<void> _loadGmail() async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    final parts = <String>[
      if (_unreadOnly) 'is:unread',
      if (_searchCtrl.text.trim().isNotEmpty) _searchCtrl.text.trim(),
    ];
    try {
      final data = await widget.api.getWorkGmail(
        query: parts.join(' '),
        limit: 25,
      );
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['messages'] as List<dynamic>?) ?? const [];
        setState(() {
          _messages = raw.whereType<Map<String, dynamic>>().toList();
          _loading = false;
        });
      } else {
        setState(() {
          _messages = const [];
          _error = (data['message'] as String?) ?? 'Gmail 연동을 확인해 주세요.';
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages = const [];
        _error = '메일을 불러오지 못했습니다: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return RefreshIndicator(
      color: _kWorkAccent,
      onRefresh: _loadGmail,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          Row(
            children: [
              const Icon(Icons.mail_outline_rounded, size: 20, color: _kWorkAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Gmail (${_messages.length}건)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: '메일 새로고침',
                onPressed: _loading ? null : _loadGmail,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('전체'),
                selected: !_unreadOnly,
                onSelected: (sel) {
                  if (!sel) return;
                  setState(() => _unreadOnly = false);
                  _loadGmail();
                },
              ),
              ChoiceChip(
                label: const Text('안 읽음'),
                selected: _unreadOnly,
                onSelected: (sel) {
                  if (!sel) return;
                  setState(() => _unreadOnly = true);
                  _loadGmail();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _loadGmail(),
                  decoration: const InputDecoration(
                    hintText: '메일 검색 (제목, 보낸사람...)',
                    isDense: true,
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _kWorkAccent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _loading ? null : _loadGmail,
                child: const Text('검색'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_error != null)
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else if (_messages.isEmpty)
            Text(
              '조건에 맞는 메일이 없습니다.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else
            for (final m in _messages) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                  onTap: () {
                    final id = (m['id'] as String?) ?? '';
                    if (id.isNotEmpty) {
                      _openExternalUrl('https://mail.google.com/mail/u/0/#all/$id');
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (m['unread'] == true)
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 6),
                                decoration: const BoxDecoration(
                                  color: _kWorkAccent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            Expanded(
                              child: Text(
                                (m['subject'] as String?) ?? '(제목 없음)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: m['unread'] == true
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.open_in_new_rounded,
                              size: 14,
                              color: _kWorkAccent,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (((m['from'] as String?) ?? '').isNotEmpty)
                              m['from'] as String,
                            if (((m['date'] as String?) ?? '').isNotEmpty)
                              m['date'] as String,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (((m['snippet'] as String?) ?? '').isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            m['snippet'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}

// =============================================================================
// Tab 3: 드라이브 (Google Drive)
// =============================================================================
class WorkDriveTab extends StatefulWidget {
  const WorkDriveTab({
    super.key,
    required this.api,
    required this.isActive,
  });

  final ChoaApiClient api;
  final bool isActive;

  @override
  State<WorkDriveTab> createState() => _WorkDriveTabState();
}

class _WorkDriveTabState extends State<WorkDriveTab> {
  final _searchCtrl = TextEditingController();
  bool _loadedOnce = false;
  bool _loading = false;
  String _selectedType = 'all';
  List<Map<String, dynamic>> _files = const [];
  String? _error;

  static const _typeFilters = [
    (id: 'all', label: '전체'),
    (id: 'docs', label: '문서'),
    (id: 'sheets', label: '시트'),
    (id: 'pdf', label: 'PDF'),
    (id: 'folder', label: '폴더'),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadDrive();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WorkDriveTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _loadDrive();
    }
  }

  Future<void> _loadDrive() async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.getWorkDrive(
        query: _searchCtrl.text.trim(),
        type: _selectedType,
        limit: 25,
      );
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['files'] as List<dynamic>?) ?? const [];
        setState(() {
          _files = raw.whereType<Map<String, dynamic>>().toList();
          _loading = false;
        });
      } else {
        setState(() {
          _files = const [];
          _error = (data['message'] as String?) ?? 'Google Drive 연동을 확인해 주세요.';
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _files = const [];
        _error = '드라이브 파일을 불러오지 못했습니다: $e';
        _loading = false;
      });
    }
  }

  String _mimeBadge(String? mime) {
    final m = (mime ?? '').toLowerCase();
    if (m.contains('document')) return 'Docs';
    if (m.contains('spreadsheet')) return 'Sheets';
    if (m.contains('presentation')) return 'Slides';
    if (m.contains('folder')) return 'Folder';
    if (m.contains('pdf')) return 'PDF';
    return 'File';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return RefreshIndicator(
      color: _kWorkAccent,
      onRefresh: _loadDrive,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          Row(
            children: [
              const Icon(Icons.folder_outlined, size: 20, color: _kWorkAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Google Drive (${_files.length}건)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: '드라이브 새로고침',
                onPressed: _loading ? null : _loadDrive,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in _typeFilters)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(f.label, style: const TextStyle(fontSize: 12)),
                  selected: _selectedType == f.id,
                  onSelected: (sel) {
                    if (!sel) return;
                    setState(() => _selectedType = f.id);
                    _loadDrive();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _loadDrive(),
                  decoration: const InputDecoration(
                    hintText: '드라이브 파일명 검색...',
                    isDense: true,
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _kWorkAccent,
                  foregroundColor: Colors.white,
                ),
                onPressed: _loading ? null : _loadDrive,
                child: const Text('검색'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_error != null)
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else if (_files.isEmpty)
            Text(
              '조건에 맞는 드라이브 파일이 없습니다.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else
            for (final f in _files) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                  onTap: () => _openExternalUrl(f['webViewLink'] as String?),
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _kWorkAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            _mimeBadge(f['mimeType'] as String?),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: _kWorkAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (f['name'] as String?) ?? '(이름 없음)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (((f['owner'] as String?) ?? '').isNotEmpty)
                                    f['owner'] as String,
                                  if (((f['modifiedTime'] as String?) ?? '')
                                          .length >=
                                      10)
                                    (f['modifiedTime'] as String)
                                        .substring(0, 10),
                                ].join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: _kWorkAccent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}

// =============================================================================
// Tab 4: 유튜브 (YouTube + Doc 저장)
// =============================================================================
class WorkYouTubeTab extends StatefulWidget {
  const WorkYouTubeTab({
    super.key,
    required this.api,
    required this.isActive,
  });

  final ChoaApiClient api;
  final bool isActive;

  @override
  State<WorkYouTubeTab> createState() => _WorkYouTubeTabState();
}

class _WorkYouTubeTabState extends State<WorkYouTubeTab> {
  bool _loadedOnce = false;
  bool _loading = false;
  List<Map<String, dynamic>> _playlists = const [];
  List<Map<String, dynamic>> _videos = const [];
  List<Map<String, dynamic>> _subscriptions = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadYouTube();
    }
  }

  @override
  void didUpdateWidget(covariant WorkYouTubeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _loadYouTube();
    }
  }

  Future<void> _loadYouTube() async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.getWorkYouTube(limit: 15);
      if (!mounted) return;
      if (data['ok'] == true) {
        setState(() {
          _playlists = ((data['playlists'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          _videos = ((data['videos'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          _subscriptions =
              ((data['subscriptions'] as List<dynamic>?) ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .toList();
          _loading = false;
        });
      } else {
        setState(() {
          _error =
              (data['message'] as String?) ?? 'YouTube 권한을 연결한 뒤 다시 확인해 주세요.';
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'YouTube 데이터를 불러오지 못했습니다: $e';
        _loading = false;
      });
    }
  }

  Future<void> _archiveVideo(Map<String, dynamic> video) async {
    final title = (video['title'] as String?) ?? '';
    final url = (video['url'] as String?) ?? '';
    if (title.isEmpty || url.isEmpty) return;
    try {
      await widget.api.archiveWorkYouTubeVideo(
        title: title,
        url: url,
        channelTitle: video['channelTitle'] as String?,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Doc에 '[YouTube] $title' 저장 완료")),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Doc 저장 실패: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return RefreshIndicator(
      color: _kWorkAccent,
      onRefresh: _loadYouTube,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          Row(
            children: [
              const Icon(
                Icons.play_circle_outline_rounded,
                size: 20,
                color: _kWorkAccent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'YouTube · Doc 아카이브',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'YouTube 새로고침',
                onPressed: _loading ? null : _loadYouTube,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_error != null)
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else ...[
            // Playlists
            Text(
              '내 재생목록 (${_playlists.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            if (_playlists.isEmpty)
              Text(
                '재생목록이 없습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final pl in _playlists)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${pl['title'] ?? '목록'} (${pl['itemCount'] ?? 0})',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => _openExternalUrl(pl['url'] as String?),
                    ),
                ],
              ),

            const SizedBox(height: 16),

            // Videos with 1-click Doc save
            Text(
              '좋아요 · 저장 영상 (${_videos.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (_videos.isEmpty)
              Text(
                '표시할 영상이 없습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              for (final v in _videos) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _openExternalUrl(v['url'] as String?),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (v['title'] as String?) ?? '(제목 없음)',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (((v['channelTitle'] as String?) ?? '')
                                      .isNotEmpty)
                                    v['channelTitle'] as String,
                                  if (((v['duration'] as String?) ?? '')
                                      .isNotEmpty)
                                    v['duration'] as String,
                                ].join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                        ),
                        onPressed: () => _archiveVideo(v),
                        child: const Text(
                          'Doc 저장',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

            const SizedBox(height: 16),

            // Subscriptions
            Text(
              '구독 채널 (${_subscriptions.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            if (_subscriptions.isEmpty)
              Text(
                '구독 채널 정보가 없습니다.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final sub in _subscriptions)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        (sub['title'] as String?) ?? '채널',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => _openExternalUrl(sub['url'] as String?),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

// =============================================================================
// Tab 5: 지도 (Google Maps — 현재 내 위치 지도)
// =============================================================================
class WorkMapsTab extends StatefulWidget {
  const WorkMapsTab({
    super.key,
    required this.api,
    required this.isActive,
    this.prefillDestination,
    this.onPrefillConsumed,
  });

  final ChoaApiClient api;
  final bool isActive;
  final String? prefillDestination;
  final VoidCallback? onPrefillConsumed;

  @override
  State<WorkMapsTab> createState() => _WorkMapsTabState();
}

class _WorkMapsTabState extends State<WorkMapsTab> {
  static const MethodChannel _locationChannel = MethodChannel(
    'choa.info/location',
  );
  static const String _prefLatKey = 'work_maps_last_lat';
  static const String _prefLngKey = 'work_maps_last_lng';
  static const double _defaultLat = 37.5665;
  static const double _defaultLng = 126.9780;

  final _searchCtrl = TextEditingController();
  WebViewController? _webController;
  String? _loadedEmbedUrl;

  bool _initialized = false;
  bool _locating = false;
  bool _searching = false;
  bool _loadedQuickLocations = false;
  String _mapType = 'm'; // m: 일반, k: 위성
  int _zoom = 15;

  double? _myLat;
  double? _myLng;
  double? _focusLat = _defaultLat;
  double? _focusLng = _defaultLng;
  String _focusQuery = '';
  String _locationLabel = '서울 (기본 위치)';
  String? _geoNotice;

  List<String> _calendarLocations = const [];
  List<Map<String, dynamic>> _places = const [];
  int _selectedPlaceIdx = -1;

  @override
  void initState() {
    super.initState();
    _applyPrefillIfAny();
    if (widget.isActive) {
      _activateTab();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WorkMapsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prefillDestination != null &&
        widget.prefillDestination != oldWidget.prefillDestination) {
      _applyPrefillIfAny();
    }
    if (widget.isActive && !oldWidget.isActive) {
      _activateTab();
    }
  }

  void _activateTab() {
    if (!_loadedQuickLocations) {
      _loadCalendarLocations();
    }
    if (!_initialized) {
      _initialized = true;
      _bootstrapMap();
    }
  }

  void _applyPrefillIfAny() {
    final dest = widget.prefillDestination?.trim();
    if (dest != null && dest.isNotEmpty) {
      _searchCtrl.text = dest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onPrefillConsumed?.call();
        if (mounted) _search();
      });
    }
  }

  Future<void> _bootstrapMap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedLat = prefs.getDouble(_prefLatKey);
      final savedLng = prefs.getDouble(_prefLngKey);
      if (savedLat != null && savedLng != null && mounted) {
        setState(() {
          _myLat = savedLat;
          _myLng = savedLng;
          if (_focusQuery.isEmpty) {
            _focusLat = savedLat;
            _focusLng = savedLng;
            _zoom = 16;
            _locationLabel =
                '최근 내 위치 (${savedLat.toStringAsFixed(4)}, ${savedLng.toStringAsFixed(4)})';
          }
        });
      }
    } catch (_) {}

    _syncWebView();
    if (_focusQuery.isEmpty) {
      await _requestMyLocation();
    }
  }

  String _buildEmbedUrl() {
    final params = <String, String>{
      'hl': 'ko',
      'z': '$_zoom',
      't': _mapType == 'k' ? 'k' : 'm',
      'output': 'embed',
    };
    if (_focusLat != null && _focusLng != null) {
      final coord =
          '${_focusLat!.toStringAsFixed(6)},${_focusLng!.toStringAsFixed(6)}';
      params['q'] = _focusQuery.isNotEmpty ? '$_focusQuery @$coord' : coord;
      params['ll'] = coord;
    } else if (_focusQuery.isNotEmpty) {
      params['q'] = _focusQuery;
    } else {
      final coord = '$_defaultLat,$_defaultLng';
      params['q'] = coord;
      params['ll'] = coord;
    }
    return Uri.https('maps.google.com', '/maps', params).toString();
  }

  String _buildExternalMapUrl() {
    if (_focusQuery.isNotEmpty) {
      return Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': _focusQuery,
      }).toString();
    }
    final lat = _focusLat ?? _defaultLat;
    final lng = _focusLng ?? _defaultLng;
    return Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}',
    }).toString();
  }

  String _buildDirectionsUrl(String destination) {
    final params = <String, String>{
      'api': '1',
      'destination': destination,
    };
    if (_myLat != null && _myLng != null) {
      params['origin'] =
          '${_myLat!.toStringAsFixed(6)},${_myLng!.toStringAsFixed(6)}';
    }
    return Uri.https('www.google.com', '/maps/dir/', params).toString();
  }

  void _syncWebView() {
    if (WebViewPlatform.instance == null) return;
    final url = _buildEmbedUrl();
    if (_webController == null) {
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0x00000000))
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (req) {
              final u = req.url;
              if (u.startsWith('https://maps.google.com/') ||
                  u.startsWith('https://www.google.com/maps') ||
                  u.startsWith('https://maps.gstatic.com/')) {
                return NavigationDecision.navigate;
              }
              return NavigationDecision.prevent;
            },
          ),
        );
      _webController = ctrl;
    }
    if (_loadedEmbedUrl != url) {
      _loadedEmbedUrl = url;
      _webController!.loadRequest(Uri.parse(url));
    }
  }

  Future<void> _requestMyLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _geoNotice = null;
    });
    try {
      final raw = await _locationChannel
          .invokeMethod<dynamic>('getCurrentLocation')
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      final res = raw is Map
          ? Map<String, dynamic>.from(raw)
          : const <String, dynamic>{};
      final lat = (res['lat'] as num?)?.toDouble();
      final lng = (res['lng'] as num?)?.toDouble();
      if (res['ok'] == true && lat != null && lng != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setDouble(_prefLatKey, lat);
          await prefs.setDouble(_prefLngKey, lng);
        } catch (_) {}
        setState(() {
          _myLat = lat;
          _myLng = lng;
          _focusLat = lat;
          _focusLng = lng;
          _focusQuery = '';
          _zoom = 16;
          _searchCtrl.clear();
          _places = const [];
          _selectedPlaceIdx = -1;
          _locationLabel =
              '현재 위치 (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';
          _geoNotice = null;
          _locating = false;
        });
        _syncWebView();
      } else {
        setState(() {
          _geoNotice = (res['message'] as String?) ??
              '현재 위치를 확인하지 못해 기본 위치 지도를 표시합니다.';
          _locating = false;
        });
        _syncWebView();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _geoNotice = '위치 권한을 확인한 뒤 "내 위치" 버튼을 눌러주세요.';
        _locating = false;
      });
      _syncWebView();
    }
  }

  Future<void> _loadCalendarLocations() async {
    _loadedQuickLocations = true;
    try {
      final data = await widget.api.getWorkCalendar();
      if (!mounted) return;
      if (data['ok'] == true) {
        final raw = (data['events'] as List<dynamic>?) ?? const [];
        final locs = <String>{};
        for (final item in raw.whereType<Map<String, dynamic>>()) {
          final loc = (item['location'] as String?)?.trim() ?? '';
          if (loc.isNotEmpty) locs.add(loc);
        }
        setState(() => _calendarLocations = locs.take(8).toList());
      }
    } catch (_) {}
  }

  Future<void> _search() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) {
      if (_myLat != null && _myLng != null) {
        setState(() {
          _focusLat = _myLat;
          _focusLng = _myLng;
          _focusQuery = '';
          _zoom = 16;
          _places = const [];
          _selectedPlaceIdx = -1;
          _locationLabel =
              '현재 위치 (${_myLat!.toStringAsFixed(4)}, ${_myLng!.toStringAsFixed(4)})';
        });
        _syncWebView();
      }
      return;
    }
    if (_searching) return;

    setState(() {
      _searching = true;
      _focusLat = null;
      _focusLng = null;
      _focusQuery = query;
      _zoom = 15;
      _selectedPlaceIdx = -1;
      _locationLabel = query;
    });
    _syncWebView();

    try {
      final placeData = await widget.api.searchWorkMapsPlaces(query);
      if (!mounted) return;
      final places = ((placeData['places'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      setState(() {
        _places = places;
        if (places.isNotEmpty) {
          final first = places.first;
          _selectedPlaceIdx = 0;
          final lat = (first['lat'] as num?)?.toDouble();
          final lng = (first['lng'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            _focusLat = lat;
            _focusLng = lng;
            _zoom = 16;
          }
          _locationLabel = (first['name'] as String?) ?? query;
        }
        _searching = false;
      });
      _syncWebView();
    } catch (_) {
      if (!mounted) return;
      setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListView(
      key: const ValueKey<String>('work_maps_list'),
      padding: ChoaLayout.pagePadding,
      children: [
        Row(
          children: [
            const Icon(Icons.map_outlined, size: 20, color: _kWorkAccent),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Google 지도',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    _locating ? '현재 위치 확인 중...' : _locationLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '내 위치로 이동',
              onPressed: _locating ? null : _requestMyLocation,
              icon: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 20),
            ),
            IconButton(
              tooltip: 'Google 지도 앱에서 열기',
              onPressed: () => _openExternalUrl(_buildExternalMapUrl()),
              icon: const Icon(Icons.open_in_new_rounded, size: 19),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: '장소·주소 검색 (예: 강남역, 스타벅스)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _searchCtrl.text.isNotEmpty ||
                          _focusQuery.isNotEmpty
                      ? IconButton(
                          tooltip: '내 위치로 복귀',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            _search();
                          },
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _kWorkAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: _searching ? null : _search,
              child: Text(_searching ? '...' : '검색'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: const Text('일반 지도', style: TextStyle(fontSize: 12)),
              selected: _mapType == 'm',
              onSelected: (sel) {
                if (!sel) return;
                setState(() => _mapType = 'm');
                _syncWebView();
              },
            ),
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: const Text('위성 지도', style: TextStyle(fontSize: 12)),
              selected: _mapType == 'k',
              onSelected: (sel) {
                if (!sel) return;
                setState(() => _mapType = 'k');
                _syncWebView();
              },
            ),
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.my_location_rounded, size: 15),
              label: const Text('내 위치', style: TextStyle(fontSize: 12)),
              onPressed: _locating ? null : _requestMyLocation,
            ),
          ],
        ),
        if (_geoNotice != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Text(
              _geoNotice!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
          child: Container(
            height: 410,
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: _webController != null
                ? WebViewWidget(controller: _webController!)
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.map_rounded,
                          size: 36,
                          color: _kWorkAccent,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _locationLabel,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        if (_calendarLocations.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '이번 달 일정 장소',
            style: theme.textTheme.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final loc in _calendarLocations)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '📍 $loc',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () {
                    _searchCtrl.text = loc;
                    _search();
                  },
                ),
            ],
          ),
        ],
        if (_places.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '검색 결과 (${_places.length})',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _places.length; i++) ...[
            Builder(
              builder: (context) {
                final p = _places[i];
                final isSelected = i == _selectedPlaceIdx;
                final name = (p['name'] as String?) ?? '장소';
                final address = (p['address'] as String?) ?? '';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? _kWorkAccent.withValues(alpha: 0.10)
                        : cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? _kWorkAccent
                          : cs.outlineVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      final lat = (p['lat'] as num?)?.toDouble();
                      final lng = (p['lng'] as num?)?.toDouble();
                      setState(() {
                        _selectedPlaceIdx = i;
                        _focusLat = lat;
                        _focusLng = lng;
                        _focusQuery = name;
                        _zoom = 16;
                        _locationLabel = name;
                      });
                      _syncWebView();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: _kWorkAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$name${p['rating'] != null ? ' ★${p['rating']}' : ''}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (address.isNotEmpty)
                                  Text(
                                    address,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _openExternalUrl(
                              _buildDirectionsUrl(
                                address.isNotEmpty ? address : name,
                              ),
                            ),
                            child: const Text('길찾기'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ],
    );
  }
}
