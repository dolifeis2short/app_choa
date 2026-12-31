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
    this.memo = '',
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
  final String memo;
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
      memo: (json['memo'] ?? '').toString(),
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
    this.monthlyLoanInterest = 0,
    this.loanInterest = 0,
    int? netAfterInterest,
    required this.totalTransferOut,
    required this.fixedExpense,
    required this.fixedSharePct,
    required this.prevExpense,
    this.prevIncome = 0,
    this.deltaPct,
    this.incomeDeltaPct,
    required this.expenseCount,
    this.incomeCount = 0,
    required this.uncategorizedCount,
    this.topCategory,
  }) : netAfterInterest = netAfterInterest ?? (netCashflow - loanInterest);

  final int totalExpense;
  final int totalIncome;
  final int netCashflow;
  final int monthlyLoanInterest;
  final int loanInterest;
  final int netAfterInterest;
  final int totalTransferOut;
  final int fixedExpense;
  final double fixedSharePct;
  final int prevExpense;
  final int prevIncome;
  final double? deltaPct;
  final double? incomeDeltaPct;
  final int expenseCount;
  final int incomeCount;
  final int uncategorizedCount;
  final FinCategoryStat? topCategory;

  factory FinKpiData.fromJson(Map<String, dynamic> json) {
    final top = json['topCategory'];
    final totalIncome = _toInt(json['totalIncome']);
    final totalExpense = _toInt(json['totalExpense']);
    final netCashflow = json['netCashflow'] != null
        ? _toInt(json['netCashflow'])
        : totalIncome - totalExpense;
    final loanInterest = _toInt(json['loanInterest']);
    final netAfterInterest = json['netAfterInterest'] != null
        ? _toInt(json['netAfterInterest'])
        : netCashflow - loanInterest;

    return FinKpiData(
      totalExpense: totalExpense,
      totalIncome: totalIncome,
      netCashflow: netCashflow,
      monthlyLoanInterest: _toInt(json['monthlyLoanInterest']),
      loanInterest: loanInterest,
      netAfterInterest: netAfterInterest,
      totalTransferOut: _toInt(json['totalTransferOut']),
      fixedExpense: _toInt(json['fixedExpense']),
      fixedSharePct: _toDouble(json['fixedSharePct']) ?? 0.0,
      prevExpense: _toInt(json['prevExpense']),
      prevIncome: _toInt(json['prevIncome']),
      deltaPct: _toDouble(json['deltaPct']),
      incomeDeltaPct: _toDouble(json['incomeDeltaPct']),
      expenseCount: _toInt(json['expenseCount']),
      incomeCount: _toInt(json['incomeCount']),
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
    this.sortOrder,
    this.serverMonthlyInterest,
    this.serverAnnualInterest,
  });

  final int id;
  final String section;
  final String category;
  final String institution;
  final String productName;
  final int principal;
  final int balance;
  final double? interestRate;
  final int? sortOrder;
  final int? serverMonthlyInterest;
  final int? serverAnnualInterest;

  bool get isLoanLike => section == 'loan' || section == 'debt';

  int get annualInterest {
    if (serverAnnualInterest != null) return serverAnnualInterest!;
    if (!isLoanLike || balance <= 0 || interestRate == null || interestRate! <= 0) {
      return 0;
    }
    return (balance * interestRate! / 100.0).round();
  }

  int get monthlyInterest {
    if (serverMonthlyInterest != null) return serverMonthlyInterest!;
    if (!isLoanLike || balance <= 0 || interestRate == null || interestRate! <= 0) {
      return 0;
    }
    return (balance * interestRate! / 100.0 / 12.0).round();
  }

  factory FinAssetEntry.fromJson(Map<String, dynamic> json) {
    final rawSort = json['sortOrder'] ?? json['sort_order'];
    return FinAssetEntry(
      id: _toInt(json['id']),
      section: (json['section'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      institution: (json['institution'] ?? '').toString(),
      productName: (json['product_name'] ?? json['productName'] ?? '').toString(),
      principal: _toInt(json['principal']),
      balance: _toInt(json['balance']),
      interestRate: _toDouble(json['interestRate'] ?? json['interest_rate']),
      sortOrder: rawSort != null ? _toInt(rawSort) : null,
      serverMonthlyInterest: json['monthlyInterest'] != null
          ? _toInt(json['monthlyInterest'])
          : null,
      serverAnnualInterest: json['annualInterest'] != null
          ? _toInt(json['annualInterest'])
          : null,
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
    this.monthlyInterestTotal = 0,
    this.annualInterestTotal = 0,
    this.weightedInterestRate,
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
  final int monthlyInterestTotal;
  final int annualInterestTotal;
  final double? weightedInterestRate;

  factory FinAssetsData.fromJson(Map<String, dynamic> json) {
    final totals = (json['totals'] as Map<String, dynamic>?) ?? const {};
    List<FinAssetEntry> parseList(dynamic raw) =>
        ((raw as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(FinAssetEntry.fromJson)
            .toList();

    final parsedDebts = parseList(json['debts']);
    final parsedLoans = parseList(json['loans']);
    final activeLoans = parsedLoans.isNotEmpty ? parsedLoans : parsedDebts;

    double exactAnnual = 0;
    int ratedBalance = 0;
    for (final l in activeLoans) {
      if (l.balance > 0 && l.interestRate != null && l.interestRate! > 0) {
        exactAnnual += (l.balance * l.interestRate!) / 100.0;
        ratedBalance += l.balance;
      }
    }

    final annualInt = totals['annualInterest'] != null
        ? _toInt(totals['annualInterest'])
        : exactAnnual.round();
    final monthlyInt = totals['monthlyInterest'] != null
        ? _toInt(totals['monthlyInterest'])
        : (exactAnnual / 12.0).round();
    final weightedRate = totals['weightedInterestRate'] != null
        ? _toDouble(totals['weightedInterestRate'])
        : (ratedBalance > 0
            ? ((exactAnnual / ratedBalance) * 10000).round() / 100.0
            : null);

    return FinAssetsData(
      snapshotDate: json['snapshotDate']?.toString(),
      assetsTotal: _toInt(totals['assets']),
      investmentsTotal: _toInt(totals['investments']),
      debtsTotal: _toInt(totals['debts']),
      netWorth: _toInt(totals['netWorth']),
      assets: parseList(json['assets']),
      investments: parseList(json['investments']),
      debts: parsedDebts,
      loans: parsedLoans,
      monthlyInterestTotal: monthlyInt,
      annualInterestTotal: annualInt,
      weightedInterestRate: weightedRate,
    );
  }
}

const List<String> kFinDefaultCategories = [
  '소득',
  '이체',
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

/// Orders Fin categories so '소득' is 1st, '이체' is 2nd, and '기타', '미분류' are last.
List<String> orderFinCategories(Iterable<String> raw) {
  final seen = <String>{};
  final deduped = <String>[];
  for (final c in raw) {
    final t = c.trim();
    if (t.isNotEmpty && seen.add(t)) deduped.add(t);
  }
  if (!seen.contains('미분류')) deduped.add('미분류');
  int rank(String name) {
    if (name == '소득') return 0;
    if (name == '이체') return 1;
    if (name == '기타') return 3;
    if (name == '미분류') return 4;
    return 2;
  }

  final indexed = deduped.asMap().entries.toList()
    ..sort((a, b) {
      final diff = rank(a.value) - rank(b.value);
      return diff != 0 ? diff : a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}

class FinNotificationTokenInfo {
  const FinNotificationTokenInfo({
    required this.hasToken,
    this.token,
    this.tokenPrefix,
    this.label,
    this.lastUsedAt,
    this.createdAt,
  });

  final bool hasToken;
  final String? token;
  final String? tokenPrefix;
  final String? label;
  final String? lastUsedAt;
  final String? createdAt;

  factory FinNotificationTokenInfo.fromJson(Map<String, dynamic> json) {
    final rawToken = json['token']?.toString();
    return FinNotificationTokenInfo(
      hasToken: json['hasToken'] == true || (rawToken != null && rawToken.isNotEmpty),
      token: rawToken,
      tokenPrefix: json['tokenPrefix']?.toString(),
      label: json['label']?.toString(),
      lastUsedAt: json['lastUsedAt']?.toString(),
      createdAt: json['createdAt']?.toString(),
    );
  }
}

class FinNotificationStats {
  const FinNotificationStats({
    required this.total,
    required this.paymentCount,
    required this.cancelCount,
    required this.insertedCount,
    required this.ignoredCount,
  });

  static const FinNotificationStats empty = FinNotificationStats(
    total: 0,
    paymentCount: 0,
    cancelCount: 0,
    insertedCount: 0,
    ignoredCount: 0,
  );

  final int total;
  final int paymentCount;
  final int cancelCount;
  final int insertedCount;
  final int ignoredCount;

  factory FinNotificationStats.fromJson(Map<String, dynamic> json) {
    final inserted = _toInt(json['insertedCount']);
    return FinNotificationStats(
      total: _toInt(json['total']),
      paymentCount: json['paymentCount'] != null
          ? _toInt(json['paymentCount'])
          : inserted,
      cancelCount: _toInt(json['cancelCount']),
      insertedCount: inserted,
      ignoredCount: _toInt(json['ignoredCount']),
    );
  }
}

class FinNotificationLogItem {
  const FinNotificationLogItem({
    required this.id,
    required this.packageName,
    required this.appLabel,
    required this.title,
    required this.body,
    required this.postedAt,
    required this.eventKind,
    required this.status,
    this.parsedAmount,
    this.discountAmount,
    required this.merchant,
    required this.cardName,
    this.transactionId,
    required this.detailMessage,
  });

  final int id;
  final String packageName;
  final String appLabel;
  final String title;
  final String body;
  final String postedAt;
  final String eventKind;
  final String status;
  final int? parsedAmount;
  final int? discountAmount;
  final String merchant;
  final String cardName;
  final int? transactionId;
  final String detailMessage;

  factory FinNotificationLogItem.fromJson(Map<String, dynamic> json) {
    return FinNotificationLogItem(
      id: _toInt(json['id']),
      packageName: (json['packageName'] ?? '').toString(),
      appLabel: (json['appLabel'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      postedAt: (json['postedAt'] ?? '').toString(),
      eventKind: (json['eventKind'] ?? 'ignored').toString(),
      status: (json['status'] ?? 'ignored').toString(),
      parsedAmount: json['parsedAmount'] != null ? _toInt(json['parsedAmount']) : null,
      discountAmount: json['discountAmount'] != null ? _toInt(json['discountAmount']) : null,
      merchant: (json['merchant'] ?? '').toString(),
      cardName: (json['cardName'] ?? '').toString(),
      transactionId: json['transactionId'] != null ? _toInt(json['transactionId']) : null,
      detailMessage: (json['detailMessage'] ?? '').toString(),
    );
  }
}

class FinNotificationLogsResponse {
  const FinNotificationLogsResponse({
    required this.items,
    required this.stats,
    required this.token,
  });

  static const FinNotificationLogsResponse empty = FinNotificationLogsResponse(
    items: [],
    stats: FinNotificationStats.empty,
    token: FinNotificationTokenInfo(hasToken: false),
  );

  final List<FinNotificationLogItem> items;
  final FinNotificationStats stats;
  final FinNotificationTokenInfo token;

  factory FinNotificationLogsResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    final rawStats = json['stats'];
    final rawToken = json['token'];
    return FinNotificationLogsResponse(
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(FinNotificationLogItem.fromJson)
          .toList(),
      stats: rawStats is Map<String, dynamic>
          ? FinNotificationStats.fromJson(rawStats)
          : FinNotificationStats.empty,
      token: rawToken is Map<String, dynamic>
          ? FinNotificationTokenInfo.fromJson(rawToken)
          : const FinNotificationTokenInfo(hasToken: false),
    );
  }
}

class FinNotificationIngestResult {
  const FinNotificationIngestResult({
    required this.ok,
    required this.status,
    required this.eventKind,
    this.transactionId,
    this.finalAmount,
    this.discountApplied = 0,
    required this.message,
  });

  final bool ok;
  final String status;
  final String eventKind;
  final int? transactionId;
  final int? finalAmount;
  final int discountApplied;
  final String message;

  factory FinNotificationIngestResult.fromJson(Map<String, dynamic> json) {
    return FinNotificationIngestResult(
      ok: json['ok'] == true,
      status: (json['status'] ?? '').toString(),
      eventKind: (json['eventKind'] ?? '').toString(),
      transactionId: json['transactionId'] != null ? _toInt(json['transactionId']) : null,
      finalAmount: json['finalAmount'] != null ? _toInt(json['finalAmount']) : null,
      discountApplied: _toInt(json['discountApplied']),
      message: (json['message'] ?? '').toString(),
    );
  }
}

class FinCategoryItem {
  const FinCategoryItem({
    required this.id,
    required this.name,
    this.sortOrder = 100,
    this.txCount = 0,
    this.monthTxCount,
    this.isProtected = false,
  });

  final int id;
  final String name;
  final int sortOrder;
  final int txCount;
  final int? monthTxCount;
  final bool isProtected;

  factory FinCategoryItem.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString();
    final rawMonthCount = json['monthTxCount'] ?? json['month_tx_count'];
    return FinCategoryItem(
      id: _toInt(json['id']),
      name: name,
      sortOrder: _toInt(json['sortOrder'] ?? json['sort_order'], 100),
      txCount: _toInt(json['txCount'] ?? json['tx_count']),
      monthTxCount: rawMonthCount == null ? null : _toInt(rawMonthCount),
      isProtected: json['isProtected'] == true || name == '미분류',
    );
  }
}

class FinCategoryRenameResult {
  const FinCategoryRenameResult({
    required this.item,
    required this.previousName,
    required this.updatedTransactions,
    required this.updatedRules,
  });

  final FinCategoryItem item;
  final String previousName;
  final int updatedTransactions;
  final int updatedRules;

  factory FinCategoryRenameResult.fromJson(Map<String, dynamic> json) {
    return FinCategoryRenameResult(
      item: FinCategoryItem.fromJson(
        (json['item'] as Map<String, dynamic>?) ?? const {},
      ),
      previousName: (json['previousName'] ?? '').toString(),
      updatedTransactions: _toInt(json['updatedTransactions']),
      updatedRules: _toInt(json['updatedRules']),
    );
  }
}

class FinCategoryDeleteResult {
  const FinCategoryDeleteResult({
    required this.deletedId,
    required this.deletedName,
    required this.reassignedTransactions,
    required this.reassignedRules,
  });

  final int deletedId;
  final String deletedName;
  final int reassignedTransactions;
  final int reassignedRules;

  factory FinCategoryDeleteResult.fromJson(Map<String, dynamic> json) {
    return FinCategoryDeleteResult(
      deletedId: _toInt(json['deletedId']),
      deletedName: (json['deletedName'] ?? '').toString(),
      reassignedTransactions: _toInt(json['reassignedTransactions']),
      reassignedRules: _toInt(json['reassignedRules']),
    );
  }
}


