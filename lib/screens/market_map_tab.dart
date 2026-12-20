import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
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

class _MarketMapTabState extends State<MarketMapTab> {
  static const String _colorPrefKey = 'choa_stock_map_korean_colors_v1';
  static const double _sectorHeaderH = 22.0;

  String _group = 'sp500'; // sp500 | etf
  bool _koreanColors = false;
  String _selectedSector = 'all';
  String _leaderSort = 'cap'; // cap | gainers | losers
  MarketMapData? _data;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadColorPref();
    if (widget.isActive) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant MarketMapTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive && !_loadedOnce) {
      _load();
    }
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

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getMarketMap(
        group: _group,
        refresh: refresh,
      );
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
                        value: _formatMarketCap(stock.marketCap),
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
    final majorStocks = _computeMajorStocks(visibleSectors);

    final posColor =
        _koreanColors ? const Color(0xFFFB7185) : const Color(0xFF22C55E);
    final negColor =
        _koreanColors ? const Color(0xFF60A5FA) : const Color(0xFFEF4444);

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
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
            // Summary strip
            Row(
              children: [
                Text(
                  '시총가중 ',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                Text(
                  _formatSignedPct(data.weightedChangePercent),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: (data.weightedChangePercent ?? 0) > 0
                        ? posColor
                        : (data.weightedChangePercent ?? 0) < 0
                            ? negColor
                            : cs.onSurface,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '▲${data.advancers}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: posColor,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '•${data.unchanged}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '▼${data.decliners}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: negColor,
                  ),
                ),
                const Spacer(),
                Text(
                  data.source == 'yahoo' ? 'Yahoo 실시간' : data.source,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Sector filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('전체 (${data.totalCount})'),
                      selected: _selectedSector == 'all',
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          setState(() => _selectedSector = 'all'),
                    ),
                  ),
                  for (final sec in sectors)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(sec.label),
                            const SizedBox(width: 4),
                            Text(
                              _formatSignedPct(sec.weightedChangePercent),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _selectedSector == sec.key
                                    ? null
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
                        onSelected: (_) => setState(() {
                          _selectedSector =
                              _selectedSector == sec.key ? 'all' : sec.key;
                        }),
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
          if (majorStocks.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildMajorStocksCard(
              theme,
              cs,
              selectedSectorObj,
              majorStocks,
            ),
          ],
        ],
      ),
    );
  }

  List<({MarketMapStock stock, MarketMapSector sector})> _computeMajorStocks(
    List<MarketMapSector> visibleSectors,
  ) {
    final flat = <({MarketMapStock stock, MarketMapSector sector})>[];
    for (final sec in visibleSectors) {
      for (final s in sec.items) {
        flat.add((stock: s, sector: sec));
      }
    }
    flat.sort((a, b) {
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
    return _selectedSector != 'all' ? flat : flat.take(12).toList();
  }

  Widget _buildSelectedSectorQuickLeaders(
    ThemeData theme,
    ColorScheme cs,
    MarketMapSector sector,
    Color posColor,
    Color negColor,
  ) {
    final leaders = List<MarketMapStock>.of(sector.items)
      ..sort((a, b) => b.weight.compareTo(a.weight));
    final top = leaders.take(6).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                child: Text(
                  '${sector.label} 대표 대형주',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _selectedSector = 'all'),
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
          const SizedBox(height: 6),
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
    MarketMapSector? selectedSectorObj,
    List<({MarketMapStock stock, MarketMapSector sector})> majorStocks,
  ) {
    final title = selectedSectorObj != null
        ? '${selectedSectorObj.label} 주요 종목 등락률'
        : '시가총액 상위 대형주 등락률';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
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
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${majorStocks.length}종목 · 탭하면 차트로 이동',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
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
            for (int i = 0; i < majorStocks.length; i++) ...[
              if (i > 0) Divider(height: 1, color: cs.outlineVariant),
              Builder(
                builder: (_) {
                  final entry = majorStocks[i];
                  final s = entry.stock;
                  final sec = entry.sector;
                  final capText = s.marketCap != null && s.marketCap! > 0
                      ? _formatMarketCap(s.marketCap)
                      : '\$${s.weight.round()}B';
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
                                    const SizedBox(width: 6),
                                    Text(
                                      capText,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${s.name} · ${selectedSectorObj != null ? s.industry : sec.label}',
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

    // Group stocks by sub-industry for Finviz-style 3-level hierarchy
    final industryBuckets = <String, List<MarketMapStock>>{};
    for (final s in sec.items) {
      final ind = s.industry.trim().isNotEmpty ? s.industry.trim() : '기타';
      industryBuckets.putIfAbsent(ind, () => <MarketMapStock>[]).add(s);
    }

    final useIndustryBoxes =
        industryBuckets.length > 1 && bodyW >= 150 && bodyH >= 110;

    final List<Widget> bodyWidgets;
    if (useIndustryBoxes) {
      final indEntries = industryBuckets.entries
          .map(
            (e) => (
              item: (name: e.key, items: e.value),
              value: math
                  .pow(
                    math.max(
                      1.0,
                      e.value.fold<double>(
                        0.0,
                        (acc, st) => acc + math.max(1.0, st.weight),
                      ),
                    ),
                    0.85,
                  )
                  .toDouble(),
            ),
          )
          .toList(growable: false);
      final indRects = computeSquarifiedTreemap<
          ({String name, List<MarketMapStock> items})>(
        indEntries,
        0,
        _sectorHeaderH,
        bodyW,
        bodyH,
      );

      bodyWidgets = [
        for (final ir in indRects)
          _buildIndustryBox(ir, sec, industryHeaderH),
      ];
    } else {
      final tiles = (bodyW > 2 && bodyH > 2)
          ? computeSquarifiedTreemap<MarketMapStock>(
              [
                for (final s in sec.items)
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

    final secPct = sec.weightedChangePercent;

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
                onTap: () => setState(() {
                  _selectedSector =
                      _selectedSector == sec.key ? 'all' : sec.key;
                }),
                child: Container(
                  color: const Color(0xFF1A2232),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sec.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFF1F5F9),
                          ),
                        ),
                      ),
                      if (sr.width >= 82 && secPct != null)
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
    TreemapRect<({String name, List<MarketMapStock> items})> ir,
    MarketMapSector sec,
    double headerH,
  ) {
    const indBorder = 0.8;
    final showHeader = ir.height >= 36 && ir.width >= 48;
    final topOffset = showHeader ? headerH : 0.0;
    final innerW = math.max(0.0, ir.width - indBorder * 2);
    final innerH = math.max(0.0, ir.height - topOffset - indBorder * 2);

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
                child: Container(
                  color: const Color(0xFF151D2B),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    ir.item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF94A3B8),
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
    final minDim = math.min(t.width, t.height);
    final tickerSize = (minDim * 0.25).clamp(8.0, 15.0);
    final pctSize = (minDim * 0.18).clamp(7.5, 11.5);
    final showPct = t.width >= 34 && t.height >= 26;
    final showName = t.width >= 68 && t.height >= 48;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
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
      ],
    );
  }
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
