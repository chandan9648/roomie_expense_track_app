import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../theme.dart';
import 'primitives.dart';

Future<DateRange?> showSettlementCycleSheet(
  BuildContext context, {
  required DateRange initialRange,
}) =>
    showModalBottomSheet<DateRange>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettlementCycleSheet(initialRange: initialRange),
    );

class _SettlementCycleSheet extends StatefulWidget {
  const _SettlementCycleSheet({required this.initialRange});
  final DateRange initialRange;

  @override
  State<_SettlementCycleSheet> createState() => _SettlementCycleSheetState();
}

class _SettlementCycleSheetState extends State<_SettlementCycleSheet> {
  late final TextEditingController _from;
  late final TextEditingController _to;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _from = TextEditingController(
        text: formatDateInput(widget.initialRange.startISO));
    _to = TextEditingController(
        text: formatDateInput(widget.initialRange.endISO));
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final iso = parseDateInput(controller.text);
    final initial = iso == null ? DateTime.now() : parseISO(iso);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      controller.text = formatDateInput(todayISO(picked));
      setState(() => _error = '');
    }
  }

  void _submit() {
    final from = parseDateInput(_from.text);
    final to = parseDateInput(_to.text);
    if (from == null || to == null) {
      setState(() => _error = 'Enter both dates as DD/MM/YYYY.');
      return;
    }
    if (from.compareTo(to) > 0) {
      setState(
          () => _error = 'The From date must be on or before the To date.');
      return;
    }
    Navigator.of(context).pop(DateRange(from, to));
  }

  Widget _dateField(String label, TextEditingController controller) => FieldBox(
        label: label,
        hint: 'DD/MM/YYYY',
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.datetime,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9/]'))
          ],
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            hintText: 'DD/MM/YYYY',
            suffixIcon: IconButton(
              tooltip: 'Choose $label date',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () => _pickDate(controller),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Settle and start a new cycle',
                    style:
                        TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text(
                  'Expenses in this inclusive date range will be saved in settlement history and removed from the active list.',
                  style: TextStyle(color: AppColors.slate600, height: 1.4),
                ),
                const SizedBox(height: 18),
                _dateField('From', _from),
                const SizedBox(height: 14),
                _dateField('To', _to),
                if (_error.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AlertBox(tone: AlertTone.error, message: _error),
                ],
                const SizedBox(height: 18),
                AppButton(
                  label: 'Review expenses',
                  icon: Icons.arrow_forward,
                  expand: true,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ),
      );
}
