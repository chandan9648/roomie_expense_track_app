import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/expense_draft.dart';
import '../../core/money.dart';
import '../../core/types.dart';
import '../theme.dart';
import 'primitives.dart';

class ExpenseList extends StatelessWidget {
  const ExpenseList({
    super.key,
    required this.title,
    this.subtitle,
    required this.expenses,
    required this.members,
    required this.currentUid,
    required this.currentRole,
    this.loading = false,
    required this.onEdit,
    required this.onDelete,
    this.action,
    this.emptyDescription,
  });

  final String title;
  final String? subtitle;
  final List<Expense> expenses;
  final List<Member> members;
  final String currentUid;
  final MemberRole? currentRole;
  final bool loading;
  final ValueChanged<Expense> onEdit;
  final ValueChanged<Expense> onDelete;
  final Widget? action;
  final String? emptyDescription;

  @override
  Widget build(BuildContext context) {
    final byUid = {for (final m in members) m.uid: m};

    return AppCard(
      child: Column(
        children: [
          CardHeader(
            title: title,
            subtitle: subtitle,
            icon: Icons.receipt_long_outlined,
            action: action,
          ),
          if (loading)
            const SkeletonRows(rows: 3)
          else if (expenses.isEmpty)
            EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No expenses here',
              description: emptyDescription ??
                  'Nothing was logged for this month. Add a purchase to start the hisaab.',
            )
          else
            for (var i = 0; i < expenses.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.slate100),
              _row(expenses[i], byUid[expenses[i].paidBy]),
            ],
        ],
      ),
    );
  }

  Widget _row(Expense expense, Member? payer) {
    // A name is kept on the expense itself so history still reads correctly
    // after a roommate leaves and their member row is gone.
    final payerName = payer?.displayName ?? expense.payerName;
    final mine = expense.paidBy == currentUid;
    final editable = canModifyExpense(expense, currentUid, currentRole);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: AppColors.indigo50,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.receipt_long_outlined, size: 18, color: AppColors.indigo600),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expense.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(formatDateISO(expense.date),
                        style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
                    const Text('·', style: TextStyle(fontSize: 12, color: AppColors.slate500)),
                    Text(mine ? 'You' : payerName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
                    if (payer == null) const Pill('Former member', tone: BadgeTone.warning),
                  ],
                ),
                if (expense.notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(expense.notes,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(formatPaise(expense.amountPaise),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tnum)),
              ),
              if (editable)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      icon: Icons.edit_outlined,
                      tooltip: 'Edit ${expense.description}',
                      size: 36,
                      onPressed: () => onEdit(expense),
                    ),
                    AppIconButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Delete ${expense.description}',
                      size: 36,
                      color: AppColors.rose600,
                      onPressed: () => onDelete(expense),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
