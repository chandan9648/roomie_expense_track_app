import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/types.dart';
import '../theme.dart';
import 'primitives.dart';

class ActivityPanel extends StatelessWidget {
  const ActivityPanel({
    super.key,
    required this.logs,
    required this.loading,
    required this.error,
  });

  final List<AuditLog> logs;
  final bool loading;
  final String error;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHeader(
              title: 'Household activity',
              subtitle: 'Recent changes recorded for everyone',
              icon: Icons.history_outlined,
            ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: AlertBox(tone: AlertTone.error, message: error),
              )
            else if (loading)
              const SkeletonRows(rows: 3)
            else if (logs.isEmpty)
              const EmptyState(
                icon: Icons.history_outlined,
                title: 'No activity yet',
                description:
                    'Expense additions, edits and deletions will appear here.',
              )
            else
              for (var i = 0; i < logs.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.slate100),
                _ActivityRow(log: logs[i]),
              ],
          ],
        ),
      );
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.log});
  final AuditLog log;

  @override
  Widget build(BuildContext context) {
    final time = DateTime.fromMillisecondsSinceEpoch(log.timestamp).toLocal();
    final date =
        '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')}/${time.year} · ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final amount = log.details['amountPaise'];
    // Older audit entries stored the raw paise count in their summary. Format
    // those existing entries as rupees while new entries are saved formatted.
    final summary = log.summary.replaceAllMapped(
      RegExp(r', (\d+) paise(?=\))'),
      (match) => ', ${formatPaise(int.parse(match[1]!))}',
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.receipt_long_outlined,
              size: 20, color: AppColors.indigo600),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(summary,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                  '${log.actorName}${log.actorEmail.isEmpty ? '' : ' · ${log.actorEmail}'}',
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.slate600)),
              Text(date,
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.slate500)),
              if (amount is num)
                Text(formatPaise(amount.round()),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.slate500)),
            ]),
          ),
        ],
      ),
    );
  }
}
