/// Application-wide constants for the unified choa.info Flutter app.
class AppConfig {
  const AppConfig._();

  static const String appTitle = 'choa.info';
  static const String portalBaseUrl = 'https://choa.info';
  static const String stockBaseUrl = 'https://stock.choa.info';
  static const String finBaseUrl = 'https://fin.choa.info';
  static const String docBaseUrl = 'https://doc.choa.info';
  static const String baseUrl = portalBaseUrl;
  static const String sessionCookieName = 'CHOA_SESSION_TOKEN';
  static const String sessionCookieDomain = '.choa.info';
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration portfolioPollInterval = Duration(seconds: 30);
  static const Duration watchlistPollInterval = Duration(seconds: 30);
}
