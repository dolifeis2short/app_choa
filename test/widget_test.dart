import 'dart:async';
import 'dart:convert';

import 'package:app_choa/config/app_config.dart';
import 'package:app_choa/main.dart';
import 'package:app_choa/models/choa_models.dart';
import 'package:app_choa/screens/chart_tab.dart';
import 'package:app_choa/screens/doc_explore_tab.dart';
import 'package:app_choa/screens/doc_vault_tab.dart';
import 'package:app_choa/screens/etf_tab.dart';
import 'package:app_choa/screens/fin_assets_tab.dart';
import 'package:app_choa/screens/fin_fixed_tab.dart';
import 'package:app_choa/screens/fin_summary_tab.dart';
import 'package:app_choa/screens/fin_transactions_tab.dart';
import 'package:app_choa/screens/me_home_tab.dart';
import 'package:app_choa/screens/watchlist_tab.dart';
import 'package:app_choa/screens/work_detail_tabs.dart';
import 'package:app_choa/services/choa_api_client.dart';
import 'package:app_choa/services/doc_share_bridge.dart';
import 'package:app_choa/theme/app_theme.dart';
import 'package:app_choa/widgets/candlestick_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockSseHttpClient extends http.BaseClient {
  _MockSseHttpClient(this._streamFactory);

  final Stream<List<int>> Function(http.BaseRequest request) _streamFactory;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      _streamFactory(request),
      200,
      headers: const {'content-type': 'text/event-stream; charset=utf-8'},
    );
  }
}

http.Client _createMockHttpClient({Map<String, String>? seenHosts}) {
  return MockClient((http.Request req) async {
    final path = req.url.path;
    seenHosts?[path] = req.url.host;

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

    if (path == '/api/agent/status') {
      return http.Response(
        jsonEncode({
          'configured': true,
          'dbConfigured': true,
          'dbConnected': true,
          'dbSchemas': ['doc', 'fin', 'stock'],
          'stockApiEnabled': true,
          'defaultModel': 'gemini-3.5-flash-lite',
          'models': [
            {'id': 'gemini-3.5-flash-lite', 'label': 'Gemini 3.5 Flash-Lite'},
            {'id': 'gemini-4-hydrogen', 'label': 'Gemini 4 Hydrogen'},
            {'id': 'gemini-4-neon', 'label': 'Gemini 4 Neon'},
            {'id': 'gemini-4-carbon', 'label': 'Gemini 4 Carbon'},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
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
      final intervalParam = req.url.queryParameters['interval'] ?? '1m';
      final rangeParam = req.url.queryParameters['range'] ??
          req.url.queryParameters['count'] ??
          'today';
      seenHosts?['/chart:last'] = '$intervalParam:$rangeParam';
      return http.Response(
        jsonEncode({
          'symbol': 'AAPL',
          'name': '애플',
          'market': 'NASDAQ',
          'currency': 'USD',
          'interval': intervalParam,
          'range': rangeParam,
          'lastPrice': '245.50',
          'previousClose': '242.30',
          'referenceTime': '2026-12-13T21:00:00Z',
          'changeAmount': '3.20',
          'changePercent': '1.32',
          'fetchedAt': '2026-12-14T06:00:00Z',
          'candles': [
            {
              'timestamp': '2026-12-14T06:00:00+09:00',
              'epochSeconds': 1797195600,
              'open': 242.3,
              'high': 244.0,
              'low': 242.0,
              'close': 243.8,
              'volume': 520000,
            },
            {
              'timestamp': '2026-12-14T06:01:00+09:00',
              'epochSeconds': 1797195660,
              'open': 243.8,
              'high': 246.2,
              'low': 243.5,
              'close': 245.5,
              'volume': 610000,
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

    if (path == '/api/fin/budget' && req.method == 'PUT') {
      seenHosts?['/api/fin/budget'] = req.url.host;
      return http.Response(
        req.body.isNotEmpty
            ? req.body
            : jsonEncode({
                'yearMonth': '2026-12',
                'monthlyBudget': 2500000,
                'categoryBudgets': {'식사': 500000, '쇼핑': 300000},
              }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/dashboard') {
      return http.Response(
        jsonEncode({
          'month': '2026-12',
          'months': [
            {'month': '2026-12', 'count': 12},
            {'month': '2026-11', 'count': 18},
          ],
          'budget': {
            'yearMonth': '2026-12',
            'monthlyBudget': 2500000,
            'isCustomForMonth': false,
            'categoryBudgets': {'식사': 500000, '쇼핑': 300000},
          },
          'categoryBudgetStatuses': [
            {
              'category': '식사',
              'spent': 520000,
              'limit': 500000,
              'remaining': -20000,
              'ratioPct': 104.0,
              'status': 'exceeded',
              'isTotal': false,
            },
            {
              'category': '쇼핑',
              'spent': 255000,
              'limit': 300000,
              'remaining': 45000,
              'ratioPct': 85.0,
              'status': 'warning',
              'isTotal': false,
            },
          ],
          'budgetAlerts': [
            {
              'category': '식사',
              'spent': 520000,
              'limit': 500000,
              'remaining': -20000,
              'ratioPct': 104.0,
              'status': 'exceeded',
              'threshold': 100,
              'isTotal': false,
            },
            {
              'category': '쇼핑',
              'spent': 255000,
              'limit': 300000,
              'remaining': 45000,
              'ratioPct': 85.0,
              'status': 'warning',
              'threshold': 80,
              'isTotal': false,
            },
          ],
          'kpi': {
            'totalExpense': 1320000,
            'totalIncome': 4500000,
            'netCashflow': 3180000,
            'totalTransferOut': 500000,
            'fixedExpense': 420000,
            'fixedSharePct': 31.8,
            'prevExpense': 1200000,
            'deltaPct': 10.0,
            'expenseCount': 12,
            'uncategorizedCount': 1,
            'topCategory': {
              'category': '식사',
              'amount': 520000,
              'count': 5,
              'sharePct': 39.4,
            },
          },
          'categories': [
            {
              'category': '식사',
              'amount': 520000,
              'count': 5,
              'sharePct': 39.4,
              'budgetLimit': 500000,
              'budgetPct': 104.0,
              'budgetStatus': 'exceeded',
            },
            {
              'category': '주거/통신',
              'amount': 420000,
              'count': 2,
              'sharePct': 31.8,
            },
            {
              'category': '쇼핑',
              'amount': 255000,
              'count': 3,
              'sharePct': 19.3,
              'budgetLimit': 300000,
              'budgetPct': 85.0,
              'budgetStatus': 'warning',
            },
          ],
          'methods': [
            {
              'name': '신한카드',
              'amount': 900000,
              'count': 9,
              'methodType': 'credit_card',
              'color': '#3182f6',
              'sharePct': 68.2,
            },
          ],
          'trend': [
            {'month': '2026-11', 'expense': 1200000, 'income': 4400000},
            {'month': '2026-12', 'expense': 1320000, 'income': 4500000},
          ],
          'fixedItems': [
            {
              'id': 101,
              'tx_date': '2026-12-05',
              'merchant': '넷플릭스',
              'category': '구독/고정비',
              'amount': 17000,
              'payment_method_name': '신한카드',
              'is_fixed': true,
              'installment_months': 1,
              'installment_current': 1,
            },
          ],
          'recurringMerchants': [
            {
              'merchant': '넷플릭스',
              'category': '구독/고정비',
              'payment_method_name': '신한카드',
              'active_months': 4,
              'total_count': 4,
              'avgAmount': 17000,
              'last_date': '2026-12-05',
            },
          ],
          'allPaymentMethods': [
            {'name': '신한카드', 'method_type': 'credit_card', 'color': '#3182f6'},
          ],
          'availableCategories': ['식사', '쇼핑', '카페/간식', '주거/통신', '구독/고정비', '미분류'],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/assets') {
      return http.Response(
        jsonEncode({
          'snapshotDate': '2026-12-15',
          'totals': {
            'assets': 25000000,
            'investments': 45000000,
            'totalAssets': 70000000,
            'debts': 10000000,
            'loans': 10000000,
            'netWorth': 60000000,
          },
          'assets': [
            {
              'id': 1,
              'section': 'asset',
              'category': '자유입출금',
              'institution': '국민은행',
              'product_name': 'KB국민ONE통장',
              'principal': 25000000,
              'balance': 25000000,
              'interestRate': null,
            },
          ],
          'investments': [
            {
              'id': 2,
              'section': 'investment',
              'category': '주식',
              'institution': '토스증권',
              'product_name': '미국주식 계좌',
              'principal': 38000000,
              'balance': 45000000,
              'interestRate': null,
            },
          ],
          'debts': const [],
          'loans': [
            {
              'id': 3,
              'section': 'loan',
              'category': '주택담보대출',
              'institution': '신한은행',
              'product_name': '신한 주택담보대출',
              'principal': 15000000,
              'balance': 10000000,
              'interestRate': 3.85,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/transactions' && req.method == 'GET') {
      final type = req.url.queryParameters['type'] ?? 'expense';
      final tx201Cat = seenHosts?['/mock:tx201:cat'] ?? '식사';
      final tx201Excluded = seenHosts?['/mock:tx201:excluded'] == 'true';
      final items = <Map<String, Object?>>[
        {
          'id': 201,
          'tx_date': '2026-12-14',
          'tx_time': '12:30:00',
          'tx_type': 'expense',
          'category': tx201Cat,
          'subcategory': '',
          'merchant': '스타벅스 강남점',
          'amount': -15000,
          'currency': 'KRW',
          'payment_method_name': '신한카드',
          'memo': '',
          'is_fixed': false,
          'installment_months': 1,
          'installment_current': 1,
          'is_excluded': tx201Excluded,
        },
        if (type == 'all')
          {
            'id': 202,
            'tx_date': '2026-12-10',
            'tx_time': '09:00:00',
            'tx_type': 'income',
            'category': '급여',
            'subcategory': '',
            'merchant': '급여 입금',
            'amount': 4500000,
            'currency': 'KRW',
            'payment_method_name': '국민은행',
            'memo': '12월 급여',
            'is_fixed': false,
            'installment_months': 1,
            'installment_current': 1,
            'is_excluded': false,
          },
      ];
      return http.Response(
        jsonEncode({
          'total': items.length,
          'signedSum': type == 'all' ? 4485000 : -15000,
          'limit': 300,
          'offset': 0,
          'items': items,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/transactions/201' && req.method == 'PATCH') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      if (body['category'] != null) {
        seenHosts?['/mock:tx201:cat'] = body['category'].toString();
      }
      if (body['isExcluded'] != null) {
        seenHosts?['/mock:tx201:excluded'] =
            body['isExcluded'] == true ? 'true' : 'false';
      }
      return http.Response(
        jsonEncode({
          'item': {
            'id': 201,
            'tx_date': '2026-12-14',
            'tx_time': '12:30:00',
            'tx_type': 'expense',
            'category': seenHosts?['/mock:tx201:cat'] ?? '식사',
            'subcategory': '',
            'merchant': '스타벅스 강남점',
            'amount': -15000,
            'currency': 'KRW',
            'payment_method_name': '신한카드',
            'memo': '',
            'is_fixed': false,
            'installment_months': 1,
            'installment_current': 1,
            'is_excluded': seenHosts?['/mock:tx201:excluded'] == 'true',
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/categories' && req.method == 'GET') {
      seenHosts?['/mock:cat:month'] = req.url.queryParameters['month'] ?? '';
      seenHosts?['/mock:cat:hasTs'] =
          (req.url.queryParameters['_t'] ?? '').isNotEmpty ? 'true' : 'false';
      final deletedCat = seenHosts?['/mock:cat1:deleted'] == 'true';
      final items = <Map<String, Object?>>[
        if (!deletedCat)
          {
            'id': 1,
            'name': '식사',
            'sortOrder': 10,
            'txCount': 5,
            'monthTxCount': 2,
            'isProtected': false,
          },
        {
          'id': 2,
          'name': '카페/간식',
          'sortOrder': 20,
          'txCount': 2,
          'monthTxCount': 1,
          'isProtected': false,
        },
        {
          'id': 3,
          'name': '쇼핑',
          'sortOrder': 30,
          'txCount': 1,
          'monthTxCount': 0,
          'isProtected': false,
        },
        {
          'id': 99,
          'name': '미분류',
          'sortOrder': 9999,
          'txCount': deletedCat ? 6 : 1,
          'monthTxCount': deletedCat ? 3 : 1,
          'isProtected': true,
        },
      ];
      return http.Response(
        jsonEncode({
          'month': req.url.queryParameters['month'] ?? 'ALL',
          'items': items,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/categories/1' && req.method == 'DELETE') {
      seenHosts?['/mock:cat1:deleted'] = 'true';
      if ((seenHosts?['/mock:tx201:cat'] ?? '식사') == '식사') {
        seenHosts?['/mock:tx201:cat'] = '미분류';
      }
      return http.Response(
        jsonEncode({
          'deletedId': 1,
          'deletedName': '식사',
          'reassignedTransactions': 5,
          'reassignedRules': 0,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/rules') {
      return http.Response(
        jsonEncode({
          'items': [
            {
              'id': 1,
              'keyword': '스타벅스',
              'category': '카페/간식',
              'subcategory': '',
              'tx_type': 'expense',
              'priority': 50,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/imports') {
      return http.Response(
        jsonEncode({
          'items': [
            {
              'id': 10,
              'filename': 'banksalad_202612.xlsx',
              'source_type': 'banksalad_xlsx',
              'total_rows': 120,
              'inserted_rows': 115,
              'merged_rows': 3,
              'skipped_rows': 2,
              'period_start': '2026-11-01',
              'period_end': '2026-12-15',
              'created_at': '2026-12-15T06:00:00Z',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/fin/notifications/logs') {
      return http.Response(
        jsonEncode({
          'items': [
            {
              'id': 501,
              'packageName': 'com.hanaskcard.paycla',
              'appLabel': '하나카드',
              'title': '(결제취소) -12,800원',
              'body': '쿠팡(쿠페이) / 신용(일시불,3*4*) / 12.18 15:36 / 누적이용금액 166,790원',
              'postedAt': '2026-12-18T06:36:00Z',
              'eventKind': 'cancel',
              'status': 'inserted',
              'parsedAmount': 12800,
              'discountAmount': null,
              'merchant': '쿠팡(쿠페이)',
              'cardName': '원더카드2.0 FREE',
              'transactionId': 901,
              'detailMessage': '결제취소 +12,800원 · 쿠팡(쿠페이) (쇼핑)',
            },
          ],
          'stats': {
            'total': 3,
            'paymentCount': 1,
            'cancelCount': 1,
            'insertedCount': 2,
            'ignoredCount': 1,
          },
          'token': {'hasToken': true, 'tokenPrefix': 'fin_abcdef12'},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (path == '/api/doc/posts') {
      return http.Response(
        jsonEncode({
          'totalAll': 2,
          'categoryCounts': {
            '투자 · 주식': 1,
            '일상 · 메모': 1,
          },
          'defaultCategories': [
            '투자 · 주식',
            '개발 · 인프라',
            '일상 · 메모',
            '독서 · 스크랩',
          ],
          'tagCounts': [
            {'tag': '미국주식', 'count': 1},
            {'tag': '빠른메모', 'count': 1},
          ],
          'items': [
            {
              'id': 301,
              'slug': 'us-stock-strategy-abc123',
              'title': '미국장 06:00 마감 기준 전략',
              'category': '투자 · 주식',
              'tags': ['미국주식'],
              'body': '## 체크리스트\n- [x] 기준가 확인\n> 침착하게 분할 매수',
              'status': 'published',
              'visibility': 'public',
              'is_pinned': true,
              'created_at': '2026-12-18T02:00:00Z',
              'updated_at': '2026-12-18T03:00:00Z',
            },
            {
              'id': 302,
              'slug': 'quick-memo-draft-def456',
              'title': '임시 메모 초안',
              'category': '일상 · 메모',
              'tags': ['빠른메모'],
              'body': '주말에 정리할 내용',
              'status': 'draft',
              'visibility': 'private',
              'is_pinned': false,
              'created_at': '2026-12-18T01:00:00Z',
              'updated_at': '2026-12-18T01:30:00Z',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    return http.Response('{}', 200);
  });
}

String _mockOrderbookSsePayload() {
  final snapshot = jsonEncode({
    'symbol': 'AAPL',
    'name': '애플',
    'market': 'NASDAQ',
    'currency': 'USD',
    'lastPrice': 245.50,
    'changeAmount': 3.20,
    'changePercent': 1.32,
    'timestamp': 1797240000000,
    'asks': [
      {'price': 245.55, 'volume': 320},
      {'price': 245.60, 'volume': 540},
      {'price': 245.65, 'volume': 180},
    ],
    'bids': [
      {'price': 245.50, 'volume': 410},
      {'price': 245.45, 'volume': 620},
      {'price': 245.40, 'volume': 290},
    ],
    'trades': [
      {
        'price': 245.50,
        'volume': 15,
        'timestamp': 1797239995000,
        'currency': 'USD',
      },
    ],
  });
  final status = jsonEncode({'connected': true, 'state': 'CONNECTED'});
  final trade = jsonEncode({
    'price': 245.52,
    'volume': 42,
    'timestamp': 1797240001000,
    'currency': 'USD',
  });
  return 'event: snapshot\ndata: $snapshot\n\n'
      'event: status\ndata: $status\n\n'
      'event: trade\ndata: $trade\n\n';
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

  test('streamOrderbook parses snapshot, status, and live trade SSE events', () async {
    final api = ChoaApiClient(
      httpClient: _createMockHttpClient(),
      streamClientFactory: () => _MockSseHttpClient(
        (_) => Stream<List<int>>.value(utf8.encode(_mockOrderbookSsePayload())),
      ),
    );

    final events = await api.streamOrderbook('AAPL').toList();
    expect(events.length, 3);
    expect(events[0].type, OrderbookEventType.snapshot);
    expect(events[0].snapshot?.symbol, 'AAPL');
    expect(events[0].snapshot?.asks.length, 3);
    expect(events[0].snapshot?.bids.length, 3);
    expect(events[1].type, OrderbookEventType.status);
    expect(events[1].connected, true);
    expect(events[2].type, OrderbookEventType.trade);
    expect(events[2].tradeTick?.price, 245.52);
    expect(events[2].tradeTick?.volume, 42);
  });

  testWidgets(
      'LoginScreen authenticates via choa.info and switches Home / Stock (5-tab) / Fin / Doc on S24', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final openStreams = <StreamController<List<int>>>[];
    addTearDown(() async {
      for (final c in openStreams) {
        if (!c.isClosed) await c.close();
      }
    });

    final seenHosts = <String, String>{};
    final api = ChoaApiClient(
      httpClient: _createMockHttpClient(seenHosts: seenHosts),
      streamClientFactory: () => _MockSseHttpClient((req) {
        if (req.url.path == '/api/agent/chat') {
          seenHosts[req.url.path] = req.url.host;
          const sse =
              'event: delta\ndata: {"text":"오늘 서울은 맑고 3도입니다. "}\n\n'
              'event: delta\ndata: {"text":"따뜻하게 입으세요!"}\n\n'
              'event: sources\ndata: {"sources":[{"title":"기상청 날씨","uri":"https://weather.example.kr"}]}\n\n'
              'event: done\ndata: {"model":"gemini-4-hydrogen"}\n\n';
          return Stream<List<int>>.value(utf8.encode(sse));
        }
        final ctrl = StreamController<List<int>>();
        openStreams.add(ctrl);
        ctrl.add(utf8.encode(_mockOrderbookSsePayload()));
        return ctrl.stream;
      }),
    );

    await tester.pumpWidget(
      ChoaApp(
        api: api,
        skipInitialCheck: true,
        serviceWebViewBuilder: (context, uri, serviceName) => Center(
          child: Text('MOCK_WEBVIEW:$serviceName:${uri.toString()}'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('choa.info'), findsNothing);
    expect(find.textContaining('통합 계정'), findsNothing);
    expect(find.text('아이디'), findsOneWidget);
    expect(find.text('비밀번호'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '로그인'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'choadev');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, '로그인'));
    await tester.pumpAndSettle();

    // Verify central auth & agent status went to choa.info and cold-start HTTP storm is eliminated
    expect(seenHosts['/api/login'], 'choa.info');
    expect(seenHosts['/api/agent/status'], 'choa.info');
    expect(seenHosts.containsKey('/api/main/profile'), isFalse);
    expect(seenHosts.containsKey('/api/main/portfolio'), isFalse);
    expect(seenHosts.containsKey('/api/main/watchlist'), isFalse);
    expect(seenHosts.containsKey('/api/main/stocks/etfs'), isFalse);
    expect(seenHosts.containsKey('/api/fin/dashboard'), isFalse);
    expect(seenHosts.containsKey('/api/doc/posts'), isFalse);

    final topHeader = find.byKey(const ValueKey<String>('choa_top_header'));
    final bottomNav = find.byKey(const ValueKey<String>('choa_bottom_nav'));
    final topSubTabs = find.byKey(const ValueKey<String>('choa_top_sub_tabs'));

    // First screen after login shows current appVersionLabel in Material 3 AppBar + NavigationBar + pure Gemini AI chat
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.descendant(
        of: topHeader,
        matching: find.text(AppConfig.appVersionLabel),
      ),
      findsOneWidget,
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('무엇을 도와드릴까요?'), findsOneWidget);
    expect(find.text('서비스 바로가기'), findsNothing);
    expect(topSubTabs, findsNothing);

    // Verify inline model picker sits below the input TextField and mic button is present
    final inputTop = tester.getTopLeft(find.byType(TextField).last).dy;
    final modelChipTop = tester.getTopLeft(find.text('Gemini 4 Hydrogen')).dy;
    expect(modelChipTop, greaterThan(inputTop));
    expect(find.byTooltip('음성 입력'), findsOneWidget);

    // Switch model directly via inline popup menu below the input
    await tester.tap(find.text('Gemini 4 Hydrogen'));
    await tester.pumpAndSettle();
    expect(find.text('Gemini 3.5 Flash-Lite'), findsNothing);
    expect(find.text('Gemini 4 Carbon'), findsOneWidget);
    await tester.tap(find.text('Gemini 4 Carbon'));
    await tester.pumpAndSettle();
    expect(find.text('Gemini 4 Carbon'), findsOneWidget);

    // Open AI Model & Agent Settings sheet, select Gemini 4 Neon, and save
    await tester.tap(find.byTooltip('AI 모델 설정'));
    await tester.pumpAndSettle();
    expect(find.text('AI 모델 및 에이전트 설정'), findsOneWidget);
    expect(find.text('Gemini 3.5 Flash-Lite'), findsNothing);
    expect(find.text('실시간 웹 검색 (Google Search)'), findsOneWidget);
    expect(find.text('내 데이터 연동 (DB + 실시간 Stock API)'), findsOneWidget);
    await tester.tap(find.text('Gemini 4 Neon'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(find.text('Gemini 4 Neon'), findsOneWidget);

    // Tap + attach button and verify upload options bottom sheet on S24
    await tester.tap(find.byTooltip('파일 첨부'));
    await tester.pumpAndSettle();
    expect(find.text('파일 및 이미지 첨부'), findsOneWidget);
    expect(find.text('이미지 업로드'), findsOneWidget);
    expect(find.text('파일 업로드 (PDF · 문서 · CSV)'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Send a weather prompt and verify streamed reply + search source chip
    await tester.enterText(find.byType(TextField).last, '오늘 서울 날씨 알려줘');
    await tester.tap(find.byTooltip('전송'));
    await tester.pumpAndSettle();
    expect(seenHosts['/api/agent/chat'], 'choa.info');
    expect(find.text('오늘 서울 날씨 알려줘'), findsOneWidget);
    expect(find.text('오늘 서울은 맑고 3도입니다. 따뜻하게 입으세요!'), findsOneWidget);
    expect(find.text('기상청 날씨'), findsOneWidget);

    // Switch Forui bottom nav -> Fin (Native 5-tab UI calling fin.choa.info)
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('Fin')),
    );
    await tester.pumpAndSettle();
    expect(seenHosts['/api/fin/dashboard'], 'fin.choa.info');
    expect(seenHosts['/api/fin/assets'], 'fin.choa.info');
    expect(topSubTabs, findsOneWidget);
    expect(find.text('1,320,000원'), findsOneWidget);
    expect(find.text('예산 한도 경고 · 초과 1건 · 80% 주의 1건'), findsOneWidget);

    // Verify category card + category budget limit bars & open upgraded settings sheet on S24 with zero overflow
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('카테고리별 지출'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('카테고리별 월 한도'), findsOneWidget);
    expect(find.text('초과 104%'), findsAtLeastNWidgets(1));
    expect(find.text('주의 85%'), findsAtLeastNWidgets(1));

    await tester.drag(find.byType(ListView).last, const Offset(0, 320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('한도 설정'));
    await tester.pumpAndSettle();
    expect(find.text('예산 · 카테고리별 월 한도 설정'), findsOneWidget);
    expect(find.text('추천 채우기'), findsOneWidget);
    await tester.tap(find.text('예산 · 한도 저장'));
    await tester.pumpAndSettle();
    expect(seenHosts['/api/fin/budget'], 'fin.choa.info');

    // Scroll back up to top of Fin 요약 & tap "소비 달력" shortcut -> opens Fin Tab 2 in calendar mode
    await tester.drag(find.byType(ListView).last, const Offset(0, 420));
    await tester.pumpAndSettle();
    await tester.tap(find.text('소비 달력').first);
    await tester.pumpAndSettle();
    expect(seenHosts['/api/fin/transactions'], 'fin.choa.info');
    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.text('-1.5만'), findsOneWidget);
    expect(find.text('+450만'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('12월 14일 (월)'), findsOneWidget);
    expect(find.text('스타벅스 강남점'), findsOneWidget);

    // Scroll back up to calendar grid, tap day 10 (income) & day 1 (empty)
    await tester.drag(find.byType(ListView).last, const Offset(0, 320));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('fin_cal_day_10')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('12월 10일 (목)'), findsOneWidget);
    expect(find.text('급여 입금'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, 320));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('fin_cal_day_1')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('이 날의 거래 내역이 없습니다.'), findsOneWidget);

    // Switch SegmentedButton back to 목록 mode in Fin Tab 2
    await tester.tap(find.text('목록'));
    await tester.pumpAndSettle();
    expect(find.text('스타벅스 강남점'), findsOneWidget);
    expect(find.text('카테고리 ▾'), findsOneWidget);
    expect(find.text('결제수단 ▾'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '전체'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '지출'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '수입'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '이체'), findsNothing);

    // Inline category dropdown pill + 제외 / 수정 / 삭제 buttons directly on transaction card
    expect(find.byKey(const ValueKey<String>('fin_tx_cat_201')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fin_tx_exclude_201')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fin_tx_edit_201')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fin_tx_delete_201')), findsOneWidget);

    // Toggle inline 제외 -> changes label to 복원, then restore back
    await tester.tap(find.byKey(const ValueKey<String>('fin_tx_exclude_201')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('fin_tx_exclude_201')),
        matching: find.text('복원'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('fin_tx_exclude_201')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('fin_tx_exclude_201')),
        matching: find.text('제외'),
      ),
      findsOneWidget,
    );

    // Open 카테고리 필터 -> tap "수정" button -> delete '식사' -> tx 201 auto-moves to '미분류'
    await tester.ensureVisible(find.text('카테고리 ▾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('카테고리 ▾'));
    await tester.pumpAndSettle();
    expect(find.text('카테고리 필터'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fin_cat_filter_edit_btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('fin_cat_filter_edit_btn')));
    await tester.pumpAndSettle();
    expect(find.text('카테고리 수정'), findsOneWidget);
    expect(seenHosts['/mock:cat:month'], '2026-12');
    expect(seenHosts['/mock:cat:hasTs'], 'true');
    expect(find.text('12월 2건 · 전체 5건'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('fin_cat_delete_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('12월 3건 · 전체 6건'), findsOneWidget);
    await tester.tap(find.text('완료'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('fin_tx_cat_201')),
        matching: find.text('미분류'),
      ),
      findsOneWidget,
    );

    // Fin Tab 3: 고정비 (via Forui top sub-tab bar)
    final finFixedTab = find.descendant(
      of: topSubTabs,
      matching: find.text('고정비'),
    );
    await tester.ensureVisible(finFixedTab);
    await tester.tap(finFixedTab);
    await tester.pumpAndSettle();
    expect(find.text('넷플릭스'), findsAtLeastNWidgets(1));

    // Fin Tab 4: 자산·대출 (BankSalad 뱅샐현황)
    final finAssetsTab = find.descendant(
      of: topSubTabs,
      matching: find.text('자산·대출'),
    );
    await tester.ensureVisible(finAssetsTab);
    await tester.tap(finAssetsTab);
    await tester.pumpAndSettle();
    expect(find.text('순자산 (자산 - 부채)'), findsOneWidget);
    expect(find.text('KB국민ONE통장'), findsOneWidget);
    expect(find.text('미국주식 계좌'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('신한 주택담보대출'), findsOneWidget);

    // Fin Tab 5: 업로드 (includes Hana Card notification auto-capture card at top)
    final finUploadTab = find.descendant(
      of: topSubTabs,
      matching: find.text('업로드'),
    );
    await tester.ensureVisible(finUploadTab);
    await tester.tap(finUploadTab);
    await tester.pumpAndSettle();
    expect(seenHosts['/api/fin/rules'], 'fin.choa.info');
    expect(seenHosts['/api/fin/imports'], 'fin.choa.info');
    expect(seenHosts['/api/fin/notifications/logs'], 'fin.choa.info');
    expect(find.text('하나카드 알림 자동 수집'), findsOneWidget);
    expect(find.text('취소반영'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(find.text('엑셀(.xlsx) / CSV 파일 선택'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(find.text('스타벅스 → 카페/간식'), findsOneWidget);
    expect(find.text('banksalad_202612.xlsx'), findsOneWidget);
    expect(find.textContaining('병합 3건'), findsOneWidget);

    // Switch Forui bottom nav -> Doc (Native 4-tab UI calling doc.choa.info)
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('Doc')),
    );
    await tester.pumpAndSettle();
    expect(seenHosts['/api/doc/posts'], 'doc.choa.info');
    expect(topSubTabs, findsOneWidget);
    expect(find.text('미국장 06:00 마감 기준 전략'), findsOneWidget);
    expect(find.text('임시 메모 초안'), findsOneWidget);

    // Open Doc native markdown reader and go back
    await tester.tap(find.text('미국장 06:00 마감 기준 전략'));
    await tester.pumpAndSettle();
    expect(find.text('체크리스트'), findsOneWidget);
    expect(find.byTooltip('공개 링크 복사'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Doc Tab 2: 탐색
    final docExploreTab = find.descendant(
      of: topSubTabs,
      matching: find.text('탐색'),
    );
    await tester.ensureVisible(docExploreTab);
    await tester.tap(docExploreTab);
    await tester.pumpAndSettle();
    expect(find.text('카테고리 폴더'), findsOneWidget);
    expect(find.text('태그 클라우드'), findsOneWidget);
    expect(find.text('#미국주식 (1)'), findsOneWidget);

    // Doc Tab 3: 글쓰기
    final docWriteTab = find.descendant(
      of: topSubTabs,
      matching: find.text('글쓰기'),
    );
    await tester.ensureVisible(docWriteTab);
    await tester.tap(docWriteTab);
    await tester.pumpAndSettle();
    expect(find.text('새 글 작성'), findsOneWidget);
    expect(find.text('사진 첨부'), findsOneWidget);
    expect(find.byTooltip('음성 입력'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('발행하기'), findsOneWidget);

    // Doc Tab 4: 보관함
    final docArchiveTab = find.descendant(
      of: topSubTabs,
      matching: find.text('보관함'),
    );
    await tester.ensureVisible(docArchiveTab);
    await tester.tap(docArchiveTab);
    await tester.pumpAndSettle();
    expect(find.text('고정 (1)'), findsOneWidget);
    expect(find.text('임시 (1)'), findsOneWidget);
    expect(find.text('공개 (1)'), findsOneWidget);
    expect(find.text('고정 해제'), findsOneWidget);

    // Switch Forui bottom nav -> Stock (Native 6-tab UI)
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('Stock')),
    );
    await tester.pumpAndSettle();
    expect(seenHosts['/api/main/portfolio'], 'stock.choa.info');
    expect(topSubTabs, findsOneWidget);

    // Portfolio tab loaded
    expect(find.text('보유 미국 주식'), findsOneWidget);
    expect(find.text('엔비디아'), findsOneWidget);
    expect(find.text('\$15,000.50'), findsOneWidget);

    // Switch to Watchlist tab
    final stockWatchTab = find.descendant(
      of: topSubTabs,
      matching: find.text('관심 종목'),
    );
    await tester.ensureVisible(stockWatchTab);
    await tester.tap(stockWatchTab);
    await tester.pumpAndSettle();
    expect(find.text('내 관심 종목 (1)'), findsOneWidget);
    expect(find.text('애플'), findsAtLeastNWidgets(1));

    // Switch to ETF tab
    final stockEtfTab = find.descendant(
      of: topSubTabs,
      matching: find.text('미국 ETF'),
    );
    await tester.ensureVisible(stockEtfTab);
    await tester.tap(stockEtfTab);
    await tester.pumpAndSettle();
    expect(find.text('ProShares UltraPro QQQ'), findsOneWidget);

    // Switch to Chart tab via Forui top sub-tab bar
    final stockChartTab = find.descendant(
      of: topSubTabs,
      matching: find.text('차트'),
    );
    await tester.ensureVisible(stockChartTab);
    await tester.tap(stockChartTab);
    await tester.pumpAndSettle();
    expect(seenHosts['/chart:last'], '1d:90d');
    expect(find.byType(CandlestickChart), findsOneWidget);
    expect(find.text('오늘 06:00 기준 · \$242.30'), findsOneWidget);
    expect(find.text('30일'), findsOneWidget);
    expect(find.text('90일'), findsOneWidget);
    expect(find.text('1년'), findsOneWidget);
    expect(find.text('3년'), findsOneWidget);
    expect(find.text('즐겨찾기 (1)'), findsAtLeastNWidgets(1));
    expect(find.text('애플 (AAPL)'), findsAtLeastNWidgets(1));
    expect(find.text('마이크로소프트 (MSFT)'), findsNothing);

    // Tap 3년 on 일봉 -> stays 1d with range=3y
    await tester.tap(find.text('3년'));
    await tester.pumpAndSettle();
    expect(seenHosts['/chart:last'], '1d:3y');
    expect(find.text('오늘 06:00 기준 · \$242.30'), findsOneWidget);

    // Tap 분봉 -> switches to 1m with 오늘/60/120/200 presets (default today), then tap 60 -> 1m:60, then 일봉 -> restores 1d:3y
    await tester.tap(find.text('분봉'));
    await tester.pumpAndSettle();
    expect(seenHosts['/chart:last'], '1m:today');
    expect(find.text('오늘'), findsAtLeastNWidgets(1));
    expect(find.text('60'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    await tester.tap(find.text('60'));
    await tester.pumpAndSettle();
    expect(seenHosts['/chart:last'], '1m:60');
    await tester.tap(find.text('일봉'));
    await tester.pumpAndSettle();
    // 1d:3y was just fetched (<15s ago), so fresh _chartCache serves it without a redundant HTTP request
    expect(seenHosts['/chart:last'], '1m:60');
    expect(find.text('3년'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('텔레그램 시세 알림 (AAPL)'), findsOneWidget);

    // Switch to Orderbook (호가) tab right next to Chart
    final stockOrderbookTab = find.descendant(
      of: topSubTabs,
      matching: find.text('호가'),
    );
    await tester.ensureVisible(stockOrderbookTab);
    await tester.tap(stockOrderbookTab);
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기 (1)'), findsAtLeastNWidgets(1));
    expect(find.text('마이크로소프트 (MSFT)'), findsNothing);
    expect(find.text('실시간 WS · 1초'), findsOneWidget);
    expect(find.text('수신 매도 3 · 매수 3'), findsOneWidget);
    expect(find.text('가격 · 등락률'), findsOneWidget);
    // Real quotes + tick-padded 5호가 (위 5 + 아래 5 = 10호가) + center change%
    expect(find.text('\$245.67'), findsOneWidget); // padded 5th ask (+0.02 from 245.65)
    expect(find.text('\$245.55'), findsAtLeastNWidgets(1));
    expect(find.text('+1.34%'), findsAtLeastNWidgets(1)); // (245.55 - 242.30) / 242.30
    expect(find.text('\$245.50'), findsAtLeastNWidgets(1));
    expect(find.text('+1.32%'), findsAtLeastNWidgets(1)); // (245.50 - 242.30) / 242.30
    expect(find.text('\$245.38'), findsOneWidget); // padded 5th bid (-0.02 from 245.40)

    // Switch to 10호가 mode (위 10 + 아래 10 = 20호가) and verify zero overflow on S24
    await tester.tap(find.text('10호가'));
    await tester.pumpAndSettle();
    expect(find.text('\$245.72'), findsOneWidget); // padded 10th ask

    // Switch back to 5호가 and scroll to verify live trades card
    await tester.tap(find.text('5호가'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('실시간 체결 (2)'), findsOneWidget);
    expect(find.text('\$245.52'), findsAtLeastNWidgets(1));

    // Switch Forui bottom nav back to 홈 and verify chat state preserved
    await tester.tap(
      find.descendant(of: bottomNav, matching: find.text('홈')),
    );
    await tester.pumpAndSettle();
    expect(find.text('오늘 서울은 맑고 3도입니다. 따뜻하게 입으세요!'), findsOneWidget);
    expect(topSubTabs, findsNothing);

    // Open Material 3 profile sheet -> switch to Dark Mode -> verify Theme switches to dark cleanly on 360dp S24
    await tester.tap(find.byKey(const ValueKey<String>('choa_profile_btn')));
    await tester.pumpAndSettle();
    expect(find.text('화면 테마'), findsOneWidget);
    await tester.tap(find.text('다크'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    final darkElement = tester.element(bottomNav);
    expect(Theme.of(darkElement).brightness, Brightness.dark);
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

  test('SharedDocDraft.fromMap parses YouTube URL and image Android shares cleanly', () {
    final ytDraft = SharedDocDraft.fromMap({
      'subject': '엔비디아 실적 분석',
      'text': 'https://youtu.be/abc12345 참고 영상',
      'receivedAtMs': 1797575640000,
    });
    expect(ytDraft.title, '엔비디아 실적 분석');
    expect(ytDraft.category, '독서 · 스크랩');
    expect(ytDraft.tags, containsAll(['스크랩', '유튜브']));
    expect(ytDraft.body, contains('[원본 링크](https://youtu.be/abc12345)'));
    expect(ytDraft.body, contains('> 참고 영상'));
    expect(ytDraft.hasImage, isFalse);

    final imgDraft = SharedDocDraft.fromMap({
      'subject': '',
      'text': '',
      'imageFilename': 'chart.png',
      'imageMimeType': 'image/png',
      'imageBase64': 'iVBORw0KGgo=',
      'receivedAtMs': 1797575640000,
    });
    expect(imgDraft.hasImage, isTrue);
    expect(imgDraft.imageFilename, 'chart.png');
    expect(imgDraft.tags, contains('이미지'));
  });

  testWidgets('FinFixedTab supports month arrow switching and Add/Edit/Delete on S24 (360dp)', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'choa_session_token': 'mock_token_123',
      'choa_session_username': 'choadev',
      'choa_session_display_name': '초아',
    });

    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final seenDashboardMonths = <String>[];
    final fixedItems = <Map<String, Object?>>[
      {
        'id': 101,
        'tx_date': '2026-12-05',
        'merchant': '넷플릭스',
        'category': '구독/고정비',
        'amount': 17000,
        'payment_method_name': '신한카드',
        'memo': '스탠다드',
        'is_fixed': true,
        'installment_months': 1,
        'installment_current': 1,
      },
    ];
    Map<String, dynamic>? lastPostBody;
    Map<String, dynamic>? lastPatchBody;
    int? deletedTxId;

    final mockClient = MockClient((http.Request req) async {
      final path = req.url.path;
      if (path == '/api/fin/dashboard' && req.method == 'GET') {
        final m = req.url.queryParameters['month'] ?? '2026-12';
        seenDashboardMonths.add(m);
        return http.Response(
          jsonEncode({
            'month': m,
            'months': [
              {'month': '2026-12', 'count': 12},
              {'month': '2026-11', 'count': 8},
            ],
            'budget': {'yearMonth': m, 'monthlyBudget': 2500000},
            'kpi': {
              'totalExpense': 1000000,
              'totalIncome': 4000000,
              'netCashflow': 3000000,
              'totalTransferOut': 0,
              'fixedExpense': fixedItems.fold<int>(
                0,
                (s, e) => s + ((e['amount'] as int?) ?? 0),
              ),
              'fixedSharePct': 10.0,
              'prevExpense': 900000,
              'expenseCount': 10,
              'uncategorizedCount': 0,
            },
            'categories': const [],
            'methods': const [],
            'trend': const [],
            'fixedItems': fixedItems,
            'recurringMerchants': const [],
            'allPaymentMethods': [
              {'name': '신한카드', 'method_type': 'credit_card', 'color': '#3182f6'},
            ],
            'availableCategories': ['구독/고정비', '주거/통신', '식사', '미분류'],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/transactions' && req.method == 'POST') {
        lastPostBody = jsonDecode(req.body) as Map<String, dynamic>;
        final created = {
          'id': 102,
          'tx_date': lastPostBody!['txDate'],
          'tx_time': '12:00:00',
          'tx_type': 'expense',
          'category': lastPostBody!['category'],
          'subcategory': '',
          'merchant': lastPostBody!['merchant'],
          'amount': -(lastPostBody!['amount'] as int),
          'currency': 'KRW',
          'payment_method_name': lastPostBody!['paymentMethodName'],
          'memo': lastPostBody!['memo'] ?? '',
          'is_fixed': lastPostBody!['isFixed'] == true,
          'installment_months': lastPostBody!['installmentMonths'] ?? 1,
          'installment_current': lastPostBody!['installmentCurrent'] ?? 1,
          'is_excluded': false,
        };
        fixedItems.add({
          'id': 102,
          'tx_date': created['tx_date'],
          'merchant': created['merchant'],
          'category': created['category'],
          'amount': lastPostBody!['amount'],
          'payment_method_name': created['payment_method_name'],
          'memo': created['memo'],
          'is_fixed': true,
          'installment_months': created['installment_months'],
          'installment_current': created['installment_current'],
        });
        return http.Response(
          jsonEncode({'item': created}),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/transactions/101' && req.method == 'PATCH') {
        lastPatchBody = jsonDecode(req.body) as Map<String, dynamic>;
        fixedItems[0]['merchant'] = lastPatchBody!['merchant'] ?? fixedItems[0]['merchant'];
        fixedItems[0]['amount'] = (lastPatchBody!['amount'] as int).abs();
        return http.Response(
          jsonEncode({
            'item': {
              'id': 101,
              'tx_date': lastPatchBody!['txDate'] ?? '2026-12-05',
              'tx_time': '12:00:00',
              'tx_type': 'expense',
              'category': lastPatchBody!['category'] ?? '구독/고정비',
              'subcategory': '',
              'merchant': fixedItems[0]['merchant'],
              'amount': lastPatchBody!['amount'],
              'currency': 'KRW',
              'payment_method_name': lastPatchBody!['paymentMethodName'] ?? '신한카드',
              'memo': lastPatchBody!['memo'] ?? '',
              'is_fixed': true,
              'installment_months': 1,
              'installment_current': 1,
              'is_excluded': false,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/transactions/101' && req.method == 'DELETE') {
        deletedTxId = 101;
        fixedItems.removeWhere((e) => e['id'] == 101);
        return http.Response(
          jsonEncode({'deletedId': 101}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{}', 200);
    });

    final api = ChoaApiClient(httpClient: mockClient);

    String selectedMonth = '2026-12';
    int refreshToken = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setHostState) {
            return Scaffold(
              body: FinFixedTab(
                api: api,
                isActive: true,
                selectedMonth: selectedMonth,
                refreshToken: refreshToken,
                onMonthChanged: (m) => setHostState(() => selectedMonth = m),
                onDataMutated: () => setHostState(() => refreshToken += 1),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.text('넷플릭스'), findsOneWidget);

    // 1. Tap previous month arrow -> 2026-11, then next month arrow -> 2026-12
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pumpAndSettle();
    expect(selectedMonth, '2026-11');
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(seenDashboardMonths, contains('2026-11'));

    await tester.tap(find.byTooltip('다음 달'));
    await tester.pumpAndSettle();
    expect(selectedMonth, '2026-12');
    expect(find.text('2026년 12월'), findsOneWidget);

    // 2. Add new fixed item
    await tester.tap(find.text('추가'));
    await tester.pumpAndSettle();
    expect(find.text('고정비 · 할부 추가'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '가맹점 / 고정비 항목명'),
      'SKT 통신비',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '금액 (원)'),
      '65000',
    );
    await tester.tap(find.text('고정비 추가'));
    await tester.pumpAndSettle();

    expect(lastPostBody?['merchant'], 'SKT 통신비');
    expect(lastPostBody?['amount'], 65000);
    expect(lastPostBody?['isFixed'], true);
    expect(find.text('SKT 통신비'), findsOneWidget);

    // 3. Edit existing fixed item (넷플릭스)
    await tester.tap(find.text('넷플릭스'));
    await tester.pumpAndSettle();
    expect(find.text('고정비 · 할부 수정'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, '금액 (원)'),
      '19000',
    );
    await tester.tap(find.text('변경 저장'));
    await tester.pumpAndSettle();
    expect(lastPatchBody?['amount'], -19000);

    // 4. Delete existing fixed item (넷플릭스)
    await tester.tap(find.text('넷플릭스'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.text('고정비 삭제'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(deletedTxId, 101);
    expect(find.text('넷플릭스'), findsNothing);
  });

  testWidgets('FinAssetsTab supports Add/Edit/Delete for assets and loans on S24 (360dp)', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'choa_session_token': 'mock_token_123',
      'choa_session_username': 'choadev',
      'choa_session_display_name': '초아',
    });

    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final assets = <Map<String, Object?>>[
      {
        'id': 1,
        'section': 'asset',
        'category': '자유입출금',
        'institution': '국민은행',
        'product_name': 'KB국민ONE통장',
        'principal': 0,
        'balance': 25000000,
        'interestRate': null,
      },
    ];
    final loans = <Map<String, Object?>>[
      {
        'id': 3,
        'section': 'loan',
        'category': '주택담보대출',
        'institution': '신한은행',
        'product_name': '신한 주택담보대출',
        'principal': 15000000,
        'balance': 10000000,
        'interestRate': 3.85,
      },
    ];
    Map<String, dynamic>? lastAssetPost;
    Map<String, dynamic>? lastLoanPatch;
    List<int>? lastReorderedIds;
    int? deletedAssetId;

    Map<String, Object?> buildAssetsPayload() {
      final assetSum = assets.fold<int>(0, (s, e) => s + (e['balance'] as int));
      final loanSum = loans.fold<int>(0, (s, e) => s + (e['balance'] as int));
      return {
        'snapshotDate': '2026-12-15',
        'totals': {
          'assets': assetSum,
          'investments': 0,
          'totalAssets': assetSum,
          'debts': loanSum,
          'loans': loanSum,
          'netWorth': assetSum - loanSum,
        },
        'assets': assets,
        'investments': const [],
        'debts': const [],
        'loans': loans,
      };
    }

    final mockClient = MockClient((http.Request req) async {
      final path = req.url.path;
      if (path == '/api/fin/assets' && req.method == 'GET') {
        return http.Response(
          jsonEncode(buildAssetsPayload()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/assets/reorder' && req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        lastReorderedIds = ((body['orderedIds'] as List<dynamic>?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList();
        final byId = {for (final a in assets) a['id'] as int: a};
        final reordered = <Map<String, Object?>>[];
        for (int i = 0; i < lastReorderedIds!.length; i++) {
          final item = byId[lastReorderedIds![i]];
          if (item != null) {
            item['sortOrder'] = (i + 1) * 10;
            reordered.add(item);
          }
        }
        if (reordered.isNotEmpty) {
          assets
            ..clear()
            ..addAll(reordered);
        }
        return http.Response(
          jsonEncode(buildAssetsPayload()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/assets' && req.method == 'POST') {
        lastAssetPost = jsonDecode(req.body) as Map<String, dynamic>;
        final created = {
          'id': 9,
          'section': lastAssetPost!['section'],
          'category': lastAssetPost!['category'] ?? '',
          'institution': lastAssetPost!['institution'] ?? '',
          'product_name': lastAssetPost!['productName'],
          'principal': lastAssetPost!['principal'] ?? 0,
          'balance': lastAssetPost!['balance'],
          'interestRate': lastAssetPost!['interestRate'],
        };
        if (created['section'] == 'loan') {
          loans.add(created);
        } else {
          assets.add(created);
        }
        return http.Response(
          jsonEncode({'item': created}),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/assets/3' && req.method == 'PATCH') {
        lastLoanPatch = jsonDecode(req.body) as Map<String, dynamic>;
        loans[0]['balance'] = lastLoanPatch!['balance'];
        loans[0]['interestRate'] = lastLoanPatch!['interestRate'];
        return http.Response(
          jsonEncode({'item': loans[0]}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path == '/api/fin/assets/3' && req.method == 'DELETE') {
        deletedAssetId = 3;
        loans.removeWhere((e) => e['id'] == 3);
        return http.Response(
          jsonEncode({'deletedId': 3}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{}', 200);
    });

    final api = ChoaApiClient(httpClient: mockClient);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FinAssetsTab(
            api: api,
            isActive: true,
            refreshToken: 0,
            onOpenUpload: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('KB국민ONE통장'), findsOneWidget);
    expect(find.text('신한 주택담보대출'), findsOneWidget);

    // 1. Add new asset via first [추가] button
    await tester.tap(find.text('추가').first);
    await tester.pumpAndSettle();
    expect(find.text('자산 추가'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, '상품명 / 계좌명'),
      '토스뱅크 비상금',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '현재 잔액 / 평가액 (원)'),
      '5000000',
    );
    await tester.tap(find.text('추가하기'));
    await tester.pumpAndSettle();
    expect(lastAssetPost?['productName'], '토스뱅크 비상금');
    expect(lastAssetPost?['balance'], 5000000);
    expect(find.text('토스뱅크 비상금'), findsOneWidget);

    // 1b. Move newly added asset (id 9) up above KB국민ONE통장 (id 1) via up arrow icon
    final kbYBefore = tester.getTopLeft(find.text('KB국민ONE통장')).dy;
    final tossYBefore = tester.getTopLeft(find.text('토스뱅크 비상금')).dy;
    expect(tossYBefore, greaterThan(kbYBefore));
    await tester.tap(find.byKey(const ValueKey<String>('fin_asset_up_9')));
    await tester.pumpAndSettle();
    expect(lastReorderedIds, [9, 1]);
    final kbYAfter = tester.getTopLeft(find.text('KB국민ONE통장')).dy;
    final tossYAfter = tester.getTopLeft(find.text('토스뱅크 비상금')).dy;
    expect(tossYAfter, lessThan(kbYAfter));

    // 2. Edit existing loan (신한 주택담보대출)
    await tester.tap(find.text('신한 주택담보대출'));
    await tester.pumpAndSettle();
    expect(find.text('대출 · 부채 수정'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, '남은 대출 잔액 (원)'),
      '9000000',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '연 금리 (%, 선택)'),
      '3.5',
    );
    await tester.tap(find.text('변경 저장'));
    await tester.pumpAndSettle();
    expect(lastLoanPatch?['balance'], 9000000);
    expect(lastLoanPatch?['interestRate'], 3.5);

    // 3. Delete existing loan (신한 주택담보대출)
    await tester.tap(find.text('신한 주택담보대출'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.text('항목 삭제'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(deletedAssetId, 3);
    expect(find.text('신한 주택담보대출'), findsNothing);
  });

  testWidgets(
    'Inline category change under 미분류 filter updates DB, removes row immediately, and refreshes inactive FinSummaryTab',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
        'choa_session_username': 'choadev',
        'choa_session_display_name': '초아',
      });

      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var txCategory = '미분류';
      var dashboardFetchCount = 0;
      Map<String, dynamic>? lastPatchBody;

      final mockClient = MockClient((http.Request req) async {
        final path = req.url.path;
        if (path == '/api/fin/dashboard' && req.method == 'GET') {
          dashboardFetchCount += 1;
          return http.Response(
            jsonEncode({
              'month': '2026-12',
              'months': [
                {'month': '2026-12', 'count': 1},
              ],
              'availableCategories': ['식사', '쇼핑', '미분류'],
              'kpis': {
                'totalExpense': 9000,
                'prevExpense': 0,
                'deltaPct': null,
                'totalIncome': 0,
                'fixedExpense': 0,
                'txCount': 1,
                'monthlyBudget': 2500000,
                'budgetRemaining': 2491000,
                'budgetPct': 0.4,
              },
              'budget': {
                'yearMonth': '2026-12',
                'monthlyBudget': 2500000,
                'isCustomForMonth': false,
                'categoryBudgets': const <String, int>{},
              },
              'categoryBudgetStatuses': const [],
              'budgetAlerts': const [],
              'categories': [
                {
                  'category': txCategory,
                  'amount': 9000,
                  'count': 1,
                  'sharePct': 100.0,
                },
              ],
              'methods': [
                {
                  'name': '원더카드2.0 FREE',
                  'amount': 9000,
                  'count': 1,
                  'sharePct': 100.0,
                },
              ],
              'allPaymentMethods': [
                {'id': 1, 'name': '원더카드2.0 FREE', 'method_type': 'card'},
              ],
              'trend': [
                {'month': '2026-12', 'amount': 9000},
              ],
              'fixedItems': const [],
              'recurringMerchants': const [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/fin/assets' && req.method == 'GET') {
          return http.Response(
            jsonEncode({
              'snapshotDate': null,
              'totals': {
                'assets': 0,
                'investments': 0,
                'totalAssets': 0,
                'debts': 0,
                'loans': 0,
                'netWorth': 0,
              },
              'assets': const [],
              'investments': const [],
              'debts': const [],
              'loans': const [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/fin/transactions' && req.method == 'GET') {
          final cat = req.url.queryParameters['category'] ?? 'ALL';
          final matches = cat == 'ALL' || cat == txCategory;
          final items = matches
              ? [
                  {
                    'id': 501,
                    'tx_date': '2026-12-18',
                    'tx_time': '12:10:00',
                    'tx_type': 'expense',
                    'category': txCategory,
                    'subcategory': '',
                    'merchant': '진짜진감자탕',
                    'amount': -9000,
                    'currency': 'KRW',
                    'payment_method_name': '원더카드2.0 FREE',
                    'memo': '[자동수집]',
                    'is_fixed': false,
                    'installment_months': 1,
                    'installment_current': 1,
                    'is_excluded': false,
                  },
                ]
              : const <Map<String, Object?>>[];
          return http.Response(
            jsonEncode({
              'total': items.length,
              'signedSum': matches ? -9000 : 0,
              'limit': 100,
              'offset': 0,
              'items': items,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/fin/transactions/501' && req.method == 'PATCH') {
          lastPatchBody = jsonDecode(req.body) as Map<String, dynamic>;
          txCategory = lastPatchBody!['category']?.toString() ?? txCategory;
          return http.Response(
            jsonEncode({
              'item': {
                'id': 501,
                'tx_date': '2026-12-18',
                'tx_time': '12:10:00',
                'tx_type': 'expense',
                'category': txCategory,
                'subcategory': '',
                'merchant': '진짜진감자탕',
                'amount': -9000,
                'currency': 'KRW',
                'payment_method_name': '원더카드2.0 FREE',
                'memo': '[자동수집]',
                'is_fixed': false,
                'installment_months': 1,
                'installment_current': 1,
                'is_excluded': false,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: mockClient);
      var activeTab = 0; // 0 = 요약, 1 = 내역
      var refreshToken = 0;
      late StateSetter hostSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (ctx, setHostState) {
              hostSetState = setHostState;
              return Scaffold(
                body: IndexedStack(
                  index: activeTab,
                  children: [
                    FinSummaryTab(
                      api: api,
                      isActive: activeTab == 0,
                      selectedMonth: '2026-12',
                      refreshToken: refreshToken,
                      onMonthChanged: (_) {},
                      onFilterTransactions: ({category, method}) {},
                      onOpenUpload: () {},
                      onDataMutated: () =>
                          setHostState(() => refreshToken += 1),
                    ),
                    FinTransactionsTab(
                      api: api,
                      isActive: activeTab == 1,
                      selectedMonth: '2026-12',
                      initialCategory: '미분류',
                      initialMethod: null,
                      refreshToken: refreshToken,
                      availableCategories: const ['식사', '쇼핑', '미분류'],
                      onClearExternalFilters: () {},
                      onDataMutated: () =>
                          setHostState(() => refreshToken += 1),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(dashboardFetchCount, 1);

      // Switch to 내역 tab (filtered to 미분류)
      hostSetState(() => activeTab = 1);
      await tester.pumpAndSettle();
      expect(find.text('진짜진감자탕'), findsOneWidget);
      expect(find.text('2026-12 · 전체 1개 중 1개 표시'), findsOneWidget);

      // Tap inline category pill and choose 식사
      await tester.tap(find.byKey(const ValueKey<String>('fin_tx_cat_501')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '식사'));
      await tester.pumpAndSettle();

      // DB PATCH sent, item immediately removed from 미분류 filter, SnackBar shown
      expect(lastPatchBody?['category'], '식사');
      expect(find.text('진짜진감자탕'), findsNothing);
      expect(find.text('2026-12 · 전체 0개 중 0개 표시'), findsOneWidget);
      expect(find.text("카테고리를 '식사'(으)로 변경했습니다."), findsOneWidget);

      // Switch back to 요약 tab — must reload dashboard because refreshToken changed while inactive
      hostSetState(() => activeTab = 0);
      await tester.pumpAndSettle();
      expect(dashboardFetchCount, 2);
    },
  );

  testWidgets(
    'FinTransactionsTab inline 삭제 button deletes immediately without confirmation popup',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
        'choa_session_username': 'choadev',
        'choa_session_display_name': '초아',
      });

      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var deleted = false;
      var mutatedCount = 0;

      final mockClient = MockClient((http.Request req) async {
        final path = req.url.path;
        if (path == '/api/fin/transactions' && req.method == 'GET') {
          final items = deleted
              ? const <Map<String, Object?>>[]
              : [
                  {
                    'id': 601,
                    'tx_date': '2026-12-18',
                    'tx_time': '12:10:00',
                    'tx_type': 'expense',
                    'category': '미분류',
                    'subcategory': '',
                    'merchant': '진짜진감자탕',
                    'amount': -9000,
                    'currency': 'KRW',
                    'payment_method_name': '원더카드2.0 FREE',
                    'memo': '[자동수집] · 원더카드2.0 FREE(3*4*) · 누적 180,680원',
                    'is_fixed': false,
                    'installment_months': 1,
                    'installment_current': 1,
                    'is_excluded': false,
                  },
                ];
          return http.Response(
            jsonEncode({
              'total': items.length,
              'signedSum': deleted ? 0 : -9000,
              'limit': 100,
              'offset': 0,
              'items': items,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/fin/transactions/601' && req.method == 'DELETE') {
          deleted = true;
          return http.Response(
            jsonEncode({'deletedId': 601}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FinTransactionsTab(
              api: api,
              isActive: true,
              selectedMonth: '2026-12',
              initialCategory: null,
              initialMethod: null,
              refreshToken: 0,
              availableCategories: const ['식사', '미분류'],
              onClearExternalFilters: () {},
              onDataMutated: () => mutatedCount += 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('진짜진감자탕'), findsOneWidget);
      expect(find.textContaining('[자동수집]'), findsNothing);
      expect(find.textContaining('누적 180,680원'), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('fin_tx_delete_601')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(deleted, isTrue);
      expect(mutatedCount, 1);
      expect(find.text('진짜진감자탕'), findsNothing);
      expect(find.text('진짜진감자탕 내역을 삭제했습니다.'), findsOneWidget);
    },
  );

  testWidgets(
    'EtfTab switches to unified all-group/all-category search on tsla query and restores browse tab on clear',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'test-token',
      });
      final requests = <Map<String, String>>[];

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/main/stocks/etfs') {
          final qp = req.url.queryParameters;
          requests.add(Map<String, String>.from(qp));
          final q = (qp['q'] ?? '').toLowerCase();
          if (q == 'tsla') {
            return http.Response(
              jsonEncode({
                'group': qp['group'] ?? 'all',
                'groupCounts': {'all': 3, 'index': 0, 'single': 3},
                'category': qp['category'] ?? 'all',
                'counts': {
                  'all': 3,
                  '4x': 0,
                  '3x': 0,
                  '2x': 1,
                  '1x': 0,
                  '-1x': 1,
                  '-2x': 0,
                  '-3x': 0,
                  'other': 1,
                },
                'total': 3,
                'items': [
                  {
                    'symbol': 'TSLL',
                    'name': '디렉시온 데일리 테슬라 2배',
                    'market': 'NASDAQ',
                    'currency': 'USD',
                    'securityType': 'FOREIGN_ETF',
                    'group': 'single',
                    'underlyingSymbol': 'TSLA',
                    'category': '2x',
                    'summary': '테슬라(TSLA) × 2',
                    'lastPrice': '21.50',
                    'changeAmount': '1.20',
                    'changePercent': '5.91',
                    'isFavorite': false,
                  },
                  {
                    'symbol': 'TSLS',
                    'name': 'Direxion Daily TSLA Bear 1X Shares',
                    'market': 'NASDAQ',
                    'currency': 'USD',
                    'securityType': 'FOREIGN_ETF',
                    'group': 'single',
                    'underlyingSymbol': 'TSLA',
                    'category': '-1x',
                    'summary': '테슬라(TSLA) × -1 인버스',
                    'lastPrice': '8.40',
                    'changeAmount': '-0.25',
                    'changePercent': '-2.89',
                    'isFavorite': false,
                  },
                  {
                    'symbol': 'TSLY',
                    'name': '일드맥스 테슬라 옵션 인컴',
                    'market': 'AMEX',
                    'currency': 'USD',
                    'securityType': 'FOREIGN_ETF',
                    'group': 'single',
                    'underlyingSymbol': 'TSLA',
                    'category': 'other',
                    'summary': '테슬라(TSLA) 커버드콜 월배당',
                    'lastPrice': '14.20',
                    'changeAmount': '0.15',
                    'changePercent': '1.07',
                    'isFavorite': true,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'group': qp['group'] ?? 'index',
              'groupCounts': {'all': 5300, 'index': 4900, 'single': 400},
              'category': qp['category'] ?? '3x',
              'counts': {
                'all': 4900,
                '4x': 2,
                '3x': 40,
                '2x': 120,
                '1x': 4200,
                '-1x': 30,
                '-2x': 25,
                '-3x': 24,
                'other': 459,
              },
              'total': 1,
              'items': [
                {
                  'symbol': 'TQQQ',
                  'name': '프로셰어즈 울트라프로 QQQ',
                  'market': 'NASDAQ',
                  'currency': 'USD',
                  'securityType': 'FOREIGN_ETF',
                  'group': 'index',
                  'underlyingSymbol': 'QQQ',
                  'category': '3x',
                  'summary': 'QQQ × 3 · 나스닥 100 3배',
                  'lastPrice': '85.00',
                  'changeAmount': '2.00',
                  'changePercent': '2.41',
                  'isFavorite': false,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EtfTab(
              api: api,
              isActive: true,
              onSelectSymbol: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial browse loads index / 3x
      expect(requests.last['group'], 'index');
      expect(requests.last['category'], '3x');
      expect(find.text('프로셰어즈 울트라프로 QQQ'), findsOneWidget);

      // Typing "tsla" auto-switches to unified group=all, category=all
      await tester.enterText(find.byType(TextField), 'tsla');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(requests.last['q'], 'tsla');
      expect(requests.last['group'], 'all');
      expect(requests.last['category'], 'all');
      expect(find.text('"tsla" 관련 ETF · 전체 (3)'), findsOneWidget);
      expect(find.text('디렉시온 데일리 테슬라 2배'), findsOneWidget);
      expect(find.text('Direxion Daily TSLA Bear 1X Shares'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('일드맥스 테슬라 옵션 인컴'), findsOneWidget);

      // Scroll back to top and clear search -> restores previous index / 3x browse tab
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pumpAndSettle();

      expect(requests.last['q'], '');
      expect(requests.last['group'], 'index');
      expect(requests.last['category'], '3x');
    },
  );

  test('computeSmaSeries calculates rolling moving averages accurately', () {
    final candles = [
      for (int i = 0; i < 6; i++)
        CandlePointData(
          timestamp: '2026-12-0${i + 1}T00:00:00Z',
          epochSeconds: 1796000000 + i * 86400,
          open: (i + 1) * 10.0,
          high: (i + 1) * 10.0 + 2,
          low: (i + 1) * 10.0 - 2,
          close: (i + 1) * 10.0,
          volume: 1000,
        ),
    ];

    final sma3 = computeSmaSeries(candles, 3);
    expect(sma3, [null, null, 20.0, 30.0, 40.0, 50.0]);
    expect(computeSmaSeries(candles, 20), List<double?>.filled(6, null));

    final warmup = candles.sublist(0, 3);
    final visible = candles.sublist(3);
    final sma4WithWarmup = computeSmaSeries(
      visible,
      4,
      warmupCandles: warmup,
    );
    expect(sma4WithWarmup, [25.0, 35.0, 45.0]);
  });

  testWidgets(
    'ChartTab renders moving average chips and allows editing MA periods via settings sheet',
    (WidgetTester tester) async {
      final api = ChoaApiClient(httpClient: _createMockHttpClient());

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChartTab(
              api: api,
              symbol: 'AAPL',
              isActive: true,
              onSymbolChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default MA chips are shown
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_5')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_20')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_60')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_120')), findsOneWidget);

      // Open MA settings sheet and change MA5 -> MA10
      await tester.tap(find.byKey(const ValueKey<String>('chart_ma_settings_btn')));
      await tester.pumpAndSettle();

      expect(find.text('이동평균선(MA) 설정'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('ma_period_field_0')),
        '10',
      );
      await tester.tap(find.byKey(const ValueKey<String>('ma_settings_apply_btn')));
      await tester.pumpAndSettle();

      // MA10 chip now replaces MA5
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_10')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('chart_ma_chip_5')), findsNothing);
    },
  );

  testWidgets(
    'FinTransactionsTab shows 500 items initially and increments by 500 with total/shown progress',
    (WidgetTester tester) async {
      const totalItems = 1035;
      final recordedRequests = <Map<String, String>>[];
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/fin/transactions') {
          recordedRequests.add(Map<String, String>.from(request.url.queryParameters));
          final limit = int.tryParse(request.url.queryParameters['limit'] ?? '500') ?? 500;
          final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
          final end = (offset + limit).clamp(0, totalItems);
          final batch = <Map<String, dynamic>>[
            for (int i = offset; i < end; i++)
              {
                'id': i + 1,
                'tx_date': '2026-12-18',
                'tx_time': '12:00',
                'tx_type': 'expense',
                'category': '식비',
                'merchant': '가맹점 ${i + 1}',
                'amount': -5000,
                'payment_method_name': '하나카드',
                'is_excluded': false,
              },
          ];
          return http.Response(
            jsonEncode({
              'total': totalItems,
              'signedSum': -totalItems * 5000,
              'items': batch,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FinTransactionsTab(
              api: api,
              isActive: true,
              selectedMonth: '2026-12',
              initialCategory: null,
              initialMethod: null,
              refreshToken: 0,
              onClearExternalFilters: () {},
              onDataMutated: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial request uses limit=500, offset=0
      expect(recordedRequests.last['limit'], '500');
      expect(recordedRequests.last['offset'], '0');
      expect(find.textContaining('전체 1035개 중 500개 표시'), findsOneWidget);

      // Scroll to bottom button and tap (+500개)
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('fin_tx_load_more_btn')),
        3000,
        maxScrolls: 200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('전체 1035개 중 500개 표시 (+500개)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('fin_tx_load_more_btn')));
      await tester.pumpAndSettle();

      expect(recordedRequests.last['limit'], '500');
      expect(recordedRequests.last['offset'], '500');
      expect(find.textContaining('전체 1035개 중 1000개 표시'), findsAtLeastNWidgets(1));

      // Scroll to bottom button again (+35개) and tap
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('fin_tx_load_more_btn')),
        3000,
        maxScrolls: 200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('전체 1035개 중 1000개 표시 (+35개)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('fin_tx_load_more_btn')));
      await tester.pumpAndSettle();

      expect(recordedRequests.last['limit'], '500');
      expect(recordedRequests.last['offset'], '1000');

      // All 1035 shown -> load more button replaced by completion label
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('fin_tx_all_shown_label')),
        3000,
        maxScrolls: 200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byKey(const ValueKey<String>('fin_tx_load_more_btn')), findsNothing);
      expect(find.text('전체 1035개 중 1035개 모두 표시'), findsOneWidget);
    },
  );

  testWidgets(
    'FinTransactionsTab category manager up/down arrows reorder DB and sync category filter order',
    (WidgetTester tester) async {
      final cats = <Map<String, dynamic>>[
        {'id': 1, 'name': '소득', 'sortOrder': 10, 'txCount': 2, 'monthTxCount': 1, 'isProtected': false},
        {'id': 2, 'name': '식사', 'sortOrder': 20, 'txCount': 5, 'monthTxCount': 3, 'isProtected': false},
        {'id': 3, 'name': '미분류', 'sortOrder': 30, 'txCount': 1, 'monthTxCount': 1, 'isProtected': true},
      ];
      List<dynamic>? lastOrderedIds;
      List<String> latestSyncedNames = const [];

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/fin/transactions') {
          return http.Response(
            jsonEncode({'total': 0, 'signedSum': 0, 'items': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/api/fin/categories' && request.method == 'GET') {
          return http.Response(
            jsonEncode({'month': '2026-12', 'items': cats}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/api/fin/categories/reorder' && request.method == 'PUT') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          lastOrderedIds = body['orderedIds'] as List<dynamic>?;
          final byId = {for (final c in cats) c['id'] as int: c};
          final reordered = <Map<String, dynamic>>[];
          for (final rawId in lastOrderedIds ?? const []) {
            final item = byId[rawId as int];
            if (item != null) reordered.add(item);
          }
          cats
            ..clear()
            ..addAll(reordered);
          return http.Response(
            jsonEncode({'month': '2026-12', 'items': cats}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FinTransactionsTab(
              api: api,
              isActive: true,
              selectedMonth: '2026-12',
              initialCategory: null,
              initialMethod: null,
              refreshToken: 0,
              availableCategories: const ['소득', '식사', '미분류'],
              onCategoriesChanged: (names) => latestSyncedNames = names,
              onClearExternalFilters: () {},
              onDataMutated: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open category filter picker -> tap 수정 -> opens category manager
      await tester.tap(find.text('카테고리 ▾'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('fin_cat_filter_edit_btn')));
      await tester.pumpAndSettle();

      // Move 식사 (id=2) up above 소득 (id=1)
      await tester.tap(find.byKey(const ValueKey<String>('fin_cat_up_2')));
      await tester.pumpAndSettle();

      expect(lastOrderedIds, [2, 1, 3]);
      expect(latestSyncedNames, ['식사', '소득', '미분류']);

      // Close manager and re-open category filter picker -> 식사 appears before 소득
      await tester.tap(find.text('완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('카테고리 ▾'));
      await tester.pumpAndSettle();

      final mealX = tester.getTopLeft(find.widgetWithText(ChoiceChip, '식사')).dx;
      final incomeX = tester.getTopLeft(find.widgetWithText(ChoiceChip, '소득')).dx;
      expect(mealX, lessThan(incomeX));
    },
  );

  testWidgets(
    'Top service switcher opens work.choa.info basic workspace page cleanly',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
        'choa_last_username': 'choadev',
      });

      final seenHosts = <String, String>{};
      final baseMock = _createMockHttpClient(seenHosts: seenHosts);
      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/me') {
          return http.Response(
            jsonEncode({
              'authenticated': true,
              'username': 'choadev',
              'displayName': '초아',
              'tokenPreview': 'mock_tok..._123',
              'expiresAt': '2026-12-22T00:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/check') {
          seenHosts['/api/work/google/check'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'checkedAt': '2026-12-21T05:00:00Z',
              'status': {
                'configured': true,
                'connected': true,
                'email': 'choa.work@gmail.com',
                'missingServices': const <String>[],
              },
              'services': {
                'calendar': {
                  'ok': true,
                  'code': 'OK',
                  'count': 1,
                  'summary': '기본 캘린더 · 향후 14일 일정 1건',
                  'items': const [],
                },
                'tasks': {
                  'ok': true,
                  'code': 'OK',
                  'count': 1,
                  'summary': '목록 1개 · 미완료 할 일 1건',
                  'items': [
                    {'id': 't1', 'title': '캘린더 테스트 완료', 'listTitle': '업무'},
                  ],
                },
                'drive': {
                  'ok': true,
                  'code': 'OK',
                  'count': 1,
                  'summary': '최근 수정 파일 1건 조회됨',
                  'items': [
                    {'id': 'f1', 'name': '업무계획.gdoc', 'owner': '초아'},
                  ],
                },
                'gmail': {
                  'ok': true,
                  'code': 'OK',
                  'count': 1,
                  'summary': '최근 메일 1건 (안 읽음 1건)',
                  'items': [
                    {'id': 'm1', 'subject': '주간 회의 안내', 'from': 'pm@example.com'},
                  ],
                },
                'youtube': {
                  'ok': true,
                  'code': 'OK',
                  'count': 2,
                  'summary': '재생목록 1개 · 영상 1건 · 구독 1개',
                  'items': [
                    {
                      'id': 'vid1',
                      'title': 'AI 에이전트 정리',
                      'channelTitle': 'Tech Lab',
                      'url': 'https://www.youtube.com/watch?v=vid1',
                    },
                  ],
                },
                'maps': {
                  'ok': true,
                  'code': 'OK',
                  'count': 1,
                  'summary': "Places API 정상 · 기본 출발지 '서울역'",
                  'items': const [],
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/calendar') {
          seenHosts['/api/work/google/calendar'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'calendarSummary': '초아 캘린더',
              'count': 1,
              'events': [
                {
                  'id': 'ev1',
                  'summary': '주간 업무 회의',
                  'date': '2026-12-21',
                  'start': '2026-12-21T10:00:00+09:00',
                  'end': '2026-12-21T11:00:00+09:00',
                  'allDay': false,
                  'location': '판교역',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/tasks') {
          seenHosts['/api/work/google/tasks'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'count': 1,
              'tasks': [
                {
                  'id': 't1',
                  'title': '캘린더 테스트 완료',
                  'listTitle': '업무',
                  'status': 'needsAction',
                  'due': '2026-12-22T00:00:00Z',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/gmail') {
          seenHosts['/api/work/google/gmail'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'count': 1,
              'messages': [
                {
                  'id': 'm1',
                  'subject': '주간 회의 안내',
                  'from': 'pm@example.com',
                  'date': 'Mon, 21 Dec 2026',
                  'snippet': '오늘 10시 판교역 회의실에서 진행됩니다.',
                  'unread': true,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/drive') {
          seenHosts['/api/work/google/drive'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'count': 1,
              'files': [
                {
                  'id': 'f1',
                  'name': '업무계획.gdoc',
                  'mimeType': 'application/vnd.google-apps.document',
                  'modifiedTime': '2026-12-21T03:00:00Z',
                  'owner': '초아',
                  'webViewLink': 'https://docs.google.com/document/d/f1',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/youtube') {
          seenHosts['/api/work/google/youtube'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'playlists': [
                {
                  'id': 'pl1',
                  'title': 'AI 강의',
                  'itemCount': 7,
                  'url': 'https://www.youtube.com/playlist?list=pl1',
                },
              ],
              'videos': [
                {
                  'id': 'vid1',
                  'title': 'AI 에이전트 정리',
                  'channelTitle': 'Tech Lab',
                  'duration': '12:00',
                  'url': 'https://www.youtube.com/watch?v=vid1',
                },
              ],
              'subscriptions': [
                {
                  'id': 'sub1',
                  'title': 'Google Developers',
                  'channelId': 'ch1',
                  'url': 'https://www.youtube.com/channel/ch1',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/maps/place') {
          seenHosts['/api/work/google/maps/place'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'places': [
                {
                  'id': 'p1',
                  'name': '판교역',
                  'address': '경기도 성남시 분당구 판교역로 160',
                  'rating': 4.5,
                  'mapsUri': 'https://maps.google.com/?cid=999',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/google/maps/route') {
          seenHosts['/api/work/google/maps/route'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'found': true,
              'origin': '서울역',
              'destination': '판교역',
              'durationText': '33분',
              'distanceText': '21.4 km',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return baseMock.send(req).then(http.Response.fromStream);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ChoaApp(api: api));
      await tester.pumpAndSettle();

      final bottomNav = find.byKey(const ValueKey<String>('choa_bottom_nav'));
      final topSubTabs = find.byKey(const ValueKey<String>('choa_top_sub_tabs'));

      // Tap Work in Forui bottom navigation bar -> opens Tab 0 (요약)
      final workNav = find.descendant(
        of: bottomNav,
        matching: find.text('Work'),
      );
      expect(workNav, findsOneWidget);
      await tester.tap(workNav);
      await tester.pumpAndSettle();

      expect(find.text('work.choa.info'), findsOneWidget);
      expect(find.text('Choa Work'), findsOneWidget);
      expect(find.text('● 6/6 연동 정상'), findsOneWidget);
      expect(topSubTabs, findsOneWidget);
      expect(find.text('요약'), findsOneWidget);
      expect(find.text('일정·할일'), findsOneWidget);
      expect(find.text('메일'), findsOneWidget);
      expect(find.text('드라이브'), findsOneWidget);
      expect(find.text('유튜브'), findsOneWidget);
      expect(find.text('지도'), findsOneWidget);
      expect(seenHosts['/api/work/google/check'], 'work.choa.info');

      // Tap Calendar summary card -> jumps to Tab 1 (일정·할일)
      await tester.tap(find.byKey(const ValueKey<String>('work_summary_card_calendar')));
      await tester.pumpAndSettle();
      expect(seenHosts['/api/work/google/calendar'], 'work.choa.info');
      expect(seenHosts['/api/work/google/tasks'], 'work.choa.info');
      expect(find.text('주간 업무 회의'), findsOneWidget);
      expect(find.text('캘린더 테스트 완료'), findsOneWidget);

      // Switch to Tab 2 (메일)
      final mailSubTab = find.descendant(
        of: topSubTabs,
        matching: find.text('메일'),
      );
      await tester.ensureVisible(mailSubTab);
      await tester.tap(mailSubTab);
      await tester.pumpAndSettle();
      expect(seenHosts['/api/work/google/gmail'], 'work.choa.info');
      expect(find.text('주간 회의 안내'), findsOneWidget);

      // Switch to Tab 3 (드라이브)
      final driveSubTab = find.descendant(
        of: topSubTabs,
        matching: find.text('드라이브'),
      );
      await tester.ensureVisible(driveSubTab);
      await tester.tap(driveSubTab);
      await tester.pumpAndSettle();
      expect(seenHosts['/api/work/google/drive'], 'work.choa.info');
      expect(find.text('업무계획.gdoc'), findsOneWidget);

      // Switch to Tab 4 (유튜브)
      final ytSubTab = find.descendant(
        of: topSubTabs,
        matching: find.text('유튜브'),
      );
      await tester.ensureVisible(ytSubTab);
      await tester.tap(ytSubTab);
      await tester.pumpAndSettle();
      expect(seenHosts['/api/work/google/youtube'], 'work.choa.info');
      expect(find.text('AI 에이전트 정리'), findsOneWidget);
      expect(find.text('Doc 저장'), findsOneWidget);

      // Switch to Tab 5 (지도) with mocked GPS coordinates
      const locationChannel = MethodChannel('choa.info/location');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(locationChannel, (call) async {
            if (call.method == 'getCurrentLocation') {
              return <String, dynamic>{
                'ok': true,
                'lat': 37.3947,
                'lng': 127.1112,
                'accuracy': 12.0,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(locationChannel, null),
      );

      final mapsSubTab = find.descendant(
        of: topSubTabs,
        matching: find.text('지도'),
      );
      await tester.ensureVisible(mapsSubTab);
      await tester.tap(mapsSubTab);
      await tester.pumpAndSettle();
      expect(find.text('Google 지도'), findsOneWidget);
      expect(find.textContaining('현재 위치 (37.3947, 127.1112'), findsAtLeastNWidgets(1));
      final mapScroll = find
          .descendant(
            of: find.byKey(const ValueKey<String>('work_maps_list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('📍 판교역'),
        200,
        scrollable: mapScroll,
      );
      expect(find.text('📍 판교역'), findsOneWidget);

      // Tap calendar location chip -> searches with GPS bias & runs one-tap route
      await tester.tap(find.text('📍 판교역'));
      await tester.pumpAndSettle();
      expect(seenHosts['/api/work/google/maps/place'], 'work.choa.info');
      expect(seenHosts['/api/work/google/maps/route'], 'work.choa.info');
      expect(find.textContaining('33분'), findsAtLeastNWidgets(1));
    },
  );

  testWidgets(
    'Top service switcher opens me.choa.info test page cleanly on 360dp S24',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
        'choa_last_username': 'choadev',
      });

      final seenHosts = <String, String>{};
      final baseMock = _createMockHttpClient(seenHosts: seenHosts);
      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/me') {
          return http.Response(
            jsonEncode({
              'authenticated': true,
              'username': 'choadev',
              'displayName': '초아',
              'tokenPreview': 'mock_tok..._123',
              'expiresAt': '2026-12-22T00:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/status') {
          seenHosts['/api/me/status'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'service': 'me-choa-info',
              'today': '2026-12-21',
              'dbConfigured': true,
              'dbConnected': true,
              'metricsCount': 1,
              'garminApiConfigured': true,
              'workoutsCount': 1,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/health/summary') {
          seenHosts['/api/me/health/summary'] = req.url.host;
          return http.Response(
            jsonEncode({
              'ok': true,
              'dbConfigured': true,
              'garminApiConfigured': true,
              'garminTodayLive': true,
              'today': '2026-12-21',
              'stats': {
                'avgSteps7d': 8640,
                'avgSleepMinutes7d': 435,
                'latestRestingHr': 58,
                'latestWeightKg': 71.4,
                'totalWorkouts30d': 1,
                'workoutTotalMinutes': 36,
                'workoutTotalDistanceKm': 5.42,
                'workoutTotalCaloriesKcal': 345,
              },
              'dailyMetrics': [
                {
                  'id': 1,
                  'metric_date': '2026-12-21',
                  'source': 'garmin',
                  'steps': 8640,
                  'sleep_minutes': 435,
                  'resting_hr': 58,
                  'weight_kg': 71.4,
                  'raw_meta': {'liveToday': true, 'sleepScore': 82},
                },
              ],
              'workouts': [
                {
                  'id': 1,
                  'source': 'garmin',
                  'workout_type': 'running',
                  'title': '한강 아침 러닝 (테스트)',
                  'duration_minutes': 36,
                  'distance_km': 5.42,
                  'calories_kcal': 345,
                  'avg_hr': 148,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return baseMock.send(req).then(http.Response.fromStream);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ChoaApp(api: api));
      await tester.pumpAndSettle();

      final bottomNav = find.byKey(const ValueKey<String>('choa_bottom_nav'));
      final meNav = find.descendant(of: bottomNav, matching: find.text('Me'));
      expect(meNav, findsOneWidget);
      await tester.tap(meNav);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('choa_top_sub_tabs')),
        findsNothing,
      );
      expect(find.text('me.choa.info'), findsOneWidget);
      expect(find.text('● 오늘 실시간'), findsOneWidget);
      expect(find.text('8,640'), findsWidgets);
      expect(find.text('7시간 15분'), findsWidgets);
      expect(find.textContaining('Health Connect'), findsNothing);
      expect(seenHosts['/api/me/status'], 'me.choa.info');
      expect(seenHosts['/api/me/health/summary'], 'me.choa.info');
    },
  );

  testWidgets(
    'MeHomeTab renders Garmin Date-by-Date drilldown, switches dates/periods/trend metrics, and triggers Garmin sync',
    (WidgetTester tester) async {
      final requestedDays = <String>[];
      int garminSyncCalls = 0;

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/me/status') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'dbConnected': true,
              'garminApiConfigured': true,
              'today': '2026-12-21',
              'metricsCount': 2,
              'workoutsCount': 1,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/health/summary') {
          requestedDays.add(req.url.queryParameters['days'] ?? '14');
          return http.Response(
            jsonEncode({
              'ok': true,
              'dbConfigured': true,
              'garminApiConfigured': true,
              'garminTodayLive': true,
              'today': '2026-12-21',
              'stats': {
                'avgSteps7d': 9810,
                'avgSleepMinutes7d': 435,
                'latestRestingHr': 55,
                'latestWeightKg': 71.2,
                'latestBodyBattery': 74,
                'latestStressAvg': 28,
                'latestHrvMs': 64.5,
                'totalWorkouts30d': 1,
                'workoutTotalMinutes': 42,
                'workoutTotalDistanceKm': 6.5,
                'workoutTotalCaloriesKcal': 430,
              },
              'dailyMetrics': [
                {
                  'id': 2,
                  'metric_date': '2026-12-21',
                  'source': 'garmin',
                  'steps': 9420,
                  'sleep_minutes': 440,
                  'resting_hr': 55,
                  'active_kcal': 510,
                  'weight_kg': 71.2,
                  'body_fat_pct': 17.8,
                  'raw_meta': {
                    'liveToday': true,
                    'distanceKm': 7.45,
                    'floorsClimbed': 14,
                    'totalKcal': 2280,
                    'bodyBatteryCurrent': 74,
                    'bodyBatteryHighest': 92,
                    'bodyBatteryLowest': 31,
                    'bodyBatteryCharged': 61,
                    'bodyBatteryDrained': 18,
                    'stressAvg': 28,
                    'stressMax': 64,
                    'sleepScore': 84,
                    'sleepDeepMin': 95,
                    'sleepLightMin': 225,
                    'sleepRemMin': 105,
                    'sleepAwakeMin': 15,
                    'spo2Pct': 98.0,
                    'hrvMs': 64.5,
                    'hrvStatus': 'BALANCED',
                    'vo2Max': 47.2,
                  },
                },
                {
                  'id': 1,
                  'metric_date': '2026-12-20',
                  'source': 'garmin',
                  'steps': 10200,
                  'sleep_minutes': 430,
                  'resting_hr': 57,
                  'active_kcal': 580,
                  'weight_kg': 71.5,
                  'raw_meta': {
                    'garminFinalized': true,
                    'distanceKm': 8.1,
                    'bodyBatteryHighest': 88,
                    'bodyBatteryLowest': 26,
                    'stressAvg': 34,
                    'stressMax': 72,
                    'sleepScore': 79,
                    'sleepDeepMin': 88,
                    'sleepLightMin': 232,
                    'sleepRemMin': 95,
                    'sleepAwakeMin': 15,
                    'hrvMs': 61.0,
                  },
                },
              ],
              'workouts': [
                {
                  'id': 1,
                  'source': 'garmin',
                  'workout_type': 'running',
                  'title': '한강 인터벌 러닝',
                  'duration_minutes': 42,
                  'distance_km': 6.5,
                  'calories_kcal': 430,
                  'avg_hr': 152,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/garmin/sync' && req.method == 'POST') {
          garminSyncCalls += 1;
          return http.Response(
            jsonEncode({
              'ok': true,
              'syncMode': 'today_only',
              'todayDate': '2026-12-21',
              'backfilledPastDays': 0,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"ok":false}', 404);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: MeHomeTab(api: api, isActive: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default 7-day (1주일) period and today selected
      expect(requestedDays.first, '7');
      expect(find.text('기간 요약 (최근 1주일)'), findsOneWidget);
      expect(find.text('날짜별 상세'), findsOneWidget);
      expect(find.text('9,420보'), findsOneWidget);
      expect(find.text('Garmin 실시간'), findsWidgets);

      // Tap previous date in strip (12/20) -> updates selected day detail
      await tester.tap(find.text('12/20'));
      await tester.pumpAndSettle();
      expect(find.text('10,200보'), findsOneWidget);
      expect(find.text('Garmin DB'), findsWidgets);

      // Switch period to 1달 (30), 3달 (90), 1년 (365)
      await tester.tap(find.text('1달'));
      await tester.pumpAndSettle();
      expect(requestedDays, contains('30'));
      expect(find.text('기간 요약 (최근 1달)'), findsOneWidget);

      await tester.tap(find.text('3달'));
      await tester.pumpAndSettle();
      expect(requestedDays, contains('90'));
      expect(find.text('기간 요약 (최근 3달)'), findsOneWidget);

      await tester.tap(find.text('1년'));
      await tester.pumpAndSettle();
      expect(requestedDays, contains('365'));
      expect(find.text('기간 요약 (최근 1년)'), findsOneWidget);

      // Trigger Garmin sync button
      await tester.tap(find.text('Garmin 동기화'));
      await tester.pumpAndSettle();
      expect(garminSyncCalls, 1);
      expect(find.textContaining('실시간 데이터만 갱신 완료'), findsOneWidget);

      // Scroll down to verify Trend charts & switch metric to HRV
      final hrvChip = find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.text('HRV'),
      );
      await tester.scrollUntilVisible(
        hrvChip,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(hrvChip);
      await tester.pumpAndSettle();
      expect(find.text('Body Battery 추세'), findsOneWidget);

      await tester.tap(hrvChip);
      await tester.pumpAndSettle();
      expect(find.text('HRV (심박변이도) 추세'), findsOneWidget);

      // Scroll down to verify Workout totals strip & row
      await tester.scrollUntilVisible(
        find.text('한강 인터벌 러닝'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('총 1회'), findsOneWidget);
      expect(find.text('42분'), findsOneWidget);
      expect(find.text('6.5 km'), findsOneWidget);
      expect(find.textContaining('Health Connect'), findsNothing);
    },
  );

  testWidgets(
    'MeHomeTab opens daily detail/edit sheet on record tap and saves custom metric targets for chart reference lines',
    (WidgetTester tester) async {
      Map<String, dynamic>? savedDailyBody;
      Map<String, dynamic>? savedTargetsBody;
      int currentSteps = 9420;
      double currentWeight = 71.8;
      Map<String, dynamic> currentTargets = {};

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/me/status') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'dbConnected': true,
              'garminApiConfigured': true,
              'today': '2026-12-21',
              'metricsCount': 1,
              'workoutsCount': 0,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/health/summary') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'dbConfigured': true,
              'garminApiConfigured': true,
              'today': '2026-12-21',
              'targets': currentTargets,
              'stats': {},
              'dailyMetrics': [
                {
                  'id': 1,
                  'metric_date': '2026-12-21',
                  'source': 'garmin',
                  'steps': currentSteps,
                  'sleep_minutes': 440,
                  'resting_hr': 55,
                  'weight_kg': currentWeight,
                  'raw_meta': {
                    'bodyBatteryCurrent': 74,
                    'stressAvg': 28,
                    'hrvMs': 64.0,
                    if (savedDailyBody != null) 'userEdited': true,
                  },
                },
              ],
              'workouts': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/health/daily/2026-12-21' &&
            req.method == 'PUT') {
          savedDailyBody = jsonDecode(req.body) as Map<String, dynamic>;
          currentSteps = (savedDailyBody!['steps'] as num).round();
          currentWeight = (savedDailyBody!['weightKg'] as num).toDouble();
          return http.Response(
            jsonEncode({'ok': true, 'metric': savedDailyBody}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/me/health/targets' && req.method == 'PUT') {
          savedTargetsBody = jsonDecode(req.body) as Map<String, dynamic>;
          currentTargets = Map<String, dynamic>.from(
            savedTargetsBody!['targets'] as Map,
          );
          return http.Response(
            jsonEncode({'ok': true, 'targets': currentTargets}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"ok":false}', 404);
      });

      final api = ChoaApiClient(httpClient: mockClient);

      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: MeHomeTab(api: api, isActive: true)),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Targets modal, set custom target weight = 70.0kg, save
      await tester.tap(find.byKey(const ValueKey<String>('me_open_targets_btn')));
      await tester.pumpAndSettle();
      expect(find.text('지표별 목표 · 기준선 설정'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('target_weight')),
        '70.0',
      );
      await tester.tap(find.byKey(const ValueKey<String>('me_targets_save_btn')));
      await tester.pumpAndSettle();

      expect(savedTargetsBody, isNotNull);
      expect((savedTargetsBody!['targets'] as Map)['weight'], 70.0);
      expect(find.textContaining('목표 70.0kg'), findsWidgets);

      // 2. Scroll to daily records list, tap row -> opens full editable sheet -> edit steps & weight -> save
      final dailyRow = find.byKey(const ValueKey<String>('me_daily_row_2026-12-21'));
      await tester.scrollUntilVisible(
        dailyRow,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(dailyRow);
      await tester.pumpAndSettle();

      await tester.tap(dailyRow);
      await tester.pumpAndSettle();
      expect(find.textContaining('2026-12-21'), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey<String>('edit_steps')),
        '11500',
      );
      final weightField = find.byKey(const ValueKey<String>('edit_weightKg'));
      final sheetScrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      await tester.scrollUntilVisible(
        weightField,
        220,
        scrollable: sheetScrollable,
      );
      await tester.ensureVisible(weightField);
      await tester.pumpAndSettle();
      await tester.enterText(weightField, '70.5');

      await tester.tap(find.byKey(const ValueKey<String>('me_daily_save_btn')));
      await tester.pumpAndSettle();

      expect(savedDailyBody, isNotNull);
      expect(savedDailyBody!['steps'], 11500);
      expect(savedDailyBody!['weightKg'], 70.5);
      expect(find.text('직접 수정'), findsWidgets);
    },
  );

  testWidgets(
    'WatchlistTab supports custom sub-tabs (create, filter, rename, delete)',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
      });
      final groups = <Map<String, dynamic>>[
        {'id': 1, 'name': '기본', 'sortOrder': 0, 'count': 1},
      ];
      final items = <Map<String, dynamic>>[
        {
          'symbol': 'AAPL',
          'name': '애플',
          'market': 'NASDAQ',
          'currency': 'USD',
          'lastPrice': '245.50',
          'changeAmount': '3.20',
          'changePercent': '1.32',
          'groupId': 1,
          'groupName': '기본',
        },
      ];

      final client = MockClient((http.Request req) async {
        final path = req.url.path;
        if (path == '/api/main/watchlist' && req.method == 'GET') {
          return http.Response(
            jsonEncode({
              'updatedAt': '2026-12-31T01:00:00Z',
              'items': items,
              'groups': groups,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/main/alerts/watchlist') {
          return http.Response(
            jsonEncode({
              'enabled': false,
              'botConfigured': true,
              'chatIdConnected': true,
              'trackedCount': items.length,
              'tradingDate': '2026-12-31',
              'todaySentAlerts': const <String>[],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/main/watchlist/groups' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final created = {
            'id': 2,
            'name': body['name'],
            'sortOrder': 1,
            'count': 0,
          };
          groups.add(created);
          return http.Response(
            jsonEncode({'group': created, 'groups': groups}),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/main/watchlist/groups/2' && req.method == 'PATCH') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          groups[1]['name'] = body['name'];
          return http.Response(
            jsonEncode({'group': groups[1], 'groups': groups}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/main/watchlist/groups/2' && req.method == 'DELETE') {
          groups.removeWhere((g) => g['id'] == 2);
          return http.Response(
            jsonEncode({
              'deletedId': 2,
              'fallbackGroupId': 1,
              'movedCount': 0,
              'groups': groups,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: client);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: WatchlistTab(
              api: api,
              isActive: true,
              onSelectSymbol: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default tabs render
      expect(find.text('전체 (1)'), findsOneWidget);
      expect(find.text('기본 (1)'), findsOneWidget);
      expect(find.text('탭 추가'), findsOneWidget);
      expect(find.text('애플'), findsOneWidget);

      // Create a new tab '반도체'
      final addTabChip = find.widgetWithText(ActionChip, '탭 추가');
      await tester.ensureVisible(addTabChip);
      await tester.pumpAndSettle();
      await tester.tap(addTabChip);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '반도체');
      await tester.tap(find.text('생성'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, '반도체 (0)'), findsOneWidget);
      expect(find.text('선택 탭: 반도체'), findsOneWidget);
      expect(find.text('애플'), findsNothing);

      // Rename '반도체' -> 'AI'
      await tester.ensureVisible(find.text('이름 수정'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이름 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'AI');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, 'AI (0)'), findsOneWidget);
      expect(find.text('선택 탭: AI'), findsOneWidget);

      // Delete 'AI' tab -> falls back to '기본'
      await tester.ensureVisible(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, 'AI (0)'), findsNothing);
      expect(find.text('애플'), findsOneWidget);
    },
  );

  testWidgets(
    'WorkDriveTab loads My Drive root folders only by default and toggles search/folder cleanly on S24',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final seenQueries = <Map<String, String>>[];
      final client = MockClient((http.Request req) async {
        if (req.url.path == '/api/work/google/drive') {
          seenQueries.add(Map<String, String>.from(req.url.queryParameters));
          final q = req.url.queryParameters['q'] ?? '';
          if (q.isNotEmpty) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'count': 1,
                'files': [
                  {
                    'id': 'f-report',
                    'name': '2026 연간 리포트.pdf',
                    'mimeType': 'application/pdf',
                    'owner': 'A Cho',
                    'modifiedTime': '2026-12-28T08:06:00Z',
                    'webViewLink': 'https://drive.google.com/file/d/f-report/view',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'count': 2,
              'files': [
                {
                  'id': 'd-1',
                  'name': '.agents',
                  'mimeType': 'application/vnd.google-apps.folder',
                  'owner': 'A Cho',
                  'modifiedTime': '2026-12-28T08:06:00Z',
                  'webViewLink': 'https://drive.google.com/drive/folders/d-1',
                },
                {
                  'id': 'd-2',
                  'name': '00. Personal',
                  'mimeType': 'application/vnd.google-apps.folder',
                  'owner': 'A Cho',
                  'modifiedTime': '2026-12-10T13:04:00Z',
                  'webViewLink': 'https://drive.google.com/drive/folders/d-2',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: client);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(body: WorkDriveTab(api: api, isActive: true)),
        ),
      );
      await tester.pumpAndSettle();

      // Default call uses type=folder & rootOnly=1 & limit=100 (matching Web)
      expect(seenQueries.length, 1);
      expect(seenQueries.first['type'], 'folder');
      expect(seenQueries.first['rootOnly'], '1');
      expect(seenQueries.first['limit'], '100');
      expect(find.text('Google Drive · 폴더 2개'), findsOneWidget);
      expect(find.text('.agents'), findsOneWidget);
      expect(find.text('00. Personal'), findsOneWidget);
      // Old filter chips are removed
      expect(find.widgetWithText(ChoiceChip, '전체'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, '문서'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, '시트'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'PDF'), findsNothing);

      // Search omits type/rootOnly and returns matching files
      await tester.enterText(
        find.byKey(const ValueKey<String>('work_drive_search_input')),
        '리포트',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('work_drive_search_btn')),
      );
      await tester.pumpAndSettle();

      expect(seenQueries.length, 2);
      expect(seenQueries.last['q'], '리포트');
      expect(seenQueries.last.containsKey('rootOnly'), isFalse);
      expect(seenQueries.last.containsKey('type'), isFalse);
      expect(find.text('Google Drive · 검색 결과 1건'), findsOneWidget);
      expect(find.text('2026 연간 리포트.pdf'), findsOneWidget);

      // Tapping [폴더] clears search and returns to My Drive root folders
      await tester.tap(
        find.byKey(const ValueKey<String>('work_drive_folder_btn')),
      );
      await tester.pumpAndSettle();
      expect(seenQueries.length, 3);
      expect(seenQueries.last['type'], 'folder');
      expect(seenQueries.last['rootOnly'], '1');
      expect(find.text('00. Personal'), findsOneWidget);
    },
  );

  testWidgets(
    'WorkYouTubeTab renders 3 sub-tabs with search, Doc archive, and pagination on S24',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final seenQueries = <Map<String, String>>[];
      var archiveCalled = false;
      final client = MockClient((http.Request req) async {
        if (req.url.path == '/api/work/google/youtube') {
          final qp = Map<String, String>.from(req.url.queryParameters);
          seenQueries.add(qp);
          if (qp['section'] == 'videos' && qp['pageToken'] == 'tok-2') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'videos': [
                  {
                    'id': 'v-2',
                    'title': '추가 불러온 AI 영상',
                    'channelTitle': 'AI 랩',
                    'publishedAt': '2026-11-20T06:00:00Z',
                    'url': 'https://www.youtube.com/watch?v=v-2',
                  },
                ],
                'videosNextPageToken': null,
                'videosTotal': 2,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'videos': [
                {
                  'id': 'v-1',
                  'title': '확 바뀐 제미나이 가이드',
                  'channelTitle': '디꿀방',
                  'publishedAt': '2026-11-21T07:00:00Z',
                  'url': 'https://www.youtube.com/watch?v=v-1',
                },
              ],
              'videosNextPageToken': 'tok-2',
              'videosTotal': 2,
              'subscriptions': [
                {
                  'id': 's-1',
                  'title': '조코딩',
                  'description': '개발과 AI 채널',
                  'url': 'https://www.youtube.com/channel/UC1',
                },
                {
                  'id': 's-2',
                  'title': '슈카월드',
                  'description': '경제 이야기',
                  'url': 'https://www.youtube.com/channel/UC2',
                },
              ],
              'subscriptionsTotal': 2,
              'playlists': [
                {
                  'id': 'p-1',
                  'title': 'AI 공부 모음',
                  'itemCount': 12,
                  'url': 'https://www.youtube.com/playlist?list=p-1',
                },
              ],
              'playlistsTotal': 1,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/work/youtube/archive' &&
            req.method == 'POST') {
          archiveCalled = true;
          return http.Response(
            jsonEncode({'ok': true}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      final api = ChoaApiClient(httpClient: client);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(body: WorkYouTubeTab(api: api, isActive: true)),
        ),
      );
      await tester.pumpAndSettle();

      // Initial call requests limit=50, allSubscriptions=1, allPlaylists=1
      expect(seenQueries.first['limit'], '50');
      expect(seenQueries.first['allSubscriptions'], '1');
      expect(seenQueries.first['allPlaylists'], '1');

      // 3 sub-tabs render; Likes tab active by default
      expect(find.byKey(const ValueKey<String>('work_yt_tab_likes')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('work_yt_tab_subs')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('work_yt_tab_playlists')), findsOneWidget);
      expect(find.text('확 바뀐 제미나이 가이드'), findsOneWidget);
      expect(find.text('조코딩'), findsNothing);
      expect(find.text('AI 공부 모음'), findsNothing);

      // Pagination button loads page 2
      await tester.tap(
        find.byKey(const ValueKey<String>('work_yt_likes_more_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('추가 불러온 AI 영상'), findsOneWidget);

      // One-click Doc archive marks video as saved
      await tester.tap(find.text('Doc 저장').first);
      await tester.pumpAndSettle();
      expect(archiveCalled, isTrue);
      expect(find.text('저장됨'), findsOneWidget);

      // Switch to Subscriptions tab and filter via search
      await tester.tap(
        find.byKey(const ValueKey<String>('work_yt_tab_subs')),
      );
      await tester.pumpAndSettle();
      expect(find.text('조코딩'), findsOneWidget);
      expect(find.text('슈카월드'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('work_yt_search_input')),
        '경제',
      );
      await tester.pumpAndSettle();
      expect(find.text('슈카월드'), findsOneWidget);
      expect(find.text('조코딩'), findsNothing);

      // Clear search and switch to Playlists tab
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('work_yt_tab_playlists')),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI 공부 모음'), findsOneWidget);
      expect(find.text('동영상 12개'), findsOneWidget);
    },
  );

  test(
    'ChoaApiClient caches & deduplicates shared reads, reuses full watchlist, and fixes work/me auth & fallback',
    () async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
      });
      final counts = <String, int>{};
      final hitPaths = <String>[];
      var unauthorizedTriggered = 0;

      final client = ChoaApiClient(
        httpClient: MockClient((http.Request req) async {
          final key = '${req.method} ${req.url.host}${req.url.path}';
          counts[key] = (counts[key] ?? 0) + 1;
          hitPaths.add('${req.url.host}${req.url.path}?${req.url.query}');

          // Verify blanket no-cache headers are removed on regular JSON requests.
          expect(req.headers.containsKey('Cache-Control'), isFalse);
          expect(req.headers.containsKey('Pragma'), isFalse);

          if (req.url.path == '/api/main/watchlist' && req.method == 'GET') {
            return http.Response(
              jsonEncode({
                'updatedAt': '2026-12-31T06:00:00Z',
                'groups': [
                  {'id': 1, 'name': '기본', 'sortOrder': 0, 'count': 1},
                ],
                'items': [
                  {
                    'symbol': 'AAPL',
                    'name': '애플',
                    'market': 'NASDAQ',
                    'currency': 'USD',
                    'lastPrice': '250.00',
                    'groupId': 1,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/main/watchlist' && req.method == 'POST') {
            return http.Response('{}', 200);
          }

          if (req.url.path == '/api/fin/dashboard') {
            return http.Response(
              jsonEncode({
                'month': '2026-12',
                'months': [
                  {'month': '2026-12', 'count': 5},
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/work/google/youtube') {
            return http.Response(
              jsonEncode({'message': 'YouTube quota exceeded'}),
              503,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/work/google/calendar') {
            return http.Response(
              jsonEncode({'error': 'UNAUTHORIZED', 'message': '만료됨'}),
              401,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          return http.Response('{}', 200);
        }),
      );
      client.onUnauthorized = () => unauthorizedTriggered++;

      // 1. Concurrent full watchlist calls deduplicate AND subsequent includeQuotes=false reuses full cache.
      final parallel = await Future.wait([
        client.getWatchlist(includeQuotes: true),
        client.getWatchlist(includeQuotes: true),
      ]);
      expect(parallel[0].items.first.symbol, 'AAPL');
      expect(parallel[1].items.first.symbol, 'AAPL');
      final light = await client.getWatchlist(includeQuotes: false);
      expect(light.items.first.symbol, 'AAPL');
      expect(counts['GET stock.choa.info/api/main/watchlist'], 1);

      // Mutation invalidates watchlist cache so next read fetches again.
      await client.addToWatchlist(symbol: 'NVDA', name: '엔비디아');
      await client.getWatchlist(includeQuotes: true);
      expect(counts['GET stock.choa.info/api/main/watchlist'], 2);

      // forceRefresh bypasses cache.
      await client.getWatchlist(includeQuotes: true, forceRefresh: true);
      expect(counts['GET stock.choa.info/api/main/watchlist'], 3);

      // 2. FinDashboard default month null mirrors resolved '2026-12' for FinFixedTab reuse.
      await client.getFinDashboard();
      await client.getFinDashboard(month: '2026-12');
      expect(counts['GET fin.choa.info/api/fin/dashboard'], 1);

      // 3. getWorkYouTube must NOT fallback to broken /api/agent/google/youtube.
      await expectLater(
        client.getWorkYouTube(),
        throwsA(isA<ChoaApiException>()),
      );
      expect(
        hitPaths.any((p) => p.contains('/api/agent/google/youtube')),
        isFalse,
      );

      // 4. work.choa.info 401 must NOT fallback to choa.info AND must trigger onUnauthorized.
      await expectLater(
        client.getWorkCalendar(month: '2026-12'),
        throwsA(
          isA<ChoaApiException>().having((e) => e.isUnauthorized, '401', true),
        ),
      );
      expect(
        hitPaths.any((p) => p.contains('/api/agent/google/calendar')),
        isFalse,
      );
      expect(unauthorizedTriggered, 1);
    },
  );

  testWidgets(
    'ChoaApp renders MainShellScreen immediately from cached session and redirects on background 401',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'cached_token_abc',
        'choa_cached_session_user': jsonEncode({
          'authenticated': true,
          'username': 'choadev',
          'displayName': '초아',
          'tokenPreview': 'cached...abc',
        }),
      });

      final meCompleter = Completer<http.Response>();
      final api = ChoaApiClient(
        httpClient: MockClient((http.Request req) async {
          if (req.url.path == '/api/me') {
            return meCompleter.future;
          }
          if (req.url.path == '/api/agent/status') {
            return http.Response(
              jsonEncode({'configured': true, 'models': const []}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 200);
        }),
      );

      await tester.pumpWidget(ChoaApp(api: api));
      await tester.pump();
      await tester.pump();

      // MainShellScreen rendered optimistically while /api/me is still pending (no splash wait!).
      expect(find.byKey(const ValueKey<String>('choa_bottom_nav')), findsOneWidget);
      expect(find.text('로그인 상태를 확인하고 있습니다...'), findsNothing);

      // Background /api/me returns 401 -> redirects to LoginScreen.
      meCompleter.complete(
        http.Response(
          jsonEncode({'error': 'UNAUTHORIZED', 'message': '만료됨'}),
          401,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '로그인'), findsOneWidget);
    },
  );

  testWidgets(
    'DocExploreTab & DocVaultTab send summary=1 and DocReaderScreen fetches full post body on open',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
      });
      final summaryParams = <String?>[];
      var singlePostFetched = false;

      final api = ChoaApiClient(
        httpClient: MockClient((http.Request req) async {
          if (req.url.path == '/api/doc/posts') {
            summaryParams.add(req.url.queryParameters['summary']);
            return http.Response(
              jsonEncode({
                'totalAll': 1,
                'categoryCounts': {'투자 · 주식': 1},
                'defaultCategories': ['투자 · 주식', '미분류'],
                'tagCounts': [
                  {'tag': '미국주식', 'count': 1},
                ],
                'items': [
                  {
                    'id': 501,
                    'slug': 'summary-post',
                    'title': '요약 조회 글',
                    'category': '투자 · 주식',
                    'tags': ['미국주식'],
                    'status': 'published',
                    'visibility': 'private',
                    'is_pinned': true,
                    'created_at': '2026-12-31T01:00:00Z',
                    'updated_at': '2026-12-31T02:00:00Z',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path == '/api/doc/posts/501') {
            singlePostFetched = true;
            return http.Response(
              jsonEncode({
                'post': {
                  'id': 501,
                  'slug': 'summary-post',
                  'title': '요약 조회 글',
                  'category': '투자 · 주식',
                  'tags': ['미국주식'],
                  'body': '전체 본문이 정상 로드되었습니다.',
                  'status': 'published',
                  'visibility': 'private',
                  'is_pinned': true,
                  'created_at': '2026-12-31T01:00:00Z',
                  'updated_at': '2026-12-31T02:00:00Z',
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 200);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DocExploreTab(
              api: api,
              isActive: true,
              refreshToken: 0,
              onSelectCategory: (_) {},
              onSelectTag: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(summaryParams, contains('1'));
      expect(find.text('#미국주식 (1)'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DocVaultTab(
              api: api,
              isActive: true,
              refreshToken: 0,
              onEditPost: (_) {},
              onDataMutated: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('요약 조회 글'), findsOneWidget);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(singlePostFetched, isTrue);
      expect(find.text('전체 본문이 정상 로드되었습니다.'), findsOneWidget);
    },
  );

  testWidgets(
    'MeHomeTab period switch skips redundant getMeServiceStatus and reuses cached health summary',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
      });
      var statusCalls = 0;
      final summaryCallsByDays = <String, int>{};

      final api = ChoaApiClient(
        httpClient: MockClient((http.Request req) async {
          if (req.url.path == '/api/me/status') {
            statusCalls++;
            return http.Response(
              jsonEncode({
                'ok': true,
                'today': '2026-12-31',
                'garminApiConfigured': true,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path == '/api/me/health/summary') {
            final d = req.url.queryParameters['days'] ?? '7';
            summaryCallsByDays[d] = (summaryCallsByDays[d] ?? 0) + 1;
            return http.Response(
              jsonEncode({
                'ok': true,
                'today': '2026-12-31',
                'garminApiConfigured': true,
                'targets': const <String, Object?>{},
                'dailyMetrics': [
                  {
                    'metric_date': '2026-12-31',
                    'steps': 9500,
                    'sleep_minutes': 430,
                    'resting_hr': 56,
                  },
                ],
                'workouts': const <Object?>[],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 200);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MeHomeTab(api: api, isActive: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(statusCalls, 1);
      expect(summaryCallsByDays['7'], 1);

      // Switch 1주일 -> 2주일 -> 1주일: statusCalls must stay 1, and returning to 1주일 reuses 30s cache!
      await tester.tap(find.text('2주일'));
      await tester.pumpAndSettle();
      expect(statusCalls, 1);
      expect(summaryCallsByDays['14'], 1);

      await tester.tap(find.text('1주일'));
      await tester.pumpAndSettle();
      expect(statusCalls, 1);
      expect(summaryCallsByDays['7'], 1);
    },
  );

  test(
    'ChoaApiClient keeps past-month fin/calendar cached beyond 60s, extends me health TTL to 3m, and invalidates on writes or forceRefresh',
    () async {
      SharedPreferences.setMockInitialValues({
        'choa_session_token': 'mock_token_123',
      });
      var now = DateTime.utc(2026, 12, 15, 3, 0, 0); // 2026-12-15 12:00 KST
      final finHits = <String, int>{};
      final calHits = <String, int>{};
      var healthHits = 0;

      final client = ChoaApiClient(
        clock: () => now,
        httpClient: MockClient((http.Request req) async {
          if (req.url.path == '/api/fin/dashboard' && req.method == 'GET') {
            final month = req.url.queryParameters['month'] ?? 'default';
            finHits[month] = (finHits[month] ?? 0) + 1;
            return http.Response(
              jsonEncode({
                'month': month == 'default' ? '2026-12' : month,
                'months': [
                  {'month': '2026-12', 'count': 5},
                  {'month': '2026-01', 'count': 10},
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/fin/transactions/1' &&
              req.method == 'DELETE') {
            return http.Response('{}', 200);
          }

          if (req.url.path == '/api/work/google/calendar' &&
              req.method == 'GET') {
            final month = req.url.queryParameters['month'] ?? 'default';
            calHits[month] = (calHits[month] ?? 0) + 1;
            return http.Response(
              jsonEncode({'ok': true, 'events': const <Object?>[]}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/agent/google/disconnect' &&
              req.method == 'POST') {
            return http.Response(
              jsonEncode({'connected': false}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/me/health/summary' && req.method == 'GET') {
            healthHits++;
            return http.Response(
              jsonEncode({
                'ok': true,
                'today': '2026-12-15',
                'dailyMetrics': const <Object?>[],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          if (req.url.path == '/api/me/garmin/sync' && req.method == 'POST') {
            return http.Response(
              jsonEncode({'ok': true}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }

          return http.Response('{}', 200);
        }),
      );

      // 1. Past-month getFinDashboard('2026-01') stays cached > 60s (30m TTL), while current month expires after 30s.
      await client.getFinDashboard(month: '2026-01');
      await client.getFinDashboard(month: '2026-12');
      expect(finHits['2026-01'], 1);
      expect(finHits['2026-12'], 1);

      now = now.add(const Duration(seconds: 90));
      await client.getFinDashboard(month: '2026-01');
      await client.getFinDashboard(month: '2026-12');
      expect(finHits['2026-01'], 1);
      expect(finHits['2026-12'], 2);

      now = now.add(const Duration(minutes: 20));
      await client.getFinDashboard(month: '2026-01');
      expect(finHits['2026-01'], 1);

      // forceRefresh bypasses long-lived past-month cache.
      await client.getFinDashboard(month: '2026-01', forceRefresh: true);
      expect(finHits['2026-01'], 2);

      // Fin write invalidates past-month cache immediately.
      await client.deleteFinTransaction(1);
      await client.getFinDashboard(month: '2026-01');
      expect(finHits['2026-01'], 3);

      // Past-month cache expires after 30 minutes.
      now = now.add(const Duration(minutes: 31));
      await client.getFinDashboard(month: '2026-01');
      expect(finHits['2026-01'], 4);

      // 2. Past-month getWorkCalendar('2026-01') stays cached > 60s (30m TTL), while current month expires after 60s.
      await client.getWorkCalendar(month: '2026-01');
      await client.getWorkCalendar(month: '2026-12');
      expect(calHits['2026-01'], 1);
      expect(calHits['2026-12'], 1);

      now = now.add(const Duration(seconds: 90));
      await client.getWorkCalendar(month: '2026-01');
      await client.getWorkCalendar(month: '2026-12');
      expect(calHits['2026-01'], 1);
      expect(calHits['2026-12'], 2);

      now = now.add(const Duration(minutes: 20));
      await client.getWorkCalendar(month: '2026-01');
      expect(calHits['2026-01'], 1);

      // forceRefresh bypasses past-month calendar cache.
      await client.getWorkCalendar(month: '2026-01', forceRefresh: true);
      expect(calHits['2026-01'], 2);

      // Work write/disconnect invalidates past-month calendar cache immediately.
      await client.disconnectAgentGoogle();
      await client.getWorkCalendar(month: '2026-01');
      expect(calHits['2026-01'], 3);

      // Past-month calendar cache expires after 30 minutes.
      now = now.add(const Duration(minutes: 31));
      await client.getWorkCalendar(month: '2026-01');
      expect(calHits['2026-01'], 4);

      // 3. getMeHealthSummary stays cached beyond 60s (3m TTL) and invalidates on Garmin sync / forceRefresh.
      await client.getMeHealthSummary(days: 14);
      expect(healthHits, 1);

      now = now.add(const Duration(seconds: 90));
      await client.getMeHealthSummary(days: 14);
      expect(healthHits, 1);

      await client.getMeHealthSummary(days: 14, forceRefresh: true);
      expect(healthHits, 2);

      await client.syncMeGarmin(days: 14);
      await client.getMeHealthSummary(days: 14);
      expect(healthHits, 3);

      now = now.add(const Duration(minutes: 4));
      await client.getMeHealthSummary(days: 14);
      expect(healthHits, 4);
    },
  );
}




