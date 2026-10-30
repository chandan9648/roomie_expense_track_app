import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/settlements.dart';
import '../../core/types.dart';
import '../theme.dart';
import 'primitives.dart';

class MemberBalances extends StatelessWidget {
  const MemberBalances({
    super.key,
    required this.balances,
    required this.members,
    required this.totalPaise,
    required this.currentUid,
  });

  final List<Balance> balances;
  final List<Member> members;
  final int totalPaise;
  final String currentUid;

  @override
  Widget build(BuildContext context) {
    final byUid = {for (final m in members) m.uid: m};

    return AppCard(
      child: Column(
        children: [
          const CardHeader(
            title: 'Roommates',
            subtitle: 'Paid, fair share and balance',
            icon: Icons.group_outlined,
          ),
          if (balances.isEmpty)
            const EmptyState(
              icon: Icons.group_outlined,
              title: 'No members yet',
              description: 'Share your invite code so roommates can join this flat.',
            )
          else
            for (var i = 0; i < balances.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.slate100),
              _row(balances[i], byUid[balances[i].uid]),
            ],
        ],
      ),
    );
  }

  Widget _row(Balance balance, Member? member) {
    final (text, color) = switch (balance.status) {
      BalanceStatus.owed => ('gets back', AppColors.emerald700),
      BalanceStatus.owes => ('owes', AppColors.amber700),
      BalanceStatus.settled => ('settled', AppColors.slate500),
    };
    final isMe = balance.uid == currentUid;
    // Progress is a share of what the flat spent, so it stays meaningful
    // whether two or ten people live here.
    final percent = totalPaise > 0
        ? (balance.paidPaise / totalPaise * 100).clamp(0, 100).toDouble()
        : 0.0;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Avatar(name: balance.name, photoURL: member?.photoURL),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(balance.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (isMe) const Pill('You', tone: BadgeTone.accent),
                        if (member?.role == MemberRole.admin) const Pill('Admin'),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Paid ${formatPaise(balance.paidPaise)} · Share ${formatPaise(balance.sharePaise)}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.slate500, fontFeatures: tnum),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatPaise(balance.netPaise.abs()),
                      style: TextStyle(
                          fontWeight: FontWeight.w700, color: color, fontFeatures: tnum)),
                  Text(text, style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: '${balance.name} paid ${percent.toStringAsFixed(0)}% of the total',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: percent / 100,
                minHeight: 6,
                backgroundColor: AppColors.slate100,
                color: AppColors.indigo500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
