import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'screens/choa_browser_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChoaApp());
}

/// Root widget for the Choa WebView browser application.
class ChoaApp extends StatelessWidget {
  const ChoaApp({super.key, this.webViewBuilder});

  final WidgetBuilder? webViewBuilder;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appTitle,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF60A5FA),
          brightness: Brightness.dark,
        ),
      ),
      home: ChoaBrowserScreen(webViewBuilder: webViewBuilder),
    );
  }
}
