import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../utils/fin_formatters.dart';

/// Daily aggregation for a single calendar cell.
class _DayAggregate {
  int expense = 0;
  int income = 0;
  final List<FinTransactionItem> items = [];
}

/// Galaxy S24-optimized native monthly spending calendar ("소비 달력")
/// displaying daily expenses/incomes on a 7-column grid with subtle spend
/// intensity shading and an interactive selected-day transaction ledger below.
class FinCalendarView extends StatelessWidget {
  const FinCalendarView({
    super.key,
    required this.yearMonth,
    required this.items,
    required this.selectedDay,
    required this.loading,
    required this.onSelectDay,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onTapTransaction,
    required this.onAddForDate,
    required this.onRefresh,
    this.onPickMonth,
    this.onJumpToday,
  });

  final String yearMonth;
  final List<FinTransactionItem> items;
  final int selectedDay;
  final bool loading;
  final ValueChanged<int> onSelectDay;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final ValueChanged<FinTransactionItem> onTapTransaction;
  final ValueChanged<String> onAddForDate;
  final Future<void> Function() onRefresh;
  final VoidCallback? onPickMonth;
  final VoidCallback? onJumpToday;

  static ({int year, int month}) parseYearMonth(String ym) {
    final parts = ym.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) {
        return (year: y, month: m);
      }
    }
    final now = DateTime.now();
    return (year: now.year, month: now.month);
  }

  static String formatYearMonth(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  static String shiftYearMonth(String ym, int deltaMonths) {
    final parsed = parseYearMonth(ym);
    final shifted = DateTime(parsed.year, parsed.month + deltaMonths, 1);
    return formatYearMonth(shifted.year, shifted.month);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final parsed = parseYearMonth(yearMonth);
    final year = parsed.year;
    final month = parsed.month;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekdaySun0 = DateTime(year, month, 1).weekday % 7; // Sun=0..Sat=6
    final safeSelectedDay = selectedDay.clamp(1, daysInMonth);

    final now = DateTime.now();
    final isCurrentMonth = now.year == year && now.month == month;
    final todayDay = isCurrentMonth ? now.day : -1;

    // Aggregate items by day of month
    final byDay = <int, _DayAggregate>{};
    var monthExpense = 0;
    var monthIncome = 0;

    for (final tx in items) {
      final parts = tx.txDate.split('-');
      if (parts.length != 3) continue;
      final ty = int.tryParse(parts[0]);
      final tm = int.tryParse(parts[1]);
      final td = int.tryParse(parts[2]);
      if (ty != year || tm != month || td == null || td < 1 || td > daysInMonth) {
        continue;
      }
      final agg = byDay.putIfAbsent(td, _DayAggregate.new);
      agg.items.add(tx);
      if (!tx.isExcluded) {
        if (tx.txType == 'expense' || (tx.txType != 'income' && tx.txType != 'transfer' && tx.amount < 0)) {
          final absAmt = tx.amount.abs();
          agg.expense += absAmt;
          monthExpense += absAmt;
        } else if (tx.txType == 'income' && tx.amount > 0) {
          agg.income += tx.amount;
          monthIncome += tx.amount;
        }
      }
    }

    var maxDailyExpense = 0;
    var spendDays = 0;
    for (final entry in byDay.entries) {
      if (entry.value.expense > 0) {
        spendDays += 1;
        if (entry.value.expense > maxDailyExpense) {
          maxDailyExpense = entry.value.expense;
        }
      }
    }

    final elapsedDays = isCurrentMonth ? math.min(now.day, daysInMonth) : daysInMonth;
    final noSpendDays = math.max(0, elapsedDays - spendDays);
    final avgDailyExpense = elapsedDays > 0 ? (monthExpense / elapsedDays).round() : 0;

    final selectedAgg = byDay[safeSelectedDay];
    final selectedItems = selectedAgg?.items ?? const <FinTransactionItem>[];
    final selectedDateObj = DateTime(year, month, safeSelectedDay);
    final selectedDateStr =
        '$year-${month.toString().padLeft(2, '0')}-${safeSelectedDay.toString().padLeft(2, '0')}';

    final expenseColor =
        isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
    final incomeColor =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
    final sunColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFEF4444);
    final satColor =
        isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final accentGreen =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);

    final totalCells = firstWeekdaySun0 + daysInMonth;
    final weekCount = (totalCells / 7).ceil();

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        children: [
          // Month navigator & monthly summary card
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: '이전 달',
                        visualDensity: VisualDensity.compact,
                        onPressed: onPreviousMonth,
                        icon: const Icon(Icons.chevron_left_rounded, size: 22),
                      ),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: onPickMonth,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$year년 $month월',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (onPickMonth != null) ...[
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 20,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '다음 달',
                        visualDensity: VisualDensity.compact,
                        onPressed: onNextMonth,
                        icon: const Icon(Icons.chevron_right_rounded, size: 22),
                      ),
                      if (onJumpToday != null &&
                          (!isCurrentMonth || safeSelectedDay != now.day))
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: TextButton(
                            onPressed: onJumpToday,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 32),
                            ),
                            child: const Text('오늘'),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _MonthMetricCell(
                            label: '월 지출',
                            value: monthExpense > 0
                                ? '-${formatKrw(monthExpense)}'
                                : '0원',
                            color: monthExpense > 0
                                ? expenseColor
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: cs.outlineVariant.withValues(alpha: 0.5),
                        ),
                        Expanded(
                          child: _MonthMetricCell(
                            label: '월 수입',
                            value: monthIncome > 0
                                ? '+${formatKrw(monthIncome)}'
                                : '0원',
                            color: monthIncome > 0
                                ? incomeColor
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          color: cs.outlineVariant.withValues(alpha: 0.5),
                        ),
                        Expanded(
                          child: _MonthMetricCell(
                            label: '합계',
                            value: formatSignedKrw(monthIncome - monthExpense),
                            color: (monthIncome - monthExpense) >= 0
                                ? incomeColor
                                : expenseColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        '지출 $spendDays일 · 무지출 $noSpendDays일',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '일평균 ${formatKrw(avgDailyExpense)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // 7-column calendar grid card
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
              child: Column(
                children: [
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(minHeight: 2.5),
                    ),
                  // Weekday headers
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        for (var w = 0; w < 7; w++)
                          Expanded(
                            child: Center(
                              child: Text(
                                const ['일', '월', '화', '수', '목', '금', '토'][w],
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: w == 0
                                      ? sunColor
                                      : w == 6
                                          ? satColor
                                          : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Week rows
                  for (var week = 0; week < weekCount; week++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          for (var col = 0; col < 7; col++)
                            Expanded(
                              child: _buildDayCell(
                                context: context,
                                cellIndex: week * 7 + col,
                                firstWeekdaySun0: firstWeekdaySun0,
                                daysInMonth: daysInMonth,
                                col: col,
                                todayDay: todayDay,
                                selectedDay: safeSelectedDay,
                                byDay: byDay,
                                maxDailyExpense: maxDailyExpense,
                                expenseColor: expenseColor,
                                incomeColor: incomeColor,
                                sunColor: sunColor,
                                satColor: satColor,
                                accentGreen: accentGreen,
                                isDark: isDark,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Selected day detail header
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$month월 $safeSelectedDay일 (${koreanWeekdayLabel(selectedDateObj.weekday)})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${selectedItems.length}건',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => onAddForDate(selectedDateStr),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('내역 추가'),
              ),
            ],
          ),

          if ((selectedAgg?.expense ?? 0) > 0 ||
              (selectedAgg?.income ?? 0) > 0) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if ((selectedAgg?.expense ?? 0) > 0)
                  _DayTotalPill(
                    label: '지출 -${formatKrw(selectedAgg!.expense)}',
                    color: expenseColor,
                  ),
                if ((selectedAgg?.income ?? 0) > 0)
                  _DayTotalPill(
                    label: '수입 +${formatKrw(selectedAgg!.income)}',
                    color: incomeColor,
                  ),
              ],
            ),
          ],

          const SizedBox(height: 8),

          if (selectedItems.isEmpty)
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 22,
                ),
                child: Column(
                  children: [
                    Text(
                      '이 날의 거래 내역이 없습니다.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () => onAddForDate(selectedDateStr),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('이 날짜에 내역 추가'),
                    ),
                  ],
                ),
              ),
            )
          else
            for (var i = 0; i < selectedItems.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _CalendarTxCard(
                tx: selectedItems[i],
                onTap: () => onTapTransaction(selectedItems[i]),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildDayCell({
    required BuildContext context,
    required int cellIndex,
    required int firstWeekdaySun0,
    required int daysInMonth,
    required int col,
    required int todayDay,
    required int selectedDay,
    required Map<int, _DayAggregate> byDay,
    required int maxDailyExpense,
    required Color expenseColor,
    required Color incomeColor,
    required Color sunColor,
    required Color satColor,
    required Color accentGreen,
    required bool isDark,
  }) {
    final day = cellIndex - firstWeekdaySun0 + 1;
    if (day < 1 || day > daysInMonth) {
      return const SizedBox(height: 58);
    }

    final cs = Theme.of(context).colorScheme;
    final agg = byDay[day];
    final expense = agg?.expense ?? 0;
    final income = agg?.income ?? 0;
    final isSelected = day == selectedDay;
    final isToday = day == todayDay;

    Color? bgColor;
    if (isSelected) {
      bgColor = accentGreen.withValues(alpha: isDark ? 0.22 : 0.14);
    } else if (expense > 0 && maxDailyExpense > 0) {
      final intensity = (expense / maxDailyExpense).clamp(0.15, 1.0);
      final alpha = isDark
          ? (0.06 + intensity * 0.14)
          : (0.04 + intensity * 0.11);
      bgColor = expenseColor.withValues(alpha: alpha);
    }

    final dayTextColor = isSelected
        ? accentGreen
        : col == 0
            ? sunColor
            : col == 6
                ? satColor
                : cs.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Material(
        color: bgColor ?? Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey<String>('fin_cal_day_$day'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelectDay(day),
          child: Container(
            height: 58,
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: isSelected
                  ? Border.all(color: accentGreen, width: 1.5)
                  : isToday
                      ? Border.all(
                          color: cs.primary.withValues(alpha: 0.55),
                          width: 1,
                        )
                      : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: isToday && !isSelected
                      ? BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(999),
                        )
                      : null,
                  child: Text(
                    '$day',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight:
                          isSelected || isToday ? FontWeight.w800 : FontWeight.w600,
                      color: isToday && !isSelected ? cs.primary : dayTextColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const Spacer(),
                if (expense > 0)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '-${formatCalendarKrw(expense)}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: expenseColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                if (income > 0)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '+${formatCalendarKrw(income)}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: incomeColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthMetricCell extends StatelessWidget {
  const _MonthMetricCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayTotalPill extends StatelessWidget {
  const _DayTotalPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _CalendarTxCard extends StatelessWidget {
  const _CalendarTxCard({
    required this.tx,
    required this.onTap,
  });

  final FinTransactionItem tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final catColor = finCategoryColor(tx.category);
    final isExpense = tx.amount < 0;
    final timeShort = tx.txTime.length >= 5 ? tx.txTime.substring(0, 5) : '';

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 36,
                decoration: BoxDecoration(
                  color: tx.isExcluded ? cs.outlineVariant : catColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            tx.merchant,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: tx.isExcluded
                                  ? TextDecoration.lineThrough
                                  : null,
                              color:
                                  tx.isExcluded ? cs.onSurfaceVariant : null,
                            ),
                          ),
                        ),
                        if (tx.isFixed)
                          _CalTag(label: '고정', color: cs.primary),
                        if (tx.installmentMonths > 1)
                          _CalTag(
                            label:
                                '${tx.installmentCurrent}/${tx.installmentMonths}할부',
                            color: const Color(0xFFD97706),
                          ),
                        if (tx.isExcluded)
                          _CalTag(label: '제외', color: cs.onSurfaceVariant),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        tx.category,
                        if (tx.paymentMethodName.isNotEmpty)
                          tx.paymentMethodName,
                        if (timeShort.isNotEmpty) timeShort,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (tx.memo.isNotEmpty)
                      Text(
                        tx.memo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12.5,
                          color: cs.primary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isExpense
                    ? '-${formatKrw(tx.amount.abs())}'
                    : '+${formatKrw(tx.amount.abs())}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  decoration:
                      tx.isExcluded ? TextDecoration.lineThrough : null,
                  color: tx.isExcluded
                      ? cs.onSurfaceVariant
                      : isExpense
                          ? cs.onSurface
                          : const Color(0xFF16A34A),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalTag extends StatelessWidget {
  const _CalTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 5),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
