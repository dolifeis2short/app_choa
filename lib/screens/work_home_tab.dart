import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/choa_api_client.dart';

/// Tab 0 (`요약`) of Choa Work:
/// Shows Google 6-service health/summary cards (tapping any card jumps to its
/// dedicated detail tab) plus compact previews of upcoming schedule, pending
/// tasks, recent mail, and Drive files.
class WorkHomeTab extends StatefulWidget {
  const WorkHomeTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectWorkTab,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<int> onSelectWorkTab;

  @override
  State<WorkHomeTab> createState() => _WorkHomeTabState();
}

class _WorkHomeTabState extends State<WorkHomeTab> {
  static const Color _accent = Color(0xFFD97706);

  bool _loadedOnce = false;
  bool _loading = false;
  bool _connectingGoogle = false;
  String? _notice;

  Map<String, dynamic>? _checkReport;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _runGoogleCheck();
    }
  }

  @override
  void didUpdateWidget(covariant WorkHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_loadedOnce) {
      _runGoogleCheck();
    }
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
            ? '브라우저에서 Google 권한(Calendar · Todo · Drive · Gmail · YouTube)을 승인한 뒤 돌아와 새로고침해 주세요.'
            : '외부 브라우저를 열지 못했습니다.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = 'Google 연결 시작 실패: $e');
    } finally {
      if (mounted) setState(() => _connectingGoogle = false);
    }
  }

  String _formatKstToday() {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final dow = weekdays[(kst.weekday - 1).clamp(0, 6)];
    return '${kst.year}년 ${kst.month}월 ${kst.day}일 ($dow)';
  }

  List<Map<String, dynamic>> _extractItems(Map<String, dynamic>? svc) {
    final raw = (svc?['items'] as List<dynamic>?) ?? const [];
    return raw.whereType<Map<String, dynamic>>().toList();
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

    const serviceKeys = [
      'calendar',
      'tasks',
      'gmail',
      'drive',
      'youtube',
      'maps',
    ];
    int okCount = 0;
    for (final k in serviceKeys) {
      final s = services[k];
      if (s is Map<String, dynamic> && s['ok'] == true) okCount += 1;
    }

    final probeItems = [
      (
        key: 'calendar',
        title: 'Calendar',
        icon: Icons.calendar_month_rounded,
        tabIndex: 1,
      ),
      (
        key: 'tasks',
        title: 'Todo',
        icon: Icons.check_circle_outline_rounded,
        tabIndex: 1,
      ),
      (
        key: 'gmail',
        title: 'Gmail',
        icon: Icons.mail_outline_rounded,
        tabIndex: 2,
      ),
      (
        key: 'drive',
        title: 'Drive',
        icon: Icons.folder_outlined,
        tabIndex: 3,
      ),
      (
        key: 'youtube',
        title: 'YouTube',
        icon: Icons.play_circle_outline_rounded,
        tabIndex: 4,
      ),
      (
        key: 'maps',
        title: 'Maps',
        icon: Icons.map_outlined,
        tabIndex: 5,
      ),
    ];

    final calItems = _extractItems(services['calendar'] as Map<String, dynamic>?);
    final taskItems = _extractItems(services['tasks'] as Map<String, dynamic>?);
    final mailItems = _extractItems(services['gmail'] as Map<String, dynamic>?);
    final driveItems = _extractItems(services['drive'] as Map<String, dynamic>?);
    final ytItems = _extractItems(services['youtube'] as Map<String, dynamic>?);

    return RefreshIndicator(
      color: _accent,
      onRefresh: _runGoogleCheck,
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
                            color: okCount == 6
                                ? const Color(0xFF16A34A)
                                    .withValues(alpha: 0.14)
                                : _accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _loading
                                ? '확인 중...'
                                : (okCount == 6
                                    ? '● 6/6 연동 정상'
                                    : '연동 $okCount/6'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: okCount == 6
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
                tooltip: '6개 서비스 새로고침',
                onPressed: _loading ? null : _runGoogleCheck,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Action buttons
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
                onPressed: _loading ? null : _runGoogleCheck,
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('6개 서비스 테스트'),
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

          // 6-Service Summary Grid (tap card to jump to detail tab)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Google 6개 서비스 요약',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '탭하면 상세 이동',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.46,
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
                          : (code == 'API_KEY_MISSING'
                              ? '키 필요'
                              : (code == 'API_DISABLED'
                                  ? 'API 비활성'
                                  : '미연결')));
              final badgeColor = isOk
                  ? const Color(0xFF16A34A)
                  : (code == 'MISSING_SCOPE' || code == 'API_KEY_MISSING'
                      ? _accent
                      : const Color(0xFFDC2626));
              final desc = isOk
                  ? ((svc?['summary'] as String?) ?? '연결됨')
                  : ((svc?['message'] as String?) ?? '연결 확인 필요');

              return Material(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(13),
                child: InkWell(
                  key: ValueKey<String>('work_summary_card_${item.key}'),
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => widget.onSelectWorkTab(item.tabIndex),
                  child: Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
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
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Text(
                            '자세히 ›',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: _accent.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 18),

          // Compact Preview Cards ("간략 브리핑")
          Text(
            '서비스별 간략 브리핑',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),

          _SummaryPreviewCard(
            icon: Icons.calendar_month_rounded,
            title: '일정 · 할 일',
            actionLabel: '상세 보기',
            onAction: () => widget.onSelectWorkTab(1),
            emptyText: '예정된 일정이나 미완료 할 일이 없습니다.',
            lines: [
              ...calItems.take(2).map(
                    (e) =>
                        '📅 ${(e['summary'] as String?) ?? '(제목 없음)'}${((e['date'] as String?) ?? '').isNotEmpty ? ' · ${e['date']}' : ''}',
                  ),
              ...taskItems.take(2).map(
                    (t) =>
                        '☐ ${(t['title'] as String?) ?? '(제목 없음)'}${((t['listTitle'] as String?) ?? '').isNotEmpty ? ' · ${t['listTitle']}' : ''}',
                  ),
            ],
          ),
          const SizedBox(height: 10),
          _SummaryPreviewCard(
            icon: Icons.mail_outline_rounded,
            title: '최근 메일 (Gmail)',
            actionLabel: '메일함 열기',
            onAction: () => widget.onSelectWorkTab(2),
            emptyText: '최근 수신 메일이 없습니다.',
            lines: mailItems
                .take(3)
                .map(
                  (m) =>
                      '${m['unread'] == true ? '● ' : ''}${(m['subject'] as String?) ?? '(제목 없음)'}${((m['from'] as String?) ?? '').isNotEmpty ? ' · ${m['from']}' : ''}',
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          _SummaryPreviewCard(
            icon: Icons.folder_outlined,
            title: '최근 드라이브 (Drive)',
            actionLabel: '드라이브 열기',
            onAction: () => widget.onSelectWorkTab(3),
            emptyText: '최근 수정된 파일이 없습니다.',
            lines: driveItems
                .take(3)
                .map(
                  (f) =>
                      '📄 ${(f['name'] as String?) ?? '(이름 없음)'}${((f['owner'] as String?) ?? '').isNotEmpty ? ' · ${f['owner']}' : ''}',
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          _SummaryPreviewCard(
            icon: Icons.play_circle_outline_rounded,
            title: 'YouTube · 지도',
            actionLabel: '유튜브 열기',
            onAction: () => widget.onSelectWorkTab(4),
            emptyText: '저장된 YouTube 영상이 없습니다.',
            lines: ytItems
                .take(2)
                .map(
                  (v) =>
                      '▶ ${(v['title'] as String?) ?? '(제목 없음)'}${((v['channelTitle'] as String?) ?? '').isNotEmpty ? ' · ${v['channelTitle']}' : ''}',
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _SummaryPreviewCard extends StatelessWidget {
  const _SummaryPreviewCard({
    required this.icon,
    required this.title,
    required this.actionLabel,
    required this.onAction,
    required this.emptyText,
    required this.lines,
  });

  final IconData icon;
  final String title;
  final String actionLabel;
  final VoidCallback onAction;
  final String emptyText;
  final List<String> lines;

  static const Color _accent = Color(0xFFD97706);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 10, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: _accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: _accent,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: onAction,
                child: Text(
                  '$actionLabel ›',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (lines.isEmpty)
            Text(
              emptyText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          else
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.35,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
