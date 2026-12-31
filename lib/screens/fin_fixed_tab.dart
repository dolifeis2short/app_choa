import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 3 ("고정비·할부"): Month-navigable fixed costs & installments
/// with full Add / Edit / Delete support and recurring merchant quick-register.
class FinFixedTab extends StatefulWidget {
  const FinFixedTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.selectedMonth,
    required this.refreshToken,
    required this.onMonthChanged,
    required this.onDataMutated,
  });

  final ChoaApiClient api;
  final bool isActive;
  final String? selectedMonth;
  final int refreshToken;
  final ValueChanged<String> onMonthChanged;
  final VoidCallback onDataMutated;

  @override
  State<FinFixedTab> createState() => _FinFixedTabState();
}

class _FinFixedTabState extends State<FinFixedTab> {
  FinDashboardData? _dash;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant FinFixedTab oldWidget) {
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
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getFinDashboard(
        month: widget.selectedMonth,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _dash = res;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _currentYearMonth() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  String _resolveActiveMonth() {
    final m = (widget.selectedMonth ?? _dash?.month ?? '').trim();
    if (m.isEmpty) return _currentYearMonth();
    return m;
  }

  String _shiftYearMonth(String ym, int deltaMonths) {
    final parts = ym.split('-');
    int year;
    int month;
    if (parts.length == 2) {
      year = int.tryParse(parts[0]) ?? DateTime.now().year;
      month = int.tryParse(parts[1]) ?? DateTime.now().month;
    } else {
      final now = DateTime.now();
      year = now.year;
      month = now.month;
    }
    final shifted = DateTime(year, month + deltaMonths, 1);
    return '${shifted.year}-${shifted.month.toString().padLeft(2, '0')}';
  }

  String _defaultDateForSelectedMonth() {
    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final active = _resolveActiveMonth();
    if (active == 'ALL' || !RegExp(r'^\d{4}-\d{2}$').hasMatch(active)) {
      return todayStr;
    }
    if (todayStr.startsWith('$active-')) {
      return todayStr;
    }
    final parts = active.split('-');
    final y = int.tryParse(parts[0]) ?? now.year;
    final m = int.tryParse(parts[1]) ?? now.month;
    final maxDay = DateTime(y, m + 1, 0).day;
    final day = now.day.clamp(1, maxDay);
    return '$active-${day.toString().padLeft(2, '0')}';
  }

  void _stepMonth(int delta) {
    final active = _resolveActiveMonth();
    if (active.toUpperCase() == 'ALL') {
      final months = _dash?.months ?? const <FinMonthOption>[];
      final target = months.isNotEmpty ? months.first.month : _currentYearMonth();
      widget.onMonthChanged(target);
      return;
    }
    widget.onMonthChanged(_shiftYearMonth(active, delta));
  }

  Future<void> _openMonthPicker() async {
    final active = _resolveActiveMonth();
    final months = _dash?.months ?? const <FinMonthOption>[];
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                Text(
                  '고정비 조회 기간 선택',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
                  title: const Text('전체 기간'),
                  trailing: active.toUpperCase() == 'ALL'
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('ALL'),
                ),
                for (final m in months)
                  ListTile(
                    dense: true,
                    title: Text(_formatFullMonthLabel(m.month)),
                    subtitle: Text('${m.count}건'),
                    trailing: active == m.month
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(m.month),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      widget.onMonthChanged(picked);
    }
  }

  String _formatFullMonthLabel(String ym) {
    if (ym.isEmpty || ym.toUpperCase() == 'ALL') return '전체 기간';
    final parts = ym.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null) return '$y년 $m월';
    }
    return ym;
  }

  Future<void> _openFixedEditorSheet({
    FinFixedItem? existing,
    FinRecurringMerchant? preset,
  }) async {
    final availableMethods = _dash?.allPaymentMethodNames ?? const <String>[];
    final categories = (_dash?.availableCategories.isNotEmpty ?? false)
        ? _dash!.availableCategories
        : kFinDefaultCategories;

    final result = await showModalBottomSheet<_FixedEditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FixedEditorSheet(
        existing: existing,
        preset: preset,
        defaultDate: _defaultDateForSelectedMonth(),
        availableMethods: availableMethods,
        categories: categories,
      ),
    );

    if (result == null || !mounted) return;

    if (result.delete && existing != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('고정비 삭제'),
          content: Text(
            '${existing.merchant} (${formatKrw(existing.amount)}) 항목을 삭제할까요?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      try {
        await widget.api.deleteFinTransaction(existing.id);
        widget.onDataMutated();
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${existing.merchant} 고정비를 삭제했습니다.')),
          );
        }
      } on ChoaApiException catch (ex) {
        if (!mounted || ex.isUnauthorized) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ex.message)),
        );
      }
      return;
    }

    if (!result.delete) {
      try {
        if (existing != null) {
          await widget.api.updateFinTransaction(
            existing.id,
            txDate: result.txDate,
            merchant: result.merchant,
            amount: -result.amount,
            category: result.category,
            paymentMethodName: result.paymentMethodName,
            isFixed: result.isFixed,
            installmentMonths: result.installmentMonths,
            installmentCurrent: result.installmentCurrent,
            memo: result.memo,
          );
          widget.onDataMutated();
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${result.merchant} 고정비를 수정했습니다.')),
            );
          }
        } else {
          await widget.api.createFinTransaction(
            txDate: result.txDate,
            merchant: result.merchant,
            amount: result.amount,
            txType: 'expense',
            category: result.category,
            paymentMethodName: result.paymentMethodName,
            memo: result.memo,
            isFixed: result.isFixed,
            installmentMonths: result.installmentMonths,
            installmentCurrent: result.installmentCurrent,
          );
          widget.onDataMutated();
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${result.merchant} 고정비를 추가했습니다.')),
            );
          }
        }
      } on ChoaApiException catch (ex) {
        if (!mounted || ex.isUnauthorized) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ex.message)),
        );
      }
    }
  }

  Widget _buildMonthNavigator(ThemeData theme, ColorScheme cs) {
    final activeMonth = _resolveActiveMonth();
    final isAll = activeMonth.toUpperCase() == 'ALL';

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: '이전 달',
              visualDensity: VisualDensity.compact,
              onPressed: () => _stepMonth(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _openMonthPicker,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _formatFullMonthLabel(activeMonth),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '다음 달',
              visualDensity: VisualDensity.compact,
              onPressed: () => _stepMonth(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            const SizedBox(width: 2),
            ChoiceChip(
              label: Text(
                isAll ? '이번 달' : '전체',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              selected: isAll,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                if (isAll) {
                  final months = _dash?.months ?? const <FinMonthOption>[];
                  widget.onMonthChanged(
                    months.isNotEmpty ? months.first.month : _currentYearMonth(),
                  );
                } else {
                  widget.onMonthChanged('ALL');
                }
              },
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dash = _dash;

    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _buildMonthNavigator(theme, cs),
          const SizedBox(height: 10),
          if (_error != null) ...[
            StatusBanner(message: _error!, isError: true),
            const SizedBox(height: 10),
          ],
          if (_loading && dash == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (dash != null) ...[
            // Summary banner
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_formatFullMonthLabel(dash.month)} 고정비 · 할부 합계',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatKrw(dash.kpi.fixedExpense),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          '총 지출의 ${dash.kpi.fixedSharePct.toStringAsFixed(1)}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Fixed / installment items list
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '이번 기간 고정비 · 할부 (${dash.fixedItems.length}건)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => _openFixedEditorSheet(),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text(
                            '추가',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (dash.fixedItems.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Column(
                            children: [
                              Text(
                                '등록된 고정비·할부 내역이 없습니다.\n위 [추가] 버튼으로 직접 등록할 수 있습니다.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () => _openFixedEditorSheet(),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('고정비 · 할부 추가'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      for (final item in dash.fixedItems)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openFixedEditorSheet(existing: item),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 2,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: finCategoryColor(item.category),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              item.merchant,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          if (item.installmentMonths > 1) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFD97706)
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${item.installmentCurrent}/${item.installmentMonths}개월',
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFFD97706),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(
                                        '${item.txDate} · ${item.category}${item.paymentMethodName.isNotEmpty ? ' · ${item.paymentMethodName}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  formatKrw(item.amount),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: cs.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Recurring merchants detected automatically
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '반복 지출 자동 감지 (${dash.recurringMerchants.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '눌러서 고정비 등록',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (dash.recurringMerchants.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Center(
                          child: Text(
                            '3개월 이상 반복 결제된 가맹점이 쌓이면 자동 표시됩니다.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else
                      for (final r in dash.recurringMerchants)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openFixedEditorSheet(preset: r),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 7,
                              horizontal: 2,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.merchant,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.bodyMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        '${r.category} · ${r.activeMonths}개월 (${r.totalCount}회) · 최근 ${r.lastDate}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '월 ~${formatKrw(r.avgAmount)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: cs.primary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.add_circle_outline_rounded,
                                  size: 18,
                                  color: cs.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FixedEditorResult {
  const _FixedEditorResult({
    required this.delete,
    this.txDate = '',
    this.merchant = '',
    this.amount = 0,
    this.category = '구독/고정비',
    this.paymentMethodName = '카드',
    this.isFixed = true,
    this.installmentMonths = 1,
    this.installmentCurrent = 1,
    this.memo = '',
  });

  final bool delete;
  final String txDate;
  final String merchant;
  final int amount;
  final String category;
  final String paymentMethodName;
  final bool isFixed;
  final int installmentMonths;
  final int installmentCurrent;
  final String memo;
}

class _FixedEditorSheet extends StatefulWidget {
  const _FixedEditorSheet({
    required this.existing,
    required this.preset,
    required this.defaultDate,
    required this.availableMethods,
    required this.categories,
  });

  final FinFixedItem? existing;
  final FinRecurringMerchant? preset;
  final String defaultDate;
  final List<String> availableMethods;
  final List<String> categories;

  @override
  State<_FixedEditorSheet> createState() => _FixedEditorSheetState();
}

class _FixedEditorSheetState extends State<_FixedEditorSheet> {
  late final TextEditingController _dateCtrl;
  late final TextEditingController _merchantCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _methodCtrl;
  late final TextEditingController _instMonthsCtrl;
  late final TextEditingController _instCurrentCtrl;
  late final TextEditingController _memoCtrl;
  late String _selectedCategory;
  late bool _isFixed;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final preset = widget.preset;
    final initialDate = existing?.txDate.isNotEmpty == true
        ? existing!.txDate
        : widget.defaultDate;
    final initialMerchant = existing?.merchant ?? preset?.merchant ?? '';
    final initialAmount = existing != null
        ? existing.amount.toString()
        : (preset != null && preset.avgAmount > 0
            ? preset.avgAmount.toString()
            : '');
    final initialMethod = (existing?.paymentMethodName.isNotEmpty == true
            ? existing!.paymentMethodName
            : preset?.paymentMethodName.isNotEmpty == true
                ? preset!.paymentMethodName
                : (widget.availableMethods.isNotEmpty
                    ? widget.availableMethods.first
                    : '신용카드'))
        .trim();
    final initialCategoryRaw =
        existing?.category ?? preset?.category ?? '구독/고정비';
    _selectedCategory = widget.categories.contains(initialCategoryRaw)
        ? initialCategoryRaw
        : (widget.categories.contains('구독/고정비')
            ? '구독/고정비'
            : widget.categories.first);
    _isFixed = existing?.isFixed ?? true;

    _dateCtrl = TextEditingController(text: initialDate);
    _merchantCtrl = TextEditingController(text: initialMerchant);
    _amountCtrl = TextEditingController(text: initialAmount);
    _methodCtrl = TextEditingController(text: initialMethod);
    _instMonthsCtrl = TextEditingController(
      text: '${existing?.installmentMonths ?? 1}',
    );
    _instCurrentCtrl = TextEditingController(
      text: '${existing?.installmentCurrent ?? 1}',
    );
    _memoCtrl = TextEditingController(text: existing?.memo ?? '');
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _merchantCtrl.dispose();
    _amountCtrl.dispose();
    _methodCtrl.dispose();
    _instMonthsCtrl.dispose();
    _instCurrentCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2015),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateCtrl.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  void _validateAndSubmit() {
    final dt = _dateCtrl.text.trim();
    final merchant = _merchantCtrl.text.trim();
    final amt =
        int.tryParse(_amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dt)) {
      setState(() => _formError = '일자를 YYYY-MM-DD 형식으로 입력해 주세요.');
      return;
    }
    if (merchant.isEmpty) {
      setState(() => _formError = '항목명 또는 가맹점을 입력해 주세요.');
      return;
    }
    if (amt <= 0) {
      setState(() => _formError = '0원보다 큰 금액을 입력해 주세요.');
      return;
    }
    final methodName =
        _methodCtrl.text.trim().isEmpty ? '카드' : _methodCtrl.text.trim();
    final instMonths = (int.tryParse(
              _instMonthsCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            1)
        .clamp(1, 60);
    final instCurrent = (int.tryParse(
              _instCurrentCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            1)
        .clamp(1, instMonths);

    Navigator.of(context).pop(
      _FixedEditorResult(
        delete: false,
        txDate: dt,
        merchant: merchant,
        amount: amt,
        category: _selectedCategory,
        paymentMethodName: methodName,
        isFixed: _isFixed,
        installmentMonths: instMonths,
        installmentCurrent: instCurrent,
        memo: _memoCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isEdit ? '고정비 · 할부 수정' : '고정비 · 할부 추가',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            if (_formError != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _formError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _merchantCtrl,
              decoration: const InputDecoration(
                labelText: '가맹점 / 고정비 항목명',
                hintText: '예: 월세, 넷플릭스, SKT 통신비',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dateCtrl,
                    decoration: InputDecoration(
                      labelText: '결제일',
                      hintText: 'YYYY-MM-DD',
                      suffixIcon: IconButton(
                        tooltip: '날짜 선택',
                        onPressed: _pickDate,
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '금액 (원)',
                      hintText: '예: 55000',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _methodCtrl,
                    decoration: const InputDecoration(
                      labelText: '결제수단',
                      hintText: '예: 하나카드, 자동이체',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '카테고리',
                    ),
                    items: [
                      for (final c in widget.categories)
                        DropdownMenuItem(
                          value: c,
                          child: Text(
                            c,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedCategory = v);
                    },
                  ),
                ),
              ],
            ),
            if (widget.availableMethods.isNotEmpty) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final pm in widget.availableMethods.take(6))
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            pm,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () {
                            setState(() => _methodCtrl.text = pm);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _instMonthsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '할부 개월 (1=일시불)',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _instCurrentCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '현재 회차',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _memoCtrl,
              decoration: const InputDecoration(
                labelText: '메모 (선택)',
                hintText: '예: 매월 25일 자동이체',
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('고정비 · 구독 항목으로 표시'),
              value: _isFixed,
              onChanged: (v) => setState(() => _isFixed = v),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (isEdit) ...[
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context)
                        .pop(const _FixedEditorResult(delete: true)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                    ),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                    ),
                    label: const Text('삭제'),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: _validateAndSubmit,
                    child: Text(isEdit ? '변경 저장' : '고정비 추가'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
