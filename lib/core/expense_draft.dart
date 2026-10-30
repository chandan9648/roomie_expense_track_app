/// The one place a form draft is turned into a Firestore document. Validation
/// here is mirrored by `firestore.rules`, so a write that bypasses the UI is
/// rejected by the server too.
library;

import 'dates.dart';
import 'money.dart';
import 'types.dart';
import 'validation.dart';

/// The raw strings an expense form holds.
class ExpenseDraft {
  const ExpenseDraft({
    required this.description,
    required this.amount,
    required this.date,
    required this.paidBy,
    required this.notes,
  });

  final String description;

  /// Rupees as typed, e.g. "149.50".
  final String amount;
  final String date;
  final String paidBy;
  final String notes;

  ExpenseDraft copyWith({
    String? description,
    String? amount,
    String? date,
    String? paidBy,
    String? notes,
  }) =>
      ExpenseDraft(
        description: description ?? this.description,
        amount: amount ?? this.amount,
        date: date ?? this.date,
        paidBy: paidBy ?? this.paidBy,
        notes: notes ?? this.notes,
      );
}

ExpenseDraft emptyDraft(String paidBy) => ExpenseDraft(
    description: '', amount: '', date: todayISO(), paidBy: paidBy, notes: '');

ExpenseDraft draftFromExpense(ExpenseData expense) => ExpenseDraft(
      description: expense.description,
      amount: paiseToInput(expense.amountPaise),
      date: expense.date,
      paidBy: expense.paidBy,
      notes: expense.notes,
    );

/// Field name -> message. Keys: description, amount, date, paidBy, notes.
typedef DraftErrors = Map<String, String>;

class BuiltExpense {
  const BuiltExpense.ok(ExpenseData this.value) : errors = const {};
  const BuiltExpense.invalid(this.errors) : value = null;

  final ExpenseData? value;
  final DraftErrors errors;
  bool get ok => value != null;
}

/// Validates a draft field by field so the form can show every problem at
/// once instead of only the first one.
BuiltExpense buildExpense(
  ExpenseDraft draft,
  List<Member> members, {
  int? createdAt,
  DateTime? now,
}) {
  final errors = <String, String>{};

  final description = validateDescription(draft.description);
  if (!description.ok) errors['description'] = description.error!;

  final amount = parseAmountToPaise(draft.amount);
  if (!amount.ok) errors['amount'] = amount.error!;

  final date = validateExpenseDate(draft.date, now);
  if (!date.ok) errors['date'] = date.error!;

  final notes = validateNotes(draft.notes);
  if (!notes.ok) errors['notes'] = notes.error!;

  Member? payer;
  for (final m in members) {
    if (m.uid == draft.paidBy) payer = m;
  }
  if (payer == null) errors['paidBy'] = 'Choose who paid for this.';

  if (errors.isNotEmpty || payer == null) return BuiltExpense.invalid(errors);

  return BuiltExpense.ok(ExpenseData(
    description: description.value!,
    amountPaise: amount.paise,
    date: date.value!,
    paidBy: payer.uid,
    payerName: payer.displayName,
    notes: notes.value!,
    createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
  ));
}

/// The payer or a household admin may edit and delete; nobody else.
bool canModifyExpense(ExpenseData expense, String uid, MemberRole? role) =>
    expense.paidBy == uid || role == MemberRole.admin;
