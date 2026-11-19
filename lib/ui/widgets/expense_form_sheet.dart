import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/dates.dart';
import '../../core/errors.dart';
import '../../core/expense_draft.dart';
import '../../core/types.dart';
import '../../core/validation.dart';
import '../../data/households.dart';
import '../theme.dart';
import 'primitives.dart';

/// Opens the add/edit form as a bottom sheet. Resolves after it closes.
Future<void> showExpenseForm(
  BuildContext context, {
  required String householdId,
  required User actor,
  required Expense? expense,
  required List<Member> members,
  required String currentUid,
  required MemberRole? currentRole,
  required ValueChanged<String> onSaved,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => ExpenseFormSheet(
      householdId: householdId,
      actor: actor,
      expense: expense,
      members: members,
      currentUid: currentUid,
      currentRole: currentRole,
      onSaved: onSaved,
    ),
  );
}

class ExpenseFormSheet extends StatefulWidget {
  const ExpenseFormSheet({
    super.key,
    required this.householdId,
    required this.actor,
    required this.expense,
    required this.members,
    required this.currentUid,
    required this.currentRole,
    required this.onSaved,
  });

  final String householdId;
  final User actor;

  /// The expense being edited, or null when adding a new one.
  final Expense? expense;
  final List<Member> members;
  final String currentUid;
  final MemberRole? currentRole;
  final ValueChanged<String> onSaved;

  @override
  State<ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends State<ExpenseFormSheet> {
  late ExpenseDraft _draft;
  late final TextEditingController _description;
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  DraftErrors _errors = {};
  String _formError = '';
  bool _saving = false;
  late final String _newExpenseId = expensesRef(widget.householdId).doc().id;
  late final int _newCreatedAt = DateTime.now().millisecondsSinceEpoch;

  bool get _isEdit => widget.expense != null;

  // Rules forbid reassigning an existing expense to another payer, and only
  // an admin may log one on someone else's behalf.
  bool get _canChoosePayer =>
      !_isEdit &&
      widget.currentRole == MemberRole.admin &&
      widget.members.length > 1;

  @override
  void initState() {
    super.initState();
    // Reloaded every time the sheet opens so a cancelled edit never leaks
    // into the next one.
    _draft = widget.expense != null
        ? draftFromExpense(widget.expense!)
        : emptyDraft(widget.currentUid);
    _description = TextEditingController(text: _draft.description);
    _amount = TextEditingController(text: _draft.amount);
    _notes = TextEditingController(text: _draft.notes);
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _set(String key, ExpenseDraft next) {
    setState(() {
      _draft = next;
      _errors = Map.of(_errors)..remove(key);
      _formError = '';
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = isValidDateISO(_draft.date) ? parseISO(_draft.date) : now;
    final last = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isAfter(last) ? last : current,
      firstDate: DateTime(2020, 1, 1),
      lastDate: last,
    );
    if (picked != null && mounted) {
      _set('date', _draft.copyWith(date: todayISO(picked)));
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final built = buildExpense(
      _draft,
      widget.members,
      createdAt: widget.expense?.createdAt ?? _newCreatedAt,
    );
    if (!built.ok) {
      setState(() => _errors = built.errors);
      return;
    }

    setState(() {
      _saving = true;
      _formError = '';
    });
    try {
      final expense = widget.expense;
      if (expense != null) {
        await saveExpense(
            widget.householdId, expense.id, built.value!, widget.actor);
        widget.onSaved('Expense updated.');
      } else {
        await createExpense(widget.householdId, built.value!, widget.actor,
            expenseId: _newExpenseId);
        widget.onSaved("Expense added. Everyone's totals just updated.");
      }
      if (mounted) Navigator.of(context).pop();
    } catch (caught) {
      if (mounted) setState(() => _formError = describeError(caught));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String payerName = widget.expense?.payerName ?? 'You';
    for (final m in widget.members) {
      if (m.uid == _draft.paidBy) payerName = m.displayName;
    }

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        // Keeps the buttons above the gesture/navigation bar; Flutter zeroes
        // this padding while the keyboard is open, so nothing doubles up.
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.slate300,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(_isEdit ? 'Edit expense' : 'Add an expense',
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  _isEdit
                      ? "Changes update everyone's balances live."
                      : 'For example: detergent, ₹10.',
                  style: const TextStyle(
                      fontSize: 13.5, color: AppColors.slate500),
                ),
                const SizedBox(height: 18),
                if (_formError.isNotEmpty) ...[
                  AlertBox(tone: AlertTone.error, message: _formError),
                  const SizedBox(height: 16),
                ],
                FieldBox(
                  label: 'Item',
                  error: _errors['description'],
                  child: TextField(
                    controller: _description,
                    maxLength: Limits.description,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'Detergent',
                      counterText: '',
                      errorText: _errors['description'] == null ? null : '',
                      errorStyle: const TextStyle(height: 0, fontSize: 0),
                    ),
                    onChanged: (v) =>
                        _set('description', _draft.copyWith(description: v)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FieldBox(
                        label: 'Amount (₹)',
                        error: _errors['amount'],
                        hint: 'Up to 2 decimals',
                        // Deliberately a text field: parseAmountToPaise does the
                        // parsing so "10.5" and "₹10.50" behave identically.
                        child: TextField(
                          controller: _amount,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(fontFeatures: tnum),
                          decoration: InputDecoration(
                            hintText: '10.00',
                            errorText: _errors['amount'] == null ? null : '',
                            errorStyle: const TextStyle(height: 0, fontSize: 0),
                          ),
                          onChanged: (v) =>
                              _set('amount', _draft.copyWith(amount: v)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FieldBox(
                        label: 'Date',
                        error: _errors['date'],
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              suffixIcon: const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 18),
                              errorText: _errors['date'] == null ? null : '',
                              errorStyle:
                                  const TextStyle(height: 0, fontSize: 0),
                            ),
                            child: Text(formatDateISO(_draft.date),
                                style: const TextStyle(fontSize: 15)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FieldBox(
                  label: 'Paid by',
                  error: _errors['paidBy'],
                  hint: _canChoosePayer
                      ? 'As an admin you can log a purchase for a roommate.'
                      : _isEdit
                          ? 'The payer of an existing expense cannot be changed.'
                          : null,
                  child: _canChoosePayer
                      ? SelectBox<String>(
                          value:
                              widget.members.any((m) => m.uid == _draft.paidBy)
                                  ? _draft.paidBy
                                  : widget.members.first.uid,
                          items: [
                            for (final m in widget.members)
                              DropdownMenuItem(
                                value: m.uid,
                                child: Text(
                                    '${m.displayName}${m.uid == widget.currentUid ? ' (you)' : ''}',
                                    overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              _set('paidBy', _draft.copyWith(paidBy: v));
                            }
                          },
                        )
                      : InputDecorator(
                          decoration: const InputDecoration(
                              fillColor: AppColors.slate50),
                          child: Text(payerName,
                              style: const TextStyle(
                                  fontSize: 15, color: AppColors.slate500)),
                        ),
                ),
                const SizedBox(height: 16),
                FieldBox(
                  label: 'Notes (optional)',
                  error: _errors['notes'],
                  child: TextField(
                    controller: _notes,
                    maxLength: Limits.notes,
                    minLines: 3,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Brand, shop, or anything worth remembering',
                      counterText: '',
                    ),
                    onChanged: (v) => _set('notes', _draft.copyWith(notes: v)),
                  ),
                ),
                const SizedBox(height: 22),
                AppButton(
                  label: _isEdit ? 'Save changes' : 'Add expense',
                  icon: _isEdit ? Icons.save_outlined : Icons.add,
                  expand: true,
                  loading: _saving,
                  onPressed: _submit,
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: 'Cancel',
                  variant: ButtonVariant.secondary,
                  expand: true,
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
