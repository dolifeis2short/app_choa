import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';
import '../widgets/fin_calendar_view.dart';
import '../widgets/fin_transaction_action_card.dart';

enum FinTransactionsViewMode { list, calendar }

/// Native Fin Tab 2 ("내역"): Searchable, filterable transaction ledger and
/// monthly spending calendar ("소비 달력") with inline category/제외/수정/삭제
/// actions and category management.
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
    this.availableCategories = const [],
    this.onCategoriesChanged,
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
  final List<String> availableCategories;
  final ValueChanged<List<String>>? onCategoriesChanged;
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
  String _txType = 'all'; // all | expense | income
  String _category = 'ALL';
  String _method = 'ALL';
  String _sort = 'date_desc'; // date_desc | amount_desc | amount_asc

  List<String>? _localCategories;
  List<FinTransactionItem> _items = const [];
  int _total = 0;
  int _signedSum = 0;
  bool _hasData = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadedOnce = false;
  int _listLoadSeq = 0;
  String? _error;

  // Calendar mode state
  late String _calendarMonth;
  int _selectedDay = DateTime.now().day;
  List<FinTransactionItem> _calendarItems = const [];
  bool _calendarLoading = false;
  bool _calendarLoadedOnce = false;
  int _calendarLoadSeq = 0;
  String? _calendarError;

  // Mutation synchronization state
  int _selfMutatedRefreshSkips = 0;
  final Set<int> _busyTxIds = <int>{};

  List<String> get _effectiveCategories {
    final source = (_localCategories != null && _localCategories!.isNotEmpty)
        ? _localCategories!
        : (widget.availableCategories.isNotEmpty
            ? widget.availableCategories
            : kFinDefaultCategories);
    final seen = <String>{};
    final out = <String>[];
    for (final c in source) {
      final t = c.trim();
      if (t.isNotEmpty && seen.add(t)) out.add(t);
    }
    if (!seen.contains('미분류')) out.add('미분류');
    return out;
  }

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
      if (_selfMutatedRefreshSkips > 0) {
        _selfMutatedRefreshSkips -= 1;
      } else {
        shouldReloadList = true;
        shouldReloadCalendar = true;
      }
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

  void _toggleAmountSort() {
    setState(() {
      if (_sort == 'amount_desc') {
        _sort = 'amount_asc';
      } else if (_sort == 'amount_asc') {
        _sort = 'date_desc';
      } else {
        _sort = 'amount_desc';
      }
    });
    _load();
  }

  Future<void> _load() async {
    final seq = ++_listLoadSeq;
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
        sort: _sort,
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || seq != _listLoadSeq) return;
      setState(() {
        _items = res.items;
        _total = res.total;
        _signedSum = res.signedSum;
        _hasData = true;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || seq != _listLoadSeq || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } catch (_) {
      if (!mounted || seq != _listLoadSeq) return;
      setState(() => _error = '거래 내역을 불러오지 못했습니다.');
    } finally {
      if (mounted && seq == _listLoadSeq) setState(() => _loading = false);
    }
  }

  Future<void> _loadCalendar({bool autoSelectDay = false}) async {
    final seq = ++_calendarLoadSeq;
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
        if (!mounted || seq != _calendarLoadSeq) return;
        total = res.total;
        collected.addAll(res.items);
        if (res.items.isEmpty) break;
        offset += res.items.length;
      } while (collected.length < total && collected.length < 1200);

      if (!mounted || seq != _calendarLoadSeq) return;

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
      if (!mounted || seq != _calendarLoadSeq || ex.isUnauthorized) return;
      setState(() => _calendarError = ex.message);
    } catch (_) {
      if (!mounted || seq != _calendarLoadSeq) return;
      setState(() => _calendarError = '달력 내역을 불러오지 못했습니다.');
    } finally {
      if (mounted && seq == _calendarLoadSeq) {
        setState(() => _calendarLoading = false);
      }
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

  void _notifySelfMutated() {
    _selfMutatedRefreshSkips += 1;
    widget.onDataMutated();
  }

  void _showFeedbackSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
        sort: _sort,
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
    final categories = _effectiveCategories;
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
                Row(
                  children: [
                    Text(
                      '카테고리 필터',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      key: const ValueKey<String>('fin_cat_filter_edit_btn'),
                      onPressed: () => Navigator.of(ctx).pop('__MANAGE__'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('수정'),
                    ),
                  ],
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
                    for (final cat in categories)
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
    if (!mounted || picked == null) return;
    if (picked == '__MANAGE__') {
      await _openCategoryManagerSheet();
      return;
    }
    setState(() => _category = picked);
    widget.onClearExternalFilters();
    _reloadActiveMode();
  }

  Future<void> _openCategoryManagerSheet() async {
    final newCatCtrl = TextEditingController();
    final rawActiveMonth = _viewMode == FinTransactionsViewMode.calendar
        ? _calendarMonth
        : (widget.selectedMonth ?? '');
    final activeMonth =
        RegExp(r'^\d{4}-\d{2}$').hasMatch(rawActiveMonth.trim())
            ? rawActiveMonth.trim()
            : 'ALL';
    final isSpecificMonth = activeMonth != 'ALL';
    final monthShort = isSpecificMonth
        ? '${int.tryParse(activeMonth.substring(5, 7)) ?? 0}월'
        : '';

    List<FinCategoryItem> items = const [];
    var loading = true;
    var busy = false;
    String? errorText;
    var initialized = false;
    var mutated = false;

    void syncCategoryNames(List<FinCategoryItem> list) {
      final names = list.map((e) => e.name).toList();
      if (mounted) {
        setState(() => _localCategories = names);
      }
      widget.onCategoriesChanged?.call(names);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> fetchCategories() async {
              setModalState(() {
                loading = true;
                errorText = null;
              });
              try {
                final fetched = await widget.api.getFinCategories(
                  month: isSpecificMonth ? activeMonth : null,
                );
                if (!ctx.mounted) return;
                setModalState(() {
                  items = fetched;
                  loading = false;
                });
                syncCategoryNames(fetched);
              } on ChoaApiException catch (ex) {
                if (!ctx.mounted) return;
                setModalState(() {
                  errorText = ex.message;
                  loading = false;
                });
              }
            }

            if (!initialized) {
              initialized = true;
              Future.microtask(fetchCategories);
            }

            Future<void> handleAdd() async {
              final name = newCatCtrl.text.trim();
              if (name.isEmpty || busy) return;
              setModalState(() {
                busy = true;
                errorText = null;
              });
              try {
                await widget.api.createFinCategory(name);
                newCatCtrl.clear();
                mutated = true;
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text("'$name' 카테고리를 추가했습니다.")),
                  );
                }
                await fetchCategories();
              } on ChoaApiException catch (ex) {
                if (!ctx.mounted) return;
                setModalState(() => errorText = ex.message);
              } finally {
                if (ctx.mounted) setModalState(() => busy = false);
              }
            }

            Future<void> handleRename(FinCategoryItem cat) async {
              if (busy || cat.isProtected) return;
              final renameCtrl = TextEditingController(text: cat.name);
              final nextName = await showDialog<String>(
                context: ctx,
                builder: (dCtx) => AlertDialog(
                  title: const Text('카테고리 이름 변경'),
                  content: TextField(
                    controller: renameCtrl,
                    autofocus: true,
                    maxLength: 64,
                    decoration: const InputDecoration(
                      labelText: '새 카테고리 이름',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dCtx).pop(),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () =>
                          Navigator.of(dCtx).pop(renameCtrl.text.trim()),
                      child: const Text('변경'),
                    ),
                  ],
                ),
              );
              renameCtrl.dispose();
              if (nextName == null ||
                  nextName.isEmpty ||
                  nextName == cat.name ||
                  !ctx.mounted) {
                return;
              }
              setModalState(() {
                busy = true;
                errorText = null;
              });
              try {
                final res = await widget.api.renameFinCategory(cat.id, nextName);
                mutated = true;
                if (mounted && _category == cat.name) {
                  setState(() => _category = nextName);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        "'${cat.name}' → '$nextName' 변경 완료 (거래 ${res.updatedTransactions}건 반영)",
                      ),
                    ),
                  );
                }
                await fetchCategories();
              } on ChoaApiException catch (ex) {
                if (!ctx.mounted) return;
                setModalState(() => errorText = ex.message);
              } finally {
                if (ctx.mounted) setModalState(() => busy = false);
              }
            }

            Future<void> handleDelete(FinCategoryItem cat) async {
              if (busy || cat.isProtected) return;
              final confirmed = await showDialog<bool>(
                context: ctx,
                builder: (dCtx) => AlertDialog(
                  title: Text("'${cat.name}' 삭제"),
                  content: Text(
                    cat.txCount > 0
                        ? "이 카테고리를 삭제하면 할당된 전체 거래 ${cat.txCount}건과 관련 규칙이 자동으로 '미분류'로 변경됩니다. 삭제할까요?"
                        : "이 카테고리를 삭제할까요?\n할당된 거래가 있으면 자동으로 '미분류'로 변경됩니다.",
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dCtx).pop(false),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => Navigator.of(dCtx).pop(true),
                      child: const Text('삭제'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !ctx.mounted) return;

              setModalState(() {
                busy = true;
                errorText = null;
              });
              try {
                final res = await widget.api.deleteFinCategory(cat.id);
                mutated = true;
                if (mounted && _category == cat.name) {
                  setState(() => _category = 'ALL');
                  widget.onClearExternalFilters();
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        "'${cat.name}' 삭제 완료 (${res.reassignedTransactions}건 미분류로 자동 변경)",
                      ),
                    ),
                  );
                }
                await fetchCategories();
              } on ChoaApiException catch (ex) {
                if (!ctx.mounted) return;
                setModalState(() => errorText = ex.message);
              } finally {
                if (ctx.mounted) setModalState(() => busy = false);
              }
            }

            Future<void> handleMove(int idx, int delta) async {
              final targetIdx = idx + delta;
              if (busy ||
                  idx < 0 ||
                  idx >= items.length ||
                  targetIdx < 0 ||
                  targetIdx >= items.length) {
                return;
              }
              final prev = List<FinCategoryItem>.of(items);
              final next = List<FinCategoryItem>.of(items);
              final moved = next.removeAt(idx);
              next.insert(targetIdx, moved);
              setModalState(() {
                items = next;
                busy = true;
                errorText = null;
              });
              try {
                final orderedIds = next
                    .map((c) => c.id)
                    .where((id) => id > 0)
                    .toList();
                final updated = await widget.api.reorderFinCategories(
                  orderedIds,
                  month: isSpecificMonth ? activeMonth : null,
                );
                if (!ctx.mounted) return;
                final resolved = updated.isNotEmpty ? updated : next;
                mutated = true;
                setModalState(() => items = resolved);
                syncCategoryNames(resolved);
              } on ChoaApiException catch (ex) {
                if (!ctx.mounted) return;
                setModalState(() {
                  items = prev;
                  errorText = ex.message;
                });
              } finally {
                if (ctx.mounted) setModalState(() => busy = false);
              }
            }

            final theme = Theme.of(ctx);
            final cs = theme.colorScheme;
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final maxHeight = MediaQuery.of(ctx).size.height * 0.85;
            final totalTxSum =
                items.fold<int>(0, (sum, c) => sum + c.txCount);
            final monthTxSum = items.fold<int>(
              0,
              (sum, c) => sum + (c.monthTxCount ?? c.txCount),
            );
            final metaLabel = loading
                ? 'DB에서 최신 건수를 불러오는 중...'
                : isSpecificMonth
                    ? 'DB 실시간 조회 · $activeMonth $monthTxSum건 / 전체 $totalTxSum건 (지출·수입·이체)'
                    : 'DB 실시간 조회 · 전체 기간 $totalTxSum건 (지출·수입·이체)';

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            '카테고리 수정',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            key: const ValueKey<String>(
                              'fin_refresh_categories_btn',
                            ),
                            tooltip: 'DB에서 건수 다시 읽기',
                            onPressed: (loading || busy) ? null : fetchCategories,
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('완료'),
                          ),
                        ],
                      ),
                      Text(
                        "↑/↓ 화살표로 순서를 조절하면 상단 카테고리 선택에도 바로 반영됩니다. 삭제 시 거래는 '미분류'로 이동합니다.",
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>(
                                'fin_new_category_input',
                              ),
                              controller: newCatCtrl,
                              enabled: !busy,
                              maxLength: 64,
                              onSubmitted: (_) => handleAdd(),
                              decoration: const InputDecoration(
                                hintText: '새 카테고리 이름 (예: 반려동물)',
                                counterText: '',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            key: const ValueKey<String>(
                              'fin_add_category_btn',
                            ),
                            onPressed: busy ? null : handleAdd,
                            child: const Text('추가'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        metaLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 8),
                        StatusBanner(message: errorText!, isError: true),
                      ],
                      const SizedBox(height: 8),
                      Flexible(
                        child: loading
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 32),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                itemCount: items.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (_, idx) {
                                  final cat = items[idx];
                                  final dotColor = finCategoryColor(cat.name);
                                  final showMonthPair =
                                      isSpecificMonth && cat.monthTxCount != null;
                                  final countLabel = showMonthPair
                                      ? '$monthShort ${cat.monthTxCount}건 · 전체 ${cat.txCount}건'
                                      : '전체 ${cat.txCount}건';
                                  final isFirst = idx == 0;
                                  final isLast = idx == items.length - 1;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerLow,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      children: [
                                        IconButton(
                                          key: ValueKey<String>(
                                            'fin_cat_up_${cat.id}',
                                          ),
                                          tooltip: '위로 이동',
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: (busy || isFirst)
                                              ? null
                                              : () => handleMove(idx, -1),
                                          icon: const Icon(
                                            Icons.keyboard_arrow_up_rounded,
                                            size: 20,
                                          ),
                                        ),
                                        IconButton(
                                          key: ValueKey<String>(
                                            'fin_cat_down_${cat.id}',
                                          ),
                                          tooltip: '아래로 이동',
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: (busy || isLast)
                                              ? null
                                              : () => handleMove(idx, 1),
                                          icon: const Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                            size: 20,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Container(
                                          width: 9,
                                          height: 9,
                                          decoration: BoxDecoration(
                                            color: dotColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      cat.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme.bodyMedium
                                                          ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                  if (cat.isProtected) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets
                                                              .symmetric(
                                                        horizontal: 6,
                                                        vertical: 1,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: cs
                                                            .surfaceContainerHighest,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Text(
                                                        '기본',
                                                        style: theme.textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                          fontSize: 10.5,
                                                          color: cs
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              Text(
                                                countLabel,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.labelSmall
                                                    ?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (!cat.isProtected) ...[
                                          IconButton(
                                            key: ValueKey<String>(
                                              'fin_cat_rename_${cat.id}',
                                            ),
                                            tooltip: '이름 변경',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            padding: EdgeInsets.zero,
                                            onPressed: busy
                                                ? null
                                                : () => handleRename(cat),
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          IconButton(
                                            key: ValueKey<String>(
                                              'fin_cat_delete_${cat.id}',
                                            ),
                                            tooltip: '삭제',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            padding: EdgeInsets.zero,
                                            color: const Color(0xFFDC2626),
                                            onPressed: busy
                                                ? null
                                                : () => handleDelete(cat),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 19,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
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

    newCatCtrl.dispose();
    if (mutated && mounted) {
      _notifySelfMutated();
      await _reloadActiveMode();
    }
  }

  Future<void> _openQuickCategoryPicker(FinTransactionItem item) async {
    if (_busyTxIds.contains(item.id)) return;
    final categories = _effectiveCategories;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '카테고리 변경',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${item.merchant} · ${formatKrw(item.amount.abs())}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(ctx).pop('__MANAGE__'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('수정'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final cat in categories)
                      ChoiceChip(
                        avatar: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: finCategoryColor(cat),
                            shape: BoxShape.circle,
                          ),
                        ),
                        label: Text(cat),
                        selected: item.category == cat,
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

    if (!mounted || picked == null) return;
    if (picked == '__MANAGE__') {
      await _openCategoryManagerSheet();
      return;
    }
    if (picked == item.category) return;

    setState(() => _busyTxIds.add(item.id));
    try {
      await widget.api.updateFinTransaction(item.id, category: picked);
      if (!mounted) return;
      if (_category != 'ALL' && _category != picked) {
        setState(() {
          _items = _items.where((t) => t.id != item.id).toList();
          _calendarItems =
              _calendarItems.where((t) => t.id != item.id).toList();
        });
      }
      _notifySelfMutated();
      await _reloadActiveMode();
      _showFeedbackSnackBar("카테고리를 '$picked'(으)로 변경했습니다.");
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      _showFeedbackSnackBar(ex.message);
    } catch (_) {
      _showFeedbackSnackBar('카테고리 변경 중 오류가 발생했습니다.');
    } finally {
      if (mounted) {
        setState(() => _busyTxIds.remove(item.id));
      }
    }
  }

  Future<void> _toggleExcludeTransaction(FinTransactionItem item) async {
    if (_busyTxIds.contains(item.id)) return;
    final nextExcluded = !item.isExcluded;
    setState(() => _busyTxIds.add(item.id));
    try {
      await widget.api.updateFinTransaction(
        item.id,
        isExcluded: nextExcluded,
      );
      if (!mounted) return;
      _notifySelfMutated();
      await _reloadActiveMode();
      _showFeedbackSnackBar(
        nextExcluded ? '정산 합계에서 제외했습니다.' : '정산 합계에 다시 포함했습니다.',
      );
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      _showFeedbackSnackBar(ex.message);
    } catch (_) {
      _showFeedbackSnackBar('거래 상태 변경 중 오류가 발생했습니다.');
    } finally {
      if (mounted) {
        setState(() => _busyTxIds.remove(item.id));
      }
    }
  }

  Future<void> _confirmAndDeleteTransaction(FinTransactionItem item) async {
    if (_busyTxIds.contains(item.id)) return;
    setState(() => _busyTxIds.add(item.id));
    try {
      await widget.api.deleteFinTransaction(item.id);
      if (!mounted) return;
      setState(() {
        _items = _items.where((t) => t.id != item.id).toList();
        _calendarItems =
            _calendarItems.where((t) => t.id != item.id).toList();
      });
      _notifySelfMutated();
      await _reloadActiveMode();
      _showFeedbackSnackBar('${item.merchant} 내역을 삭제했습니다.');
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      _showFeedbackSnackBar(ex.message);
    } catch (_) {
      _showFeedbackSnackBar('거래 내역 삭제 중 오류가 발생했습니다.');
    } finally {
      if (mounted) {
        setState(() => _busyTxIds.remove(item.id));
      }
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
    var txType = item.txType;
    var isFixed = item.isFixed;
    var isExcluded = item.isExcluded;
    final dateCtrl = TextEditingController(text: item.txDate);
    final merchantCtrl = TextEditingController(text: item.merchant);
    final amountCtrl = TextEditingController(text: '${item.amount.abs()}');
    final methodCtrl = TextEditingController(text: item.paymentMethodName);
    final memoCtrl = TextEditingController(text: item.memo);
    final categories = _effectiveCategories.contains(item.category)
        ? _effectiveCategories
        : [item.category, ..._effectiveCategories];

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final theme = Theme.of(ctx);
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.88,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '거래 내역 수정',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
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
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: methodCtrl,
                        decoration: const InputDecoration(
                          labelText: '결제수단',
                        ),
                      ),
                      const SizedBox(height: 12),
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
                          for (final cat in categories)
                            ChoiceChip(
                              label: Text(cat),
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
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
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
              ),
            );
          },
        );
      },
    );

    final nextDate = dateCtrl.text.trim();
    final nextMerchant = merchantCtrl.text.trim();
    final nextAmountAbs =
        int.tryParse(amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final nextMethod = methodCtrl.text.trim();
    final nextMemo = memoCtrl.text.trim();

    dateCtrl.dispose();
    merchantCtrl.dispose();
    amountCtrl.dispose();
    methodCtrl.dispose();
    memoCtrl.dispose();
    if (action == null || !mounted) return;

    setState(() => _busyTxIds.add(item.id));
    try {
      if (action == 'delete') {
        await widget.api.deleteFinTransaction(item.id);
        if (!mounted) return;
        _notifySelfMutated();
        await _reloadActiveMode();
        _showFeedbackSnackBar('${item.merchant} 내역을 삭제했습니다.');
      } else if (action == 'save') {
        final signedAmount = nextAmountAbs > 0
            ? (txType == 'expense' ? -nextAmountAbs : nextAmountAbs)
            : item.amount;
        await widget.api.updateFinTransaction(
          item.id,
          txDate: RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(nextDate)
              ? nextDate
              : null,
          txType: txType,
          merchant: nextMerchant.isNotEmpty ? nextMerchant : null,
          paymentMethodName: nextMethod.isNotEmpty ? nextMethod : null,
          amount: signedAmount,
          category: selectedCat,
          isFixed: isFixed,
          isExcluded: isExcluded,
          memo: nextMemo,
        );
        if (!mounted) return;
        _notifySelfMutated();
        await _reloadActiveMode();
        _showFeedbackSnackBar('거래 내역을 수정했습니다.');
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      _showFeedbackSnackBar(ex.message);
    } catch (_) {
      _showFeedbackSnackBar('거래 내역 저장 중 오류가 발생했습니다.');
    } finally {
      if (mounted) {
        setState(() => _busyTxIds.remove(item.id));
      }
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
                              for (final c in _effectiveCategories)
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
      if (!mounted) return;
      _notifySelfMutated();
      await _reloadActiveMode();
      _showFeedbackSnackBar('$merchant 내역을 추가했습니다.');
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      _showFeedbackSnackBar(ex.message);
    } catch (_) {
      _showFeedbackSnackBar('거래 내역 추가 중 오류가 발생했습니다.');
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
              onChangeCategory: _openQuickCategoryPicker,
              onToggleExclude: _toggleExcludeTransaction,
              onEditTransaction: _openEditSheet,
              onDeleteTransaction: _confirmAndDeleteTransaction,
              onAddForDate: (dateStr) => _openAddSheet(initialDate: dateStr),
              onRefresh: _loadCalendar,
              busyTxIds: _busyTxIds,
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
                      ('all', '전체'),
                      ('expense', '지출'),
                      ('income', '수입'),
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
                    const SizedBox(width: 6),
                    FilterChip(
                      key: const ValueKey<String>('fin_tx_sort_amount_chip'),
                      selected:
                          _sort == 'amount_desc' || _sort == 'amount_asc',
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        _sort == 'amount_desc'
                            ? '금액 ↓'
                            : _sort == 'amount_asc'
                                ? '금액 ↑'
                                : '금액 ⇅',
                      ),
                      onSelected: (_) => _toggleAmountSort(),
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
                        '${widget.selectedMonth == null || widget.selectedMonth == 'ALL' ? '전체 기간' : widget.selectedMonth} · 전체 $_total개 중 ${items.length}개 표시${_sort == 'amount_desc' ? ' · 많이 쓴 순' : _sort == 'amount_asc' ? ' · 적은 순' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: _toggleAmountSort,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '합계 ${formatSignedKrw(_signedSum)}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: _sort == 'amount_desc' ||
                                        _sort == 'amount_asc'
                                    ? cs.primary
                                    : null,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              _sort == 'amount_desc'
                                  ? Icons.arrow_downward_rounded
                                  : _sort == 'amount_asc'
                                      ? Icons.arrow_upward_rounded
                                      : Icons.swap_vert_rounded,
                              size: 14,
                              color: _sort == 'amount_desc' ||
                                      _sort == 'amount_asc'
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ],
                        ),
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
                        itemCount: items.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (ctx, idx) {
                          if (idx >= items.length) {
                            if (hasMore) {
                              final nextAdd = (_total - items.length)
                                  .clamp(0, _pageSize);
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: OutlinedButton(
                                  key: const ValueKey<String>(
                                    'fin_tx_load_more_btn',
                                  ),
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
                                          '전체 $_total개 중 ${items.length}개 표시 (+$nextAdd개)',
                                        ),
                                ),
                              );
                            }
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Center(
                                child: Text(
                                  '전체 $_total개 중 ${items.length}개 모두 표시',
                                  key: const ValueKey<String>(
                                    'fin_tx_all_shown_label',
                                  ),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }
                          final tx = items[idx];
                          return FinTransactionActionCard(
                            tx: tx,
                            showDate: true,
                            showTime: false,
                            isBusy: _busyTxIds.contains(tx.id),
                            onChangeCategory: () =>
                                _openQuickCategoryPicker(tx),
                            onToggleExclude: () =>
                                _toggleExcludeTransaction(tx),
                            onEdit: () => _openEditSheet(tx),
                            onDelete: () => _confirmAndDeleteTransaction(tx),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}
