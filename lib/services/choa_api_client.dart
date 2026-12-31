import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/choa_models.dart';
import '../models/doc_models.dart';
import '../models/fin_models.dart';

class ChoaApiException implements Exception {
  const ChoaApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this.retryAfterSeconds,
  });

  final int statusCode;
  final String message;
  final String? code;
  final int? retryAfterSeconds;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class _CacheEntry<T> {
  _CacheEntry(this.value, this.expiresAt);

  final T value;
  final DateTime expiresAt;

  bool isFreshAt(DateTime now) => now.isBefore(expiresAt);
}

/// REST API client for choa.info (portal auth), stock.choa.info (stock APIs),
/// fin.choa.info (personal ledger APIs), doc.choa.info (memo & blog APIs),
/// work.choa.info (workspace APIs), and me.choa.info (health & life APIs)
/// with shared CHOA_SESSION_TOKEN cookie.
class ChoaApiClient {
  ChoaApiClient({
    String? baseUrl,
    String? portalBaseUrl,
    String? stockBaseUrl,
    String? finBaseUrl,
    String? docBaseUrl,
    String? workBaseUrl,
    String? meBaseUrl,
    http.Client? httpClient,
    this.streamClientFactory,
    DateTime Function()? clock,
  })  : _portalBaseUrl = _stripTrailingSlash(
            portalBaseUrl ?? baseUrl ?? AppConfig.portalBaseUrl),
        _stockBaseUrl = _stripTrailingSlash(
            stockBaseUrl ?? baseUrl ?? AppConfig.stockBaseUrl),
        _finBaseUrl = _stripTrailingSlash(
            finBaseUrl ?? baseUrl ?? AppConfig.finBaseUrl),
        _docBaseUrl = _stripTrailingSlash(
            docBaseUrl ?? baseUrl ?? AppConfig.docBaseUrl),
        _workBaseUrl = _stripTrailingSlash(
            workBaseUrl ?? baseUrl ?? AppConfig.workBaseUrl),
        _meBaseUrl = _stripTrailingSlash(
            meBaseUrl ?? baseUrl ?? AppConfig.meBaseUrl),
        _http = httpClient ?? http.Client(),
        _clock = clock ?? DateTime.now;

  static String _stripTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  static const String _prefTokenKey = 'choa_session_token';
  static const String _prefUsernameKey = 'choa_last_username';
  static const String _prefCachedSessionUserKey = 'choa_cached_session_user';

  final String _portalBaseUrl;
  final String _stockBaseUrl;
  final String _finBaseUrl;
  final String _docBaseUrl;
  final String _workBaseUrl;
  final String _meBaseUrl;
  final http.Client _http;
  final http.Client Function()? streamClientFactory;
  final DateTime Function() _clock;

  String? _sessionToken;
  String? _lastUsername;
  UserSessionInfo? _cachedSessionUser;
  bool _initialized = false;

  final Map<String, _CacheEntry<dynamic>> _cache = {};
  final Map<String, Future<dynamic>> _inFlight = {};
  int _cacheInvalidationSeq = 0;

  void Function()? onUnauthorized;

  String get docBaseUrl => _docBaseUrl;
  String get workBaseUrl => _workBaseUrl;
  String get meBaseUrl => _meBaseUrl;
  String? get lastUsername => _lastUsername;
  String? get sessionToken => _sessionToken;
  UserSessionInfo? get cachedSessionUser => _cachedSessionUser;
  bool get hasSessionToken => _sessionToken != null && _sessionToken!.isNotEmpty;

  Map<String, String> get imageAuthHeaders {
    final token = _sessionToken;
    if (token == null || token.isEmpty) return const {};
    return {'Cookie': '${AppConfig.sessionCookieName}=$token'};
  }

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    _sessionToken = prefs.getString(_prefTokenKey);
    _lastUsername = prefs.getString(_prefUsernameKey);
    final rawCachedUser = prefs.getString(_prefCachedSessionUserKey);
    if (rawCachedUser != null && rawCachedUser.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCachedUser);
        if (decoded is Map<String, dynamic>) {
          final info = UserSessionInfo.fromJson(decoded);
          if (info.authenticated && info.username.isNotEmpty) {
            _cachedSessionUser = info;
          }
        }
      } catch (_) {
        // Ignore corrupted cached session JSON.
      }
    }
    _initialized = true;
  }

  /// Loads the persisted [UserSessionInfo] if a stored session token is also present.
  Future<UserSessionInfo?> loadCachedSession() async {
    await init();
    if (!hasSessionToken) return null;
    return _cachedSessionUser;
  }

  Future<void> _saveCachedSessionUser(UserSessionInfo? user) async {
    _cachedSessionUser = user;
    final prefs = await SharedPreferences.getInstance();
    if (user == null) {
      await prefs.remove(_prefCachedSessionUserKey);
    } else {
      await prefs.setString(
        _prefCachedSessionUserKey,
        jsonEncode(user.toJson()),
      );
    }
  }

  Future<void> _saveToken(String? token) async {
    _sessionToken = token;
    final prefs = await SharedPreferences.getInstance();
    if (token == null || token.isEmpty) {
      _cachedSessionUser = null;
      clearCache();
      await prefs.remove(_prefTokenKey);
      await prefs.remove(_prefCachedSessionUserKey);
    } else {
      await prefs.setString(_prefTokenKey, token);
    }
  }

  Future<void> _saveUsername(String username) async {
    _lastUsername = username;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUsernameKey, username);
  }

  Future<T> _cachedGet<T>(
    String key,
    Duration ttl,
    Future<T> Function() fetcher, {
    bool forceRefresh = false,
  }) {
    if (!forceRefresh) {
      final cached = _cache[key];
      if (cached != null && cached.isFreshAt(_clock())) {
        return Future<T>.value(cached.value as T);
      }
      final existing = _inFlight[key];
      if (existing != null) {
        return existing as Future<T>;
      }
    }

    final startSeq = _cacheInvalidationSeq;
    late final Future<T> future;
    future = () async {
      try {
        final value = await fetcher();
        if (_cacheInvalidationSeq == startSeq) {
          _cache[key] = _CacheEntry<T>(value, _clock().add(ttl));
        }
        return value;
      } finally {
        if (identical(_inFlight[key], future)) {
          _inFlight.remove(key);
        }
      }
    }();

    _inFlight[key] = future;
    return future;
  }

  void invalidateCachePrefix(String prefix) {
    _cacheInvalidationSeq++;
    _cache.removeWhere((key, _) => key.startsWith(prefix));
    _inFlight.removeWhere((key, _) => key.startsWith(prefix));
  }

  void clearCache() {
    _cacheInvalidationSeq++;
    _cache.clear();
    _inFlight.clear();
  }

  static bool _shouldFallbackWorkToPortal(Object error) {
    if (error is ChoaApiException) {
      if (error.isUnauthorized || error.code == 'TIMEOUT') {
        return false;
      }
      return error.statusCode == 404 ||
          error.statusCode == 502 ||
          error.statusCode == 503 ||
          error.statusCode == 504 ||
          error.code == 'NETWORK_ERROR';
    }
    return false;
  }

  static final RegExp _yearMonthRegex = RegExp(r'^\d{4}-\d{2}$');

  String _currentKstYearMonth() {
    final nowKst = _clock().toUtc().add(const Duration(hours: 9));
    return '${nowKst.year}-${nowKst.month.toString().padLeft(2, '0')}';
  }

  bool _isPastKstMonth(String month) {
    return _yearMonthRegex.hasMatch(month) &&
        month.compareTo(_currentKstYearMonth()) < 0;
  }

  /// Extracts CHOA_SESSION_TOKEN from a response's Set-Cookie header.
  static String? extractSessionTokenFromHeaders(Map<String, String> headers) {
    final setCookie = headers['set-cookie'] ?? headers['Set-Cookie'];
    if (setCookie == null || setCookie.isEmpty) return null;
    final match = RegExp(
      '${AppConfig.sessionCookieName}=([^;,]*)',
    ).firstMatch(setCookie);
    if (match == null) return null;
    return match.group(1)?.trim();
  }

  Map<String, String> _buildHeaders({bool jsonBody = false}) {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (jsonBody) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    final token = _sessionToken;
    if (token != null && token.isNotEmpty) {
      headers['Cookie'] = '${AppConfig.sessionCookieName}=$token';
    }
    return headers;
  }

  Uri _uri(
    String path, [
    Map<String, String>? queryParameters,
    bool usePortalHost = false,
    bool useFinHost = false,
    bool useDocHost = false,
    bool useWorkHost = false,
    bool useMeHost = false,
  ]) {
    final hostBase = useMeHost
        ? _meBaseUrl
        : useWorkHost
            ? _workBaseUrl
            : useDocHost
                ? _docBaseUrl
                : useFinHost
                    ? _finBaseUrl
                    : (usePortalHost ? _portalBaseUrl : _stockBaseUrl);
    final parsed = Uri.parse('$hostBase$path');
    if (queryParameters == null || queryParameters.isEmpty) return parsed;
    return parsed.replace(queryParameters: queryParameters);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    bool skipAuthRedirect = false,
    bool usePortalHost = false,
    bool useFinHost = false,
    bool useDocHost = false,
    bool useWorkHost = false,
    bool useMeHost = false,
    Duration? timeout,
  }) async {
    await init();
    final uri = _uri(
      path,
      query,
      usePortalHost,
      useFinHost,
      useDocHost,
      useWorkHost,
      useMeHost,
    );
    final headers = _buildHeaders(jsonBody: body != null);
    final effectiveTimeout = timeout ?? AppConfig.requestTimeout;

    late http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await _http
              .get(uri, headers: headers)
              .timeout(effectiveTimeout);
          break;
        case 'POST':
          response = await _http
              .post(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(effectiveTimeout);
          break;
        case 'PUT':
          response = await _http
              .put(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(effectiveTimeout);
          break;
        case 'PATCH':
          response = await _http
              .patch(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(effectiveTimeout);
          break;
        case 'DELETE':
          response = await _http
              .delete(uri, headers: headers)
              .timeout(effectiveTimeout);
          break;
        default:
          throw UnsupportedError('Unsupported HTTP method: $method');
      }
    } on TimeoutException {
      throw const ChoaApiException(
        statusCode: 0,
        code: 'TIMEOUT',
        message: '서버 응답 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.',
      );
    } catch (_) {
      throw const ChoaApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: '서버와 통신하는 중 오류가 발생했습니다. 네트워크 연결을 확인해 주세요.',
      );
    }

    // Update or clear stored session cookie if server sent Set-Cookie.
    final cookieToken = extractSessionTokenFromHeaders(response.headers);
    if (cookieToken != null) {
      await _saveToken(cookieToken.isEmpty ? null : cookieToken);
    }

    Map<String, dynamic> decoded = const {};
    if (response.bodyBytes.isNotEmpty) {
      try {
        final raw = jsonDecode(utf8.decode(response.bodyBytes));
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      } catch (_) {
        // Ignore non-JSON error pages (e.g. nginx/proxy HTML).
      }
    }

    if (response.statusCode == 401) {
      await _saveToken(null);
      if (!skipAuthRedirect) {
        onUnauthorized?.call();
      }
      throw ChoaApiException(
        statusCode: 401,
        code: decoded['error']?.toString() ?? 'UNAUTHORIZED',
        message:
            decoded['message']?.toString() ?? '로그인이 필요하거나 세션이 만료되었습니다.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final fallbackMsg = response.statusCode == 429
          ? '요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.'
          : '요청을 처리하지 못했습니다. (HTTP ${response.statusCode})';
      throw ChoaApiException(
        statusCode: response.statusCode,
        code: decoded['error']?.toString(),
        message: decoded['message']?.toString() ?? fallbackMsg,
        retryAfterSeconds: (decoded['retryAfterSeconds'] as num?)?.toInt(),
      );
    }

    return decoded;
  }

  // --- Auth & Profile (choa.info portal) ---

  Future<UserSessionInfo?> checkSession() async {
    await init();
    if (!hasSessionToken) return null;
    try {
      final json = await _requestJson(
        'GET',
        '/api/me',
        skipAuthRedirect: true,
        usePortalHost: true,
      );
      final info = UserSessionInfo.fromJson(json);
      if (info.authenticated) {
        await _saveCachedSessionUser(info);
        return info;
      }
      await _saveToken(null);
      return null;
    } on ChoaApiException {
      return null;
    }
  }

  Future<UserSessionInfo> login({
    required String username,
    required String password,
  }) async {
    final trimmed = username.trim();
    final json = await _requestJson(
      'POST',
      '/api/login',
      body: {'username': trimmed, 'password': password},
      skipAuthRedirect: true,
      usePortalHost: true,
    );
    await _saveUsername(trimmed);
    final info = UserSessionInfo.fromJson(json);
    if (info.authenticated) {
      await _saveCachedSessionUser(info);
    }
    return info;
  }

  Future<UserProfile> getProfile() async {
    final json = await _requestJson(
      'GET',
      '/api/main/profile',
      usePortalHost: true,
    );
    return UserProfile.fromJson(json);
  }

  Future<void> logout() async {
    try {
      await _requestJson(
        'POST',
        '/api/logout',
        skipAuthRedirect: true,
        usePortalHost: true,
      );
    } catch (_) {
      // Clear local token even if offline.
    } finally {
      await _saveToken(null);
    }
  }

  // --- Portfolio ---

  Future<PortfolioData> getPortfolio({
    bool refresh = false,
    bool forceRefresh = false,
  }) {
    return _cachedGet<PortfolioData>(
      'stock:portfolio',
      const Duration(seconds: 15),
      () async {
        final json = await _requestJson(
          'GET',
          '/api/main/portfolio',
          query: refresh ? {'refresh': 'true'} : null,
        );
        return PortfolioData.fromJson(json);
      },
      forceRefresh: forceRefresh || refresh,
    );
  }

  // --- Watchlist & Stock Search ---

  Future<WatchlistResponseData> getWatchlist({
    bool includeQuotes = true,
    int? groupId,
    bool forceRefresh = false,
  }) async {
    const fullKey = 'stock:watchlist:quotes=true:group=all';
    if (!forceRefresh && !includeQuotes && groupId == null) {
      final fullCached = _cache[fullKey];
      if (fullCached != null && fullCached.isFreshAt(_clock())) {
        return fullCached.value as WatchlistResponseData;
      }
      final fullInFlight = _inFlight[fullKey];
      if (fullInFlight != null) {
        return fullInFlight as Future<WatchlistResponseData>;
      }
    }
    final key =
        'stock:watchlist:quotes=$includeQuotes:group=${groupId ?? 'all'}';
    return _cachedGet<WatchlistResponseData>(
      key,
      const Duration(seconds: 15),
      () async {
        final query = <String, String>{
          if (!includeQuotes) 'includeQuotes': 'false',
          if (groupId != null) 'groupId': '$groupId',
        };
        final json = await _requestJson(
          'GET',
          '/api/main/watchlist',
          query: query.isEmpty ? null : query,
        );
        return WatchlistResponseData.fromJson(json);
      },
      forceRefresh: forceRefresh,
    );
  }

  Future<void> addToWatchlist({
    required String symbol,
    required String name,
    String market = '',
    String currency = 'USD',
    int? groupId,
  }) async {
    await _requestJson(
      'POST',
      '/api/main/watchlist',
      body: {
        'symbol': symbol,
        'name': name,
        'market': market,
        'currency': currency,
        'groupId': ?groupId,
      },
    );
    invalidateCachePrefix('stock:watchlist:');
    invalidateCachePrefix('stock:alerts:watchlist');
  }

  Future<List<WatchlistGroupItem>> moveWatchlistItemGroup({
    required String symbol,
    required int groupId,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/api/main/watchlist/${Uri.encodeComponent(symbol)}',
      body: {'groupId': groupId},
    );
    invalidateCachePrefix('stock:watchlist:');
    final raw = (json['groups'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(WatchlistGroupItem.fromJson)
        .toList();
  }

  Future<void> removeFromWatchlist(String symbol) async {
    await _requestJson(
      'DELETE',
      '/api/main/watchlist/${Uri.encodeComponent(symbol)}',
    );
    invalidateCachePrefix('stock:watchlist:');
    invalidateCachePrefix('stock:alerts:watchlist');
  }

  Future<ImportHoldingsResult> importHoldingsToWatchlist({int? groupId}) async {
    final json = await _requestJson(
      'POST',
      '/api/main/watchlist/import-holdings',
      body: groupId != null ? {'groupId': groupId} : null,
    );
    invalidateCachePrefix('stock:watchlist:');
    invalidateCachePrefix('stock:alerts:watchlist');
    return ImportHoldingsResult.fromJson(json);
  }

  Future<({WatchlistGroupItem? group, List<WatchlistGroupItem> groups})>
      createWatchlistGroup(String name) async {
    final json = await _requestJson(
      'POST',
      '/api/main/watchlist/groups',
      body: {'name': name.trim()},
    );
    invalidateCachePrefix('stock:watchlist:');
    final rawGroup = json['group'];
    final rawGroups = (json['groups'] as List<dynamic>?) ?? const [];
    return (
      group: rawGroup is Map<String, dynamic>
          ? WatchlistGroupItem.fromJson(rawGroup)
          : null,
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(WatchlistGroupItem.fromJson)
          .toList(),
    );
  }

  Future<({WatchlistGroupItem? group, List<WatchlistGroupItem> groups})>
      renameWatchlistGroup({
    required int groupId,
    required String name,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/api/main/watchlist/groups/$groupId',
      body: {'name': name.trim()},
    );
    invalidateCachePrefix('stock:watchlist:');
    final rawGroup = json['group'];
    final rawGroups = (json['groups'] as List<dynamic>?) ?? const [];
    return (
      group: rawGroup is Map<String, dynamic>
          ? WatchlistGroupItem.fromJson(rawGroup)
          : null,
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(WatchlistGroupItem.fromJson)
          .toList(),
    );
  }

  Future<DeleteWatchlistGroupResult> deleteWatchlistGroup(int groupId) async {
    final json = await _requestJson(
      'DELETE',
      '/api/main/watchlist/groups/$groupId',
    );
    invalidateCachePrefix('stock:watchlist:');
    return DeleteWatchlistGroupResult.fromJson(json);
  }

  Future<List<StockSearchItem>> searchStocks(
    String query, {
    String market = 'US',
    int limit = 15,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/search',
      query: {
        'q': query.trim(),
        'market': market,
        'limit': '$limit',
      },
    );
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(StockSearchItem.fromJson)
        .toList();
  }

  // --- US ETFs ---

  Future<EtfSearchResponseData> searchEtfs({
    required String group,
    required String category,
    String query = '',
    int offset = 0,
    int limit = 20,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/etfs',
      query: {
        'group': group,
        'category': category,
        'q': query.trim(),
        'offset': '$offset',
        'limit': '$limit',
      },
    );
    return EtfSearchResponseData.fromJson(json);
  }

  Future<EtfDetailData> getEtfDetail(String symbol) async {
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/etfs/${Uri.encodeComponent(symbol)}/detail',
    );
    return EtfDetailData.fromJson(json);
  }

  Future<MarketMapData> getMarketMap({
    String group = 'sp500',
    bool refresh = false,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/market-map',
      query: {
        'group': group,
        if (refresh) 'refresh': 'true',
      },
    );
    return MarketMapData.fromJson(json);
  }

  // --- Stock Chart ---

  Future<StockChartData> getStockChart({
    required String symbol,
    String interval = '1m',
    int count = 120,
    String? range,
  }) async {
    final trimmedRange = range?.trim() ?? '';
    final isToday = trimmedRange == 'today';
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/${Uri.encodeComponent(symbol)}/chart',
      query: isToday
          ? {'interval': '1m', 'range': 'today'}
          : trimmedRange.isNotEmpty
              ? {'interval': interval, 'range': trimmedRange}
              : {'interval': interval, 'count': '$count'},
    );
    return StockChartData.fromJson(json);
  }

  // --- Telegram Alerts ---

  Future<WatchlistAlertStatus> getWatchlistAlertStatus({
    bool forceRefresh = false,
  }) {
    return _cachedGet<WatchlistAlertStatus>(
      'stock:alerts:watchlist',
      const Duration(seconds: 60),
      () async {
        final json = await _requestJson('GET', '/api/main/alerts/watchlist');
        return WatchlistAlertStatus.fromJson(json);
      },
      forceRefresh: forceRefresh,
    );
  }

  Future<WatchlistAlertStatus> updateWatchlistAlert(bool enabled) async {
    final json = await _requestJson(
      'PUT',
      '/api/main/alerts/watchlist',
      body: {'enabled': enabled},
    );
    invalidateCachePrefix('stock:alerts:watchlist');
    return WatchlistAlertStatus.fromJson(json);
  }

  Future<WatchlistAlertStatus> sendWatchlistTestAlert() async {
    final json = await _requestJson('POST', '/api/main/alerts/watchlist/test');
    invalidateCachePrefix('stock:alerts:watchlist');
    return WatchlistAlertStatus.fromJson(json);
  }

  Future<WatchlistAlertStatus> resetWatchlistTodayAlerts() async {
    final json = await _requestJson('POST', '/api/main/alerts/watchlist/reset');
    invalidateCachePrefix('stock:alerts:watchlist');
    return WatchlistAlertStatus.fromJson(json);
  }

  Future<AppleAlertStatus> getAppleAlertStatus() async {
    final json = await _requestJson('GET', '/api/main/alerts/apple');
    return AppleAlertStatus.fromJson(json);
  }

  Future<AppleAlertStatus> updateAppleAlert({
    bool? enabled,
    int? intervalMinutes,
    bool? marketHoursOnly,
  }) async {
    final body = <String, Object?>{};
    if (enabled != null) body['enabled'] = enabled;
    if (intervalMinutes != null) body['intervalMinutes'] = intervalMinutes;
    if (marketHoursOnly != null) body['marketHoursOnly'] = marketHoursOnly;
    final json = await _requestJson(
      'PUT',
      '/api/main/alerts/apple',
      body: body,
    );
    return AppleAlertStatus.fromJson(json);
  }

  Future<AppleAlertStatus> sendAppleTestAlert() async {
    final json = await _requestJson('POST', '/api/main/alerts/apple/test');
    return AppleAlertStatus.fromJson(json);
  }

  // --- Real-time Orderbook & Trades ---

  Future<OrderbookSnapshotData> getOrderbook(String symbol) async {
    final json = await _requestJson(
      'GET',
      '/api/main/stocks/${Uri.encodeComponent(symbol.trim().toUpperCase())}/orderbook',
    );
    return OrderbookSnapshotData.fromJson(json);
  }

  /// Opens a real-time Server-Sent Events stream backed by Toss Open API
  /// WebSocket (`orderbook:us` + `trade:us`).
  Stream<OrderbookStreamEvent> streamOrderbook(String symbol) {
    final controller = StreamController<OrderbookStreamEvent>();
    http.Client? streamClient;
    var cancelled = false;

    controller.onCancel = () {
      cancelled = true;
      streamClient?.close();
    };

    () async {
      await init();
      if (cancelled) return;

      streamClient = streamClientFactory?.call() ?? http.Client();
      final uri = _uri(
        '/api/main/stocks/${Uri.encodeComponent(symbol.trim().toUpperCase())}/orderbook/stream',
      );
      final req = http.Request('GET', uri);
      req.headers.addAll(_buildHeaders());
      req.headers['Accept'] = 'text/event-stream';
      req.headers['Cache-Control'] = 'no-cache';

      try {
        final streamed = await streamClient!
            .send(req)
            .timeout(const Duration(seconds: 20));
        if (cancelled) {
          streamClient?.close();
          return;
        }

        if (streamed.statusCode == 401) {
          await _saveToken(null);
          onUnauthorized?.call();
          controller.addError(
            const ChoaApiException(
              statusCode: 401,
              code: 'UNAUTHORIZED',
              message: '세션이 만료되었습니다. 다시 로그인해 주세요.',
            ),
          );
          await controller.close();
          return;
        }

        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          controller.addError(
            ChoaApiException(
              statusCode: streamed.statusCode,
              message: '실시간 호가 스트림 연결에 실패했습니다. (HTTP ${streamed.statusCode})',
            ),
          );
          await controller.close();
          return;
        }

        String currentEvent = 'message';
        final dataBuffer = StringBuffer();

        await for (final line in streamed.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
          if (cancelled) break;

          if (line.isEmpty) {
            if (dataBuffer.isNotEmpty) {
              final rawData = dataBuffer.toString().trim();
              final parsed = _parseOrderbookSseEvent(currentEvent, rawData);
              if (parsed != null && !controller.isClosed) {
                controller.add(parsed);
              }
            }
            currentEvent = 'message';
            dataBuffer.clear();
            continue;
          }

          if (line.startsWith(':')) {
            continue; // SSE comment / heartbeat
          }
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            if (dataBuffer.isNotEmpty) dataBuffer.write('\n');
            dataBuffer.write(line.substring(5).trim());
          }
        }
      } catch (ex) {
        if (!cancelled && !controller.isClosed) {
          controller.addError(
            ChoaApiException(
              statusCode: 0,
              code: 'STREAM_ERROR',
              message: '실시간 호가 연결이 끊어졌습니다.',
            ),
          );
        }
      } finally {
        streamClient?.close();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }

  static OrderbookStreamEvent? _parseOrderbookSseEvent(
    String eventName,
    String rawData,
  ) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) return null;
      switch (eventName) {
        case 'snapshot':
          return OrderbookStreamEvent(
            type: OrderbookEventType.snapshot,
            snapshot: OrderbookSnapshotData.fromJson(decoded),
          );
        case 'orderbook':
          return OrderbookStreamEvent(
            type: OrderbookEventType.orderbook,
            orderbookUpdate: OrderbookUpdateData.fromJson(decoded),
          );
        case 'trade':
          return OrderbookStreamEvent(
            type: OrderbookEventType.trade,
            tradeTick: TradeTickData.fromJson(decoded),
          );
        case 'status':
          return OrderbookStreamEvent(
            type: OrderbookEventType.status,
            connected: decoded['connected'] == true,
            message: decoded['state']?.toString(),
          );
        case 'error':
          return OrderbookStreamEvent(
            type: OrderbookEventType.error,
            message: decoded['message']?.toString() ?? '실시간 호가 오류',
          );
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }

  // --- Gemini AI Agent (choa.info portal) ---

  Future<AgentStatusData> getAgentStatus() async {
    final json = await _requestJson(
      'GET',
      '/api/agent/status',
      usePortalHost: true,
    );
    return AgentStatusData.fromJson(json);
  }

  Future<AgentGoogleStatusData> getAgentGoogleStatus() async {
    final json = await _requestJson(
      'GET',
      '/api/agent/google/status',
      usePortalHost: true,
    );
    return AgentGoogleStatusData.fromJson(json);
  }

  Future<String> getAgentGoogleAuthUrl() async {
    final json = await _requestJson(
      'GET',
      '/api/agent/google/auth',
      query: const {'source': 'app', 'format': 'json'},
      usePortalHost: true,
    );
    final url = (json['authUrl'] ?? '').toString().trim();
    if (url.isEmpty) {
      throw ChoaApiException(
        statusCode: 503,
        message: (json['message'] ?? 'Google 인증 URL을 생성하지 못했습니다.').toString(),
      );
    }
    return url;
  }

  Future<AgentGoogleStatusData> disconnectAgentGoogle() async {
    final json = await _requestJson(
      'POST',
      '/api/agent/google/disconnect',
      usePortalHost: true,
    );
    invalidateCachePrefix('work:');
    return AgentGoogleStatusData.fromJson(json);
  }

  Future<Map<String, dynamic>> getAgentMapsRoute({
    required String destination,
    String? origin,
    String mode = 'TRANSIT',
  }) async {
    return _requestJson(
      'GET',
      '/api/agent/google/maps/route',
      query: {
        'destination': destination,
        if (origin != null && origin.trim().isNotEmpty) 'origin': origin.trim(),
        'mode': mode,
      },
      usePortalHost: true,
    );
  }

  Stream<AgentStreamEvent> streamAgentChat({
    required List<AgentChatMessage> messages,
    String? model,
    bool webSearch = true,
    bool dbTools = true,
    String? systemPrompt,
  }) {
    final controller = StreamController<AgentStreamEvent>();
    http.Client? streamClient;
    var cancelled = false;

    controller.onCancel = () {
      cancelled = true;
      streamClient?.close();
    };

    () async {
      await init();
      if (cancelled) return;

      streamClient = streamClientFactory?.call() ?? http.Client();
      final uri = _uri('/api/agent/chat', null, true);
      final req = http.Request('POST', uri);
      req.headers.addAll(_buildHeaders(jsonBody: true));
      req.headers['Accept'] = 'text/event-stream';
      req.headers['Cache-Control'] = 'no-cache';
      req.body = jsonEncode({
        if (model != null && model.isNotEmpty) 'model': model,
        'webSearch': webSearch,
        'dbTools': dbTools,
        if (systemPrompt != null && systemPrompt.trim().isNotEmpty)
          'systemPrompt': systemPrompt.trim(),
        'messages': messages.map((m) => m.toJson()).toList(),
      });

      try {
        final streamed = await streamClient!
            .send(req)
            .timeout(const Duration(seconds: 60));
        if (cancelled) {
          streamClient?.close();
          return;
        }

        if (streamed.statusCode == 401) {
          await _saveToken(null);
          onUnauthorized?.call();
          controller.add(
            const AgentStreamEvent(
              type: AgentStreamEventType.error,
              message: '세션이 만료되었습니다. 다시 로그인해 주세요.',
            ),
          );
          await controller.close();
          return;
        }

        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          final errBody = await streamed.stream.bytesToString();
          String msg = '요청을 처리하지 못했습니다. (HTTP ${streamed.statusCode})';
          try {
            final parsed = jsonDecode(errBody);
            if (parsed is Map<String, dynamic> && parsed['message'] != null) {
              msg = parsed['message'].toString();
            }
          } catch (_) {
            // ignore
          }
          if (!controller.isClosed) {
            controller.add(
              AgentStreamEvent(
                type: AgentStreamEventType.error,
                message: msg,
              ),
            );
            await controller.close();
          }
          return;
        }

        String currentEvent = 'message';
        final dataBuffer = StringBuffer();

        await for (final line in streamed.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
          if (cancelled) break;

          if (line.isEmpty) {
            if (dataBuffer.isNotEmpty) {
              final rawData = dataBuffer.toString().trim();
              final parsed = _parseAgentSseEvent(currentEvent, rawData);
              if (parsed != null && !controller.isClosed) {
                controller.add(parsed);
              }
            }
            currentEvent = 'message';
            dataBuffer.clear();
            continue;
          }

          if (line.startsWith(':')) continue;
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            if (dataBuffer.isNotEmpty) dataBuffer.write('\n');
            dataBuffer.write(line.substring(5).trim());
          }
        }
      } catch (_) {
        if (!cancelled && !controller.isClosed) {
          controller.add(
            const AgentStreamEvent(
              type: AgentStreamEventType.error,
              message: 'AI 응답 연결 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.',
            ),
          );
        }
      } finally {
        streamClient?.close();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }

  static AgentStreamEvent? _parseAgentSseEvent(
    String eventName,
    String rawData,
  ) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) return null;
      switch (eventName) {
        case 'delta':
          final text = decoded['text']?.toString();
          if (text == null || text.isEmpty) return null;
          return AgentStreamEvent(
            type: AgentStreamEventType.delta,
            text: text,
          );
        case 'tool_status':
          return AgentStreamEvent(
            type: AgentStreamEventType.toolStatus,
            toolStatus: AgentToolData.fromJson(decoded),
          );
        case 'tools':
          final rawList = (decoded['tools'] as List<dynamic>?) ?? const [];
          final parsed = rawList
              .whereType<Map<String, dynamic>>()
              .map(AgentToolData.fromJson)
              .where((t) => t.name.isNotEmpty)
              .toList();
          if (parsed.isEmpty) return null;
          return AgentStreamEvent(
            type: AgentStreamEventType.tools,
            tools: parsed,
          );
        case 'sources':
          final rawList = (decoded['sources'] as List<dynamic>?) ?? const [];
          final parsed = rawList
              .whereType<Map<String, dynamic>>()
              .map(AgentSourceData.fromJson)
              .where((s) => s.uri.isNotEmpty)
              .toList();
          if (parsed.isEmpty) return null;
          return AgentStreamEvent(
            type: AgentStreamEventType.sources,
            sources: parsed,
          );
        case 'done':
          return AgentStreamEvent(
            type: AgentStreamEventType.done,
            model: decoded['model']?.toString(),
            usedDbTools: decoded['usedDbTools'] == true,
          );
        case 'error':
          return AgentStreamEvent(
            type: AgentStreamEventType.error,
            message: decoded['message']?.toString() ?? 'AI 응답 오류가 발생했습니다.',
          );
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }

  // --- Personal Ledger / Finance (fin.choa.info /api/fin/*) ---

  Future<FinDashboardData> getFinDashboard({
    String? month,
    bool forceRefresh = false,
  }) async {
    final normalizedMonth = month?.trim() ?? '';
    final key = 'fin:dashboard:$normalizedMonth';
    final ttl = _isPastKstMonth(normalizedMonth)
        ? const Duration(minutes: 30)
        : const Duration(seconds: 30);
    final startSeq = _cacheInvalidationSeq;
    final result = await _cachedGet<FinDashboardData>(
      key,
      ttl,
      () async {
        final query = <String, String>{};
        if (normalizedMonth.isNotEmpty) {
          query['month'] = normalizedMonth;
        }
        final json = await _requestJson(
          'GET',
          '/api/fin/dashboard',
          query: query,
          useFinHost: true,
        );
        return FinDashboardData.fromJson(json);
      },
      forceRefresh: forceRefresh,
    );
    if (normalizedMonth.isEmpty &&
        result.month.trim().isNotEmpty &&
        _cacheInvalidationSeq == startSeq) {
      final resolvedMonth = result.month.trim();
      final resolvedKey = 'fin:dashboard:$resolvedMonth';
      final resolvedTtl = _isPastKstMonth(resolvedMonth)
          ? const Duration(minutes: 30)
          : ttl;
      final existing = _cache[resolvedKey];
      if (forceRefresh || existing == null || !existing.isFreshAt(_clock())) {
        _cache[resolvedKey] =
            _CacheEntry<FinDashboardData>(result, _clock().add(resolvedTtl));
      }
    }
    return result;
  }

  Future<FinTransactionsResponse> getFinTransactions({
    String? month,
    String type = 'expense',
    String category = 'ALL',
    String method = 'ALL',
    String query = '',
    String sort = 'date_desc',
    int limit = 500,
    int offset = 0,
  }) async {
    final q = <String, String>{
      'type': type,
      'category': category,
      'method': method,
      'sort': sort,
      'limit': '$limit',
      'offset': '$offset',
    };
    if (month != null && month.trim().isNotEmpty) {
      q['month'] = month.trim();
    }
    if (query.trim().isNotEmpty) {
      q['q'] = query.trim();
    }
    final json = await _requestJson(
      'GET',
      '/api/fin/transactions',
      query: q,
      useFinHost: true,
    );
    return FinTransactionsResponse.fromJson(json);
  }

  Future<FinTransactionItem> createFinTransaction({
    required String txDate,
    required String merchant,
    required int amount,
    String txType = 'expense',
    String category = '자동',
    String paymentMethodName = '카드',
    String memo = '',
    bool isFixed = false,
    int installmentMonths = 1,
    int installmentCurrent = 1,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/transactions',
      body: {
        'txDate': txDate,
        'merchant': merchant,
        'amount': amount,
        'txType': txType,
        'category': category,
        'paymentMethodName': paymentMethodName,
        'memo': memo,
        'isFixed': isFixed,
        'installmentMonths': installmentMonths,
        'installmentCurrent': installmentCurrent,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return FinTransactionItem.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '등록된 거래 응답을 해석하지 못했습니다.',
    );
  }

  Future<FinTransactionItem> updateFinTransaction(
    int id, {
    String? txDate,
    String? txType,
    String? category,
    String? merchant,
    String? paymentMethodName,
    String? memo,
    bool? isFixed,
    bool? isExcluded,
    int? installmentMonths,
    int? installmentCurrent,
    int? amount,
  }) async {
    final body = <String, Object?>{};
    if (txDate != null) body['txDate'] = txDate;
    if (txType != null) body['txType'] = txType;
    if (category != null) body['category'] = category;
    if (merchant != null) body['merchant'] = merchant;
    if (paymentMethodName != null) {
      body['paymentMethodName'] = paymentMethodName;
    }
    if (memo != null) body['memo'] = memo;
    if (isFixed != null) body['isFixed'] = isFixed;
    if (isExcluded != null) body['isExcluded'] = isExcluded;
    if (installmentMonths != null) body['installmentMonths'] = installmentMonths;
    if (installmentCurrent != null) body['installmentCurrent'] = installmentCurrent;
    if (amount != null) body['amount'] = amount;

    final json = await _requestJson(
      'PATCH',
      '/api/fin/transactions/$id',
      body: body,
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return FinTransactionItem.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '수정된 거래 응답을 해석하지 못했습니다.',
    );
  }

  Future<void> deleteFinTransaction(int id) async {
    await _requestJson(
      'DELETE',
      '/api/fin/transactions/$id',
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
  }

  Future<List<FinCategoryItem>> getFinCategories({String? month}) async {
    final cleanMonth = month?.trim() ?? '';
    final query = <String, String>{
      '_t': DateTime.now().millisecondsSinceEpoch.toString(),
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(cleanMonth)) 'month': cleanMonth,
    };
    final json = await _requestJson(
      'GET',
      '/api/fin/categories',
      query: query,
      useFinHost: true,
    );
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FinCategoryItem.fromJson)
        .toList();
  }

  Future<FinCategoryItem> createFinCategory(String name) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/categories',
      body: {'name': name.trim()},
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return FinCategoryItem.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '카테고리 추가 응답을 해석하지 못했습니다.',
    );
  }

  Future<FinCategoryRenameResult> renameFinCategory(int id, String name) async {
    final json = await _requestJson(
      'PATCH',
      '/api/fin/categories/$id',
      body: {'name': name.trim()},
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return FinCategoryRenameResult.fromJson(json);
  }

  Future<FinCategoryDeleteResult> deleteFinCategory(int id) async {
    final json = await _requestJson(
      'DELETE',
      '/api/fin/categories/$id',
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return FinCategoryDeleteResult.fromJson(json);
  }

  Future<List<FinCategoryItem>> reorderFinCategories(
    List<int> orderedIds, {
    String? month,
  }) async {
    final cleanMonth = month?.trim() ?? '';
    final json = await _requestJson(
      'PUT',
      '/api/fin/categories/reorder',
      body: {
        'orderedIds': orderedIds,
        if (RegExp(r'^\d{4}-\d{2}$').hasMatch(cleanMonth)) 'month': cleanMonth,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FinCategoryItem.fromJson)
        .toList();
  }

  Future<FinBudgetInfo> updateFinBudget({
    required String yearMonth,
    required int monthlyBudget,
    Map<String, int>? categoryBudgets,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/api/fin/budget',
      body: {
        'yearMonth': yearMonth,
        'monthlyBudget': monthlyBudget,
        'categoryBudgets': ?categoryBudgets,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return FinBudgetInfo.fromJson(json);
  }

  Future<List<FinCategoryRule>> getFinRules() async {
    final json = await _requestJson(
      'GET',
      '/api/fin/rules',
      useFinHost: true,
    );
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FinCategoryRule.fromJson)
        .toList();
  }

  Future<({FinCategoryRule item, int appliedCount})> createFinRule({
    required String keyword,
    required String category,
    String? txType,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/rules',
      body: {
        'keyword': keyword.trim(),
        'category': category.trim(),
        'txType': ?txType,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return (
        item: FinCategoryRule.fromJson(item),
        appliedCount: (json['appliedCount'] as num?)?.toInt() ?? 0,
      );
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '규칙 저장 응답을 해석하지 못했습니다.',
    );
  }

  Future<({FinCategoryRule item, int appliedCount})> updateFinRule({
    required int id,
    required String keyword,
    required String category,
    String? txType,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/api/fin/rules/$id',
      body: {
        'keyword': keyword.trim(),
        'category': category.trim(),
        'txType': ?txType,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return (
        item: FinCategoryRule.fromJson(item),
        appliedCount: (json['appliedCount'] as num?)?.toInt() ?? 0,
      );
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '규칙 수정 응답을 해석하지 못했습니다.',
    );
  }

  Future<void> deleteFinRule(int id) async {
    await _requestJson(
      'DELETE',
      '/api/fin/rules/$id',
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
  }

  Future<({int scanned, int updated})> applyFinRules() async {
    final json = await _requestJson(
      'POST',
      '/api/fin/rules/apply',
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return (
      scanned: (json['scanned'] as num?)?.toInt() ?? 0,
      updated: (json['updated'] as num?)?.toInt() ?? 0,
    );
  }

  Future<FinImportResult> importFinStatement({
    required String filename,
    required String contentBase64,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/import',
      body: {
        'filename': filename,
        'contentBase64': contentBase64,
      },
      useFinHost: true,
      timeout: const Duration(seconds: 120),
    );
    invalidateCachePrefix('fin:');
    return FinImportResult.fromJson(json);
  }

  Future<List<FinImportLogItem>> getFinImports() async {
    final json = await _requestJson(
      'GET',
      '/api/fin/imports',
      useFinHost: true,
    );
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FinImportLogItem.fromJson)
        .toList();
  }

  Future<FinAssetsData> getFinAssets({bool forceRefresh = false}) {
    return _cachedGet<FinAssetsData>(
      'fin:assets',
      const Duration(seconds: 60),
      () async {
        final json = await _requestJson(
          'GET',
          '/api/fin/assets',
          useFinHost: true,
        );
        return FinAssetsData.fromJson(json);
      },
      forceRefresh: forceRefresh,
    );
  }

  Future<FinAssetEntry> createFinAsset({
    required String section,
    required String productName,
    required int balance,
    String category = '',
    String institution = '',
    int principal = 0,
    double? interestRate,
    String? snapshotDate,
  }) async {
    final body = <String, Object?>{
      'section': section,
      'productName': productName.trim(),
      'balance': balance,
      'category': category.trim(),
      'institution': institution.trim(),
      'principal': principal,
      'interestRate': ?interestRate,
      if (snapshotDate != null && snapshotDate.trim().isNotEmpty)
        'snapshotDate': snapshotDate.trim(),
    };
    final json = await _requestJson(
      'POST',
      '/api/fin/assets',
      body: body,
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return FinAssetEntry.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '등록된 자산·대출 응답을 해석하지 못했습니다.',
    );
  }

  Future<FinAssetEntry> updateFinAsset(
    int id, {
    String? section,
    String? category,
    String? institution,
    String? productName,
    int? principal,
    int? balance,
    double? interestRate,
    bool clearInterestRate = false,
  }) async {
    final body = <String, Object?>{};
    if (section != null) body['section'] = section;
    if (category != null) body['category'] = category.trim();
    if (institution != null) body['institution'] = institution.trim();
    if (productName != null) body['productName'] = productName.trim();
    if (principal != null) body['principal'] = principal;
    if (balance != null) body['balance'] = balance;
    if (clearInterestRate) {
      body['interestRate'] = null;
    } else if (interestRate != null) {
      body['interestRate'] = interestRate;
    }
    final json = await _requestJson(
      'PATCH',
      '/api/fin/assets/$id',
      body: body,
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return FinAssetEntry.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '수정된 자산·대출 응답을 해석하지 못했습니다.',
    );
  }

  Future<void> deleteFinAsset(int id) async {
    await _requestJson(
      'DELETE',
      '/api/fin/assets/$id',
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
  }

  Future<FinAssetsData> reorderFinAssets(List<int> orderedIds) async {
    final json = await _requestJson(
      'PUT',
      '/api/fin/assets/reorder',
      body: {'orderedIds': orderedIds},
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return FinAssetsData.fromJson(json);
  }

  Future<FinNotificationTokenInfo> issueFinNotificationToken({
    String label = 'Galaxy S24',
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/notifications/token',
      body: {'label': label},
      useFinHost: true,
    );
    return FinNotificationTokenInfo.fromJson(json);
  }

  Future<void> revokeFinNotificationToken() async {
    await _requestJson(
      'DELETE',
      '/api/fin/notifications/token',
      useFinHost: true,
    );
  }

  Future<FinNotificationLogsResponse> getFinNotificationLogs({
    int limit = 20,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/fin/notifications/logs',
      query: {'limit': '$limit'},
      useFinHost: true,
    );
    return FinNotificationLogsResponse.fromJson(json);
  }

  Future<FinNotificationIngestResult> ingestFinNotification({
    required String packageName,
    required String appLabel,
    required String title,
    required String body,
    int? postedAtMs,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/fin/notifications/ingest',
      body: {
        'packageName': packageName,
        'appLabel': appLabel,
        'title': title,
        'body': body,
        'postedAt': postedAtMs ?? DateTime.now().millisecondsSinceEpoch,
      },
      useFinHost: true,
    );
    invalidateCachePrefix('fin:');
    return FinNotificationIngestResult.fromJson(json);
  }

  // --- Personal Memo & Blog Posting (doc.choa.info /api/doc/*) ---

  Future<DocPostsResponse> getDocPosts({
    String category = '전체',
    String tag = '',
    String status = 'all',
    String query = '',
    String? month,
    String? dateFrom,
    String? dateTo,
    String sort = 'latest',
    int? page,
    int? limit,
    bool summary = false,
    bool forceRefresh = false,
  }) {
    final q = <String, String>{};
    if (category.trim().isNotEmpty && category.trim() != '전체') {
      q['category'] = category.trim();
    }
    if (tag.trim().isNotEmpty) {
      q['tag'] = tag.trim();
    }
    if (status.trim().isNotEmpty && status.trim() != 'all') {
      q['status'] = status.trim();
    }
    if (query.trim().isNotEmpty) {
      q['q'] = query.trim();
    }
    if (month != null && month.trim().isNotEmpty) {
      q['month'] = month.trim();
    }
    if (dateFrom != null && dateFrom.trim().isNotEmpty) {
      q['dateFrom'] = dateFrom.trim();
    }
    if (dateTo != null && dateTo.trim().isNotEmpty) {
      q['dateTo'] = dateTo.trim();
    }
    if (sort.trim().isNotEmpty && sort.trim() != 'latest') {
      q['sort'] = sort.trim();
    }
    if (page != null && page > 0) {
      q['page'] = '$page';
    }
    if (limit != null && limit > 0) {
      q['limit'] = '$limit';
    }
    if (summary) {
      q['summary'] = '1';
    }
    final sortedKeys = q.keys.toList()..sort();
    final cacheKey =
        'doc:posts:${sortedKeys.map((k) => '$k=${q[k]}').join('&')}';

    return _cachedGet<DocPostsResponse>(
      cacheKey,
      const Duration(seconds: 20),
      () async {
        final json = await _requestJson(
          'GET',
          '/api/doc/posts',
          query: q,
          useDocHost: true,
        );
        return DocPostsResponse.fromJson(json, summaryOnly: summary);
      },
      forceRefresh: forceRefresh,
    );
  }

  Future<DocPostItem> getDocPost(int id) async {
    final json = await _requestJson(
      'GET',
      '/api/doc/posts/$id',
      useDocHost: true,
    );
    final post = json['post'];
    if (post is Map<String, dynamic>) {
      return DocPostItem.fromJson(post);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '글 응답을 해석하지 못했습니다.',
    );
  }

  Future<DocPostItem> createDocPost({
    required String title,
    String category = kDocUncategorized,
    List<String> tags = const [],
    String body = '',
    String status = 'published',
    String visibility = 'private',
    bool isPinned = false,
  }) async {
    final cleanCategory =
        category.trim().isEmpty ? kDocUncategorized : category.trim();
    final json = await _requestJson(
      'POST',
      '/api/doc/posts',
      body: {
        'title': title.trim(),
        'category': cleanCategory,
        'tags': tags,
        'body': body,
        'status': status,
        'visibility': visibility,
        'isPinned': isPinned,
      },
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
    final post = json['post'];
    if (post is Map<String, dynamic>) {
      return DocPostItem.fromJson(post);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '저장된 글 응답을 해석하지 못했습니다.',
    );
  }

  Future<DocPostItem> updateDocPost(
    int id, {
    String? title,
    String? category,
    List<String>? tags,
    String? body,
    String? status,
    String? visibility,
    bool? isPinned,
  }) async {
    final payload = <String, Object?>{};
    if (title != null) payload['title'] = title.trim();
    if (category != null) payload['category'] = category.trim();
    if (tags != null) payload['tags'] = tags;
    if (body != null) payload['body'] = body;
    if (status != null) payload['status'] = status;
    if (visibility != null) payload['visibility'] = visibility;
    if (isPinned != null) payload['isPinned'] = isPinned;

    final json = await _requestJson(
      'PATCH',
      '/api/doc/posts/$id',
      body: payload,
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
    final post = json['post'];
    if (post is Map<String, dynamic>) {
      return DocPostItem.fromJson(post);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '수정된 글 응답을 해석하지 못했습니다.',
    );
  }

  Future<void> deleteDocPost(int id) async {
    await _requestJson(
      'DELETE',
      '/api/doc/posts/$id',
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
  }

  Future<DocImageUploadResult> uploadDocImage({
    required String filename,
    required String mimeType,
    required String dataBase64,
    bool isPublic = false,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/doc/images',
      body: {
        'filename': filename,
        'mimeType': mimeType,
        'dataBase64': dataBase64,
        'isPublic': isPublic,
      },
      useDocHost: true,
      timeout: const Duration(seconds: 60),
    );
    return DocImageUploadResult.fromJson(json);
  }

  Future<DocUnfurlResult> unfurlDocUrl(String url) async {
    final json = await _requestJson(
      'POST',
      '/api/doc/unfurl',
      body: {'url': url.trim()},
      useDocHost: true,
      timeout: const Duration(seconds: 25),
    );
    return DocUnfurlResult.fromJson(json);
  }

  Future<List<DocCategoryItem>> getDocCategories() async {
    final json = await _requestJson(
      'GET',
      '/api/doc/categories',
      useDocHost: true,
    );
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(DocCategoryItem.fromJson)
        .where((c) => c.name.isNotEmpty)
        .toList();
  }

  Future<DocCategoryItem> addDocCategory(String name) async {
    final json = await _requestJson(
      'POST',
      '/api/doc/categories',
      body: {'name': name.trim()},
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
    final item = json['item'];
    if (item is Map<String, dynamic>) {
      return DocCategoryItem.fromJson(item);
    }
    throw const ChoaApiException(
      statusCode: 500,
      message: '추가된 카테고리 응답을 해석하지 못했습니다.',
    );
  }

  Future<DocCategoryRenameResult> renameDocCategory(int id, String name) async {
    final json = await _requestJson(
      'PATCH',
      '/api/doc/categories/$id',
      body: {'name': name.trim()},
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
    return DocCategoryRenameResult.fromJson(json);
  }

  Future<DocCategoryDeleteResult> deleteDocCategory(int id) async {
    final json = await _requestJson(
      'DELETE',
      '/api/doc/categories/$id',
      useDocHost: true,
    );
    invalidateCachePrefix('doc:');
    return DocCategoryDeleteResult.fromJson(json);
  }

  Future<Map<String, dynamic>> getWorkStatus() async {
    return _requestJson(
      'GET',
      '/api/work/status',
      useWorkHost: true,
      timeout: const Duration(seconds: 6),
    );
  }

  Future<Map<String, dynamic>> getWorkGoogleCheck() async {
    try {
      return await _requestJson(
        'GET',
        '/api/work/google/check',
        useWorkHost: true,
        timeout: const Duration(seconds: 15),
      );
    } catch (err) {
      if (!_shouldFallbackWorkToPortal(err)) rethrow;
      return _requestJson(
        'GET',
        '/api/agent/google/check',
        usePortalHost: true,
        timeout: const Duration(seconds: 15),
      );
    }
  }

  Future<Map<String, dynamic>> getWorkCalendar({
    String? month,
    bool forceRefresh = false,
  }) {
    final normalizedMonth = month?.trim() ?? '';
    final effectiveKeyMonth =
        normalizedMonth.isEmpty ? _currentKstYearMonth() : normalizedMonth;
    final query =
        normalizedMonth.isNotEmpty ? {'month': normalizedMonth} : null;
    final ttl = _isPastKstMonth(normalizedMonth)
        ? const Duration(minutes: 30)
        : const Duration(seconds: 60);

    return _cachedGet<Map<String, dynamic>>(
      'work:calendar:$effectiveKeyMonth',
      ttl,
      () async {
        try {
          return await _requestJson(
            'GET',
            '/api/work/google/calendar',
            query: query,
            useWorkHost: true,
            timeout: const Duration(seconds: 15),
          );
        } catch (err) {
          if (!_shouldFallbackWorkToPortal(err)) rethrow;
          return _requestJson(
            'GET',
            '/api/agent/google/calendar',
            query: query,
            usePortalHost: true,
            timeout: const Duration(seconds: 15),
          );
        }
      },
      forceRefresh: forceRefresh,
    );
  }

  Future<Map<String, dynamic>> searchWorkMapsPlaces(
    String query, {
    double? lat,
    double? lng,
    int limit = 8,
  }) async {
    final params = <String, String>{
      'q': query.trim(),
      'limit': '$limit',
      if (lat != null && lng != null) ...{
        'lat': lat.toStringAsFixed(6),
        'lng': lng.toStringAsFixed(6),
      },
    };
    try {
      return await _requestJson(
        'GET',
        '/api/work/google/maps/place',
        query: params,
        useWorkHost: true,
        timeout: const Duration(seconds: 12),
      );
    } catch (err) {
      if (!_shouldFallbackWorkToPortal(err)) rethrow;
      return _requestJson(
        'GET',
        '/api/agent/google/maps/place',
        query: params,
        usePortalHost: true,
        timeout: const Duration(seconds: 12),
      );
    }
  }

  Future<Map<String, dynamic>> searchWorkMapsNearby({
    required double lat,
    required double lng,
    int radius = 90,
    int limit = 5,
  }) async {
    return _requestJson(
      'GET',
      '/api/work/google/maps/nearby',
      query: {
        'lat': lat.toStringAsFixed(6),
        'lng': lng.toStringAsFixed(6),
        'radius': '$radius',
        'limit': '$limit',
      },
      useWorkHost: true,
      timeout: const Duration(seconds: 12),
    );
  }

  Future<Map<String, dynamic>> getWorkMapsPlaceDetail(String placeId) async {
    return _requestJson(
      'GET',
      '/api/work/google/maps/place-detail',
      query: {'placeId': placeId.trim()},
      useWorkHost: true,
      timeout: const Duration(seconds: 12),
    );
  }

  Future<Map<String, dynamic>> computeWorkMapsRoute({
    required String destination,
    String? origin,
    String mode = 'TRANSIT',
  }) async {
    final params = <String, String>{
      'destination': destination.trim(),
      'mode': mode.trim().toUpperCase(),
      if (origin != null && origin.trim().isNotEmpty) 'origin': origin.trim(),
    };
    try {
      return await _requestJson(
        'GET',
        '/api/work/google/maps/route',
        query: params,
        useWorkHost: true,
        timeout: const Duration(seconds: 12),
      );
    } catch (err) {
      if (!_shouldFallbackWorkToPortal(err)) rethrow;
      return _requestJson(
        'GET',
        '/api/agent/google/maps/route',
        query: params,
        usePortalHost: true,
        timeout: const Duration(seconds: 12),
      );
    }
  }

  Future<Map<String, dynamic>> getWorkTasks({
    bool includeCompleted = false,
    int limit = 30,
  }) async {
    final query = <String, String>{
      'includeCompleted': includeCompleted ? 'true' : 'false',
      'limit': '$limit',
    };
    try {
      return await _requestJson(
        'GET',
        '/api/work/google/tasks',
        query: query,
        useWorkHost: true,
        timeout: const Duration(seconds: 15),
      );
    } catch (err) {
      if (!_shouldFallbackWorkToPortal(err)) rethrow;
      return _requestJson(
        'GET',
        '/api/agent/google/tasks',
        query: query,
        usePortalHost: true,
        timeout: const Duration(seconds: 15),
      );
    }
  }

  Future<Map<String, dynamic>> getWorkGmail({
    String? query,
    int limit = 20,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
    };
    return _requestJson(
      'GET',
      '/api/work/google/gmail',
      query: params,
      useWorkHost: true,
      timeout: const Duration(seconds: 15),
    );
  }

  Future<Map<String, dynamic>> getWorkDrive({
    String? query,
    String? type,
    bool rootOnly = false,
    int limit = 100,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (type != null && type.trim().isNotEmpty && type != 'all')
        'type': type.trim(),
      if (rootOnly) 'rootOnly': '1',
    };
    return _requestJson(
      'GET',
      '/api/work/google/drive',
      query: params,
      useWorkHost: true,
      timeout: const Duration(seconds: 15),
    );
  }

  Future<Map<String, dynamic>> getWorkYouTube({
    int limit = 50,
    String? section,
    String? pageToken,
    bool all = false,
    bool allSubscriptions = true,
    bool allPlaylists = true,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (section != null && section.trim().isNotEmpty)
        'section': section.trim(),
      if (pageToken != null && pageToken.trim().isNotEmpty)
        'pageToken': pageToken.trim(),
      if (all) 'all': '1',
      if (section == null && allSubscriptions) 'allSubscriptions': '1',
      if (section == null && allPlaylists) 'allPlaylists': '1',
    };
    return _requestJson(
      'GET',
      '/api/work/google/youtube',
      query: params,
      useWorkHost: true,
      timeout: const Duration(seconds: 25),
    );
  }

  Future<Map<String, dynamic>> archiveWorkYouTubeVideo({
    required String title,
    required String url,
    String? channelTitle,
  }) async {
    final json = await _requestJson(
      'POST',
      '/api/work/youtube/archive',
      body: {
        'title': title,
        'url': url,
        if (channelTitle != null && channelTitle.isNotEmpty)
          'channelTitle': channelTitle,
      },
      useWorkHost: true,
      timeout: const Duration(seconds: 12),
    );
    invalidateCachePrefix('doc:');
    return json;
  }

  // --- Personal Health & Life Hub (me.choa.info /api/me/*) ---

  Future<Map<String, dynamic>> getMeServiceStatus() async {
    return _requestJson(
      'GET',
      '/api/me/status',
      useMeHost: true,
      timeout: const Duration(seconds: 10),
    );
  }

  Future<Map<String, dynamic>> getMeHealthSummary({
    int days = 7,
    bool forceToday = false,
    bool forceRefresh = false,
  }) {
    return _cachedGet<Map<String, dynamic>>(
      'me:health:summary:$days',
      const Duration(minutes: 3),
      () => _requestJson(
        'GET',
        '/api/me/health/summary',
        query: {
          'days': '$days',
          if (forceToday) 'forceToday': '1',
        },
        useMeHost: true,
        timeout: const Duration(seconds: 20),
      ),
      forceRefresh: forceRefresh || forceToday,
    );
  }

  Future<Map<String, dynamic>> syncMeGarmin({int days = 14}) async {
    final json = await _requestJson(
      'POST',
      '/api/me/garmin/sync',
      body: {'days': days},
      useMeHost: true,
      timeout: const Duration(seconds: 30),
    );
    invalidateCachePrefix('me:');
    return json;
  }

  Future<Map<String, dynamic>> updateMeDailyMetric(
    String metricDate,
    Map<String, Object?> payload,
  ) async {
    final json = await _requestJson(
      'PUT',
      '/api/me/health/daily/$metricDate',
      body: payload,
      useMeHost: true,
      timeout: const Duration(seconds: 15),
    );
    invalidateCachePrefix('me:');
    return json;
  }

  Future<Map<String, dynamic>> getMeHealthTargets() async {
    return _requestJson(
      'GET',
      '/api/me/health/targets',
      useMeHost: true,
      timeout: const Duration(seconds: 10),
    );
  }

  Future<Map<String, dynamic>> updateMeHealthTargets(
    Map<String, Object?> targets, {
    bool replace = true,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/api/me/health/targets',
      body: {'replace': replace, 'targets': targets},
      useMeHost: true,
      timeout: const Duration(seconds: 15),
    );
    invalidateCachePrefix('me:');
    return json;
  }
}


