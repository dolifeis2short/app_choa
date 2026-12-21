import 'package:material_ui/material_ui.dart';

import '../services/choa_api_client.dart';
import 'main_shell_screen.dart';

/// Native basic workspace landing tab for work.choa.info.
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

  bool _checkedOnce = false;
  bool _checking = false;
  bool _apiConnected = false;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _checkStatus();
    }
  }

  @override
  void didUpdateWidget(covariant WorkHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_checkedOnce) {
      _checkStatus();
    }
  }

  Future<void> _checkStatus() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final res = await widget.api.getWorkStatus();
      if (!mounted) return;
      setState(() {
        _apiConnected = res['ok'] == true;
        _checkedOnce = true;
        _checking = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _apiConnected = false;
        _checkedOnce = true;
        _checking = false;
      });
    }
  }

  String _formatKstToday() {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final dow = weekdays[(kst.weekday - 1).clamp(0, 6)];
    return '${kst.year}년 ${kst.month}월 ${kst.day}일 ($dow)';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    const plannedModules = [
      (
        icon: Icons.check_circle_outline_rounded,
        title: '오늘 할 일 (Tasks)',
        desc: '우선순위·마감일·상태별로 매일 해야 할 업무를 빠르게 정리하고 체크합니다.',
      ),
      (
        icon: Icons.view_kanban_outlined,
        title: '프로젝트 · 이슈 보드',
        desc: '진행 중인 프로젝트와 업무 항목을 대기 · 진행 · 완료 흐름으로 관리합니다.',
      ),
      (
        icon: Icons.sticky_note_2_outlined,
        title: '업무 메모 · 회의록',
        desc: '미팅 내용, 의사결정, 후속 액션 아이템을 깔끔하게 기록하고 검색합니다.',
      ),
      (
        icon: Icons.event_note_outlined,
        title: '일정 · 주간 리포트',
        desc: '주요 마감 일정과 주간 업무 성과를 요약해 다음 계획을 빠르게 세웁니다.',
      ),
    ];

    return RefreshIndicator(
      color: _accent,
      onRefresh: _checkStatus,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          // Header status row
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
                            color: _apiConnected
                                ? const Color(0xFF16A34A).withValues(alpha: 0.14)
                                : _accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _checking
                                ? '확인 중'
                                : (_apiConnected ? '● 정상 연결' : '기본 페이지'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: _apiConnected
                                  ? const Color(0xFF16A34A)
                                  : _accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatKstToday()} · work.choa.info',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '상태 새로고침',
                onPressed: _checking ? null : _checkStatus,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Hero Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _accent.withValues(alpha: 0.14),
                  cs.surfaceContainerLow,
                ],
              ),
              border: Border.all(
                color: _accent.withValues(alpha: 0.30),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.work_outline_rounded,
                        color: _accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WORKSPACE FOUNDATION',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: _accent,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '업무 공간이 준비되었습니다',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'work.choa.info는 choa.info 통합 계정에 연결된 개인 업무 워크스페이스입니다. 앞으로 필요한 업무 기능을 이 기본 페이지 위에 순차적으로 확장할 수 있습니다.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _MetaChip(label: '통합 SSO 연동'),
                    _MetaChip(label: 'work 스키마 준비'),
                    _MetaChip(label: 'Web · App 동기화'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Planned Modules Header
          Row(
            children: [
              Text(
                '확장 예정 업무 영역',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                '기본 구성',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          for (final item in plannedModules) ...[
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              elevation: 0,
              color: cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(item.icon, size: 20, color: _accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '준비 중',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.desc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 8),

          // Quick jump card
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '다른 choa.info 서비스로 이동',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.home_rounded, size: 16),
                        label: const Text('Choa AI'),
                        onPressed: () =>
                            widget.onSelectService(ChoaService.home),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.show_chart_rounded, size: 16),
                        label: const Text('Stock'),
                        onPressed: () =>
                            widget.onSelectService(ChoaService.stock),
                      ),
                      ActionChip(
                        avatar:
                            const Icon(Icons.account_balance_rounded, size: 16),
                        label: const Text('Fin'),
                        onPressed: () =>
                            widget.onSelectService(ChoaService.fin),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.menu_book_rounded, size: 16),
                        label: const Text('Doc'),
                        onPressed: () =>
                            widget.onSelectService(ChoaService.doc),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
      ),
    );
  }
}
