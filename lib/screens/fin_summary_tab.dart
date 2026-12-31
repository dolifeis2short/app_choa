import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 1 ("요약"): Monthly budget KPIs, category donut breakdown,
/// 6-month spending trend, card/method breakdown, and BankSalad net-worth snapshot.
class FinSummaryTab extends StatefulWidget {
  const FinSummaryTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.selectedMonth,
    required this.refreshToken,
    required this.onMonthChanged,
    required this.onFilterTransactions,
    required this.onOpenUpload,
    required this.onDataMutated,
    this.onDashboardLoaded,
    this.onOpenAssets,
    this.onOpenCalendar,
  });

  final ChoaApiClient api;
  final bool isActive;
  final String? selectedMonth;
  final int refreshToken;
  final ValueChanged<String> onMonthChanged;
  final void Function({String? category, String? method}) onFilterTransactions;
  final VoidCallback onOpenUpload;
  final VoidCallback onDataMutated;
  final ValueChanged<FinDashboardData>? onDashboardLoaded;
  final VoidCallback? onOpenAssets;
  final VoidCallback? onOpenCalendar;

  @override
  State<FinSummaryTab> createState() => _FinSummaryTabState();
}

class _FinSummaryTabState extends State<FinSummaryTab> {
  FinDashboardData? _dashboard;
  FinAssetsData? _assets;
  bool _loading = false;
  bool _loadedOnce = false;
  int _loadSeq = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant FinSummaryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.selectedMonth != widget.selectedMonth ||
        oldWidget.refreshToken != widget.refreshToken;
    if (widget.isActive) {
      if ((!oldWidget.isActive && !_loadedOnce) || changed) {
        _load();
      }
    } else if (changed) {
      _loadedOnce = false;
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        widget.api.getFinDashboard(
          month: widget.selectedMonth,
          forceRefresh: forceRefresh,
        ),
        widget.api.getFinAssets(forceRefresh: forceRefresh).catchError((_) => const FinAssetsData(
              assetsTotal: 0,
              investmentsTotal: 0,
              debtsTotal: 0,
              netWorth: 0,
              assets: [],
              investments: [],
              debts: [],
              loans: [],
            )),
      ]);
      if (!mounted || seq != _loadSeq) return;
      final dash = results[0] as FinDashboardData;
      final assets = results[1] as FinAssetsData;
      setState(() {
        _dashboard = dash;
        _assets = assets;
        _loadedOnce = true;
      });
      widget.onDashboardLoaded?.call(dash);
    } on ChoaApiException catch (ex) {
      if (!mounted || seq != _loadSeq || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
    }
  }

  Future<void> _editBudgetDialog() async {
    final dash = _dashboard;
    if (dash == null) return;
    final totalCtrl = TextEditingController(text: '${dash.budget.monthlyBudget}');
    final newAmtCtrl = TextEditingController();
    final catCtrls = <String, TextEditingController>{
      for (final entry in dash.budget.categoryBudgets.entries)
        entry.key: TextEditingController(text: '${entry.value}'),
    };
    final allCats = <String>[
      ...{
        ...dash.availableCategories,
        ...kFinDefaultCategories,
      }.where((c) => c != '미분류'),
    ];
    String selectedScope =
        dash.month != 'ALL' && dash.budget.isCustomForMonth ? 'MONTH' : 'DEFAULT';
    String nextNewCat = allCats.firstWhere(
      (c) => !catCtrls.containsKey(c),
      orElse: () => allCats.first,
    );

    final result = await showModalBottomSheet<
        ({String yearMonth, int monthlyBudget, Map<String, int> categoryBudgets})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final theme = Theme.of(ctx);
            final cs = theme.colorScheme;
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final unusedCats =
                allCats.where((c) => !catCtrls.containsKey(c)).toList();
            final dropdownCats = unusedCats.isNotEmpty ? unusedCats : allCats;
            if (!dropdownCats.contains(nextNewCat)) {
              nextNewCat = dropdownCats.first;
            }

            void addCategoryLimit() {
              final amt = int.tryParse(
                newAmtCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
              );
              if (amt == null || amt <= 0) return;
              setModalState(() {
                final existing = catCtrls[nextNewCat];
                if (existing != null) {
                  existing.text = '$amt';
                } else {
                  catCtrls[nextNewCat] = TextEditingController(text: '$amt');
                }
                newAmtCtrl.clear();
              });
            }

            void applyPresets() {
              const presets = {'식사': 500000, '쇼핑': 300000, '카페/간식': 100000};
              setModalState(() {
                presets.forEach((cat, amt) {
                  catCtrls.putIfAbsent(
                    cat,
                    () => TextEditingController(text: '$amt'),
                  );
                });
              });
            }

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.85,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(18, 4, 18, 18 + bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '예산 · 카테고리별 월 한도 설정',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('매월 공통'),
                            selected: selectedScope == 'DEFAULT',
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setModalState(() => selectedScope = 'DEFAULT'),
                          ),
                          if (dash.month != 'ALL')
                            ChoiceChip(
                              label: Text('${dash.month}만 적용'),
                              selected: selectedScope == 'MONTH',
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  setModalState(() => selectedScope = 'MONTH'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: totalCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '월 총 목표 예산 (원)',
                          hintText: '예: 2500000',
                          suffixText: '원',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '카테고리별 월 한도 (80%·100% 경고)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: applyPresets,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                            ),
                            child: const Text(
                              '추천 채우기',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                      if (catCtrls.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            '예: 식사 50만 · 쇼핑 30만 · 카페/간식 10만처럼 한도를 설정하면 80%·100% 도달 시 경고 배지가 표시됩니다.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        for (final entry in catCtrls.entries.toList())
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: finCategoryColor(entry.key, 0),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 82,
                                  child: Text(
                                    entry.key,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: entry.value,
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.right,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      suffixText: '원',
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: '한도 삭제',
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 18,
                                  onPressed: () {
                                    setModalState(() {
                                      catCtrls.remove(entry.key)?.dispose();
                                    });
                                  },
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: cs.error,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: DropdownButtonFormField<String>(
                              initialValue: nextNewCat,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                              ),
                              items: [
                                for (final c in dropdownCats)
                                  DropdownMenuItem(
                                    value: c,
                                    child: Text(
                                      c,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setModalState(() => nextNewCat = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 5,
                            child: TextField(
                              controller: newAmtCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                hintText: '월 한도 (원)',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                              ),
                              onSubmitted: (_) => addCategoryLimit(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            tooltip: '카테고리 한도 추가',
                            onPressed: addCategoryLimit,
                            icon: const Icon(Icons.add_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          final totalParsed = int.tryParse(
                            totalCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
                          );
                          if (totalParsed == null || totalParsed <= 0) return;

                          final catMap = <String, int>{};
                          catCtrls.forEach((cat, ctrl) {
                            final v = int.tryParse(
                              ctrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
                            );
                            if (v != null && v > 0) {
                              catMap[cat] = v;
                            }
                          });
                          final pendingAmt = int.tryParse(
                            newAmtCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
                          );
                          if (pendingAmt != null && pendingAmt > 0) {
                            catMap[nextNewCat] = pendingAmt;
                          }

                          final ym = selectedScope == 'MONTH' &&
                                  dash.month != 'ALL'
                              ? dash.month
                              : 'DEFAULT';
                          Navigator.of(ctx).pop((
                            yearMonth: ym,
                            monthlyBudget: totalParsed,
                            categoryBudgets: catMap,
                          ));
                        },
                        child: const Text('예산 · 한도 저장'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    totalCtrl.dispose();
    newAmtCtrl.dispose();
    for (final c in catCtrls.values) {
      c.dispose();
    }

    if (result == null || !mounted) return;
    try {
      await widget.api.updateFinBudget(
        yearMonth: result.yearMonth,
        monthlyBudget: result.monthlyBudget,
        categoryBudgets: result.categoryBudgets,
      );
      widget.onDataMutated();
      await _load();
      if (mounted) {
        final limitCount = result.categoryBudgets.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '목표 예산 ${formatKrw(result.monthlyBudget)}'
              '${limitCount > 0 ? ' · 카테고리 한도 $limitCount개' : ''} 저장됨',
            ),
          ),
        );
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dash = _dashboard;

    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // Month selector chips
          if (dash != null) _buildMonthBar(dash, theme, cs),

          if (_error != null) ...[
            const SizedBox(height: 10),
            StatusBanner(message: _error!, isError: true),
          ],

          if (_loading && dash == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (dash != null &&
              dash.kpi.expenseCount == 0 &&
              dash.months.isEmpty)
            _buildEmptyState(theme, cs)
          else if (dash != null) ...[
            const SizedBox(height: 10),
            _buildHeroBudgetCard(dash, theme, cs),
            if (dash.month != 'ALL' && dash.budgetAlerts.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildBudgetAlertCard(dash, theme, cs),
            ],
            const SizedBox(height: 12),
            _buildKpiGrid(dash, theme, cs),
            const SizedBox(height: 12),
            _buildCategoryCard(dash, theme, cs),
            const SizedBox(height: 12),
            _buildTrendCard(dash, theme, cs),
            const SizedBox(height: 12),
            _buildMethodsCard(dash, theme, cs),
            if (_assets != null && _assets!.snapshotDate != null) ...[
              const SizedBox(height: 12),
              _buildAssetsCard(_assets!, theme, cs),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetAlertCard(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final alerts = dash.budgetAlerts;
    final exceededCount = alerts.where((a) => a.isExceeded).length;
    final warningCount = alerts.where((a) => a.isWarning).length;
    final hasExceeded = exceededCount > 0;
    final accent =
        hasExceeded ? const Color(0xFFDC2626) : const Color(0xFFD97706);

    final parts = <String>[
      if (exceededCount > 0) '초과 $exceededCount건',
      if (warningCount > 0) '80% 주의 $warningCount건',
    ];

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                hasExceeded
                    ? Icons.error_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 19,
                color: accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '예산 한도 경고 · ${parts.join(' · ')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: _editBudgetDialog,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: accent,
                ),
                child: const Text('한도 수정', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in alerts)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: a.isTotal
                      ? null
                      : () => widget.onFilterTransactions(category: a.category),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: (a.isExceeded
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD97706))
                            .withValues(alpha: 0.48),
                      ),
                    ),
                    child: Text(
                      '${a.category} ${a.isExceeded ? '초과' : '주의'} '
                      '${a.ratioPct.toStringAsFixed(0)}% '
                      '(${formatCompactKrw(a.spent)}/${formatCompactKrw(a.limit)})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: a.isExceeded
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMonthBar(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final activeMonth = dash.month;
    final months = dash.months;
    final activeIdx = months.indexWhere((m) => m.month == activeMonth);
    final olderMonth =
        activeIdx >= 0 && activeIdx + 1 < months.length ? months[activeIdx + 1].month : null;
    final newerMonth =
        activeIdx > 0 ? months[activeIdx - 1].month : null;

    return SizedBox(
      height: 36,
      child: Row(
        children: [
          if (months.isNotEmpty) ...[
            SizedBox(
              width: 30,
              height: 30,
              child: IconButton(
                tooltip: '이전 달',
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: olderMonth != null
                    ? () => widget.onMonthChanged(olderMonth)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('전체'),
                    selected: activeMonth == 'ALL',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => widget.onMonthChanged('ALL'),
                  ),
                ),
                for (final m in months)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(formatMonthLabel(m.month)),
                      selected: activeMonth == m.month,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => widget.onMonthChanged(m.month),
                    ),
                  ),
              ],
            ),
          ),
          if (months.isNotEmpty) ...[
            const SizedBox(width: 2),
            SizedBox(
              width: 30,
              height: 30,
              child: IconButton(
                tooltip: '다음 달',
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: newerMonth != null
                    ? () => widget.onMonthChanged(newerMonth)
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, ColorScheme cs) {
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.upload_file_rounded,
              size: 44,
              color: cs.primary,
            ),
            const SizedBox(height: 12),
            Text(
              '아직 등록된 가계부 내역이 없습니다',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '뱅크샐러드 엑셀(.xlsx) 또는 카드 명세서(.csv)를 업로드하면 월별 지출·카테고리·고정비를 자동으로 분석합니다.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: widget.onOpenUpload,
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('명세서 업로드하기'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroBudgetCard(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final kpi = dash.kpi;
    final budget = dash.budget.monthlyBudget;
    final ratio = budget > 0 ? kpi.totalExpense / budget : 0.0;
    final clampedRatio = ratio.clamp(0.0, 1.0);
    final remaining = budget - kpi.totalExpense;
    final brightness = theme.brightness;
    final barColor = ratio >= 1.0
        ? ChoaColors.danger(brightness)
        : ratio >= 0.8
            ? ChoaColors.warning(brightness)
            : ChoaColors.success(brightness);

    final deltaPct = kpi.deltaPct;
    final deltaColor = deltaPct == null
        ? cs.onSurfaceVariant
        : deltaPct > 0
            ? ChoaColors.danger(brightness)
            : cs.primary;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  dash.month == 'ALL' ? '누적 총 지출' : '${dash.month} 총 지출',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _editBudgetDialog,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('예산 설정', style: TextStyle(fontSize: 13.5)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    formatKrw(kpi.totalExpense),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (deltaPct != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: deltaColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '전월 ${deltaPct >= 0 ? '+' : ''}${deltaPct.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: deltaColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (dash.month != 'ALL' && budget > 0) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: clampedRatio,
                  minHeight: 8,
                  backgroundColor: cs.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      '예산 ${formatKrw(budget)} (${(ratio * 100).toStringAsFixed(0)}%)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      remaining >= 0
                          ? '남은 예산 ${formatKrw(remaining)}'
                          : '초과 ${formatKrw(remaining.abs())}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: barColor,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.onOpenCalendar != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: widget.onOpenCalendar,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                      ),
                      icon: const Icon(Icons.calendar_month_rounded, size: 18),
                      label: const Text('소비 달력'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => widget.onFilterTransactions(),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                      ),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('전체 내역'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildKpiGrid(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final kpi = dash.kpi;
    final brightness = theme.brightness;
    final isAll = dash.month == 'ALL';
    final netColor = kpi.netCashflow >= 0
        ? ChoaColors.success(brightness)
        : ChoaColors.danger(brightness);
    final afterInterestColor = kpi.netAfterInterest >= 0
        ? ChoaColors.success(brightness)
        : ChoaColors.danger(brightness);
    final warnColor = ChoaColors.warning(brightness);

    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isAll ? '누적 소득 · 실잔액 요약' : '${dash.month} 소득 · 실잔액 요약',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (kpi.incomeCount > 0)
                      Text(
                        '소득 ${kpi.incomeCount}건',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '총 소득',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatKrw(kpi.totalIncome),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: ChoaColors.success(brightness),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '소득 - 지출',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatSignedKrw(kpi.netCashflow),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: netColor,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: cs.primary.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '실잔액 (대출 이자 제외)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              kpi.loanInterest > 0
                                  ? '예상 대출 이자 -${formatKrw(kpi.loanInterest)} 반영'
                                  : '등록된 대출 이자 없음',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: kpi.loanInterest > 0
                                    ? warnColor
                                    : cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatSignedKrw(kpi.netAfterInterest),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: afterInterestColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MiniKpiCard(
                label: '고정비 · 할부',
                value: formatKrw(kpi.fixedExpense),
                sub: '비중 ${kpi.fixedSharePct.toStringAsFixed(1)}%',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MiniKpiCard(
                label: '지출 건수',
                value: '${kpi.expenseCount}건',
                sub: kpi.uncategorizedCount > 0
                    ? '미분류 ${kpi.uncategorizedCount}건'
                    : '모두 분류됨',
                accent: kpi.uncategorizedCount > 0 ? warnColor : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCategoryCard(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final cats = dash.categories;
    final limitStatuses = dash.month == 'ALL'
        ? const <FinCategoryBudgetStatus>[]
        : dash.categoryBudgetStatuses;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '카테고리별 지출',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _editBudgetDialog,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  icon: const Icon(Icons.speed_rounded, size: 16),
                  label: const Text('한도 설정', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (cats.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    '지출 내역이 없습니다.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else ...[
              Center(
                child: SizedBox(
                  width: 156,
                  height: 156,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(156, 156),
                        painter: _DonutChartPainter(
                          segments: [
                            for (var i = 0; i < cats.length; i++)
                              (
                                value: cats[i].amount.toDouble(),
                                color: finCategoryColor(cats[i].category, i),
                              ),
                          ],
                          trackColor: cs.surfaceContainerHighest,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            cats.first.category,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${cats.first.sharePct.toStringAsFixed(1)}%',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < math.min(cats.length, 8); i++)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => widget.onFilterTransactions(
                    category: cats[i].category,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: finCategoryColor(cats[i].category, i),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${cats[i].category} (${cats[i].count})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (cats[i].budgetStatus == 'exceeded' ||
                                  cats[i].budgetStatus == 'warning') ...[
                                const SizedBox(width: 4),
                                Icon(
                                  cats[i].budgetStatus == 'exceeded'
                                      ? Icons.error_rounded
                                      : Icons.warning_amber_rounded,
                                  size: 15,
                                  color: cats[i].budgetStatus == 'exceeded'
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD97706),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${cats[i].sharePct.toStringAsFixed(1)}%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatKrw(cats[i].amount),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (limitStatuses.isNotEmpty) ...[
              const SizedBox(height: 14),
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '카테고리별 월 한도',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '80% 주의 · 100% 초과',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < limitStatuses.length; i++)
                _buildCategoryLimitBarRow(limitStatuses[i], i, theme, cs),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryLimitBarRow(
    FinCategoryBudgetStatus st,
    int index,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final barColor = st.isExceeded
        ? const Color(0xFFDC2626)
        : st.isWarning
            ? const Color(0xFFD97706)
            : const Color(0xFF16A34A);
    final clamped = (st.ratioPct / 100).clamp(0.0, 1.0);

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => widget.onFilterTransactions(category: st.category),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: finCategoryColor(st.category, index),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          st.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _CategoryLimitPill(status: st.status, pct: st.ratioPct),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${formatCompactKrw(st.spent)} / ${formatCompactKrw(st.limit)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: st.isExceeded || st.isWarning
                        ? barColor
                        : cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: clamped,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendCard(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final trend = dash.trend;
    if (trend.isEmpty) return const SizedBox.shrink();
    final maxVal = trend.fold<int>(
      1,
      (m, p) => math.max(m, math.max(p.expense, p.income)),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '최근 6개월 지출 추이',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _LegendDot(color: cs.primary, label: '지출'),
                const SizedBox(width: 8),
                const _LegendDot(color: Color(0xFF16A34A), label: '수입'),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '막대를 탭하면 해당 월로 이동합니다',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 138,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final p in trend)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => widget.onMonthChanged(p.month),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                p.expense > 0
                                    ? formatCompactKrw(p.expense)
                                    : '-',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Flexible(
                                      child: FractionallySizedBox(
                                        heightFactor: (p.expense / maxVal)
                                            .clamp(0.04, 1.0),
                                        child: Container(
                                          width: 13,
                                          decoration: BoxDecoration(
                                            color: p.month == dash.month
                                                ? cs.primary
                                                : cs.primary
                                                    .withValues(alpha: 0.55),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: FractionallySizedBox(
                                        heightFactor: (p.income / maxVal)
                                            .clamp(0.02, 1.0),
                                        child: Container(
                                          width: 9,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF16A34A)
                                                .withValues(alpha: 0.6),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                p.month.length >= 7
                                    ? '${int.tryParse(p.month.substring(5, 7)) ?? p.month}월'
                                    : p.month,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 12,
                                  fontWeight: p.month == dash.month
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: p.month == dash.month
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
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

  Widget _buildMethodsCard(
    FinDashboardData dash,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final methods = dash.methods;
    if (methods.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '카드 · 결제수단별 지출',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            for (final m in methods.take(8))
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => widget.onFilterTransactions(method: m.name),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${m.name} (${m.count}건)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatKrw(m.amount),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: (m.sharePct / 100).clamp(0.02, 1.0),
                          minHeight: 5,
                          backgroundColor: cs.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            parseHexColor(m.colorHex, cs.primary),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssetsCard(
    FinAssetsData assets,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpenAssets,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '순자산 스냅샷',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    assets.snapshotDate ?? '',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (widget.onOpenAssets != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      '자세히 ›',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                formatKrw(assets.netWorth),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                  color: cs.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    '현금·예금 ${formatCompactKrw(assets.assetsTotal)}',
                    style: theme.textTheme.labelSmall,
                  ),
                  Text(
                    '투자 ${formatCompactKrw(assets.investmentsTotal)}',
                    style: theme.textTheme.labelSmall,
                  ),
                  Text(
                    '대출·부채 ${formatCompactKrw(assets.debtsTotal)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniKpiCard extends StatelessWidget {
  const _MiniKpiCard({
    required this.label,
    required this.value,
    this.sub,
    this.accent,
  });

  final String label;
  final String value;
  final String? sub;
  final Color? accent;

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
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(
                sub!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 12.5,
                  color: accent ?? cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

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
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({
    required this.segments,
    required this.trackColor,
  });

  final List<({double value, Color color})> segments;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 12;
    const strokeWidth = 22.0;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final total = segments.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    var startAngle = -math.pi / 2;
    for (final seg in segments) {
      if (seg.value <= 0) continue;
      final sweep = (seg.value / total) * 2 * math.pi;
      final paint = Paint()
        ..color = seg.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.trackColor != trackColor;
  }
}

class _CategoryLimitPill extends StatelessWidget {
  const _CategoryLimitPill({
    required this.status,
    required this.pct,
  });

  final String status;
  final double pct;

  @override
  Widget build(BuildContext context) {
    final isExceeded = status == 'exceeded';
    final isWarning = status == 'warning';
    final color = isExceeded
        ? const Color(0xFFDC2626)
        : isWarning
            ? const Color(0xFFD97706)
            : const Color(0xFF16A34A);
    final label = isExceeded
        ? '초과 ${pct.toStringAsFixed(0)}%'
        : isWarning
            ? '주의 ${pct.toStringAsFixed(0)}%'
            : '${pct.toStringAsFixed(0)}%';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
