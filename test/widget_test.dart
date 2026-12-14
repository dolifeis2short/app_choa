import 'dart:convert';

import 'package:app_choa/main.dart';
import 'package:app_choa/models/choa_models.dart';
import 'package:app_choa/services/choa_api_client.dart';
import 'package:app_choa/widgets/candlestick_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Client _createMockHttpClient() {
  return MockClient((http.Request req) async {
    final path = req.url.path;

    if (path == '/api/login' && req.method == 'POST') {
      return http.Response(
        jsonEncode({
          'authenticated': true,
          'username': 'choadev',
          'displayName': '초아',
          'tokenPreview': 'abcd1234...9999',
          'expiresAt': '2026-12-15T00:00:00Z',
        }),
        200,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'set-cookie': 'CHOA_SESSION_TOKEN=mock_token_123; Path=/; HttpOnly',
        },
      );
    }

    if (path == '/api/main/profile') {
      return http.Response(
        jsonEncode({
          'username': 'choadev',
          'displayName': '초아',
          'createdAt': '2026-01-01T00:00:00Z',
          'sessionCreatedAt': '2026-12-14T00:00:00Z',
          'sessionExpiresAt': '2026-12-15T00:00:00Z',
          'tokenPreview': 'mock_tok..._123',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/main/portfolio') {
      return http.Response(
        jsonEncode({
          'accountNo': '1234-5678',
          'krwCash': '1500000',
          'usdCash': '2500.50',
          'usdKrwRate': '1400.0',
          'fetchedAt': '2026-12-14T06:00:00Z',
          'holdings': {
            'totalPurchaseAmount': {'usd': '10000.00'},
            'marketValue': {
              'amount': {'usd': '12500.00'},
            },
            'profitLoss': {
              'amount': {'usd': '2500.00'},
            },
            'items': [
              {
                'symbol': 'NVDA',
                'name': '엔비디아',
                'marketCountry': 'US',
                'currency': 'USD',
                'quantity': '10',
                'lastPrice': '140.00',
                'averagePurchasePrice': '115.00',
                'marketValue': {'amount': '1400.00'},
                'profitLoss': {'amount': '250.00', 'rate': '0.2174'},
              },
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/main/watchlist') {
      return http.Response(
        jsonEncode({
          'updatedAt': '2026-12-14T06:00:00Z',
          'items': [
            {
              'symbol': 'AAPL',
              'name': '애플',
              'market': 'NASDAQ',
              'currency': 'USD',
              'lastPrice': '245.50',
              'changeAmount': '3.20',
              'changePercent': '1.32',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/main/alerts/watchlist') {
      return http.Response(
        jsonEncode({
          'enabled': true,
          'botConfigured': true,
          'chatIdConnected': true,
          'trackedCount': 1,
          'tradingDate': '2026-12-14',
          'todaySentAlerts': const <String>[],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/main/stocks/etfs') {
      return http.Response(
        jsonEncode({
          'group': 'index',
          'groupCounts': {'index': 120, 'single': 45},
          'category': '3x',
          'counts': {'3x': 12, '2x': 30},
          'total': 1,
          'items': [
            {
              'symbol': 'TQQQ',
              'name': 'ProShares UltraPro QQQ',
              'market': 'NASDAQ',
              'currency': 'USD',
              'category': '3x',
              'summary': '나스닥100 3배 레버리지',
              'lastPrice': '82.10',
              'changeAmount': '2.40',
              'changePercent': '3.01',
              'isFavorite': false,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path.endsWith('/chart')) {
      return http.Response(
        jsonEncode({
          'symbol': 'AAPL',
          'name': '애플',
          'market': 'NASDAQ',
          'currency': 'USD',
          'interval': '1d',
          'lastPrice': '245.50',
          'changeAmount': '3.20',
          'changePercent': '1.32',
          'fetchedAt': '2026-12-14T06:00:00Z',
          'candles': [
            {
              'timestamp': '2026-12-12T00:00:00Z',
              'epochSeconds': 1797033600,
              'open': 240.0,
              'high': 244.0,
              'low': 239.0,
              'close': 242.3,
              'volume': 52000000,
            },
            {
              'timestamp': '2026-12-13T00:00:00Z',
              'epochSeconds': 1797120000,
              'open': 242.5,
              'high': 246.2,
              'low': 241.8,
              'close': 245.5,
              'volume': 61000000,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/main/alerts/apple') {
      return http.Response(
        jsonEncode({
          'symbol': 'AAPL',
          'enabled': false,
          'intervalMinutes': 5,
          'marketHoursOnly': true,
          'botConfigured': true,
          'chatIdConnected': true,
          'botUsername': 'stockroom_gw_2026_bot',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    return http.Response('{}', 200);
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('extractSessionTokenFromHeaders parses CHOA_SESSION_TOKEN', () {
    final token = ChoaApiClient.extractSessionTokenFromHeaders({
      'set-cookie':
          'CHOA_SESSION_TOKEN=abc_XYZ_123; Max-Age=86400; Path=/; Secure; HttpOnly',
    });
    expect(token, 'abc_XYZ_123');
  });

  testWidgets('LoginScreen authenticates and transitions to 4-tab MainShell', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final api = ChoaApiClient(httpClient: _createMockHttpClient());

    await tester.pumpWidget(ChoaApp(api: api, skipInitialCheck: true));
    await tester.pumpAndSettle();

    expect(find.text('choa.info'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '로그인'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'choadev');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, '로그인'));
    await tester.pumpAndSettle();

    // Portfolio tab loaded
    expect(find.text('보유 미국 주식'), findsOneWidget);
    expect(find.text('엔비디아'), findsOneWidget);
    expect(find.text('\$15,000.50'), findsOneWidget);

    // Switch to Watchlist tab
    await tester.tap(find.text('관심 종목'));
    await tester.pumpAndSettle();
    expect(find.text('내 관심 종목 (1)'), findsOneWidget);
    expect(find.text('애플'), findsAtLeastNWidgets(1));

    // Switch to ETF tab
    await tester.tap(find.text('미국 ETF'));
    await tester.pumpAndSettle();
    expect(find.text('ProShares UltraPro QQQ'), findsOneWidget);

    // Switch to Chart tab via bottom NavigationBar
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('차트'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CandlestickChart), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('텔레그램 시세 알림 (AAPL)'), findsOneWidget);
  });

  testWidgets('CandlestickChart renders candles without errors', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CandlestickChart(
            interval: '1d',
            currency: 'USD',
            candles: const [
              CandlePointData(
                timestamp: '2026-12-12T00:00:00Z',
                epochSeconds: 1797033600,
                open: 100,
                high: 110,
                low: 95,
                close: 108,
                volume: 100000,
              ),
              CandlePointData(
                timestamp: '2026-12-13T00:00:00Z',
                epochSeconds: 1797120000,
                open: 108,
                high: 112,
                low: 103,
                close: 105,
                volume: 90000,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(CandlestickChart), findsOneWidget);
  });
}
