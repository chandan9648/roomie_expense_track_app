/// Styled confirmation for destructive actions. The dialog owns the whole
/// lifecycle of the action it is confirming — running it, showing that it is
/// running, closing on success and staying open (with the message) on failure.
library;

import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../theme.dart';
import 'primitives.dart';

class Confirmation {
  const Confirmation({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.onConfirm,
  });

  final String title;

  /// Name the thing being deleted here.
  final String body;
  final String confirmLabel;

  /// Let it throw to report a problem: the dialog stays open and shows it.
  final Future<void> Function() onConfirm;
}

Future<void> showConfirmation(BuildContext context, Confirmation request) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConfirmDialog(request: request),
  );
}

/// Asks before signing out, so a stray tap on the header button doesn't.
Future<void> confirmSignOut(BuildContext context, VoidCallback onSignOut) {
  return showConfirmation(
    context,
    Confirmation(
      title: 'Sign out?',
      body: "You'll need to sign in with Google again to see your household. "
          'Your expenses stay saved.',
      confirmLabel: 'Sign out',
      onConfirm: () async => onSignOut(),
    ),
  );
}

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({required this.request});
  final Confirmation request;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  bool _busy = false;
  String _error = '';

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.request.onConfirm();
      if (mounted) Navigator.of(context).pop();
    } catch (caught) {
      if (!mounted) return;
      setState(() {
        _error = describeError(caught);
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(widget.request.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.request.body,
                style: const TextStyle(fontSize: 14, color: AppColors.slate600, height: 1.4)),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              AlertBox(tone: AlertTone.error, message: _error),
            ],
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Cancel',
                  variant: ButtonVariant.secondary,
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label: widget.request.confirmLabel,
                  variant: ButtonVariant.danger,
                  loading: _busy,
                  onPressed: _confirm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
