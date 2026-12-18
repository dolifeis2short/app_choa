// Models for the native Fin (fin.choa.info) personal ledger & card statement tabs.

int _toInt(dynamic value, [int fallback = 0]) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.round();
  final parsed = num.tryParse(value.toString().replaceAll(',', '').trim());
  return parsed != null ? parsed.round() : fallback;
}

double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '').trim());
}

class FinMonthOption {
  const FinMonthOption({required this.month, required this.count});

  final String month;
  final int count;

  factory FinMonthOption.fromJson(Map<String, dynamic> json) {
    return FinMonthOption(
      month: (json['month'] ?? '').toString(),
      count: _toInt(json['count']),
    );
  }
}

Map<String, int> _parseIntMap(dynamic raw) {
  if (raw is! Map) return const {};
  final out = <String, int>{};
  raw.forEach((key, value) {
    final k = key.toString().trim();
    final v = _toInt(value);
    if (k.isNotEmpty && v > 0) {
      out[k] = v;
    }
  });
  return out;
}

class FinBudgetInfo {
  const FinBudgetInfo({
    required this.yearMonth,
    required this.monthlyBudget,
    this.isCustomForMonth = false,
    this.categoryBudgets = const {},
  });

  final String yearMonth;
  final int monthlyBudget;
  final bool isCustomForMonth;
  final Map<String, int> categoryBudgets;

  factory FinBudgetInfo.fromJson(Map<String, dynamic> json) {
    return FinBudgetInfo(
      yearMonth: (json['yearMonth'] ?? json['year_month'] ?? 'DEFAULT').toString(),
      monthlyBudget: _toInt(json['monthlyBudget'] ?? json['monthly_budget'], 2500000),
      isCustomForMonth: json['isCustomForMonth'] == true,
      categoryBudgets: _parseIntMap(
        json['categoryBudgets'] ?? json['category_budgets'],
      ),
    );
  }
}

class FinCategoryBudgetStatus {
  const FinCategoryBudgetStatus({
    required this.category,
    required this.spent,
    required this.limit,
    required this.remaining,
    required this.ratioPct,
    required this.status,
    this.isTotal = false,
    this.threshold,
  });

  final String category;
  final int spent;
  final int limit;
  final int remaining;
  final double ratioPct;
  final String status; // ok | warning | exceeded
  final bool isTotal;
  final int? threshold; // 80 | 100

  bool get isExceeded => status == 'exceeded';
  bool get isWarning => status == 'warning';

  factory FinCategoryBudgetStatus.fromJson(Map<String, dynamic> json) {
    return FinCategoryBudgetStatus(
      category: (json['category'] ?? '').toString(),
      spent: _toInt(json['spent']),
      limit: _toInt(json['limit']),
      remaining: _toInt(json['remaining']),
      ratioPct: _toDouble(json['ratioPct']) ?? 0.0,
      status: (json['status'] ?? 'ok').toString(),
      isTotal: json['isTotal'] == true,
      threshold: json['threshold'] != null ? _toInt(json['threshold']) : null,
    );
  }
}

class FinCategoryStat {
  const FinCategoryStat({
    required this.category,
    required this.amount,
    required this.count,
    required this.sharePct,
    this.budgetLimit,
    this.budgetPct,
    this.budgetStatus,
  });

  final String category;
  final int amount;
  final int count;
  final double sharePct;
  final int? budgetLimit;
  final double? budgetPct;
  final String? budgetStatus; // ok | warning | exceeded

  factory FinCategoryStat.fromJson(Map<String, dynamic> json) {
    final rawLimit = json['budgetLimit'];
    return FinCategoryStat(
      category: (json['category'] ?? '미분류').toString(),
      amount: _toInt(json['amount']),
      count: _toInt(json['count']),
      sharePct: _toDouble(json['sharePct']) ?? 0.0,
      budgetLimit: rawLimit != null ? _toInt(rawLimit) : null,
      budgetPct: _toDouble(json['budgetPct']),
      budgetStatus: json['budgetStatus']?.toString(),
    );
  }
}

class FinMethodStat {
  const FinMethodStat({
    required this.name,
    required this.amount,
    required this.count,
    required this.methodType,
    required this.colorHex,
    required this.sharePct,
  });

  final String name;
  final int amount;
  final int count;
  final String methodType;
  final String colorHex;
  final double sharePct;

  factory FinMethodStat.fromJson(Map<String, dynamic> json) {
    return FinMethodStat(
      name: (json['name'] ?? '기타').toString(),
      amount: _toInt(json['amount']),
      count: _toInt(json['count']),
      methodType: (json['methodType'] ?? json['method_type'] ?? 'credit_card').toString(),
      colorHex: (json['color'] ?? '#3182f6').toString(),
      sharePct: _toDouble(json['sharePct']) ?? 0.0,
    );
  }
}

class FinTrendPoint {
  const FinTrendPoint({
    required this.month,
    required this.expense,
    required this.income,
  });

  final String month;
  final int expense;
  final int income;

  factory FinTrendPoint.fromJson(Map<String, dynamic> json) {
    return FinTrendPoint(
      month: (json['month'] ?? '').toString(),
      expense: _toInt(json['expense']),
      income: _toInt(json['income']),
    );
  }
}

class FinFixedItem {
  const FinFixedItem({
    required this.id,
    required this.txDate,
    required this.merchant,
    required this.category,
    required this.amount,
    required this.paymentMethodName,
    required this.isFixed,
    required this.installmentMonths,
    required this.installmentCurrent,
  });

  final int id;
  final String txDate;
  final String merchant;
  final String category;
  final int amount;
  final String paymentMethodName;
  final bool isFixed;
  final int installmentMonths;
  final int installmentCurrent;

  factory FinFixedItem.fromJson(Map<String, dynamic> json) {
    return FinFixedItem(
      id: _toInt(json['id']),
      txDate: (json['tx_date'] ?? json['txDate'] ?? '').toString(),
      merchant: (json['merchant'] ?? '').toString(),
      category: (json['category'] ?? '미분류').toString(),
      amount: _toInt(json['amount']),
      paymentMethodName:
          (json['payment_method_name'] ?? json['paymentMethodName'] ?? '').toString(),
      isFixed: json['is_fixed'] == true || json['isFixed'] == true,
      installmentMonths: _toInt(json['installment_months'] ?? json['installmentMonths'], 1),
      installmentCurrent: _toInt(json['installment_current'] ?? json['installmentCurrent'], 1),
    );
  }
}

class FinRecurringMerchant {
  const FinRecurringMerchant({
    required this.merchant,
    required this.category,
    required this.paymentMethodName,
    required this.activeMonths,
    required this.totalCount,
    required this.avgAmount,
    required this.lastDate,
  });

  final String merchant;
  final String category;
  final String paymentMethodName;
  final int activeMonths;
  final int totalCount;
  final int avgAmount;
  final String lastDate;

  factory FinRecurringMerchant.fromJson(Map<String, dynamic> json) {
    return FinRecurringMerchant(
      merchant: (json['merchant'] ?? '').toString(),
      category: (json['category'] ?? '미분류').toString(),
      paymentMethodName:
          (json['payment_method_name'] ?? json['paymentMethodName'] ?? '').toString(),
      activeMonths: _toInt(json['active_months'] ?? json['activeMonths']),
      totalCount: _toInt(json['total_count'] ?? json['totalCount']),
      avgAmount: _toInt(json['avgAmount'] ?? json['avg_amount']),
      lastDate: (json['last_date'] ?? json['lastDate'] ?? '').toString(),
    );
  }
}

class FinKpiData {
  const FinKpiData({
    required this.totalExpense,
    required this.totalIncome,
    required this.netCashflow,
    required this.totalTransferOut,
    required this.fixedExpense,
    required this.fixedSharePct,
    required this.prevExpense,
    this.deltaPct,
    required this.expenseCount,
    required this.uncategorizedCount,
    this.topCategory,
  });

  final int totalExpense;
  final int totalIncome;
  final int netCashflow;
  final int totalTransferOut;
  final int fixedExpense;
  final double fixedSharePct;
  final int prevExpense;
  final double? deltaPct;
  final int expenseCount;
  final int uncategorizedCount;
  final FinCategoryStat? topCategory;

  factory FinKpiData.fromJson(Map<String, dynamic> json) {
    final top = json['topCategory'];
    return FinKpiData(
      totalExpense: _toInt(json['totalExpense']),
      totalIncome: _toInt(json['totalIncome']),
      netCashflow: _toInt(json['netCashflow']),
      totalTransferOut: _toInt(json['totalTransferOut']),
      fixedExpense: _toInt(json['fixedExpense']),
      fixedSharePct: _toDouble(json['fixedSharePct']) ?? 0.0,
      prevExpense: _toInt(json['prevExpense']),
      deltaPct: _toDouble(json['deltaPct']),
      expenseCount: _toInt(json['expenseCount']),
      uncategorizedCount: _toInt(json['uncategorizedCount']),
      topCategory: top is Map<String, dynamic> ? FinCategoryStat.fromJson(top) : null,
    );
  }
}

class FinDashboardData {
  const FinDashboardData({
    required this.month,
    required this.months,
    required this.budget,
    required this.kpi,
    required this.categories,
    required this.methods,
    required this.trend,
    required this.fixedItems,
    required this.recurringMerchants,
    required this.allPaymentMethodNames,
    required this.availableCategories,
    this.categoryBudgetStatuses = const [],
    this.budgetAlerts = const [],
  });

  final String month;
  final List<FinMonthOption> months;
  final FinBudgetInfo budget;
  final FinKpiData kpi;
  final List<FinCategoryStat> categories;
  final List<FinMethodStat> methods;
  final List<FinTrendPoint> trend;
  final List<FinFixedItem> fixedItems;
  final List<FinRecurringMerchant> recurringMerchants;
  final List<String> allPaymentMethodNames;
  final List<String> availableCategories;
  final List<FinCategoryBudgetStatus> categoryBudgetStatuses;
  final List<FinCategoryBudgetStatus> budgetAlerts;

  factory FinDashboardData.fromJson(Map<String, dynamic> json) {
    final rawMonths = (json['months'] as List<dynamic>?) ?? const [];
    final rawCats = (json['categories'] as List<dynamic>?) ?? const [];
    final rawMethods = (json['methods'] as List<dynamic>?) ?? const [];
    final rawTrend = (json['trend'] as List<dynamic>?) ?? const [];
    final rawFixed = (json['fixedItems'] as List<dynamic>?) ?? const [];
    final rawRecurring = (json['recurringMerchants'] as List<dynamic>?) ?? const [];
    final rawAllMethods = (json['allPaymentMethods'] as List<dynamic>?) ?? const [];
    final rawAvailCats = (json['availableCategories'] as List<dynamic>?) ?? const [];
    final rawCatBudgets =
        (json['categoryBudgetStatuses'] as List<dynamic>?) ?? const [];
    final rawAlerts = (json['budgetAlerts'] as List<dynamic>?) ?? const [];

    return FinDashboardData(
      month: (json['month'] ?? '').toString(),
      months: rawMonths
          .whereType<Map<String, dynamic>>()
          .map(FinMonthOption.fromJson)
          .toList(),
      budget: json['budget'] is Map<String, dynamic>
          ? FinBudgetInfo.fromJson(json['budget'] as Map<String, dynamic>)
          : const FinBudgetInfo(yearMonth: 'DEFAULT', monthlyBudget: 2500000),
      kpi: json['kpi'] is Map<String, dynamic>
          ? FinKpiData.fromJson(json['kpi'] as Map<String, dynamic>)
          : const FinKpiData(
              totalExpense: 0,
              totalIncome: 0,
              netCashflow: 0,
              totalTransferOut: 0,
              fixedExpense: 0,
              fixedSharePct: 0,
              prevExpense: 0,
              expenseCount: 0,
              uncategorizedCount: 0,
            ),
      categories: rawCats
          .whereType<Map<String, dynamic>>()
          .map(FinCategoryStat.fromJson)
          .toList(),
      methods: rawMethods
          .whereType<Map<String, dynamic>>()
          .map(FinMethodStat.fromJson)
          .toList(),
      trend: rawTrend
          .whereType<Map<String, dynamic>>()
          .map(FinTrendPoint.fromJson)
          .toList(),
      fixedItems: rawFixed
          .whereType<Map<String, dynamic>>()
          .map(FinFixedItem.fromJson)
          .toList(),
      recurringMerchants: rawRecurring
          .whereType<Map<String, dynamic>>()
          .map(FinRecurringMerchant.fromJson)
          .toList(),
      allPaymentMethodNames: rawAllMethods
          .whereType<Map<String, dynamic>>()
          .map((e) => (e['name'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList(),
      availableCategories: rawAvailCats.map((e) => e.toString()).toList(),
      categoryBudgetStatuses: rawCatBudgets
          .whereType<Map<String, dynamic>>()
          .map(FinCategoryBudgetStatus.fromJson)
          .toList(),
      budgetAlerts: rawAlerts
          .whereType<Map<String, dynamic>>()
          .map(FinCategoryBudgetStatus.fromJson)
          .toList(),
    );
  }
}

class FinTransactionItem {
  const FinTransactionItem({
    required this.id,
    required this.txDate,
    required this.txTime,
    required this.txType,
    required this.category,
    required this.subcategory,
    required this.merchant,
    required this.amount,
    required this.currency,
    required this.paymentMethodName,
    required this.memo,
    required this.isFixed,
    required this.installmentMonths,
    required this.installmentCurrent,
    required this.isExcluded,
  });

  final int id;
  final String txDate;
  final String txTime;
  final String txType; // expense | income | transfer
  final String category;
  final String subcategory;
  final String merchant;
  final int amount; // signed KRW (expense negative, income positive)
  final String currency;
  final String paymentMethodName;
  final String memo;
  final bool isFixed;
  final int installmentMonths;
  final int installmentCurrent;
  final bool isExcluded;

  factory FinTransactionItem.fromJson(Map<String, dynamic> json) {
    return FinTransactionItem(
      id: _toInt(json['id']),
      txDate: (json['tx_date'] ?? json['txDate'] ?? '').toString(),
      txTime: (json['tx_time'] ?? json['txTime'] ?? '00:00:00').toString(),
      txType: (json['tx_type'] ?? json['txType'] ?? 'expense').toString(),
      category: (json['category'] ?? '미분류').toString(),
      subcategory: (json['subcategory'] ?? '').toString(),
      merchant: (json['merchant'] ?? '').toString(),
      amount: _toInt(json['amount']),
      currency: (json['currency'] ?? 'KRW').toString(),
      paymentMethodName:
          (json['payment_method_name'] ?? json['paymentMethodName'] ?? '').toString(),
      memo: (json['memo'] ?? '').toString(),
      isFixed: json['is_fixed'] == true || json['isFixed'] == true,
      installmentMonths: _toInt(json['installment_months'] ?? json['installmentMonths'], 1),
      installmentCurrent: _toInt(json['installment_current'] ?? json['installmentCurrent'], 1),
      isExcluded: json['is_excluded'] == true || json['isExcluded'] == true,
    );
  }
}

class FinTransactionsResponse {
  const FinTransactionsResponse({
    required this.total,
    required this.signedSum,
    required this.limit,
    required this.offset,
    required this.items,
  });

  final int total;
  final int signedSum;
  final int limit;
  final int offset;
  final List<FinTransactionItem> items;

  factory FinTransactionsResponse.fromJson(Map<String, dynamic> json) {
    final raw = (json['items'] as List<dynamic>?) ?? const [];
    return FinTransactionsResponse(
      total: _toInt(json['total']),
      signedSum: _toInt(json['signedSum']),
      limit: _toInt(json['limit'], 100),
      offset: _toInt(json['offset']),
      items: raw
          .whereType<Map<String, dynamic>>()
          .map(FinTransactionItem.fromJson)
          .toList(),
    );
  }
}

class FinCategoryRule {
  const FinCategoryRule({
    required this.id,
    required this.keyword,
    required this.category,
    required this.subcategory,
    required this.txType,
    required this.priority,
  });

  final int id;
  final String keyword;
  final String category;
  final String subcategory;
  final String txType;
  final int priority;

  factory FinCategoryRule.fromJson(Map<String, dynamic> json) {
    return FinCategoryRule(
      id: _toInt(json['id']),
      keyword: (json['keyword'] ?? '').toString(),
      category: (json['category'] ?? '미분류').toString(),
      subcategory: (json['subcategory'] ?? '').toString(),
      txType: (json['tx_type'] ?? json['txType'] ?? 'expense').toString(),
      priority: _toInt(json['priority'], 100),
    );
  }
}

class FinImportLogItem {
  const FinImportLogItem({
    required this.id,
    required this.filename,
    required this.sourceType,
    required this.totalRows,
    required this.insertedRows,
    this.mergedRows = 0,
    required this.skippedRows,
    this.periodStart,
    this.periodEnd,
    this.createdAt,
  });

  final int id;
  final String filename;
  final String sourceType;
  final int totalRows;
  final int insertedRows;
  final int mergedRows;
  final int skippedRows;
  final String? periodStart;
  final String? periodEnd;
  final String? createdAt;

  factory FinImportLogItem.fromJson(Map<String, dynamic> json) {
    return FinImportLogItem(
      id: _toInt(json['id']),
      filename: (json['filename'] ?? '').toString(),
      sourceType: (json['source_type'] ?? json['sourceType'] ?? '').toString(),
      totalRows: _toInt(json['total_rows'] ?? json['totalRows']),
      insertedRows: _toInt(json['inserted_rows'] ?? json['insertedRows']),
      mergedRows: _toInt(json['merged_rows'] ?? json['mergedRows']),
      skippedRows: _toInt(json['skipped_rows'] ?? json['skippedRows']),
      periodStart: (json['period_start'] ?? json['periodStart'])?.toString(),
      periodEnd: (json['period_end'] ?? json['periodEnd'])?.toString(),
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
    );
  }
}

class FinImportResult {
  const FinImportResult({
    required this.importId,
    required this.filename,
    required this.sourceType,
    required this.totalRows,
    required this.insertedRows,
    this.mergedRows = 0,
    required this.skippedRows,
    required this.autoClassified,
    required this.netWorthSaved,
    this.periodStart,
    this.periodEnd,
    this.budgetAlerts = const [],
  });

  final int importId;
  final String filename;
  final String sourceType;
  final int totalRows;
  final int insertedRows;
  final int mergedRows;
  final int skippedRows;
  final int autoClassified;
  final int netWorthSaved;
  final String? periodStart;
  final String? periodEnd;
  final List<FinCategoryBudgetStatus> budgetAlerts;

  factory FinImportResult.fromJson(Map<String, dynamic> json) {
    final rawAlerts = (json['budgetAlerts'] as List<dynamic>?) ?? const [];
    return FinImportResult(
      importId: _toInt(json['importId']),
      filename: (json['filename'] ?? '').toString(),
      sourceType: (json['sourceType'] ?? '').toString(),
      totalRows: _toInt(json['totalRows']),
      insertedRows: _toInt(json['insertedRows']),
      mergedRows: _toInt(json['mergedRows']),
      skippedRows: _toInt(json['skippedRows']),
      autoClassified: _toInt(json['autoClassified']),
      netWorthSaved: _toInt(json['netWorthSaved']),
      periodStart: json['periodStart']?.toString(),
      periodEnd: json['periodEnd']?.toString(),
      budgetAlerts: rawAlerts
          .whereType<Map<String, dynamic>>()
          .map(FinCategoryBudgetStatus.fromJson)
          .toList(),
    );
  }
}

class FinAssetEntry {
  const FinAssetEntry({
    required this.id,
    required this.section,
    required this.category,
    required this.institution,
    required this.productName,
    required this.principal,
    required this.balance,
    this.interestRate,
  });

  final int id;
  final String section;
  final String category;
  final String institution;
  final String productName;
  final int principal;
  final int balance;
  final double? interestRate;

  factory FinAssetEntry.fromJson(Map<String, dynamic> json) {
    return FinAssetEntry(
      id: _toInt(json['id']),
      section: (json['section'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      institution: (json['institution'] ?? '').toString(),
      productName: (json['product_name'] ?? json['productName'] ?? '').toString(),
      principal: _toInt(json['principal']),
      balance: _toInt(json['balance']),
      interestRate: _toDouble(json['interestRate'] ?? json['interest_rate']),
    );
  }
}

class FinAssetsData {
  const FinAssetsData({
    this.snapshotDate,
    required this.assetsTotal,
    required this.investmentsTotal,
    required this.debtsTotal,
    required this.netWorth,
    required this.assets,
    required this.investments,
    required this.debts,
    required this.loans,
  });

  final String? snapshotDate;
  final int assetsTotal;
  final int investmentsTotal;
  final int debtsTotal;
  final int netWorth;
  final List<FinAssetEntry> assets;
  final List<FinAssetEntry> investments;
  final List<FinAssetEntry> debts;
  final List<FinAssetEntry> loans;

  factory FinAssetsData.fromJson(Map<String, dynamic> json) {
    final totals = (json['totals'] as Map<String, dynamic>?) ?? const {};
    List<FinAssetEntry> parseList(dynamic raw) =>
        ((raw as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(FinAssetEntry.fromJson)
            .toList();

    return FinAssetsData(
      snapshotDate: json['snapshotDate']?.toString(),
      assetsTotal: _toInt(totals['assets']),
      investmentsTotal: _toInt(totals['investments']),
      debtsTotal: _toInt(totals['debts']),
      netWorth: _toInt(totals['netWorth']),
      assets: parseList(json['assets']),
      investments: parseList(json['investments']),
      debts: parseList(json['debts']),
      loans: parseList(json['loans']),
    );
  }
}

const List<String> kFinDefaultCategories = [
  '식사',
  '카페/간식',
  '교통',
  '생활',
  '문화/여가',
  '자동차',
  '의료/건강',
  '의복/미용',
  '주거/통신',
  '여행/숙박',
  '교육',
  '육아',
  '경조사',
  '쇼핑',
  '구독/고정비',
  '금융/세금',
  '미분류',
];
