import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/types.dart';
import '../theme.dart';
import 'primitives.dart';

class SettlementHistoryPanel extends StatelessWidget {
  const SettlementHistoryPanel({
    super.key,
    required this.records,
    required this.loading,
    required this.error,
    this.onStartCycle,
  });

  final List<SettlementRecord> records;
  final bool loading;
  final String error;
  final VoidCallback? onStartCycle;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CardHeader(
              title: 'Settlement history',
              subtitle: 'Previous cycles and their expense snapshots',
              icon: Icons.history,
              action: onStartCycle == null
                  ? null
                  : IconButton(
                      tooltip: 'Settle and start a new cycle',
                      onPressed: onStartCycle,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
            ),
            if (onStartCycle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: AppButton(
                  label: 'Settle & start new cycle',
                  icon: Icons.restart_alt,
                  variant: ButtonVariant.secondary,
                  expand: true,
                  onPressed: onStartCycle,
                ),
              ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: AlertBox(tone: AlertTone.error, message: error),
              )
            else if (loading)
              const SkeletonRows(rows: 2)
            else if (records.isEmpty)
              const EmptyState(
                icon: Icons.history,
                title: 'No completed cycles',
                description:
                    'Completed settlement cycles and their snapshots will appear here.',
              )
            else
              for (var i = 0; i < records.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.slate100),
                _SettlementRecordTile(record: records[i]),
              ],
          ],
        ),
      );
}

class _SettlementRecordTile extends StatelessWidget {
  const _SettlementRecordTile({required this.record});
  final SettlementRecord record;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Text(
          '${formatDateInput(record.startDate)} – ${formatDateInput(record.endDate)}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${record.expenseCount} ${record.expenseCount == 1 ? 'expense' : 'expenses'} · ${formatPaise(record.totalPaise)}',
          style: const TextStyle(color: AppColors.slate500),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Started by ${record.actorName} · ${formatDateISO(todayISO(DateTime.fromMillisecondsSinceEpoch(record.settledAt)))}',
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ),
          if (record.ignoredExpenseCount > 0) ...[
            const SizedBox(height: 10),
            AlertBox(
              tone: AlertTone.info,
              message:
                  '${record.ignoredExpenseCount} former-member expense${record.ignoredExpenseCount == 1 ? '' : 's'} (${formatPaise(record.ignoredExpensePaise)}) were excluded from suggested transfers.',
            ),
          ],
          const SizedBox(height: 12),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Suggested payments',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 6),
          if (record.transfers.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Everyone was settled for this cycle.',
                  style: TextStyle(color: AppColors.slate500)),
            )
          else
            for (final transfer in record.transfers)
              _TransferSnapshot(transfer: transfer),
          const SizedBox(height: 12),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Expenses in this snapshot',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 4),
          for (final expense in record.expenses)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(expense['description'] as String? ?? 'Expense',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          '${formatDateInput(expense['date'] as String? ?? '')} · ${expense['payerName'] as String? ?? 'Roommate'}',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.slate500),
                        ),
                        if ((expense['notes'] as String? ?? '').isNotEmpty)
                          Text(
                            expense['notes'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.slate500),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatPaise((expense['amountPaise'] as num?)?.round() ?? 0),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      );
}

class _TransferSnapshot extends StatelessWidget {
  const _TransferSnapshot({required this.transfer});
  final Map<String, dynamic> transfer;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${transfer['fromName'] ?? 'Roommate'} sends to ${transfer['toName'] ?? 'roommate'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatPaise((transfer['amountPaise'] as num?)?.round() ?? 0),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}
