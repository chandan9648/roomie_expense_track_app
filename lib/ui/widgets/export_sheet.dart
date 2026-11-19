/// Export dialog. Everything that decides what lands in the file is on screen
/// at once — the period, whose spending, and the format — with a live count of
/// what matches, so nobody downloads an empty statement to find out it was
/// empty.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/reports.dart';
import '../../core/types.dart';
import '../../export/export_report.dart';
import '../theme.dart';
import 'primitives.dart';

Future<void> showExportSheet(
  BuildContext context, {
  required List<Expense> expenses,
  required List<Member> members,
  required String householdName,
  required DateRange defaultRange,
  required String defaultPayer,
  required ValueChanged<String> onDownloaded,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ExportSheet(
      expenses: expenses,
      members: members,
      householdName: householdName,
      defaultRange: defaultRange,
      defaultPayer: defaultPayer,
      onDownloaded: onDownloaded,
    ),
  );
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({
    required this.expenses,
    required this.members,
    required this.householdName,
    required this.defaultRange,
    required this.defaultPayer,
    required this.onDownloaded,
  });

  /// Every expense in the household — the sheet does its own date filtering.
  final List<Expense> expenses;
  final List<Member> members;
  final String householdName;
  final DateRange defaultRange;
  final String defaultPayer;
  final ValueChanged<String> onDownloaded;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportFormat _format = ExportFormat.pdf;
  late String _startISO = widget.defaultRange.startISO;
  late String _endISO = widget.defaultRange.endISO;
  late String _payer = widget.defaultPayer;
  String _error = '';
  bool _busy = false;

  bool get _rangeValid => isValidRange(DateRange(_startISO, _endISO));

  Report? get _preview => _rangeValid
      ? buildReport(widget.expenses, widget.members,
          startISO: _startISO, endISO: _endISO, payer: _payer)
      : null;

  Future<void> _pick(bool start) async {
    final current = start ? _startISO : _endISO;
    final initial =
        isValidDateISO(current) ? parseISO(current) : DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startISO = todayISO(picked);
      } else {
        _endISO = todayISO(picked);
      }
      _error = '';
    });
  }

  Future<void> _download() async {
    if (_busy) return;
    if (!_rangeValid) {
      setState(() => _error = 'Pick a start date on or before the end date.');
      return;
    }
    final preview = _preview;
    if (preview == null || preview.count == 0) {
      setState(() => _error =
          'Nothing was logged in that period, so there is nothing to export.');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final messenger = ScaffoldMessenger.of(context);
    BuiltFile file;
    try {
      file = await buildReportFile(
        _format,
        preview,
        ReportMeta(
            householdName: widget.householdName, generatedAt: DateTime.now()),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'The file could not be built. Try a shorter period.';
          _busy = false;
        });
      }
      return;
    }
    try {
      final filename =
          reportFilename(preview, _format == ExportFormat.pdf ? 'pdf' : 'xlsx');
      final uri = await saveFile(file.bytes, filename, file.mime);
      widget.onDownloaded('Downloaded $filename to your Downloads folder.');
      messenger.showSnackBar(SnackBar(
        content: Text('Saved to Downloads · $filename',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () async {
            if (!await openSavedFile(uri, file.mime)) {
              messenger.showSnackBar(const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text(
                      'No app on this phone can open it. Find it in Files › Downloads.')));
            }
          },
        ),
      ));
      if (mounted) Navigator.of(context).pop();
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'permission'
            ? 'Allow storage access so the file can be saved to Downloads.'
            : 'The file could not be saved to Downloads. Check free space and try again.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'The file could not be saved to Downloads. Check free space and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _formatTile(
      ExportFormat id, String label, String hint, IconData icon) {
    final active = _format == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _format = id),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: active ? AppColors.indigo50 : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? AppColors.indigo500 : AppColors.slate300,
              width: active ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: active ? AppColors.indigo600 : AppColors.slate100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon,
                    size: 17,
                    color: active ? Colors.white : AppColors.slate500),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(hint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.slate500)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateField(String label, String value, bool start) => Expanded(
        child: FieldBox(
          label: label,
          child: InkWell(
            onTap: () => _pick(start),
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: const InputDecoration(
                suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: Text(formatDateISO(value),
                  style: const TextStyle(fontSize: 14.5)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final people = spendByPayer(widget.expenses, widget.members);
    final preview = _preview;
    // The selected payer must be one of the options.
    final payerValue = _payer == allPayers || people.any((p) => p.uid == _payer)
        ? _payer
        : allPayers;

    // useSafeArea only guards the top; this keeps the buttons clear of the
    // phone's gesture/navigation bar at the bottom.
    return SafeArea(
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
            const Text('Export expenses',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Choose a period and a format, then download.',
                style: TextStyle(fontSize: 13.5, color: AppColors.slate500)),
            const SizedBox(height: 18),
            const Text('Format',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slate700)),
            const SizedBox(height: 6),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _formatTile(ExportFormat.pdf, 'PDF', 'Printable statement',
                      Icons.description_outlined),
                  const SizedBox(width: 8),
                  _formatTile(ExportFormat.xlsx, 'Excel', 'Rows you can total',
                      Icons.table_chart_outlined),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dateField('From', _startISO, true),
                const SizedBox(width: 12),
                _dateField('To', _endISO, false),
              ],
            ),
            const SizedBox(height: 16),
            FieldBox(
              label: 'Whose spending',
              child: SelectBox<String>(
                value: payerValue,
                items: [
                  const DropdownMenuItem(
                      value: allPayers, child: Text('All roommates')),
                  for (final person in people)
                    DropdownMenuItem(
                      value: person.uid,
                      child: Text(
                          '${person.name}${person.active ? '' : ' (left the flat)'}',
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _payer = v);
                },
              ),
            ),
            const SizedBox(height: 16),
            if (!_rangeValid)
              const AlertBox(
                  tone: AlertTone.warning,
                  message: 'Pick a start date on or before the end date.')
            else if (preview != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.slate50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.slate200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${preview.count} ${preview.count == 1 ? 'entry' : 'entries'} · ${formatPaise(preview.totalPaise)}',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFeatures: tnum),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${payerLabel(payerValue, widget.members, widget.expenses)} · the file also lists what each roommate paid over this period.',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.slate500),
                    ),
                  ],
                ),
              ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              AlertBox(tone: AlertTone.error, message: _error),
            ],
            const SizedBox(height: 20),
            AppButton(
              label:
                  'Download ${_format == ExportFormat.pdf ? 'PDF' : 'Excel'}',
              icon: Icons.download_outlined,
              loading: _busy,
              expand: true,
              onPressed: _download,
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Cancel',
              variant: ButtonVariant.secondary,
              expand: true,
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
