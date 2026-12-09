/// Application-wide constants for the Choa web app browser.
class AppConfig {
  const AppConfig._();

  static const String appTitle = 'Choa';
  static const String homeUrl = 'https://choa.info';
  static const String defaultHost = 'choa.info';

  static Uri get homeUri => Uri.parse(homeUrl);

  /// Schemes handled inside the embedded WebView.
  static const Set<String> inAppSchemes = {'http', 'https'};
}
