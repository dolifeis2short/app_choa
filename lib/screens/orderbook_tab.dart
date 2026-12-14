import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

const List<({String symbol, String label})> _quickOrderbookSymbols = [
  (symbol: 'AAPL', label: '애플 (AAPL)'),
  (symbol: 'NVDA', label: '엔비디아 (NVDA)'),
  (symbol: 'TSLA', label: '테슬라 (TSLA)'),
  (symbol: 'MSFT', label: '마이크로소프트 (MSFT)'),
  (symbol: 'TQQQ', label: 'TQQQ'),
];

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
  int _searchSeq = 0;

  List<StockSearchItem> _searchResults = const [];
  bool _searching = false;
  bool _hasSearched = false;

  Set<String> _favoriteSymbols = {};
  bool _favBusy = false;

  StreamSubscription<OrderbookStreamEvent>? _streamSub;
  OrderbookSnapshotData? _snapshot;
  bool _loading = false;
  bool _wsConnected = false;
  bool _reconnecting = false;
  int _reconnectAttempt = 0;
  String? _errorMessage;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadFavorites();
    if (widget.isActive) {
      _connectStream();
    }
  }

  @override
  void didUpdateWidget(covariant OrderbookTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) {
      _snapshot = null;
      _errorMessage = null;
      if (widget.isActive) {
        _connectStream();
      } else {
        _disconnectStream();
      }
    } else if (!oldWidget.isActive && widget.isActive) {
      _loadFavorites();
      _connectStream();
    } else if (oldWidget.isActive && !widget.isActive) {
      _disconnectStream();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (_appResumed && widget.isActive) {
      _connectStream();
    } else if (!_appResumed) {
      _disconnectStream();
    }
  }

  void _disconnectStream() {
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
        switch (event.type) {
          case OrderbookEventType.snapshot:
            setState(() {
              _snapshot = event.snapshot;
              _loading = false;
              _reconnecting = false;
              _reconnectAttempt = 0;
              _errorMessage = null;
            });
          case OrderbookEventType.orderbook:
            final upd = event.orderbookUpdate;
            if (upd == null) return;
            setState(() {
              _wsConnected = true;
              _loading = false;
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
                  );
            });
          case OrderbookEventType.trade:
            final tick = event.tradeTick;
            if (tick == null) return;
            setState(() {
              _wsConnected = true;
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
              _snapshot = base.copyWith(
                lastPrice: tick.price,
                trades: nextTrades,
              );
            });
          case OrderbookEventType.status:
            setState(() {
              _wsConnected = event.connected ?? false;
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
      setState(() {
        _snapshot = fresh;
        _loading = false;
        _errorMessage = null;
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
      final res = await widget.api.getWatchlist();
      if (mounted) {
        setState(() {
          _favoriteSymbols = res.items.map((e) => e.symbol).toSet();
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
          setState(() => _favoriteSymbols = {..._favoriteSymbols}..remove(sym));
        }
      } else {
        await widget.api.addToWatchlist(
          symbol: sym,
          name: _snapshot?.name ?? sym,
          market: _snapshot?.market ?? '',
          currency: _snapshot?.currency ?? 'USD',
        );
        if (mounted) {
          setState(() => _favoriteSymbols = {..._favoriteSymbols, sym});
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

    return RefreshIndicator(
      onRefresh: _manualRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Search & quick chips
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
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final chip in _quickOrderbookSymbols)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  chip.label,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected:
                                    widget.symbol.toUpperCase() == chip.symbol,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => _pickSymbol(chip.symbol),
                              ),
                            ),
                        ],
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
            _OrderbookLadderCard(snapshot: snap),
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
        ? '실시간 WS'
        : (reconnecting ? '재연결 중...' : '연결 준비');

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

class _OrderbookLadderCard extends StatelessWidget {
  const _OrderbookLadderCard({required this.snapshot});

  final OrderbookSnapshotData snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final currency = snapshot.currency;

    // Sort asks descending (highest at top, lowest / best ask right above spread).
    final asks = [...snapshot.asks]
      ..sort((a, b) => b.price.compareTo(a.price));
    // Sort bids descending (highest / best bid right below spread).
    final bids = [...snapshot.bids]
      ..sort((a, b) => b.price.compareTo(a.price));

    final maxVol = [
      ...asks.map((e) => e.volume),
      ...bids.map((e) => e.volume),
    ].fold<double>(1.0, math.max);

    final totalAskVol = asks.fold<double>(0.0, (s, e) => s + e.volume);
    final totalBidVol = bids.fold<double>(0.0, (s, e) => s + e.volume);
    final totalVol = totalAskVol + totalBidVol;

    final bestAsk = asks.isNotEmpty ? asks.last.price : null;
    final bestBid = bids.isNotEmpty ? bids.first.price : null;
    final spread = (bestAsk != null && bestBid != null)
        ? (bestAsk - bestBid)
        : null;
    final spreadPct = (spread != null && bestBid != null && bestBid > 0)
        ? (spread / bestBid) * 100
        : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '실시간 호가',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (snapshot.timestamp != null)
                  Text(
                    '기준 ${formatTimeOnly(snapshot.timestamp)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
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
                    width: 104,
                    child: Text(
                      '호가 ($currency)',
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
            if (asks.isEmpty && bids.isEmpty)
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
              // Asks (매도 호가 - blue)
              for (final entry in asks)
                _OrderbookRow(
                  isAsk: true,
                  entry: entry,
                  maxVolume: maxVol,
                  currency: currency,
                ),
              // Center spread bar
              Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      spread != null
                          ? '스프레드 ${formatMoney(spread, currency)}${spreadPct != null ? ' (${spreadPct.toStringAsFixed(2)}%)' : ''}'
                          : '호가 스프레드',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              // Bids (매수 호가 - red)
              for (final entry in bids)
                _OrderbookRow(
                  isAsk: false,
                  entry: entry,
                  maxVolume: maxVol,
                  currency: currency,
                ),
              // Total volume balance bar
              if (totalVol > 0) ...[
                const SizedBox(height: 12),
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

class _OrderbookRow extends StatelessWidget {
  const _OrderbookRow({
    required this.isAsk,
    required this.entry,
    required this.maxVolume,
    required this.currency,
  });

  final bool isAsk;
  final OrderbookEntryData entry;
  final double maxVolume;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final color = isAsk ? ChoaColors.priceDown : ChoaColors.priceUp;
    final ratio = (entry.volume / maxVolume).clamp(0.03, 1.0);

    return SizedBox(
      height: 34,
      child: Row(
        children: [
          // Left side: Ask volume bar (right-aligned toward price center)
          Expanded(
            child: isAsk
                ? Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      FractionallySizedBox(
                        widthFactor: ratio,
                        child: Container(
                          height: 26,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          formatVolume(entry.volume),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: color,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),

          // Center: Price
          SizedBox(
            width: 104,
            child: Text(
              formatMoney(entry.price, currency),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),

          // Right side: Bid volume bar (left-aligned from price center)
          Expanded(
            child: !isAsk
                ? Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      FractionallySizedBox(
                        widthFactor: ratio,
                        child: Container(
                          height: 26,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          formatVolume(entry.volume),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: color,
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
