import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Native choa.info main hub screen shown first after login.
class HomeTab extends StatefulWidget {
  const HomeTab({
    super.key,
    required this.api,
    required this.session,
    required this.isActive,
    required this.onOpenStock,
    required this.onOpenFin,
    required this.onOpenDoc,
  });

  final ChoaApiClient api;
  final UserSessionInfo session;
  final bool isActive;
  final ValueChanged<int> onOpenStock;
  final VoidCallback onOpenFin;
  final VoidCallback onOpenDoc;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  PortfolioData? _portfolio;
  bool _loadingPortfolio = false;
  bool _fetchedOnce = false;
  String? _portfolioError;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadSummary();
    }
  }

  @override
  void didUpdateWidget(covariant HomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive && !_fetchedOnce) {
      _loadSummary();
    }
  }

  Future<void> _loadSummary({bool refresh = false}) async {
    if (_loadingPortfolio) return;
    setState(() {
      _loadingPortfolio = true;
      if (refresh) _portfolioError = null;
    });
    try {
      final data = await widget.api.getPortfolio(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _portfolio = data;
        _fetchedOnce = true;
        _portfolioError = null;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted) return;
      setState(() {
        _fetchedOnce = true;
        _portfolioError = ex.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fetchedOnce = true;
        _portfolioError = '주식 요약을 불러오지 못했습니다.';
      });
    } finally {
      if (mounted) {
        setState(() => _loadingPortfolio = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = _portfolio;

    return RefreshIndicator(
      onRefresh: () => _loadSummary(refresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _WelcomeCard(
            session: widget.session,
            onRefresh: () => _loadSummary(refresh: true),
            refreshing: _loadingPortfolio && widget.isActive,
          ),
          const SizedBox(height: 14),
          _StockSnapshotCard(
            portfolio: p,
            loading: _loadingPortfolio && widget.isActive && p == null,
            error: _portfolioError,
            onTapOpenStock: () => widget.onOpenStock(0),
            onRetry: () => _loadSummary(refresh: true),
          ),
          const SizedBox(height: 18),
          Text(
            '서비스 바로가기',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '상단 메뉴에서 언제든 각 VM 화면으로 즉시 전환할 수 있습니다.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _ServiceHubCard(
            title: 'Stock',
            host: 'stock.choa.info',
            vmLabel: 'stock-web · 네이티브 5탭',
            description: '미국 주식 잔고, 관심 종목, 미국 ETF, 캔들 차트 및 1초 실시간 호가',
            icon: Icons.show_chart_rounded,
            accentColor: const Color(0xFF2563EB),
            onTap: () => widget.onOpenStock(0),
          ),
          const SizedBox(height: 10),
          _ServiceHubCard(
            title: 'Fin',
            host: 'fin.choa.info',
            vmLabel: 'fin-web · 공용 SSO 웹뷰',
            description: '통합 순자산, 현금흐름·가계부, 미국 주식 배당 캘린더 및 양도세',
            icon: Icons.account_balance_rounded,
            accentColor: const Color(0xFF16A34A),
            onTap: widget.onOpenFin,
          ),
          const SizedBox(height: 10),
          _ServiceHubCard(
            title: 'Doc',
            host: 'doc.choa.info',
            vmLabel: 'doc-web · 공용 SSO 웹뷰',
            description: 'GCP 4-VM 인프라 구조, API 명세, 배포 가이드 및 운영 매뉴얼',
            icon: Icons.menu_book_rounded,
            accentColor: const Color(0xFF7C3AED),
            onTap: widget.onOpenDoc,
          ),
          const SizedBox(height: 18),
          Text(
            'Stock 빠른 메뉴',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _QuickActionChip(
                icon: Icons.account_balance_wallet_outlined,
                label: '내 잔고',
                onTap: () => widget.onOpenStock(0),
              ),
              _QuickActionChip(
                icon: Icons.star_outline_rounded,
                label: '관심 종목',
                onTap: () => widget.onOpenStock(1),
              ),
              _QuickActionChip(
                icon: Icons.layers_outlined,
                label: '미국 ETF',
                onTap: () => widget.onOpenStock(2),
              ),
              _QuickActionChip(
                icon: Icons.candlestick_chart_outlined,
                label: '차트',
                onTap: () => widget.onOpenStock(3),
              ),
              _QuickActionChip(
                icon: Icons.swap_vert_rounded,
                label: '실시간 호가',
                onTap: () => widget.onOpenStock(4),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({
    required this.session,
    required this.onRefresh,
    required this.refreshing,
  });

  final UserSessionInfo session;
  final VoidCallback onRefresh;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.hub_rounded,
                color: cs.onPrimaryContainer,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${session.displayName}님, 환영합니다',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'choa.info 공용 세션 연결됨 · 4개 VM 자동 인증',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '요약 새로고침',
              onPressed: refreshing ? null : onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockSnapshotCard extends StatelessWidget {
  const _StockSnapshotCard({
    required this.portfolio,
    required this.loading,
    required this.error,
    required this.onTapOpenStock,
    required this.onRetry,
  });

  final PortfolioData? portfolio;
  final bool loading;
  final String? error;
  final VoidCallback onTapOpenStock;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = portfolio;

    if (loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(18),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text('Stock 자산 요약을 불러오고 있습니다...')),
            ],
          ),
        ),
      );
    }

    if (p == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.show_chart_rounded, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  error ?? 'Stock 탭에서 보유 종목과 실시간 호가를 확인할 수 있습니다.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                child: const Text('재시도'),
              ),
            ],
          ),
        ),
      );
    }

    final fx = p.usdKrwRate;
    final totalKrw = fx != null
        ? p.krwCash + (p.usdCash + p.usdStockValue) * fx
        : null;
    final pl = p.usdProfitLoss;
    final plColor = ChoaColors.signColor(pl, theme.brightness);
    final rate = p.usdPurchaseAmount > 0 ? pl / p.usdPurchaseAmount : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTapOpenStock,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'STOCK 요약',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '자세히 보기 ›',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                totalKrw != null
                    ? formatKrw(totalKrw)
                    : formatUsd(p.usdStockValue + p.usdCash),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '미국주식 ${formatUsd(p.usdStockValue)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${formatSignedMoney(pl, 'USD')}${rate != null ? ' (${formatRatioPercent(rate)})' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: plColor,
                      fontWeight: FontWeight.w700,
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

class _ServiceHubCard extends StatelessWidget {
  const _ServiceHubCard({
    required this.title,
    required this.host,
    required this.vmLabel,
    required this.description,
    required this.icon,
    required this.accentColor,
    required this.onTap,
  });

  final String title;
  final String host;
  final String vmLabel;
  final String description;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accentColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accentColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      vmLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionChip extends StatelessWidget {
  const _QuickActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ActionChip(
      avatar: Icon(icon, size: 17, color: cs.primary),
      label: Text(
        label,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }
}
