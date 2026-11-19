import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Mounted inside the root route: pushed routes and sheets retain their own
/// back behavior. Closing the activity never signs the Firebase user out.
class AppExitGuard extends StatefulWidget {
  const AppExitGuard({super.key, required this.child, this.onInternalBack});

  final Widget child;
  final VoidCallback? onInternalBack;

  @override
  State<AppExitGuard> createState() => _AppExitGuardState();
}

class _AppExitGuardState extends State<AppExitGuard> {
  bool _asking = false;

  Future<void> _back() async {
    if (_asking) return;
    if (widget.onInternalBack != null) {
      widget.onInternalBack!();
      return;
    }
    _asking = true;
    try {
      final exit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          icon: const Icon(Icons.exit_to_app, color: AppColors.indigo600),
          title: const Text('Exit App?'),
          content:
              const Text('Are you sure you want to close the application?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Exit App')),
          ],
        ),
      );
      if (exit == true && mounted) await SystemNavigator.pop();
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: kIsWeb || defaultTargetPlatform != TargetPlatform.android,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: widget.child,
      );
}
