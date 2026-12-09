import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import '../widgets/browser_bottom_bar.dart';
import '../widgets/pull_to_refresh_container.dart';
import '../widgets/web_error_view.dart';

/// Main embedded browser screen that loads https://choa.info.
class ChoaBrowserScreen extends StatefulWidget {
  const ChoaBrowserScreen({
    super.key,
    this.initialUrl = AppConfig.homeUrl,
    this.webViewBuilder,
  });

  final String initialUrl;

  /// Optional builder override used in widget tests where no native WebView
  /// platform implementation is registered.
  final WidgetBuilder? webViewBuilder;

  @override
  State<ChoaBrowserScreen> createState() => _ChoaBrowserScreenState();
}

class _ChoaBrowserScreenState extends State<ChoaBrowserScreen> {
  static const String _scrollChannelName = 'ChoaScroll';
  static const String _scrollTrackerJs = '''
(function() {
  if (window.__choaPullToRefreshInstalled) return;
  window.__choaPullToRefreshInstalled = true;
  var lastState = null;
  function postAtTop(atTop) {
    var val = atTop ? '1' : '0';
    if (val !== lastState && window.$_scrollChannelName) {
      lastState = val;
      window.$_scrollChannelName.postMessage(val);
    }
  }
  function isTargetAtTop(target) {
    if ((window.scrollY || window.pageYOffset || 0) > 1) return false;
    var el = target && target.nodeType === 1 ? target : null;
    while (el && el !== document.documentElement && el !== document.body) {
      if (el.scrollTop > 1) return false;
      el = el.parentElement;
    }
    var se = document.scrollingElement;
    if (se && se.scrollTop > 1) return false;
    return true;
  }
  document.addEventListener('touchstart', function(e) {
    postAtTop(isTargetAtTop(e.target));
  }, { passive: true, capture: true });
  document.addEventListener('scroll', function(e) {
    postAtTop(isTargetAtTop(e.target));
  }, { passive: true, capture: true });
  postAtTop(isTargetAtTop(null));
})();
''';

  WebViewController? _controller;
  Completer<void>? _refreshCompleter;

  int _progress = 0;
  bool _isLoading = true;
  bool _canGoBack = false;
  bool _canGoForward = false;
  double _scrollY = 0.0;
  bool _domAtTop = true;
  String _currentUrl = AppConfig.homeUrl;
  String _pageTitle = AppConfig.appTitle;
  String? _errorMessage;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    if (widget.webViewBuilder == null) {
      _initWebViewController();
    } else {
      _isLoading = false;
      _progress = 100;
    }
  }

  void _initWebViewController() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        _scrollChannelName,
        onMessageReceived: (JavaScriptMessage message) {
          _domAtTop = message.message == '1';
        },
      )
      ..setOnScrollPositionChange((ScrollPositionChange change) {
        _scrollY = change.y;
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (!mounted) return;
            setState(() {
              _progress = progress;
              _isLoading = progress < 100;
            });
          },
          onPageStarted: (String url) {
            _scrollY = 0.0;
            _domAtTop = true;
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _isLoading = true;
              _errorMessage = null;
            });
          },
          onPageFinished: (String url) async {
            await _installScrollTracker();
            await _syncNavigationState(fallbackUrl: url);
            _completePendingRefresh();
          },
          onWebResourceError: (WebResourceError error) {
            if (!(error.isForMainFrame ?? true)) return;
            _completePendingRefresh();
            if (!mounted) return;
            setState(() {
              _isLoading = false;
              _errorMessage = error.description.isNotEmpty
                  ? error.description
                  : '네트워크 연결 상태를 확인한 뒤 다시 시도해주세요.';
            });
          },
          onNavigationRequest: (NavigationRequest request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) {
              return NavigationDecision.prevent;
            }
            if (AppConfig.inAppSchemes.contains(uri.scheme.toLowerCase())) {
              return NavigationDecision.navigate;
            }
            _launchExternalUri(uri);
            return NavigationDecision.prevent;
          },
        ),
      );

    controller
        .setOverScrollMode(WebViewOverScrollMode.never)
        .catchError((Object _) {});
    controller.loadRequest(Uri.parse(widget.initialUrl));

    _controller = controller;
  }

  Future<void> _installScrollTracker() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.runJavaScript(_scrollTrackerJs);
    } catch (_) {
      _domAtTop = true;
    }
  }

  void _completePendingRefresh() {
    final completer = _refreshCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    _refreshCompleter = null;
  }

  bool _canPullToRefresh() {
    if (_errorMessage != null) return true;
    return _scrollY <= 1.0 && _domAtTop;
  }

  Future<void> _syncNavigationState({String? fallbackUrl}) async {
    final controller = _controller;
    if (controller == null) return;

    final results = await Future.wait<Object?>([
      controller.canGoBack(),
      controller.canGoForward(),
      controller.currentUrl(),
      controller.getTitle(),
    ]);

    if (!mounted) return;
    final rawTitle = (results[3] as String?)?.trim();
    setState(() {
      _canGoBack = results[0] as bool? ?? false;
      _canGoForward = results[1] as bool? ?? false;
      _currentUrl = (results[2] as String?) ?? fallbackUrl ?? _currentUrl;
      _pageTitle = (rawTitle != null && rawTitle.isNotEmpty)
          ? rawTitle
          : AppConfig.appTitle;
      _isLoading = false;
      _progress = 100;
    });
  }

  Future<void> _launchExternalUri(Uri uri) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('외부 앱 또는 브라우저를 열 수 없습니다.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('링크를 여는 중 오류가 발생했습니다.')),
      );
    }
  }

  Future<void> _handleBack() async {
    final controller = _controller;
    if (controller != null && await controller.canGoBack()) {
      await controller.goBack();
      await _syncNavigationState();
    }
  }

  Future<void> _handleForward() async {
    final controller = _controller;
    if (controller != null && await controller.canGoForward()) {
      await controller.goForward();
      await _syncNavigationState();
    }
  }

  Future<void> _handleHome() async {
    setState(() {
      _errorMessage = null;
      _isLoading = true;
    });
    await _controller?.loadRequest(AppConfig.homeUri);
  }

  Future<void> _handleReload() async {
    final controller = _controller;
    setState(() {
      _errorMessage = null;
      _isLoading = true;
    });
    if (controller == null) return;

    _completePendingRefresh();
    final completer = Completer<void>();
    _refreshCompleter = completer;

    await controller.reload();
    await completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: _completePendingRefresh,
    );
  }

  Future<void> _handleOpenExternal() async {
    final uri = Uri.tryParse(_currentUrl) ?? AppConfig.homeUri;
    await _launchExternalUri(uri);
  }

  Future<void> _handleSystemBack() async {
    final controller = _controller;
    if (controller != null && await controller.canGoBack()) {
      await controller.goBack();
      await _syncNavigationState();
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

  String get _displayHost {
    final uri = Uri.tryParse(_currentUrl);
    if (uri != null && uri.host.isNotEmpty) {
      return uri.host;
    }
    return AppConfig.defaultHost;
  }

  bool get _isSecure => _currentUrl.toLowerCase().startsWith('https://');

  @override
  void dispose() {
    _completePendingRefresh();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 52,
          elevation: 0,
          scrolledUnderElevation: 1,
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          titleSpacing: 16,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _pageTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isSecure ? Icons.lock_outline_rounded : Icons.public,
                    size: 12,
                    color: _isSecure
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      _displayHost,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: _isLoading
                ? LinearProgressIndicator(
                    minHeight: 2,
                    value: _progress > 0 && _progress < 100
                        ? _progress / 100
                        : null,
                  )
                : const SizedBox(height: 2),
          ),
        ),
        body: PullToRefreshContainer(
          canPullToRefresh: _canPullToRefresh,
          onRefresh: _handleReload,
          child: Stack(
            children: [
              if (widget.webViewBuilder != null)
                widget.webViewBuilder!(context)
              else if (_controller != null)
                WebViewWidget(controller: _controller!),
              if (_errorMessage != null)
                Positioned.fill(
                  child: WebErrorView(
                    errorMessage: _errorMessage!,
                    onRetry: _handleReload,
                    onGoHome: _handleHome,
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: BrowserBottomBar(
          canGoBack: _canGoBack,
          canGoForward: _canGoForward,
          isLoading: _isLoading,
          onBack: _handleBack,
          onForward: _handleForward,
          onHome: _handleHome,
          onReload: _handleReload,
          onOpenExternal: _handleOpenExternal,
        ),
      ),
    );
  }
}
