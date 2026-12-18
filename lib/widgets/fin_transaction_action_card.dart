import 'package:material_ui/material_ui.dart';

import '../models/fin_models.dart';
import '../utils/fin_formatters.dart';

/// Shared Galaxy S24 transaction card used by both FinTransactionsTab (목록)
/// and FinCalendarView (소비 달력). Displays an inline category dropdown pill
/// plus direct 제외(복원) · 수정 · 삭제 action buttons.
class FinTransactionActionCard extends StatelessWidget {
  const FinTransactionActionCard({
    super.key,
    required this.tx,
    required this.onChangeCategory,
    required this.onToggleExclude,
    required this.onEdit,
    required this.onDelete,
    this.showDate = true,
    this.showTime = false,
    this.isBusy = false,
  });

  final FinTransactionItem tx;
  final VoidCallback onChangeCategory;
  final VoidCallback onToggleExclude;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool showDate;
  final bool showTime;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final catColor = finCategoryColor(tx.category);
    final isExpense = tx.amount < 0;
    final timeShort = tx.txTime.length >= 5 ? tx.txTime.substring(0, 5) : '';

    final metaParts = <String>[
      if (showDate && tx.txDate.isNotEmpty) tx.txDate,
      if (tx.paymentMethodName.isNotEmpty) tx.paymentMethodName,
      if (showTime && timeShort.isNotEmpty) timeShort,
    ];

    final displayMemo = formatFinDisplayMemo(tx.memo);

    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top section: color bar, merchant + meta, signed amount
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: isBusy ? null : onEdit,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 6,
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
                                  color: tx.isExcluded
                                      ? cs.onSurfaceVariant
                                      : null,
                                ),
                              ),
                            ),
                            if (tx.isFixed)
                              _TxSmallTag(label: '고정', color: cs.primary),
                            if (tx.installmentMonths > 1)
                              _TxSmallTag(
                                label:
                                    '${tx.installmentCurrent}/${tx.installmentMonths}할부',
                                color: const Color(0xFFD97706),
                              ),
                            if (tx.isExcluded)
                              _TxSmallTag(
                                label: '제외됨',
                                color: cs.onSurfaceVariant,
                              ),
                          ],
                        ),
                        if (metaParts.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            metaParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (displayMemo.isNotEmpty)
                          Text(
                            displayMemo,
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

            const SizedBox(height: 8),
            Divider(
              height: 1,
              thickness: 0.7,
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 7),

            // Bottom action bar: [Category ▾] on left, [제외][수정][삭제] on right
            Row(
              children: [
                Flexible(
                  child: Material(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      key: ValueKey<String>('fin_tx_cat_${tx.id}'),
                      borderRadius: BorderRadius.circular(9),
                      onTap: isBusy ? null : onChangeCategory,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: tx.isExcluded
                                    ? cs.outlineVariant
                                    : catColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                tx.category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            if (isBusy)
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: cs.primary,
                                ),
                              )
                            else
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: cs.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _InlineActionPill(
                  key: ValueKey<String>('fin_tx_exclude_${tx.id}'),
                  label: tx.isExcluded ? '복원' : '제외',
                  color: tx.isExcluded ? cs.primary : cs.onSurfaceVariant,
                  highlighted: tx.isExcluded,
                  onTap: isBusy ? null : onToggleExclude,
                ),
                const SizedBox(width: 5),
                _InlineActionPill(
                  key: ValueKey<String>('fin_tx_edit_${tx.id}'),
                  label: '수정',
                  color: cs.onSurface,
                  onTap: isBusy ? null : onEdit,
                ),
                const SizedBox(width: 5),
                _InlineActionPill(
                  key: ValueKey<String>('fin_tx_delete_${tx.id}'),
                  label: '삭제',
                  color: dangerColor,
                  onTap: isBusy ? null : onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineActionPill extends StatelessWidget {
  const _InlineActionPill({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: highlighted
          ? color.withValues(alpha: 0.14)
          : cs.surfaceContainerHighest.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: highlighted
                  ? color.withValues(alpha: 0.45)
                  : cs.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _TxSmallTag extends StatelessWidget {
  const _TxSmallTag({required this.label, required this.color});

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
