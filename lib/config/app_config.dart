/// Application-wide constants for the native choa.info Flutter app.
class AppConfig {
  const AppConfig._();

  static const String appTitle = 'Choa';
  static const String baseUrl = 'https://choa.info';
  static const String sessionCookieName = 'CHOA_SESSION_TOKEN';
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration portfolioPollInterval = Duration(seconds: 15);
  static const Duration watchlistPollInterval = Duration(seconds: 10);
}
