import 'dart:async';

import 'package:material_ui/material_ui.dart';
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

  List<StockSearchItem> _searchResults = const [];
  bool _searching = false;
  bool _hasSearched = false;

  List<WatchlistQuoteItem> _favoriteItems = const [];
  Set<String> _favoriteSymbols = {};
  bool _favoritesLoaded = false;
  bool _favBusy = false;

  String _interval = '1m';
  String _range = 'today';
  String _lastDailyRange = '90d';
  String _lastMinuteRange = 'today';
  bool _loading = true;
  StockChartData? _chartData;
  String? _errorMessage;
  CandlePointData? _selectedCandle;

  AppleAlertStatus? _appleAlert;
  bool _alertBusy = false;
  String? _alertFeedback;
  bool _alertFeedbackIsError = false;

  bool get _isApple => widget.symbol.toUpperCase() == 'AAPL';

  @override
  void initState() {
    super.initState();
    _loadChart();
    _loadFavorites();
    if (_isApple) _loadAppleAlert();
  }

  @override
  void didUpdateWidget(covariant ChartTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) {
      _selectedCandle = null;
      _loadChart();
      if (_isApple) _loadAppleAlert();
    } else if (!oldWidget.isActive && widget.isActive) {
      _loadFavorites();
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
      final res = await widget.api.getWatchlist();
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

  Future<void> _loadChart() async {
    setState(() {
      _loading = true;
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
      if (!mounted) return;
      setState(() {
        _chartData = data;
        _selectedCandle = data.candles.isNotEmpty ? data.candles.last : null;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() {
        _errorMessage = ex.message;
        _chartData = null;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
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
      onRefresh: _loadChart,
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
                        onPressed: _loading ? null : _loadChart,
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
                          onSelectionChanged: _loading
                              ? null
                              : (set) => _onIntervalChanged(set.first),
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
                          onSelectionChanged: _loading
                              ? null
                              : (set) => _onRangeChanged(set.first),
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

                  const SizedBox(height: 12),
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
                      interval: _interval,
                      currency: currency,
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
          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.5,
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
