import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:roomie_hisab/core/dates.dart';
import 'package:roomie_hisab/core/expense_draft.dart';
import 'package:roomie_hisab/core/invite.dart';
import 'package:roomie_hisab/core/money.dart';
import 'package:roomie_hisab/core/reports.dart';
import 'package:roomie_hisab/core/types.dart';
import 'package:roomie_hisab/core/validation.dart';
import 'package:roomie_hisab/export/xlsx.dart' as x;
import 'package:roomie_hisab/export/zip.dart';

/// The ₹ formatter may emit non-breaking spaces; compare on the digits.
String digits(String formatted) => formatted.replaceAll(RegExp(r'[^\d.,]'), '');

Member m(String uid, String name, [MemberRole role = MemberRole.member]) =>
    Member(
        uid: uid,
        displayName: name,
        email: '',
        photoURL: null,
        joinedAt: 0,
        role: role,
        joinedVia: '');

Expense e(String id, String paidBy, int paise, String date,
        {String payerName = '', int createdAt = 0}) =>
    Expense(
      id: id,
      description: 'item $id',
      amountPaise: paise,
      date: date,
      paidBy: paidBy,
      payerName: payerName,
      notes: '',
      createdAt: createdAt,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('parseAmountToPaise', () {
    test('reads whole rupees',
        () => expect(parseAmountToPaise('10').paise, 1000));
    test('pads a single decimal place',
        () => expect(parseAmountToPaise('10.5').paise, 1050));
    test('keeps small fractions exact where a float would not', () {
      expect(parseAmountToPaise('0.07').paise, 7);
      expect(parseAmountToPaise('1.15').paise, 115);
      expect(parseAmountToPaise('8.29').paise, 829);
    });
    test('tolerates a rupee sign, commas and padding', () {
      expect(parseAmountToPaise('  ₹1,234.50 ').paise, 123450);
    });
    test('accepts the maximum amount and rejects anything above it', () {
      expect(
          parseAmountToPaise('${maxAmountPaise ~/ 100}').paise, maxAmountPaise);
      expect(parseAmountToPaise('${maxAmountPaise ~/ 100 + 1}').ok, isFalse);
    });
    for (final input in [
      '',
      '   ',
      'abc',
      '10.123',
      '1.2.3',
      '-5',
      '0',
      '0.00',
      '1e5'
    ]) {
      test('rejects "$input"', () {
        final r = parseAmountToPaise(input);
        expect(r.ok, isFalse);
        expect(r.error, isNotEmpty);
      });
    }
  });

  group('formatPaise', () {
    test('always shows exactly two decimals', () {
      expect(digits(formatPaise(1050)), '10.50');
      expect(digits(formatPaise(1000)), '10.00');
      expect(digits(formatPaise(7)), '0.07');
    });
    test('groups in the Indian lakh/crore style', () {
      expect(digits(formatPaise(10000000)), '1,00,000.00');
    });
    test('falls back to zero for a non-finite amount', () {
      expect(digits(formatPaise(double.nan)), '0.00');
    });
    test('paiseToInput round-trips through the form field', () {
      for (final paise in [7, 100, 1050, 123450]) {
        expect(parseAmountToPaise(paiseToInput(paise)).paise, paise);
      }
    });
  });

  group('dates', () {
    test('todayISO and currentMonthKey use local parts', () {
      final d = DateTime(2026, 3, 5, 23, 30);
      expect(todayISO(d), '2026-03-05');
      expect(currentMonthKey(d), '2026-03');
    });
    test('isValidDateISO rejects impossible days', () {
      expect(isValidDateISO('2024-02-29'), isTrue);
      expect(isValidDateISO('2025-02-29'), isFalse);
      expect(isValidDateISO('2025-13-01'), isFalse);
      expect(isValidDateISO('2025-1-01'), isFalse);
    });
    test('settlement date entry round-trips DD/MM/YYYY without timezone shifts',
        () {
      expect(parseDateInput('03/02/2024'), '2024-02-03');
      expect(formatDateInput('2024-02-03'), '03/02/2024');
      expect(parseDateInput('29/02/2025'), isNull);
      expect(parseDateInput('2025-02-03'), isNull);
    });
    test('monthRange gets February right', () {
      expect(monthRange('2024-02').endISO, '2024-02-29');
      expect(monthRange('2025-02').endISO, '2025-02-28');
      expect(monthRange('2025-12').startISO, '2025-12-01');
    });
    test('shiftMonth crosses year boundaries', () {
      expect(shiftMonth('2026-01', -1), '2025-12');
      expect(shiftMonth('2025-12', 1), '2026-01');
    });
    test('monthsWithData always includes the current month, newest first', () {
      final now = DateTime(2026, 10, 16);
      expect(monthsWithData(['2026-08-01', '2026-09-30', '2026-08-15'], now),
          ['2026-10', '2026-09', '2026-08']);
    });
    test('formatting', () {
      expect(formatMonthKey(allTime), 'All time');
      expect(formatMonthKey('2026-10'), 'October 2026');
      expect(formatDateISO('2026-10-16'), '16 Oct 2026');
    });
  });

  group('validation', () {
    test('expense date may be tomorrow but not later, and not before 2020', () {
      final now = DateTime(2026, 10, 16);
      expect(validateExpenseDate('2026-10-17', now).ok, isTrue);
      expect(validateExpenseDate('2026-10-18', now).ok, isFalse);
      expect(validateExpenseDate('2019-12-31', now).ok, isFalse);
    });
    test('names collapse whitespace and respect limits', () {
      expect(validateHouseholdName('  Gomti   Nagar ').value, 'Gomti Nagar');
      expect(validateHouseholdName('x' * 61).ok, isFalse);
      expect(safeMemberName(null), 'Roommate');
      expect(safeMemberName('y' * 100).length, Limits.memberName);
    });
  });

  group('invite codes', () {
    test('are 10 characters from the unambiguous alphabet', () {
      for (var i = 0; i < 50; i++) {
        final code = generateInviteCode();
        expect(code, hasLength(inviteCodeLength));
        expect(RegExp(r'^[23456789ABCDEFGHJKMNPQRSTWXYZ]+$').hasMatch(code),
            isTrue);
      }
    });
    test('normalise, validate and format', () {
      expect(normaliseInviteCode(' abcd-234 xyz '), 'ABCD234XYZ');
      expect(isPlausibleInviteCode('abcd-23'), isTrue);
      expect(isPlausibleInviteCode('abc'), isFalse);
      expect(isPlausibleInviteCode('ABCDEFGHJKM'), isFalse);
      expect(formatInviteCode('ABCD234XYZ'), 'ABCD-234X-YZ');
      expect(generateInviteCode(Random(1)), generateInviteCode(Random(1)));
    });
  });

  group('expense drafts', () {
    final members = [m('a', 'Asha', MemberRole.admin), m('b', 'Bilal')];
    test('reports every invalid field at once', () {
      final built = buildExpense(
        const ExpenseDraft(
            description: ' ',
            amount: 'x',
            date: 'bad',
            paidBy: 'zz',
            notes: ''),
        members,
      );
      expect(built.ok, isFalse);
      expect(built.errors.keys.toSet(),
          {'description', 'amount', 'date', 'paidBy'});
    });
    test('builds a Firestore-ready expense', () {
      final built = buildExpense(
        ExpenseDraft(
            description: ' Detergent ',
            amount: '10',
            date: todayISO(),
            paidBy: 'b',
            notes: ''),
        members,
        createdAt: 42,
      );
      expect(built.ok, isTrue);
      expect(built.value!.toMap(), {
        'description': 'Detergent',
        'amountPaise': 1000,
        'date': todayISO(),
        'paidBy': 'b',
        'payerName': 'Bilal',
        'notes': '',
        'createdAt': 42,
      });
    });
    test('only the payer or an admin may modify', () {
      final exp = e('1', 'b', 100, '2026-10-01');
      expect(canModifyExpense(exp, 'b', MemberRole.member), isTrue);
      expect(canModifyExpense(exp, 'a', MemberRole.admin), isTrue);
      expect(canModifyExpense(exp, 'c', MemberRole.member), isFalse);
    });
  });

  group('reports', () {
    final members = [m('a', 'Asha'), m('b', 'Bilal')];
    final expenses = [
      e('1', 'a', 5000, '2026-10-02', createdAt: 2),
      e('2', 'b', 2000, '2026-10-01', createdAt: 1),
      e('3', 'gone', 1000, '2026-10-03', payerName: 'Chetan'),
      e('4', 'a', 9999, '2026-09-30'),
    ];
    test('spendByPayer keeps zero spenders and former members, biggest first',
        () {
      final rows = spendByPayer(
          expenses.where((ex) => ex.date.startsWith('2026-10')).toList(),
          members);
      expect(rows.map((r) => r.name).toList(), ['Asha', 'Bilal', 'Chetan']);
      expect(rows.last.active, isFalse);
      expect(rows.first.percent, closeTo(62.5, 0.001));
    });
    test('buildReport filters by range and payer, oldest first', () {
      final report = buildReport(expenses, members,
          startISO: '2026-10-01', endISO: '2026-10-31', payer: allPayers);
      expect(report.rows.map((r) => r.dateISO).toList(),
          ['2026-10-01', '2026-10-02', '2026-10-03']);
      expect(report.totalPaise, 8000);
      expect(report.scope, 'All roommates');
      final one = buildReport(expenses, members,
          startISO: '2026-10-01', endISO: '2026-10-31', payer: 'a');
      expect(one.count, 1);
      expect(one.breakdown, hasLength(3));
      expect(reportFilename(one, 'pdf'),
          'rommie-expense-asha-2026-10-01-to-2026-10-31.pdf');
    });
  });

  group('xlsx + zip', () {
    test('crc32 matches the reference value', () {
      expect(crc32(utf8.encode('The quick brown fox jumps over the lazy dog')),
          0x414fa339);
    });
    test('column names and Excel serials', () {
      expect(x.columnName(0), 'A');
      expect(x.columnName(25), 'Z');
      expect(x.columnName(26), 'AA');
      expect(x.excelSerial('1900-03-01'), 61);
      expect(x.excelSerial('2026-10-16'), 46311);
    });
    test('a workbook is a ZIP with the expected parts', () {
      final bytes = x.buildWorkbook([
        x.Sheet(name: 'Expenses', rows: [
          [x.text('Date'), x.text('Amount')],
          [x.day('2026-10-16'), x.money(10.5)],
        ]),
      ]);
      expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
      final asText = latin1.decode(bytes, allowInvalid: true);
      expect(asText, contains('xl/worksheets/sheet1.xml'));
      expect(asText, contains('[Content_Types].xml'));
    });
  });
}
