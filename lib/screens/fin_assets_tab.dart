import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 4 ("자산·대출"): Full BankSalad (뱅샐현황) & manual assets,
/// investments, debts, and loans breakdown with net worth KPIs and CRUD.
class FinAssetsTab extends StatefulWidget {
  const FinAssetsTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onOpenUpload,
    this.onDataMutated,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final VoidCallback onOpenUpload;
  final VoidCallback? onDataMutated;

  @override
  State<FinAssetsTab> createState() => _FinAssetsTabState();
}

class _FinAssetsTabState extends State<FinAssetsTab> {
  FinAssetsData? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  bool _reordering = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant FinAssetsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.refreshToken != widget.refreshToken;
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
      final res = await widget.api.getFinAssets(forceRefresh: forceRefresh);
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

  List<FinAssetEntry> _sortedCombinedAssets(FinAssetsData data) {
    final list = <FinAssetEntry>[
      ...data.assets,
      ...data.investments,
    ].where((a) => a.balance != 0).toList();
    list.sort((a, b) {
      final sa = a.sortOrder ?? (1 << 30);
      final sb = b.sortOrder ?? (1 << 30);
      if (sa != sb) return sa.compareTo(sb);
      final balDiff = b.balance.compareTo(a.balance);
      if (balDiff != 0) return balDiff;
      return a.id.compareTo(b.id);
    });
    return list;
  }

  Future<void> _handleReorder(
    List<FinAssetEntry> currentList,
    int idx,
    int delta, {
    required bool isLoanGroup,
  }) async {
    final targetIdx = idx + delta;
    final data = _data;
    if (_reordering ||
        data == null ||
        idx < 0 ||
        idx >= currentList.length ||
        targetIdx < 0 ||
        targetIdx >= currentList.length) {
      return;
    }

    final prevData = data;
    final nextList = List<FinAssetEntry>.of(currentList);
    final moved = nextList.removeAt(idx);
    nextList.insert(targetIdx, moved);

    final stamped = <FinAssetEntry>[
      for (int i = 0; i < nextList.length; i++)
        FinAssetEntry(
          id: nextList[i].id,
          section: nextList[i].section,
          category: nextList[i].category,
          institution: nextList[i].institution,
          productName: nextList[i].productName,
          principal: nextList[i].principal,
          balance: nextList[i].balance,
          interestRate: nextList[i].interestRate,
          sortOrder: (i + 1) * 10,
          serverMonthlyInterest: nextList[i].serverMonthlyInterest,
          serverAnnualInterest: nextList[i].serverAnnualInterest,
        ),
    ];

    final optimistic = isLoanGroup
        ? FinAssetsData(
            snapshotDate: data.snapshotDate,
            assetsTotal: data.assetsTotal,
            investmentsTotal: data.investmentsTotal,
            debtsTotal: data.debtsTotal,
            netWorth: data.netWorth,
            assets: data.assets,
            investments: data.investments,
            debts: data.loans.isNotEmpty ? data.debts : stamped,
            loans: data.loans.isNotEmpty ? stamped : data.loans,
            monthlyInterestTotal: data.monthlyInterestTotal,
            annualInterestTotal: data.annualInterestTotal,
            weightedInterestRate: data.weightedInterestRate,
          )
        : FinAssetsData(
            snapshotDate: data.snapshotDate,
            assetsTotal: data.assetsTotal,
            investmentsTotal: data.investmentsTotal,
            debtsTotal: data.debtsTotal,
            netWorth: data.netWorth,
            assets: stamped.where((e) => e.section == 'asset').toList(),
            investments:
                stamped.where((e) => e.section == 'investment').toList(),
            debts: data.debts,
            loans: data.loans,
            monthlyInterestTotal: data.monthlyInterestTotal,
            annualInterestTotal: data.annualInterestTotal,
            weightedInterestRate: data.weightedInterestRate,
          );

    setState(() {
      _reordering = true;
      _data = optimistic;
    });

    try {
      final orderedIds = stamped.map((e) => e.id).where((id) => id > 0).toList();
      final updated = await widget.api.reorderFinAssets(orderedIds);
      if (!mounted) return;
      setState(() => _data = updated);
      widget.onDataMutated?.call();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _data = prevData);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  Widget _buildOrderButtons({
    required ColorScheme cs,
    required int idx,
    required int length,
    required int itemId,
    required String groupTag,
    required VoidCallback onMoveUp,
    required VoidCallback onMoveDown,
  }) {
    final canUp = idx > 0 && !_reordering;
    final canDown = idx < length - 1 && !_reordering;

    Widget arrowBtn({
      required Key key,
      required IconData icon,
      required String tooltip,
      required bool enabled,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(5),
          onTap: enabled ? onTap : null,
          child: Container(
            width: 24,
            height: 20,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: cs.outlineVariant.withValues(
                  alpha: enabled ? 0.85 : 0.35,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 15,
              color: enabled
                  ? cs.onSurfaceVariant
                  : cs.onSurfaceVariant.withValues(alpha: 0.28),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        arrowBtn(
          key: ValueKey<String>('fin_${groupTag}_up_$itemId'),
          icon: Icons.keyboard_arrow_up_rounded,
          tooltip: '위로 이동',
          enabled: canUp,
          onTap: onMoveUp,
        ),
        const SizedBox(height: 3),
        arrowBtn(
          key: ValueKey<String>('fin_${groupTag}_down_$itemId'),
          icon: Icons.keyboard_arrow_down_rounded,
          tooltip: '아래로 이동',
          enabled: canDown,
          onTap: onMoveDown,
        ),
      ],
    );
  }

  String _resolveLoanWriteSection({FinAssetEntry? existing}) {
    if (existing != null &&
        (existing.section == 'debt' || existing.section == 'loan')) {
      return existing.section;
    }
    final data = _data;
    if (data != null && data.loans.isEmpty && data.debts.isNotEmpty) {
      return 'debt';
    }
    return 'loan';
  }

  Future<void> _openAssetEditorSheet({
    FinAssetEntry? existing,
    String initialGroup = 'asset', // 'asset' | 'investment' | 'loan'
  }) async {
    final result = await showModalBottomSheet<_AssetEditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AssetEditorSheet(
        existing: existing,
        initialGroup: initialGroup,
      ),
    );

    if (result == null || !mounted) return;

    if (result.delete && existing != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('항목 삭제'),
          content: Text(
            '${existing.productName} (${formatKrw(existing.balance)}) 항목을 삭제할까요?',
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
        await widget.api.deleteFinAsset(existing.id);
        widget.onDataMutated?.call();
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${existing.productName} 항목을 삭제했습니다.')),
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
      final isLoanGroup = result.group == 'loan';
      final section = isLoanGroup
          ? _resolveLoanWriteSection(existing: existing)
          : result.group;
      try {
        if (existing != null) {
          await widget.api.updateFinAsset(
            existing.id,
            section: section,
            productName: result.productName,
            institution: result.institution,
            category: result.category,
            balance: result.balance,
            principal: isLoanGroup ? result.principal : 0,
            interestRate: isLoanGroup ? result.interestRate : null,
            clearInterestRate: !isLoanGroup || result.interestRate == null,
          );
          widget.onDataMutated?.call();
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${result.productName} 항목을 수정했습니다.')),
            );
          }
        } else {
          await widget.api.createFinAsset(
            section: section,
            productName: result.productName,
            institution: result.institution,
            category: result.category,
            balance: result.balance,
            principal: isLoanGroup ? result.principal : 0,
            interestRate: isLoanGroup ? result.interestRate : null,
          );
          widget.onDataMutated?.call();
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${result.productName} 항목을 추가했습니다.')),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;

    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_error != null) ...[
            StatusBanner(message: _error!, isError: true),
            const SizedBox(height: 10),
          ],
          if (_loading && data == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (data == null || data.snapshotDate == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      Icons.account_balance_rounded,
                      size: 42,
                      color: cs.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '자산 · 대출 스냅샷이 없습니다',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '자산·대출 항목을 직접 추가하거나 뱅크샐러드 엑셀(.xlsx)을 업로드해 현황을 관리할 수 있습니다.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () =>
                              _openAssetEditorSheet(initialGroup: 'asset'),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('자산 추가'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _openAssetEditorSheet(initialGroup: 'loan'),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('대출 추가'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenUpload,
                          icon: const Icon(Icons.upload_file_rounded, size: 18),
                          label: const Text('엑셀 업로드'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else ...[
            _buildNetWorthHeader(data, theme, cs),
            const SizedBox(height: 12),
            _buildAssetsListCard(data, theme, cs),
            const SizedBox(height: 12),
            _buildLoansListCard(data, theme, cs),
          ],
        ],
      ),
    );
  }

  Widget _buildNetWorthHeader(
    FinAssetsData data,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final totalAssets = data.assetsTotal + data.investmentsTotal;
    final netColor = data.netWorth >= 0
        ? const Color(0xFF16A34A)
        : const Color(0xFFDC2626);
    final debtCount =
        data.loans.isNotEmpty ? data.loans.length : data.debts.length;

    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '순자산 (자산 - 부채)',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '기준일 ${data.snapshotDate ?? ''}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formatSignedKrw(data.netWorth),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: netColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '총 자산 (예금·투자)',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatKrw(totalAssets),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: cs.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '현금 ${formatCompactKrw(data.assetsTotal)} · 투자 ${formatCompactKrw(data.investmentsTotal)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '총 대출 · 부채',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatKrw(data.debtsTotal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFDC2626),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '보유 대출·부채 $debtCount건',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (data.annualInterestTotal > 0) ...[
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '예상 대출 이자 (월)',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '월 ${formatKrw(data.monthlyInterestTotal)}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFD97706),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '연 ${formatKrw(data.annualInterestTotal)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (data.weightedInterestRate != null)
                        Text(
                          '평균 연 ${data.weightedInterestRate!.toStringAsFixed(2)}%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAssetsListCard(
    FinAssetsData data,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final combined = _sortedCombinedAssets(data);
    final totalAssets = data.assetsTotal + data.investmentsTotal;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '입출금 · 저축 · 투자 자산 (${combined.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatKrw(totalAssets),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: cs.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => _openAssetEditorSheet(initialGroup: 'asset'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('추가', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (combined.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '등록된 자산 항목이 없습니다. 위 [추가] 버튼으로 등록하세요.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (int idx = 0; idx < combined.length; idx++) ...[
                Builder(
                  builder: (_) {
                    final a = combined[idx];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          _buildOrderButtons(
                            cs: cs,
                            idx: idx,
                            length: combined.length,
                            itemId: a.id,
                            groupTag: 'asset',
                            onMoveUp: () => _handleReorder(
                              combined,
                              idx,
                              -1,
                              isLoanGroup: false,
                            ),
                            onMoveDown: () => _handleReorder(
                              combined,
                              idx,
                              1,
                              isLoanGroup: false,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _openAssetEditorSheet(existing: a),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 2,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: a.section == 'investment'
                                            ? const Color(0xFF2563EB)
                                            : const Color(0xFF16A34A),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            a.productName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            [
                                              if (a.institution.isNotEmpty)
                                                a.institution,
                                              if (a.category.isNotEmpty)
                                                a.category,
                                              a.section == 'investment'
                                                  ? '투자'
                                                  : '현금·예금',
                                            ].join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      formatKrw(a.balance),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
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
    );
  }

  Widget _buildLoansListCard(
    FinAssetsData data,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final items = (data.loans.isNotEmpty ? data.loans : data.debts)
        .where((x) => x.balance != 0 || x.principal != 0)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '보유 대출 · 부채 현황 (${items.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatKrw(data.debtsTotal),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFDC2626),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => _openAssetEditorSheet(initialGroup: 'loan'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('추가', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '등록된 대출·부채 내역이 없습니다. 위 [추가] 버튼으로 등록하세요.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (int idx = 0; idx < items.length; idx++) ...[
                Builder(
                  builder: (_) {
                    final loan = items[idx];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          _buildOrderButtons(
                            cs: cs,
                            idx: idx,
                            length: items.length,
                            itemId: loan.id,
                            groupTag: 'loan',
                            onMoveUp: () => _handleReorder(
                              items,
                              idx,
                              -1,
                              isLoanGroup: true,
                            ),
                            onMoveDown: () => _handleReorder(
                              items,
                              idx,
                              1,
                              isLoanGroup: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () =>
                                  _openAssetEditorSheet(existing: loan),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 2,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFDC2626),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            loan.productName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            [
                                              if (loan.institution.isNotEmpty)
                                                loan.institution,
                                              if (loan.principal > 0)
                                                '원금 ${formatCompactKrw(loan.principal)}',
                                              if (loan.interestRate != null)
                                                '금리 ${loan.interestRate!.toStringAsFixed(2)}%',
                                            ].join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                          if (loan.monthlyInterest > 0 ||
                                              loan.annualInterest > 0)
                                            Padding(
                                              padding:
                                                  const EdgeInsets.only(top: 2),
                                              child: Text(
                                                '예상 이자 월 ${formatKrw(loan.monthlyInterest)} · 연 ${formatKrw(loan.annualInterest)}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.labelSmall
                                                    ?.copyWith(
                                                  color:
                                                      const Color(0xFFD97706),
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      formatKrw(loan.balance),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFFDC2626),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            if (items.isNotEmpty && data.annualInterestTotal > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFD97706).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '예상 대출 이자 합계',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (data.weightedInterestRate != null)
                            Text(
                              '잔액 기준 · 가중평균 연 ${data.weightedInterestRate!.toStringAsFixed(2)}%',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '월 ${formatKrw(data.monthlyInterestTotal)}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFD97706),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          '연 ${formatKrw(data.annualInterestTotal)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AssetEditorResult {
  const _AssetEditorResult({
    required this.delete,
    this.group = 'asset',
    this.productName = '',
    this.institution = '',
    this.category = '',
    this.balance = 0,
    this.principal = 0,
    this.interestRate,
  });

  final bool delete;
  final String group;
  final String productName;
  final String institution;
  final String category;
  final int balance;
  final int principal;
  final double? interestRate;
}

class _AssetEditorSheet extends StatefulWidget {
  const _AssetEditorSheet({
    required this.existing,
    required this.initialGroup,
  });

  final FinAssetEntry? existing;
  final String initialGroup;

  @override
  State<_AssetEditorSheet> createState() => _AssetEditorSheetState();
}

class _AssetEditorSheetState extends State<_AssetEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _instCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _principalCtrl;
  late final TextEditingController _rateCtrl;
  late String _selectedGroup;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _selectedGroup = existing != null
        ? (existing.section == 'investment'
            ? 'investment'
            : (existing.section == 'loan' || existing.section == 'debt'
                ? 'loan'
                : 'asset'))
        : widget.initialGroup;

    _nameCtrl = TextEditingController(text: existing?.productName ?? '');
    _instCtrl = TextEditingController(text: existing?.institution ?? '');
    _catCtrl = TextEditingController(text: existing?.category ?? '');
    _balanceCtrl = TextEditingController(
      text: existing != null ? existing.balance.toString() : '',
    );
    _principalCtrl = TextEditingController(
      text: existing != null && existing.principal > 0
          ? existing.principal.toString()
          : '',
    );
    _rateCtrl = TextEditingController(
      text: existing?.interestRate != null
          ? existing!.interestRate!.toString()
          : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _instCtrl.dispose();
    _catCtrl.dispose();
    _balanceCtrl.dispose();
    _principalCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  void _validateAndSubmit() {
    final isLoanGroup = _selectedGroup == 'loan';
    final name = _nameCtrl.text.trim();
    final bal = int.tryParse(
      _balanceCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    final prinText = _principalCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
    final prin = prinText.isEmpty ? 0 : (int.tryParse(prinText) ?? -1);
    final rateText = _rateCtrl.text.trim();
    final parsedRate = rateText.isEmpty ? null : double.tryParse(rateText);

    if (name.isEmpty) {
      setState(() => _formError = '상품명 또는 항목명을 입력해 주세요.');
      return;
    }
    if (bal == null || bal < 0) {
      setState(() => _formError = '잔액은 0원 이상의 숫자로 입력해 주세요.');
      return;
    }
    if (isLoanGroup) {
      if (prin < 0) {
        setState(() => _formError = '원금은 0원 이상의 숫자로 입력해 주세요.');
        return;
      }
      if (bal == 0 && prin == 0) {
        setState(() => _formError = '대출 잔액 또는 원금을 0원보다 크게 입력해 주세요.');
        return;
      }
      if (rateText.isNotEmpty &&
          (parsedRate == null || parsedRate < 0 || parsedRate > 100)) {
        setState(() => _formError = '연 금리는 0~100 사이의 숫자로 입력해 주세요.');
        return;
      }
    } else if (bal <= 0) {
      setState(() => _formError = '자산 금액을 0원보다 크게 입력해 주세요.');
      return;
    }

    Navigator.of(context).pop(
      _AssetEditorResult(
        delete: false,
        group: _selectedGroup,
        productName: name,
        institution: _instCtrl.text.trim(),
        category: _catCtrl.text.trim(),
        balance: bal,
        principal: prin,
        interestRate: parsedRate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final isLoanGroup = _selectedGroup == 'loan';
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
              isEdit
                  ? (isLoanGroup ? '대출 · 부채 수정' : '자산 수정')
                  : (isLoanGroup ? '대출 · 부채 추가' : '자산 추가'),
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
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: 'asset',
                  label: Text('현금·예금', style: TextStyle(fontSize: 12.5)),
                ),
                ButtonSegment(
                  value: 'investment',
                  label: Text('투자', style: TextStyle(fontSize: 12.5)),
                ),
                ButtonSegment(
                  value: 'loan',
                  label: Text('대출·부채', style: TextStyle(fontSize: 12.5)),
                ),
              ],
              selected: {_selectedGroup},
              onSelectionChanged: (s) {
                setState(() {
                  _selectedGroup = s.first;
                  _formError = null;
                });
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: isLoanGroup ? '대출 상품명' : '상품명 / 계좌명',
                hintText: isLoanGroup
                    ? '예: 주택담보대출, 마이너스통장'
                    : _selectedGroup == 'investment'
                        ? '예: 미국주식 ISA, S&P500 ETF'
                        : '예: 토스뱅크 통장, 비상금 적금',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _instCtrl,
                    decoration: InputDecoration(
                      labelText: '금융기관',
                      hintText: isLoanGroup ? '예: 국민은행' : '예: 토스뱅크',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _catCtrl,
                    decoration: InputDecoration(
                      labelText: '세부 분류 (선택)',
                      hintText: isLoanGroup
                          ? '예: 담보대출'
                          : _selectedGroup == 'investment'
                              ? '예: 해외주식'
                              : '예: 입출금',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _balanceCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: isLoanGroup ? '남은 대출 잔액 (원)' : '현재 잔액 / 평가액 (원)',
                hintText: '예: 15000000',
              ),
            ),
            if (isLoanGroup) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _principalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '대출 원금 (원, 선택)',
                        hintText: '예: 20000000',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _rateCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '연 금리 (%, 선택)',
                        hintText: '예: 4.25',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (isEdit) ...[
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context)
                        .pop(const _AssetEditorResult(delete: true)),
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
                    child: Text(isEdit ? '변경 저장' : '추가하기'),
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
