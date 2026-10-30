import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/core/settlements.dart';

SettlementMember member(String uid, [String? name]) =>
    SettlementMember(uid: uid, name: name ?? uid);
SettlementExpense paid(String uid, num rupees) =>
    SettlementExpense(paidBy: uid, amountPaise: (rupees * 100).round());

/// Every settlement must conserve money, whatever the inputs.
void expectInvariants(Settlement result) {
  final sumShares = result.balances.fold<int>(0, (s, b) => s + b.sharePaise);
  final sumNets = result.balances.fold<int>(0, (s, b) => s + b.netPaise);
  final sumPaid = result.balances.fold<int>(0, (s, b) => s + b.paidPaise);
  expect(sumShares, result.totalPaise);
  expect(sumPaid, result.totalPaise);
  expect(sumNets, 0);

  final out = <String, int>{};
  final inc = <String, int>{};
  for (final t in result.transfers) {
    expect(t.amountPaise, greaterThan(0));
    expect(t.fromUid, isNot(t.toUid));
    out[t.fromUid] = (out[t.fromUid] ?? 0) + t.amountPaise;
    inc[t.toUid] = (inc[t.toUid] ?? 0) + t.amountPaise;
  }
  expect(out.values.fold<int>(0, (s, n) => s + n), inc.values.fold<int>(0, (s, n) => s + n));

  for (final b in result.balances) {
    expect((inc[b.uid] ?? 0) - (out[b.uid] ?? 0), b.netPaise);
  }
  if (result.memberCount > 0) {
    expect(result.transfers.length, lessThanOrEqualTo(result.memberCount - 1));
  }
}

List<List<Object>> flat(List<Transfer> ts) =>
    [for (final t in ts) [t.fromUid, t.toUid, t.amountPaise]];

void main() {
  group('calculateSettlement - two members', () {
    test('settles the README example: Chandan 50, Shyam 20', () {
      final r = calculateSettlement(
        [member('chandan', 'Chandan'), member('shyam', 'Shyam')],
        [paid('chandan', 50), paid('shyam', 20)],
      );
      expect(r.totalPaise, 7000);
      expect(r.evenSharePaise, 3500);
      expect(r.residualPaise, 0);
      expect(r.transfers, hasLength(1));
      expect(r.transfers.first.fromName, 'Shyam');
      expect(r.transfers.first.toName, 'Chandan');
      expect(flat(r.transfers), [
        ['shyam', 'chandan', 1500]
      ]);
      expectInvariants(r);
    });

    test('handles the detergent case where only one person has spent', () {
      final r = calculateSettlement(
        [member('chandan', 'Chandan'), member('shyam', 'Shyam')],
        [paid('chandan', 10)],
      );
      expect(r.totalPaise, 1000);
      expect(flat(r.transfers), [
        ['shyam', 'chandan', 500]
      ]);
      expectInvariants(r);
    });

    test('reports everyone settled when spending is already equal', () {
      final r = calculateSettlement([member('a'), member('b')], [paid('a', 25), paid('b', 25)]);
      expect(r.transfers, isEmpty);
      expect(r.balances.every((b) => b.status == BalanceStatus.settled), isTrue);
      expectInvariants(r);
    });
  });

  group('calculateSettlement - three or more members', () {
    test("splits one member's 90 across three members", () {
      final r = calculateSettlement(
          [member('a', 'A'), member('b', 'B'), member('c', 'C')], [paid('a', 90)]);
      expect(r.evenSharePaise, 3000);
      expect(flat(r.transfers), [
        ['b', 'a', 3000],
        ['c', 'a', 3000],
      ]);
      expectInvariants(r);
    });

    test('gives a zero-spend member a full debt and no credit', () {
      final r = calculateSettlement(
        [member('a'), member('b'), member('c'), member('d')],
        [paid('a', 100), paid('b', 100), paid('c', 100)],
      );
      final d = r.balances.firstWhere((b) => b.uid == 'd');
      expect(d.paidPaise, 0);
      expect(d.sharePaise, 7500);
      expect(d.netPaise, -7500);
      expect(d.status, BalanceStatus.owes);
      expect(r.transfers.every((t) => t.fromUid == 'd'), isTrue);
      expectInvariants(r);
    });

    test('settles a five-member household with mixed spending', () {
      final r = calculateSettlement(
        [member('a'), member('b'), member('c'), member('d'), member('e')],
        [paid('a', 1200.5), paid('b', 310.25), paid('c', 0.75), paid('e', 980)],
      );
      expect(r.totalPaise, 249150);
      expectInvariants(r);
    });

    test('produces no transfers for a household that has spent nothing', () {
      final r = calculateSettlement([member('a'), member('b'), member('c')], []);
      expect(r.totalPaise, 0);
      expect(r.transfers, isEmpty);
      expect(r.balances.map((b) => b.netPaise).toList(), [0, 0, 0]);
      expectInvariants(r);
    });
  });

  group('calculateSettlement - rounding residuals', () {
    test('absorbs an indivisible total into the shares, one paise at a time', () {
      final r = calculateSettlement([member('a'), member('b'), member('c')], [paid('a', 70)]);
      expect(r.evenSharePaise, 2333);
      expect(r.residualPaise, 1);
      expect(r.balances.map((b) => b.sharePaise).toList(), [2334, 2333, 2333]);
      expectInvariants(r);
    });

    test('keeps shares exact for every member count from 2 to 11', () {
      for (var n = 2; n <= 11; n++) {
        final members = [for (var i = 0; i < n; i++) member('m$i')];
        final r = calculateSettlement(members, [paid('m0', 100), paid('m1', 0.01)]);
        expect(r.balances.fold<int>(0, (s, b) => s + b.sharePaise), r.totalPaise);
        final shares = r.balances.map((b) => b.sharePaise).toList()..sort();
        expect(shares.last - shares.first, lessThanOrEqualTo(1));
        expectInvariants(r);
      }
    });

    test('never emits a sub-paise transfer', () {
      final r = calculateSettlement(
          [member('a'), member('b'), member('c')], [paid('a', 0.02), paid('b', 0.01)]);
      expect(r.transfers.every((t) => t.amountPaise >= 1), isTrue);
      expectInvariants(r);
    });

    test('stays exact on amounts that lose precision as floats', () {
      final r = calculateSettlement([member('a'), member('b')], const [
        SettlementExpense(paidBy: 'a', amountPaise: 10),
        SettlementExpense(paidBy: 'a', amountPaise: 20),
      ]);
      expect(r.totalPaise, 30);
      expect(r.balances.map((b) => b.sharePaise).toList(), [15, 15]);
      expectInvariants(r);
    });
  });

  group('calculateSettlement - defensive behaviour', () {
    test('returns an empty settlement when the household has no members', () {
      final r = calculateSettlement([], [paid('ghost', 50)]);
      expect(r.totalPaise, 0);
      expect(r.memberCount, 0);
      expect(r.balances, isEmpty);
      expect(r.transfers, isEmpty);
    });

    test('ignores expenses paid by someone who has left, and reports them', () {
      final r = calculateSettlement(
          [member('a'), member('b')], [paid('a', 40), paid('ex-roommate', 60)]);
      expect(r.totalPaise, 4000);
      expect(r.ignored.count, 1);
      expect(r.ignored.totalPaise, 6000);
      expectInvariants(r);
    });

    test('discards negative, zero and non-finite amounts', () {
      final r = calculateSettlement([member('a'), member('b')], [
        paid('a', 20),
        const SettlementExpense(paidBy: 'a', amountPaise: -500),
        const SettlementExpense(paidBy: 'b', amountPaise: 0),
        const SettlementExpense(paidBy: 'b', amountPaise: double.nan),
      ]);
      expect(r.totalPaise, 2000);
      expectInvariants(r);
    });

    test('is independent of the order members and expenses arrive in', () {
      final members = [member('c'), member('a'), member('b')];
      final expenses = [paid('b', 15), paid('a', 60), paid('c', 3.33)];
      final forward = calculateSettlement(members, expenses);
      final reversed =
          calculateSettlement(members.reversed.toList(), expenses.reversed.toList());
      expect(reversed.balances.map((b) => [b.uid, b.paidPaise, b.sharePaise, b.netPaise]).toList(),
          forward.balances.map((b) => [b.uid, b.paidPaise, b.sharePaise, b.netPaise]).toList());
      expect(flat(reversed.transfers), flat(forward.transfers));
    });

    test('handles a single-member household by charging them their own total', () {
      final r = calculateSettlement([member('solo')], [paid('solo', 99.99)]);
      expect(r.balances.first.paidPaise, 9999);
      expect(r.balances.first.sharePaise, 9999);
      expect(r.balances.first.netPaise, 0);
      expect(r.transfers, isEmpty);
      expectInvariants(r);
    });
  });

  group('transfersForUser', () {
    test('separates what the user must send from what they will receive', () {
      final r = calculateSettlement(
          [member('a'), member('b'), member('c')], [paid('a', 60), paid('b', 30)]);
      final forC = transfersForUser(r.transfers, 'c');
      expect(forC.toReceive, isEmpty);
      expect(forC.toSend.fold<int>(0, (s, t) => s + t.amountPaise), 3000);
      final forA = transfersForUser(r.transfers, 'a');
      expect(forA.toSend, isEmpty);
      expect(forA.toReceive, isNotEmpty);
    });
  });
}
