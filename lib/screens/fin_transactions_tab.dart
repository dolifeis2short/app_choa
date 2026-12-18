import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/fin_calendar_view.dart';

enum FinTransactionsViewMode { list, calendar }

/// Native Fin Tab 2 ("내역"): Searchable, filterable transaction ledger and
/// monthly spending calendar ("소비 달력") with inline editing and manual entry.
class FinTransactionsTab extends StatefulWidget {
  const FinTransactionsTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.selectedMonth,
    required this.initialCategory,
    required this.initialMethod,
    required this.refreshToken,
    required this.onClearExternalFilters,
    required this.onDataMutated,
    this.availableMonths = const [],
    this.availableMethods = const [],
    this.onMonthChanged,
    this.viewMode = FinTransactionsViewMode.list,
    this.onViewModeChanged,
  });

  final ChoaApiClient api;
  final bool isActive;
  final String? selectedMonth;
  final String? initialCategory;
  final String? initialMethod;
  final int refreshToken;
  final VoidCallback onClearExternalFilters;
  final VoidCallback onDataMutated;
  final List<FinMonthOption> availableMonths;
  final List<String> availableMethods;
  final ValueChanged<String>? onMonthChanged;
  final FinTransactionsViewMode viewMode;
  final ValueChanged<FinTransactionsViewMode>? onViewModeChanged;

  @override
  State<FinTransactionsTab> createState() => _FinTransactionsTabState();
}

class _FinTransactionsTabState extends State<FinTransactionsTab> {
  static const int _pageSize = 100;
  static const int _calendarPageSize = 300;

  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  late FinTransactionsViewMode _viewMode;
  String _txType = 'expense'; // expense | income | transfer | all
  String _category = 'ALL';
  String _method = 'ALL';

  List<FinTransactionItem> _items = const [];
  int _total = 0;
  int _signedSum = 0;
  bool _hasData = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadedOnce = false;
  String? _error;

  // Calendar mode state
  late String _calendarMonth;
  int _selectedDay = DateTime.now().day;
  List<FinTransactionItem> _calendarItems = const [];
  bool _calendarLoading = false;
  bool _calendarLoadedOnce = false;
  String? _calendarError;

  String _resolveConcreteMonth(String? candidate) {
    if (candidate != null &&
        candidate.trim().isNotEmpty &&
        candidate.toUpperCase() != 'ALL' &&
        candidate.contains('-')) {
      return candidate.trim();
    }
    if (widget.availableMonths.isNotEmpty) {
      return widget.availableMonths.first.month;
    }
    final now = DateTime.now();
    return FinCalendarView.formatYearMonth(now.year, now.month);
  }

  @override
  void initState() {
    super.initState();
    _viewMode = widget.viewMode;
    _category = widget.initialCategory ?? 'ALL';
    _method = widget.initialMethod ?? 'ALL';
    _calendarMonth = _resolveConcreteMonth(widget.selectedMonth);
    if (widget.isActive) {
      if (_viewMode == FinTransactionsViewMode.calendar) {
        _loadCalendar(autoSelectDay: true);
      } else {
        _load();
      }
    }
  }

  @override
  void didUpdateWidget(covariant FinTransactionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    var shouldReloadList = false;
    var shouldReloadCalendar = false;
    var autoSelectDay = false;

    if (oldWidget.viewMode != widget.viewMode && _viewMode != widget.viewMode) {
      _viewMode = widget.viewMode;
      if (_viewMode == FinTransactionsViewMode.calendar && !_calendarLoadedOnce) {
        shouldReloadCalendar = true;
        autoSelectDay = true;
      } else if (_viewMode == FinTransactionsViewMode.list && !_loadedOnce) {
        shouldReloadList = true;
      }
    }
    if (oldWidget.initialCategory != widget.initialCategory &&
        widget.initialCategory != null) {
      _category = widget.initialCategory!;
      _txType = 'expense';
      shouldReloadList = true;
      shouldReloadCalendar = true;
      autoSelectDay = true;
    }
    if (oldWidget.initialMethod != widget.initialMethod &&
        widget.initialMethod != null) {
      _method = widget.initialMethod!;
      _txType = 'expense';
      shouldReloadList = true;
      shouldReloadCalendar = true;
      autoSelectDay = true;
    }
    if (oldWidget.selectedMonth != widget.selectedMonth) {
      shouldReloadList = true;
      final resolved = _resolveConcreteMonth(widget.selectedMonth);
      if (resolved != _calendarMonth) {
        _calendarMonth = resolved;
        shouldReloadCalendar = true;
        autoSelectDay = true;
      }
    }
    if (oldWidget.refreshToken != widget.refreshToken) {
      shouldReloadList = true;
      shouldReloadCalendar = true;
    }
    if (!oldWidget.isActive && widget.isActive) {
      if (_viewMode == FinTransactionsViewMode.calendar && !_calendarLoadedOnce) {
        shouldReloadCalendar = true;
        autoSelectDay = true;
      } else if (_viewMode == FinTransactionsViewMode.list && !_loadedOnce) {
        shouldReloadList = true;
      }
    }

    if (widget.isActive) {
      if (_viewMode == FinTransactionsViewMode.calendar) {
        if (shouldReloadCalendar) {
          _loadCalendar(autoSelectDay: autoSelectDay);
        }
        if (shouldReloadList) {
          _loadedOnce = false;
        }
      } else {
        if (shouldReloadList) {
          _load();
        }
        if (shouldReloadCalendar) {
          _calendarLoadedOnce = false;
        }
      }
    } else {
      if (shouldReloadList) _loadedOnce = false;
      if (shouldReloadCalendar) _calendarLoadedOnce = false;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setViewMode(FinTransactionsViewMode mode) {
    if (_viewMode == mode) return;
    setState(() {
      _viewMode = mode;
      if (mode == FinTransactionsViewMode.calendar) {
        _calendarMonth = _resolveConcreteMonth(widget.selectedMonth);
      }
    });
    widget.onViewModeChanged?.call(mode);
    if (mode == FinTransactionsViewMode.calendar) {
      if (!_calendarLoadedOnce) {
        _loadCalendar(autoSelectDay: true);
      }
    } else {
      if (!_loadedOnce) {
        _load();
      }
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getFinTransactions(
        month: widget.selectedMonth,
        type: _txType,
        category: _category,
        method: _method,
        query: _searchCtrl.text,
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted) return;
      setState(() {
        _items = res.items;
        _total = res.total;
        _signedSum = res.signedSum;
        _hasData = true;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadCalendar({bool autoSelectDay = false}) async {
    if (_calendarLoading) return;
    final targetMonth = _calendarMonth;
    setState(() {
      _calendarLoading = true;
      _calendarError = null;
    });
    try {
      final collected = <FinTransactionItem>[];
      var offset = 0;
      var total = 0;
      do {
        final res = await widget.api.getFinTransactions(
          month: targetMonth,
          type: 'all',
          category: _category,
          method: _method,
          limit: _calendarPageSize,
          offset: offset,
        );
        total = res.total;
        collected.addAll(res.items);
        if (res.items.isEmpty) break;
        offset += res.items.length;
      } while (collected.length < total && collected.length < 1200);

      if (!mounted) return;

      final parsed = FinCalendarView.parseYearMonth(targetMonth);
      final daysInMonth = DateTime(parsed.year, parsed.month + 1, 0).day;
      var nextSelectedDay = _selectedDay.clamp(1, daysInMonth);
      if (autoSelectDay) {
        final now = DateTime.now();
        final isCurrentMonth =
            now.year == parsed.year && now.month == parsed.month;
        int? latestDayWithTx;
        for (final tx in collected) {
          final parts = tx.txDate.split('-');
          if (parts.length == 3) {
            final d = int.tryParse(parts[2]);
            if (d != null && d >= 1 && d <= daysInMonth) {
              if (latestDayWithTx == null || d > latestDayWithTx) {
                latestDayWithTx = d;
              }
            }
          }
        }
        if (isCurrentMonth &&
            collected.any((t) => t.txDate.endsWith(
                '-${now.day.toString().padLeft(2, '0')}'))) {
          nextSelectedDay = now.day;
        } else if (latestDayWithTx != null) {
          nextSelectedDay = latestDayWithTx;
        } else if (isCurrentMonth) {
          nextSelectedDay = now.day;
        } else {
          nextSelectedDay = 1;
        }
      }

      setState(() {
        _calendarItems = collected;
        _selectedDay = nextSelectedDay;
        _calendarLoadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _calendarError = ex.message);
    } finally {
      if (mounted) setState(() => _calendarLoading = false);
    }
  }

  void _shiftCalendarMonth(int deltaMonths) {
    final nextMonth = FinCalendarView.shiftYearMonth(_calendarMonth, deltaMonths);
    setState(() {
      _calendarMonth = nextMonth;
      _calendarLoadedOnce = false;
    });
    widget.onMonthChanged?.call(nextMonth);
    _loadCalendar(autoSelectDay: true);
  }

  void _jumpCalendarToday() {
    final now = DateTime.now();
    final todayYm = FinCalendarView.formatYearMonth(now.year, now.month);
    final monthChanged = _calendarMonth != todayYm;
    setState(() {
      _calendarMonth = todayYm;
      _selectedDay = now.day;
      if (monthChanged) _calendarLoadedOnce = false;
    });
    if (monthChanged) {
      widget.onMonthChanged?.call(todayYm);
      _loadCalendar(autoSelectDay: false);
    }
  }

  Future<void> _reloadActiveMode() async {
    if (_viewMode == FinTransactionsViewMode.calendar) {
      _loadedOnce = false;
      await _loadCalendar();
    } else {
      _calendarLoadedOnce = false;
      await _load();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _items.length >= _total) return;
    setState(() => _loadingMore = true);
    try {
      final res = await widget.api.getFinTransactions(
        month: widget.selectedMonth,
        type: _txType,
        category: _category,
        method: _method,
        query: _searchCtrl.text,
        limit: _pageSize,
        offset: _items.length,
      );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...res.items];
        _total = res.total;
        _signedSum = res.signedSum;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _openMonthPicker({bool includeAllOption = true}) async {
    final current =
        includeAllOption ? (widget.selectedMonth ?? 'ALL') : _calendarMonth;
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
                  includeAllOption ? '조회 기간 선택' : '달력 월 선택',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (includeAllOption)
                  ListTile(
                    dense: true,
                    title: const Text('전체 기간'),
                    trailing: current == 'ALL'
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () => Navigator.of(ctx).pop('ALL'),
                  ),
                for (final m in widget.availableMonths)
                  ListTile(
                    dense: true,
                    title: Text(formatMonthLabel(m.month)),
                    subtitle: Text('${m.count}건'),
                    trailing: current == m.month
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
      if (!includeAllOption) {
        setState(() {
          _calendarMonth = picked;
          _calendarLoadedOnce = false;
        });
        widget.onMonthChanged?.call(picked);
        _loadCalendar(autoSelectDay: true);
      } else {
        widget.onMonthChanged?.call(picked);
      }
    }
  }

  Future<void> _openCategoryPicker() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '카테고리 필터',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('전체'),
                      selected: _category == 'ALL',
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => Navigator.of(ctx).pop('ALL'),
                    ),
                    for (final cat in kFinDefaultCategories)
                      ChoiceChip(
                        label: Text(cat),
                        selected: _category == cat,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => Navigator.of(ctx).pop(cat),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _category = picked);
      if (picked == 'ALL') widget.onClearExternalFilters();
      _reloadActiveMode();
    }
  }

  Future<void> _openMethodPicker() async {
    final methods = <String>{
      ...widget.availableMethods,
      for (final item in _items)
        if (item.paymentMethodName.trim().isNotEmpty)
          item.paymentMethodName.trim(),
      for (final item in _calendarItems)
        if (item.paymentMethodName.trim().isNotEmpty)
          item.paymentMethodName.trim(),
    }.toList()
      ..sort();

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
                  '결제수단 필터',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
                  title: const Text('전체 결제수단'),
                  trailing: _method == 'ALL'
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => Navigator.of(ctx).pop('ALL'),
                ),
                for (final m in methods)
                  ListTile(
                    dense: true,
                    title: Text(m),
                    trailing: _method == m
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(m),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _method = picked);
      if (picked == 'ALL') widget.onClearExternalFilters();
      _reloadActiveMode();
    }
  }

  Future<void> _openEditSheet(FinTransactionItem item) async {
    var selectedCat = item.category;
    var isFixed = item.isFixed;
    var isExcluded = item.isExcluded;
    final memoCtrl = TextEditingController(text: item.memo);

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final theme = Theme.of(ctx);
            final cs = theme.colorScheme;
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      item.merchant,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.txDate} · ${item.paymentMethodName.isEmpty ? '기타' : item.paymentMethodName} · ${formatKrw(item.amount.abs())}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '카테고리',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final cat in kFinDefaultCategories)
                          ChoiceChip(
                            label: Text(cat, style: const TextStyle(fontSize: 12)),
                            selected: selectedCat == cat,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setModalState(() => selectedCat = cat),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('고정비 · 구독 항목으로 표시'),
                      value: isFixed,
                      onChanged: (v) => setModalState(() => isFixed = v),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('합계 정산에서 제외 (더치페이·환급 등)'),
                      value: isExcluded,
                      onChanged: (v) => setModalState(() => isExcluded = v),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: memoCtrl,
                      decoration: const InputDecoration(
                        labelText: '메모',
                        hintText: '예: 회식 더치페이 정산 완료',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(ctx).pop('delete'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                          ),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: const Text('삭제'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.of(ctx).pop('save'),
                            child: const Text('변경 저장'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final nextMemo = memoCtrl.text.trim();
    memoCtrl.dispose();
    if (action == null || !mounted) return;

    try {
      if (action == 'delete') {
        await widget.api.deleteFinTransaction(item.id);
        widget.onDataMutated();
        await _reloadActiveMode();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${item.merchant} 내역을 삭제했습니다.')),
          );
        }
      } else if (action == 'save') {
        await widget.api.updateFinTransaction(
          item.id,
          category: selectedCat,
          isFixed: isFixed,
          isExcluded: isExcluded,
          memo: nextMemo,
        );
        widget.onDataMutated();
        await _reloadActiveMode();
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  Future<void> _openAddSheet({String? initialDate}) async {
    final now = DateTime.now();
    final defaultDateStr = initialDate ??
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final dateCtrl = TextEditingController(text: defaultDateStr);
    final merchantCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final methodCtrl = TextEditingController(text: '신용카드');
    final memoCtrl = TextEditingController();
    var txType = 'expense';
    var category = '자동';
    var isFixed = false;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final theme = Theme.of(ctx);
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '거래 내역 직접 추가',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'expense', label: Text('지출')),
                        ButtonSegment(value: 'income', label: Text('수입')),
                        ButtonSegment(value: 'transfer', label: Text('이체')),
                      ],
                      selected: {txType},
                      onSelectionChanged: (s) =>
                          setModalState(() => txType = s.first),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            decoration: const InputDecoration(
                              labelText: '일자 (YYYY-MM-DD)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '금액 (원)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: merchantCtrl,
                      decoration: const InputDecoration(
                        labelText: '가맹점 / 내용',
                        hintText: '예: 스타벅스 강남점',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: methodCtrl,
                            decoration: const InputDecoration(
                              labelText: '결제수단',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: const InputDecoration(
                              labelText: '카테고리',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: '자동',
                                child: Text('자동 분류'),
                              ),
                              for (final c in kFinDefaultCategories)
                                DropdownMenuItem(value: c, child: Text(c)),
                            ],
                            onChanged: (v) {
                              if (v != null) setModalState(() => category = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: memoCtrl,
                      decoration: const InputDecoration(labelText: '메모 (선택)'),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('고정비 항목'),
                      value: isFixed,
                      onChanged: (v) => setModalState(() => isFixed = v),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('추가하기'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final txDate = dateCtrl.text.trim();
    final merchant = merchantCtrl.text.trim();
    final amount =
        int.tryParse(amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final methodName = methodCtrl.text.trim();
    final memo = memoCtrl.text.trim();

    dateCtrl.dispose();
    merchantCtrl.dispose();
    amountCtrl.dispose();
    methodCtrl.dispose();
    memoCtrl.dispose();

    if (confirmed != true || !mounted) return;
    if (merchant.isEmpty || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('가맹점과 0원 초과 금액을 입력해 주세요.')),
      );
      return;
    }

    try {
      await widget.api.createFinTransaction(
        txDate: txDate,
        merchant: merchant,
        amount: amount,
        txType: txType,
        category: category,
        paymentMethodName: methodName.isEmpty ? '카드' : methodName,
        memo: memo,
        isFixed: isFixed,
      );
      widget.onDataMutated();
      await _reloadActiveMode();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$merchant 내역을 추가했습니다.')),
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
    final items = _items;
    final hasMore = items.length < _total;
    final monthLabel = widget.selectedMonth == null ||
            widget.selectedMonth == 'ALL'
        ? '전체 기간'
        : formatMonthLabel(widget.selectedMonth!);

    final modeSwitcher = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<FinTransactionsViewMode>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: WidgetStatePropertyAll(
              theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          segments: const [
            ButtonSegment<FinTransactionsViewMode>(
              value: FinTransactionsViewMode.list,
              icon: Icon(Icons.view_list_rounded, size: 18),
              label: Text('목록'),
            ),
            ButtonSegment<FinTransactionsViewMode>(
              value: FinTransactionsViewMode.calendar,
              icon: Icon(Icons.calendar_month_rounded, size: 18),
              label: Text('소비 달력'),
            ),
          ],
          selected: {_viewMode},
          onSelectionChanged: (s) => _setViewMode(s.first),
        ),
      ),
    );

    if (_viewMode == FinTransactionsViewMode.calendar) {
      return Column(
        children: [
          modeSwitcher,
          if (_category != 'ALL' || _method != 'ALL')
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_category != 'ALL')
                      InputChip(
                        label: Text('분류: $_category'),
                        selected: true,
                        visualDensity: VisualDensity.compact,
                        onPressed: _openCategoryPicker,
                        onDeleted: () {
                          setState(() => _category = 'ALL');
                          widget.onClearExternalFilters();
                          _loadCalendar();
                        },
                      ),
                    if (_method != 'ALL')
                      InputChip(
                        label: Text('수단: $_method'),
                        selected: true,
                        visualDensity: VisualDensity.compact,
                        onPressed: _openMethodPicker,
                        onDeleted: () {
                          setState(() => _method = 'ALL');
                          widget.onClearExternalFilters();
                          _loadCalendar();
                        },
                      ),
                  ],
                ),
              ),
            ),
          if (_calendarError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: StatusBanner(message: _calendarError!, isError: true),
            ),
          Expanded(
            child: FinCalendarView(
              yearMonth: _calendarMonth,
              items: _calendarItems,
              selectedDay: _selectedDay,
              loading: _calendarLoading,
              onSelectDay: (day) => setState(() => _selectedDay = day),
              onPreviousMonth: () => _shiftCalendarMonth(-1),
              onNextMonth: () => _shiftCalendarMonth(1),
              onPickMonth: widget.availableMonths.isNotEmpty
                  ? () => _openMonthPicker(includeAllOption: false)
                  : null,
              onJumpToday: _jumpCalendarToday,
              onTapTransaction: _openEditSheet,
              onAddForDate: (dateStr) => _openAddSheet(initialDate: dateStr),
              onRefresh: _loadCalendar,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        modeSwitcher,
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => _load(),
                      decoration: InputDecoration(
                        hintText: '가맹점 · 메모 · 카드 검색',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _load();
                                },
                              )
                            : null,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _openAddSheet,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('추가'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (widget.onMonthChanged != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.calendar_month_rounded,
                            size: 15,
                          ),
                          label: Text(monthLabel),
                          visualDensity: VisualDensity.compact,
                          onPressed: _openMonthPicker,
                        ),
                      ),
                    for (final entry in const [
                      ('expense', '지출'),
                      ('income', '수입'),
                      ('transfer', '이체'),
                      ('all', '전체'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(entry.$2),
                          selected: _txType == entry.$1,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() => _txType = entry.$1);
                            _load();
                          },
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _category == 'ALL'
                          ? ActionChip(
                              label: const Text('카테고리 ▾'),
                              visualDensity: VisualDensity.compact,
                              onPressed: _openCategoryPicker,
                            )
                          : InputChip(
                              label: Text('분류: $_category'),
                              selected: true,
                              visualDensity: VisualDensity.compact,
                              onPressed: _openCategoryPicker,
                              onDeleted: () {
                                setState(() => _category = 'ALL');
                                widget.onClearExternalFilters();
                                _load();
                              },
                            ),
                    ),
                    _method == 'ALL'
                        ? ActionChip(
                            label: const Text('결제수단 ▾'),
                            visualDensity: VisualDensity.compact,
                            onPressed: _openMethodPicker,
                          )
                        : InputChip(
                            label: Text('수단: $_method'),
                            selected: true,
                            visualDensity: VisualDensity.compact,
                            onPressed: _openMethodPicker,
                            onDeleted: () {
                              setState(() => _method = 'ALL');
                              widget.onClearExternalFilters();
                              _load();
                            },
                          ),
                  ],
                ),
              ),
              if (_hasData) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.selectedMonth == null || widget.selectedMonth == 'ALL' ? '전체' : widget.selectedMonth} · $_total건',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '합계 ${formatSignedKrw(_signedSum)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: StatusBanner(message: _error!, isError: true),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _loading && !_hasData
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 64),
                            child: Center(
                              child: Text(
                                '조건에 맞는 거래 내역이 없습니다.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        itemCount: items.length + (hasMore ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (ctx, idx) {
                          if (idx >= items.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: OutlinedButton(
                                onPressed: _loadingMore ? null : _loadMore,
                                child: _loadingMore
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(
                                        '더 보기 (${items.length}/$_total)',
                                      ),
                              ),
                            );
                          }
                          final tx = items[idx];
                          final catColor = finCategoryColor(tx.category);
                          final isExpense = tx.amount < 0;
                          return Card(
                            margin: EdgeInsets.zero,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openEditSheet(tx),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: tx.isExcluded
                                            ? cs.outlineVariant
                                            : catColor,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  tx.merchant,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme.titleSmall
                                                      ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                    decoration: tx.isExcluded
                                                        ? TextDecoration
                                                            .lineThrough
                                                        : null,
                                                    color: tx.isExcluded
                                                        ? cs.onSurfaceVariant
                                                        : null,
                                                  ),
                                                ),
                                              ),
                                              if (tx.isFixed)
                                                _SmallTag(
                                                  label: '고정',
                                                  color: cs.primary,
                                                ),
                                              if (tx.installmentMonths > 1)
                                                _SmallTag(
                                                  label:
                                                      '${tx.installmentCurrent}/${tx.installmentMonths}할부',
                                                  color:
                                                      const Color(0xFFD97706),
                                                ),
                                              if (tx.isExcluded)
                                                _SmallTag(
                                                  label: '제외',
                                                  color: cs.onSurfaceVariant,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${tx.txDate} · ${tx.category}${tx.paymentMethodName.isNotEmpty ? ' · ${tx.paymentMethodName}' : ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                          if (tx.memo.isNotEmpty)
                                            Text(
                                              tx.memo,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                fontSize: 12.5,
                                                color: cs.primary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      isExpense
                                          ? '-${formatKrw(tx.amount.abs())}'
                                          : '+${formatKrw(tx.amount.abs())}',
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        decoration: tx.isExcluded
                                            ? TextDecoration.lineThrough
                                            : null,
                                        color: tx.isExcluded
                                            ? cs.onSurfaceVariant
                                            : isExpense
                                                ? cs.onSurface
                                                : const Color(0xFF16A34A),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

class _SmallTag extends StatelessWidget {
  const _SmallTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 5),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
