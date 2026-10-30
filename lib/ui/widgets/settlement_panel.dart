import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/settlements.dart';
import '../theme.dart';
import 'primitives.dart';

class _TransferRow extends StatelessWidget {
  const _TransferRow({required this.transfer, required this.currentUid});

  final Transfer transfer;
  final String currentUid;

  @override
  Widget build(BuildContext context) {
    final isSender = transfer.fromUid == currentUid;
    final isReceiver = transfer.toUid == currentUid;

    final (border, bg, iconBg, iconFg) = isSender
        ? (AppColors.amber200, const Color(0x99FFFBEB), AppColors.amber100, AppColors.amber700)
        : isReceiver
            ? (AppColors.emerald200, const Color(0x99ECFDF5), AppColors.emerald100, AppColors.emerald700)
            : (AppColors.slate200, AppColors.slate50, Colors.white, AppColors.slate500);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
            child: Icon(isReceiver ? Icons.south_west : Icons.north_east, size: 17, color: iconFg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Spelled out as a sentence so there is no ambiguity about direction.
                Row(
                  children: [
                    Flexible(
                      child: Text(isSender ? 'You' : transfer.fromName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(Icons.arrow_forward, size: 14, color: AppColors.slate400,
                          semanticLabel: 'sends to'),
                    ),
                    Flexible(
                      child: Text(isReceiver ? 'you' : transfer.toName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  isSender
                      ? 'You need to send this'
                      : isReceiver
                          ? '${transfer.fromName} will send you this'
                          : 'Between roommates',
                  style: const TextStyle(fontSize: 12, color: AppColors.slate500),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(formatPaise(transfer.amountPaise),
              style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tnum)),
        ],
      ),
    );
  }
}

class SettlementPanel extends StatelessWidget {
  const SettlementPanel({
    super.key,
    required this.settlement,
    required this.month,
    required this.currentUid,
  });

  final Settlement settlement;
  final String month;
  final String currentUid;

  Widget _nothing(String text) => Container(
        margin: const EdgeInsets.only(top: 8),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.slate50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.slate200),
        ),
        child: Text(text, style: const TextStyle(fontSize: 12, color: AppColors.slate500)),
      );

  Widget _sectionTitle(IconData icon, String label, String amount, Color color) => Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
          ),
          Text(amount,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: color, fontFeatures: tnum)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final mine = transfersForUser(settlement.transfers, currentUid);
    final sendTotal = mine.toSend.fold<int>(0, (s, t) => s + t.amountPaise);
    final receiveTotal = mine.toReceive.fold<int>(0, (s, t) => s + t.amountPaise);
    final ignored = settlement.ignored;

    return Column(
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardHeader(
                title: 'Settlement for ${formatMonthKey(month)}',
                subtitle: settlement.memberCount > 0
                    ? '${formatPaise(settlement.totalPaise)} split ${settlement.memberCount} ways = ${formatPaise(settlement.evenSharePaise)} each'
                    : 'Waiting for members',
                icon: Icons.handshake_outlined,
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (ignored.count > 0) ...[
                      AlertBox(
                        tone: AlertTone.info,
                        message:
                            '${ignored.count} expense${ignored.count == 1 ? '' : 's'} worth ${formatPaise(ignored.totalPaise)} ${ignored.count == 1 ? 'was' : 'were'} paid by someone who has left this household, so ${ignored.count == 1 ? 'it is' : 'they are'} left out of the split.',
                      ),
                      const SizedBox(height: 16),
                    ],

                    // The two blocks the logged-in user actually has to act on.
                    if (mine.toSend.isNotEmpty || mine.toReceive.isNotEmpty) ...[
                      _sectionTitle(Icons.north_east, 'You need to send', formatPaise(sendTotal),
                          AppColors.amber800),
                      if (mine.toSend.isEmpty)
                        _nothing('Nothing to send.')
                      else
                        for (final t in mine.toSend)
                          _TransferRow(transfer: t, currentUid: currentUid),
                      const SizedBox(height: 16),
                      _sectionTitle(Icons.south_west, 'You will receive',
                          formatPaise(receiveTotal), AppColors.emerald800),
                      if (mine.toReceive.isEmpty)
                        _nothing('Nothing to receive.')
                      else
                        for (final t in mine.toReceive)
                          _TransferRow(transfer: t, currentUid: currentUid),
                      const SizedBox(height: 16),
                    ],

                    Text('All transfers (${settlement.transfers.length})',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    if (settlement.transfers.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.emerald50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.emerald200),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.check_circle_outline,
                                size: 18, color: AppColors.emerald600),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Everyone is square',
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.emerald900)),
                                  const SizedBox(height: 2),
                                  Text(
                                    settlement.totalPaise == 0
                                        ? 'No expenses were logged for this period.'
                                        : 'Every roommate has paid their fair share.',
                                    style: const TextStyle(
                                        fontSize: 14, color: AppColors.emerald800),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final t in settlement.transfers)
                        _TransferRow(transfer: t, currentUid: currentUid),

                    if (settlement.residualPaise > 0) ...[
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(Icons.info_outline, size: 14, color: AppColors.slate500),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${formatPaise(settlement.totalPaise)} does not divide evenly by ${settlement.memberCount}. The leftover ${settlement.residualPaise == 1 ? '1 paisa is' : '${settlement.residualPaise} paise are'} added to the earliest ${settlement.residualPaise == 1 ? "member's" : "members'"} share, so the transfers above balance to the exact rupee.',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.slate500, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(
                  title: 'Per-roommate breakdown', subtitle: 'Paid, fair share and net position'),
              if (settlement.balances.isEmpty)
                const EmptyState(
                  icon: Icons.handshake_outlined,
                  title: 'Nothing to settle',
                  description: 'Once roommates join and expenses are added, the split appears here.',
                )
              else
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 560 ? 2 : 1;
                    final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final b in settlement.balances)
                          SizedBox(width: width, child: _balanceTile(b)),
                      ],
                    );
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _balanceTile(Balance balance) {
    final color = switch (balance.status) {
      BalanceStatus.owed => AppColors.emerald700,
      BalanceStatus.owes => AppColors.amber700,
      BalanceStatus.settled => AppColors.slate500,
    };
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Expanded(
                  child: Text(label,
                      style: const TextStyle(fontSize: 14, color: AppColors.slate500))),
              Text(value,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w500, fontFeatures: tnum)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${balance.name}${balance.uid == currentUid ? ' (you)' : ''}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          line('Paid', formatPaise(balance.paidPaise)),
          line('Fair share', formatPaise(balance.sharePaise)),
          const SizedBox(height: 10),
          Text(formatPaise(balance.netPaise.abs()),
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: color, fontFeatures: tnum)),
          Text(
            balance.status == BalanceStatus.owed
                ? 'gets back'
                : balance.status == BalanceStatus.owes
                    ? 'owes'
                    : 'no payment needed',
            style: const TextStyle(fontSize: 12, color: AppColors.slate500),
          ),
        ],
      ),
    );
  }
}
