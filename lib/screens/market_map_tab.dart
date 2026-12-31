import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class TreemapRect<T> {
  const TreemapRect({
    required this.item,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final T item;
  final double x;
  final double y;
  final double width;
  final double height;
}

class _WeightedEntry<T> {
  _WeightedEntry(this.item, this.value, this.area);
  final T item;
  final double value;
  final double area;
}

double _worstAspectRatio(List<double> rowAreas, double shortSide) {
  if (rowAreas.isEmpty || shortSide <= 0) return double.infinity;
  double sum = 0;
  double maxA = -double.infinity;
  double minA = double.infinity;
  for (final a in rowAreas) {
    sum += a;
    if (a > maxA) maxA = a;
    if (a < minA) minA = a;
  }
  if (sum <= 0 || minA <= 0) return double.infinity;
  final s2 = shortSide * shortSide;
  final sum2 = sum * sum;
  return math.max((s2 * maxA) / sum2, sum2 / (s2 * minA));
}

/// Squarified Treemap tiling (Bruls, Huizing, van Wijk) for Finviz-style heatmap.
List<TreemapRect<T>> computeSquarifiedTreemap<T>(
  List<({T item, double value})> items,
  double x,
  double y,
  double width,
  double height,
) {
  if (items.isEmpty || width <= 0 || height <= 0) return const [];
  final valid = items
      .where((e) => e.value.isFinite && e.value > 0)
      .toList(growable: true)
    ..sort((a, b) => b.value.compareTo(a.value));
  if (valid.isEmpty) return const [];

  final totalValue = valid.fold<double>(0, (acc, e) => acc + e.value);
  final totalArea = width * height;
  final scaled = valid
      .map((e) => _WeightedEntry<T>(e.item, e.value, (e.value / totalValue) * totalArea))
      .toList(growable: false);

  final out = <TreemapRect<T>>[];
  var rx = x;
  var ry = y;
  var rw = width;
  var rh = height;
  var idx = 0;

  while (idx < scaled.length) {
    final horizontalStrip = rw >= rh;
    final shortSide = math.max(0.0001, horizontalStrip ? rh : rw);

    final row = <_WeightedEntry<T>>[scaled[idx]];
    final rowAreas = <double>[scaled[idx].area];
    var currentWorst = _worstAspectRatio(rowAreas, shortSide);
    idx++;

    while (idx < scaled.length) {
      final next = scaled[idx];
      final nextAreas = [...rowAreas, next.area];
      final nextWorst = _worstAspectRatio(nextAreas, shortSide);
      if (nextWorst <= currentWorst) {
        row.add(next);
        rowAreas.add(next.area);
        currentWorst = nextWorst;
        idx++;
      } else {
        break;
      }
    }

    final rowAreaSum = rowAreas.fold<double>(0, (a, b) => a + b);
    if (horizontalStrip) {
      final stripW = rw > 0 ? math.min(rw, rowAreaSum / rh) : 0.0;
      var cursorY = ry;
      for (int i = 0; i < row.length; i++) {
        final isLast = i == row.length - 1;
        final tileH = isLast
            ? math.max(0.0, ry + rh - cursorY)
            : (stripW > 0 ? row[i].area / stripW : 0.0);
        out.add(TreemapRect<T>(
          item: row[i].item,
          x: rx,
          y: cursorY,
          width: stripW,
          height: tileH,
        ));
        cursorY += tileH;
      }
      rx += stripW;
      rw = math.max(0, rw - stripW);
    } else {
      final stripH = rh > 0 ? math.min(rh, rowAreaSum / rw) : 0.0;
      var cursorX = rx;
      for (int i = 0; i < row.length; i++) {
        final isLast = i == row.length - 1;
        final tileW = isLast
            ? math.max(0.0, rx + rw - cursorX)
            : (stripH > 0 ? row[i].area / stripH : 0.0);
        out.add(TreemapRect<T>(
          item: row[i].item,
          x: cursorX,
          y: ry,
          width: tileW,
          height: stripH,
        ));
        cursorX += tileW;
      }
      ry += stripH;
      rh = math.max(0, rh - stripH);
    }
  }
  return out;
}

Color heatmapColorForChange(double? pct, {bool koreanStyle = false}) {
  if (pct == null || !pct.isFinite) return const Color(0xFF27303F);
  const zero = Color(0xFF334155);
  final pos1 = koreanStyle ? const Color(0xFF991B1B) : const Color(0xFF166534);
  final pos2 = koreanStyle ? const Color(0xFFDC2626) : const Color(0xFF15803D);
  final pos3 = koreanStyle ? const Color(0xFFEF4444) : const Color(0xFF16A34A);
  final neg1 = koreanStyle ? const Color(0xFF1E3A8A) : const Color(0xFF7F1D1D);
  final neg2 = koreanStyle ? const Color(0xFF2563EB) : const Color(0xFFB91C1C);
  final neg3 = koreanStyle ? const Color(0xFF1D4ED8) : const Color(0xFFDC2626);

  if (pct.abs() < 0.05) return zero;
  if (pct > 0) {
    if (pct <= 1) return Color.lerp(zero, pos1, pct) ?? pos1;
    if (pct <= 2) return Color.lerp(pos1, pos2, pct - 1) ?? pos2;
    return Color.lerp(pos2, pos3, (pct - 2).clamp(0.0, 1.0)) ?? pos3;
  }
  final abs = pct.abs();
  if (abs <= 1) return Color.lerp(zero, neg1, abs) ?? neg1;
  if (abs <= 2) return Color.lerp(neg1, neg2, abs - 1) ?? neg2;
  return Color.lerp(neg2, neg3, (abs - 2).clamp(0.0, 1.0)) ?? neg3;
}

/// Native Finviz-style Sector & ETF Market Heatmap tab ("마켓 맵").
class MarketMapTab extends StatefulWidget {
  const MarketMapTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectSymbol,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<String> onSelectSymbol;

  @override
  State<MarketMapTab> createState() => _MarketMapTabState();
}

class _MarketMapTabState extends State<MarketMapTab>
    with WidgetsBindingObserver {
  static const String _colorPrefKey = 'choa_stock_map_korean_colors_v1';
  static const double _sectorHeaderH = 22.0;
  static const Duration _autoRefreshInterval = Duration(seconds: 30);

  String _group = 'sp500'; // sp500 | etf
  bool _koreanColors = false;
  String _selectedSector = 'all';
  String _selectedIndustry = 'all';
  String _activeLeaderTab = 'top10';
  String _leaderSort = 'cap'; // cap | gainers | losers
  final Map<String, MarketMapData> _groupCache = {};
  MarketMapData? _data;
  bool _loading = false;
  int _requestSeq = 0;
  bool _loadedOnce = false;
  bool _appResumed = true;
  DateTime? _lastFetchedAt;
  Timer? _autoRefreshTimer;
  String? _error;

  void _selectSector(String nextKey) {
    setState(() {
      _selectedSector = nextKey;
      _selectedIndustry = 'all';
      _activeLeaderTab = nextKey == 'all' ? 'top10' : 'sector:$nextKey';
    });
  }

  void _selectIndustry(String nextInd) {
    setState(() {
      _selectedIndustry = nextInd;
      if (_selectedSector == 'technology') {
        if (nextInd == 'all') {
          _activeLeaderTab = 'sector:technology';
        } else if (nextInd == '반도체') {
          _activeLeaderTab = 'sub:technology:semi';
        } else if (nextInd.startsWith('소프트웨어')) {
          _activeLeaderTab = 'sub:technology:sw';
        } else if (nextInd == '하드웨어 · 네트워크') {
          _activeLeaderTab = 'sub:technology:hw';
        }
      }
    });
  }

  ({
    int count,
    double totalWeight,
    int advancers,
    int decliners,
    int unchanged,
    double? weightedPct,
    double? avgPct,
  }) _computeGroupMetrics(List<MarketMapStock> items) {
    double weightedSum = 0;
    double weightWithPct = 0;
    double totalWeight = 0;
    double pctSum = 0;
    int quoted = 0;
    int advancers = 0;
    int decliners = 0;
    int unchanged = 0;

    for (final s in items) {
      final w = math.max(1.0, s.weight);
      totalWeight += w;
      final pct = s.changePercent;
      if (pct == null || !pct.isFinite) continue;
      quoted++;
      pctSum += pct;
      weightedSum += pct * w;
      weightWithPct += w;
      if (pct > 0.005) {
        advancers++;
      } else if (pct < -0.005) {
        decliners++;
      } else {
        unchanged++;
      }
    }

    return (
      count: items.length,
      totalWeight: totalWeight,
      advancers: advancers,
      decliners: decliners,
      unchanged: unchanged,
      weightedPct: weightWithPct > 0 ? weightedSum / weightWithPct : null,
      avgPct: quoted > 0 ? pctSum / quoted : null,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadColorPref();
    if (widget.isActive) {
      _load();
    }
    _syncAutoRefreshTimer();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncAutoRefreshTimer();
    if (resumed && widget.isActive && _isStale()) {
      _load(silent: true);
    }
  }

  @override
  void didUpdateWidget(covariant MarketMapTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      if (!_loadedOnce) {
        _load();
      } else if (_isStale()) {
        _load(silent: true);
      }
    }
    if (oldWidget.isActive != widget.isActive) {
      _syncAutoRefreshTimer();
    }
  }

  bool _isStale() {
    final last = _lastFetchedAt;
    if (last == null) return true;
    return DateTime.now().difference(last) >= _autoRefreshInterval;
  }

  void _syncAutoRefreshTimer() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    if (!widget.isActive || !_appResumed) return;
    _autoRefreshTimer = Timer.periodic(_autoRefreshInterval, (_) {
      if (!mounted || !widget.isActive || !_appResumed) return;
      _load(silent: true);
    });
  }

  Future<void> _loadColorPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_colorPrefKey);
      if (saved != null && mounted) {
        setState(() => _koreanColors = saved);
      }
    } catch (_) {
      // ignore
    }
  }

  Future<void> _setKoreanColors(bool value) async {
    setState(() => _koreanColors = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_colorPrefKey, value);
    } catch (_) {
      // ignore
    }
  }

  Future<void> _load({bool refresh = false, bool silent = false}) async {
    final targetGroup = _group;
    final reqSeq = ++_requestSeq;
    final cached = !refresh ? _groupCache[targetGroup] : null;
    final effectiveSilent = silent || cached != null;

    if (cached != null) {
      setState(() {
        _data = cached;
        _loading = false;
        _error = null;
      });
    } else if (!effectiveSilent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final res = await widget.api.getMarketMap(
        group: targetGroup,
        refresh: refresh,
      );
      _groupCache[targetGroup] = res;
      if (!mounted || reqSeq != _requestSeq) return;
      _lastFetchedAt = DateTime.now();
      setState(() {
        _data = res;
        _loadedOnce = true;
        if (!effectiveSilent) _error = null;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized || reqSeq != _requestSeq) return;
      if (!effectiveSilent) {
        setState(() => _error = ex.message);
      }
    } finally {
      if (mounted && reqSeq == _requestSeq && !effectiveSilent) {
        setState(() => _loading = false);
      }
    }
  }

  String _formatSignedPct(double? val) {
    if (val == null || !val.isFinite) return '-';
    final sign = val > 0 ? '+' : '';
    return '$sign${val.toStringAsFixed(2)}%';
  }

  String _formatMarketCap(double? cap) {
    if (cap == null || !cap.isFinite || cap <= 0) return '-';
    if (cap >= 1e12) return '\$${(cap / 1e12).toStringAsFixed(2)}T';
    if (cap >= 1e9) return '\$${(cap / 1e9).toStringAsFixed(1)}B';
    if (cap >= 1e6) return '\$${(cap / 1e6).toStringAsFixed(0)}M';
    return '\$${cap.toStringAsFixed(0)}';
  }

  String _formatStockCap(MarketMapStock s) {
    if (s.marketCap != null && s.marketCap!.isFinite && s.marketCap! > 0) {
      return _formatMarketCap(s.marketCap);
    }
    if (s.weight.isFinite && s.weight > 0) {
      return _formatMarketCap(s.weight * 1e9);
    }
    return '';
  }

  String _formatBillionsCap(double weightBillions) {
    if (!weightBillions.isFinite || weightBillions <= 0) return '';
    return _formatMarketCap(weightBillions * 1e9);
  }

  void _openStockDetailSheet(MarketMapStock stock, MarketMapSector sector) {
    final posColor =
        _koreanColors ? const Color(0xFFFB7185) : const Color(0xFF22C55E);
    final negColor =
        _koreanColors ? const Color(0xFF60A5FA) : const Color(0xFFEF4444);
    final pct = stock.changePercent;
    final pctColor = (pct ?? 0) > 0
        ? posColor
        : (pct ?? 0) < 0
            ? negColor
            : null;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      stock.symbol,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        stock.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${sector.label} · ${stock.industry}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _MetricTile(
                        label: '현재가',
                        value: stock.lastPrice != null
                            ? formatMoney(stock.lastPrice!, 'USD')
                            : '-',
                      ),
                    ),
                    Expanded(
                      child: _MetricTile(
                        label: '등락률',
                        value: _formatSignedPct(pct),
                        valueColor: pctColor,
                      ),
                    ),
                    Expanded(
                      child: _MetricTile(
                        label: '시가총액',
                        value: _formatStockCap(stock).isNotEmpty
                            ? _formatStockCap(stock)
                            : '-',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onSelectSymbol(stock.symbol);
                    },
                    icon: const Icon(Icons.candlestick_chart_rounded, size: 18),
                    label: Text('${stock.symbol} 차트 보기'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = _data;
    final sectors = data?.sectors ?? const <MarketMapSector>[];
    final visibleSectors = _selectedSector == 'all'
        ? sectors
        : sectors.where((s) => s.key == _selectedSector).toList();
    final selectedSectorObj =
        _selectedSector == 'all' || visibleSectors.isEmpty
            ? null
            : visibleSectors.first;
    final selectedSectorItems = selectedSectorObj == null
        ? const <MarketMapStock>[]
        : (_selectedIndustry == 'all'
            ? selectedSectorObj.items
            : selectedSectorObj.items
                .where(
                  (s) =>
                      (s.industry.trim().isNotEmpty
                          ? s.industry.trim()
                          : '기타') ==
                      _selectedIndustry,
                )
                .toList());
    final selectedMetrics = selectedSectorObj != null
        ? _computeGroupMetrics(selectedSectorItems)
        : null;
    final summaryScopeLabel = selectedSectorObj != null
        ? (_selectedIndustry != 'all'
            ? '${selectedSectorObj.label} · $_selectedIndustry'
            : selectedSectorObj.label)
        : (_group == 'etf' ? 'ETF 전체' : '전체');
    final summaryWeightedPct = selectedSectorObj != null
        ? (_selectedIndustry == 'all'
            ? (selectedSectorObj.weightedChangePercent ??
                selectedMetrics?.weightedPct)
            : selectedMetrics?.weightedPct)
        : data?.weightedChangePercent;
    final summaryAdvancers =
        selectedMetrics?.advancers ?? data?.advancers ?? 0;
    final summaryUnchanged =
        selectedMetrics?.unchanged ?? data?.unchanged ?? 0;
    final summaryDecliners =
        selectedMetrics?.decliners ?? data?.decliners ?? 0;

    final leaderTabs = _buildLeaderTabs(sectors);
    final activeLeaderTabObj = leaderTabs.isEmpty
        ? null
        : leaderTabs.firstWhere(
            (t) => t.id == _activeLeaderTab,
            orElse: () => leaderTabs.first,
          );
    final majorStocks = activeLeaderTabObj != null
        ? _sortAndTakeTop10(activeLeaderTabObj.entries)
        : const <({MarketMapStock stock, MarketMapSector sector})>[];

    final posColor =
        _koreanColors ? const Color(0xFFFB7185) : const Color(0xFF22C55E);
    final negColor =
        _koreanColors ? const Color(0xFF60A5FA) : const Color(0xFFEF4444);

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        padding: ChoaLayout.pagePadding,
        children: [
          // Top controls: Group + Color mode + Refresh
          Row(
            children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                segments: const [
                  ButtonSegment(value: 'sp500', label: Text('S&P 500')),
                  ButtonSegment(value: 'etf', label: Text('주요 ETF')),
                ],
                selected: {_group},
                onSelectionChanged: (sel) {
                  final next = sel.first;
                  if (next == _group) return;
                  setState(() {
                    _group = next;
                    _selectedSector = 'all';
                    _selectedIndustry = 'all';
                    _activeLeaderTab = 'top10';
                  });
                  _load();
                },
              ),
              const Spacer(),
              ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  _koreanColors ? '한국식(빨강▲)' : 'Finviz(초록▲)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => _setKoreanColors(!_koreanColors),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '새로고침',
                visualDensity: VisualDensity.compact,
                onPressed: _loading ? null : () => _load(refresh: true),
                icon: _loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (data != null) ...[
            const SizedBox(height: 6),
            // Context-aware Summary strip (switches to selected sector/industry)
            Row(
              children: [
                Flexible(
                  child: Text(
                    '$summaryScopeLabel ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: heatmapColorForChange(
                      summaryWeightedPct,
                      koreanStyle: _koreanColors,
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    _formatSignedPct(summaryWeightedPct),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '▲$summaryAdvancers',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: posColor,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '•$summaryUnchanged',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '▼$summaryDecliners',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: negColor,
                  ),
                ),
                const Spacer(),
                Text(
                  data.source == 'yahoo'
                      ? 'Yahoo · 30초 자동'
                      : '${data.source} · 30초 자동',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Sector filter chips with Finviz color dot & clear % badge
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('전체 (${data.totalCount})'),
                          const SizedBox(width: 4),
                          Text(
                            _formatSignedPct(data.weightedChangePercent),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _selectedSector == 'all'
                                  ? cs.onSecondaryContainer
                                  : ((data.weightedChangePercent ?? 0) > 0
                                      ? posColor
                                      : (data.weightedChangePercent ?? 0) < 0
                                          ? negColor
                                          : cs.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                      selected: _selectedSector == 'all',
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _selectSector('all'),
                    ),
                  ),
                  for (final sec in sectors)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: heatmapColorForChange(
                                  sec.weightedChangePercent,
                                  koreanStyle: _koreanColors,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(sec.label),
                            const SizedBox(width: 4),
                            Text(
                              _formatSignedPct(sec.weightedChangePercent),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _selectedSector == sec.key
                                    ? cs.onSecondaryContainer
                                    : ((sec.weightedChangePercent ?? 0) > 0
                                        ? posColor
                                        : (sec.weightedChangePercent ?? 0) < 0
                                            ? negColor
                                            : cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        selected: _selectedSector == sec.key,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => _selectSector(
                          _selectedSector == sec.key ? 'all' : sec.key,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (selectedSectorObj != null) ...[
            const SizedBox(height: 8),
            _buildSelectedSectorQuickLeaders(
              theme,
              cs,
              selectedSectorObj,
              posColor,
              negColor,
            ),
          ],
          const SizedBox(height: 8),
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(_error!, style: TextStyle(color: cs.error)),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: () => _load(refresh: true),
                      child: const Text('다시 시도'),
                    ),
                  ],
                ),
              ),
            )
          else if (_loading && data == null)
            const SizedBox(
              height: 420,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visibleSectors.isEmpty)
            const SizedBox(
              height: 260,
              child: Center(child: Text('표시할 종목이 없습니다.')),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                color: const Color(0xFF0F141E),
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final mapWidth = constraints.maxWidth;
                    final mapHeight =
                        _selectedSector == 'all' ? 660.0 : 440.0;
                    final sectorRects = computeSquarifiedTreemap<MarketMapSector>(
                      [
                        for (final sec in visibleSectors)
                          (
                            item: sec,
                            value: math.pow(
                              math.max(1.0, sec.totalWeight),
                              visibleSectors.length > 1 ? 0.70 : 1.0,
                            ).toDouble(),
                          ),
                      ],
                      0,
                      0,
                      mapWidth,
                      mapHeight,
                    );

                    return SizedBox(
                      width: mapWidth,
                      height: mapHeight,
                      child: Stack(
                        children: [
                          for (final sr in sectorRects)
                            _buildSectorBox(sr, posColor, negColor),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: 8),
          // Bottom Finviz legend
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final pct in const [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0])
                Container(
                  width: 42,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  color: heatmapColorForChange(
                    pct,
                    koreanStyle: _koreanColors,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    pct > 0 ? '+${pct.toInt()}%' : '${pct.toInt()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          if (activeLeaderTabObj != null && majorStocks.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildMajorStocksCard(
              theme,
              cs,
              leaderTabs,
              activeLeaderTabObj,
              majorStocks,
              posColor,
              negColor,
            ),
          ],
        ],
      ),
    );
  }

  List<_LeaderTabSpec> _buildLeaderTabs(List<MarketMapSector> sectors) {
    if (sectors.isEmpty) return const [];
    final allEntries = <({MarketMapStock stock, MarketMapSector sector})>[];
    for (final sec in sectors) {
      for (final st in sec.items) {
        allEntries.add((stock: st, sector: sec));
      }
    }
    final top10Sorted = List.of(allEntries)
      ..sort((a, b) => b.stock.weight.compareTo(a.stock.weight));
    final top10Entries = top10Sorted.take(10).toList(growable: false);
    final top10Metrics =
        _computeGroupMetrics(top10Entries.map((e) => e.stock).toList());

    final tabs = <_LeaderTabSpec>[
      _LeaderTabSpec(
        id: 'top10',
        label: _group == 'etf' ? '대표 ETF 10' : '시총 상위 10',
        title: _group == 'etf' ? '대표 ETF 상위 10' : '시총 상위 대형주 10',
        sectorKey: null,
        weightedPct: top10Metrics.weightedPct,
        totalWeight: top10Metrics.totalWeight,
        entries: top10Entries,
      ),
    ];

    for (final sec in sectors) {
      final secEntries = sec.items
          .map((st) => (stock: st, sector: sec))
          .toList(growable: false);
      final secMetrics = _computeGroupMetrics(sec.items);
      tabs.add(
        _LeaderTabSpec(
          id: 'sector:${sec.key}',
          label: sec.label,
          title: '${sec.label} TOP 10',
          sectorKey: sec.key,
          weightedPct: sec.weightedChangePercent ?? secMetrics.weightedPct,
          totalWeight: sec.totalWeight > 0
              ? sec.totalWeight
              : secMetrics.totalWeight,
          entries: secEntries,
        ),
      );

      if (_group == 'sp500' && sec.key == 'technology') {
        final subDefs = [
          (
            id: 'sub:technology:semi',
            label: '반도체',
            title: '반도체 TOP 10',
            match: (MarketMapStock st) => st.industry.trim() == '반도체',
          ),
          (
            id: 'sub:technology:sw',
            label: '소프트웨어',
            title: '소프트웨어 TOP 10',
            match: (MarketMapStock st) =>
                st.industry.trim().startsWith('소프트웨어'),
          ),
          (
            id: 'sub:technology:hw',
            label: '하드웨어 · 네트워크',
            title: '하드웨어 · 네트워크 TOP 10',
            match: (MarketMapStock st) =>
                st.industry.trim() == '하드웨어 · 네트워크',
          ),
        ];
        for (final def in subDefs) {
          final subEntries = secEntries
              .where((e) => def.match(e.stock))
              .toList(growable: false);
          if (subEntries.isNotEmpty) {
            final subMetrics = _computeGroupMetrics(
              subEntries.map((e) => e.stock).toList(),
            );
            tabs.add(
              _LeaderTabSpec(
                id: def.id,
                label: def.label,
                title: def.title,
                sectorKey: sec.key,
                weightedPct: subMetrics.weightedPct,
                totalWeight: subMetrics.totalWeight,
                entries: subEntries,
              ),
            );
          }
        }
      }
    }

    return tabs;
  }

  List<({MarketMapStock stock, MarketMapSector sector})> _sortAndTakeTop10(
    List<({MarketMapStock stock, MarketMapSector sector})> entries,
  ) {
    final list = List.of(entries);
    list.sort((a, b) {
      if (_leaderSort == 'gainers') {
        final pa = a.stock.changePercent ?? -double.infinity;
        final pb = b.stock.changePercent ?? -double.infinity;
        final cmp = pb.compareTo(pa);
        if (cmp != 0) return cmp;
      } else if (_leaderSort == 'losers') {
        final pa = a.stock.changePercent ?? double.infinity;
        final pb = b.stock.changePercent ?? double.infinity;
        final cmp = pa.compareTo(pb);
        if (cmp != 0) return cmp;
      }
      return b.stock.weight.compareTo(a.stock.weight);
    });
    return list.take(10).toList(growable: false);
  }

  Widget _buildSelectedSectorQuickLeaders(
    ThemeData theme,
    ColorScheme cs,
    MarketMapSector sector,
    Color posColor,
    Color negColor,
  ) {
    final secMetrics = _computeGroupMetrics(sector.items);
    final secWeightedPct = sector.weightedChangePercent ?? secMetrics.weightedPct;
    final secAvgPct = sector.avgChangePercent ?? secMetrics.avgPct;
    final secCap = _formatBillionsCap(
      sector.totalWeight > 0 ? sector.totalWeight : secMetrics.totalWeight,
    );

    // Group sub-industries with market-cap weighted %
    final indMap = <String, List<MarketMapStock>>{};
    for (final s in sector.items) {
      final ind = s.industry.trim().isNotEmpty ? s.industry.trim() : '기타';
      indMap.putIfAbsent(ind, () => <MarketMapStock>[]).add(s);
    }
    final industries = indMap.entries
        .map((e) {
          final m = _computeGroupMetrics(e.value);
          final w = e.value.fold<double>(
            0.0,
            (acc, st) => acc + math.max(1.0, st.weight),
          );
          return (
            name: e.key,
            totalWeight: w,
            weightedPct: m.weightedPct,
            items: e.value,
          );
        })
        .toList()
      ..sort((a, b) => b.totalWeight.compareTo(a.totalWeight));

    final leaderPool = _selectedIndustry == 'all'
        ? sector.items
        : (indMap[_selectedIndustry] ?? sector.items);
    final leaders = List<MarketMapStock>.of(leaderPool)
      ..sort((a, b) => b.weight.compareTo(a.weight));
    final top = leaders.take(6).toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant),
      ),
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
                    Text(
                      sector.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (secCap.isNotEmpty)
                      Text(
                        '시총 $secCap',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: heatmapColorForChange(
                          secWeightedPct,
                          koreanStyle: _koreanColors,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _formatSignedPct(secWeightedPct),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _selectSector('all'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('전체 섹터', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              if (secAvgPct != null)
                Text(
                  '단순평균 ${_formatSignedPct(secAvgPct)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: secAvgPct > 0
                        ? posColor
                        : secAvgPct < 0
                            ? negColor
                            : cs.onSurfaceVariant,
                  ),
                ),
              Text(
                '▲${secMetrics.advancers} · •${secMetrics.unchanged} · ▼${secMetrics.decliners} (${secMetrics.count}종목)',
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (industries.length > 1) ...[
            const SizedBox(height: 7),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ChoiceChip(
                      label: const Text(
                        '전체 산업군',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: _selectedIndustry == 'all',
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => _selectIndustry('all'),
                    ),
                  ),
                  for (final ind in industries)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: heatmapColorForChange(
                                  ind.weightedPct,
                                  koreanStyle: _koreanColors,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              ind.name,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatSignedPct(ind.weightedPct),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: _selectedIndustry == ind.name
                                    ? cs.onSecondaryContainer
                                    : ((ind.weightedPct ?? 0) > 0
                                        ? posColor
                                        : (ind.weightedPct ?? 0) < 0
                                            ? negColor
                                            : cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        selected: _selectedIndustry == ind.name,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => _selectIndustry(
                          _selectedIndustry == ind.name ? 'all' : ind.name,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 7),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in top)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => widget.onSelectSymbol(s.symbol),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              s.symbol,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (_formatStockCap(s).isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Text(
                                _formatStockCap(s),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(width: 4),
                            Text(
                              _formatSignedPct(s.changePercent),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: (s.changePercent ?? 0) > 0
                                    ? posColor
                                    : (s.changePercent ?? 0) < 0
                                        ? negColor
                                        : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMajorStocksCard(
    ThemeData theme,
    ColorScheme cs,
    List<_LeaderTabSpec> tabs,
    _LeaderTabSpec activeTab,
    List<({MarketMapStock stock, MarketMapSector sector})> majorStocks,
    Color posColor,
    Color negColor,
  ) {
    final tabCap = _formatBillionsCap(activeTab.totalWeight);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          activeTab.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (activeTab.weightedPct != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: heatmapColorForChange(
                                activeTab.weightedPct,
                                koreanStyle: _koreanColors,
                              ),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              _formatSignedPct(activeTab.weightedPct),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tabCap.isNotEmpty ? '시총 $tabCap · ' : ''}${majorStocks.length}종목 · 탭하면 차트로 이동',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  segments: const [
                    ButtonSegment(value: 'cap', label: Text('시총순')),
                    ButtonSegment(value: 'gainers', label: Text('상승')),
                    ButtonSegment(value: 'losers', label: Text('하락')),
                  ],
                  selected: {_leaderSort},
                  onSelectionChanged: (sel) =>
                      setState(() => _leaderSort = sel.first),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Sector / Sub-sector Top-10 Tab Strip
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: heatmapColorForChange(
                                  tab.weightedPct,
                                  koreanStyle: _koreanColors,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              tab.label,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (tab.weightedPct != null) ...[
                              const SizedBox(width: 4),
                              Text(
                                _formatSignedPct(tab.weightedPct),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: activeTab.id == tab.id
                                      ? cs.onSecondaryContainer
                                      : ((tab.weightedPct ?? 0) > 0
                                          ? posColor
                                          : (tab.weightedPct ?? 0) < 0
                                              ? negColor
                                              : cs.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ],
                        ),
                        selected: activeTab.id == tab.id,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) =>
                            setState(() => _activeLeaderTab = tab.id),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < majorStocks.length; i++) ...[
              if (i > 0) Divider(height: 1, color: cs.outlineVariant),
              Builder(
                builder: (_) {
                  final entry = majorStocks[i];
                  final s = entry.stock;
                  final sec = entry.sector;
                  final capText = _formatStockCap(s);
                  final badgeBg = heatmapColorForChange(
                    s.changePercent,
                    koreanStyle: _koreanColors,
                  );
                  return InkWell(
                    onTap: () => widget.onSelectSymbol(s.symbol),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${i + 1}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      s.symbol,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (capText.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        capText,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  '${s.name} · ${activeTab.sectorKey != null ? s.industry : sec.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                s.lastPrice != null
                                    ? formatMoney(s.lastPrice!, 'USD')
                                    : '-',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  _formatSignedPct(s.changePercent),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    fontFeatures: [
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
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSectorBox(
    TreemapRect<MarketMapSector> sr,
    Color posColor,
    Color negColor,
  ) {
    const industryHeaderH = 15.0;
    const sectorBorder = 1.2;
    final sec = sr.item;
    final bodyW = math.max(0.0, sr.width - sectorBorder * 2);
    final bodyH = math.max(0.0, sr.height - _sectorHeaderH - sectorBorder * 2);

    final filteredItems =
        _selectedSector == sec.key && _selectedIndustry != 'all'
            ? sec.items
                .where(
                  (s) =>
                      (s.industry.trim().isNotEmpty
                          ? s.industry.trim()
                          : '기타') ==
                      _selectedIndustry,
                )
                .toList()
            : sec.items;

    // Group stocks by sub-industry for Finviz-style 3-level hierarchy
    final industryBuckets = <String, List<MarketMapStock>>{};
    for (final s in filteredItems) {
      final ind = s.industry.trim().isNotEmpty ? s.industry.trim() : '기타';
      industryBuckets.putIfAbsent(ind, () => <MarketMapStock>[]).add(s);
    }

    final useIndustryBoxes =
        industryBuckets.length > 1 && bodyW >= 150 && bodyH >= 110;

    final List<Widget> bodyWidgets;
    if (useIndustryBoxes) {
      final indEntries = industryBuckets.entries
          .map(
            (e) {
              final metrics = _computeGroupMetrics(e.value);
              return (
                item: (
                  name: e.key,
                  items: e.value,
                  totalWeight: metrics.totalWeight,
                  weightedPct: metrics.weightedPct,
                ),
                value: math
                    .pow(math.max(1.0, metrics.totalWeight), 0.85)
                    .toDouble(),
              );
            },
          )
          .toList(growable: false);
      final indRects = computeSquarifiedTreemap<
          ({
            String name,
            List<MarketMapStock> items,
            double totalWeight,
            double? weightedPct,
          })>(
        indEntries,
        0,
        _sectorHeaderH,
        bodyW,
        bodyH,
      );

      bodyWidgets = [
        for (final ir in indRects)
          _buildIndustryBox(ir, sec, industryHeaderH, posColor, negColor),
      ];
    } else {
      final tiles = (bodyW > 2 && bodyH > 2)
          ? computeSquarifiedTreemap<MarketMapStock>(
              [
                for (final s in filteredItems)
                  (
                    item: s,
                    value: math.pow(math.max(1.0, s.weight), 0.78).toDouble(),
                  ),
              ],
              0,
              _sectorHeaderH,
              bodyW,
              bodyH,
            )
          : const <TreemapRect<MarketMapStock>>[];

      bodyWidgets = [
        for (final t in tiles) _buildStockTile(t, sec),
      ];
    }

    final secPct = _selectedSector == sec.key && _selectedIndustry != 'all'
        ? _computeGroupMetrics(filteredItems).weightedPct
        : sec.weightedChangePercent;
    final secCapText = _formatBillionsCap(sec.totalWeight);

    return Positioned(
      left: sr.x,
      top: sr.y,
      width: sr.width,
      height: sr.height,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF101622),
          border: Border.all(
            color: const Color(0xFF090D14),
            width: sectorBorder,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: _sectorHeaderH,
              child: GestureDetector(
                onTap: () => _selectSector(
                  _selectedSector == sec.key ? 'all' : sec.key,
                ),
                child: Container(
                  color: const Color(0xFF1A2232),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _selectedSector == sec.key &&
                                  _selectedIndustry != 'all'
                              ? '${sec.label} · $_selectedIndustry'
                              : (sr.width >= 140 && secCapText.isNotEmpty
                                  ? '${sec.label} $secCapText'
                                  : sec.label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFF1F5F9),
                          ),
                        ),
                      ),
                      if (sr.width >= 66 && secPct != null)
                        Text(
                          _formatSignedPct(secPct),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: secPct > 0
                                ? posColor
                                : secPct < 0
                                    ? negColor
                                    : const Color(0xFFCBD5E1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            ...bodyWidgets,
          ],
        ),
      ),
    );
  }

  Widget _buildIndustryBox(
    TreemapRect<
            ({
              String name,
              List<MarketMapStock> items,
              double totalWeight,
              double? weightedPct,
            })>
        ir,
    MarketMapSector sec,
    double headerH,
    Color posColor,
    Color negColor,
  ) {
    const indBorder = 0.8;
    final showHeader = ir.height >= 36 && ir.width >= 48;
    final topOffset = showHeader ? headerH : 0.0;
    final innerW = math.max(0.0, ir.width - indBorder * 2);
    final innerH = math.max(0.0, ir.height - topOffset - indBorder * 2);
    final indPct = ir.item.weightedPct;
    final indCapText = _formatBillionsCap(ir.item.totalWeight);

    final tiles = (innerW > 2 && innerH > 2)
        ? computeSquarifiedTreemap<MarketMapStock>(
            [
              for (final s in ir.item.items)
                (
                  item: s,
                  value: math.pow(math.max(1.0, s.weight), 0.80).toDouble(),
                ),
            ],
            0,
            topOffset,
            innerW,
            innerH,
          )
        : const <TreemapRect<MarketMapStock>>[];

    return Positioned(
      left: ir.x,
      top: ir.y,
      width: ir.width,
      height: ir.height,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF131B29),
          border: Border.all(color: const Color(0xFF090D14), width: indBorder),
        ),
        child: Stack(
          children: [
            if (showHeader)
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                height: headerH,
                child: GestureDetector(
                  onTap: () {
                    if (_selectedSector == sec.key) {
                      _selectIndustry(
                        _selectedIndustry == ir.item.name
                            ? 'all'
                            : ir.item.name,
                      );
                    } else {
                      _selectSector(sec.key);
                    }
                  },
                  child: Container(
                    color: const Color(0xFF151D2B),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            ir.width >= 135 && indCapText.isNotEmpty
                                ? '${ir.item.name} $indCapText'
                                : ir.item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                        if (ir.width >= 90 && indPct != null)
                          Text(
                            _formatSignedPct(indPct),
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: indPct > 0
                                  ? posColor
                                  : indPct < 0
                                      ? negColor
                                      : const Color(0xFF94A3B8),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            for (final t in tiles) _buildStockTile(t, sec),
          ],
        ),
      ),
    );
  }

  Widget _buildStockTile(TreemapRect<MarketMapStock> t, MarketMapSector sec) {
    return Positioned(
      left: t.x,
      top: t.y,
      width: t.width,
      height: t.height,
      child: GestureDetector(
        onTap: () => _openStockDetailSheet(t.item, sec),
        child: Container(
          decoration: BoxDecoration(
            color: heatmapColorForChange(
              t.item.changePercent,
              koreanStyle: _koreanColors,
            ),
            border: Border.all(
              color: const Color(0xCC0B0F17),
              width: 0.8,
            ),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(1.5),
          child: _buildTileLabel(t),
        ),
      ),
    );
  }

  Widget _buildTileLabel(TreemapRect<MarketMapStock> t) {
    final s = t.item;
    if (t.width < 20 || t.height < 14) return const SizedBox.shrink();
    final capText = _formatStockCap(s);
    final minDim = math.min(t.width, t.height);
    final tickerSize = (minDim * 0.24).clamp(8.0, 14.5);
    final pctSize = (minDim * 0.17).clamp(7.5, 11.0);
    final showPct = t.width >= 34 && t.height >= 26;
    final showCapInline = capText.isNotEmpty && t.width >= 86 && t.height >= 32;
    final showCapSub =
        !showCapInline && capText.isNotEmpty && t.width >= 48 && t.height >= 42;
    final showName = t.width >= 72 && t.height >= 52;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (showCapInline)
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  s.symbol,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    fontSize: tickerSize,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.05,
                    shadows: const [
                      Shadow(color: Color(0x88000000), blurRadius: 2),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Text(
                capText,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: const TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xDDFFFFFF),
                  height: 1.05,
                  shadows: [
                    Shadow(color: Color(0x88000000), blurRadius: 2),
                  ],
                ),
              ),
            ],
          )
        else
          Text(
            s.symbol,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: tickerSize,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.05,
              shadows: const [
                Shadow(color: Color(0x88000000), blurRadius: 2),
              ],
            ),
          ),
        if (showName)
          Text(
            s.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: Color(0xE6FFFFFF),
              height: 1.1,
            ),
          ),
        if (showPct)
          Text(
            _formatSignedPct(s.changePercent),
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: pctSize,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.05,
              shadows: const [
                Shadow(color: Color(0x88000000), blurRadius: 2),
              ],
            ),
          ),
        if (showCapSub)
          Text(
            capText,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: const TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w700,
              color: Color(0xCCFFFFFF),
              height: 1.05,
            ),
          ),
      ],
    );
  }
}

class _LeaderTabSpec {
  const _LeaderTabSpec({
    required this.id,
    required this.label,
    required this.title,
    required this.sectorKey,
    required this.weightedPct,
    required this.totalWeight,
    required this.entries,
  });

  final String id;
  final String label;
  final String title;
  final String? sectorKey;
  final double? weightedPct;
  final double totalWeight;
  final List<({MarketMapStock stock, MarketMapSector sector})> entries;
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: valueColor ?? cs.onSurface,
          ),
        ),
      ],
    );
  }
}
