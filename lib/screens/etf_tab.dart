import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

const List<({String key, String label, String desc, String defaultCategory})>
_etfGroups = [
  (
    key: 'all',
    label: '전체',
    desc: '통합 검색',
    defaultCategory: 'all',
  ),
  (
    key: 'index',
    label: '지수 · 테마',
    desc: '지수 · 섹터 · 채권',
    defaultCategory: '3x',
  ),
  (
    key: 'single',
    label: '종목 ETF',
    desc: '단일 종목 추종',
    defaultCategory: '2x',
  ),
];

const List<({String key, String label, String singleLabel})> _etfSubtabs = [
  (key: 'all', label: '전체', singleLabel: '전체'),
  (key: '4x', label: '4배', singleLabel: '종목 4배'),
  (key: '3x', label: '3배', singleLabel: '종목 3배'),
  (key: '2x', label: '2배', singleLabel: '종목 2배'),
  (key: '1x', label: '1배', singleLabel: '종목 1배'),
  (key: '-1x', label: '-1배', singleLabel: '종목 -1배'),
  (key: '-2x', label: '-2배', singleLabel: '종목 -2배'),
  (key: '-3x', label: '-3배', singleLabel: '종목 -3배'),
  (key: 'other', label: '그외 ETF', singleLabel: '종목 그외'),
];

const List<({String label, String q})> _quickAllQueries = [
  (label: '테슬라(TSLA)', q: 'TSLA'),
  (label: '엔비디아(NVDA)', q: 'NVDA'),
  (label: '앤트로픽(ANT)', q: 'ANT'),
  (label: '팔란티어(PLTR)', q: 'PLTR'),
  (label: '애플(AAPL)', q: 'AAPL'),
  (label: '코인베이스', q: 'COIN'),
  (label: '나스닥(QQQ)', q: 'QQQ'),
  (label: 'S&P500', q: 'SPY'),
  (label: '반도체', q: '반도체'),
];

const List<({String label, String q})> _quickIndexQueries = [
  (label: '나스닥 / QQQ', q: 'QQQ'),
  (label: 'S&P 500', q: 'SPY'),
  (label: '반도체', q: '반도체'),
  (label: '보안', q: '보안'),
  (label: '배당', q: '배당'),
  (label: '국채', q: '국채'),
];

const List<({String label, String q})> _quickSingleQueries = [
  (label: '앤트로픽(ANT)', q: 'ANT'),
  (label: '테슬라(TSLA)', q: 'TSLA'),
  (label: '엔비디아(NVDA)', q: 'NVDA'),
  (label: '애플(AAPL)', q: 'AAPL'),
  (label: '팔란티어(PLTR)', q: 'PLTR'),
  (label: '코인베이스', q: 'COIN'),
  (label: '스트래티지', q: 'MSTR'),
  (label: 'AMD', q: 'AMD'),
  (label: '구글(GOOGL)', q: 'GOOGL'),
];

/// Native US ETF explorer tab ("미국 ETF") with unified underlying-aware search,
/// group/leverage filters, pagination, favorite toggling, and draggable bottom-sheet detail view.
class EtfTab extends StatefulWidget {
  const EtfTab({
    super.key,
    required this.api,
    required this.isActive,
    required this.onSelectSymbol,
  });

  final ChoaApiClient api;
  final bool isActive;
  final ValueChanged<String> onSelectSymbol;

  @override
  State<EtfTab> createState() => _EtfTabState();
}

class _EtfTabState extends State<EtfTab> {
  static const int _pageSize = 20;
  static const int _listCacheMax = 25;
  static const int _detailCacheMax = 40;

  final _searchController = TextEditingController();
  Timer? _debounceTimer;
  int _requestSeq = 0;

  final Map<String, EtfSearchResponseData> _listCache = {};
  final Map<String, EtfDetailData> _detailCache = {};

  String _activeGroup = 'index';
  String _activeCategory = '3x';
  String _savedBrowseGroup = 'index';
  String _savedBrowseCategory = '3x';
  bool _wasSearching = false;
  String _query = '';
  bool _hasSearchInput = false;

  Map<String, int> _groupCounts = const {};
  Map<String, int> _counts = const {};
  int _total = 0;
  List<EtfItemData> _items = const [];
  bool _loading = false;
  bool _hasLoadedOnce = false;
  bool _loadingMore = false;
  String? _errorMessage;
  final Set<String> _busySymbols = {};

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _hasLoadedOnce = true;
      _fetchEtfs();
    }
  }

  @override
  void didUpdateWidget(covariant EtfTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive && !_hasLoadedOnce) {
      _hasLoadedOnce = true;
      _fetchEtfs();
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _listCacheKey(String group, String category, String query) =>
      '$group:$category:${query.trim().toLowerCase()}';

  EtfSearchResponseData? _getCachedList(String key) {
    final existing = _listCache.remove(key);
    if (existing != null) {
      _listCache[key] = existing;
    }
    return existing;
  }

  void _putCachedList(String key, EtfSearchResponseData response) {
    _listCache.remove(key);
    _listCache[key] = response;
    while (_listCache.length > _listCacheMax) {
      _listCache.remove(_listCache.keys.first);
    }
  }

  EtfDetailData? _getCachedDetail(String symbol) {
    final key = symbol.trim().toUpperCase();
    final existing = _detailCache.remove(key);
    if (existing != null) {
      _detailCache[key] = existing;
    }
    return existing;
  }

  void _putCachedDetail(String symbol, EtfDetailData detail) {
    final key = symbol.trim().toUpperCase();
    _detailCache.remove(key);
    _detailCache[key] = detail;
    while (_detailCache.length > _detailCacheMax) {
      _detailCache.remove(_detailCache.keys.first);
    }
  }

  Future<void> _fetchEtfs({int offset = 0, bool append = false}) async {
    final reqSeq = ++_requestSeq;
    final group = _activeGroup;
    final category = _activeCategory;
    final query = _query;
    final cacheKey = _listCacheKey(group, category, query);
    final cached = (!append && offset == 0) ? _getCachedList(cacheKey) : null;

    setState(() {
      if (append) {
        _loadingMore = true;
      } else if (cached != null) {
        _groupCounts = cached.groupCounts;
        _counts = cached.counts;
        _total = cached.total;
        _items = cached.items;
        _loading = false;
      } else {
        _loading = true;
      }
      _errorMessage = null;
    });

    try {
      final res = await widget.api.searchEtfs(
        group: group,
        category: category,
        query: query,
        offset: offset,
        limit: _pageSize,
      );
      if (!append && offset == 0) {
        _putCachedList(cacheKey, res);
      }
      if (!mounted || reqSeq != _requestSeq) return;
      setState(() {
        _groupCounts = res.groupCounts;
        _counts = res.counts;
        _total = res.total;
        _items = append ? [..._items, ...res.items] : res.items;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized || reqSeq != _requestSeq) return;
      if (cached == null) {
        setState(() {
          _errorMessage = ex.message;
          if (!append) _items = const [];
        });
      }
    } finally {
      if (mounted && reqSeq == _requestSeq) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _applySearchQuery(String rawNext) {
    final next = rawNext.trim();
    final hasInput = rawNext.isNotEmpty;
    if (next == _query && hasInput == _hasSearchInput) return;

    setState(() {
      _hasSearchInput = hasInput;
      if (next.isNotEmpty && !_wasSearching) {
        if (_activeGroup != 'all') {
          _savedBrowseGroup = _activeGroup;
          _savedBrowseCategory = _activeCategory;
        }
        _wasSearching = true;
        _query = next;
        _activeGroup = 'all';
        _activeCategory = 'all';
      } else if (next.isEmpty && _wasSearching) {
        _wasSearching = false;
        _query = '';
        _activeGroup = _savedBrowseGroup;
        _activeCategory = _savedBrowseCategory;
      } else {
        _query = next;
      }
    });
    _fetchEtfs();
  }

  void _onSearchChanged(String val) {
    final hasInput = val.isNotEmpty;
    if (hasInput != _hasSearchInput) {
      setState(() => _hasSearchInput = hasInput);
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _applySearchQuery(val);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _debounceTimer?.cancel();
    _applySearchQuery('');
  }

  void _selectGroup(String groupKey) {
    if (groupKey == _activeGroup) return;
    final grp = _etfGroups.firstWhere((g) => g.key == groupKey);
    setState(() {
      _activeGroup = groupKey;
      _activeCategory = _query.isNotEmpty ? 'all' : grp.defaultCategory;
    });
    _fetchEtfs();
  }

  void _selectCategory(String categoryKey) {
    if (categoryKey == _activeCategory) return;
    setState(() => _activeCategory = categoryKey);
    _fetchEtfs();
  }

  Future<bool> _toggleFavorite({
    required String symbol,
    required String name,
    required String market,
    required String currency,
    required bool currentlyFavorite,
  }) async {
    if (_busySymbols.contains(symbol)) return currentlyFavorite;
    setState(() => _busySymbols.add(symbol));
    try {
      if (currentlyFavorite) {
        await widget.api.removeFromWatchlist(symbol);
      } else {
        await widget.api.addToWatchlist(
          symbol: symbol,
          name: name,
          market: market,
          currency: currency,
        );
      }
      final nextFav = !currentlyFavorite;
      _listCache.clear();
      if (mounted) {
        setState(() {
          final updated = _items
              .map(
                (e) => e.symbol == symbol ? e.copyWith(isFavorite: nextFav) : e,
              )
              .toList();
          if (nextFav) {
            final idx = updated.indexWhere((e) => e.symbol == symbol);
            if (idx > 0) {
              final target = updated.removeAt(idx);
              updated.insert(0, target);
            }
            _items = updated;
          } else {
            _items = [
              ...updated.where((e) => e.isFavorite),
              ...updated.where((e) => !e.isFavorite),
            ];
          }
        });
      }
      return nextFav;
    } on ChoaApiException catch (ex) {
      if (mounted && !ex.isUnauthorized) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ex.message)),
        );
      }
      return currentlyFavorite;
    } finally {
      if (mounted) setState(() => _busySymbols.remove(symbol));
    }
  }

  void _openDetailSheet(EtfItemData etf) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _EtfDetailSheet(
        api: widget.api,
        initialEtf: etf,
        cachedDetail: _getCachedDetail(etf.symbol),
        onDetailLoaded: (detail) => _putCachedDetail(etf.symbol, detail),
        onToggleFavorite: (currentFav) => _toggleFavorite(
          symbol: etf.symbol,
          name: etf.name,
          market: etf.market,
          currency: etf.currency,
          currentlyFavorite: currentFav,
        ),
        onSelectSymbol: (sym) {
          Navigator.of(context).pop();
          widget.onSelectSymbol(sym);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isSingle = _activeGroup == 'single';
    final isAll = _activeGroup == 'all';
    final quickChips = isAll
        ? _quickAllQueries
        : isSingle
            ? _quickSingleQueries
            : _quickIndexQueries;
    final activeTabMeta = _etfSubtabs.firstWhere(
      (t) => t.key == _activeCategory,
      orElse: () => _etfSubtabs.last,
    );
    final activeTabLabel = isSingle
        ? activeTabMeta.singleLabel
        : activeTabMeta.label;

    return RefreshIndicator(
      onRefresh: () => _fetchEtfs(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
        children: [
          // Unified Search + recommended chips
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
                    onSubmitted: (val) {
                      _debounceTimer?.cancel();
                      _applySearchQuery(val);
                    },
                    decoration: InputDecoration(
                      hintText: '종목·ETF 검색 (TSLA, 테슬라, NVDA, ANT, QQQ)',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _hasSearchInput
                          ? IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final chip in quickChips)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(
                                chip.label,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected:
                                  _query.toUpperCase() == chip.q.toUpperCase(),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                _searchController.text = chip.q;
                                _debounceTimer?.cancel();
                                _applySearchQuery(chip.q);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Group selector: 전체 vs 지수·테마 vs 종목 ETF
          Row(
            children: [
              for (int i = 0; i < _etfGroups.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _GroupTabCard(
                    label: _etfGroups[i].label,
                    desc: _etfGroups[i].desc,
                    count: _groupCounts[_etfGroups[i].key],
                    selected: _activeGroup == _etfGroups[i].key,
                    onTap: () => _selectGroup(_etfGroups[i].key),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 10),

          // Leverage category chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in _etfSubtabs)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      selected: _activeCategory == tab.key,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        _counts[tab.key] != null
                            ? '${isSingle ? tab.singleLabel : tab.label} (${_counts[tab.key]})'
                            : (isSingle ? tab.singleLabel : tab.label),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      onSelected: (_) => _selectCategory(tab.key),
                    ),
                  ),
              ],
            ),
          ),

          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StatusBanner(message: _errorMessage!, isError: true),
            ),

          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  _query.isNotEmpty
                      ? '"$_query" 관련 ETF · $activeTabLabel ($_total)'
                      : '$activeTabLabel ($_total)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_query.isNotEmpty)
                TextButton(
                  onPressed: _clearSearch,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('초기화'),
                ),
              IconButton(
                tooltip: '새로고침',
                visualDensity: VisualDensity.compact,
                onPressed: _loading ? null : () => _fetchEtfs(),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),

          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('미국 ETF 목록과 실시간 시세를 불러오는 중...'),
                ],
              ),
            )
          else if (_items.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 36,
                  horizontal: 16,
                ),
                child: Text(
                  _query.isNotEmpty
                      ? '"$_query"에 일치하는 $activeTabLabel ETF가 없습니다.'
                      : '선택한 분류($activeTabLabel)에 일치하는 미국 ETF가 없습니다.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else ...[
            for (final item in _items) ...[
              _EtfCard(
                item: item,
                showGroupBadge: isAll,
                busy: _busySymbols.contains(item.symbol),
                onToggleFavorite: () => _toggleFavorite(
                  symbol: item.symbol,
                  name: item.name,
                  market: item.market,
                  currency: item.currency,
                  currentlyFavorite: item.isFavorite,
                ),
                onDetail: () => _openDetailSheet(item),
                onChart: () => widget.onSelectSymbol(item.symbol),
              ),
              const SizedBox(height: 10),
            ],
            if (_items.length < _total)
              OutlinedButton(
                onPressed: _loadingMore
                    ? null
                    : () => _fetchEtfs(offset: _items.length, append: true),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                child: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text('더 보기 (${_items.length} / $_total)'),
              ),
          ],
        ],
      ),
    );
  }
}

class _GroupTabCard extends StatelessWidget {
  const _GroupTabCard({
    required this.label,
    required this.desc,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String desc;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? cs.primaryContainer.withValues(alpha: 0.65)
              : theme.cardTheme.color,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? cs.primary
                : cs.outlineVariant.withValues(alpha: 0.7),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: selected ? cs.onPrimaryContainer : cs.onSurface,
                    ),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    '$count',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: selected ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              desc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EtfCard extends StatelessWidget {
  const _EtfCard({
    required this.item,
    this.showGroupBadge = false,
    required this.busy,
    required this.onToggleFavorite,
    required this.onDetail,
    required this.onChart,
  });

  final EtfItemData item;
  final bool showGroupBadge;
  final bool busy;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDetail;
  final VoidCallback onChart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final signColor = ChoaColors.signColor(
      item.changePercent,
      theme.brightness,
    );
    final isSingle = item.group == 'single';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onDetail,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StarFavoriteButton(
                isFavorite: item.isFavorite,
                busy: busy,
                onPressed: onToggleFavorite,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  if (showGroupBadge && item.group != null) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSingle
                                            ? cs.primaryContainer
                                            : cs.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        isSingle ? '종목' : '지수',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: isSingle
                                                  ? cs.onPrimaryContainer
                                                  : cs.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  EtfCategoryPill(category: item.category),
                                ],
                              ),
                              if (item.summary != null &&
                                  item.summary!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    item.summary!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 2),
                              Text(
                                item.underlyingSymbol != null &&
                                        item.underlyingSymbol!.isNotEmpty
                                    ? '${item.symbol} · ${item.market} · 기초 ${item.underlyingSymbol}'
                                    : '${item.symbol} · ${item.market}',
                                style: theme.textTheme.labelSmall?.copyWith(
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
                              formatUsd(item.lastPrice),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (item.changePercent != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  item.changeAmount != null
                                      ? '${formatSignedMoney(item.changeAmount, 'USD')} (${formatSignedPercent(item.changePercent)})'
                                      : formatSignedPercent(item.changePercent),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: signColor,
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
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: onDetail,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('상세보기'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: onChart,
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          child: const Text('차트'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EtfDetailSheet extends StatefulWidget {
  const _EtfDetailSheet({
    required this.api,
    required this.initialEtf,
    this.cachedDetail,
    this.onDetailLoaded,
    required this.onToggleFavorite,
    required this.onSelectSymbol,
  });

  final ChoaApiClient api;
  final EtfItemData initialEtf;
  final EtfDetailData? cachedDetail;
  final ValueChanged<EtfDetailData>? onDetailLoaded;
  final Future<bool> Function(bool currentFavorite) onToggleFavorite;
  final ValueChanged<String> onSelectSymbol;

  @override
  State<_EtfDetailSheet> createState() => _EtfDetailSheetState();
}

class _EtfDetailSheetState extends State<_EtfDetailSheet> {
  EtfDetailData? _detail;
  bool _loading = true;
  bool _favorite = false;
  bool _favBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _favorite = widget.initialEtf.isFavorite;
    if (widget.cachedDetail != null) {
      _detail = widget.cachedDetail;
      _loading = false;
    }
    _loadDetail(silent: widget.cachedDetail != null);
  }

  Future<void> _loadDetail({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.api.getEtfDetail(widget.initialEtf.symbol);
      widget.onDetailLoaded?.call(data);
      if (!mounted) return;
      setState(() {
        _detail = data;
        _favorite = data.isFavorite;
        _error = null;
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      if (!silent) {
        setState(() => _error = ex.message);
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  String _holdingsSourceLabel(String? source, String? underlying) {
    switch (source) {
      case 'LIVE':
        return '실시간 구성 종목';
      case 'UNDERLYING_LIVE':
        return '기초 지수($underlying) 실시간 구성';
      case 'UNDERLYING_SINGLE':
        return '단일 기초 종목($underlying) 추종';
      case 'UNDERLYING_REFERENCE':
        return '기초 지수($underlying) 대표 구성';
      case 'REFERENCE':
        return '대표 구성 기준';
      default:
        return '구성 정보 없음';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final detail = _detail;
    final symbol = detail?.symbol ?? widget.initialEtf.symbol;
    final name = detail?.name ?? widget.initialEtf.name;
    final market = detail?.market ?? widget.initialEtf.market;
    final category = detail?.category ?? widget.initialEtf.category;
    final price = detail?.lastPrice ?? widget.initialEtf.lastPrice;
    final summary = detail?.summary ?? widget.initialEtf.summary;

    final maxWeight = (detail?.holdings ?? const []).fold<double>(
      1.0,
      (prev, h) => math.max(prev, h.weight ?? 0.0),
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            // Header
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            name,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          EtfCategoryPill(category: category),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$symbol · $market · ${formatUsd(price)}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                StarFavoriteButton(
                  isFavorite: _favorite,
                  busy: _favBusy,
                  onPressed: () async {
                    setState(() => _favBusy = true);
                    final next = await widget.onToggleFavorite(_favorite);
                    if (mounted) {
                      setState(() {
                        _favorite = next;
                        _favBusy = false;
                      });
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => widget.onSelectSymbol(symbol),
              icon: const Icon(Icons.candlestick_chart_rounded, size: 18),
              label: const Text('차트 보기'),
            ),
            const SizedBox(height: 14),

            // Summary & metadata
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary ?? '미국 상장 ETF',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (detail?.issuer != null)
                        Chip(
                          label: Text('운용사: ${detail!.issuer}'),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (detail?.expenseRatio != null)
                        Chip(
                          label: Text(
                            '연 보수: ${detail!.expenseRatio!.toStringAsFixed(2)}%',
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (detail?.underlyingSymbol != null &&
                          detail!.underlyingSymbol != symbol)
                        ActionChip(
                          label: Text(
                            '기초자산: ${detail.underlyingSymbol} 차트 →',
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              widget.onSelectSymbol(detail.underlyingSymbol!),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              StatusBanner(message: _error!, isError: true)
            else if (detail != null) ...[
              Row(
                children: [
                  Text(
                    '주요 구성 종목',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _holdingsSourceLabel(
                      detail.holdingsSource,
                      detail.underlyingSymbol,
                    ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (detail.holdings.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '이 ETF의 구성 종목 데이터가 제공되지 않는 상품입니다.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (int i = 0; i < detail.holdings.length; i++) ...[
                  _HoldingWeightTile(
                    rank: i + 1,
                    holding: detail.holdings[i],
                    maxWeight: maxWeight,
                    onTap: detail.holdings[i].symbol != null &&
                            RegExp(r'^[A-Za-z0-9.\-]{1,12}$')
                                .hasMatch(detail.holdings[i].symbol!)
                        ? () =>
                            widget.onSelectSymbol(detail.holdings[i].symbol!)
                        : null,
                  ),
                ],
              if (detail.sectors.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  '섹터 비중',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final sec in detail.sectors.take(8))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              sec.label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '${sec.weight.toStringAsFixed(1)}%',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _HoldingWeightTile extends StatelessWidget {
  const _HoldingWeightTile({
    required this.rank,
    required this.holding,
    required this.maxWeight,
    this.onTap,
  });

  final int rank;
  final EtfHoldingItem holding;
  final double maxWeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final weight = holding.weight ?? 0.0;
    final ratio = (weight / maxWeight).clamp(0.04, 1.0);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                '$rank',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          holding.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (holding.symbol != null &&
                          holding.symbol!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          holding.symbol!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 5,
                      backgroundColor: cs.surfaceContainerHighest,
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
                  holding.weight != null
                      ? '${holding.weight!.toStringAsFixed(2)}%'
                      : '-',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (onTap != null)
                  Text(
                    '차트 →',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.primary,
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
