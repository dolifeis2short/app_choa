/// Application-wide constants for the native stock.choa.info Flutter app.
class AppConfig {
  const AppConfig._();

  static const String appTitle = 'Choa Stock';
  static const String baseUrl = 'https://stock.choa.info';
  static const String sessionCookieName = 'CHOA_SESSION_TOKEN';
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration portfolioPollInterval = Duration(seconds: 30);
  static const Duration watchlistPollInterval = Duration(seconds: 30);
}
