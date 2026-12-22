import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/app_config.dart';
import 'models/choa_models.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell_screen.dart';
import 'screens/service_webview_tab.dart';
import 'services/choa_api_client.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ChoaApp(api: ChoaApiClient()));
}

/// Root widget for the unified choa.info Android / iOS application.
class ChoaApp extends StatefulWidget {
  const ChoaApp({
    super.key,
    required this.api,
    this.initialSession,
    this.skipInitialCheck = false,
    this.serviceWebViewBuilder,
  });

  final ChoaApiClient api;
  final UserSessionInfo? initialSession;
  final bool skipInitialCheck;
  final ServiceWebViewOverrideBuilder? serviceWebViewBuilder;

  @override
  State<ChoaApp> createState() => _ChoaAppState();
}

class _ChoaAppState extends State<ChoaApp> {
  static const String _prefThemeMode = 'choa_theme_mode';

  bool _checkingSession = true;
  UserSessionInfo? _session;
  bool _sessionExpiredNotice = false;
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    widget.api.onUnauthorized = _handleUnauthorized;
    _loadSavedTheme();

    if (widget.initialSession != null || widget.skipInitialCheck) {
      _session = widget.initialSession;
      _checkingSession = false;
    } else {
      _restoreSession();
    }
  }

  Future<void> _loadSavedTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefThemeMode);
      if (!mounted || saved == null) return;
      setState(() {
        _themeMode = switch (saved) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      });
    } catch (_) {
      // ignore in tests without preferences
    }
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await prefs.setString(_prefThemeMode, raw);
    } catch (_) {
      // ignore
    }
  }

  Future<void> _restoreSession() async {
    final session = await widget.api.checkSession();
    if (!mounted) return;
    setState(() {
      _session = session;
      _checkingSession = false;
    });
  }

  void _handleUnauthorized() {
    if (!mounted || _session == null) return;
    setState(() {
      _session = null;
      _sessionExpiredNotice = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appTitle,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: FLocalizations.localizationsDelegates,
      supportedLocales: FLocalizations.supportedLocales,
      themeMode: _themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      builder: (context, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return FTheme(
          data: isDark ? AppTheme.foruiDark() : AppTheme.foruiLight(),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: _checkingSession
          ? const _SplashView()
          : _session != null
              ? MainShellScreen(
                  api: widget.api,
                  session: _session!,
                  themeMode: _themeMode,
                  onThemeModeChanged: _setThemeMode,
                  onUnauthorized: _handleUnauthorized,
                  serviceWebViewBuilder: widget.serviceWebViewBuilder,
                  onLoggedOut: () => setState(() {
                    _session = null;
                    _sessionExpiredNotice = false;
                  }),
                )
              : LoginScreen(
                  api: widget.api,
                  sessionExpiredNotice: _sessionExpiredNotice,
                  onLoggedIn: (session) => setState(() {
                    _session = session;
                    _sessionExpiredNotice = false;
                  }),
                ),
    );
  }
}

class _SplashView extends StatelessWidget {
  const _SplashView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/images/choa_app_icon.png',
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 16),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 12),
            Text(
              '로그인 상태를 확인하고 있습니다...',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
