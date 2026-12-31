import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/candlestick_chart.dart';
import '../widgets/common_widgets.dart';

class _ChartRangeOption {
  const _ChartRangeOption(this.value, this.label);
  final String value;
  final String label;
}

const List<_ChartRangeOption> _dailyRangeOptions = [
  _ChartRangeOption('30d', '30일'),
  _ChartRangeOption('90d', '90일'),
  _ChartRangeOption('1y', '1년'),
  _ChartRangeOption('3y', '3년'),
];

const List<_ChartRangeOption> _minuteRangeOptions = [
  _ChartRangeOption('today', '오늘'),
  _ChartRangeOption('60', '60'),
  _ChartRangeOption('120', '120'),
  _ChartRangeOption('200', '200'),
];
const List<int> _alertIntervalOptions = [1, 5, 15, 60];

String _formatReferenceTimeKst(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  final kst = parsed.toUtc().add(const Duration(hours: 9));
  final hh = kst.hour.toString().padLeft(2, '0');
  final mm = kst.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Native Stock Chart tab ("차트") with search, favorite symbol chips, 1D/1M
/// candlestick + volume chart, OHLCV crosshair inspection, and AAPL alerts.
class ChartTab extends StatefulWidget {
  const ChartTab({
    super.key,
    required this.api,
    required this.symbol,
    required this.isActive,
    required this.onSymbolChanged,
  });

  final ChoaApiClient api;
  final String symbol;
  final bool isActive;
  final ValueChanged<String> onSymbolChanged;

  @override
  State<ChartTab> createState() => _ChartTabState();
}

class _ChartTabState extends State<ChartTab> {
  final _searchController = TextEditingController();
  Timer? _debounceTimer;
  int _searchSeq = 0;
  int _chartSeq = 0;

  static const int _chartCacheMax = 25;
  static const Duration _chartCacheTtl = Duration(seconds: 15);
  final Map<String, ({StockChartData data, DateTime savedAt})> _chartCache = {};

  List<StockSearchItem> _searchResults = const [];
  bool _searching = false;
  bool _hasSearched = false;

  List<WatchlistQuoteItem> _favoriteItems = const [];
  Set<String> _favoriteSymbols = {};
  bool _favoritesLoaded = false;
  bool _favBusy = false;

  static const String _maPrefsKey = 'choa_stock_ma_configs_v1';

  String _interval = '1d';
  String _range = '90d';
  String _lastDailyRange = '90d';
  String _lastMinuteRange = 'today';
  bool _loading = false;
  bool _hasLoadedOnce = false;
  StockChartData? _chartData;
  String? _errorMessage;
  CandlePointData? _selectedCandle;
  List<MovingAverageConfig> _movingAverages = List<MovingAverageConfig>.of(
    kDefaultMovingAverages,
  );

  AppleAlertStatus? _appleAlert;
  bool _alertBusy = false;
  String? _alertFeedback;
  bool _alertFeedbackIsError = false;

  bool get _isApple => widget.symbol.toUpperCase() == 'AAPL';

  ({StockChartData data, DateTime savedAt})? _readChartCache(String key) {
    final entry = _chartCache.remove(key);
    if (entry != null) {
      _chartCache[key] = entry;
    }
    return entry;
  }

  void _writeChartCache(String key, StockChartData data) {
    _chartCache.remove(key);
    if (_chartCache.length >= _chartCacheMax) {
      _chartCache.remove(_chartCache.keys.first);
    }
    _chartCache[key] = (data: data, savedAt: DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    _loadMaConfigs();
    if (widget.isActive) {
      _hasLoadedOnce = true;
      _loadChart();
      _loadFavorites();
      if (_isApple) _loadAppleAlert();
    }
  }

  Future<void> _loadMaConfigs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_maPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final parsed = <MovingAverageConfig>[];
      final seen = <int>{};
      for (int i = 0; i < decoded.length && parsed.length < 6; i++) {
        final cfg = MovingAverageConfig.fromJson(decoded[i], i);
        if (cfg != null && seen.add(cfg.period)) {
          parsed.add(cfg);
        }
      }
      if (parsed.isNotEmpty && mounted) {
        setState(() => _movingAverages = parsed);
      }
    } catch (_) {
      // ignore corrupted preferences
    }
  }

  Future<void> _saveMaConfigs(List<MovingAverageConfig> next) async {
    setState(() => _movingAverages = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _maPrefsKey,
        jsonEncode(next.map((c) => c.toJson()).toList()),
      );
    } catch (_) {
      // ignore storage errors
    }
  }

  void _toggleMaEnabled(int index) {
    if (index < 0 || index >= _movingAverages.length) return;
    final next = List<MovingAverageConfig>.of(_movingAverages);
    next[index] = next[index].copyWith(enabled: !next[index].enabled);
    _saveMaConfigs(next);
  }

  double? _activeMaValue(
    List<CandlePointData> candles,
    CandlePointData? active,
    int period, {
    List<CandlePointData> warmupCandles = const [],
  }) {
    if (candles.isEmpty ||
        active == null ||
        period < 2 ||
        warmupCandles.length + candles.length < period) {
      return null;
    }
    final series = computeSmaSeries(
      candles,
      period,
      warmupCandles: warmupCandles,
    );
    final idx = candles.lastIndexWhere(
      (c) => c.epochSeconds == active.epochSeconds && c.timestamp == active.timestamp,
    );
    final targetIdx = idx >= 0 ? idx : candles.length - 1;
    return series[targetIdx];
  }

  Future<void> _openMaSettingsSheet() async {
    final result = await showModalBottomSheet<List<MovingAverageConfig>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MaSettingsSheet(initialConfigs: _movingAverages),
    );
    if (result != null && result.isNotEmpty && mounted) {
      await _saveMaConfigs(result);
    }
  }

  @override
  void didUpdateWidget(covariant ChartTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final becameActive = !oldWidget.isActive && widget.isActive;
    if (oldWidget.symbol != widget.symbol) {
      _selectedCandle = null;
      if (widget.isActive) {
        _hasLoadedOnce = true;
        _loadChart();
        if (becameActive || !_favoritesLoaded) _loadFavorites();
        if (_isApple) _loadAppleAlert();
      }
    } else if (becameActive) {
      if (!_hasLoadedOnce) {
        _hasLoadedOnce = true;
        _loadChart();
        _loadFavorites();
        if (_isApple) _loadAppleAlert();
      } else {
        final sym = widget.symbol.toUpperCase();
        if (_chartData == null || _chartData!.symbol.toUpperCase() != sym) {
          _loadChart();
          if (_isApple) _loadAppleAlert();
        }
        _loadFavorites();
      }
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    try {
      final res = await widget.api.getWatchlist(includeQuotes: false);
      if (mounted) {
        setState(() {
          _favoriteItems = res.items;
          _favoriteSymbols = res.items.map((e) => e.symbol.toUpperCase()).toSet();
          _favoritesLoaded = true;
        });
      }
    } catch (_) {
      // ignore
    }
  }

  Future<void> _loadAppleAlert() async {
    try {
      final status = await widget.api.getAppleAlertStatus();
      if (mounted) setState(() => _appleAlert = status);
    } catch (_) {
      // ignore
    }
  }

  void _onIntervalChanged(String nextInterval) {
    if (nextInterval == _interval) return;
    setState(() {
      _interval = nextInterval;
      _range = nextInterval == '1d' ? _lastDailyRange : _lastMinuteRange;
    });
    _loadChart();
  }

  void _onRangeChanged(String nextRange) {
    setState(() {
      _range = nextRange;
      if (_interval == '1d') {
        _lastDailyRange = nextRange;
      } else {
        _lastMinuteRange = nextRange;
      }
    });
    _loadChart();
  }

  Future<void> _loadChart({bool force = false}) async {
    final sym = widget.symbol.toUpperCase();
    final cacheKey = '$sym:$_interval:$_range';
    final cached = _readChartCache(cacheKey);
    final hasCached = cached != null && !force;
    if (hasCached) {
      final isFresh = DateTime.now().difference(cached.savedAt) < _chartCacheTtl;
      setState(() {
        _chartData = cached.data;
        _loading = false;
        _errorMessage = null;
        _selectedCandle =
            cached.data.candles.isNotEmpty ? cached.data.candles.last : null;
      });
      if (isFresh) {
        ++_chartSeq;
        return;
      }
    }

    final seq = ++_chartSeq;
    setState(() {
      _loading = !hasCached;
      _errorMessage = null;
    });

    try {
      final isDaily = _interval == '1d';
      final useRange = isDaily || _range == 'today';
      final countNum = int.tryParse(_range) ?? 120;
      final data = await widget.api.getStockChart(
        symbol: widget.symbol,
        interval: _interval,
        count: countNum,
        range: useRange ? _range : null,
      );
      if (!mounted || seq != _chartSeq) return;
      _writeChartCache(cacheKey, data);
      setState(() {
        _chartData = data;
        _selectedCandle = data.candles.isNotEmpty ? data.candles.last : null;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || seq != _chartSeq || ex.isUnauthorized) return;
      setState(() {
        _errorMessage = ex.message;
        if (!hasCached) _chartData = null;
      });
    } finally {
      if (mounted && seq == _chartSeq) setState(() => _loading = false);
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

  Future<void> _toggleCurrentFavorite() async {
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
        final name = _chartData?.name ?? sym;
        final market = _chartData?.market ?? '';
        final currency = _chartData?.currency ?? 'USD';
        await widget.api.addToWatchlist(
          symbol: sym,
          name: name,
          market: market,
          currency: currency,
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
                ),
              ];
            }
          });
        }
      }
    } on ChoaApiException catch (ex) {
      if (mounted && !ex.isUnauthorized) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ex.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _favBusy = false);
    }
  }

  Future<void> _updateAppleAlert({
    bool? enabled,
    int? intervalMinutes,
    bool? marketHoursOnly,
  }) async {
    if (_alertBusy) return;
    setState(() {
      _alertBusy = true;
      _alertFeedback = null;
    });
    try {
      final updated = await widget.api.updateAppleAlert(
        enabled: enabled,
        intervalMinutes: intervalMinutes,
        marketHoursOnly: marketHoursOnly,
      );
      if (!mounted) return;
      setState(() {
        _appleAlert = updated;
        if (enabled != null) {
          _alertFeedbackIsError = false;
          _alertFeedback = enabled
              ? '텔레그램 알림을 켰습니다. (${updated.intervalMinutes}분마다 발송)'
              : '텔레그램 알림을 껐습니다.';
        }
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() {
        _alertFeedbackIsError = true;
        _alertFeedback = ex.message;
      });
    } finally {
      if (mounted) setState(() => _alertBusy = false);
    }
  }

  Future<void> _sendAppleTestAlert() async {
    if (_alertBusy) return;
    setState(() {
      _alertBusy = true;
      _alertFeedback = null;
    });
    try {
      final updated = await widget.api.sendAppleTestAlert();
      if (!mounted) return;
      setState(() {
        _appleAlert = updated;
        _alertFeedbackIsError = false;
        _alertFeedback = '텔레그램으로 애플(AAPL) 현재가 테스트 메시지를 전송했습니다!';
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() {
        _alertFeedbackIsError = true;
        _alertFeedback = ex.message;
      });
    } finally {
      if (mounted) setState(() => _alertBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _chartData;
    final currency = data?.currency ?? 'USD';
    final changeColor = ChoaColors.signColor(
      data?.changeAmount,
      theme.brightness,
    );
    final activeCandle =
        _selectedCandle ??
        (data != null && data.candles.isNotEmpty ? data.candles.last : null);
    final isFav = _favoriteSymbols.contains(widget.symbol.toUpperCase());

    return RefreshIndicator(
      onRefresh: () => _loadChart(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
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
                      hintText: '차트 볼 미국 종목 검색 (AAPL, NVDA, TQQQ)',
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
                          '즐겨찾기 (${_favoriteItems.length})',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_favoriteItems.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final item in _favoriteItems)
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
                        '등록된 즐겨찾기가 없습니다. 종목을 검색하거나 ★ 버튼으로 추가해 보세요.',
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

          // Stock quote & chart card
          Card(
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
                              data?.market.isNotEmpty == true
                                  ? '토스증권 · ${data!.market}'
                                  : '토스증권 Open API',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    data?.name ?? widget.symbol,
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
                          ],
                        ),
                      ),
                      StarFavoriteButton(
                        isFavorite: isFav,
                        busy: _favBusy,
                        onPressed: _toggleCurrentFavorite,
                      ),
                      IconButton(
                        tooltip: '새로고침',
                        visualDensity: VisualDensity.compact,
                        onPressed:
                            _loading ? null : () => _loadChart(force: true),
                        icon: const Icon(Icons.refresh_rounded, size: 20),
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
                        formatMoney(data?.lastPrice, currency),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (data?.changeAmount != null &&
                          data?.changePercent != null)
                        Text(
                          '${formatSignedMoney(data!.changeAmount, currency)} (${formatSignedPercent(data.changePercent)})',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: changeColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                  if (data?.previousClose != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      () {
                        final refClock = _formatReferenceTimeKst(
                          data?.referenceTime,
                        );
                        final clockLabel =
                            refClock.isNotEmpty ? ' $refClock' : '';
                        return '오늘$clockLabel 기준 · ${formatMoney(data!.previousClose, currency)}';
                      }(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),

                  // Interval & Range controls (일봉/분봉 + 오늘/60/120/200)
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 10),
                            ),
                            textStyle: WidgetStatePropertyAll(
                              TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          segments: const [
                            ButtonSegment(value: '1d', label: Text('일봉')),
                            ButtonSegment(value: '1m', label: Text('분봉')),
                          ],
                          selected: {_interval},
                          onSelectionChanged: (set) =>
                              _onIntervalChanged(set.first),
                        ),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 8),
                            ),
                            textStyle: WidgetStatePropertyAll(
                              TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          segments: [
                            for (final opt in _interval == '1d'
                                ? _dailyRangeOptions
                                : _minuteRangeOptions)
                              ButtonSegment(
                                value: opt.value,
                                label: Text(opt.label),
                              ),
                          ],
                          selected: {_range},
                          onSelectionChanged: (set) =>
                              _onRangeChanged(set.first),
                        ),
                      ],
                    ),
                  ),

                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: StatusBanner(
                        message: _errorMessage!,
                        isError: true,
                      ),
                    ),

                  if (activeCandle != null && _errorMessage == null) ...[
                    const SizedBox(height: 12),
                    _OhlcBar(
                      candle: activeCandle,
                      interval: _interval,
                      currency: currency,
                    ),
                  ],

                  if (_errorMessage == null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (int idx = 0; idx < _movingAverages.length; idx++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Builder(
                                      builder: (_) {
                                        final cfg = _movingAverages[idx];
                                        final maVal = (cfg.enabled && data != null)
                                            ? _activeMaValue(
                                                data.candles,
                                                activeCandle,
                                                cfg.period,
                                                warmupCandles: data.warmupCandles,
                                              )
                                            : null;
                                        return InkWell(
                                          key: ValueKey<String>(
                                            'chart_ma_chip_${cfg.period}',
                                          ),
                                          borderRadius: BorderRadius.circular(999),
                                          onTap: () => _toggleMaEnabled(idx),
                                          child: Opacity(
                                            opacity: cfg.enabled ? 1.0 : 0.42,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: cs.surfaceContainerHighest
                                                    .withValues(alpha: 0.45),
                                                borderRadius: BorderRadius.circular(999),
                                                border: Border.all(
                                                  color: cfg.enabled
                                                      ? cfg.color.withValues(alpha: 0.55)
                                                      : cs.outlineVariant,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      color: cfg.color,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    'MA${cfg.period}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                  if (maVal != null) ...[
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      formatMoney(maVal, currency),
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: cs.onSurfaceVariant,
                                                        fontFeatures: const [
                                                          FontFeature.tabularFigures(),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('chart_ma_settings_btn'),
                          onPressed: _openMaSettingsSheet,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 28),
                          ),
                          icon: const Icon(Icons.tune_rounded, size: 14),
                          label: const Text(
                            '이평선',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 10),
                  if (_loading && data == null)
                    const SizedBox(
                      height: 280,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (data != null &&
                      data.candles.isNotEmpty &&
                      _errorMessage == null)
                    CandlestickChart(
                      candles: data.candles,
                      warmupCandles: data.warmupCandles,
                      interval: _interval,
                      currency: currency,
                      movingAverages: _movingAverages,
                      onCandleSelected: (candle) {
                        if (candle != null && mounted) {
                          setState(() => _selectedCandle = candle);
                        }
                      },
                    )
                  else
                    SizedBox(
                      height: 200,
                      child: Center(
                        child: Text(
                          '표시할 캔들 데이터가 없습니다.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),

                  if (data?.fetchedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        '토스증권 Open API · 조회 ${formatDateTimeShort(data!.fetchedAt)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Apple Telegram Alert Panel (shown when symbol == AAPL)
          if (_isApple) ...[
            const SizedBox(height: 12),
            _AppleAlertCard(
              status: _appleAlert,
              busy: _alertBusy,
              currency: currency,
              feedback: _alertFeedback,
              feedbackIsError: _alertFeedbackIsError,
              onToggleEnabled: (enabled) =>
                  _updateAppleAlert(enabled: enabled),
              onChangeInterval: (mins) =>
                  _updateAppleAlert(intervalMinutes: mins),
              onToggleMarketHours: (v) =>
                  _updateAppleAlert(marketHoursOnly: v),
              onSendTest: _sendAppleTestAlert,
            ),
          ],
        ],
      ),
    );
  }
}

class _OhlcBar extends StatelessWidget {
  const _OhlcBar({
    required this.candle,
    required this.interval,
    required this.currency,
  });

  final CandlePointData candle;
  final String interval;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        children: [
          _OhlcItem(
            label: '기준',
            value: formatCandleLabel(candle.timestamp, interval),
          ),
          _OhlcItem(label: '시', value: formatMoney(candle.open, currency)),
          _OhlcItem(label: '고', value: formatMoney(candle.high, currency)),
          _OhlcItem(label: '저', value: formatMoney(candle.low, currency)),
          _OhlcItem(label: '종', value: formatMoney(candle.close, currency)),
          _OhlcItem(label: '거래량', value: formatVolume(candle.volume)),
        ],
      ),
    );
  }
}

class _OhlcItem extends StatelessWidget {
  const _OhlcItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _AppleAlertCard extends StatelessWidget {
  const _AppleAlertCard({
    required this.status,
    required this.busy,
    required this.currency,
    required this.feedback,
    required this.feedbackIsError,
    required this.onToggleEnabled,
    required this.onChangeInterval,
    required this.onToggleMarketHours,
    required this.onSendTest,
  });

  final AppleAlertStatus? status;
  final bool busy;
  final String currency;
  final String? feedback;
  final bool feedbackIsError;
  final ValueChanged<bool> onToggleEnabled;
  final ValueChanged<int> onChangeInterval;
  final ValueChanged<bool> onToggleMarketHours;
  final VoidCallback onSendTest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final botUsername = status?.botUsername ?? 'stockroom_gw_2026_bot';
    final enabled = status?.enabled ?? false;
    final botConfigured = status?.botConfigured ?? false;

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
                        '텔레그램 시세 알림 (AAPL)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: () => launchUrl(
                          Uri.parse('https://t.me/$botUsername'),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Text(
                          '@$botUsername · ${status?.chatIdConnected == true ? '채팅방 연결됨' : "봇에게 '안녕' 1회 전송 필요"}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (busy || !botConfigured) ? null : onToggleEnabled,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '전송 주기',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final mins in _alertIntervalOptions)
                  ButtonSegment(value: mins, label: Text('$mins분')),
              ],
              selected: {status?.intervalMinutes ?? 1},
              onSelectionChanged: busy
                  ? null
                  : (set) => onChangeInterval(set.first),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('미국 장 운영 시간에만 발송'),
              value: status?.marketHoursOnly ?? false,
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) onToggleMarketHours(v);
                    },
            ),
            OutlinedButton.icon(
              onPressed: (busy || !botConfigured) ? null : onSendTest,
              icon: const Icon(Icons.send_rounded, size: 16),
              label: Text(busy ? '처리 중...' : '테스트 전송'),
            ),
            if (feedback != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: StatusBanner(
                  message: feedback!,
                  isError: feedbackIsError,
                ),
              ),
            if (status?.lastSentAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '최근 발송: ${formatDateTimeShort(status!.lastSentAt)} (${formatMoney(status!.lastSentPrice, currency)})',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            if (status?.lastError != null &&
                status!.lastError!.isNotEmpty &&
                feedback == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '최근 오류: ${status!.lastError}',
                  style: theme.textTheme.labelSmall?.copyWith(color: cs.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MaDraftEntry {
  _MaDraftEntry({
    required this.controller,
    required this.color,
    required this.enabled,
  });

  final TextEditingController controller;
  Color color;
  bool enabled;
}

class _MaSettingsSheet extends StatefulWidget {
  const _MaSettingsSheet({required this.initialConfigs});

  final List<MovingAverageConfig> initialConfigs;

  @override
  State<_MaSettingsSheet> createState() => _MaSettingsSheetState();
}

class _MaSettingsSheetState extends State<_MaSettingsSheet> {
  final List<_MaDraftEntry> _drafts = [];
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _loadEntries(widget.initialConfigs);
  }

  void _loadEntries(List<MovingAverageConfig> configs) {
    for (final d in _drafts) {
      d.controller.dispose();
    }
    _drafts.clear();
    for (final c in configs) {
      _drafts.add(
        _MaDraftEntry(
          controller: TextEditingController(text: '${c.period}'),
          color: c.color,
          enabled: c.enabled,
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.controller.dispose();
    }
    super.dispose();
  }

  void _addLine() {
    if (_drafts.length >= 6) return;
    final used = _drafts
        .map((d) => int.tryParse(d.controller.text.trim()))
        .whereType<int>()
        .toSet();
    const candidates = [5, 10, 20, 50, 60, 120, 200];
    final nextPeriod = candidates.firstWhere(
      (p) => !used.contains(p),
      orElse: () => 200,
    );
    final nextColor = kMaColorPalette[_drafts.length % kMaColorPalette.length];
    setState(() {
      _drafts.add(
        _MaDraftEntry(
          controller: TextEditingController(text: '$nextPeriod'),
          color: nextColor,
          enabled: true,
        ),
      );
      _validationError = null;
    });
  }

  void _removeLine(int idx) {
    if (_drafts.length <= 1 || idx < 0 || idx >= _drafts.length) return;
    setState(() {
      final removed = _drafts.removeAt(idx);
      removed.controller.dispose();
      _validationError = null;
    });
  }

  void _resetDefaults() {
    setState(() {
      _loadEntries(kDefaultMovingAverages);
      _validationError = null;
    });
  }

  void _apply() {
    final result = <MovingAverageConfig>[];
    final seen = <int>{};
    for (final d in _drafts) {
      final period = int.tryParse(d.controller.text.trim());
      if (period == null || period < 2 || period > 500) {
        setState(() {
          _validationError = '이동평균 기간은 2~500 사이의 숫자로 입력해 주세요.';
        });
        return;
      }
      if (!seen.add(period)) {
        setState(() {
          _validationError = 'MA$period 기간이 중복되었습니다.';
        });
        return;
      }
      result.add(
        MovingAverageConfig(
          period: period,
          color: d.color,
          enabled: d.enabled,
        ),
      );
    }
    if (result.isEmpty) {
      setState(() {
        _validationError = '최소 1개 이상의 이동평균선이 필요합니다.';
      });
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 4, 18, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '이동평균선(MA) 설정',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _resetDefaults,
                  child: const Text('기본값'),
                ),
              ],
            ),
            Text(
              '기간(2~500)과 색상을 자유롭게 변경할 수 있습니다. 조회된 봉 수보다 큰 기간은 자동으로 숨겨집니다.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < _drafts.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Switch.adaptive(
                            value: _drafts[i].enabled,
                            onChanged: (v) =>
                                setState(() => _drafts[i].enabled = v),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            'MA',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 78,
                            child: TextField(
                              key: ValueKey<String>('ma_period_field_$i'),
                              controller: _drafts[i].controller,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (_drafts.length > 1)
                            IconButton(
                              tooltip: '삭제',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _removeLine(i),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 20,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final c in kMaColorPalette)
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _drafts[i].color = c),
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color:
                                        _drafts[i].color.toARGB32() ==
                                                c.toARGB32()
                                            ? cs.onSurface
                                            : Colors.transparent,
                                    width: 2.2,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_validationError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: StatusBanner(
                  message: _validationError!,
                  isError: true,
                ),
              ),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _drafts.length < 6 ? _addLine : null,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('이평선 추가'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('취소'),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  key: const ValueKey<String>('ma_settings_apply_btn'),
                  onPressed: _apply,
                  child: const Text('적용'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
