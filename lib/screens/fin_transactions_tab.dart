import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 2 ("내역"): Searchable, filterable transaction ledger with
/// inline category / fixed / exclude (Dutch-pay) editing and manual entry.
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
  });

  final ChoaApiClient api;
  final bool isActive;
  final String? selectedMonth;
  final String? initialCategory;
  final String? initialMethod;
  final int refreshToken;
  final VoidCallback onClearExternalFilters;
  final VoidCallback onDataMutated;

  @override
  State<FinTransactionsTab> createState() => _FinTransactionsTabState();
}

class _FinTransactionsTabState extends State<FinTransactionsTab> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _txType = 'expense'; // expense | income | transfer | all
  String _category = 'ALL';
  String _method = 'ALL';

  FinTransactionsResponse? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? 'ALL';
    _method = widget.initialMethod ?? 'ALL';
    if (widget.isActive) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant FinTransactionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    var shouldReload = false;
    if (oldWidget.initialCategory != widget.initialCategory &&
        widget.initialCategory != null) {
      _category = widget.initialCategory!;
      _txType = 'expense';
      shouldReload = true;
    }
    if (oldWidget.initialMethod != widget.initialMethod &&
        widget.initialMethod != null) {
      _method = widget.initialMethod!;
      _txType = 'expense';
      shouldReload = true;
    }
    if (oldWidget.selectedMonth != widget.selectedMonth ||
        oldWidget.refreshToken != widget.refreshToken) {
      shouldReload = true;
    }
    if (!oldWidget.isActive && widget.isActive && !_loadedOnce) {
      shouldReload = true;
    }
    if (shouldReload && widget.isActive) {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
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
        limit: 150,
      );
      if (!mounted) return;
      setState(() {
        _data = res;
        _loadedOnce = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _error = ex.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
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
        await _load();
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
        await _load();
      }
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    }
  }

  Future<void> _openAddSheet() async {
    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final dateCtrl = TextEditingController(text: todayStr);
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
      await _load();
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
    final data = _data;
    final items = data?.items ?? const <FinTransactionItem>[];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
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
                    if (_category != 'ALL')
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          label: Text('분류: $_category'),
                          visualDensity: VisualDensity.compact,
                          onDeleted: () {
                            setState(() => _category = 'ALL');
                            widget.onClearExternalFilters();
                            _load();
                          },
                        ),
                      ),
                    if (_method != 'ALL')
                      InputChip(
                        label: Text('수단: $_method'),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () {
                          setState(() => _method = 'ALL');
                          widget.onClearExternalFilters();
                          _load();
                        },
                      ),
                  ],
                ),
              ),
              if (data != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      '${widget.selectedMonth == null || widget.selectedMonth == 'ALL' ? '전체' : widget.selectedMonth} · ${data.total}건',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '합계 ${formatSignedKrw(data.signedSum)}',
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
            child: _loading && data == null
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
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (ctx, idx) {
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
                                                fontSize: 10.5,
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
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
