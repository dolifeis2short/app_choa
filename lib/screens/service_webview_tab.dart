import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import '../services/choa_api_client.dart';

typedef ServiceWebViewOverrideBuilder = Widget Function(
  BuildContext context,
  Uri initialUri,
  String serviceName,
);

/// Controller allowing MainShellScreen to reload or navigate back in a ServiceWebViewTab.
class ServiceWebViewController {
  Future<void> Function()? _reload;
  Future<bool> Function()? _goBack;

  Future<void> reload() async {
    await _reload?.call();
  }

  Future<bool> goBackIfPossible() async {
    final fn = _goBack;
    if (fn == null) return false;
    return fn();
  }

  void _attach({
    required Future<void> Function() onReload,
    required Future<bool> Function() onGoBack,
  }) {
    _reload = onReload;
    _goBack = onGoBack;
  }

  void _detach() {
    _reload = null;
    _goBack = null;
  }
}

/// Authenticated in-app WebView tab for separate choa.info VMs (fin.choa.info / doc.choa.info).
/// Shares the CHOA_SESSION_TOKEN cookie from ChoaApiClient under Domain=.choa.info.
class ServiceWebViewTab extends StatefulWidget {
  const ServiceWebViewTab({
    super.key,
    required this.serviceName,
    required this.hostLabel,
    required this.baseUrl,
    required this.api,
    required this.isActive,
    required this.isDark,
    required this.onUnauthorized,
    this.onSwitchServiceHost,
    this.controller,
    this.webviewOverrideBuilder,
  });

  final String serviceName;
  final String hostLabel;
  final String baseUrl;
  final ChoaApiClient api;
  final bool isActive;
  final bool isDark;
  final VoidCallback onUnauthorized;
  final ValueChanged<String>? onSwitchServiceHost;
  final ServiceWebViewController? controller;
  final ServiceWebViewOverrideBuilder? webviewOverrideBuilder;

  @override
  State<ServiceWebViewTab> createState() => _ServiceWebViewTabState();
}

class _ServiceWebViewTabState extends State<ServiceWebViewTab> {
  WebViewController? _webController;
  bool _initialized = false;
  int _progress = 0;
  String? _errorText;
  String? _loadedToken;
  bool? _loadedDark;

  Uri _buildTargetUri() {
    final base = Uri.parse(widget.baseUrl);
    final merged = Map<String, String>.from(base.queryParameters);
    merged['embed'] = '1';
    merged['theme'] = widget.isDark ? 'dark' : 'light';
    return base.replace(queryParameters: merged);
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(
      onReload: _reloadWithSession,
      onGoBack: _handleGoBack,
    );
    if (widget.isActive) {
      _ensureInitialized();
    }
  }

  @override
  void didUpdateWidget(covariant ServiceWebViewTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach();
      widget.controller?._attach(
        onReload: _reloadWithSession,
        onGoBack: _handleGoBack,
      );
    }
    if (widget.isActive && !_initialized) {
      _ensureInitialized();
    } else if (widget.isActive && _initialized) {
      final tokenChanged = _loadedToken != widget.api.sessionToken;
      final themeChanged = _loadedDark != widget.isDark;
      if (tokenChanged || themeChanged) {
        _reloadWithSession();
      }
    }
  }

  @override
  void dispose() {
    widget.controller?._detach();
    super.dispose();
  }

  Future<bool> _handleGoBack() async {
    final ctrl = _webController;
    if (ctrl == null) return false;
    try {
      if (await ctrl.canGoBack()) {
        await ctrl.goBack();
        return true;
      }
    } catch (_) {
      // ignore
    }
    return false;
  }

  Future<void> _syncSessionCookie() async {
    await widget.api.init();
    final token = widget.api.sessionToken;
    if (token == null || token.isEmpty) return;

    final cookieManager = WebViewCookieManager();
    await cookieManager.setCookie(
      WebViewCookie(
        name: AppConfig.sessionCookieName,
        value: token,
        domain: AppConfig.sessionCookieDomain,
        path: '/',
      ),
    );
    await cookieManager.setCookie(
      WebViewCookie(
        name: AppConfig.sessionCookieName,
        value: token,
        domain: widget.hostLabel,
        path: '/',
      ),
    );
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;

    if (widget.webviewOverrideBuilder != null) {
      if (mounted) setState(() {});
      return;
    }

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'ChoaAppBridge',
        onMessageReceived: (JavaScriptMessage msg) {
          if (msg.message.trim() == 'unauthorized') {
            widget.onUnauthorized();
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _errorText = null;
                _progress = 10;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _progress = 100);
          },
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame != false && mounted) {
              setState(() {
                _errorText =
                    '${widget.hostLabel} 페이지를 불러오지 못했습니다. (${error.description})';
              });
            }
          },
          onNavigationRequest: (NavigationRequest request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.navigate;
            final host = uri.host.toLowerCase();

            // Redirects to central login mean the shared session expired.
            if ((host == 'choa.info' || host == 'www.choa.info') &&
                uri.path.contains('login')) {
              widget.onUnauthorized();
              return NavigationDecision.prevent;
            }

            // Intercept cross-service links and switch native top menu cleanly.
            if (host != widget.hostLabel.toLowerCase() &&
                (host == 'choa.info' ||
                    host == 'www.choa.info' ||
                    host == 'stock.choa.info' ||
                    host == 'fin.choa.info' ||
                    host == 'doc.choa.info')) {
              widget.onSwitchServiceHost?.call(host);
              return NavigationDecision.prevent;
            }

            return NavigationDecision.navigate;
          },
        ),
      );

    _webController = controller;
    if (mounted) setState(() {});
    await _reloadWithSession();
  }

  Future<void> _reloadWithSession() async {
    if (widget.webviewOverrideBuilder != null) return;
    final ctrl = _webController;
    if (ctrl == null) return;

    try {
      await _syncSessionCookie();
      _loadedToken = widget.api.sessionToken;
      _loadedDark = widget.isDark;
      if (mounted) {
        setState(() {
          _errorText = null;
          _progress = 15;
        });
      }
      await ctrl.loadRequest(_buildTargetUri());
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = '${widget.hostLabel} 연결을 초기화하지 못했습니다.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetUri = _buildTargetUri();

    if (!_initialized) {
      return const SizedBox.shrink();
    }

    final override = widget.webviewOverrideBuilder;
    if (override != null) {
      return override(context, targetUri, widget.serviceName);
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Stack(
      children: [
        if (_webController != null)
          WebViewWidget(controller: _webController!),
        if (_progress > 0 && _progress < 100 && _errorText == null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _progress / 100.0,
              minHeight: 2.5,
            ),
          ),
        if (_errorText != null)
          Positioned.fill(
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 44,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${widget.serviceName} 연결 오류',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _reloadWithSession,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('다시 시도'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
