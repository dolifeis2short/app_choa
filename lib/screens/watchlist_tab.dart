import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

const List<({String label, String q})> _quickWatchlistSearches = [
  (label: '애플 (AAPL)', q: 'AAPL'),
  (label: '엔비디아 (NVDA)', q: 'NVDA'),
  (label: '테슬라 (TSLA)', q: 'TSLA'),
  (label: '마이크로소프트 (MSFT)', q: 'MSFT'),
  (label: 'TQQQ', q: 'TQQQ'),
];

/// Native Watchlist tab ("관심 종목") with stock search, favorite management,
/// holdings import, 10-second live quotes, and ±5%/±10% Telegram alert controls.
class WatchlistTab extends StatefulWidget {
  const WatchlistTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectSymbol,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<String> onSelectSymbol;

  @override
  State<WatchlistTab> createState() => _WatchlistTabState();
}

class _WatchlistTabState extends State<WatchlistTab>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();

  List<WatchlistQuoteItem> _watchlist = const [];
  String? _updatedAt;
  bool _loadingList = true;
  bool _refreshing = false;
  bool _autoRefresh = true;
  String? _listError;

  List<StockSearchItem> _searchResults = const [];
  bool _searching = false;
  bool _hasSearched = false;
  String? _searchError;
  int _searchRequestSeq = 0;

  final Set<String> _busySymbols = {};

  WatchlistAlertStatus? _alertStatus;
  bool _alertBusy = false;
  String? _alertMessage;
  bool _importingHoldings = false;
  String? _importNotice;

  Timer? _debounceTimer;
  Timer? _pollTimer;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadWatchlist();
    _loadAlertStatus();
    _restartTimer();
  }

  @override
  void didUpdateWidget(covariant WatchlistTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _loadWatchlist(silent: _watchlist.isNotEmpty);
      _loadAlertStatus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (_appResumed && widget.isActive && _autoRefresh) {
      _loadWatchlist(silent: true);
    }
  }

  void _restartTimer() {
    _pollTimer?.cancel();
    if (!_autoRefresh) return;
    _pollTimer = Timer.periodic(AppConfig.watchlistPollInterval, (_) {
      if (mounted && widget.isActive && _appResumed && !_refreshing) {
        _loadWatchlist(silent: true);
      }
    });
  }

  Future<void> _loadWatchlist({bool silent = false}) async {
    if (silent) {
      if (mounted) setState(() => _refreshing = true);
    } else {
      if (mounted) setState(() => _loadingList = true);
    }
    if (mounted) setState(() => _listError = null);

    try {
      final data = await widget.api.getWatchlist();
      if (!mounted) return;
      setState(() {
        _watchlist = data.items;
        _updatedAt = data.updatedAt ?? DateTime.now().toIso8601String();
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _listError = ex.message);
    } finally {
      if (mounted) {
        setState(() {
          _loadingList = false;
          _refreshing = false;
        });
      }
    }
  }

  Future<void> _loadAlertStatus() async {
    try {
      final status = await widget.api.getWatchlistAlertStatus();
      if (mounted) setState(() => _alertStatus = status);
    } catch (_) {
      // ignore transient errors
    }
  }

  void _onSearchChanged(String text) {
    _debounceTimer?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = const [];
        _searchError = null;
        _hasSearched = false;
        _searching = false;
      });
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _runSearch(trimmed);
    });
  }

  Future<void> _runSearch(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final reqSeq = ++_searchRequestSeq;

    setState(() {
      _searching = true;
      _searchError = null;
    });

    try {
      final items = await widget.api.searchStocks(trimmed, limit: 15);
      if (!mounted || reqSeq != _searchRequestSeq) return;
      setState(() {
        _searchResults = items;
        _hasSearched = true;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized || reqSeq != _searchRequestSeq) return;
      setState(() {
        _searchError = ex.message;
        _searchResults = const [];
      });
    } finally {
      if (mounted && reqSeq == _searchRequestSeq) {
        setState(() => _searching = false);
      }
    }
  }

  Set<String> get _favoriteSymbols => _watchlist.map((e) => e.symbol).toSet();

  Future<void> _toggleFavorite({
    required String symbol,
    required String name,
    required String market,
    required String currency,
  }) async {
    if (_busySymbols.contains(symbol)) return;
    final isFav = _favoriteSymbols.contains(symbol);

    setState(() => _busySymbols.add(symbol));
    try {
      if (isFav) {
        await widget.api.removeFromWatchlist(symbol);
        if (!mounted) return;
        setState(() {
          _watchlist = _watchlist.where((e) => e.symbol != symbol).toList();
          _searchResults = _searchResults
              .map(
                (e) => e.symbol == symbol ? e.copyWith(isFavorite: false) : e,
              )
              .toList();
        });
      } else {
        await widget.api.addToWatchlist(
          symbol: symbol,
          name: name,
          market: market,
          currency: currency,
        );
        if (!mounted) return;
        setState(() {
          _searchResults = _searchResults
              .map(
                (e) => e.symbol == symbol ? e.copyWith(isFavorite: true) : e,
              )
              .toList();
        });
        await _loadWatchlist(silent: true);
      }
      await _loadAlertStatus();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ex.message)),
      );
    } finally {
      if (mounted) setState(() => _busySymbols.remove(symbol));
    }
  }

  Future<void> _handleImportHoldings() async {
    if (_importingHoldings) return;
    setState(() {
      _importingHoldings = true;
      _importNotice = null;
    });
    try {
      final result = await widget.api.importHoldingsToWatchlist();
      if (!mounted) return;
      final notice = result.addedCount > 0
          ? '토스 미국 보유 종목 ${result.addedCount}개를 관심 종목에 추가했습니다.'
          : result.totalHoldings > 0
              ? '미국 보유 종목(${result.totalHoldings}개)이 이미 모두 등록되어 있습니다.'
              : '가져올 미국 보유 종목이 없습니다.';
      setState(() => _importNotice = notice);
      await _loadWatchlist(silent: true);
      await _loadAlertStatus();
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _importNotice = ex.message);
    } finally {
      if (mounted) setState(() => _importingHoldings = false);
    }
  }

  Future<void> _handleToggleAlert(bool nextEnabled) async {
    if (_alertBusy) return;
    setState(() {
      _alertBusy = true;
      _alertMessage = null;
    });
    try {
      final updated = await widget.api.updateWatchlistAlert(nextEnabled);
      if (!mounted) return;
      setState(() {
        _alertStatus = updated;
        _alertMessage = updated.enabled
            ? '관심 종목 ±5% · ±10% 텔레그램 푸시 알림이 켜졌습니다.'
            : '관심 종목 푸시 알림이 꺼졌습니다.';
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _alertMessage = ex.message);
    } finally {
      if (mounted) setState(() => _alertBusy = false);
    }
  }

  Future<void> _handleTestAlert() async {
    if (_alertBusy) return;
    setState(() {
      _alertBusy = true;
      _alertMessage = null;
    });
    try {
      final updated = await widget.api.sendWatchlistTestAlert();
      if (!mounted) return;
      setState(() {
        _alertStatus = updated;
        _alertMessage = '텔레그램으로 테스트 알림을 전송했습니다.';
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _alertMessage = ex.message);
    } finally {
      if (mounted) setState(() => _alertBusy = false);
    }
  }

  Future<void> _handleResetTodayAlerts() async {
    if (_alertBusy) return;
    setState(() {
      _alertBusy = true;
      _alertMessage = null;
    });
    try {
      final updated = await widget.api.resetWatchlistTodayAlerts();
      if (!mounted) return;
      setState(() {
        _alertStatus = updated;
        _alertMessage = '오늘 발송 완료 이력을 초기화했습니다.';
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _alertMessage = ex.message);
    } finally {
      if (mounted) setState(() => _alertBusy = false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _pollTimer?.cancel();
    _searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final favSet = _favoriteSymbols;

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          _loadWatchlist(silent: true),
          _loadAlertStatus(),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Search box
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: _onSearchChanged,
                    onSubmitted: _runSearch,
                    decoration: InputDecoration(
                      hintText: '미국 종목명·티커 검색 (AAPL, NVDA, 테슬라)',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                  if (_searchController.text.trim().isEmpty) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final chip in _quickWatchlistSearches)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                label: Text(
                                  chip.label,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  _searchController.text = chip.q;
                                  _runSearch(chip.q);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_searchError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: StatusBanner(
                        message: _searchError!,
                        isError: true,
                      ),
                    ),
                  if (_searching)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  if (!_searching &&
                      _hasSearched &&
                      _searchResults.isEmpty &&
                      _searchError == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        '검색 결과가 없습니다.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_searchResults.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Divider(height: 1),
                    for (final item in _searchResults)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text('${item.symbol} · ${item.market}'),
                        onTap: () => widget.onSelectSymbol(item.symbol),
                        trailing: StarFavoriteButton(
                          isFavorite:
                              favSet.contains(item.symbol) || item.isFavorite,
                          busy: _busySymbols.contains(item.symbol),
                          onPressed: () => _toggleFavorite(
                            symbol: item.symbol,
                            name: item.name,
                            market: item.market,
                            currency: item.currency,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),

          // Telegram ±5% / ±10% Alert Card
          if (_alertStatus != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.notifications_active_outlined,
                          size: 18,
                          color: _alertStatus!.enabled
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '텔레그램 급등·급락 알림 (±5% · ±10%)',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '추적 종목 ${_alertStatus!.trackedCount}개 · 1분마다 감시',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _alertStatus!.enabled,
                          onChanged: _alertBusy ? null : _handleToggleAlert,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _alertBusy ? null : _handleTestAlert,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.send_rounded, size: 15),
                          label: const Text('테스트 전송'),
                        ),
                        if (_alertStatus!.todaySentAlerts.isNotEmpty) ...[
                          for (final key in _alertStatus!.todaySentAlerts)
                            Chip(
                              label: Text(
                                '${key.replaceAll(':', ' ')}%',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          TextButton(
                            onPressed:
                                _alertBusy ? null : _handleResetTodayAlerts,
                            child: const Text('이력 초기화'),
                          ),
                        ],
                      ],
                    ),
                    if (_alertMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _alertMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],

          // Watchlist toolbar
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '내 관심 종목 (${_watchlist.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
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
                        '10초',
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
                onPressed: (_refreshing || _loadingList)
                    ? null
                    : () => _loadWatchlist(silent: true),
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
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _importingHoldings ? null : _handleImportHoldings,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              icon: _importingHoldings
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded, size: 16),
              label: Text(
                _importingHoldings ? '가져오는 중...' : '토스 보유종목 가져오기',
              ),
            ),
          ),

          if (_importNotice != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StatusBanner(message: _importNotice!),
            ),
          if (_listError != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StatusBanner(message: _listError!, isError: true),
            ),

          const SizedBox(height: 10),
          if (_loadingList && _watchlist.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_watchlist.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 36,
                  horizontal: 16,
                ),
                child: Text(
                  '아직 등록된 관심 종목이 없습니다.\n위 검색창에서 종목을 찾아 별(★)을 눌러 추가해 보세요.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            )
          else
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (int i = 0; i < _watchlist.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    _WatchlistQuoteRow(
                      item: _watchlist[i],
                      busy: _busySymbols.contains(_watchlist[i].symbol),
                      onTap: () => widget.onSelectSymbol(_watchlist[i].symbol),
                      onToggleFavorite: () => _toggleFavorite(
                        symbol: _watchlist[i].symbol,
                        name: _watchlist[i].name,
                        market: _watchlist[i].market,
                        currency: _watchlist[i].currency,
                      ),
                    ),
                  ],
                ],
              ),
            ),

          if (_updatedAt != null && _watchlist.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '종목을 누르면 캔들 차트로 이동합니다 · 최근 갱신 ${formatTimeOnly(_updatedAt)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WatchlistQuoteRow extends StatelessWidget {
  const _WatchlistQuoteRow({
    required this.item,
    required this.busy,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final WatchlistQuoteItem item;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final changeColor = ChoaColors.signColor(
      item.changeAmount,
      theme.brightness,
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 12, 16, 12),
        child: Row(
          children: [
            StarFavoriteButton(
              isFavorite: true,
              busy: busy,
              onPressed: onToggleFavorite,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.market.isNotEmpty
                        ? '${item.symbol} · ${item.market}'
                        : item.symbol,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatMoney(item.lastPrice, item.currency),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                if (item.changePercent != null)
                  Text(
                    '${formatChangeArrow(item.changeAmount, item.currency)} (${formatSignedPercent(item.changePercent)})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: changeColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                else
                  Text(
                    '전일 대비 없음',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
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
