import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../models/doc_models.dart';
import '../models/fin_models.dart';
import '../services/choa_api_client.dart';
import '../services/doc_share_bridge.dart';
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
  final Set<ChoaService> _visitedServices = {ChoaService.home};
  final ValueNotifier<UserProfile?> _profileNotifier =
      ValueNotifier<UserProfile?>(null);
  bool _loadingProfile = false;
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
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _docShareBridge.setShareListener(_handleIncomingDocShare);
    _checkPendingDocShare();
  }

  @override
  void dispose() {
    _docShareBridge.setShareListener(null);
    _profileNotifier.dispose();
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
      _visitedServices.add(ChoaService.doc);
      _service = ChoaService.doc;
      _docTabIndex = 2;
      _docEditingPost = null;
      _pendingDocShare = draft;
    });
  }

  Future<void> _loadProfile() async {
    if (_loadingProfile) return;
    _loadingProfile = true;
    try {
      final profile = await widget.api.getProfile();
      if (mounted) _profileNotifier.value = profile;
    } catch (_) {
      // ignore
    } finally {
      _loadingProfile = false;
    }
  }

  void _selectService(ChoaService service) {
    if (_service == service) return;
    setState(() {
      _visitedServices.add(service);
      _service = service;
    });
  }

  void _openChartForSymbol(String symbol) {
    final normalized = symbol.trim().toUpperCase();
    if (normalized.isEmpty) return;
    setState(() {
      _visitedServices.add(ChoaService.stock);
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
    if (_profileNotifier.value == null) {
      _loadProfile();
    }
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => ValueListenableBuilder<UserProfile?>(
        valueListenable: _profileNotifier,
        builder: (_, profile, _) => ProfileBottomSheet(
          session: widget.session,
          profile: profile,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onLogout: _handleLogout,
        ),
      ),
    );
  }

  void _openFinTransactions({
    String? category,
    String? method,
    FinTransactionsViewMode viewMode = FinTransactionsViewMode.list,
  }) {
    setState(() {
      _visitedServices.add(ChoaService.fin);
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
      _visitedServices.add(ChoaService.doc);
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

  List<_MaterialSubTabItem> _activeSubTabs() {
    return switch (_service) {
      ChoaService.stock => const [
          _MaterialSubTabItem(
            label: '내 잔고',
            icon: Icons.account_balance_wallet_outlined,
            selectedIcon: Icons.account_balance_wallet_rounded,
          ),
          _MaterialSubTabItem(
            label: '관심 종목',
            icon: Icons.star_outline_rounded,
            selectedIcon: Icons.star_rounded,
          ),
          _MaterialSubTabItem(
            label: '미국 ETF',
            icon: Icons.layers_outlined,
            selectedIcon: Icons.layers_rounded,
          ),
          _MaterialSubTabItem(
            label: '차트',
            icon: Icons.candlestick_chart_outlined,
            selectedIcon: Icons.candlestick_chart_rounded,
          ),
          _MaterialSubTabItem(
            label: '호가',
            icon: Icons.swap_vert_rounded,
            selectedIcon: Icons.swap_vert_rounded,
          ),
          _MaterialSubTabItem(
            label: '맵',
            icon: Icons.grid_view_outlined,
            selectedIcon: Icons.grid_view_rounded,
          ),
        ],
      ChoaService.fin => [
          _MaterialSubTabItem(
            label: '요약',
            icon: Icons.pie_chart_outline_rounded,
            selectedIcon: Icons.pie_chart_rounded,
            badgeCount: _finAlertCount,
            badgeIsCritical: _finHasExceededAlert,
          ),
          const _MaterialSubTabItem(
            label: '내역',
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long_rounded,
          ),
          const _MaterialSubTabItem(
            label: '고정비',
            icon: Icons.repeat_rounded,
            selectedIcon: Icons.repeat_rounded,
          ),
          const _MaterialSubTabItem(
            label: '자산·대출',
            icon: Icons.account_balance_outlined,
            selectedIcon: Icons.account_balance_rounded,
          ),
          const _MaterialSubTabItem(
            label: '업로드',
            icon: Icons.upload_file_outlined,
            selectedIcon: Icons.upload_file_rounded,
          ),
        ],
      ChoaService.doc => const [
          _MaterialSubTabItem(
            label: '피드',
            icon: Icons.article_outlined,
            selectedIcon: Icons.article_rounded,
          ),
          _MaterialSubTabItem(
            label: '탐색',
            icon: Icons.folder_outlined,
            selectedIcon: Icons.folder_rounded,
          ),
          _MaterialSubTabItem(
            label: '글쓰기',
            icon: Icons.edit_note_rounded,
            selectedIcon: Icons.edit_note_rounded,
          ),
          _MaterialSubTabItem(
            label: '보관함',
            icon: Icons.bookmarks_outlined,
            selectedIcon: Icons.bookmarks_rounded,
          ),
        ],
      ChoaService.work => const [
          _MaterialSubTabItem(
            label: '요약',
            icon: Icons.dashboard_outlined,
            selectedIcon: Icons.dashboard_rounded,
          ),
          _MaterialSubTabItem(
            label: '일정·할일',
            icon: Icons.event_note_outlined,
            selectedIcon: Icons.event_note_rounded,
          ),
          _MaterialSubTabItem(
            label: '메일',
            icon: Icons.mail_outline_rounded,
            selectedIcon: Icons.mail_rounded,
          ),
          _MaterialSubTabItem(
            label: '드라이브',
            icon: Icons.folder_outlined,
            selectedIcon: Icons.folder_rounded,
          ),
          _MaterialSubTabItem(
            label: '유튜브',
            icon: Icons.play_circle_outline_rounded,
            selectedIcon: Icons.play_circle_rounded,
          ),
          _MaterialSubTabItem(
            label: '지도',
            icon: Icons.location_on_outlined,
            selectedIcon: Icons.location_on_rounded,
          ),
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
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
        appBar: AppBar(
          key: const ValueKey<String>('choa_top_header'),
          toolbarHeight: 52,
          titleSpacing: 12,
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
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.25,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  AppConfig.appVersionLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: cs.onSecondaryContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _activeHostLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: IconButton.filledTonal(
                key: const ValueKey<String>('choa_profile_btn'),
                tooltip: '계정 및 설정',
                onPressed: _openProfileSheet,
                constraints: const BoxConstraints.tightFor(
                  width: 34,
                  height: 34,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: cs.primaryContainer,
                  foregroundColor: cs.onPrimaryContainer,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                ),
                icon: Text(
                  initialChar,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(subTabs.isNotEmpty ? 49 : 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (subTabs.isNotEmpty)
                  _MaterialTopSubTabBar(
                    key: const ValueKey<String>('choa_top_sub_tabs'),
                    items: subTabs,
                    selectedIndex: _activeSubTabIndex(),
                    onSelected: _selectSubTab,
                  ),
                Divider(height: 1, thickness: 1, color: cs.outlineVariant),
              ],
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
            if (_visitedServices.contains(ChoaService.stock))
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
              )
            else
              const SizedBox.shrink(),
            if (_visitedServices.contains(ChoaService.fin))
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
              )
            else
              const SizedBox.shrink(),
            if (_visitedServices.contains(ChoaService.doc))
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
              )
            else
              const SizedBox.shrink(),
            if (_visitedServices.contains(ChoaService.work))
              IndexedStack(
                index: _workTabIndex,
                children: [
                  WorkHomeTab(
                    api: widget.api,
                    isActive: _service == ChoaService.work && _workTabIndex == 0,
                    onSelectWorkTab: (idx) =>
                        setState(() => _workTabIndex = idx),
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
              )
            else
              const SizedBox.shrink(),
            if (_visitedServices.contains(ChoaService.me))
              MeHomeTab(
                api: widget.api,
                isActive: _service == ChoaService.me,
              )
            else
              const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: cs.outlineVariant, width: 1),
            ),
          ),
          child: NavigationBar(
            key: const ValueKey<String>('choa_bottom_nav'),
            selectedIndex: _service.index,
            onDestinationSelected: (idx) =>
                _selectService(ChoaService.values[idx]),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '홈',
              ),
              const NavigationDestination(
                icon: Icon(Icons.candlestick_chart_outlined),
                selectedIcon: Icon(Icons.candlestick_chart_rounded),
                label: 'Stock',
              ),
              NavigationDestination(
                icon: _finAlertCount > 0
                    ? Badge.count(
                        count: _finAlertCount,
                        backgroundColor: _finHasExceededAlert
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                        child: const Icon(
                          Icons.account_balance_wallet_outlined,
                        ),
                      )
                    : const Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: _finAlertCount > 0
                    ? Badge.count(
                        count: _finAlertCount,
                        backgroundColor: _finHasExceededAlert
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                        child: const Icon(
                          Icons.account_balance_wallet_rounded,
                        ),
                      )
                    : const Icon(Icons.account_balance_wallet_rounded),
                label: 'Fin',
              ),
              const NavigationDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon: Icon(Icons.menu_book_rounded),
                label: 'Doc',
              ),
              const NavigationDestination(
                icon: Icon(Icons.work_outline_rounded),
                selectedIcon: Icon(Icons.work_rounded),
                label: 'Work',
              ),
              const NavigationDestination(
                icon: Icon(Icons.favorite_border_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: 'Me',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MaterialSubTabItem {
  const _MaterialSubTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badgeCount = 0,
    this.badgeIsCritical = false,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int badgeCount;
  final bool badgeIsCritical;
}

/// Material 3 tonal pill sub-tab bar displayed under the AppBar for multi-tab services.
class _MaterialTopSubTabBar extends StatelessWidget {
  const _MaterialTopSubTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<_MaterialSubTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _MaterialSubTabChip(
                item: items[i],
                selected: i == selectedIndex,
                onTap: () => onSelected(i),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MaterialSubTabChip extends StatelessWidget {
  const _MaterialSubTabChip({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _MaterialSubTabItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final badgeColor = item.badgeIsCritical
        ? const Color(0xFFDC2626)
        : const Color(0xFFD97706);

    return Material(
      color: selected ? cs.primaryContainer : cs.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected
              ? cs.primary.withValues(alpha: 0.35)
              : cs.outlineVariant,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? item.selectedIcon : item.icon,
                size: 16,
                color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(
                item.label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                ),
              ),
              if (item.badgeCount > 0) ...[
                const SizedBox(width: 5),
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
      ),
    );
  }
}
