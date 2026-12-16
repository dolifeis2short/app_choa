import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/choa_models.dart';
import '../services/choa_api_client.dart';
import '../widgets/common_widgets.dart';
import 'chart_tab.dart';
import 'etf_tab.dart';
import 'orderbook_tab.dart';
import 'portfolio_tab.dart';
import 'watchlist_tab.dart';

/// Main logged-in shell with Galaxy S24 thumb-friendly 5-tab bottom NavigationBar.
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({
    super.key,
    required this.api,
    required this.session,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onLoggedOut,
  });

  final ChoaApiClient api;
  final UserSessionInfo session;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onLoggedOut;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  static const List<String> _tabTitles = [
    '내 잔고',
    '관심 종목',
    '미국 ETF',
    '차트',
    '실시간 호가',
  ];

  int _tabIndex = 0;
  String _activeSymbol = 'AAPL';
  UserProfile? _profile;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await widget.api.getProfile();
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      // ignore
    }
  }

  void _openChartForSymbol(String symbol) {
    final normalized = symbol.trim().toUpperCase();
    if (normalized.isEmpty) return;
    setState(() {
      _activeSymbol = normalized;
      _tabIndex = 3;
    });
  }

  Future<void> _handleLogout() async {
    await widget.api.logout();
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

  Future<void> _handleBackPress() async {
    if (_tabIndex != 0) {
      setState(() => _tabIndex = 0);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleBackPress();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(
            children: [
              Text(
                _tabTitles[_tabIndex],
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'stock.choa.info',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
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
                radius: 15,
                backgroundColor: cs.primaryContainer,
                child: Text(
                  (widget.session.displayName.isNotEmpty
                          ? widget.session.displayName[0]
                          : 'C')
                      .toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: IndexedStack(
          index: _tabIndex,
          children: [
            PortfolioTab(
              api: widget.api,
              isActive: _tabIndex == 0,
              onSelectSymbol: _openChartForSymbol,
            ),
            WatchlistTab(
              api: widget.api,
              isActive: _tabIndex == 1,
              onSelectSymbol: _openChartForSymbol,
            ),
            EtfTab(
              api: widget.api,
              isActive: _tabIndex == 2,
              onSelectSymbol: _openChartForSymbol,
            ),
            ChartTab(
              api: widget.api,
              symbol: _activeSymbol,
              isActive: _tabIndex == 3,
              onSymbolChanged: (sym) => setState(() => _activeSymbol = sym),
            ),
            OrderbookTab(
              api: widget.api,
              symbol: _activeSymbol,
              isActive: _tabIndex == 4,
              onSymbolChanged: (sym) => setState(() => _activeSymbol = sym),
              onOpenChart: _openChartForSymbol,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded),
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
          ],
        ),
      ),
    );
  }
}
