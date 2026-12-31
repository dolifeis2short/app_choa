import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

/// Native Portfolio tab ("내 잔고") displaying Toss Securities US account
/// summary, buying power cash, and US stock holdings.
class PortfolioTab extends StatefulWidget {
  const PortfolioTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectSymbol,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<String> onSelectSymbol;

  @override
  State<PortfolioTab> createState() => _PortfolioTabState();
}

class _PortfolioTabState extends State<PortfolioTab>
    with WidgetsBindingObserver {
  static const Duration _revisitFreshTtl = Duration(seconds: 15);

  PortfolioData? _portfolio;
  bool _loading = false;
  bool _refreshing = false;
  bool _autoRefresh = true;
  bool _hasLoadedOnce = false;
  DateTime? _lastFetchedAt;
  String? _errorMessage;
  Timer? _pollTimer;
  bool _appResumed = true;

  bool _isFresh() {
    final last = _lastFetchedAt;
    if (last == null) return false;
    return DateTime.now().difference(last) < _revisitFreshTtl;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) {
      _hasLoadedOnce = true;
      _loadPortfolio();
    }
    _restartTimer();
  }

  @override
  void didUpdateWidget(covariant PortfolioTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      _restartTimer();
    }
    if (!oldWidget.isActive && widget.isActive) {
      if (!_hasLoadedOnce) {
        _hasLoadedOnce = true;
        _loadPortfolio();
      } else if (!_isFresh()) {
        _loadPortfolio(silent: _portfolio != null);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _restartTimer();
    if (_appResumed && widget.isActive && _autoRefresh && !_isFresh()) {
      _loadPortfolio(silent: _portfolio != null);
    }
  }

  void _restartTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!_autoRefresh || !widget.isActive || !_appResumed) return;
    _pollTimer = Timer.periodic(AppConfig.portfolioPollInterval, (_) {
      if (mounted && widget.isActive && _appResumed && !_refreshing) {
        _loadPortfolio(silent: true, forceRefresh: true);
      }
    });
  }

  Future<void> _loadPortfolio({
    bool silent = false,
    bool force = false,
    bool forceRefresh = false,
  }) async {
    if (silent) {
      if (mounted) setState(() => _refreshing = true);
    } else {
      if (mounted) setState(() => _loading = true);
    }
    if (mounted) setState(() => _errorMessage = null);

    try {
      final data = await widget.api.getPortfolio(
        refresh: force,
        forceRefresh: force || forceRefresh,
      );
      if (!mounted) return;
      _lastFetchedAt = DateTime.now();
      setState(() => _portfolio = data);
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _errorMessage = ex.message);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final brightness = theme.brightness;
    final pf = _portfolio;

    return RefreshIndicator(
      onRefresh: () => _loadPortfolio(silent: true, force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          // Header controls row
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: ChoaColors.liveGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          pf?.accountNo != null
                              ? '토스증권 · ${pf!.accountNo}'
                              : '토스증권 미국 계좌',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: ChoaColors.liveGreen,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (_autoRefresh) ...[
                      const SizedBox(width: 6),
                      const LiveBadge(),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  setState(() => _autoRefresh = !_autoRefresh);
                  _restartTimer();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _autoRefresh
                            ? Icons.sync_rounded
                            : Icons.sync_disabled_rounded,
                        size: 16,
                        color: _autoRefresh
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '30초',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: _autoRefresh
                              ? cs.primary
                              : cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '새로고침',
                visualDensity: VisualDensity.compact,
                onPressed: (_refreshing || _loading)
                    ? null
                    : () => _loadPortfolio(silent: true, force: true),
                icon: _refreshing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),

          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StatusBanner(message: _errorMessage!, isError: true),
            ),

          if (_loading && pf == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('토스증권 계좌 잔고와 보유 종목을 불러오는 중...'),
                ],
              ),
            )
          else if (pf != null) ...[
            const SizedBox(height: 12),
            // Primary Hero Asset Card
            _HeroAssetCard(portfolio: pf, brightness: brightness),
            const SizedBox(height: 12),
            // Cash Buying Power Card
            _CashCard(portfolio: pf),
            const SizedBox(height: 20),
            // Holdings section title
            Row(
              children: [
                Text(
                  '보유 미국 주식',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${pf.usItems.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Spacer(),
                if (pf.fetchedAt != null)
                  Text(
                    '갱신 ${formatTimeOnly(pf.fetchedAt)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (pf.usItems.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 36,
                    horizontal: 16,
                  ),
                  child: Text(
                    '현재 보유 중인 미국 주식이 없습니다.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (int i = 0; i < pf.usItems.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: cs.outlineVariant.withValues(alpha: 0.5),
                        ),
                      _HoldingRow(
                        item: pf.usItems[i],
                        onTap: () => widget.onSelectSymbol(pf.usItems[i].symbol),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '종목을 누르면 상세 차트로 이동합니다',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.circle, size: 8, color: ChoaColors.priceUp),
                      const SizedBox(width: 4),
                      Text('수익', style: theme.textTheme.labelSmall),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.circle,
                        size: 8,
                        color: ChoaColors.priceDown,
                      ),
                      const SizedBox(width: 4),
                      Text('손실', style: theme.textTheme.labelSmall),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroAssetCard extends StatelessWidget {
  const _HeroAssetCard({required this.portfolio, required this.brightness});

  final PortfolioData portfolio;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plColor = ChoaColors.signColor(portfolio.usdProfitLoss, brightness);
    final rate = portfolio.usdProfitRate;
    final fx = portfolio.usdKrwRate;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '미국 주식 + 달러 총 자산',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              formatUsd(portfolio.totalUsdAsset),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (fx != null) ...[
              const SizedBox(height: 4),
              Text(
                '약 ${formatKrw(portfolio.totalUsdAsset * fx)} · 환율 ${fx.toStringAsFixed(2)}원',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '평가손익',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              formatSignedMoney(
                                portfolio.usdProfitLoss,
                                'USD',
                              ),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: plColor,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (rate != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: plColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  formatRatioPercent(rate),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: plColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '주식 평가 · 원금',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        formatUsd(portfolio.usdStockValue),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        '원금 ${formatUsd(portfolio.usdPurchaseAmount)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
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

class _CashCard extends StatelessWidget {
  const _CashCard({required this.portfolio});

  final PortfolioData portfolio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '주문 가능 달러 (USD)',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatUsd(portfolio.usdCash),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 1,
              height: 34,
              color: cs.outlineVariant.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '원화 예수금 (환전 가능)',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatKrw(portfolio.krwCash),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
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

class _HoldingRow extends StatelessWidget {
  const _HoldingRow({required this.item, required this.onTap});

  final HoldingItemData item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plColor = ChoaColors.signColor(
      item.profitLossAmount,
      theme.brightness,
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
                          formatQuantity(item.quantity),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.symbol} · 평단 ${formatMoney(item.averagePurchasePrice, item.currency)} · 현재 ${formatMoney(item.lastPrice, item.currency)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatMoney(item.marketValueAmount, item.currency),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatSignedMoney(item.profitLossAmount, item.currency)} (${formatRatioPercent(item.profitLossRate)})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: plColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
