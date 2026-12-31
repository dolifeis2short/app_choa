import 'dart:convert';
import 'dart:math' as math;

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

  Future<void> _refreshAll({bool forceRefresh = false}) async {
    _loadedOnce = true;
    await Future.wait([
      _loadCalendar(forceRefresh: forceRefresh),
      _loadTasks(),
    ]);
  }

  Future<void> _loadCalendar({bool forceRefresh = false}) async {
    if (_calLoading) return;
    setState(() {
      _calLoading = true;
      _calError = null;
    });
    try {
      final data = await widget.api.getWorkCalendar(
        month: _ymString(_calMonth),
        forceRefresh: forceRefresh,
      );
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
      onRefresh: () => _refreshAll(forceRefresh: true),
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
// Tab 3: 드라이브 (Google Drive — 내 드라이브 루트 폴더 + 통합 검색)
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
  String _activeQuery = '';
  List<Map<String, dynamic>> _files = const [];
  String? _error;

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
    final trimmed = _searchCtrl.text.trim();
    setState(() {
      _loading = true;
      _error = null;
      _activeQuery = trimmed;
    });
    try {
      final data = trimmed.isNotEmpty
          ? await widget.api.getWorkDrive(
              query: trimmed,
              limit: 30,
            )
          : await widget.api.getWorkDrive(
              type: 'folder',
              rootOnly: true,
              limit: 100,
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
        _error = '드라이브 항목을 불러오지 못했습니다: $e';
        _loading = false;
      });
    }
  }

  void _showRootFolders() {
    _searchCtrl.clear();
    _loadDrive();
  }

  String _mimeBadge(String? mime) {
    final m = (mime ?? '').toLowerCase();
    if (m.contains('folder')) return '폴더';
    if (m.contains('document')) return '문서';
    if (m.contains('spreadsheet')) return '시트';
    if (m.contains('presentation')) return '슬라이드';
    if (m.contains('pdf')) return 'PDF';
    if (m.contains('image/')) return '이미지';
    return '파일';
  }

  String _formatShortDate(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.month}. ${dt.day}. ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isSearching = _activeQuery.isNotEmpty;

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
                  isSearching
                      ? 'Google Drive · 검색 결과 ${_files.length}건'
                      : 'Google Drive · 폴더 ${_files.length}개',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          // Web parity toolbar: [폴더] button + search field + [검색] button
          Row(
            children: [
              InkWell(
                key: const ValueKey<String>('work_drive_folder_btn'),
                borderRadius: BorderRadius.circular(10),
                onTap: _loading ? null : _showRootFolders,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: !isSearching
                        ? _kWorkAccent.withValues(alpha: 0.16)
                        : cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: !isSearching
                          ? _kWorkAccent
                          : cs.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    '폴더',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: !isSearching ? _kWorkAccent : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('work_drive_search_input'),
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 13),
                  onChanged: (val) {
                    setState(() {});
                    if (val.trim().isEmpty && _activeQuery.isNotEmpty) {
                      _loadDrive();
                    }
                  },
                  onSubmitted: (_) => _loadDrive(),
                  decoration: InputDecoration(
                    hintText: '드라이브 파일명 · 내용 검색...',
                    hintStyle: const TextStyle(fontSize: 12.5),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            tooltip: '검색어 지우기',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: _showRootFolders,
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                key: const ValueKey<String>('work_drive_search_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: _kWorkAccent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(52, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _loading ? null : _loadDrive,
                child: const Text(
                  '검색',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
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
              isSearching ? '검색 조건에 맞는 항목이 없습니다.' : '표시할 폴더가 없습니다.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else
            for (final f in _files) ...[
              Builder(
                builder: (context) {
                  final mime = (f['mimeType'] as String?) ?? '';
                  final isFolder =
                      mime == 'application/vnd.google-apps.folder';
                  final owner = ((f['owner'] as String?) ?? '').trim();
                  final modified = _formatShortDate(
                    f['modifiedTime'] as String?,
                  );
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(
                        ChoaLayout.cardRadius,
                      ),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        ChoaLayout.cardRadius,
                      ),
                      onTap: () =>
                          _openExternalUrl(f['webViewLink'] as String?),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isFolder
                                  ? Icons.folder_rounded
                                  : Icons.insert_drive_file_outlined,
                              size: 20,
                              color: isFolder
                                  ? const Color(0xFFF59E0B)
                                  : _kWorkAccent,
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
                                    '소유자: ${owner.isNotEmpty ? owner : '내 드라이브'}',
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
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _kWorkAccent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _mimeBadge(mime),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: _kWorkAccent,
                                    ),
                                  ),
                                ),
                                if (modified.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    modified,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 10.5,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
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
      ),
    );
  }
}

// =============================================================================
// Tab 4: 유튜브 (YouTube — 좋아요 / 구독 채널 / 내 재생목록 3탭 + 검색 + 페이징 + Doc 저장)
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

enum _YouTubeSubTab { likes, subs, playlists }

class _WorkYouTubeTabState extends State<WorkYouTubeTab> {
  final _searchCtrl = TextEditingController();
  bool _loadedOnce = false;
  bool _loading = false;
  bool _loadingMoreVideos = false;
  bool _loadingMoreSubs = false;
  _YouTubeSubTab _activeSubTab = _YouTubeSubTab.likes;
  String _searchQuery = '';

  List<Map<String, dynamic>> _videos = const [];
  String? _videosNextPageToken;
  int _videosTotal = 0;

  List<Map<String, dynamic>> _subscriptions = const [];
  String? _subsNextPageToken;
  int _subsTotal = 0;

  List<Map<String, dynamic>> _playlists = const [];
  int _playlistsTotal = 0;

  final Set<String> _archivedIds = <String>{};
  final Set<String> _archivingIds = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadYouTube();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WorkYouTubeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _loadYouTube();
    }
  }

  int _toInt(dynamic val, [int fallback = 0]) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val?.toString() ?? '') ?? fallback;
  }

  List<Map<String, dynamic>> _mergeUniqueById(
    List<Map<String, dynamic>> existing,
    List<dynamic> incoming,
  ) {
    final result = List<Map<String, dynamic>>.from(existing);
    final seen = <String>{
      for (final item in existing)
        ((item['id'] ?? item['url'] ?? item['title']) ?? '').toString(),
    };
    for (final raw in incoming) {
      if (raw is! Map<String, dynamic>) continue;
      final key = ((raw['id'] ?? raw['url'] ?? raw['title']) ?? '').toString();
      if (key.isEmpty || seen.add(key)) {
        result.add(raw);
      }
    }
    return result;
  }

  Future<void> _loadYouTube() async {
    if (_loading) return;
    _loadedOnce = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.getWorkYouTube(
        limit: 50,
        allSubscriptions: true,
        allPlaylists: true,
      );
      if (!mounted) return;
      if (data['ok'] == true) {
        final rawVideos =
            ((data['videos'] ?? data['items']) as List<dynamic>?) ?? const [];
        final videos = rawVideos.whereType<Map<String, dynamic>>().toList();
        final nextVidToken = (data['videosNextPageToken'] as String?)?.trim();
        final rawVidTotal = _toInt(
          data['videosTotal'] ?? data['videosCount'],
          videos.length,
        );

        final rawSubs = (data['subscriptions'] as List<dynamic>?) ?? const [];
        final subs = rawSubs.whereType<Map<String, dynamic>>().toList();
        final nextSubToken =
            (data['subscriptionsNextPageToken'] as String?)?.trim();
        final rawSubTotal = _toInt(
          data['subscriptionsTotal'] ?? data['subscriptionsCount'],
          subs.length,
        );

        final rawPlaylists = (data['playlists'] as List<dynamic>?) ?? const [];
        final playlists = rawPlaylists.whereType<Map<String, dynamic>>().toList();
        final rawPlTotal = _toInt(
          data['playlistsTotal'] ?? data['playlistsCount'],
          playlists.length,
        );

        setState(() {
          _videos = videos;
          _videosNextPageToken =
              (nextVidToken != null && nextVidToken.isNotEmpty)
                  ? nextVidToken
                  : null;
          _videosTotal = _videosNextPageToken != null
              ? (rawVidTotal > videos.length ? rawVidTotal : videos.length)
              : videos.length;

          _subscriptions = subs;
          _subsNextPageToken = (nextSubToken != null && nextSubToken.isNotEmpty)
              ? nextSubToken
              : null;
          _subsTotal = _subsNextPageToken != null
              ? (rawSubTotal > subs.length ? rawSubTotal : subs.length)
              : subs.length;

          _playlists = playlists;
          _playlistsTotal = rawPlTotal > playlists.length
              ? rawPlTotal
              : playlists.length;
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

  Future<void> _loadMoreVideos({required bool loadAll}) async {
    if (_videosNextPageToken == null || _loadingMoreVideos) return;
    setState(() => _loadingMoreVideos = true);
    try {
      var guard = 0;
      final maxLoops = loadAll ? 3 : 2;
      while (_videosNextPageToken != null && guard < maxLoops) {
        guard += 1;
        final data = await widget.api.getWorkYouTube(
          section: 'videos',
          limit: 50,
          pageToken: _videosNextPageToken,
          all: loadAll,
          allSubscriptions: false,
          allPlaylists: false,
        );
        if (!mounted) return;
        if (data['ok'] != true) {
          throw Exception(
            (data['message'] as String?) ?? '추가 좋아요 영상을 불러오지 못했습니다.',
          );
        }
        final prevLen = _videos.length;
        final incoming = (data['videos'] as List<dynamic>?) ?? const [];
        final merged = _mergeUniqueById(_videos, incoming);
        final nextToken = (data['videosNextPageToken'] as String?)?.trim();
        final nextTotal = _toInt(data['videosTotal'], _videosTotal);
        setState(() {
          _videos = merged;
          _videosNextPageToken =
              (nextToken != null && nextToken.isNotEmpty) ? nextToken : null;
          if (_videosNextPageToken == null) {
            _videosTotal = merged.length;
          } else if (nextTotal > _videosTotal) {
            _videosTotal = nextTotal;
          }
        });
        if (!loadAll && merged.length > prevLen) break;
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('추가 영상 조회 실패: $e')),
      );
    } finally {
      if (mounted) setState(() => _loadingMoreVideos = false);
    }
  }

  Future<void> _loadMoreSubscriptions() async {
    if (_subsNextPageToken == null || _loadingMoreSubs) return;
    setState(() => _loadingMoreSubs = true);
    try {
      final data = await widget.api.getWorkYouTube(
        section: 'subscriptions',
        limit: 50,
        pageToken: _subsNextPageToken,
        all: true,
        allSubscriptions: false,
        allPlaylists: false,
      );
      if (!mounted) return;
      if (data['ok'] != true) {
        throw Exception(
          (data['message'] as String?) ?? '구독 채널을 더 불러오지 못했습니다.',
        );
      }
      final incoming = (data['subscriptions'] as List<dynamic>?) ?? const [];
      final merged = _mergeUniqueById(_subscriptions, incoming);
      final nextToken = (data['subscriptionsNextPageToken'] as String?)?.trim();
      final nextTotal = _toInt(data['subscriptionsTotal'], _subsTotal);
      setState(() {
        _subscriptions = merged;
        _subsNextPageToken =
            (nextToken != null && nextToken.isNotEmpty) ? nextToken : null;
        _subsTotal = _subsNextPageToken == null
            ? merged.length
            : (nextTotal > merged.length ? nextTotal : merged.length);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('구독 채널 추가 조회 실패: $e')),
      );
    } finally {
      if (mounted) setState(() => _loadingMoreSubs = false);
    }
  }

  Future<void> _archiveVideo(Map<String, dynamic> video) async {
    final title = (video['title'] as String?) ?? '';
    final url = (video['url'] as String?) ?? '';
    final vid = ((video['id'] ?? url) ?? '').toString();
    if (title.isEmpty || url.isEmpty || _archivingIds.contains(vid)) return;
    setState(() => _archivingIds.add(vid));
    try {
      await widget.api.archiveWorkYouTubeVideo(
        title: title,
        url: url,
        channelTitle: video['channelTitle'] as String?,
      );
      if (!mounted) return;
      setState(() {
        _archivingIds.remove(vid);
        if (vid.isNotEmpty) _archivedIds.add(vid);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Doc에 '[YouTube] $title' 저장 완료")),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _archivingIds.remove(vid));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Doc 저장 실패: $e')),
      );
    }
  }

  String _formatShortDate(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.month}. ${dt.day}. ${two(dt.hour)}:${two(dt.minute)}';
  }

  String get _searchHint {
    switch (_activeSubTab) {
      case _YouTubeSubTab.likes:
        return '좋아요 영상 제목 · 채널 검색...';
      case _YouTubeSubTab.subs:
        return '구독 채널 이름 · 설명 검색...';
      case _YouTubeSubTab.playlists:
        return '재생목록 제목 검색...';
    }
  }

  Widget _buildSubTabChip({
    required Key key,
    required _YouTubeSubTab tab,
    required IconData icon,
    required String label,
    required String badge,
    required ColorScheme cs,
  }) {
    final selected = _activeSubTab == tab;
    return Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _activeSubTab = tab),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? _kWorkAccent.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? _kWorkAccent.withValues(alpha: 0.7)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? _kWorkAccent : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? _kWorkAccent : cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? _kWorkAccent.withValues(alpha: 0.22)
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: selected ? _kWorkAccent : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNetworkThumb({
    required String? url,
    required double width,
    required double height,
    required double radius,
    required IconData fallbackIcon,
    required ColorScheme cs,
    String? fallbackLetter,
  }) {
    final trimmed = (url ?? '').trim();
    Widget fallback() => Container(
          width: width,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: fallbackLetter != null && fallbackLetter.isNotEmpty
              ? Text(
                  fallbackLetter,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurfaceVariant,
                  ),
                )
              : Icon(fallbackIcon, size: 18, color: cs.onSurfaceVariant),
        );

    if (trimmed.isEmpty) return fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        trimmed,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final query = _searchQuery.trim().toLowerCase();

    final vidTotalDisplay = _videosNextPageToken != null
        ? (_videosTotal > _videos.length ? _videosTotal : _videos.length)
        : _videos.length;
    final subTotalDisplay = _subsNextPageToken != null
        ? (_subsTotal > _subscriptions.length
            ? _subsTotal
            : _subscriptions.length)
        : _subscriptions.length;
    final plTotalDisplay = _playlistsTotal > _playlists.length
        ? _playlistsTotal
        : _playlists.length;

    final likesBadge = _videosNextPageToken != null
        ? '${_videos.length}/$vidTotalDisplay'
        : '${_videos.length}';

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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YouTube',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!_loading && _error == null)
                      Text(
                        '좋아요 $likesBadge건 · 구독 $subTotalDisplay개 · 재생목록 $plTotalDisplay개',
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
            // 3 Sub-Tabs matching Web: 좋아요 표시한 영상 / 구독 채널 / 내 재생목록
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                children: [
                  _buildSubTabChip(
                    key: const ValueKey<String>('work_yt_tab_likes'),
                    tab: _YouTubeSubTab.likes,
                    icon: Icons.thumb_up_alt_outlined,
                    label: '좋아요',
                    badge: likesBadge,
                    cs: cs,
                  ),
                  const SizedBox(width: 4),
                  _buildSubTabChip(
                    key: const ValueKey<String>('work_yt_tab_subs'),
                    tab: _YouTubeSubTab.subs,
                    icon: Icons.subscriptions_outlined,
                    label: '구독 채널',
                    badge: '$subTotalDisplay',
                    cs: cs,
                  ),
                  const SizedBox(width: 4),
                  _buildSubTabChip(
                    key: const ValueKey<String>('work_yt_tab_playlists'),
                    tab: _YouTubeSubTab.playlists,
                    icon: Icons.playlist_play_rounded,
                    label: '재생목록',
                    badge: '$plTotalDisplay',
                    cs: cs,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Search field scoped to active sub-tab
            TextField(
              key: const ValueKey<String>('work_yt_search_input'),
              controller: _searchCtrl,
              style: const TextStyle(fontSize: 13),
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: _searchHint,
                hintStyle: const TextStyle(fontSize: 12.5),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: '검색어 지우기',
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_activeSubTab == _YouTubeSubTab.likes)
              ..._buildLikesSection(theme, cs, query, vidTotalDisplay)
            else if (_activeSubTab == _YouTubeSubTab.subs)
              ..._buildSubsSection(theme, cs, query, subTotalDisplay)
            else
              ..._buildPlaylistsSection(theme, cs, query),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildLikesSection(
    ThemeData theme,
    ColorScheme cs,
    String query,
    int vidTotalDisplay,
  ) {
    final filtered = query.isEmpty
        ? _videos
        : _videos.where((v) {
            final title = ((v['title'] as String?) ?? '').toLowerCase();
            final ch = ((v['channelTitle'] as String?) ?? '').toLowerCase();
            return title.contains(query) || ch.contains(query);
          }).toList();

    final statusText = query.isNotEmpty
        ? '검색 결과 ${filtered.length}건 (불러온 ${_videos.length}건 중${_videosNextPageToken != null ? ' · 전체 약 $vidTotalDisplay건' : ''}) · 원클릭 Doc 아카이빙'
        : _videosNextPageToken != null
            ? '현재 ${_videos.length}건 표시 중 (전체 약 $vidTotalDisplay건) · 원클릭 Doc 아카이빙'
            : '좋아요 표시한 영상 전체 ${_videos.length}건을 모두 불러왔습니다. (원클릭 Doc 아카이빙)';

    return [
      Text(
        statusText,
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 11.5,
          color: cs.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
      if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            query.isNotEmpty
                ? "'${_searchQuery.trim()}'와 일치하는 좋아요 영상이 없습니다."
                : '좋아요 표시한 동영상이 없습니다.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        )
      else
        for (final v in filtered)
          Builder(
            builder: (context) {
              final vid = ((v['id'] ?? v['url']) ?? '').toString();
              final isSaved = _archivedIds.contains(vid);
              final isSaving = _archivingIds.contains(vid);
              final ch = ((v['channelTitle'] as String?) ?? 'YouTube').trim();
              final dateStr = _formatShortDate(v['publishedAt'] as String?);
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _openExternalUrl(v['url'] as String?),
                      child: _buildNetworkThumb(
                        url: v['thumbnail'] as String?,
                        width: 72,
                        height: 42,
                        radius: 8,
                        fallbackIcon: Icons.play_arrow_rounded,
                        cs: cs,
                      ),
                    ),
                    const SizedBox(width: 10),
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
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (ch.isNotEmpty) ch,
                                if (dateStr.isNotEmpty) dateStr,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                      onPressed:
                          (isSaved || isSaving) ? null : () => _archiveVideo(v),
                      child: Text(
                        isSaving
                            ? '저장 중'
                            : isSaved
                                ? '저장됨'
                                : 'Doc 저장',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      if (_videosNextPageToken != null || _loadingMoreVideos) ...[
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey<String>('work_yt_likes_more_btn'),
                onPressed: _loadingMoreVideos
                    ? null
                    : () => _loadMoreVideos(loadAll: false),
                child: Text(
                  _loadingMoreVideos ? '불러오는 중...' : '더 불러오기 (+50)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonal(
                key: const ValueKey<String>('work_yt_likes_all_btn'),
                onPressed: _loadingMoreVideos
                    ? null
                    : () => _loadMoreVideos(loadAll: true),
                child: Text(
                  _loadingMoreVideos ? '불러오는 중...' : '모두 불러오기',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _buildSubsSection(
    ThemeData theme,
    ColorScheme cs,
    String query,
    int subTotalDisplay,
  ) {
    final filtered = query.isEmpty
        ? _subscriptions
        : _subscriptions.where((s) {
            final title = ((s['title'] as String?) ?? '').toLowerCase();
            final desc = ((s['description'] as String?) ?? '').toLowerCase();
            return title.contains(query) || desc.contains(query);
          }).toList();

    final statusText = query.isNotEmpty
        ? '구독 채널 검색 결과 ${filtered.length}개 (전체 ${_subscriptions.length}개 중)'
        : _subsNextPageToken != null
            ? '현재 ${_subscriptions.length}개 표시 중 (전체 약 $subTotalDisplay개 · 가나다순)'
            : '구독 중인 채널 전체 ${_subscriptions.length}개 (가나다순)';

    return [
      Text(
        statusText,
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 11.5,
          color: cs.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
      if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            query.isNotEmpty
                ? "'${_searchQuery.trim()}'와 일치하는 구독 채널이 없습니다."
                : '표시할 구독 채널이 없습니다.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        )
      else
        for (final sub in filtered)
          Builder(
            builder: (context) {
              final title = ((sub['title'] as String?) ?? '채널').trim();
              final desc = ((sub['description'] as String?) ?? '').trim();
              final initial =
                  title.isNotEmpty ? title.substring(0, 1).toUpperCase() : 'Y';
              return Container(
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
                  onTap: () => _openExternalUrl(sub['url'] as String?),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        _buildNetworkThumb(
                          url: sub['thumbnail'] as String?,
                          width: 36,
                          height: 36,
                          radius: 18,
                          fallbackIcon: Icons.person_outline_rounded,
                          fallbackLetter: initial,
                          cs: cs,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (desc.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  desc,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: _kWorkAccent,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      if (_subsNextPageToken != null || _loadingMoreSubs) ...[
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey<String>('work_yt_subs_more_btn'),
            onPressed: _loadingMoreSubs ? null : _loadMoreSubscriptions,
            child: Text(
              _loadingMoreSubs ? '불러오는 중...' : '구독 채널 더 불러오기',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildPlaylistsSection(
    ThemeData theme,
    ColorScheme cs,
    String query,
  ) {
    final filtered = query.isEmpty
        ? _playlists
        : _playlists.where((p) {
            final title = ((p['title'] as String?) ?? '').toLowerCase();
            return title.contains(query);
          }).toList();

    final statusText = query.isNotEmpty
        ? '재생목록 검색 결과 ${filtered.length}개 (전체 ${_playlists.length}개 중)'
        : '내 재생목록 전체 ${_playlists.length}개';

    return [
      Text(
        statusText,
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 11.5,
          color: cs.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
      if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            query.isNotEmpty
                ? "'${_searchQuery.trim()}'와 일치하는 재생목록이 없습니다."
                : '표시할 재생목록이 없습니다.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        )
      else
        for (final pl in filtered)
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
              onTap: () => _openExternalUrl(pl['url'] as String?),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    _buildNetworkThumb(
                      url: pl['thumbnail'] as String?,
                      width: 60,
                      height: 36,
                      radius: 7,
                      fallbackIcon: Icons.playlist_play_rounded,
                      cs: cs,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (pl['title'] as String?) ?? '재생목록',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '동영상 ${_toInt(pl['itemCount'])}개',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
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
    ];
  }
}

// =============================================================================
// Tab 5: 지도 (인터랙티브 Google 지도 — 내 위치 GPS + 핀 클릭 + 원탭 이동시간)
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
  bool _mapPageReady = false;

  bool _initialized = false;
  bool _locating = false;
  bool _searching = false;
  bool _routeLoading = false;
  bool _loadedQuickLocations = false;
  int _routeReqSeq = 0;

  String _mapType = 'm'; // m: 일반, k: 위성
  String _routeMode = 'TRANSIT'; // TRANSIT | DRIVE | WALK

  double? _myLat;
  double? _myLng;
  double? _gpsAccuracy;
  double? _focusLat = _defaultLat;
  double? _focusLng = _defaultLng;
  String _focusQuery = '';
  String _locationLabel = '서울 (기본 위치)';
  String? _geoNotice;

  List<String> _calendarLocations = const [];
  List<Map<String, dynamic>> _places = const [];
  int _selectedPlaceIdx = -1;
  Map<String, dynamic>? _selectedPlace;
  Map<String, dynamic>? _routeResult;
  bool _detailLoading = false;
  String? _detailError;
  int _detailReqSeq = 0;
  List<Map<String, dynamic>> _nearbyCandidates = const [];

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
        if (mounted) _search(autoRouteFirst: true);
      });
    }
  }

  static double? _calcDistanceMeters(
    double? lat1,
    double? lng1,
    double? lat2,
    double? lng2,
  ) {
    if (lat1 == null || lng1 == null || lat2 == null || lng2 == null) {
      return null;
    }
    const earthRadius = 6371000.0;
    double toRad(double d) => d * math.pi / 180.0;
    final dLat = toRad(lat2 - lat1);
    final dLng = toRad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(toRad(lat1)) *
            math.cos(toRad(lat2)) *
            math.pow(math.sin(dLng / 2), 2);
    return 2 * earthRadius * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static String _formatMeters(double? meters) {
    if (meters == null || !meters.isFinite || meters < 0) return '';
    if (meters < 1000) return '${meters.round()}m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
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
            _locationLabel =
                '최근 내 위치 (${savedLat.toStringAsFixed(4)}, ${savedLng.toStringAsFixed(4)})';
          }
        });
      }
    } catch (_) {}

    _ensureWebViewInitialized();
    _pushStateToMap(fit: false);
    if (_focusQuery.isEmpty) {
      await _requestMyLocation();
    }
  }

  String _buildInteractiveMapHtml() {
    final initLat = _focusLat ?? _defaultLat;
    final initLng = _focusLng ?? _defaultLng;
    return '''
<!doctype html>
<html lang="ko">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no" />
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/leaflet@1.9.4/dist/leaflet.css" />
  <script src="https://cdn.jsdelivr.net/npm/leaflet@1.9.4/dist/leaflet.js"></script>
  <style>
    html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #e2e8f0; }
    .gps-wrap { position: relative; width: 22px; height: 22px; }
    .gps-pulse { position: absolute; inset: -6px; border-radius: 50%; background: rgba(37,99,235,0.28); animation: pulse 2s ease-out infinite; }
    .gps-dot { position: absolute; inset: 3px; border-radius: 50%; background: #2563eb; border: 3px solid #fff; box-shadow: 0 2px 6px rgba(37,99,235,0.55); }
    @keyframes pulse { 0% { transform: scale(.75); opacity: .9; } 100% { transform: scale(1.9); opacity: 0; } }
    .pin { width: 30px; height: 30px; border-radius: 50% 50% 50% 0; transform: rotate(-45deg); background: #dc2626; border: 2.5px solid #fff; box-shadow: 0 3px 8px rgba(15,23,42,.38); display: flex; align-items: center; justify-content: center; }
    .pin span { transform: rotate(45deg); color: #fff; font-size: 12px; font-weight: 800; }
    .pin.active { background: #2563eb; transform: rotate(-45deg) scale(1.16); }
    .pin.custom { background: #0f766e; }
    .pop-title { font-weight: 800; font-size: 13px; color: #0f172a; margin-bottom: 2px; }
    .pop-sub { font-size: 11px; color: #475569; margin-bottom: 6px; }
    .pop-btn { border: 0; border-radius: 7px; padding: 5px 9px; background: #2563eb; color: #fff; font-size: 11px; font-weight: 700; }
  </style>
</head>
<body>
  <div id="map"></div>
  <script>
    const map = L.map('map', { center: [$initLat, $initLng], zoom: 15, zoomControl: true });
    const street = L.tileLayer('https://mt{s}.google.com/vt/lyrs=m&hl=ko&x={x}&y={y}&z={z}', { subdomains: ['0','1','2','3'], maxZoom: 20 });
    const sat = L.tileLayer('https://mt{s}.google.com/vt/lyrs=y&hl=ko&x={x}&y={y}&z={z}', { subdomains: ['0','1','2','3'], maxZoom: 20 });
    street.addTo(map);
    let gpsMarker = null, gpsCircle = null, pinMarkers = [], customMarker = null, routeLine = null;
    function postMsg(obj) { try { window.ChoaMapBridge.postMessage(JSON.stringify(obj)); } catch (_) {} }
    function esc(s) { return String(s||'').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
    function decodePoly(enc) {
      if (!enc) return [];
      const out = []; let i = 0, lat = 0, lng = 0;
      while (i < enc.length) {
        let b, sh = 0, r = 0;
        do { b = enc.charCodeAt(i++) - 63; r |= (b & 31) << sh; sh += 5; } while (b >= 32 && i < enc.length);
        lat += (r & 1) ? ~(r >> 1) : (r >> 1);
        sh = 0; r = 0;
        do { b = enc.charCodeAt(i++) - 63; r |= (b & 31) << sh; sh += 5; } while (b >= 32 && i < enc.length);
        lng += (r & 1) ? ~(r >> 1) : (r >> 1);
        out.push([lat / 1e5, lng / 1e5]);
      }
      return out;
    }
    map.on('click', (ev) => {
      postMsg({ type: 'mapClick', lat: ev.latlng.lat, lng: ev.latlng.lng });
    });
    window.choaApplyState = function(st) {
      if (st.mapType === 'k') {
        if (map.hasLayer(street)) map.removeLayer(street);
        if (!map.hasLayer(sat)) sat.addTo(map);
      } else {
        if (map.hasLayer(sat)) map.removeLayer(sat);
        if (!map.hasLayer(street)) street.addTo(map);
      }
      if (typeof st.myLat === 'number' && typeof st.myLng === 'number') {
        if (gpsMarker) gpsMarker.setLatLng([st.myLat, st.myLng]);
        else {
          gpsMarker = L.marker([st.myLat, st.myLng], {
            icon: L.divIcon({ className: '', html: '<div class="gps-wrap"><span class="gps-pulse"></span><span class="gps-dot"></span></div>', iconSize: [22,22], iconAnchor: [11,11] }),
            zIndexOffset: 900
          }).addTo(map);
        }
        gpsMarker.bindPopup('<div class="pop-title">📍 현재 내 위치</div><div class="pop-sub">' + st.myLat.toFixed(5) + ', ' + st.myLng.toFixed(5) + '</div>');
        if (typeof st.accuracy === 'number' && st.accuracy > 0) {
          const rad = Math.min(st.accuracy, 1500);
          if (gpsCircle) gpsCircle.setLatLng([st.myLat, st.myLng]).setRadius(rad);
          else gpsCircle = L.circle([st.myLat, st.myLng], { radius: rad, color: '#2563eb', weight: 1.5, fillColor: '#3b82f6', fillOpacity: 0.14, interactive: false }).addTo(map);
        }
      }
      pinMarkers.forEach(m => map.removeLayer(m));
      pinMarkers = [];
      const bounds = [];
      if (typeof st.myLat === 'number' && typeof st.myLng === 'number') bounds.push([st.myLat, st.myLng]);
      (st.places || []).forEach((p, idx) => {
        if (typeof p.lat !== 'number' || typeof p.lng !== 'number') return;
        const active = idx === st.selectedIdx;
        const m = L.marker([p.lat, p.lng], {
          icon: L.divIcon({ className: '', html: '<div class="pin' + (active ? ' active' : '') + '"><span>' + (idx + 1) + '</span></div>', iconSize: [30,30], iconAnchor: [15,30], popupAnchor: [0,-30] }),
          zIndexOffset: active ? 700 : 400
        }).addTo(map);
        m.bindPopup('<div class="pop-title">' + (idx + 1) + '. ' + esc(p.name) + '</div><div class="pop-sub">' + esc(p.address || '') + '</div><button class="pop-btn" onclick="window.choaRouteIdx(' + idx + ')">🚇 이동시간 계산</button>');
        m.on('click', () => postMsg({ type: 'pinClick', index: idx }));
        pinMarkers.push(m);
        bounds.push([p.lat, p.lng]);
        if (active && st.openPopup) m.openPopup();
      });
      if (customMarker) { map.removeLayer(customMarker); customMarker = null; }
      if (st.customPlace && typeof st.customPlace.lat === 'number' && typeof st.customPlace.lng === 'number') {
        const cp = st.customPlace;
        customMarker = L.marker([cp.lat, cp.lng], {
          icon: L.divIcon({ className: '', html: '<div class="pin custom"><span>핀</span></div>', iconSize: [30,30], iconAnchor: [15,30], popupAnchor: [0,-30] }),
          zIndexOffset: 750
        }).addTo(map);
        customMarker.bindPopup('<div class="pop-title">📍 ' + esc(cp.name || '지도 선택 지점') + '</div><div class="pop-sub">' + esc(cp.address || (cp.lat.toFixed(5) + ', ' + cp.lng.toFixed(5))) + '</div><button class="pop-btn" onclick="window.choaRouteCustom()">🚇 이동시간 계산</button>');
        if (st.openPopup) customMarker.openPopup();
        bounds.push([cp.lat, cp.lng]);
      }
      if (routeLine) { map.removeLayer(routeLine); routeLine = null; }
      if (st.route) {
        let pts = decodePoly(st.route.encodedPolyline || '');
        const exact = pts.length >= 2;
        if (!exact && typeof st.myLat === 'number' && typeof st.myLng === 'number' && typeof st.route.destLat === 'number' && typeof st.route.destLng === 'number') {
          pts = [[st.myLat, st.myLng], [st.route.destLat, st.route.destLng]];
        }
        if (pts.length >= 2) {
          const colors = { TRANSIT: '#2563eb', DRIVE: '#0f766e', WALK: '#d97706' };
          routeLine = L.polyline(pts, { color: colors[st.route.mode] || '#2563eb', weight: exact ? 5 : 3.5, opacity: 0.9, dashArray: exact ? null : '8 8' }).addTo(map);
          map.fitBounds(routeLine.getBounds(), { padding: [44, 44], maxZoom: 16 });
          return;
        }
      }
      if (st.fit && bounds.length >= 2) {
        map.fitBounds(bounds, { padding: [44, 44], maxZoom: 16 });
      } else if (st.flyTo && typeof st.flyLat === 'number' && typeof st.flyLng === 'number') {
        map.flyTo([st.flyLat, st.flyLng], st.zoom || 16, { duration: 0.55 });
      }
    };
    window.choaRouteIdx = (idx) => postMsg({ type: 'routePin', index: idx });
    window.choaRouteCustom = () => postMsg({ type: 'routeCustom' });
    postMsg({ type: 'ready' });
  </script>
</body>
</html>
''';
  }

  void _ensureWebViewInitialized() {
    if (WebViewPlatform.instance == null || _webController != null) return;
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel(
        'ChoaMapBridge',
        onMessageReceived: (JavaScriptMessage msg) {
          _handleMapBridgeMessage(msg.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _mapPageReady = true;
            _pushStateToMap(fit: false);
          },
        ),
      );
    _webController = ctrl;
    ctrl.loadHtmlString(
      _buildInteractiveMapHtml(),
      baseUrl: 'https://work.choa.info/',
    );
  }

  void _handleMapBridgeMessage(String raw) {
    if (!mounted) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final type = decoded['type'] as String? ?? '';
      if (type == 'ready') {
        _mapPageReady = true;
        _pushStateToMap(fit: false);
      } else if (type == 'pinClick') {
        final idx = (decoded['index'] as num?)?.toInt() ?? -1;
        if (idx >= 0 && idx < _places.length) {
          _selectPlace(idx, pan: false, openPopup: true, autoRoute: false);
        }
      } else if (type == 'routePin') {
        final idx = (decoded['index'] as num?)?.toInt() ?? -1;
        if (idx >= 0 && idx < _places.length) {
          _selectPlace(idx, pan: false, openPopup: true, autoRoute: true);
        }
      } else if (type == 'routeCustom') {
        if (_selectedPlace != null) {
          _computeOneTapRoute(_selectedPlace!, mode: _routeMode);
        }
      } else if (type == 'mapClick') {
        final lat = (decoded['lat'] as num?)?.toDouble();
        final lng = (decoded['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          _lookupNearbyPlace(lat, lng);
        }
      }
    } catch (_) {}
  }

  Future<void> _lookupNearbyPlace(double lat, double lng) async {
    final seq = ++_detailReqSeq;
    final customPlace = <String, dynamic>{
      'id': 'custom-${lat.toStringAsFixed(5)}-${lng.toStringAsFixed(5)}',
      'name': '지도 선택 지점',
      'address': '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
      'category': '주변 장소 확인 중...',
      'lat': lat,
      'lng': lng,
      'isCustom': true,
    };
    setState(() {
      _selectedPlaceIdx = -1;
      _selectedPlace = customPlace;
      _nearbyCandidates = const [];
      _detailLoading = true;
      _detailError = null;
      _routeResult = null;
      _focusLat = lat;
      _focusLng = lng;
      _locationLabel =
          '주변 장소 확인 중 (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';
    });
    _pushStateToMap(fit: false, openPopup: true);

    try {
      final data = await widget.api.searchWorkMapsNearby(
        lat: lat,
        lng: lng,
        radius: 90,
        limit: 5,
      );
      if (!mounted || seq != _detailReqSeq) return;
      final rawPlace = data['place'];
      final rawCandidates = (data['candidates'] as List<dynamic>?) ?? const [];
      if (data['ok'] == true &&
          data['found'] == true &&
          rawPlace is Map<String, dynamic>) {
        final matched = Map<String, dynamic>.from(rawPlace)
          ..['isCustom'] = false;
        final candidates = rawCandidates
            .whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final mLat = (matched['lat'] as num?)?.toDouble();
        final mLng = (matched['lng'] as num?)?.toDouble();
        setState(() {
          _selectedPlace = matched;
          _nearbyCandidates = candidates.isNotEmpty ? candidates : [matched];
          _detailLoading = false;
          _detailError = null;
          if (mLat != null && mLng != null) {
            _focusLat = mLat;
            _focusLng = mLng;
          }
          _locationLabel = (matched['name'] as String?) ?? _locationLabel;
        });
        _pushStateToMap(fit: false, openPopup: true);
      } else {
        setState(() {
          customPlace['category'] = '직접 선택';
          _detailLoading = false;
          _detailError = (data['note'] as String?) ??
              (data['message'] as String?) ??
              '이 지점 주변에 등록된 Google 장소 정보가 없습니다.';
          _locationLabel =
              '선택 지점 (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';
        });
      }
    } catch (_) {
      if (!mounted || seq != _detailReqSeq) return;
      setState(() {
        customPlace['category'] = '직접 선택';
        _detailLoading = false;
        _detailError = '주변 장소 정보를 불러오지 못했습니다.';
        _locationLabel =
            '선택 지점 (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';
      });
    }
  }

  Future<void> _loadPlaceDetail(
    Map<String, dynamic> place, {
    int listIdx = -1,
  }) async {
    final placeId = (place['id'] as String?)?.trim() ?? '';
    if (placeId.isEmpty ||
        place['isCustom'] == true ||
        place['reviewsLoaded'] == true) {
      return;
    }
    final seq = ++_detailReqSeq;
    setState(() {
      _detailLoading = true;
      _detailError = null;
    });
    try {
      final data = await widget.api.getWorkMapsPlaceDetail(placeId);
      if (!mounted || seq != _detailReqSeq) return;
      final rawPlace = data['place'];
      if (data['ok'] == true && rawPlace is Map<String, dynamic>) {
        final merged = <String, dynamic>{
          ...place,
          ...rawPlace,
          'reviewsLoaded': true,
          'isCustom': false,
        };
        setState(() {
          _selectedPlace = merged;
          if (listIdx >= 0 &&
              listIdx < _places.length &&
              _places[listIdx]['id'] == placeId) {
            final nextPlaces = List<Map<String, dynamic>>.from(_places);
            nextPlaces[listIdx] = merged;
            _places = nextPlaces;
          }
          _detailLoading = false;
          _detailError = null;
        });
        if (_selectedPlaceIdx < 0) {
          _pushStateToMap(fit: false, openPopup: true);
        }
      } else {
        setState(() {
          _detailLoading = false;
          _detailError =
              (data['message'] as String?) ?? (data['note'] as String?);
        });
      }
    } catch (_) {
      if (!mounted || seq != _detailReqSeq) return;
      setState(() {
        _detailLoading = false;
        _detailError = '상세·리뷰 정보를 불러오지 못했습니다.';
      });
    }
  }

  void _selectNearbyCandidate(Map<String, dynamic> candidate) {
    final lat = (candidate['lat'] as num?)?.toDouble();
    final lng = (candidate['lng'] as num?)?.toDouble();
    setState(() {
      _selectedPlaceIdx = -1;
      _selectedPlace = candidate;
      _routeResult = null;
      _detailError = null;
      if (lat != null && lng != null) {
        _focusLat = lat;
        _focusLng = lng;
      }
      _locationLabel = (candidate['name'] as String?) ?? _locationLabel;
    });
    _pushStateToMap(
      flyTo: lat != null && lng != null,
      flyLat: lat,
      flyLng: lng,
      zoom: 16,
      openPopup: true,
    );
    _loadPlaceDetail(candidate);
  }

  void _pushStateToMap({
    bool fit = false,
    bool flyTo = false,
    double? flyLat,
    double? flyLng,
    int zoom = 16,
    bool openPopup = false,
  }) {
    if (_webController == null || !_mapPageReady) return;
    final destLat = (_selectedPlace?['lat'] as num?)?.toDouble();
    final destLng = (_selectedPlace?['lng'] as num?)?.toDouble();
    final showCustomMarker = _selectedPlace != null &&
        _selectedPlaceIdx < 0 &&
        destLat != null &&
        destLng != null;
    final payload = <String, dynamic>{
      'mapType': _mapType,
      'myLat': _myLat,
      'myLng': _myLng,
      'accuracy': _gpsAccuracy,
      'places': _places
          .map(
            (p) => {
              'name': p['name'] ?? '장소',
              'address': p['address'] ?? '',
              'lat': (p['lat'] as num?)?.toDouble(),
              'lng': (p['lng'] as num?)?.toDouble(),
            },
          )
          .toList(),
      'selectedIdx': _selectedPlaceIdx,
      'customPlace': showCustomMarker
          ? {
              'lat': destLat,
              'lng': destLng,
              'name': _selectedPlace?['name'] ?? '지도 선택 지점',
              'address': _selectedPlace?['address'] ?? '',
            }
          : null,
      'route': _routeResult != null && _routeResult!['found'] == true
          ? {
              'encodedPolyline':
                  (_routeResult!['encodedPolyline'] as String?) ?? '',
              'mode': _routeMode,
              'destLat': destLat,
              'destLng': destLng,
            }
          : null,
      'fit': fit,
      'flyTo': flyTo,
      'flyLat': flyLat,
      'flyLng': flyLng,
      'zoom': zoom,
      'openPopup': openPopup,
    };
    _webController!.runJavaScript(
      'window.choaApplyState && window.choaApplyState(${jsonEncode(payload)});',
    );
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

  String _buildDirectionsUrl(String destination, {String? mode}) {
    final m = (mode ?? _routeMode).toUpperCase();
    final modeMap = const {
      'DRIVE': 'driving',
      'TRANSIT': 'transit',
      'WALK': 'walking',
    };
    final params = <String, String>{
      'api': '1',
      'destination': destination,
      'travelmode': modeMap[m] ?? 'transit',
    };
    if (_myLat != null && _myLng != null) {
      params['origin'] =
          '${_myLat!.toStringAsFixed(6)},${_myLng!.toStringAsFixed(6)}';
    }
    return Uri.https('www.google.com', '/maps/dir/', params).toString();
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
      final acc = (res['accuracy'] as num?)?.toDouble();
      if (res['ok'] == true && lat != null && lng != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setDouble(_prefLatKey, lat);
          await prefs.setDouble(_prefLngKey, lng);
        } catch (_) {}
        final accText = acc != null && acc > 0 ? ' · ±${acc.round()}m' : '';
        setState(() {
          _myLat = lat;
          _myLng = lng;
          _gpsAccuracy = acc;
          if (_selectedPlace == null && _places.isEmpty) {
            _focusLat = lat;
            _focusLng = lng;
            _focusQuery = '';
            _locationLabel =
                '현재 위치 (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}$accText)';
          }
          _geoNotice = null;
          _locating = false;
        });
        _pushStateToMap(flyTo: true, flyLat: lat, flyLng: lng, zoom: 16);
      } else {
        setState(() {
          _geoNotice = (res['message'] as String?) ??
              '현재 위치를 확인하지 못해 기본 위치 지도를 표시합니다.';
          _locating = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _geoNotice = '위치 권한을 확인한 뒤 "내 위치" 버튼을 눌러주세요.';
        _locating = false;
      });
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

  void _selectPlace(
    int idx, {
    bool pan = true,
    bool openPopup = true,
    bool autoRoute = false,
  }) {
    if (idx < 0 || idx >= _places.length) return;
    final p = _places[idx];
    final lat = (p['lat'] as num?)?.toDouble();
    final lng = (p['lng'] as num?)?.toDouble();
    final changed = _selectedPlace?['id'] != p['id'];
    setState(() {
      _selectedPlaceIdx = idx;
      _selectedPlace = p;
      _nearbyCandidates = const [];
      _detailError = null;
      if (changed) _routeResult = null;
      if (lat != null && lng != null) {
        _focusLat = lat;
        _focusLng = lng;
      }
      _locationLabel = (p['name'] as String?) ?? _locationLabel;
    });
    _pushStateToMap(
      flyTo: pan && lat != null && lng != null,
      flyLat: lat,
      flyLng: lng,
      zoom: 16,
      openPopup: openPopup,
    );
    _loadPlaceDetail(p, listIdx: idx);
    if (autoRoute) {
      _computeOneTapRoute(p, mode: _routeMode);
    }
  }

  Future<void> _computeOneTapRoute(
    Map<String, dynamic> place, {
    required String mode,
  }) async {
    final seq = ++_routeReqSeq;
    final nextMode = mode.toUpperCase();
    setState(() {
      _selectedPlace = place;
      _routeMode = nextMode;
      _routeLoading = true;
    });
    final dLat = (place['lat'] as num?)?.toDouble();
    final dLng = (place['lng'] as num?)?.toDouble();
    final dest = dLat != null && dLng != null
        ? '${dLat.toStringAsFixed(6)},${dLng.toStringAsFixed(6)}'
        : ((place['address'] as String?)?.trim().isNotEmpty == true
            ? (place['address'] as String).trim()
            : ((place['name'] as String?) ?? ''));
    final origin = _myLat != null && _myLng != null
        ? '${_myLat!.toStringAsFixed(6)},${_myLng!.toStringAsFixed(6)}'
        : '';
    try {
      final data = await widget.api.computeWorkMapsRoute(
        destination: dest,
        origin: origin,
        mode: nextMode,
      );
      if (!mounted || seq != _routeReqSeq) return;
      setState(() {
        _routeResult = data;
        _routeLoading = false;
      });
      _pushStateToMap(fit: true);
    } catch (e) {
      if (!mounted || seq != _routeReqSeq) return;
      setState(() {
        _routeResult = <String, dynamic>{
          'ok': false,
          'message': '이동시간 계산 실패: $e',
          'directionsUrl': _buildDirectionsUrl(dest, mode: nextMode),
        };
        _routeLoading = false;
      });
    }
  }

  Future<void> _search({bool autoRouteFirst = false}) async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) {
      setState(() {
        _places = const [];
        _selectedPlaceIdx = -1;
        _selectedPlace = null;
        _routeResult = null;
        _focusQuery = '';
        if (_myLat != null && _myLng != null) {
          _focusLat = _myLat;
          _focusLng = _myLng;
          _locationLabel =
              '현재 위치 (${_myLat!.toStringAsFixed(4)}, ${_myLng!.toStringAsFixed(4)})';
        }
      });
      _pushStateToMap(
        flyTo: _myLat != null && _myLng != null,
        flyLat: _myLat,
        flyLng: _myLng,
        zoom: 16,
      );
      return;
    }
    if (_searching) return;

    setState(() {
      _searching = true;
      _focusQuery = query;
      _selectedPlaceIdx = -1;
      _routeResult = null;
      _locationLabel = '"$query" 검색 중...';
    });

    try {
      final placeData = await widget.api.searchWorkMapsPlaces(
        query,
        lat: _myLat,
        lng: _myLng,
        limit: 8,
      );
      if (!mounted) return;
      final places = ((placeData['places'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      setState(() {
        _places = places;
        if (places.isNotEmpty) {
          final first = places.first;
          _selectedPlaceIdx = 0;
          _selectedPlace = first;
          final lat = (first['lat'] as num?)?.toDouble();
          final lng = (first['lng'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            _focusLat = lat;
            _focusLng = lng;
          }
          _locationLabel = '"$query" 결과 ${places.length}건';
        } else {
          _selectedPlace = <String, dynamic>{
            'id': 'query-$query',
            'name': query,
            'address': '',
          };
          _locationLabel = query;
        }
        _nearbyCandidates = const [];
        _detailError = null;
        _searching = false;
      });
      _pushStateToMap(fit: true, openPopup: true);
      if (places.isNotEmpty) {
        _loadPlaceDetail(places.first, listIdx: 0);
      }
      if (autoRouteFirst && _selectedPlace != null) {
        await _computeOneTapRoute(_selectedPlace!, mode: _routeMode);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _searching = false);
    }
  }

  Widget _buildDetailCard(ThemeData theme, ColorScheme cs) {
    final place = _selectedPlace;
    if (place == null) return const SizedBox.shrink();

    final name = (place['name'] as String?) ?? '장소';
    final address = (place['address'] as String?) ?? '';
    final category = (place['category'] as String?) ?? '';
    final phone = (place['phone'] as String?) ?? '';
    final website = (place['website'] as String?) ?? '';
    final mapsUrl = (place['mapsUrl'] as String?) ?? '';
    final reviewsUrl = (place['reviewsUrl'] as String?) ?? mapsUrl;
    final editorialSummary = (place['editorialSummary'] as String?) ?? '';
    final openNow = place['openNow'] as bool?;
    final rating = place['rating'];
    final ratingCount = place['ratingCount'];
    final isCustom = place['isCustom'] == true;
    final openingHours = ((place['openingHours'] as List<dynamic>?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    final reviews = ((place['reviews'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final dLat = (place['lat'] as num?)?.toDouble();
    final dLng = (place['lng'] as num?)?.toDouble();
    final straightDist = _formatMeters(
      _calcDistanceMeters(_myLat, _myLng, dLat, dLng),
    );
    final destForLink = dLat != null && dLng != null
        ? '${dLat.toStringAsFixed(6)},${dLng.toStringAsFixed(6)}'
        : (address.isNotEmpty ? address : name);
    final dirUrl = (_routeResult?['directionsUrl'] as String?) ??
        (_routeResult?['mapsDirectionsUrl'] as String?) ??
        _buildDirectionsUrl(destForLink);

    final transitSteps =
        ((_routeResult?['transitSteps'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
        border: Border.all(color: _kWorkAccent.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '📍 $name',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (category.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          category,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    if (openNow != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: openNow
                              ? const Color(0xFF10B981).withValues(alpha: 0.16)
                              : const Color(0xFFF59E0B).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          openNow ? '영업 중' : '영업 종료',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: openNow
                                ? const Color(0xFF059669)
                                : const Color(0xFFD97706),
                          ),
                        ),
                      ),
                    if (rating != null)
                      Text(
                        '★ $rating${ratingCount != null ? ' ($ratingCount)' : ''}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: _kWorkAccent,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  setState(() {
                    _selectedPlace = null;
                    _selectedPlaceIdx = -1;
                    _nearbyCandidates = const [];
                    _detailLoading = false;
                    _detailError = null;
                    _routeResult = null;
                  });
                  _pushStateToMap(fit: false);
                },
              ),
            ],
          ),
          if (editorialSummary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                editorialSummary,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
              ),
            ),
          if (address.isNotEmpty)
            Text(
              address,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          if (straightDist.isNotEmpty ||
              phone.isNotEmpty ||
              website.isNotEmpty ||
              mapsUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  if (straightDist.isNotEmpty)
                    Text(
                      '📏 직선 $straightDist',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  if (phone.isNotEmpty)
                    InkWell(
                      onTap: () => _openExternalUrl('tel:$phone'),
                      child: Text(
                        '📞 $phone',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _kWorkAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (website.isNotEmpty)
                    InkWell(
                      onTap: () => _openExternalUrl(website),
                      child: Text(
                        '🌐 웹사이트 ↗',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _kWorkAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (mapsUrl.isNotEmpty)
                    InkWell(
                      onTap: () => _openExternalUrl(mapsUrl),
                      child: Text(
                        '🗺️ Google 지도 ↗',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _kWorkAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (_nearbyCandidates.length > 1) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    '주변 장소: ',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final c in _nearbyCandidates)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '${c['name'] ?? '장소'}${c['rating'] != null ? ' ★${c['rating']}' : ''}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: c['id'] != null && c['id'] == place['id'],
                        onSelected: (sel) {
                          if (sel && c['id'] != place['id']) {
                            _selectNearbyCandidate(c);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (openingHours.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  dense: true,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  title: Text(
                    '🕒 영업시간 (${openingHours.length}일 안내)',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  children: [
                    for (final line in openingHours)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            line,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (_detailLoading) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  '장소 상세 정보 및 방문자 리뷰 불러오는 중...',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ] else if (_detailError != null && isCustom) ...[
            const SizedBox(height: 8),
            Text(
              _detailError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ] else if (!isCustom) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '💬 방문자 리뷰${reviews.isNotEmpty ? ' (${reviews.length}건)' : ''}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (reviewsUrl.isNotEmpty)
                        InkWell(
                          onTap: () => _openExternalUrl(reviewsUrl),
                          child: Text(
                            '전체 리뷰 ↗',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: _kWorkAccent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (reviews.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _detailError ?? '표시할 방문자 리뷰가 없습니다.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final rev in reviews) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (rev['authorName'] as String?) ?? 'Google 사용자',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (rev['rating'] != null)
                                  Text(
                                    '★ ${(rev['rating'] as num).toStringAsFixed(1)}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: ChoaColors.starActive,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                if ((rev['relativeTime'] as String?)
                                        ?.isNotEmpty ==
                                    true) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    rev['relativeTime'] as String,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if ((rev['text'] as String?)?.isNotEmpty == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  rev['text'] as String,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    height: 1.45,
                                  ),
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
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final m in const [
                (id: 'TRANSIT', label: '🚇 대중교통'),
                (id: 'DRIVE', label: '🚗 자동차'),
                (id: 'WALK', label: '🚶 도보'),
              ])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(m.label, style: const TextStyle(fontSize: 11.5)),
                  selected: _routeMode == m.id,
                  onSelected: (sel) {
                    if (!sel) return;
                    _computeOneTapRoute(place, mode: m.id);
                  },
                ),
              FilledButton.tonalIcon(
                onPressed: _routeLoading
                    ? null
                    : () => _computeOneTapRoute(place, mode: _routeMode),
                icon: const Icon(Icons.directions_rounded, size: 15),
                label: Text(_routeLoading ? '계산 중...' : '현재 위치 → 이동시간'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openExternalUrl(dirUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: const Text('길찾기'),
              ),
            ],
          ),
          if (_routeResult != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _routeResult!['found'] == true
                        ? '예상 이동시간: ${_routeResult!['durationText'] ?? '-'} (${_routeResult!['distanceText'] ?? '-'})'
                        : ((_routeResult!['note'] as String?) ??
                            (_routeResult!['message'] as String?) ??
                            'Google 지도에서 실시간 경로를 확인해 주세요.'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: _kWorkAccent,
                    ),
                  ),
                  if (transitSteps.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final step in transitSteps)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              '${step['vehicle'] == 'SUBWAY' ? '🚇' : '🚌'} ${step['lineName'] ?? ''}'
                              '${(step['departureStop'] ?? '').toString().isNotEmpty ? ' ${step['departureStop']}→${step['arrivalStop']}' : ''}',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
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
                    _locating ? '현재 위치 GPS 읽는 중...' : _locationLabel,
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
              tooltip: '내 위치 GPS 읽기',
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
                  hintText: '장소·주소 검색 (현재 위치 주변 우선)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon:
                      _searchCtrl.text.isNotEmpty || _focusQuery.isNotEmpty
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
              onPressed: _searching ? null : () => _search(),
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
                _pushStateToMap(fit: false);
              },
            ),
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: const Text('위성 지도', style: TextStyle(fontSize: 12)),
              selected: _mapType == 'k',
              onSelected: (sel) {
                if (!sel) return;
                setState(() => _mapType = 'k');
                _pushStateToMap(fit: false);
              },
            ),
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.my_location_rounded, size: 15),
              label: const Text('내 위치', style: TextStyle(fontSize: 12)),
              onPressed: _locating ? null : _requestMyLocation,
            ),
            if (_places.isNotEmpty || _routeResult != null)
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.fit_screen_rounded, size: 15),
                label: const Text('전체 보기', style: TextStyle(fontSize: 12)),
                onPressed: () => _pushStateToMap(fit: true),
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
            height: 390,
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
        _buildDetailCard(theme, cs),
        if (_calendarLocations.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '이번 달 일정 장소 (탭하면 바로 이동시간 계산)',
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
                    _search(autoRouteFirst: true);
                  },
                ),
            ],
          ),
        ],
        if (_places.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '검색 결과 핀 (${_places.length})',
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
                final dLat = (p['lat'] as num?)?.toDouble();
                final dLng = (p['lng'] as num?)?.toDouble();
                final distText = _formatMeters(
                  _calcDistanceMeters(_myLat, _myLng, dLat, dLng),
                );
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
                    onTap: () => _selectPlace(
                      i,
                      pan: true,
                      openPopup: true,
                      autoRoute: false,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 12,
                            backgroundColor: isSelected
                                ? _kWorkAccent
                                : const Color(0xFFDC2626),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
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
                                if (address.isNotEmpty || distText.isNotEmpty)
                                  Text(
                                    [
                                      if (distText.isNotEmpty) '직선 $distText',
                                      if (address.isNotEmpty) address,
                                    ].join(' · '),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _selectPlace(
                              i,
                              pan: true,
                              openPopup: true,
                              autoRoute: true,
                            ),
                            child: const Text('이동시간'),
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
