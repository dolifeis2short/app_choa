import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

const String _orderbookActiveGroupPrefKey = 'choa_watchlist_active_group_id';

/// Native Real-Time Orderbook tab ("호가") driven by Toss Open API WebSocket
/// relayed via SSE (`snapshot`, `orderbook`, `trade`, `status`).
class OrderbookTab extends StatefulWidget {
  const OrderbookTab({
    super.key,
    required this.api,
    required this.symbol,
    required this.isActive,
    required this.onSymbolChanged,
    required this.onOpenChart,
  });

  final ChoaApiClient api;
  final String symbol;
  final bool isActive;
  final ValueChanged<String> onSymbolChanged;
  final ValueChanged<String> onOpenChart;

  @override
  State<OrderbookTab> createState() => _OrderbookTabState();
}

class _OrderbookTabState extends State<OrderbookTab>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  Timer? _debounceTimer;
  Timer? _reconnectTimer;
  Timer? _refreshTimer;
  int _searchSeq = 0;

  List<StockSearchItem> _searchResults = const [];
  bool _searching = false;
  bool _hasSearched = false;

  List<WatchlistQuoteItem> _favoriteItems = const [];
  List<WatchlistGroupItem> _favoriteGroups = const [];
  int? _activeGroupId;
  Set<String> _favoriteSymbols = {};
  bool _favoritesLoaded = false;
  bool _favBusy = false;

  StreamSubscription<OrderbookStreamEvent>? _streamSub;
  OrderbookSnapshotData? _snapshot;
  bool _loading = false;
  bool _wsConnected = false;
  bool _reconnecting = false;
  bool _pollingInFlight = false;
  int _reconnectAttempt = 0;
  int _levelsPerSide = 5; // 위 5호가 + 아래 5호가 = 10호가 (10호가 모드: 위 10 + 아래 10)
  static const Duration _fallbackPollInterval = Duration(seconds: 5);

  DateTime? _lastEventReceivedAt;
  DateTime? _lastRefreshedAt;
  String? _errorMessage;
  bool _appResumed = true;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSavedGroupId();
    if (widget.isActive) {
      _hasLoadedOnce = true;
      _loadFavorites();
      _connectStream();
      _startFallbackRefreshTimer();
    }
  }

  Future<void> _restoreSavedGroupId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_orderbookActiveGroupPrefKey);
      if (mounted && saved != null && saved > 0) {
        setState(() => _activeGroupId = saved);
      }
    } catch (_) {
      // ignore storage errors
    }
  }

  Future<void> _saveActiveGroupId(int? groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (groupId == null) {
        await prefs.remove(_orderbookActiveGroupPrefKey);
      } else {
        await prefs.setInt(_orderbookActiveGroupPrefKey, groupId);
      }
    } catch (_) {
      // ignore storage errors
    }
  }

  void _selectGroup(int? groupId) {
    setState(() => _activeGroupId = groupId);
    _saveActiveGroupId(groupId);
  }

  WatchlistGroupItem? get _activeGroup {
    final targetId = _activeGroupId;
    if (targetId == null) return null;
    for (final g in _favoriteGroups) {
      if (g.id == targetId) return g;
    }
    return null;
  }

  WatchlistGroupItem? get _targetAddGroup =>
      _activeGroup ?? (_favoriteGroups.isNotEmpty ? _favoriteGroups.first : null);

  Map<int, int> get _groupCountMap {
    final counts = <int, int>{};
    final fallbackId = _favoriteGroups.isNotEmpty ? _favoriteGroups.first.id : null;
    for (final item in _favoriteItems) {
      final gid = item.groupId ?? fallbackId;
      if (gid != null) {
        counts[gid] = (counts[gid] ?? 0) + 1;
      }
    }
    return counts;
  }

  List<WatchlistQuoteItem> get _visibleFavorites {
    final group = _activeGroup;
    if (group == null) return _favoriteItems;
    final fallbackId = _favoriteGroups.isNotEmpty ? _favoriteGroups.first.id : null;
    return _favoriteItems
        .where((item) => (item.groupId ?? fallbackId) == group.id)
        .toList();
  }

  @override
  void didUpdateWidget(covariant OrderbookTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) {
      _snapshot = null;
      _errorMessage = null;
      _lastEventReceivedAt = null;
      _lastRefreshedAt = null;
      if (widget.isActive) {
        if (!_hasLoadedOnce) {
          _hasLoadedOnce = true;
          _loadFavorites();
        }
        _connectStream();
        _startFallbackRefreshTimer();
      } else {
        _disconnectStream();
      }
    } else if (!oldWidget.isActive && widget.isActive) {
      _hasLoadedOnce = true;
      _loadFavorites();
      _connectStream();
      _startFallbackRefreshTimer();
    } else if (oldWidget.isActive && !widget.isActive) {
      _disconnectStream();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    if (_appResumed && widget.isActive) {
      _connectStream();
      _startFallbackRefreshTimer();
    } else if (!_appResumed) {
      _disconnectStream();
    }
  }

  void _startFallbackRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    if (!widget.isActive || !_appResumed) return;
    _refreshTimer = Timer.periodic(_fallbackPollInterval, (_) {
      _onFallbackTick();
    });
  }

  Future<void> _onFallbackTick() async {
    if (!mounted || !widget.isActive || !_appResumed) return;
    final now = DateTime.now();
    final last = _lastEventReceivedAt;
    // Only fall back to REST snapshot polling when SSE is disconnected or has
    // been silent for >5s, preventing continuous REST storms during quiet/closed markets.
    if (_wsConnected &&
        last != null &&
        now.difference(last) < _fallbackPollInterval) {
      return;
    }
    if (last != null && now.difference(last) < _fallbackPollInterval) {
      return;
    }
    if (_pollingInFlight) return;
    _pollingInFlight = true;
    final symbol = widget.symbol;
    try {
      final fresh = await widget.api.getOrderbook(symbol);
      if (!mounted || widget.symbol != symbol) return;
      final received = DateTime.now();
      setState(() {
        _snapshot = fresh;
        _loading = false;
        _errorMessage = null;
        _lastEventReceivedAt = received;
        _lastRefreshedAt = received;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      // Keep existing snapshot visible; SSE reconnect handles transient errors.
    } catch (_) {
      // ignore transient network glitches on background 5s fallback poll
    } finally {
      _pollingInFlight = false;
    }
  }

  void _disconnectStream() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _streamSub?.cancel();
    _streamSub = null;
    if (mounted) {
      setState(() {
        _loading = false;
        _wsConnected = false;
        _reconnecting = false;
      });
    }
  }

  void _connectStream() {
    _reconnectTimer?.cancel();
    _streamSub?.cancel();
    _streamSub = null;

    if (!mounted || !widget.isActive || !_appResumed) return;

    setState(() {
      _loading = _snapshot == null;
      _errorMessage = null;
    });

    final symbol = widget.symbol;
    _streamSub = widget.api.streamOrderbook(symbol).listen(
      (event) {
        if (!mounted || widget.symbol != symbol) return;
        final now = DateTime.now();
        _lastEventReceivedAt = now;
        switch (event.type) {
          case OrderbookEventType.snapshot:
            setState(() {
              _snapshot = event.snapshot;
              _loading = false;
              _reconnecting = false;
              _reconnectAttempt = 0;
              _errorMessage = null;
              _lastEventReceivedAt = now;
              _lastRefreshedAt = now;
            });
          case OrderbookEventType.orderbook:
            final upd = event.orderbookUpdate;
            if (upd == null) return;
            setState(() {
              _wsConnected = true;
              _loading = false;
              _lastEventReceivedAt = now;
              _lastRefreshedAt = now;
              _snapshot = (_snapshot ??
                      OrderbookSnapshotData(
                        symbol: symbol,
                        name: symbol,
                        market: '',
                        currency: upd.currency,
                        asks: const [],
                        bids: const [],
                        trades: const [],
                      ))
                  .copyWith(
                    timestamp: upd.timestamp,
                    asks: upd.asks,
                    bids: upd.bids,
                    refreshedAt: upd.refreshedAt ?? now.toIso8601String(),
                  );
            });
          case OrderbookEventType.trade:
            final tick = event.tradeTick;
            if (tick == null) return;
            setState(() {
              _wsConnected = true;
              _lastEventReceivedAt = now;
              _lastRefreshedAt = now;
              final base =
                  _snapshot ??
                  OrderbookSnapshotData(
                    symbol: symbol,
                    name: symbol,
                    market: '',
                    currency: tick.currency,
                    asks: const [],
                    bids: const [],
                    trades: const [],
                  );
              final nextTrades = [tick, ...base.trades].take(30).toList();
              final prevClose = base.previousClose;
              final nextChangeAmt = (prevClose != null && prevClose > 0)
                  ? (tick.price - prevClose)
                  : base.changeAmount;
              final nextChangePct = (prevClose != null && prevClose > 0)
                  ? ((tick.price - prevClose) / prevClose) * 100.0
                  : base.changePercent;
              _snapshot = base.copyWith(
                lastPrice: tick.price,
                changeAmount: nextChangeAmt,
                changePercent: nextChangePct,
                trades: nextTrades,
                refreshedAt: now.toIso8601String(),
              );
            });
          case OrderbookEventType.status:
            setState(() {
              _wsConnected = event.connected ?? false;
              _lastEventReceivedAt = now;
              if (_wsConnected) {
                _reconnecting = false;
                _reconnectAttempt = 0;
              }
            });
          case OrderbookEventType.error:
            setState(() {
              _loading = false;
              _errorMessage = event.message;
            });
        }
      },
      onError: (Object err) {
        if (!mounted || widget.symbol != symbol) return;
        if (err is ChoaApiException && err.isUnauthorized) return;
        setState(() {
          _loading = false;
          _wsConnected = false;
          _errorMessage = err.toString();
        });
        _scheduleReconnect();
      },
      onDone: () {
        if (!mounted || widget.symbol != symbol) return;
        setState(() => _wsConnected = false);
        _scheduleReconnect();
      },
      cancelOnError: true,
    );
  }

  void _scheduleReconnect() {
    if (!mounted || !widget.isActive || !_appResumed) return;
    if (_reconnectTimer?.isActive == true) return;
    final delaySec = math.min(12, 2 << math.min(_reconnectAttempt, 2));
    _reconnectAttempt++;
    setState(() => _reconnecting = true);
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (mounted && widget.isActive && _appResumed) {
        _connectStream();
      }
    });
  }

  Future<void> _manualRefresh() async {
    try {
      final fresh = await widget.api.getOrderbook(widget.symbol);
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        _snapshot = fresh;
        _loading = false;
        _errorMessage = null;
        _lastEventReceivedAt = now;
        _lastRefreshedAt = now;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _errorMessage = ex.message);
    }
    if (!_wsConnected) {
      _reconnectAttempt = 0;
      _connectStream();
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final res = await widget.api.getWatchlist(includeQuotes: false);
      if (mounted) {
        final nextGroups = res.groups;
        int? nextActive = _activeGroupId;
        if (nextActive != null && !nextGroups.any((g) => g.id == nextActive)) {
          nextActive = null;
          _saveActiveGroupId(null);
        }
        setState(() {
          _favoriteItems = res.items;
          _favoriteGroups = nextGroups;
          _activeGroupId = nextActive;
          _favoriteSymbols = res.items.map((e) => e.symbol.toUpperCase()).toSet();
          _favoritesLoaded = true;
        });
      }
    } catch (_) {
      // ignore
    }
  }

  void _onSearchChanged(String text) {
    _debounceTimer?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = const [];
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
    final seq = ++_searchSeq;
    setState(() => _searching = true);
    try {
      final items = await widget.api.searchStocks(trimmed, limit: 12);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = items;
        _hasSearched = true;
      });
    } catch (_) {
      // ignore
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  void _pickSymbol(String nextSymbol) {
    _searchController.clear();
    setState(() {
      _searchResults = const [];
      _hasSearched = false;
    });
    widget.onSymbolChanged(nextSymbol.trim().toUpperCase());
  }

  Future<void> _toggleFavorite() async {
    if (_favBusy) return;
    final sym = widget.symbol.toUpperCase();
    final isFav = _favoriteSymbols.contains(sym);

    setState(() => _favBusy = true);
    try {
      if (isFav) {
        await widget.api.removeFromWatchlist(sym);
        if (mounted) {
          setState(() {
            _favoriteSymbols = {..._favoriteSymbols}..remove(sym);
            _favoriteItems = _favoriteItems
                .where((e) => e.symbol.toUpperCase() != sym)
                .toList();
          });
        }
      } else {
        final name = _snapshot?.name ?? sym;
        final market = _snapshot?.market ?? '';
        final currency = _snapshot?.currency ?? 'USD';
        final targetGroup = _targetAddGroup;
        await widget.api.addToWatchlist(
          symbol: sym,
          name: name,
          market: market,
          currency: currency,
          groupId: targetGroup?.id,
        );
        if (mounted) {
          setState(() {
            _favoriteSymbols = {..._favoriteSymbols, sym};
            if (!_favoriteItems.any((e) => e.symbol.toUpperCase() == sym)) {
              _favoriteItems = [
                ..._favoriteItems,
                WatchlistQuoteItem(
                  symbol: sym,
                  name: name,
                  market: market,
                  currency: currency,
                  groupId: targetGroup?.id,
                  groupName: targetGroup?.name,
                ),
              ];
            }
          });
        }
      }
    } on ChoaApiException catch (ex) {
      if (mounted && !ex.isUnauthorized) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(ex.message)));
      }
    } finally {
      if (mounted) setState(() => _favBusy = false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _refreshTimer?.cancel();
    _reconnectTimer?.cancel();
    _streamSub?.cancel();
    _searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final snap = _snapshot;
    final currency = snap?.currency ?? 'USD';
    final changeColor = ChoaColors.signColor(
      snap?.changeAmount,
      theme.brightness,
    );
    final isFav = _favoriteSymbols.contains(widget.symbol.toUpperCase());
    final activeGroup = _activeGroup;
    final countMap = _groupCountMap;
    final visibleFavorites = _visibleFavorites;

    return RefreshIndicator(
      onRefresh: _manualRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          // Search & favorite watchlist chips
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
                    onSubmitted: (v) {
                      if (_searchResults.isNotEmpty) {
                        _pickSymbol(_searchResults.first.symbol);
                      } else if (v.trim().isNotEmpty) {
                        _runSearch(v);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: '호가 볼 미국 종목 검색 (AAPL, NVDA, TSLA)',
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
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 14,
                          color: ChoaColors.starActive,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          activeGroup != null
                              ? '즐겨찾기 · ${activeGroup.name} (${visibleFavorites.length})'
                              : '즐겨찾기 (${_favoriteItems.length})',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    if (_favoriteGroups.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                label: Text(
                                  '전체 (${_favoriteItems.length})',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                selected: _activeGroupId == null,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => _selectGroup(null),
                              ),
                            ),
                            for (final g in _favoriteGroups)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: FilterChip(
                                  label: Text(
                                    '${g.name} (${countMap[g.id] ?? g.count})',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  selected: _activeGroupId == g.id,
                                  showCheckmark: false,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => _selectGroup(g.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    if (visibleFavorites.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final item in visibleFavorites)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(
                                    item.name.isNotEmpty &&
                                            item.name != item.symbol
                                        ? '${item.name} (${item.symbol})'
                                        : item.symbol,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  selected:
                                      widget.symbol.toUpperCase() ==
                                      item.symbol.toUpperCase(),
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => _pickSymbol(item.symbol),
                                ),
                              ),
                          ],
                        ),
                      )
                    else if (_favoritesLoaded)
                      Text(
                        activeGroup != null
                            ? "'${activeGroup.name}' 탭에 등록된 즐겨찾기가 없습니다."
                            : '등록된 즐겨찾기가 없습니다. 종목을 검색하거나 ★ 버튼으로 추가해 보세요.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                  if (_searching)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  if (!_searching && _hasSearched && _searchResults.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        '일치하는 종목이 없습니다.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_searchResults.isNotEmpty) ...[
                    const SizedBox(height: 8),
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
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                        ),
                        onTap: () => _pickSymbol(item.symbol),
                      ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Header quote + WebSocket live indicator
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _WsStatusPill(
                              connected: _wsConnected,
                              reconnecting: _reconnecting,
                            ),
                            if (snap?.market.isNotEmpty == true)
                              Text(
                                snap!.market,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                      StarFavoriteButton(
                        isFavorite: isFav,
                        busy: _favBusy,
                        onPressed: _toggleFavorite,
                      ),
                      IconButton(
                        tooltip: '차트 보기',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.onOpenChart(widget.symbol),
                        icon: const Icon(
                          Icons.candlestick_chart_outlined,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: '새로고침',
                        visualDensity: VisualDensity.compact,
                        onPressed: _manualRefresh,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          snap?.name ?? widget.symbol,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.symbol,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        formatMoney(snap?.lastPrice, currency),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (snap?.changeAmount != null &&
                          snap?.changePercent != null)
                        Text(
                          '${formatSignedMoney(snap!.changeAmount, currency)} (${formatSignedPercent(snap.changePercent)})',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: changeColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StatusBanner(message: _errorMessage!, isError: true),
            ),

          const SizedBox(height: 12),

          if (_loading && snap == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('실시간 호가 스트림에 연결하고 있습니다...'),
                ],
              ),
            )
          else if (snap != null) ...[
            // Orderbook ladder card
            _OrderbookLadderCard(
              snapshot: snap,
              levelsPerSide: _levelsPerSide,
              onLevelsPerSideChanged: (n) => setState(() => _levelsPerSide = n),
              lastRefreshedAt: _lastRefreshedAt,
            ),
            const SizedBox(height: 12),
            // Recent live trades card
            _RecentTradesCard(trades: snap.trades, currency: currency),
          ],
        ],
      ),
    );
  }
}

class _WsStatusPill extends StatelessWidget {
  const _WsStatusPill({required this.connected, required this.reconnecting});

  final bool connected;
  final bool reconnecting;

  @override
  Widget build(BuildContext context) {
    final color = connected
        ? ChoaColors.liveGreen
        : (reconnecting ? ChoaColors.starActive : ChoaColors.priceFlatLight);
    final label = connected
        ? '실시간 WS · 1초'
        : (reconnecting ? '재연결 중...' : '1초 LIVE');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DisplayOrderbookEntry {
  const _DisplayOrderbookEntry({
    required this.price,
    required this.volume,
    required this.isPlaceholder,
    required this.isBest,
  });

  final double? price;
  final double? volume;
  final bool isPlaceholder;
  final bool isBest;
}

class _OrderbookLadderCard extends StatelessWidget {
  const _OrderbookLadderCard({
    required this.snapshot,
    required this.levelsPerSide,
    required this.onLevelsPerSideChanged,
    required this.lastRefreshedAt,
  });

  final OrderbookSnapshotData snapshot;
  final int levelsPerSide;
  final ValueChanged<int> onLevelsPerSideChanged;
  final DateTime? lastRefreshedAt;

  static double _inferTickSize(double referencePrice, String currency) {
    if (currency.toUpperCase() == 'KRW') {
      if (referencePrice < 2000) return 1;
      if (referencePrice < 5000) return 5;
      if (referencePrice < 20000) return 10;
      if (referencePrice < 50000) return 50;
      if (referencePrice < 200000) return 100;
      if (referencePrice < 500000) return 500;
      return 1000;
    }
    return referencePrice >= 1.0 ? 0.01 : 0.0001;
  }

  static double _roundPrice(double price, String currency) {
    if (currency.toUpperCase() == 'KRW') {
      return price.roundToDouble();
    }
    final factor = price >= 1.0 ? 100.0 : 10000.0;
    return (price * factor).roundToDouble() / factor;
  }

  static String _formatClock(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  List<_DisplayOrderbookEntry> _buildDisplayAsks(
    List<OrderbookEntryData> realAsksAsc,
    List<OrderbookEntryData> realBidsDesc,
    String currency,
  ) {
    final selected = realAsksAsc.take(levelsPerSide).toList();
    final refPrice = selected.isNotEmpty
        ? selected.first.price
        : (realBidsDesc.isNotEmpty
              ? realBidsDesc.first.price
              : (snapshot.lastPrice ?? 0.0));
    final tick = refPrice > 0 ? _inferTickSize(refPrice, currency) : 0.0;

    final rowsAsc = <_DisplayOrderbookEntry>[
      for (var i = 0; i < selected.length; i++)
        _DisplayOrderbookEntry(
          price: selected[i].price,
          volume: selected[i].volume,
          isPlaceholder: false,
          isBest: i == 0,
        ),
    ];

    var cursor = selected.isNotEmpty
        ? selected.last.price
        : (refPrice > 0 ? refPrice : 0.0);
    while (rowsAsc.length < levelsPerSide) {
      if (tick > 0 && cursor > 0) {
        cursor = _roundPrice(cursor + tick, currency);
        rowsAsc.add(
          _DisplayOrderbookEntry(
            price: cursor,
            volume: null,
            isPlaceholder: true,
            isBest: false,
          ),
        );
      } else {
        rowsAsc.add(
          const _DisplayOrderbookEntry(
            price: null,
            volume: null,
            isPlaceholder: true,
            isBest: false,
          ),
        );
      }
    }

    // Highest ask at top, best ask (매도 1호가) right above center spread.
    return rowsAsc.reversed.toList();
  }

  List<_DisplayOrderbookEntry> _buildDisplayBids(
    List<OrderbookEntryData> realBidsDesc,
    List<OrderbookEntryData> realAsksAsc,
    String currency,
  ) {
    final selected = realBidsDesc.take(levelsPerSide).toList();
    final refPrice = selected.isNotEmpty
        ? selected.first.price
        : (realAsksAsc.isNotEmpty
              ? realAsksAsc.first.price
              : (snapshot.lastPrice ?? 0.0));
    final tick = refPrice > 0 ? _inferTickSize(refPrice, currency) : 0.0;

    final rowsDesc = <_DisplayOrderbookEntry>[
      for (var i = 0; i < selected.length; i++)
        _DisplayOrderbookEntry(
          price: selected[i].price,
          volume: selected[i].volume,
          isPlaceholder: false,
          isBest: i == 0,
        ),
    ];

    var cursor = selected.isNotEmpty
        ? selected.last.price
        : (refPrice > 0 ? refPrice : 0.0);
    while (rowsDesc.length < levelsPerSide) {
      if (tick > 0 && cursor - tick > 0) {
        cursor = _roundPrice(cursor - tick, currency);
        rowsDesc.add(
          _DisplayOrderbookEntry(
            price: cursor,
            volume: null,
            isPlaceholder: true,
            isBest: false,
          ),
        );
      } else {
        rowsDesc.add(
          const _DisplayOrderbookEntry(
            price: null,
            volume: null,
            isPlaceholder: true,
            isBest: false,
          ),
        );
      }
    }

    // Best bid (매수 1호가) right below center spread, lowest bid at bottom.
    return rowsDesc;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final currency = snapshot.currency;

    final realAsksAsc = [...snapshot.asks]
      ..sort((a, b) => a.price.compareTo(b.price));
    final realBidsDesc = [...snapshot.bids]
      ..sort((a, b) => b.price.compareTo(a.price));

    final displayAsks = _buildDisplayAsks(realAsksAsc, realBidsDesc, currency);
    final displayBids = _buildDisplayBids(realBidsDesc, realAsksAsc, currency);

    final visibleRealAsks = realAsksAsc.take(levelsPerSide).toList();
    final visibleRealBids = realBidsDesc.take(levelsPerSide).toList();

    final maxVol = [
      ...visibleRealAsks.map((e) => e.volume),
      ...visibleRealBids.map((e) => e.volume),
    ].fold<double>(1.0, math.max);

    final totalAskVol = visibleRealAsks.fold<double>(
      0.0,
      (s, e) => s + e.volume,
    );
    final totalBidVol = visibleRealBids.fold<double>(
      0.0,
      (s, e) => s + e.volume,
    );
    final totalVol = totalAskVol + totalBidVol;

    final bestAsk = realAsksAsc.isNotEmpty ? realAsksAsc.first.price : null;
    final bestBid = realBidsDesc.isNotEmpty ? realBidsDesc.first.price : null;
    final spread = (bestAsk != null && bestBid != null)
        ? (bestAsk - bestBid)
        : null;
    final spreadPct = (spread != null && bestBid != null && bestBid > 0)
        ? (spread / bestBid) * 100
        : null;

    final refreshClock = lastRefreshedAt != null
        ? _formatClock(lastRefreshedAt!)
        : (snapshot.refreshedAt != null
              ? formatTimeOnly(snapshot.refreshedAt)
              : formatTimeOnly(snapshot.timestamp));

    final hasNoQuotesAtAll =
        realAsksAsc.isEmpty && realBidsDesc.isEmpty && snapshot.lastPrice == null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    '실시간 호가',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _DepthToggleChip(
                  label: '5호가',
                  selected: levelsPerSide == 5,
                  onTap: () => onLevelsPerSideChanged(5),
                ),
                const SizedBox(width: 4),
                _DepthToggleChip(
                  label: '10호가',
                  selected: levelsPerSide == 10,
                  onTap: () => onLevelsPerSideChanged(10),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.circle,
                      size: 6,
                      color: ChoaColors.liveGreen,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '갱신 $refreshClock (1초)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                Text(
                  '수신 매도 ${realAsksAsc.length} · 매수 ${realBidsDesc.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Column headers
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '매도 잔량',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: ChoaColors.priceDown,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 108,
                    child: Text(
                      '가격 · 등락률',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '매수 잔량',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: ChoaColors.priceUp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (hasNoQuotesAtAll)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  '현재 수신된 호가 데이터가 없습니다.\n(휴장 또는 거래 대기 시간일 수 있습니다)',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              )
            else ...[
              // Asks (매도 호가 - blue volume bar, center price + change%)
              for (final entry in displayAsks)
                _OrderbookRow(
                  isAsk: true,
                  entry: entry,
                  maxVolume: maxVol,
                  currency: currency,
                  previousClose: snapshot.previousClose,
                  lastPrice: snapshot.lastPrice,
                ),
              // Center spread bar
              Container(
                margin: const EdgeInsets.symmetric(vertical: 5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        spread != null
                            ? '스프레드 ${formatMoney(spread, currency)}${spreadPct != null ? ' (${spreadPct.toStringAsFixed(2)}%)' : ''}'
                            : '호가 스프레드',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Bids (매수 호가 - red volume bar, center price + change%)
              for (final entry in displayBids)
                _OrderbookRow(
                  isAsk: false,
                  entry: entry,
                  maxVolume: maxVol,
                  currency: currency,
                  previousClose: snapshot.previousClose,
                  lastPrice: snapshot.lastPrice,
                ),
              // Total volume balance bar
              if (totalVol > 0) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '매도 ${formatVolume(totalAskVol)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: ChoaColors.priceDown,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '매수 ${formatVolume(totalBidVol)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: ChoaColors.priceUp,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 7,
                    child: Row(
                      children: [
                        Expanded(
                          flex: math.max(
                            1,
                            ((totalAskVol / totalVol) * 1000).round(),
                          ),
                          child: Container(
                            color: ChoaColors.priceDown.withValues(alpha: 0.75),
                          ),
                        ),
                        Expanded(
                          flex: math.max(
                            1,
                            ((totalBidVol / totalVol) * 1000).round(),
                          ),
                          child: Container(
                            color: ChoaColors.priceUp.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _DepthToggleChip extends StatelessWidget {
  const _DepthToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? cs.primary.withValues(alpha: 0.14)
              : cs.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? cs.primary.withValues(alpha: 0.55)
                : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? cs.primary : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _OrderbookRow extends StatelessWidget {
  const _OrderbookRow({
    required this.isAsk,
    required this.entry,
    required this.maxVolume,
    required this.currency,
    required this.previousClose,
    required this.lastPrice,
  });

  final bool isAsk;
  final _DisplayOrderbookEntry entry;
  final double maxVolume;
  final String currency;
  final double? previousClose;
  final double? lastPrice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sideColor = isAsk ? ChoaColors.priceDown : ChoaColors.priceUp;
    final isEmpty = entry.isPlaceholder || entry.volume == null;
    final ratio = !isEmpty
        ? (entry.volume! / maxVolume).clamp(0.04, 1.0)
        : 0.0;

    final price = entry.price;
    final prevClose = previousClose;
    final double? rowChangePct =
        (price != null && prevClose != null && prevClose > 0)
            ? ((price - prevClose) / prevClose) * 100.0
            : null;

    // Toss-style center price & change% color: red above prev close, blue below prev close.
    final Color centerBaseColor = rowChangePct != null
        ? ChoaColors.signColor(rowChangePct, theme.brightness)
        : sideColor;
    final Color centerColor = isEmpty
        ? centerBaseColor.withValues(alpha: 0.45)
        : centerBaseColor;

    final double tickTolerance = price != null
        ? _OrderbookLadderCard._inferTickSize(price, currency) * 0.51
        : 0.005;
    final bool isCurrentPriceRow =
        price != null &&
        lastPrice != null &&
        (price - lastPrice!).abs() <= tickTolerance;

    return Container(
      height: 38,
      decoration: entry.isBest
          ? BoxDecoration(
              color: sideColor.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(6),
            )
          : null,
      child: Row(
        children: [
          // Left side: Ask volume bar (right-aligned toward price center)
          Expanded(
            child: isAsk
                ? Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      if (!isEmpty)
                        FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(
                            height: 28,
                            decoration: BoxDecoration(
                              color: sideColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          isEmpty ? '-' : formatVolume(entry.volume),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isEmpty
                                ? FontWeight.w500
                                : FontWeight.w600,
                            color: isEmpty
                                ? cs.onSurfaceVariant.withValues(alpha: 0.45)
                                : sideColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),

          // Center: Toss-style Price + Change %
          Container(
            width: 108,
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: isCurrentPriceRow
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: cs.onSurface.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                  )
                : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  price != null ? formatMoney(price, currency) : '-',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.15,
                    fontWeight: (entry.isBest || isCurrentPriceRow)
                        ? FontWeight.w800
                        : (isEmpty ? FontWeight.w500 : FontWeight.w700),
                    color: centerColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  rowChangePct != null
                      ? formatSignedPercent(rowChangePct)
                      : '-',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: centerColor.withValues(alpha: isEmpty ? 0.55 : 0.85),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),

          // Right side: Bid volume bar (left-aligned from price center)
          Expanded(
            child: !isAsk
                ? Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (!isEmpty)
                        FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(
                            height: 28,
                            decoration: BoxDecoration(
                              color: sideColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          isEmpty ? '-' : formatVolume(entry.volume),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isEmpty
                                ? FontWeight.w500
                                : FontWeight.w600,
                            color: isEmpty
                                ? cs.onSurfaceVariant.withValues(alpha: 0.45)
                                : sideColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _RecentTradesCard extends StatelessWidget {
  const _RecentTradesCard({required this.trades, required this.currency});

  final List<TradeTickData> trades;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '실시간 체결 (${trades.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (trades.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: Text(
                    '최근 체결 내역이 없습니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '시각',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '체결가',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '체결량',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 12),
              for (int i = 0; i < math.min(trades.length, 15); i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          formatTimeOnly(trades[i].timestamp),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          formatMoney(trades[i].price, currency),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          formatVolume(trades[i].volume),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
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
