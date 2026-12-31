import '../utils/formatters.dart';

class UserSessionInfo {
  const UserSessionInfo({
    required this.authenticated,
    required this.username,
    required this.displayName,
    this.tokenPreview,
    this.expiresAt,
  });

  final bool authenticated;
  final String username;
  final String displayName;
  final String? tokenPreview;
  final String? expiresAt;

  factory UserSessionInfo.fromJson(Map<String, dynamic> json) {
    final username = (json['username'] ?? '').toString();
    return UserSessionInfo(
      authenticated: json['authenticated'] == true,
      username: username,
      displayName: (json['displayName'] ?? username).toString(),
      tokenPreview: json['tokenPreview']?.toString(),
      expiresAt: json['expiresAt']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'authenticated': authenticated,
        'username': username,
        'displayName': displayName,
        if (tokenPreview != null) 'tokenPreview': tokenPreview,
        if (expiresAt != null) 'expiresAt': expiresAt,
      };
}

class UserProfile {
  const UserProfile({
    required this.username,
    required this.displayName,
    this.createdAt,
    this.sessionCreatedAt,
    this.sessionExpiresAt,
    this.tokenPreview,
  });

  final String username;
  final String displayName;
  final String? createdAt;
  final String? sessionCreatedAt;
  final String? sessionExpiresAt;
  final String? tokenPreview;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final username = (json['username'] ?? '').toString();
    return UserProfile(
      username: username,
      displayName: (json['displayName'] ?? username).toString(),
      createdAt: json['createdAt']?.toString(),
      sessionCreatedAt: json['sessionCreatedAt']?.toString(),
      sessionExpiresAt: json['sessionExpiresAt']?.toString(),
      tokenPreview: json['tokenPreview']?.toString(),
    );
  }
}

class HoldingItemData {
  const HoldingItemData({
    required this.symbol,
    required this.name,
    required this.marketCountry,
    required this.currency,
    this.quantity,
    this.lastPrice,
    this.averagePurchasePrice,
    this.marketValueAmount,
    this.profitLossAmount,
    this.profitLossRate,
  });

  final String symbol;
  final String name;
  final String marketCountry;
  final String currency;
  final double? quantity;
  final double? lastPrice;
  final double? averagePurchasePrice;
  final double? marketValueAmount;
  final double? profitLossAmount;
  final double? profitLossRate;

  factory HoldingItemData.fromJson(Map<String, dynamic> json) {
    final mv = json['marketValue'] as Map<String, dynamic>?;
    final pl = json['profitLoss'] as Map<String, dynamic>?;
    final sym = (json['symbol'] ?? '').toString();
    return HoldingItemData(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      marketCountry: (json['marketCountry'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      quantity: toDoubleOrNull(json['quantity']),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      averagePurchasePrice: toDoubleOrNull(json['averagePurchasePrice']),
      marketValueAmount: toDoubleOrNull(mv?['amount']),
      profitLossAmount: toDoubleOrNull(pl?['amount']),
      profitLossRate: toDoubleOrNull(pl?['rate']),
    );
  }
}

class PortfolioData {
  const PortfolioData({
    this.accountNo,
    this.accountType,
    required this.krwCash,
    required this.usdCash,
    this.usdKrwRate,
    required this.usdStockValue,
    required this.usdPurchaseAmount,
    required this.usdProfitLoss,
    required this.items,
    this.fetchedAt,
  });

  final String? accountNo;
  final String? accountType;
  final double krwCash;
  final double usdCash;
  final double? usdKrwRate;
  final double usdStockValue;
  final double usdPurchaseAmount;
  final double usdProfitLoss;
  final List<HoldingItemData> items;
  final String? fetchedAt;

  List<HoldingItemData> get usItems =>
      items.where((e) => e.marketCountry.toUpperCase() == 'US').toList();

  double get totalUsdAsset => usdCash + usdStockValue;

  double? get usdProfitRate =>
      usdPurchaseAmount > 0 ? usdProfitLoss / usdPurchaseAmount : null;

  factory PortfolioData.fromJson(Map<String, dynamic> json) {
    final holdings = json['holdings'] as Map<String, dynamic>?;
    final mvAmount =
        (holdings?['marketValue'] as Map<String, dynamic>?)?['amount']
            as Map<String, dynamic>?;
    final purchaseMap =
        holdings?['totalPurchaseAmount'] as Map<String, dynamic>?;
    final plAmount =
        (holdings?['profitLoss'] as Map<String, dynamic>?)?['amount']
            as Map<String, dynamic>?;
    final rawItems = (holdings?['items'] as List<dynamic>?) ?? const [];

    return PortfolioData(
      accountNo: json['accountNo']?.toString(),
      accountType: json['accountType']?.toString(),
      krwCash: toDoubleOrNull(json['krwCash']) ?? 0.0,
      usdCash: toDoubleOrNull(json['usdCash']) ?? 0.0,
      usdKrwRate: toDoubleOrNull(json['usdKrwRate']),
      usdStockValue: toDoubleOrNull(mvAmount?['usd']) ?? 0.0,
      usdPurchaseAmount: toDoubleOrNull(purchaseMap?['usd']) ?? 0.0,
      usdProfitLoss: toDoubleOrNull(plAmount?['usd']) ?? 0.0,
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(HoldingItemData.fromJson)
          .toList(),
      fetchedAt: json['fetchedAt']?.toString(),
    );
  }
}

class WatchlistGroupItem {
  const WatchlistGroupItem({
    required this.id,
    required this.name,
    this.sortOrder = 0,
    this.count = 0,
  });

  final int id;
  final String name;
  final int sortOrder;
  final int count;

  factory WatchlistGroupItem.fromJson(Map<String, dynamic> json) {
    return WatchlistGroupItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class DeleteWatchlistGroupResult {
  const DeleteWatchlistGroupResult({
    required this.deletedId,
    this.fallbackGroupId,
    required this.movedCount,
    this.groups = const [],
  });

  final int deletedId;
  final int? fallbackGroupId;
  final int movedCount;
  final List<WatchlistGroupItem> groups;

  factory DeleteWatchlistGroupResult.fromJson(Map<String, dynamic> json) {
    final rawGroups = (json['groups'] as List<dynamic>?) ?? const [];
    return DeleteWatchlistGroupResult(
      deletedId: (json['deletedId'] as num?)?.toInt() ?? 0,
      fallbackGroupId: (json['fallbackGroupId'] as num?)?.toInt(),
      movedCount: (json['movedCount'] as num?)?.toInt() ?? 0,
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(WatchlistGroupItem.fromJson)
          .toList(),
    );
  }
}

class WatchlistQuoteItem {
  const WatchlistQuoteItem({
    required this.symbol,
    required this.name,
    this.englishName,
    required this.market,
    required this.currency,
    this.lastPrice,
    this.previousClose,
    this.changeAmount,
    this.changePercent,
    this.priceTimestamp,
    this.addedAt,
    this.groupId,
    this.groupName,
  });

  final String symbol;
  final String name;
  final String? englishName;
  final String market;
  final String currency;
  final double? lastPrice;
  final double? previousClose;
  final double? changeAmount;
  final double? changePercent;
  final String? priceTimestamp;
  final String? addedAt;
  final int? groupId;
  final String? groupName;

  WatchlistQuoteItem copyWith({
    int? groupId,
    String? groupName,
  }) {
    return WatchlistQuoteItem(
      symbol: symbol,
      name: name,
      englishName: englishName,
      market: market,
      currency: currency,
      lastPrice: lastPrice,
      previousClose: previousClose,
      changeAmount: changeAmount,
      changePercent: changePercent,
      priceTimestamp: priceTimestamp,
      addedAt: addedAt,
      groupId: groupId ?? this.groupId,
      groupName: groupName ?? this.groupName,
    );
  }

  factory WatchlistQuoteItem.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    return WatchlistQuoteItem(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      englishName: json['englishName']?.toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      previousClose: toDoubleOrNull(json['previousClose']),
      changeAmount: toDoubleOrNull(json['changeAmount']),
      changePercent: toDoubleOrNull(json['changePercent']),
      priceTimestamp: json['priceTimestamp']?.toString(),
      addedAt: json['addedAt']?.toString(),
      groupId: (json['groupId'] as num?)?.toInt(),
      groupName: json['groupName']?.toString(),
    );
  }
}

class WatchlistResponseData {
  const WatchlistResponseData({
    required this.items,
    this.groups = const [],
    this.updatedAt,
  });

  final List<WatchlistQuoteItem> items;
  final List<WatchlistGroupItem> groups;
  final String? updatedAt;

  factory WatchlistResponseData.fromJson(Map<String, dynamic> json) {
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    final rawGroups = (json['groups'] as List<dynamic>?) ?? const [];
    return WatchlistResponseData(
      items: raw
          .whereType<Map<String, dynamic>>()
          .map(WatchlistQuoteItem.fromJson)
          .toList(),
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(WatchlistGroupItem.fromJson)
          .toList(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

class ImportHoldingsResult {
  const ImportHoldingsResult({
    required this.addedCount,
    required this.totalHoldings,
  });

  final int addedCount;
  final int totalHoldings;

  factory ImportHoldingsResult.fromJson(Map<String, dynamic> json) {
    return ImportHoldingsResult(
      addedCount: (json['addedCount'] as num?)?.toInt() ?? 0,
      totalHoldings: (json['totalHoldings'] as num?)?.toInt() ?? 0,
    );
  }
}

class StockSearchItem {
  const StockSearchItem({
    required this.symbol,
    required this.name,
    required this.market,
    required this.currency,
    this.securityType,
    required this.isFavorite,
  });

  final String symbol;
  final String name;
  final String market;
  final String currency;
  final String? securityType;
  final bool isFavorite;

  StockSearchItem copyWith({bool? isFavorite}) {
    return StockSearchItem(
      symbol: symbol,
      name: name,
      market: market,
      currency: currency,
      securityType: securityType,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  factory StockSearchItem.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    return StockSearchItem(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      securityType: json['securityType']?.toString(),
      isFavorite: json['isFavorite'] == true,
    );
  }
}

class EtfItemData {
  const EtfItemData({
    required this.symbol,
    required this.name,
    required this.market,
    required this.currency,
    this.group,
    this.underlyingSymbol,
    required this.category,
    this.summary,
    this.lastPrice,
    this.changeAmount,
    this.changePercent,
    required this.isFavorite,
  });

  final String symbol;
  final String name;
  final String market;
  final String currency;
  final String? group;
  final String? underlyingSymbol;
  final String category;
  final String? summary;
  final double? lastPrice;
  final double? changeAmount;
  final double? changePercent;
  final bool isFavorite;

  EtfItemData copyWith({bool? isFavorite}) {
    return EtfItemData(
      symbol: symbol,
      name: name,
      market: market,
      currency: currency,
      group: group,
      underlyingSymbol: underlyingSymbol,
      category: category,
      summary: summary,
      lastPrice: lastPrice,
      changeAmount: changeAmount,
      changePercent: changePercent,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  factory EtfItemData.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    return EtfItemData(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      group: json['group']?.toString(),
      underlyingSymbol: json['underlyingSymbol']?.toString(),
      category: (json['category'] ?? 'other').toString(),
      summary: json['summary']?.toString(),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      changeAmount: toDoubleOrNull(json['changeAmount']),
      changePercent: toDoubleOrNull(json['changePercent']),
      isFavorite: json['isFavorite'] == true,
    );
  }
}

class EtfSearchResponseData {
  const EtfSearchResponseData({
    required this.group,
    required this.groupCounts,
    required this.category,
    required this.counts,
    required this.total,
    required this.items,
  });

  final String group;
  final Map<String, int> groupCounts;
  final String category;
  final Map<String, int> counts;
  final int total;
  final List<EtfItemData> items;

  factory EtfSearchResponseData.fromJson(Map<String, dynamic> json) {
    Map<String, int> parseCountMap(Object? raw) {
      if (raw is! Map) return const {};
      return raw.map(
        (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
      );
    }

    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return EtfSearchResponseData(
      group: (json['group'] ?? 'index').toString(),
      groupCounts: parseCountMap(json['groupCounts']),
      category: (json['category'] ?? '3x').toString(),
      counts: parseCountMap(json['counts']),
      total: (json['total'] as num?)?.toInt() ?? 0,
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(EtfItemData.fromJson)
          .toList(),
    );
  }
}

class EtfHoldingItem {
  const EtfHoldingItem({
    this.symbol,
    required this.name,
    this.weight,
    this.note,
  });

  final String? symbol;
  final String name;
  final double? weight;
  final String? note;

  factory EtfHoldingItem.fromJson(Map<String, dynamic> json) {
    return EtfHoldingItem(
      symbol: json['symbol']?.toString(),
      name: (json['name'] ?? '').toString(),
      weight: toDoubleOrNull(json['weight']),
      note: json['note']?.toString(),
    );
  }
}

class EtfSectorWeight {
  const EtfSectorWeight({
    required this.key,
    required this.label,
    required this.weight,
  });

  final String key;
  final String label;
  final double weight;

  factory EtfSectorWeight.fromJson(Map<String, dynamic> json) {
    return EtfSectorWeight(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      weight: toDoubleOrNull(json['weight']) ?? 0.0,
    );
  }
}

class EtfDetailData {
  const EtfDetailData({
    required this.symbol,
    required this.name,
    required this.market,
    required this.currency,
    required this.category,
    this.summary,
    this.lastPrice,
    required this.isFavorite,
    this.issuer,
    this.expenseRatio,
    this.underlyingSymbol,
    required this.singleStockLeverage,
    this.description,
    this.holdingsSource,
    required this.holdings,
    required this.sectors,
  });

  final String symbol;
  final String name;
  final String market;
  final String currency;
  final String category;
  final String? summary;
  final double? lastPrice;
  final bool isFavorite;
  final String? issuer;
  final double? expenseRatio;
  final String? underlyingSymbol;
  final bool singleStockLeverage;
  final String? description;
  final String? holdingsSource;
  final List<EtfHoldingItem> holdings;
  final List<EtfSectorWeight> sectors;

  EtfDetailData copyWith({bool? isFavorite}) {
    return EtfDetailData(
      symbol: symbol,
      name: name,
      market: market,
      currency: currency,
      category: category,
      summary: summary,
      lastPrice: lastPrice,
      isFavorite: isFavorite ?? this.isFavorite,
      issuer: issuer,
      expenseRatio: expenseRatio,
      underlyingSymbol: underlyingSymbol,
      singleStockLeverage: singleStockLeverage,
      description: description,
      holdingsSource: holdingsSource,
      holdings: holdings,
      sectors: sectors,
    );
  }

  factory EtfDetailData.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    final rawHoldings = (json['holdings'] as List<dynamic>?) ?? const [];
    final rawSectors = (json['sectors'] as List<dynamic>?) ?? const [];
    return EtfDetailData(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      category: (json['category'] ?? 'other').toString(),
      summary: json['summary']?.toString(),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      isFavorite: json['isFavorite'] == true,
      issuer: json['issuer']?.toString(),
      expenseRatio: toDoubleOrNull(json['expenseRatio']),
      underlyingSymbol: json['underlyingSymbol']?.toString(),
      singleStockLeverage: json['singleStockLeverage'] == true,
      description: json['description']?.toString(),
      holdingsSource: json['holdingsSource']?.toString(),
      holdings: rawHoldings
          .whereType<Map<String, dynamic>>()
          .map(EtfHoldingItem.fromJson)
          .toList(),
      sectors: rawSectors
          .whereType<Map<String, dynamic>>()
          .map(EtfSectorWeight.fromJson)
          .toList(),
    );
  }
}

class CandlePointData {
  const CandlePointData({
    required this.timestamp,
    required this.epochSeconds,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
  });

  final String timestamp;
  final int epochSeconds;
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  bool get isUp => close >= open;

  factory CandlePointData.fromJson(Map<String, dynamic> json) {
    return CandlePointData(
      timestamp: (json['timestamp'] ?? '').toString(),
      epochSeconds: (json['epochSeconds'] as num?)?.toInt() ?? 0,
      open: toDoubleOrNull(json['open']) ?? 0.0,
      high: toDoubleOrNull(json['high']) ?? 0.0,
      low: toDoubleOrNull(json['low']) ?? 0.0,
      close: toDoubleOrNull(json['close']) ?? 0.0,
      volume: toDoubleOrNull(json['volume']) ?? 0.0,
    );
  }
}

class StockChartData {
  const StockChartData({
    required this.symbol,
    required this.name,
    this.englishName,
    required this.market,
    required this.currency,
    required this.interval,
    this.range,
    this.lastPrice,
    this.previousClose,
    this.referenceTime,
    this.priceTimestamp,
    this.changeAmount,
    this.changePercent,
    required this.candles,
    this.warmupCandles = const [],
    this.fetchedAt,
  });

  final String symbol;
  final String name;
  final String? englishName;
  final String market;
  final String currency;
  final String interval;
  final String? range;
  final double? lastPrice;
  final double? previousClose;
  final String? referenceTime;
  final String? priceTimestamp;
  final double? changeAmount;
  final double? changePercent;
  final List<CandlePointData> candles;
  final List<CandlePointData> warmupCandles;
  final String? fetchedAt;

  factory StockChartData.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    final rawCandles = (json['candles'] as List<dynamic>?) ?? const [];
    final rawWarmup = (json['warmupCandles'] as List<dynamic>?) ?? const [];
    return StockChartData(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      englishName: json['englishName']?.toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      interval: (json['interval'] ?? '1d').toString(),
      range: json['range']?.toString(),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      previousClose: toDoubleOrNull(json['previousClose']),
      referenceTime: json['referenceTime']?.toString(),
      priceTimestamp: json['priceTimestamp']?.toString(),
      changeAmount: toDoubleOrNull(json['changeAmount']),
      changePercent: toDoubleOrNull(json['changePercent']),
      candles: rawCandles
          .whereType<Map<String, dynamic>>()
          .map(CandlePointData.fromJson)
          .toList(),
      warmupCandles: rawWarmup
          .whereType<Map<String, dynamic>>()
          .map(CandlePointData.fromJson)
          .toList(),
      fetchedAt: json['fetchedAt']?.toString(),
    );
  }
}

class WatchlistAlertStatus {
  const WatchlistAlertStatus({
    required this.enabled,
    required this.botConfigured,
    required this.chatIdConnected,
    this.botUsername,
    required this.trackedCount,
    this.tradingDate,
    required this.todaySentAlerts,
    this.lastCheckedAt,
    this.lastSentAt,
    this.lastError,
  });

  final bool enabled;
  final bool botConfigured;
  final bool chatIdConnected;
  final String? botUsername;
  final int trackedCount;
  final String? tradingDate;
  final List<String> todaySentAlerts;
  final String? lastCheckedAt;
  final String? lastSentAt;
  final String? lastError;

  factory WatchlistAlertStatus.fromJson(Map<String, dynamic> json) {
    final sent = (json['todaySentAlerts'] as List<dynamic>?) ?? const [];
    return WatchlistAlertStatus(
      enabled: json['enabled'] == true,
      botConfigured: json['botConfigured'] == true,
      chatIdConnected: json['chatIdConnected'] == true,
      botUsername: json['botUsername']?.toString(),
      trackedCount: (json['trackedCount'] as num?)?.toInt() ?? 0,
      tradingDate: json['tradingDate']?.toString(),
      todaySentAlerts: sent.map((e) => e.toString()).toList(),
      lastCheckedAt: json['lastCheckedAt']?.toString(),
      lastSentAt: json['lastSentAt']?.toString(),
      lastError: json['lastError']?.toString(),
    );
  }
}

class AppleAlertStatus {
  const AppleAlertStatus({
    required this.symbol,
    required this.enabled,
    required this.intervalMinutes,
    required this.marketHoursOnly,
    required this.botConfigured,
    required this.chatIdConnected,
    this.botUsername,
    this.lastSentAt,
    this.lastSentPrice,
    this.lastError,
  });

  final String symbol;
  final bool enabled;
  final int intervalMinutes;
  final bool marketHoursOnly;
  final bool botConfigured;
  final bool chatIdConnected;
  final String? botUsername;
  final String? lastSentAt;
  final double? lastSentPrice;
  final String? lastError;

  factory AppleAlertStatus.fromJson(Map<String, dynamic> json) {
    return AppleAlertStatus(
      symbol: (json['symbol'] ?? 'AAPL').toString(),
      enabled: json['enabled'] == true,
      intervalMinutes: (json['intervalMinutes'] as num?)?.toInt() ?? 1,
      marketHoursOnly: json['marketHoursOnly'] == true,
      botConfigured: json['botConfigured'] == true,
      chatIdConnected: json['chatIdConnected'] == true,
      botUsername: json['botUsername']?.toString(),
      lastSentAt: json['lastSentAt']?.toString(),
      lastSentPrice: toDoubleOrNull(json['lastSentPrice']),
      lastError: json['lastError']?.toString(),
    );
  }
}

class OrderbookEntryData {
  const OrderbookEntryData({required this.price, required this.volume});

  final double price;
  final double volume;

  factory OrderbookEntryData.fromJson(Map<String, dynamic> json) {
    return OrderbookEntryData(
      price: toDoubleOrNull(json['price']) ?? 0.0,
      volume: toDoubleOrNull(json['volume']) ?? 0.0,
    );
  }
}

class TradeTickData {
  const TradeTickData({
    required this.price,
    required this.volume,
    required this.timestamp,
    required this.currency,
  });

  final double price;
  final double volume;
  final String timestamp;
  final String currency;

  factory TradeTickData.fromJson(Map<String, dynamic> json) {
    return TradeTickData(
      price: toDoubleOrNull(json['price']) ?? 0.0,
      volume: toDoubleOrNull(json['volume']) ?? 0.0,
      timestamp: (json['timestamp'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
    );
  }
}

class OrderbookSnapshotData {
  const OrderbookSnapshotData({
    required this.symbol,
    required this.name,
    required this.market,
    required this.currency,
    this.timestamp,
    this.lastPrice,
    this.previousClose,
    this.changeAmount,
    this.changePercent,
    required this.asks,
    required this.bids,
    required this.trades,
    this.fetchedAt,
    this.refreshedAt,
  });

  final String symbol;
  final String name;
  final String market;
  final String currency;
  final String? timestamp;
  final double? lastPrice;
  final double? previousClose;
  final double? changeAmount;
  final double? changePercent;
  final List<OrderbookEntryData> asks;
  final List<OrderbookEntryData> bids;
  final List<TradeTickData> trades;
  final String? fetchedAt;
  final String? refreshedAt;

  OrderbookSnapshotData copyWith({
    String? timestamp,
    double? lastPrice,
    double? previousClose,
    double? changeAmount,
    double? changePercent,
    List<OrderbookEntryData>? asks,
    List<OrderbookEntryData>? bids,
    List<TradeTickData>? trades,
    String? refreshedAt,
  }) {
    return OrderbookSnapshotData(
      symbol: symbol,
      name: name,
      market: market,
      currency: currency,
      timestamp: timestamp ?? this.timestamp,
      lastPrice: lastPrice ?? this.lastPrice,
      previousClose: previousClose ?? this.previousClose,
      changeAmount: changeAmount ?? this.changeAmount,
      changePercent: changePercent ?? this.changePercent,
      asks: asks ?? this.asks,
      bids: bids ?? this.bids,
      trades: trades ?? this.trades,
      fetchedAt: fetchedAt,
      refreshedAt: refreshedAt ?? this.refreshedAt,
    );
  }

  factory OrderbookSnapshotData.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString();
    final rawAsks = (json['asks'] as List<dynamic>?) ?? const [];
    final rawBids = (json['bids'] as List<dynamic>?) ?? const [];
    final rawTrades = (json['trades'] as List<dynamic>?) ?? const [];
    final lastPrice = toDoubleOrNull(json['lastPrice']);
    final changeAmount = toDoubleOrNull(json['changeAmount']);
    final changePercent = toDoubleOrNull(json['changePercent']);
    double? prevClose = toDoubleOrNull(json['previousClose']);
    if (prevClose == null && lastPrice != null && changeAmount != null) {
      final derived = lastPrice - changeAmount;
      if (derived > 0) prevClose = derived;
    } else if (prevClose == null &&
        lastPrice != null &&
        changePercent != null &&
        changePercent > -99.9) {
      final derived = lastPrice / (1.0 + changePercent / 100.0);
      if (derived > 0) prevClose = derived;
    }

    return OrderbookSnapshotData(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      market: (json['market'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      timestamp: json['timestamp']?.toString(),
      lastPrice: lastPrice,
      previousClose: prevClose,
      changeAmount: changeAmount,
      changePercent: changePercent,
      asks: rawAsks
          .whereType<Map<String, dynamic>>()
          .map(OrderbookEntryData.fromJson)
          .toList(),
      bids: rawBids
          .whereType<Map<String, dynamic>>()
          .map(OrderbookEntryData.fromJson)
          .toList(),
      trades: rawTrades
          .whereType<Map<String, dynamic>>()
          .map(TradeTickData.fromJson)
          .toList(),
      fetchedAt: json['fetchedAt']?.toString(),
      refreshedAt:
          json['refreshedAt']?.toString() ?? json['fetchedAt']?.toString(),
    );
  }
}

class OrderbookUpdateData {
  const OrderbookUpdateData({
    this.timestamp,
    required this.currency,
    required this.asks,
    required this.bids,
    this.refreshedAt,
  });

  final String? timestamp;
  final String currency;
  final List<OrderbookEntryData> asks;
  final List<OrderbookEntryData> bids;
  final String? refreshedAt;

  factory OrderbookUpdateData.fromJson(Map<String, dynamic> json) {
    final rawAsks = (json['asks'] as List<dynamic>?) ?? const [];
    final rawBids = (json['bids'] as List<dynamic>?) ?? const [];
    return OrderbookUpdateData(
      timestamp: json['timestamp']?.toString(),
      currency: (json['currency'] ?? 'USD').toString(),
      asks: rawAsks
          .whereType<Map<String, dynamic>>()
          .map(OrderbookEntryData.fromJson)
          .toList(),
      bids: rawBids
          .whereType<Map<String, dynamic>>()
          .map(OrderbookEntryData.fromJson)
          .toList(),
      refreshedAt: json['refreshedAt']?.toString(),
    );
  }
}

enum OrderbookEventType { snapshot, orderbook, trade, status, error }

class OrderbookStreamEvent {
  const OrderbookStreamEvent({
    required this.type,
    this.snapshot,
    this.orderbookUpdate,
    this.tradeTick,
    this.connected,
    this.message,
  });

  final OrderbookEventType type;
  final OrderbookSnapshotData? snapshot;
  final OrderbookUpdateData? orderbookUpdate;
  final TradeTickData? tradeTick;
  final bool? connected;
  final String? message;
}

class AgentModelOption {
  const AgentModelOption({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;

  static final RegExp _geminiMajorRe =
      RegExp(r'^gemini-(\d+)(?:[.-]|$)', caseSensitive: false);

  static const String defaultGemini4ModelId = 'gemini-4-hydrogen';

  static const List<AgentModelOption> defaultGemini4Models = [
    AgentModelOption(id: 'gemini-4-hydrogen', label: 'Gemini 4 Hydrogen'),
    AgentModelOption(id: 'gemini-4-neon', label: 'Gemini 4 Neon'),
    AgentModelOption(id: 'gemini-4-carbon', label: 'Gemini 4 Carbon'),
  ];

  static bool isGemini4OrHigher(String modelId) {
    final m = _geminiMajorRe.firstMatch(modelId.trim());
    if (m == null) return false;
    final major = int.tryParse(m.group(1) ?? '');
    return major != null && major >= 4;
  }

  factory AgentModelOption.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final label = (json['label'] ?? id).toString();
    return AgentModelOption(id: id, label: label);
  }
}

class AgentGoogleStatusData {
  const AgentGoogleStatusData({
    this.configured = false,
    this.connected = false,
    this.email,
    this.missingReason,
    this.redirectUri = '',
  });

  final bool configured;
  final bool connected;
  final String? email;
  final String? missingReason;
  final String redirectUri;

  factory AgentGoogleStatusData.fromJson(Map<String, dynamic> json) {
    final rawEmail = (json['email'] ?? '').toString().trim();
    final rawReason = (json['missingReason'] ?? '').toString().trim();
    return AgentGoogleStatusData(
      configured: json['configured'] == true,
      connected: json['connected'] == true,
      email: rawEmail.isEmpty ? null : rawEmail,
      missingReason: rawReason.isEmpty ? null : rawReason,
      redirectUri: (json['redirectUri'] ?? '').toString().trim(),
    );
  }
}

class AgentStatusData {
  const AgentStatusData({
    required this.configured,
    required this.defaultModel,
    required this.models,
    this.dbConfigured = false,
    this.dbConnected = false,
    this.dbSchemas = const [],
    this.stockApiEnabled = false,
    this.google = const AgentGoogleStatusData(),
  });

  final bool configured;
  final String defaultModel;
  final List<AgentModelOption> models;
  final bool dbConfigured;
  final bool dbConnected;
  final List<String> dbSchemas;
  final bool stockApiEnabled;
  final AgentGoogleStatusData google;

  factory AgentStatusData.fromJson(Map<String, dynamic> json) {
    final raw = (json['models'] as List<dynamic>?) ?? const [];
    final filtered = raw
        .whereType<Map<String, dynamic>>()
        .map(AgentModelOption.fromJson)
        .where((m) => m.id.isNotEmpty && AgentModelOption.isGemini4OrHigher(m.id))
        .toList();
    final models = filtered.isNotEmpty
        ? filtered
        : AgentModelOption.defaultGemini4Models;
    final rawDefault = (json['defaultModel'] ?? '').toString().trim();
    final defaultModel =
        AgentModelOption.isGemini4OrHigher(rawDefault) &&
                models.any((m) => m.id == rawDefault)
            ? rawDefault
            : models.first.id;
    final rawSchemas = (json['dbSchemas'] as List<dynamic>?) ?? const [];
    final rawGoogle = json['google'];
    return AgentStatusData(
      configured: json['configured'] == true,
      defaultModel: defaultModel,
      models: models,
      dbConfigured: json['dbConfigured'] == true,
      dbConnected: json['dbConnected'] == true,
      dbSchemas: rawSchemas
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      stockApiEnabled: json['stockApiEnabled'] == true,
      google: rawGoogle is Map<String, dynamic>
          ? AgentGoogleStatusData.fromJson(rawGoogle)
          : const AgentGoogleStatusData(),
    );
  }
}

class AgentSourceData {
  const AgentSourceData({
    required this.title,
    required this.uri,
  });

  final String title;
  final String uri;

  factory AgentSourceData.fromJson(Map<String, dynamic> json) {
    final uri = (json['uri'] ?? '').toString().trim();
    final title = (json['title'] ?? uri).toString().trim();
    return AgentSourceData(title: title.isEmpty ? uri : title, uri: uri);
  }
}

class AgentToolData {
  const AgentToolData({
    required this.name,
    required this.label,
    this.write = false,
    this.ok = true,
    this.summary = '',
    this.status = 'done',
  });

  final String name;
  final String label;
  final bool write;
  final bool ok;
  final String summary;
  final String status;

  factory AgentToolData.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    final label = (json['label'] ?? name).toString().trim();
    return AgentToolData(
      name: name,
      label: label.isEmpty ? name : label,
      write: json['write'] == true,
      ok: json['ok'] != false && json['status'] != 'error',
      summary: (json['summary'] ?? '').toString().trim(),
      status: (json['status'] ?? 'done').toString().trim(),
    );
  }
}

class AgentAttachmentData {
  const AgentAttachmentData({
    required this.name,
    required this.mimeType,
    required this.base64Data,
    required this.sizeBytes,
    this.previewBytes,
  });

  final String name;
  final String mimeType;
  final String base64Data;
  final int sizeBytes;
  final List<int>? previewBytes;

  bool get isImage => mimeType.toLowerCase().startsWith('image/');

  Map<String, Object?> toJson() => {
        'name': name,
        'mimeType': mimeType,
        'data': base64Data,
      };
}

class AgentChatMessage {
  const AgentChatMessage({
    required this.role,
    required this.text,
    this.isError = false,
    this.usedDbTools = false,
    this.sources = const [],
    this.tools = const [],
    this.liveToolStatus,
    this.attachments = const [],
  });

  final String role; // 'user' | 'model'
  final String text;
  final bool isError;
  final bool usedDbTools;
  final List<AgentSourceData> sources;
  final List<AgentToolData> tools;
  final AgentToolData? liveToolStatus;
  final List<AgentAttachmentData> attachments;

  bool get isUser => role == 'user';

  AgentChatMessage copyWith({
    String? text,
    bool? isError,
    bool? usedDbTools,
    List<AgentSourceData>? sources,
    List<AgentToolData>? tools,
    AgentToolData? liveToolStatus,
    bool clearLiveToolStatus = false,
    List<AgentAttachmentData>? attachments,
  }) {
    return AgentChatMessage(
      role: role,
      text: text ?? this.text,
      isError: isError ?? this.isError,
      usedDbTools: usedDbTools ?? this.usedDbTools,
      sources: sources ?? this.sources,
      tools: tools ?? this.tools,
      liveToolStatus:
          clearLiveToolStatus ? null : (liveToolStatus ?? this.liveToolStatus),
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, Object?> toJson() => {
        'role': role,
        'text': text,
        if (usedDbTools) 'usedDbTools': true,
        if (attachments.isNotEmpty)
          'attachments': attachments.map((a) => a.toJson()).toList(),
      };
}

enum AgentStreamEventType { delta, sources, toolStatus, tools, done, error }

class AgentStreamEvent {
  const AgentStreamEvent({
    required this.type,
    this.text,
    this.sources,
    this.toolStatus,
    this.tools,
    this.usedDbTools = false,
    this.model,
    this.message,
  });

  final AgentStreamEventType type;
  final String? text;
  final List<AgentSourceData>? sources;
  final AgentToolData? toolStatus;
  final List<AgentToolData>? tools;
  final bool usedDbTools;
  final String? model;
  final String? message;
}

class MarketMapStock {
  const MarketMapStock({
    required this.symbol,
    required this.name,
    required this.sectorKey,
    required this.industry,
    this.lastPrice,
    this.changeAmount,
    this.changePercent,
    this.marketCap,
    required this.weight,
    this.volume,
  });

  final String symbol;
  final String name;
  final String sectorKey;
  final String industry;
  final double? lastPrice;
  final double? changeAmount;
  final double? changePercent;
  final double? marketCap;
  final double weight;
  final int? volume;

  factory MarketMapStock.fromJson(Map<String, dynamic> json) {
    final sym = (json['symbol'] ?? '').toString().toUpperCase();
    return MarketMapStock(
      symbol: sym,
      name: (json['name'] ?? sym).toString(),
      sectorKey: (json['sectorKey'] ?? '').toString(),
      industry: (json['industry'] ?? '').toString(),
      lastPrice: toDoubleOrNull(json['lastPrice']),
      changeAmount: toDoubleOrNull(json['changeAmount']),
      changePercent: toDoubleOrNull(json['changePercent']),
      marketCap: toDoubleOrNull(json['marketCap']),
      weight: toDoubleOrNull(json['weight']) ?? 1.0,
      volume: (json['volume'] as num?)?.toInt(),
    );
  }
}

class MarketMapSector {
  const MarketMapSector({
    required this.key,
    required this.label,
    required this.englishLabel,
    required this.totalWeight,
    this.weightedChangePercent,
    this.avgChangePercent,
    required this.items,
  });

  final String key;
  final String label;
  final String englishLabel;
  final double totalWeight;
  final double? weightedChangePercent;
  final double? avgChangePercent;
  final List<MarketMapStock> items;

  factory MarketMapSector.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return MarketMapSector(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      englishLabel: (json['englishLabel'] ?? '').toString(),
      totalWeight: toDoubleOrNull(json['totalWeight']) ?? 1.0,
      weightedChangePercent: toDoubleOrNull(json['weightedChangePercent']),
      avgChangePercent: toDoubleOrNull(json['avgChangePercent']),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(MarketMapStock.fromJson)
          .toList(),
    );
  }
}

class MarketMapData {
  const MarketMapData({
    required this.group,
    required this.source,
    required this.marketState,
    required this.totalCount,
    required this.quotedCount,
    required this.advancers,
    required this.decliners,
    required this.unchanged,
    this.weightedChangePercent,
    this.avgChangePercent,
    required this.sectors,
    this.fetchedAt,
  });

  final String group;
  final String source;
  final String marketState;
  final int totalCount;
  final int quotedCount;
  final int advancers;
  final int decliners;
  final int unchanged;
  final double? weightedChangePercent;
  final double? avgChangePercent;
  final List<MarketMapSector> sectors;
  final String? fetchedAt;

  factory MarketMapData.fromJson(Map<String, dynamic> json) {
    final rawSectors = (json['sectors'] as List<dynamic>?) ?? const [];
    return MarketMapData(
      group: (json['group'] ?? 'sp500').toString(),
      source: (json['source'] ?? 'yahoo').toString(),
      marketState: (json['marketState'] ?? 'REGULAR').toString(),
      totalCount: (json['totalCount'] as num?)?.toInt() ?? 0,
      quotedCount: (json['quotedCount'] as num?)?.toInt() ?? 0,
      advancers: (json['advancers'] as num?)?.toInt() ?? 0,
      decliners: (json['decliners'] as num?)?.toInt() ?? 0,
      unchanged: (json['unchanged'] as num?)?.toInt() ?? 0,
      weightedChangePercent: toDoubleOrNull(json['weightedChangePercent']),
      avgChangePercent: toDoubleOrNull(json['avgChangePercent']),
      sectors: rawSectors
          .whereType<Map<String, dynamic>>()
          .map(MarketMapSector.fromJson)
          .toList(),
      fetchedAt: json['fetchedAt']?.toString(),
    );
  }
}



