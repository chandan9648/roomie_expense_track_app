/// Settlement engine. Pure, dependency-free and integer-only so it can be unit
/// tested in isolation — see `test/settlements_test.dart`.
///
/// ## The rules
/// 1. `total` = sum of every *eligible* expense (paid by an active member,
///    inside the selected month).
/// 2. Everyone splits that total equally: `share = total / memberCount`.
/// 3. `net = paid - share`. Positive net means the member is owed money,
///    negative net means the member owes money.
/// 4. Debtors are matched against creditors until every net is zero.
///
/// ## Rounding residuals
/// A total of ₹70.00 across 3 members is 7000 paise / 3 = 2333.33… paise,
/// which no set of real payments can match. The *shares* absorb it:
///
///   base      = floor(total / memberCount)            // 2333 paise each
///   remainder = total - base * memberCount            // 1 paise left over
///
/// The remainder is handed out as one extra paise each to the first
/// `remainder` members in a stable order (ascending uid). Because
/// `sum(shares) == total` exactly, `sum(nets) == 0` exactly, and total outgoing
/// transfers always equal total incoming transfers. No transfer is ever
/// generated for less than one paise, and nobody is ever told to pay
/// themselves.
library;

class SettlementMember {
  const SettlementMember({required this.uid, required this.name});
  final String uid;
  final String name;
}

class SettlementExpense {
  const SettlementExpense({required this.paidBy, required this.amountPaise});
  final String paidBy;
  final num amountPaise;
}

enum BalanceStatus { owed, owes, settled }

class Balance {
  const Balance({
    required this.uid,
    required this.name,
    required this.paidPaise,
    required this.sharePaise,
    required this.netPaise,
    required this.status,
  });

  final String uid;
  final String name;

  /// What this member actually spent, in paise.
  final int paidPaise;

  /// This member's slice of the total, in paise, residual included.
  final int sharePaise;

  /// paidPaise - sharePaise. Positive: owed money. Negative: owes money.
  final int netPaise;
  final BalanceStatus status;
}

class Transfer {
  const Transfer({
    required this.fromUid,
    required this.fromName,
    required this.toUid,
    required this.toName,
    required this.amountPaise,
  });

  final String fromUid;
  final String fromName;
  final String toUid;
  final String toName;
  final int amountPaise;
}

class IgnoredExpenses {
  const IgnoredExpenses({required this.count, required this.totalPaise});
  final int count;
  final int totalPaise;
}

class Settlement {
  const Settlement({
    required this.totalPaise,
    required this.evenSharePaise,
    required this.residualPaise,
    required this.memberCount,
    required this.balances,
    required this.transfers,
    required this.ignored,
  });

  /// Sum of eligible expenses, in paise.
  final int totalPaise;

  /// The even split before residual distribution — the "fair share".
  final int evenSharePaise;

  /// Paise that could not be divided evenly and were spread across members.
  final int residualPaise;
  final int memberCount;
  final List<Balance> balances;
  final List<Transfer> transfers;

  /// Expenses skipped because their payer is no longer an active member.
  final IgnoredExpenses ignored;
}

/// One paise: anything smaller is noise and never becomes a transfer.
const int _epsilonPaise = 1;

int _sanitise(num amountPaise) {
  if (!amountPaise.isFinite) return 0;
  final rounded = amountPaise.round();
  return rounded > 0 ? rounded : 0;
}

Settlement calculateSettlement(
  List<SettlementMember> members,
  List<SettlementExpense> expenses,
) {
  // A stable order keeps both the residual distribution and the transfer list
  // deterministic, which is what makes the output testable.
  final ordered = [...members]..sort((a, b) => a.uid.compareTo(b.uid));
  final memberUids = ordered.map((m) => m.uid).toSet();

  final paidByUid = <String, int>{};
  var totalPaise = 0;
  var ignoredCount = 0;
  var ignoredTotal = 0;

  for (final expense in expenses) {
    final amount = _sanitise(expense.amountPaise);
    if (amount == 0) continue;
    if (!memberUids.contains(expense.paidBy)) {
      // Paid by someone who has since left the household: counting it would
      // make the nets stop summing to zero, so it is reported instead.
      ignoredCount += 1;
      ignoredTotal += amount;
      continue;
    }
    totalPaise += amount;
    paidByUid[expense.paidBy] = (paidByUid[expense.paidBy] ?? 0) + amount;
  }

  final ignored = IgnoredExpenses(count: ignoredCount, totalPaise: ignoredTotal);
  final memberCount = ordered.length;
  if (memberCount == 0) {
    return Settlement(
      totalPaise: 0,
      evenSharePaise: 0,
      residualPaise: 0,
      memberCount: 0,
      balances: const [],
      transfers: const [],
      ignored: ignored,
    );
  }

  final basePaise = totalPaise ~/ memberCount;
  final residualPaise = totalPaise - basePaise * memberCount;

  final balances = <Balance>[];
  for (var index = 0; index < ordered.length; index++) {
    final member = ordered[index];
    final paidPaise = paidByUid[member.uid] ?? 0;
    final sharePaise = basePaise + (index < residualPaise ? 1 : 0);
    final netPaise = paidPaise - sharePaise;
    balances.add(Balance(
      uid: member.uid,
      name: member.name,
      paidPaise: paidPaise,
      sharePaise: sharePaise,
      netPaise: netPaise,
      status: netPaise >= _epsilonPaise
          ? BalanceStatus.owed
          : netPaise <= -_epsilonPaise
              ? BalanceStatus.owes
              : BalanceStatus.settled,
    ));
  }

  return Settlement(
    totalPaise: totalPaise,
    evenSharePaise: basePaise,
    residualPaise: residualPaise,
    memberCount: memberCount,
    balances: balances,
    transfers: _buildTransfers(balances),
    ignored: ignored,
  );
}

class _Party {
  _Party(this.uid, this.name, this.remaining);
  final String uid;
  final String name;
  int remaining;
}

int _byRemaining(_Party a, _Party b) {
  final diff = b.remaining - a.remaining;
  return diff != 0 ? diff : a.uid.compareTo(b.uid);
}

/// Greedy largest-debt-to-largest-credit matching. Each pass fully clears at
/// least one person, so at most `memberCount - 1` transfers are produced.
List<Transfer> _buildTransfers(List<Balance> balances) {
  final creditors = balances
      .where((b) => b.netPaise >= _epsilonPaise)
      .map((b) => _Party(b.uid, b.name, b.netPaise))
      .toList()
    ..sort(_byRemaining);

  final debtors = balances
      .where((b) => b.netPaise <= -_epsilonPaise)
      .map((b) => _Party(b.uid, b.name, -b.netPaise))
      .toList()
    ..sort(_byRemaining);

  final transfers = <Transfer>[];
  var d = 0;
  var c = 0;

  while (d < debtors.length && c < creditors.length) {
    final debtor = debtors[d];
    final creditor = creditors[c];
    final amountPaise =
        debtor.remaining < creditor.remaining ? debtor.remaining : creditor.remaining;

    if (amountPaise >= _epsilonPaise && debtor.uid != creditor.uid) {
      transfers.add(Transfer(
        fromUid: debtor.uid,
        fromName: debtor.name,
        toUid: creditor.uid,
        toName: creditor.name,
        amountPaise: amountPaise,
      ));
    }

    debtor.remaining -= amountPaise;
    creditor.remaining -= amountPaise;
    if (debtor.remaining < _epsilonPaise) d += 1;
    if (creditor.remaining < _epsilonPaise) c += 1;
  }

  return transfers;
}

class UserTransfers {
  const UserTransfers({required this.toSend, required this.toReceive});
  final List<Transfer> toSend;
  final List<Transfer> toReceive;
}

/// Only the transfers the given user has to act on.
UserTransfers transfersForUser(List<Transfer> transfers, String uid) =>
    UserTransfers(
      toSend: transfers.where((t) => t.fromUid == uid).toList(),
      toReceive: transfers.where((t) => t.toUid == uid).toList(),
    );
