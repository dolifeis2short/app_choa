import 'package:app_choa/config/app_config.dart';
import 'package:app_choa/main.dart';
import 'package:app_choa/widgets/browser_bottom_bar.dart';
import 'package:app_choa/widgets/web_error_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('AppConfig points to https://choa.info', () {
    expect(AppConfig.homeUrl, 'https://choa.info');
    expect(AppConfig.homeUri.scheme, 'https');
    expect(AppConfig.homeUri.host, 'choa.info');
  });

  testWidgets('ChoaApp renders browser chrome and choa.info host header', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ChoaApp(
        webViewBuilder: (_) => const Center(child: Text('Mock WebView')),
      ),
    );

    expect(find.text('Choa'), findsOneWidget);
    expect(find.text('choa.info'), findsOneWidget);
    expect(find.text('Mock WebView'), findsOneWidget);
    expect(find.byType(BrowserBottomBar), findsOneWidget);
    expect(find.byTooltip('뒤로'), findsOneWidget);
    expect(find.byTooltip('앞으로'), findsOneWidget);
    expect(find.byTooltip('홈 (choa.info)'), findsOneWidget);
    expect(find.byTooltip('새로고침'), findsOneWidget);
    expect(find.byTooltip('외부 브라우저로 열기'), findsOneWidget);
  });

  testWidgets('WebErrorView invokes retry and goHome callbacks', (
    WidgetTester tester,
  ) async {
    var retried = false;
    var wentHome = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WebErrorView(
            errorMessage: '인터넷 연결을 확인하세요.',
            onRetry: () => retried = true,
            onGoHome: () => wentHome = true,
          ),
        ),
      ),
    );

    expect(find.text('페이지를 불러올 수 없습니다'), findsOneWidget);
    expect(find.text('인터넷 연결을 확인하세요.'), findsOneWidget);

    await tester.tap(find.text('다시 시도'));
    await tester.tap(find.text('홈으로'));
    expect(retried, isTrue);
    expect(wentHome, isTrue);
  });
}
