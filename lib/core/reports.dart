/// Expense reporting. Pure, so the "who spent what" breakdown the dashboard
/// shows and the rows an export writes are built by exactly the same code — a
/// downloaded sheet can never disagree with what was on screen.
library;

import 'dates.dart';
import 'types.dart';

/// The dropdown's "everyone" option. Not a uid, so it can never collide.
const String allPayers = 'all';

class PayerSpend {
  const PayerSpend({
    required this.uid,
    required this.name,
    required this.active,
    required this.paidPaise,
    required this.count,
    required this.percent,
  });

  final String uid;
  final String name;

  /// False for someone who has left the flat but still owns history.
  final bool active;
  final int paidPaise;
  final int count;

  /// Share of the period's total, 0–100.
  final double percent;
}

/// Inclusive on both ends, which is how a person reads "1 Oct to 31 Oct".
bool inDateRange(String dateISO, String startISO, String endISO) =>
    dateISO.compareTo(startISO) >= 0 && dateISO.compareTo(endISO) <= 0;

bool matchesPayer(Expense expense, String payer) =>
    payer == allPayers || expense.paidBy == payer;

int totalPaise(Iterable<Expense> expenses) =>
    expenses.fold(0, (sum, e) => sum + e.amountPaise);

class _Tally {
  _Tally(this.name, this.active);
  final String name;
  final bool active;
  int paidPaise = 0;
  int count = 0;
}

/// Every current member plus anyone who paid for something and has since
/// left, ordered by spend so the dropdown opens with the biggest spender on
/// top. Members with nothing logged are kept, because "₹0" is the answer to
/// "how much did Rahul spend this month".
List<PayerSpend> spendByPayer(List<Expense> expenses, List<Member> members) {
  final tally = <String, _Tally>{};

  for (final member in members) {
    tally[member.uid] = _Tally(member.displayName, true);
  }

  for (final expense in expenses) {
    final row = tally.putIfAbsent(
      expense.paidBy,
      // The name is read off the expense itself, so history still reads
      // correctly once the member row is gone.
      () => _Tally(
          expense.payerName.isNotEmpty ? expense.payerName : 'Former roommate', false),
    );
    row.paidPaise += expense.amountPaise;
    row.count += 1;
  }

  final total = totalPaise(expenses);

  final rows = tally.entries
      .map((entry) => PayerSpend(
            uid: entry.key,
            name: entry.value.name,
            active: entry.value.active,
            paidPaise: entry.value.paidPaise,
            count: entry.value.count,
            percent: total > 0 ? (entry.value.paidPaise / total) * 100 : 0,
          ))
      .toList()
    ..sort((a, b) {
      final diff = b.paidPaise - a.paidPaise;
      return diff != 0 ? diff : a.name.compareTo(b.name);
    });
  return rows;
}

class ReportRow {
  const ReportRow({
    required this.dateISO,
    required this.description,
    required this.payerName,
    required this.notes,
    required this.amountPaise,
  });

  final String dateISO;
  final String description;
  final String payerName;
  final String notes;
  final int amountPaise;
}

class Report {
  const Report({
    required this.range,
    required this.scope,
    required this.rows,
    required this.breakdown,
    required this.totalPaise,
    required this.count,
  });

  final DateRange range;

  /// The label for the scope that was exported, e.g. "All roommates".
  final String scope;
  final List<ReportRow> rows;

  /// Per-payer totals for the whole period.
  final List<PayerSpend> breakdown;
  final int totalPaise;
  final int count;
}

String describeRange(DateRange range) =>
    '${formatDateISO(range.startISO)} – ${formatDateISO(range.endISO)}';

bool isValidRange(DateRange range) =>
    isValidDateISO(range.startISO) &&
    isValidDateISO(range.endISO) &&
    range.startISO.compareTo(range.endISO) <= 0;

/// Builds a report straight from the household's expense list. Oldest first,
/// because a downloaded statement reads top-to-bottom as the month happened.
Report buildReport(
  List<Expense> expenses,
  List<Member> members, {
  required String startISO,
  required String endISO,
  required String payer,
}) {
  final inPeriod =
      expenses.where((e) => inDateRange(e.date, startISO, endISO)).toList();
  final selected = inPeriod.where((e) => matchesPayer(e, payer)).toList()
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.createdAt - b.createdAt;
    });

  final byUid = {for (final m in members) m.uid: m};
  final rows = selected
      .map((e) => ReportRow(
            dateISO: e.date,
            description: e.description,
            payerName: byUid[e.paidBy]?.displayName ?? e.payerName,
            notes: e.notes,
            amountPaise: e.amountPaise,
          ))
      .toList();

  return Report(
    range: DateRange(startISO, endISO),
    scope: payerLabel(payer, members, expenses),
    rows: rows,
    // The breakdown always covers the whole period so an export of one
    // person's spending still shows what it was a share of.
    breakdown: spendByPayer(inPeriod, members),
    totalPaise: totalPaise(selected),
    count: rows.length,
  );
}

/// "All roommates", or the chosen payer's display name.
String payerLabel(String payer, List<Member> members,
    [List<Expense> expenses = const []]) {
  if (payer == allPayers) return 'All roommates';
  for (final m in members) {
    if (m.uid == payer) return m.displayName;
  }
  for (final e in expenses) {
    if (e.paidBy == payer && e.payerName.isNotEmpty) return e.payerName;
  }
  return 'Former roommate';
}

/// A filesystem-safe name: "roomie-hisab-expenses-2026-10-01-to-2026-10-31.pdf"
String reportFilename(Report report, String extension) {
  var scope = report.scope
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  if (scope.isEmpty) scope = 'expenses';
  return 'roomie-hisab-$scope-${report.range.startISO}-to-${report.range.endISO}.$extension';
}
