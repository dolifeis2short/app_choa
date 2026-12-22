import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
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

  List<_ForuiSubTabItem> _activeSubTabs() {
    return switch (_service) {
      ChoaService.stock => const [
          _ForuiSubTabItem(label: '내 잔고', icon: FLucideIcons.wallet),
          _ForuiSubTabItem(label: '관심 종목', icon: FLucideIcons.star),
          _ForuiSubTabItem(label: '미국 ETF', icon: FLucideIcons.layers),
          _ForuiSubTabItem(label: '차트', icon: FLucideIcons.chartCandlestick),
          _ForuiSubTabItem(label: '호가', icon: FLucideIcons.arrowUpDown),
          _ForuiSubTabItem(label: '맵', icon: FLucideIcons.layoutGrid),
        ],
      ChoaService.fin => [
          _ForuiSubTabItem(
            label: '요약',
            icon: FLucideIcons.chartPie,
            badgeCount: _finAlertCount,
            badgeIsCritical: _finHasExceededAlert,
          ),
          const _ForuiSubTabItem(label: '내역', icon: FLucideIcons.receiptText),
          const _ForuiSubTabItem(label: '고정비', icon: FLucideIcons.repeat),
          const _ForuiSubTabItem(label: '자산·대출', icon: FLucideIcons.landmark),
          const _ForuiSubTabItem(label: '업로드', icon: FLucideIcons.upload),
        ],
      ChoaService.doc => const [
          _ForuiSubTabItem(label: '피드', icon: FLucideIcons.fileText),
          _ForuiSubTabItem(label: '탐색', icon: FLucideIcons.folder),
          _ForuiSubTabItem(label: '글쓰기', icon: FLucideIcons.squarePen),
          _ForuiSubTabItem(label: '보관함', icon: FLucideIcons.bookmark),
        ],
      ChoaService.work => const [
          _ForuiSubTabItem(label: '요약', icon: FLucideIcons.layoutDashboard),
          _ForuiSubTabItem(label: '일정·할일', icon: FLucideIcons.calendar),
          _ForuiSubTabItem(label: '메일', icon: FLucideIcons.mail),
          _ForuiSubTabItem(label: '드라이브', icon: FLucideIcons.folder),
          _ForuiSubTabItem(label: '유튜브', icon: FLucideIcons.play),
          _ForuiSubTabItem(label: '지도', icon: FLucideIcons.mapPin),
        ],
      ChoaService.home || ChoaService.me => const [],
    };
  }

  int _activeSubTabIndex() {
    return switch (_service) {
      ChoaService.stock => _stockTabIndex,
      ChoaService.fin => _finTabIndex,
      ChoaService.doc => _docTabIndex,
      ChoaService.work => _workTabIndex,
      ChoaService.home || ChoaService.me => 0,
    };
  }

  void _selectSubTab(int idx) {
    setState(() {
      switch (_service) {
        case ChoaService.stock:
          _stockTabIndex = idx;
        case ChoaService.fin:
          _finTabIndex = idx;
        case ChoaService.doc:
          _docTabIndex = idx;
        case ChoaService.work:
          _workTabIndex = idx;
        case ChoaService.home || ChoaService.me:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fTheme = context.theme;
    final fColors = fTheme.colors;
    final subTabs = _activeSubTabs();
    final initialChar = (widget.session.displayName.isNotEmpty
            ? widget.session.displayName[0]
            : 'C')
        .toUpperCase();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleBackPress();
      },
      child: Scaffold(
        backgroundColor: fColors.background,
        body: Column(
          children: [
            // Forui Header + Forui Top Sub-Tab Bar
            DecoratedBox(
              decoration: BoxDecoration(
                color: fColors.background,
                border: Border(
                  bottom: BorderSide(color: fColors.border, width: 1),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FHeader(
                    key: const ValueKey<String>('choa_top_header'),
                    style: .delta(
                      padding: .value(const EdgeInsets.fromLTRB(14, 8, 12, 8)),
                    ),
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
                        const SizedBox(width: 7),
                        Text(
                          AppConfig.appTitle,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.25,
                            color: fColors.foreground,
                          ),
                        ),
                        const SizedBox(width: 6),
                        FBadge(
                          variant: .secondary,
                          style: .delta(
                            padding: .value(
                              const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                            ),
                            labelTextStyle: .value(
                              TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: fColors.mutedForeground,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          child: Text(AppConfig.appVersionLabel),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: FBadge(
                            variant: .outline,
                            style: .delta(
                              padding: .value(
                                const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                              ),
                              labelTextStyle: .value(
                                TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: fColors.primary,
                                ),
                              ),
                            ),
                            child: Text(
                              _activeHostLabel(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    suffixes: [
                      FButton.icon(
                        key: const ValueKey<String>('choa_profile_btn'),
                        variant: .outline,
                        size: .sm,
                        semanticsLabel: '계정 및 설정',
                        onPress: _openProfileSheet,
                        child: Text(
                          initialChar,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: fColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (subTabs.isNotEmpty)
                    _ForuiTopSubTabBar(
                      key: const ValueKey<String>('choa_top_sub_tabs'),
                      items: subTabs,
                      selectedIndex: _activeSubTabIndex(),
                      onSelected: _selectSubTab,
                    ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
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
            ),
          ],
        ),
        bottomNavigationBar: FBottomNavigationBar(
          key: const ValueKey<String>('choa_bottom_nav'),
          index: _service.index,
          onChange: (idx) => _selectService(ChoaService.values[idx]),
          safeAreaBottom: true,
          style: .delta(
            padding: .value(const EdgeInsets.fromLTRB(4, 6, 4, 4)),
            decoration: .value(
              BoxDecoration(
                color: fColors.card,
                border: Border(
                  top: BorderSide(color: fColors.border, width: 1),
                ),
              ),
            ),
            itemStyle: .delta(
              padding: .value(
                const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              ),
              spacing: 3,
            ),
          ),
          children: [
            const FBottomNavigationBarItem(
              icon: Icon(FLucideIcons.house, size: 20),
              label: Text('홈'),
            ),
            const FBottomNavigationBarItem(
              icon: Icon(FLucideIcons.trendingUp, size: 20),
              label: Text('Stock'),
            ),
            FBottomNavigationBarItem(
              icon: _finAlertCount > 0
                  ? Badge.count(
                      count: _finAlertCount,
                      backgroundColor: _finHasExceededAlert
                          ? const Color(0xFFDC2626)
                          : const Color(0xFFD97706),
                      child: const Icon(FLucideIcons.wallet, size: 20),
                    )
                  : const Icon(FLucideIcons.wallet, size: 20),
              label: const Text('Fin'),
            ),
            const FBottomNavigationBarItem(
              icon: Icon(FLucideIcons.bookOpen, size: 20),
              label: Text('Doc'),
            ),
            const FBottomNavigationBarItem(
              icon: Icon(FLucideIcons.briefcase, size: 20),
              label: Text('Work'),
            ),
            const FBottomNavigationBarItem(
              icon: Icon(FLucideIcons.heartPulse, size: 20),
              label: Text('Me'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ForuiSubTabItem {
  const _ForuiSubTabItem({
    required this.label,
    required this.icon,
    this.badgeCount = 0,
    this.badgeIsCritical = false,
  });

  final String label;
  final IconData icon;
  final int badgeCount;
  final bool badgeIsCritical;
}

/// Forui / shadcn-style top segmented sub-tab bar positioned under FHeader.
class _ForuiTopSubTabBar extends StatelessWidget {
  const _ForuiTopSubTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<_ForuiSubTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final fColors = context.theme.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: fColors.muted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: fColors.border, width: 1),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 2),
                _ForuiSubTabPill(
                  item: items[i],
                  selected: i == selectedIndex,
                  onTap: () => onSelected(i),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ForuiSubTabPill extends StatelessWidget {
  const _ForuiSubTabPill({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _ForuiSubTabItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fColors = context.theme.colors;
    final badgeColor = item.badgeIsCritical
        ? const Color(0xFFDC2626)
        : const Color(0xFFD97706);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? fColors.card : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: selected ? fColors.border : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              item.icon,
              size: 14.5,
              color: selected ? fColors.primary : fColors.mutedForeground,
            ),
            const SizedBox(width: 5),
            Text(
              item.label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? fColors.foreground : fColors.mutedForeground,
              ),
            ),
            if (item.badgeCount > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  item.badgeCount > 9 ? '9+' : '${item.badgeCount}',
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
    );
  }
}
