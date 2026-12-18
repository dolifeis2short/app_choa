import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../utils/fin_formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Fin Tab 4 ("자산·대출"): Full BankSalad (뱅샐현황) assets, investments,
/// debts, and loans breakdown with net worth KPIs.
class FinAssetsTab extends StatefulWidget {
  const FinAssetsTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.refreshToken,
    required this.onOpenUpload,
  });

  final ChoaApiClient api;
  final bool isActive;
  final int refreshToken;
  final VoidCallback onOpenUpload;

  @override
  State<FinAssetsTab> createState() => _FinAssetsTabState();
}

class _FinAssetsTabState extends State<FinAssetsTab> {
  FinAssetsData? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant FinAssetsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.isActive && widget.isActive && !_loadedOnce) ||
        oldWidget.refreshToken != widget.refreshToken) {
      if (widget.isActive) _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getFinAssets();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;

    return RefreshIndicator(
      onRefresh: _load,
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
                      '뱅크샐러드 엑셀(.xlsx)을 업로드하면 뱅샐현황 시트의 입출금·예적금·투자·대출 내역이 자동 반영됩니다.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: widget.onOpenUpload,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: const Text('엑셀 명세서 업로드'),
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
      ],
    );
  }

  Widget _buildAssetsListCard(
    FinAssetsData data,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final combined = [
      ...data.assets,
      ...data.investments,
    ].where((a) => a.balance != 0).toList();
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
                  child: Text(
                    '입출금 · 저축 · 투자 자산 (${combined.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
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
            const SizedBox(height: 10),
            if (combined.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '등록된 자산 항목이 없습니다.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final a in combined)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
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
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.productName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              [
                                if (a.institution.isNotEmpty) a.institution,
                                if (a.category.isNotEmpty) a.category,
                                a.section == 'investment' ? '투자' : '현금·예금',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatKrw(a.balance),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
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
                  child: Text(
                    '보유 대출 · 부채 현황 (${items.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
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
            const SizedBox(height: 10),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '등록된 대출·부채 내역이 없습니다.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final loan in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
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
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              loan.productName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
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
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatKrw(loan.balance),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFDC2626),
                          fontFeatures: const [FontFeature.tabularFigures()],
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
}
