/// Styled confirmation for destructive actions. The dialog owns the whole
/// lifecycle of the action it is confirming — running it, showing that it is
/// running, closing on success and staying open (with the message) on failure.
library;

import 'dart:async';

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
///
/// [onSignOut] is awaited when it returns a Future (as
/// `AuthController.signOutUser` does), so a failed sign-out keeps the dialog
/// open with the reason instead of closing as if it had worked.
Future<void> confirmSignOut(
    BuildContext context, FutureOr<void> Function() onSignOut) {
  return showConfirmation(
    context,
    Confirmation(
      title: 'Sign out?',
      body: "You'll need to sign in with Google again to see your household. "
          'Your expenses stay saved.',
      confirmLabel: 'Sign out',
      onConfirm: () async => await onSignOut(),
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
                style: const TextStyle(
                    fontSize: 14, color: AppColors.slate600, height: 1.4)),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              AlertBox(tone: AlertTone.error, message: _error),
            ],
          ],
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        // Stacked full-width buttons: labels like "Leave household" fit on
        // every screen width and font size, and the thumb reaches both.
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                label: widget.request.confirmLabel,
                variant: ButtonVariant.danger,
                loading: _busy,
                expand: true,
                onPressed: _confirm,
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
        ],
      ),
    );
  }
}
