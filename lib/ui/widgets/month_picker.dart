/// Month-end accounting control. Expenses are never deleted when a month rolls
/// over, so this is purely a filter over history: the settlement panel always
/// reflects whatever is selected here.
library;

import 'package:flutter/material.dart';

import '../../core/dates.dart';
import 'primitives.dart';

class MonthPicker extends StatelessWidget {
  const MonthPicker({super.key, required this.value, required this.months, required this.onChanged});

  final String value;

  /// Every month that has expenses, newest first.
  final List<String> months;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final thisMonth = currentMonthKey();
    final isAllTime = value == allTime;
    // Nothing has been spent in the future, so there is nowhere to go forward to.
    final atLatest = isAllTime || value.compareTo(thisMonth) >= 0;

    // The dropdown must be able to show the selected month even when it holds
    // no expenses — stepping back with the arrows lands on exactly that case.
    final options = months.contains(value) || isAllTime
        ? months
        : ([value, ...months]..sort((a, b) => b.compareTo(a)));

    return Row(
      children: [
        AppIconButton(
          icon: Icons.chevron_left,
          tooltip: 'Previous month',
          outlined: true,
          size: 46,
          onPressed: isAllTime ? null : () => onChanged(shiftMonth(value, -1)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SelectBox<String>(
            value: value,
            prefixIcon: Icons.calendar_month_outlined,
            items: [
              for (final month in options)
                DropdownMenuItem(value: month, child: Text(formatMonthKey(month))),
              DropdownMenuItem(value: allTime, child: Text(formatMonthKey(allTime))),
            ],
            onChanged: (next) {
              if (next != null) onChanged(next);
            },
          ),
        ),
        const SizedBox(width: 8),
        AppIconButton(
          icon: Icons.chevron_right,
          tooltip: 'Next month',
          outlined: true,
          size: 46,
          onPressed: atLatest ? null : () => onChanged(shiftMonth(value, 1)),
        ),
      ],
    );
  }
}
