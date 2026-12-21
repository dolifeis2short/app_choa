import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../models/doc_models.dart';
import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../services/doc_share_bridge.dart';
import '../services/health_connect_bridge.dart';
import '../widgets/common_widgets.dart';
import '../widgets/doc_category_manager_sheet.dart';
import 'chart_tab.dart';
import 'doc_editor_tab.dart';
import 'doc_explore_tab.dart';
import 'doc_feed_tab.dart';
import 'doc_vault_tab.dart';
import 'etf_tab.dart';
import 'fin_assets_tab.dart';
import 'fin_fixed_tab.dart';
import 'fin_summary_tab.dart';
import 'fin_transactions_tab.dart';
import 'fin_upload_rules_tab.dart';
import 'home_tab.dart';
import 'market_map_tab.dart';
import 'me_home_tab.dart';
import 'orderbook_tab.dart';
import 'portfolio_tab.dart';
import 'service_webview_tab.dart';
import 'watchlist_tab.dart';
import 'work_detail_tabs.dart';
import 'work_home_tab.dart';

enum ChoaService {
  home,
  stock,
  fin,
  doc,
  work,
  me,
}

/// Unified choa.info 100% Native main shell with top service switcher (Home / Stock / Fin / Doc / Work)
/// and Galaxy S24 thumb-friendly native bottom NavigationBar for Stock (6 tabs), Fin (5 tabs), Doc (4 tabs), & Work (6 tabs).
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({
    super.key,
    required this.api,
    required this.session,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onLoggedOut,
    this.onUnauthorized,
    this.serviceWebViewBuilder,
  });

  final ChoaApiClient api;
  final UserSessionInfo session;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onLoggedOut;
  final VoidCallback? onUnauthorized;
  final ServiceWebViewOverrideBuilder? serviceWebViewBuilder;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  final _docShareBridge = DocShareBridge();
  final _healthConnectBridge = const HealthConnectBridge();
  ChoaService _service = ChoaService.home;
  int _stockTabIndex = 0;
  int _finTabIndex = 0;
  int _docTabIndex = 0;
  int _workTabIndex = 0;
  String? _workMapsPrefillDestination;
  String? _finSelectedMonth;
  String? _finDefaultMonth;
  String? _finFilterCategory;
  String? _finFilterMethod;
  List<FinMonthOption> _finMonths = const [];
  List<String> _finPaymentMethods = const [];
  List<String> _finCategories = kFinDefaultCategories;
  int _finAlertCount = 0;
  bool _finHasExceededAlert = false;
  FinTransactionsViewMode _finTransactionsViewMode =
      FinTransactionsViewMode.list;
  int _finRefreshToken = 0;
  String _docSelectedCategory = '전체';
  String _docSelectedTag = '';
  List<String> _docCategories = kDocDefaultCategories;
  DocPostItem? _docEditingPost;
  SharedDocDraft? _pendingDocShare;
  int _docRefreshToken = 0;
  String _activeSymbol = 'AAPL';
  UserProfile? _profile;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _docShareBridge.setShareListener(_handleIncomingDocShare);
    _checkPendingDocShare();
    _bootstrapHealthAutoSync();
  }

  Future<void> _bootstrapHealthAutoSync() async {
    try {
      await widget.api.init();
      final status = await _healthConnectBridge.getStatus();
      if (!status.isAvailable || !status.hasPermissions) return;
      final state = await _healthConnectBridge.configureAutoSync(
        endpointUrl: '${widget.api.meBaseUrl}/api/me/health/sync',
        sessionToken: widget.api.sessionToken,
      );
      if (state.enabled && (widget.api.sessionToken?.isNotEmpty ?? false)) {
        await _healthConnectBridge.syncNow(days: 7);
      }
    } catch (_) {
      // Non-Android / test environment or network unavailable
    }
  }

  @override
  void dispose() {
    _docShareBridge.setShareListener(null);
    super.dispose();
  }

  Future<void> _checkPendingDocShare() async {
    final pending = await _docShareBridge.consumePendingShare();
    if (pending != null && mounted) {
      _handleIncomingDocShare(pending);
    }
  }

  void _handleIncomingDocShare(SharedDocDraft draft) {
    if (!mounted) return;
    setState(() {
      _service = ChoaService.doc;
      _docTabIndex = 2;
      _docEditingPost = null;
      _pendingDocShare = draft;
    });
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await widget.api.getProfile();
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      // ignore
    }
  }

  void _selectService(ChoaService service) {
    if (_service == service) return;
    setState(() => _service = service);
  }

  void _openChartForSymbol(String symbol) {
    final normalized = symbol.trim().toUpperCase();
    if (normalized.isEmpty) return;
    setState(() {
      _service = ChoaService.stock;
      _activeSymbol = normalized;
      _stockTabIndex = 3;
    });
  }

  Future<void> _clearWebViewCookies() async {
    if (widget.serviceWebViewBuilder != null) return;
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {
      // Ignore in non-WebView environments/tests.
    }
  }

  Future<void> _handleLogout() async {
    await widget.api.logout();
    await _clearWebViewCookies();
    if (mounted) {
      widget.onLoggedOut();
    }
  }

  void _openProfileSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => ProfileBottomSheet(
        session: widget.session,
        profile: _profile,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
        onLogout: _handleLogout,
      ),
    );
  }

  void _openFinTransactions({
    String? category,
    String? method,
    FinTransactionsViewMode viewMode = FinTransactionsViewMode.list,
  }) {
    setState(() {
      _service = ChoaService.fin;
      _finFilterCategory = category;
      _finFilterMethod = method;
      _finTransactionsViewMode = viewMode;
      _finTabIndex = 1;
    });
  }

  void _bumpFinRefresh() {
    setState(() => _finRefreshToken += 1);
  }

  void _bumpDocRefresh() {
    setState(() => _docRefreshToken += 1);
  }

  void _handleDocCategoriesUpdated(List<String> cats) {
    if (cats.isEmpty) return;
    if (cats.length == _docCategories.length &&
        cats.indexed.every((e) => _docCategories[e.$1] == e.$2)) {
      return;
    }
    setState(() => _docCategories = cats);
  }

  void _handleDocCategoriesManaged(DocCategoryManagerResult result) {
    setState(() {
      if (result.latestCategories.isNotEmpty) {
        _docCategories = result.latestCategories;
      }
      _docSelectedCategory =
          result.resolveSelectedCategory(_docSelectedCategory);
      _docRefreshToken += 1;
    });
  }

  void _openDocEditor(DocPostItem post) {
    setState(() {
      _service = ChoaService.doc;
      _docEditingPost = post;
      _docTabIndex = 2;
    });
  }

  Future<void> _handleBackPress() async {
    if (_service == ChoaService.fin) {
      if (_finTabIndex != 0) {
        setState(() => _finTabIndex = 0);
        return;
      }
      setState(() => _service = ChoaService.home);
      return;
    }

    if (_service == ChoaService.doc) {
      if (_docTabIndex != 0) {
        setState(() => _docTabIndex = 0);
        return;
      }
      setState(() => _service = ChoaService.home);
      return;
    }

    if (_service == ChoaService.work) {
      if (_workTabIndex != 0) {
        setState(() => _workTabIndex = 0);
        return;
      }
      setState(() => _service = ChoaService.home);
      return;
    }

    if (_service == ChoaService.me) {
      setState(() => _service = ChoaService.home);
      return;
    }

    if (_service == ChoaService.stock) {
      if (_stockTabIndex != 0) {
        setState(() => _stockTabIndex = 0);
        return;
      }
      setState(() => _service = ChoaService.home);
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
      _lastBackPressedAt = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('뒤로 버튼을 한 번 더 누르면 앱이 종료됩니다.'),
            duration: Duration(seconds: 2),
          ),
        );
      return;
    }
    await SystemNavigator.pop();
  }

  String _activeHostLabel() {
    return switch (_service) {
      ChoaService.home => 'choa.info',
      ChoaService.stock => 'stock.choa.info',
      ChoaService.fin => 'fin.choa.info',
      ChoaService.doc => 'doc.choa.info',
      ChoaService.work => 'work.choa.info',
      ChoaService.me => 'me.choa.info',
    };
  }

  Color _serviceAccentColor(ColorScheme cs) {
    return switch (_service) {
      ChoaService.home => cs.primary,
      ChoaService.stock => const Color(0xFF2563EB),
      ChoaService.fin => const Color(0xFF16A34A),
      ChoaService.doc => const Color(0xFF7C3AED),
      ChoaService.work => const Color(0xFFD97706),
      ChoaService.me => const Color(0xFFE11D48),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = _serviceAccentColor(cs);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleBackPress();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 54,
          titleSpacing: 10,
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset(
                  'assets/images/choa_app_icon.png',
                  width: 24,
                  height: 24,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                AppConfig.appTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  AppConfig.appVersionLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _activeHostLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: '계정 및 설정',
              onPressed: _openProfileSheet,
              icon: CircleAvatar(
                radius: 16,
                backgroundColor: cs.primaryContainer,
                child: Text(
                  (widget.session.displayName.isNotEmpty
                          ? widget.session.displayName[0]
                          : 'C')
                      .toUpperCase(),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(50),
            child: _TopServiceSwitcherBar(
              selected: _service,
              onSelected: _selectService,
              finAlertCount: _finAlertCount,
              finHasExceededAlert: _finHasExceededAlert,
            ),
          ),
        ),
        body: IndexedStack(
          index: _service.index,
          children: [
            HomeTab(
              api: widget.api,
              isActive: _service == ChoaService.home,
            ),
            IndexedStack(
              index: _stockTabIndex,
              children: [
                PortfolioTab(
                  api: widget.api,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 0,
                  onSelectSymbol: _openChartForSymbol,
                ),
                WatchlistTab(
                  api: widget.api,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 1,
                  onSelectSymbol: _openChartForSymbol,
                ),
                EtfTab(
                  api: widget.api,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 2,
                  onSelectSymbol: _openChartForSymbol,
                ),
                ChartTab(
                  api: widget.api,
                  symbol: _activeSymbol,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 3,
                  onSymbolChanged: (sym) =>
                      setState(() => _activeSymbol = sym),
                ),
                OrderbookTab(
                  api: widget.api,
                  symbol: _activeSymbol,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 4,
                  onSymbolChanged: (sym) =>
                      setState(() => _activeSymbol = sym),
                  onOpenChart: _openChartForSymbol,
                ),
                MarketMapTab(
                  api: widget.api,
                  isActive:
                      _service == ChoaService.stock && _stockTabIndex == 5,
                  onSelectSymbol: _openChartForSymbol,
                ),
              ],
            ),
            IndexedStack(
              index: _finTabIndex,
              children: [
                FinSummaryTab(
                  api: widget.api,
                  isActive: _service == ChoaService.fin && _finTabIndex == 0,
                  selectedMonth: _finSelectedMonth,
                  refreshToken: _finRefreshToken,
                  onMonthChanged: (m) =>
                      setState(() => _finSelectedMonth = m),
                  onFilterTransactions: _openFinTransactions,
                  onOpenCalendar: () => _openFinTransactions(
                    viewMode: FinTransactionsViewMode.calendar,
                  ),
                  onOpenAssets: () => setState(() => _finTabIndex = 3),
                  onOpenUpload: () => setState(() => _finTabIndex = 4),
                  onDataMutated: _bumpFinRefresh,
                  onDashboardLoaded: (dash) {
                    setState(() {
                      _finMonths = dash.months;
                      _finPaymentMethods = dash.allPaymentMethodNames;
                      _finDefaultMonth = dash.month;
                      _finAlertCount = dash.month == 'ALL'
                          ? 0
                          : dash.budgetAlerts.length;
                      _finHasExceededAlert = dash.month != 'ALL' &&
                          dash.budgetAlerts.any((a) => a.isExceeded);
                      if (dash.availableCategories.isNotEmpty) {
                        _finCategories = dash.availableCategories;
                      }
                    });
                  },
                ),
                FinTransactionsTab(
                  api: widget.api,
                  isActive: _service == ChoaService.fin && _finTabIndex == 1,
                  selectedMonth: _finSelectedMonth ?? _finDefaultMonth,
                  initialCategory: _finFilterCategory,
                  initialMethod: _finFilterMethod,
                  refreshToken: _finRefreshToken,
                  availableMonths: _finMonths,
                  availableMethods: _finPaymentMethods,
                  availableCategories: _finCategories,
                  onCategoriesChanged: (cats) {
                    if (cats.isNotEmpty) {
                      setState(() => _finCategories = cats);
                    }
                  },
                  viewMode: _finTransactionsViewMode,
                  onViewModeChanged: (mode) =>
                      setState(() => _finTransactionsViewMode = mode),
                  onMonthChanged: (m) =>
                      setState(() => _finSelectedMonth = m),
                  onClearExternalFilters: () => setState(() {
                    _finFilterCategory = null;
                    _finFilterMethod = null;
                  }),
                  onDataMutated: _bumpFinRefresh,
                ),
                FinFixedTab(
                  api: widget.api,
                  isActive: _service == ChoaService.fin && _finTabIndex == 2,
                  selectedMonth: _finSelectedMonth ?? _finDefaultMonth,
                  refreshToken: _finRefreshToken,
                  onMonthChanged: (m) =>
                      setState(() => _finSelectedMonth = m),
                  onDataMutated: _bumpFinRefresh,
                ),
                FinAssetsTab(
                  api: widget.api,
                  isActive: _service == ChoaService.fin && _finTabIndex == 3,
                  refreshToken: _finRefreshToken,
                  onOpenUpload: () => setState(() => _finTabIndex = 4),
                  onDataMutated: _bumpFinRefresh,
                ),
                FinUploadRulesTab(
                  api: widget.api,
                  isActive: _service == ChoaService.fin && _finTabIndex == 4,
                  refreshToken: _finRefreshToken,
                  availableCategories: _finCategories,
                  onDataMutated: _bumpFinRefresh,
                ),
              ],
            ),
            IndexedStack(
              index: _docTabIndex,
              children: [
                DocFeedTab(
                  api: widget.api,
                  isActive: _service == ChoaService.doc && _docTabIndex == 0,
                  refreshToken: _docRefreshToken,
                  selectedCategory: _docSelectedCategory,
                  selectedTag: _docSelectedTag,
                  onCategoryChanged: (cat) => setState(() {
                    _docSelectedCategory = cat;
                  }),
                  onClearTag: () => setState(() => _docSelectedTag = ''),
                  onNewPost: () => setState(() {
                    _docEditingPost = null;
                    _docTabIndex = 2;
                  }),
                  onEditPost: _openDocEditor,
                  onDataMutated: _bumpDocRefresh,
                  onCategoriesUpdated: _handleDocCategoriesUpdated,
                  onCategoriesManaged: _handleDocCategoriesManaged,
                ),
                DocExploreTab(
                  api: widget.api,
                  isActive: _service == ChoaService.doc && _docTabIndex == 1,
                  refreshToken: _docRefreshToken,
                  onSelectCategory: (cat) => setState(() {
                    _docSelectedCategory = cat;
                    _docSelectedTag = '';
                    _docTabIndex = 0;
                  }),
                  onSelectTag: (tag) => setState(() {
                    _docSelectedTag = tag;
                    _docSelectedCategory = '전체';
                    _docTabIndex = 0;
                  }),
                  onDataMutated: _bumpDocRefresh,
                  onCategoriesUpdated: _handleDocCategoriesUpdated,
                  onCategoriesManaged: _handleDocCategoriesManaged,
                ),
                DocEditorTab(
                  api: widget.api,
                  editingPost: _docEditingPost,
                  incomingShare: _pendingDocShare,
                  availableCategories: _docCategories,
                  onCategoriesManaged: _handleDocCategoriesManaged,
                  onShareConsumed: () =>
                      setState(() => _pendingDocShare = null),
                  onSaved: () => setState(() {
                    _docEditingPost = null;
                    _pendingDocShare = null;
                    _docRefreshToken += 1;
                    _docTabIndex = 0;
                  }),
                  onCancelEdit: () => setState(() => _docEditingPost = null),
                ),
                DocVaultTab(
                  api: widget.api,
                  isActive: _service == ChoaService.doc && _docTabIndex == 3,
                  refreshToken: _docRefreshToken,
                  onEditPost: _openDocEditor,
                  onDataMutated: _bumpDocRefresh,
                ),
              ],
            ),
            IndexedStack(
              index: _workTabIndex,
              children: [
                WorkHomeTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 0,
                  onSelectWorkTab: (idx) => setState(() => _workTabIndex = idx),
                ),
                WorkCalendarTodoTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 1,
                  onOpenLocationInMaps: (loc) => setState(() {
                    _workMapsPrefillDestination = loc;
                    _workTabIndex = 5;
                  }),
                ),
                WorkGmailTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 2,
                ),
                WorkDriveTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 3,
                ),
                WorkYouTubeTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 4,
                ),
                WorkMapsTab(
                  api: widget.api,
                  isActive: _service == ChoaService.work && _workTabIndex == 5,
                  prefillDestination: _workMapsPrefillDestination,
                  onPrefillConsumed: () =>
                      setState(() => _workMapsPrefillDestination = null),
                ),
              ],
            ),
            MeHomeTab(
              api: widget.api,
              isActive: _service == ChoaService.me,
            ),
          ],
        ),
        bottomNavigationBar:
            _service == ChoaService.home || _service == ChoaService.me
                ? null
                : NavigationBarTheme(
                data: theme.navigationBarTheme.copyWith(
                  indicatorColor: accent.withValues(alpha: 0.14),
                  iconTheme: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return IconThemeData(
                      size: 25,
                      color: selected ? accent : cs.onSurfaceVariant,
                    );
                  }),
                  labelTextStyle: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return TextStyle(
                      fontSize: _service == ChoaService.stock ||
                              _service == ChoaService.work
                          ? 11.0
                          : 12.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? accent : cs.onSurfaceVariant,
                    );
                  }),
                ),
                child: _service == ChoaService.stock
                    ? NavigationBar(
                        selectedIndex: _stockTabIndex,
                        onDestinationSelected: (idx) =>
                            setState(() => _stockTabIndex = idx),
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(Icons.account_balance_wallet_outlined),
                            selectedIcon:
                                Icon(Icons.account_balance_wallet_rounded),
                            label: '내 잔고',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.star_outline_rounded),
                            selectedIcon: Icon(Icons.star_rounded),
                            label: '관심 종목',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.layers_outlined),
                            selectedIcon: Icon(Icons.layers_rounded),
                            label: '미국 ETF',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.candlestick_chart_outlined),
                            selectedIcon: Icon(Icons.candlestick_chart_rounded),
                            label: '차트',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.swap_vert_rounded),
                            selectedIcon: Icon(Icons.swap_vert_circle_rounded),
                            label: '호가',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.grid_view_outlined),
                            selectedIcon: Icon(Icons.grid_view_rounded),
                            label: '맵',
                          ),
                        ],
                      )
                    : _service == ChoaService.fin
                        ? NavigationBar(
                            selectedIndex: _finTabIndex,
                            onDestinationSelected: (idx) =>
                                setState(() => _finTabIndex = idx),
                            destinations: [
                              NavigationDestination(
                                icon: Badge.count(
                                  count: _finAlertCount,
                                  isLabelVisible: _finAlertCount > 0,
                                  backgroundColor: _finHasExceededAlert
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD97706),
                                  child: const Icon(
                                    Icons.pie_chart_outline_rounded,
                                  ),
                                ),
                                selectedIcon: Badge.count(
                                  count: _finAlertCount,
                                  isLabelVisible: _finAlertCount > 0,
                                  backgroundColor: _finHasExceededAlert
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD97706),
                                  child: const Icon(Icons.pie_chart_rounded),
                                ),
                                label: '요약',
                              ),
                              const NavigationDestination(
                                icon: Icon(Icons.receipt_long_outlined),
                                selectedIcon: Icon(Icons.receipt_long_rounded),
                                label: '내역',
                              ),
                              const NavigationDestination(
                                icon: Icon(Icons.event_repeat_outlined),
                                selectedIcon: Icon(Icons.event_repeat_rounded),
                                label: '고정비',
                              ),
                              const NavigationDestination(
                                icon: Icon(Icons.account_balance_outlined),
                                selectedIcon:
                                    Icon(Icons.account_balance_rounded),
                                label: '자산·대출',
                              ),
                              const NavigationDestination(
                                icon: Icon(Icons.upload_file_outlined),
                                selectedIcon: Icon(Icons.upload_file_rounded),
                                label: '업로드',
                              ),
                            ],
                          )
                        : _service == ChoaService.doc
                            ? NavigationBar(
                                selectedIndex: _docTabIndex,
                                onDestinationSelected: (idx) =>
                                    setState(() => _docTabIndex = idx),
                                destinations: const [
                                  NavigationDestination(
                                    icon: Icon(Icons.article_outlined),
                                    selectedIcon: Icon(Icons.article_rounded),
                                    label: '피드',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.folder_outlined),
                                    selectedIcon: Icon(Icons.folder_rounded),
                                    label: '탐색',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.edit_note_outlined),
                                    selectedIcon: Icon(Icons.edit_note_rounded),
                                    label: '글쓰기',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.bookmarks_outlined),
                                    selectedIcon: Icon(Icons.bookmarks_rounded),
                                    label: '보관함',
                                  ),
                                ],
                              )
                            : NavigationBar(
                                selectedIndex: _workTabIndex,
                                onDestinationSelected: (idx) =>
                                    setState(() => _workTabIndex = idx),
                                destinations: const [
                                  NavigationDestination(
                                    icon: Icon(Icons.dashboard_outlined),
                                    selectedIcon: Icon(Icons.dashboard_rounded),
                                    label: '요약',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.calendar_month_outlined),
                                    selectedIcon:
                                        Icon(Icons.calendar_month_rounded),
                                    label: '일정·할일',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.mail_outline_rounded),
                                    selectedIcon: Icon(Icons.mail_rounded),
                                    label: '메일',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.folder_outlined),
                                    selectedIcon: Icon(Icons.folder_rounded),
                                    label: '드라이브',
                                  ),
                                  NavigationDestination(
                                    icon:
                                        Icon(Icons.play_circle_outline_rounded),
                                    selectedIcon:
                                        Icon(Icons.play_circle_rounded),
                                    label: '유튜브',
                                  ),
                                  NavigationDestination(
                                    icon: Icon(Icons.map_outlined),
                                    selectedIcon: Icon(Icons.map_rounded),
                                    label: '지도',
                                  ),
                                ],
                              ),
              ),
      ),
    );
  }
}

class _TopServiceSwitcherBar extends StatelessWidget {
  const _TopServiceSwitcherBar({
    required this.selected,
    required this.onSelected,
    this.finAlertCount = 0,
    this.finHasExceededAlert = false,
  });

  final ChoaService selected;
  final ValueChanged<ChoaService> onSelected;
  final int finAlertCount;
  final bool finHasExceededAlert;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    const items = [
      (
        service: ChoaService.home,
        label: '홈',
        icon: Icons.home_rounded,
        accent: Color(0xFF0F766E),
      ),
      (
        service: ChoaService.stock,
        label: 'Stock',
        icon: Icons.show_chart_rounded,
        accent: Color(0xFF2563EB),
      ),
      (
        service: ChoaService.fin,
        label: 'Fin',
        icon: Icons.account_balance_rounded,
        accent: Color(0xFF16A34A),
      ),
      (
        service: ChoaService.doc,
        label: 'Doc',
        icon: Icons.menu_book_rounded,
        accent: Color(0xFF7C3AED),
      ),
      (
        service: ChoaService.work,
        label: 'Work',
        icon: Icons.work_outline_rounded,
        accent: Color(0xFFD97706),
      ),
      (
        service: ChoaService.me,
        label: 'Me',
        icon: Icons.favorite_rounded,
        accent: Color(0xFFE11D48),
      ),
    ];

    return Container(
      height: 50,
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: _ServiceTabPill(
                label: items[i].label,
                icon: items[i].icon,
                accent: items[i].accent,
                selected: selected == items[i].service,
                badgeCount:
                    items[i].service == ChoaService.fin ? finAlertCount : 0,
                badgeIsCritical: items[i].service == ChoaService.fin &&
                    finHasExceededAlert,
                onTap: () => onSelected(items[i].service),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ServiceTabPill extends StatelessWidget {
  const _ServiceTabPill({
    required this.label,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
    this.badgeIsCritical = false,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;
  final bool badgeIsCritical;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected
        ? accent.withValues(alpha: 0.14)
        : cs.surfaceContainerHighest.withValues(alpha: 0.45);
    final fg = selected ? accent : cs.onSurfaceVariant;
    final badgeColor = badgeIsCritical
        ? const Color(0xFFDC2626)
        : const Color(0xFFD97706);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.48)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13.5, color: fg),
              const SizedBox(width: 2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4.5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeCount > 9 ? '9+' : '$badgeCount',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.1,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
