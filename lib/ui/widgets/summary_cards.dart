import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/settlements.dart';
import '../theme.dart';
import 'primitives.dart';

enum _Tone { indigo, slate, emerald, amber }

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
    this.tone = _Tone.indigo,
    this.emphasis,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? caption;
  final _Tone tone;

  /// true = positive (emerald), false = negative (amber), null = neutral.
  final bool? emphasis;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      _Tone.indigo => (AppColors.indigo50, AppColors.indigo600),
      _Tone.slate => (AppColors.slate100, AppColors.slate600),
      _Tone.emerald => (AppColors.emerald50, AppColors.emerald600),
      _Tone.amber => (AppColors.amber50, AppColors.amber600),
    };
    final valueColor = emphasis == null
        ? AppColors.slate900
        : emphasis!
            ? AppColors.emerald700
            : AppColors.amber700;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(height: 12),
          Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.slate500)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: valueColor,
              fontFeatures: tnum,
            ),
          ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(caption!, style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
            ),
        ],
      ),
    );
  }
}

class SummaryCards extends StatelessWidget {
  const SummaryCards({
    super.key,
    required this.totalPaise,
    required this.memberCount,
    required this.month,
    required this.mine,
  });

  final int totalPaise;
  final int memberCount;
  final String month;

  /// The signed-in user's row, absent only if they are not an active member.
  final Balance? mine;

  @override
  Widget build(BuildContext context) {
    final net = mine?.netPaise ?? 0;
    final settled = net == 0;

    final cards = [
      _Metric(
        icon: Icons.pie_chart_outline,
        label: 'Flat total',
        value: formatPaise(totalPaise),
        caption: formatMonthKey(month),
      ),
      _Metric(
        icon: Icons.account_balance_wallet_outlined,
        label: 'You paid',
        value: formatPaise(mine?.paidPaise ?? 0),
        tone: _Tone.slate,
      ),
      _Metric(
        icon: Icons.group_outlined,
        label: 'Your fair share',
        value: formatPaise(mine?.sharePaise ?? 0),
        caption: memberCount > 0 ? 'Split $memberCount ways' : null,
        tone: _Tone.slate,
      ),
      _Metric(
        icon: settled
            ? Icons.check_circle_outline
            : net > 0
                ? Icons.south_west
                : Icons.north_east,
        label: settled
            ? 'You are settled'
            : net > 0
                ? 'You will receive'
                : 'You need to send',
        value: formatPaise(net.abs()),
        tone: settled
            ? _Tone.slate
            : net > 0
                ? _Tone.emerald
                : _Tone.amber,
        emphasis: settled ? null : net > 0,
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900 ? 4 : 2;
      final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final c in cards) SizedBox(width: width, child: c)],
      );
    });
  }
}
