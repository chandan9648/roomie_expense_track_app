import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/branding.dart';
import '../../core/errors.dart';
import '../../data/households.dart';
import '../../state/auth_controller.dart';
import '../theme.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/primitives.dart';

/// The wallet mark supplied for RoomieHisab. This is used by the splash screen
/// and the app's existing logo placements without changing their layout.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) {
    final tileSize = size * 0.88;
    return Semantics(
      image: true,
      label: '$appName wallet logo',
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: CustomPaint(
            size: Size.square(tileSize),
            painter: _WalletLogoPainter(),
          ),
        ),
      ),
    );
  }
}

class _WalletLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final tile = RRect.fromRectAndRadius(
      Offset.zero & Size.square(s),
      Radius.circular(s * 0.255),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4817F5), Color(0xFF4D19F7), Color(0xFF541EF2)],
        ).createShader(Offset.zero & Size.square(s)),
    );

    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.043
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final wallet = Path()
      ..moveTo(s * 0.285, s * 0.475)
      ..lineTo(s * 0.285, s * 0.405)
      ..quadraticBezierTo(s * 0.285, s * 0.345, s * 0.345, s * 0.345)
      ..lineTo(s * 0.615, s * 0.345)
      ..quadraticBezierTo(s * 0.675, s * 0.345, s * 0.675, s * 0.405)
      ..lineTo(s * 0.675, s * 0.475)
      ..moveTo(s * 0.285, s * 0.475)
      ..lineTo(s * 0.655, s * 0.475)
      ..quadraticBezierTo(s * 0.72, s * 0.475, s * 0.72, s * 0.535)
      ..lineTo(s * 0.72, s * 0.75)
      ..quadraticBezierTo(s * 0.72, s * 0.805, s * 0.665, s * 0.805)
      ..lineTo(s * 0.335, s * 0.805)
      ..quadraticBezierTo(s * 0.28, s * 0.805, s * 0.28, s * 0.75)
      ..lineTo(s * 0.28, s * 0.475);
    canvas.drawPath(wallet, stroke);

    final clasp = Path()
      ..moveTo(s * 0.61, s * 0.52)
      ..lineTo(s * 0.715, s * 0.52)
      ..quadraticBezierTo(s * 0.765, s * 0.52, s * 0.765, s * 0.57)
      ..lineTo(s * 0.765, s * 0.655)
      ..quadraticBezierTo(s * 0.765, s * 0.705, s * 0.715, s * 0.705)
      ..lineTo(s * 0.61, s * 0.705)
      ..quadraticBezierTo(s * 0.56, s * 0.705, s * 0.56, s * 0.655)
      ..lineTo(s * 0.56, s * 0.57)
      ..quadraticBezierTo(s * 0.56, s * 0.52, s * 0.61, s * 0.52);
    canvas.drawPath(clasp, stroke);
    canvas.drawCircle(
      Offset(s * 0.615, s * 0.613),
      s * 0.018,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _WalletLogoPainter oldDelegate) => false;
}

class _CenteredPanel extends StatelessWidget {
  const _CenteredPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.slate200),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Spinner screen for "Starting RoomieHisab…" and "Loading your household…".
class FullScreenLoader extends StatelessWidget {
  const FullScreenLoader({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(width: 12),
            Text('$label…',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slate500)),
          ],
        ),
      ),
    );
  }
}

/// Shown when `lib/firebase_options.dart` still holds placeholders.
class SetupRequiredScreen extends StatelessWidget {
  const SetupRequiredScreen({super.key, this.detail});
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return _CenteredPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const LogoMark(),
          const SizedBox(height: 20),
          const Text('Connect Firebase',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'This build has no Firebase config yet. In the project folder run:\n\n'
            '  dart pub global activate flutterfire_cli\n'
            '  flutterfire configure --project=roomiehisab\n\n'
            'Then add this app\'s SHA-1 in Firebase console → Project settings → Your apps → Android, '
            'and rebuild. See README.md for the full steps.',
            style: TextStyle(color: AppColors.slate600, height: 1.45),
          ),
          if (detail != null) ...[
            const SizedBox(height: 12),
            AlertBox(tone: AlertTone.error, message: detail!),
          ],
        ],
      ),
    );
  }
}

const _highlights = [
  (Icons.receipt_long_outlined, 'Log a purchase in seconds, from the shop'),
  (Icons.call_split, "Everyone's share recalculated live"),
  (Icons.arrow_forward, 'Month end tells you exactly who pays whom'),
];

/// How long a sign-in may run before we say something about it.
const _slowSignIn = Duration(seconds: 20);

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _slow = false;
  Timer? _timer;
  bool _wasSigningIn = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _trackSlow(bool signingIn) {
    if (signingIn == _wasSigningIn) return;
    _wasSigningIn = signingIn;
    _timer?.cancel();
    if (!signingIn) {
      _slow = false;
      return;
    }
    _timer = Timer(_slowSignIn, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    _trackSlow(auth.signingIn);

    return _CenteredPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const LogoMark(),
          const SizedBox(height: 24),
          const Text('ROMMIE EXPENSE',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.7,
                  color: AppColors.indigo600)),
          const SizedBox(height: 8),
          const Text('Flat ka hisaab, settled.',
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w700, height: 1.15)),
          const SizedBox(height: 12),
          const Text(
            'Replace the notebook on the fridge. Track shared shopping together and see a fair settlement the moment anyone adds an expense.',
            style: TextStyle(color: AppColors.slate600, height: 1.5),
          ),
          const SizedBox(height: 24),
          for (final (icon, text) in _highlights)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppColors.indigo50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 15, color: AppColors.indigo600),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(text,
                          style: const TextStyle(
                              fontSize: 14, color: AppColors.slate700)),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          AppButton(
            label: 'Continue with Google',
            icon: Icons.login,
            expand: true,
            loading: auth.signingIn,
            onPressed: auth.signIn,
          ),
          if (auth.signingIn && _slow)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Still waiting for Google. If the sign-in window closed before you finished, tap the button again once it is free.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12, color: AppColors.slate500, height: 1.5),
              ),
            ),
          if (auth.error.isNotEmpty) ...[
            const SizedBox(height: 16),
            AlertBox(
                tone: AlertTone.error,
                message: auth.error,
                onDismiss: auth.clearError),
          ],
          const SizedBox(height: 20),
          const Text(
            'Your household data is readable only by members of that household, enforced by Firestore security rules.',
            style:
                TextStyle(fontSize: 12, color: AppColors.slate500, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// Shown when Firestore rejects reads for the active household — almost
/// always because an admin removed this user.
class AccessDeniedScreen extends StatefulWidget {
  const AccessDeniedScreen({
    super.key,
    required this.uid,
    required this.message,
    required this.onSignOut,
  });

  final String uid;
  final String message;
  final Future<void> Function() onSignOut;

  @override
  State<AccessDeniedScreen> createState() => _AccessDeniedScreenState();
}

class _AccessDeniedScreenState extends State<AccessDeniedScreen> {
  bool _busy = false;
  String _error = '';

  Future<void> _reset() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await clearActiveHousehold(widget.uid);
    } catch (caught) {
      if (mounted) setState(() => _error = describeError(caught));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _CenteredPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.amber50,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.gpp_maybe_outlined,
                  size: 24, color: AppColors.amber600),
            ),
          ),
          const SizedBox(height: 20),
          const Text('You no longer have access',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(widget.message,
              style: const TextStyle(color: AppColors.slate600)),
          const SizedBox(height: 8),
          const Text(
              'If this is a surprise, ask a roommate to send you a fresh invite code.',
              style: TextStyle(fontSize: 14, color: AppColors.slate500)),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 16),
            AlertBox(tone: AlertTone.error, message: _error),
          ],
          const SizedBox(height: 24),
          AppButton(
              label: 'Choose another household',
              loading: _busy,
              onPressed: _reset),
          const SizedBox(height: 8),
          AppButton(
            label: 'Sign out',
            icon: Icons.logout,
            variant: ButtonVariant.secondary,
            onPressed: () => confirmSignOut(context, widget.onSignOut),
          ),
        ],
      ),
    );
  }
}
