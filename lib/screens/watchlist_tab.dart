import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common_widgets.dart';

const String _activeWatchlistGroupPrefKey = 'choa_watchlist_active_group_id';

const List<({String label, String q})> _quickWatchlistSearches = [
  (label: '애플 (AAPL)', q: 'AAPL'),
  (label: '엔비디아 (NVDA)', q: 'NVDA'),
  (label: '테슬라 (TSLA)', q: 'TSLA'),
  (label: '마이크로소프트 (MSFT)', q: 'MSFT'),
  (label: 'TQQQ', q: 'TQQQ'),
];

/// Native Watchlist tab ("관심 종목") with customizable sub-tabs, stock search,
/// favorite management, holdings import, live quotes, and ±5%/±10% Telegram alert controls.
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
  static const Duration _revisitFreshTtl = Duration(seconds: 15);

  final _searchController = TextEditingController();

  List<WatchlistQuoteItem> _watchlist = const [];
  List<WatchlistGroupItem> _groups = const [];
  int? _activeGroupId; // null => 전체
  String? _updatedAt;
  bool _loadingList = false;
  bool _refreshing = false;
  bool _autoRefresh = true;
  bool _hasLoadedOnce = false;
  DateTime? _lastFetchedAt;
  String? _listError;

  bool _groupBusy = false;
  String? _groupNotice;
  String? _groupError;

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

  bool _isFresh() {
    final last = _lastFetchedAt;
    if (last == null) return false;
    return DateTime.now().difference(last) < _revisitFreshTtl;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSavedGroupId();
    if (widget.isActive) {
      _hasLoadedOnce = true;
      _loadWatchlist();
      _loadAlertStatus();
    }
    _restartTimer();
  }

  Future<void> _restoreSavedGroupId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_activeWatchlistGroupPrefKey);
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
        await prefs.remove(_activeWatchlistGroupPrefKey);
      } else {
        await prefs.setInt(_activeWatchlistGroupPrefKey, groupId);
      }
    } catch (_) {
      // ignore storage errors
    }
  }

  void _selectGroup(int? groupId) {
    setState(() {
      _activeGroupId = groupId;
      _groupError = null;
    });
    _saveActiveGroupId(groupId);
  }

  @override
  void didUpdateWidget(covariant WatchlistTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      _restartTimer();
    }
    if (!oldWidget.isActive && widget.isActive) {
      if (!_hasLoadedOnce) {
        _hasLoadedOnce = true;
        _loadWatchlist();
        _loadAlertStatus();
      } else if (!_isFresh()) {
        _loadWatchlist(silent: _watchlist.isNotEmpty);
        _loadAlertStatus();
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
      _loadWatchlist(silent: _watchlist.isNotEmpty);
    }
  }

  void _restartTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!_autoRefresh || !widget.isActive || !_appResumed) return;
    _pollTimer = Timer.periodic(AppConfig.watchlistPollInterval, (_) {
      if (mounted && widget.isActive && _appResumed && !_refreshing) {
        _loadWatchlist(silent: true, forceRefresh: true);
      }
    });
  }

  WatchlistGroupItem? get _activeGroup {
    final targetId = _activeGroupId;
    if (targetId == null) return null;
    for (final g in _groups) {
      if (g.id == targetId) return g;
    }
    return null;
  }

  WatchlistGroupItem? get _targetAddGroup =>
      _activeGroup ?? (_groups.isNotEmpty ? _groups.first : null);

  List<WatchlistQuoteItem> get _visibleWatchlist {
    final group = _activeGroup;
    if (group == null) return _watchlist;
    final fallbackId = _groups.isNotEmpty ? _groups.first.id : null;
    return _watchlist
        .where((item) => (item.groupId ?? fallbackId) == group.id)
        .toList();
  }

  Map<int, int> get _groupCountMap {
    final counts = <int, int>{};
    final fallbackId = _groups.isNotEmpty ? _groups.first.id : null;
    for (final item in _watchlist) {
      final gid = item.groupId ?? fallbackId;
      if (gid != null) {
        counts[gid] = (counts[gid] ?? 0) + 1;
      }
    }
    return counts;
  }

  Map<String, WatchlistQuoteItem> get _favoriteMap => {
        for (final item in _watchlist) item.symbol: item,
      };

  Future<void> _loadWatchlist({
    bool silent = false,
    bool forceRefresh = false,
  }) async {
    if (silent) {
      if (mounted) setState(() => _refreshing = true);
    } else {
      if (mounted) setState(() => _loadingList = true);
    }
    if (mounted) setState(() => _listError = null);

    try {
      final data = await widget.api.getWatchlist(forceRefresh: forceRefresh);
      if (!mounted) return;
      _lastFetchedAt = DateTime.now();
      final nextGroups = data.groups;
      int? nextActive = _activeGroupId;
      if (nextActive != null && !nextGroups.any((g) => g.id == nextActive)) {
        nextActive = null;
        _saveActiveGroupId(null);
      }
      setState(() {
        _watchlist = data.items;
        _groups = nextGroups;
        _activeGroupId = nextActive;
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

  Future<void> _loadAlertStatus({bool forceRefresh = false}) async {
    try {
      final status = await widget.api.getWatchlistAlertStatus(
        forceRefresh: forceRefresh,
      );
      if (mounted) setState(() => _alertStatus = status);
    } catch (_) {
      // ignore transient errors
    }
  }

  Future<void> _openCreateGroupDialog() async {
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => const _WatchlistGroupNameDialog(
        title: '새 관심종목 탭 추가',
        hintText: '예: 반도체, AI, 배당주, ETF',
        confirmLabel: '생성',
      ),
    );
    if (createdName == null || createdName.isEmpty || !mounted) return;
    await _createGroup(createdName);
  }

  Future<void> _createGroup(String name) async {
    if (_groupBusy) return;
    setState(() {
      _groupBusy = true;
      _groupError = null;
      _groupNotice = null;
    });
    try {
      final res = await widget.api.createWatchlistGroup(name);
      if (!mounted) return;
      setState(() {
        if (res.groups.isNotEmpty) _groups = res.groups;
        if (res.group != null) {
          _activeGroupId = res.group!.id;
          _saveActiveGroupId(res.group!.id);
        }
        _groupNotice = "'${res.group?.name ?? name}' 탭을 만들었습니다.";
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _groupError = ex.message);
    } finally {
      if (mounted) setState(() => _groupBusy = false);
    }
  }

  Future<void> _openRenameGroupDialog(WatchlistGroupItem group) async {
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => _WatchlistGroupNameDialog(
        title: '관심종목 탭 이름 수정',
        hintText: '새 탭 이름 입력',
        confirmLabel: '저장',
        initialValue: group.name,
      ),
    );
    if (nextName == null ||
        nextName.isEmpty ||
        nextName == group.name ||
        !mounted) {
      return;
    }
    await _renameGroup(group.id, nextName);
  }

  Future<void> _renameGroup(int groupId, String name) async {
    if (_groupBusy) return;
    setState(() {
      _groupBusy = true;
      _groupError = null;
      _groupNotice = null;
    });
    try {
      final res = await widget.api.renameWatchlistGroup(
        groupId: groupId,
        name: name,
      );
      if (!mounted) return;
      final resolvedName = res.group?.name ?? name;
      setState(() {
        if (res.groups.isNotEmpty) _groups = res.groups;
        _watchlist = _watchlist
            .map(
              (item) => item.groupId == groupId
                  ? item.copyWith(groupName: resolvedName)
                  : item,
            )
            .toList();
        _groupNotice = "탭 이름을 '$resolvedName'(으)로 변경했습니다.";
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _groupError = ex.message);
    } finally {
      if (mounted) setState(() => _groupBusy = false);
    }
  }

  Future<void> _confirmDeleteGroup(WatchlistGroupItem group) async {
    final fallback = _groups.where((g) => g.id != group.id).firstOrNull;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("'${group.name}' 탭을 삭제할까요?"),
        content: Text(
          fallback != null
              ? "이 탭에 들어있는 종목은 삭제되지 않고 '${fallback.name}' 탭으로 이동됩니다."
              : '이 탭을 삭제합니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _deleteGroup(group.id);
  }

  Future<void> _deleteGroup(int groupId) async {
    if (_groupBusy) return;
    setState(() {
      _groupBusy = true;
      _groupError = null;
      _groupNotice = null;
    });
    try {
      final result = await widget.api.deleteWatchlistGroup(groupId);
      if (!mounted) return;
      final nextGroups = result.groups;
      final fallbackId =
          result.fallbackGroupId ?? (nextGroups.isNotEmpty ? nextGroups.first.id : null);
      final fallbackName = nextGroups
              .where((g) => g.id == fallbackId)
              .firstOrNull
              ?.name ??
          '기본';
      setState(() {
        _groups = nextGroups;
        _watchlist = _watchlist
            .map(
              (item) => item.groupId == groupId
                  ? item.copyWith(groupId: fallbackId, groupName: fallbackName)
                  : item,
            )
            .toList();
        _activeGroupId = fallbackId;
        _groupNotice = result.movedCount > 0
            ? "탭을 삭제하고 종목 ${result.movedCount}개를 '$fallbackName' 탭으로 이동했습니다."
            : '탭을 삭제했습니다.';
      });
      _saveActiveGroupId(fallbackId);
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _groupError = ex.message);
    } finally {
      if (mounted) setState(() => _groupBusy = false);
    }
  }

  Future<void> _moveItemToGroup(String symbol, int targetGroupId) async {
    if (_busySymbols.contains(symbol)) return;
    setState(() {
      _busySymbols.add(symbol);
      _groupError = null;
    });
    try {
      final nextGroups = await widget.api.moveWatchlistItemGroup(
        symbol: symbol,
        groupId: targetGroupId,
      );
      if (!mounted) return;
      final effectiveGroups = nextGroups.isNotEmpty ? nextGroups : _groups;
      final targetName = effectiveGroups
              .where((g) => g.id == targetGroupId)
              .firstOrNull
              ?.name ??
          '기본';
      setState(() {
        if (nextGroups.isNotEmpty) _groups = nextGroups;
        _watchlist = _watchlist
            .map(
              (item) => item.symbol == symbol
                  ? item.copyWith(
                      groupId: targetGroupId,
                      groupName: targetName,
                    )
                  : item,
            )
            .toList();
        _groupNotice = "$symbol 종목을 '$targetName' 탭으로 이동했습니다.";
      });
    } on ChoaApiException catch (ex) {
      if (!mounted || ex.isUnauthorized) return;
      setState(() => _groupError = ex.message);
    } finally {
      if (mounted) setState(() => _busySymbols.remove(symbol));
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

  Future<void> _toggleFavorite({
    required String symbol,
    required String name,
    required String market,
    required String currency,
    int? forceGroupId,
  }) async {
    if (_busySymbols.contains(symbol)) return;
    final existing = _favoriteMap[symbol];
    final isFav = existing != null;
    final shouldMoveOnly =
        isFav && forceGroupId != null && existing.groupId != forceGroupId;

    setState(() => _busySymbols.add(symbol));
    try {
      if (isFav && !shouldMoveOnly) {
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
        final targetId = forceGroupId ?? _targetAddGroup?.id;
        await widget.api.addToWatchlist(
          symbol: symbol,
          name: name,
          market: market,
          currency: currency,
          groupId: targetId,
        );
        if (!mounted) return;
        final targetLabel = _groups
                .where((g) => g.id == targetId)
                .firstOrNull
                ?.name ??
            _targetAddGroup?.name;
        setState(() {
          _searchResults = _searchResults
              .map(
                (e) => e.symbol == symbol ? e.copyWith(isFavorite: true) : e,
              )
              .toList();
          if (targetLabel != null) {
            _groupNotice = shouldMoveOnly
                ? "$symbol 종목을 '$targetLabel' 탭으로 이동했습니다."
                : "$symbol 종목을 '$targetLabel' 탭에 추가했습니다.";
          }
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
      final targetGroup = _targetAddGroup;
      final result = await widget.api.importHoldingsToWatchlist(
        groupId: targetGroup?.id,
      );
      if (!mounted) return;
      final tabSuffix = targetGroup != null ? " ('${targetGroup.name}' 탭)" : '';
      final notice = result.addedCount > 0
          ? '토스 미국 보유 종목 ${result.addedCount}개를 관심 종목$tabSuffix에 추가했습니다.'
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
    final favMap = _favoriteMap;
    final activeGroup = _activeGroup;
    final targetAddGroup = _targetAddGroup;
    final visibleItems = _visibleWatchlist;
    final countMap = _groupCountMap;

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          _loadWatchlist(silent: true, forceRefresh: true),
          _loadAlertStatus(forceRefresh: true),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ChoaLayout.pagePadding,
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
                  if (targetAddGroup != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.folder_outlined,
                          size: 14,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '별(★) 추가 시 저장 탭: ',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          targetAddGroup.name,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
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
                      Builder(
                        builder: (context) {
                          final existing = favMap[item.symbol];
                          final isFav = existing != null || item.isFavorite;
                          final inOtherTab = isFav &&
                              activeGroup != null &&
                              existing != null &&
                              existing.groupId != activeGroup.id;
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              existing?.groupName != null
                                  ? '${item.symbol} · ${item.market} · [${existing!.groupName}]'
                                  : '${item.symbol} · ${item.market}',
                            ),
                            onTap: () => widget.onSelectSymbol(item.symbol),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (inOtherTab)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    onPressed: _busySymbols.contains(item.symbol)
                                        ? null
                                        : () => _toggleFavorite(
                                              symbol: item.symbol,
                                              name: item.name,
                                              market: item.market,
                                              currency: item.currency,
                                              forceGroupId: activeGroup.id,
                                            ),
                                    child: Text(
                                      '이동',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                StarFavoriteButton(
                                  isFavorite: isFav,
                                  busy: _busySymbols.contains(item.symbol),
                                  onPressed: () => _toggleFavorite(
                                    symbol: item.symbol,
                                    name: item.name,
                                    market: item.market,
                                    currency: item.currency,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
                        activeGroup != null
                            ? '${activeGroup.name} (${visibleItems.length})'
                            : '내 관심 종목 (${_watchlist.length})',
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
                onPressed: (_refreshing || _loadingList)
                    ? null
                    : () => _loadWatchlist(silent: true, forceRefresh: true),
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

          // Watchlist sub-tabs bar (전체 + custom tabs + add tab)
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('전체 (${_watchlist.length})'),
                    selected: _activeGroupId == null,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectGroup(null),
                  ),
                ),
                for (final g in _groups)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${g.name} (${countMap[g.id] ?? g.count})'),
                      selected: _activeGroupId == g.id,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _selectGroup(g.id),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('탭 추가'),
                  visualDensity: VisualDensity.compact,
                  onPressed: _groupBusy ? null : _openCreateGroupDialog,
                ),
              ],
            ),
          ),

          // Selected tab management controls (rename / delete)
          if (activeGroup != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '선택 탭: ${activeGroup.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _groupBusy
                      ? null
                      : () => _openRenameGroupDialog(activeGroup),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('이름 수정', style: TextStyle(fontSize: 12)),
                ),
                if (_groups.length > 1)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: cs.error,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _groupBusy
                        ? null
                        : () => _confirmDeleteGroup(activeGroup),
                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                    label: const Text('삭제', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ],

          if (_groupError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: StatusBanner(message: _groupError!, isError: true),
            ),
          if (_groupNotice != null && _groupError == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: StatusBanner(message: _groupNotice!),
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
          else if (visibleItems.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 36,
                  horizontal: 16,
                ),
                child: Text(
                  activeGroup != null
                      ? "'${activeGroup.name}' 탭에 등록된 종목이 없습니다.\n위 검색창에서 종목을 찾아 별(★)을 누르면 이 탭에 추가됩니다."
                      : '아직 등록된 관심 종목이 없습니다.\n위 검색창에서 종목을 찾아 별(★)을 눌러 추가해 보세요.',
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
                  for (int i = 0; i < visibleItems.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    _WatchlistQuoteRow(
                      item: visibleItems[i],
                      groups: _groups,
                      busy: _busySymbols.contains(visibleItems[i].symbol),
                      onTap: () => widget.onSelectSymbol(visibleItems[i].symbol),
                      onToggleFavorite: () => _toggleFavorite(
                        symbol: visibleItems[i].symbol,
                        name: visibleItems[i].name,
                        market: visibleItems[i].market,
                        currency: visibleItems[i].currency,
                      ),
                      onMoveGroup: (groupId) =>
                          _moveItemToGroup(visibleItems[i].symbol, groupId),
                    ),
                  ],
                ],
              ),
            ),

          if (_updatedAt != null && visibleItems.isNotEmpty)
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
    required this.groups,
    required this.busy,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onMoveGroup,
  });

  final WatchlistQuoteItem item;
  final List<WatchlistGroupItem> groups;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final ValueChanged<int> onMoveGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final changeColor = ChoaColors.signColor(
      item.changeAmount,
      theme.brightness,
    );
    final currentGroupId =
        item.groupId ?? (groups.isNotEmpty ? groups.first.id : null);
    final currentGroupName = item.groupName ??
        groups.where((g) => g.id == currentGroupId).firstOrNull?.name;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 12, 12, 12),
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
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.market.isNotEmpty
                              ? '${item.symbol} · ${item.market}'
                              : item.symbol,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (groups.isNotEmpty && currentGroupName != null) ...[
                        const SizedBox(width: 6),
                        PopupMenuButton<int>(
                          enabled: !busy,
                          tooltip: '관심종목 탭 이동',
                          padding: EdgeInsets.zero,
                          onSelected: (nextId) {
                            if (nextId != currentGroupId) {
                              onMoveGroup(nextId);
                            }
                          },
                          itemBuilder: (ctx) => [
                            for (final g in groups)
                              PopupMenuItem<int>(
                                value: g.id,
                                child: Row(
                                  children: [
                                    Icon(
                                      g.id == currentGroupId
                                          ? Icons.check_rounded
                                          : Icons.folder_outlined,
                                      size: 16,
                                      color: g.id == currentGroupId
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(g.name),
                                  ],
                                ),
                              ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest
                                  .withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  currentGroupName,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (groups.length > 1)
                                  Icon(
                                    Icons.arrow_drop_down_rounded,
                                    size: 14,
                                    color: cs.onSurfaceVariant,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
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
                    '기준 대비 없음',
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

class _WatchlistGroupNameDialog extends StatefulWidget {
  const _WatchlistGroupNameDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
    this.initialValue = '',
  });

  final String title;
  final String hintText;
  final String confirmLabel;
  final String initialValue;

  @override
  State<_WatchlistGroupNameDialog> createState() =>
      _WatchlistGroupNameDialogState();
}

class _WatchlistGroupNameDialogState extends State<_WatchlistGroupNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: widget.hintText),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
