/// The expenses tab's "who spent what" control. The amounts live in the option
/// labels themselves, so one tap answers the question without the list having
/// to be filtered first — and picking someone narrows the list below.
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/reports.dart';
import '../theme.dart';
import 'primitives.dart';

class SpendFilter extends StatelessWidget {
  const SpendFilter({
    super.key,
    required this.value,
    required this.onChanged,
    required this.breakdown,
    required this.totalPaise,
    required this.entryCount,
    required this.onExport,
    required this.periodLabel,
  });

  final String value;
  final ValueChanged<String> onChanged;

  /// Per-person totals for the period on screen, biggest spender first.
  final List<PayerSpend> breakdown;
  final int totalPaise;
  final int entryCount;
  final VoidCallback onExport;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    PayerSpend? selected;
    if (value != allPayers) {
      for (final p in breakdown) {
        if (p.uid == value) selected = p;
      }
    }

    const muted = TextStyle(fontSize: 12, color: AppColors.slate500);
    const strong = TextStyle(
        fontSize: 12, color: AppColors.slate700, fontWeight: FontWeight.w600, fontFeatures: tnum);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SelectBox<String>(
                value: value,
                prefixIcon: Icons.person_outline,
                items: [
                  DropdownMenuItem(
                    value: allPayers,
                    child: Text('All roommates · ${formatPaise(totalPaise)}',
                        overflow: TextOverflow.ellipsis),
                  ),
                  for (final person in breakdown)
                    DropdownMenuItem(
                      value: person.uid,
                      child: Text(
                        '${person.name}${person.active ? '' : ' (left)'} · ${formatPaise(person.paidPaise)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (next) {
                  if (next != null) onChanged(next);
                },
              ),
            ),
            const SizedBox(width: 8),
            AppButton(
              label: 'Export',
              icon: Icons.download_outlined,
              variant: ButtonVariant.secondary,
              onPressed: onExport,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (selected != null)
          Text.rich(TextSpan(style: muted, children: [
            TextSpan(text: selected.name, style: strong),
            const TextSpan(text: ' paid '),
            TextSpan(text: formatPaise(selected.paidPaise), style: strong),
            TextSpan(
                text:
                    ' across ${selected.count} ${selected.count == 1 ? 'entry' : 'entries'} · ${selected.percent.toStringAsFixed(0)}% of $periodLabel'),
          ]))
        else
          Text.rich(TextSpan(style: muted, children: [
            TextSpan(text: '$entryCount ${entryCount == 1 ? 'entry' : 'entries'} · '),
            TextSpan(text: formatPaise(totalPaise), style: strong),
            TextSpan(
                text:
                    ' across ${breakdown.length} ${breakdown.length == 1 ? 'person' : 'people'}'),
          ])),

        // A compact bar per person: the same numbers, readable without opening the menu.
        if (value == allPayers && breakdown.length > 1 && totalPaise > 0) ...[
          const SizedBox(height: 8),
          for (final person in breakdown.where((p) => p.paidPaise > 0))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(person.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.slate600)),
                  ),
                  SizedBox(
                    width: 90,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (person.percent / 100).clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: AppColors.slate100,
                        color: AppColors.indigo500,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(formatPaise(person.paidPaise),
                        textAlign: TextAlign.right,
                        style: strong),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
