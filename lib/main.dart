/// RoomieHisab — shared flat expenses, settled fairly. Flutter port of the
/// Next.js web app; talks to the same Firebase project and Firestore rules.
///
/// Routes between the five states the app can be in: unconfigured, checking
/// the session, signed out, without a household, and the dashboard itself.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'firebase_options.dart';
import 'state/auth_controller.dart';
import 'state/household_controller.dart';
import 'ui/screens/dashboard_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/simple_screens.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/offline_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  await initializeDateFormatting('en_IN');

  String? setupError;
  try {
    final options = DefaultFirebaseOptions.currentPlatform;
    // The shipped placeholder file marks the Android app id as not set up yet;
    // `flutterfire configure` replaces it with the real one.
    if (options.appId.contains('REPLACE')) {
      runApp(const RoomieHisabApp(configured: false));
      return;
    }
    await Firebase.initializeApp(options: options);
  } catch (e) {
    setupError = e.toString();
  }
  runApp(
      RoomieHisabApp(configured: setupError == null, setupError: setupError));
}

class RoomieHisabApp extends StatelessWidget {
  const RoomieHisabApp({super.key, required this.configured, this.setupError});

  final bool configured;
  final String? setupError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RoomieHisab',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) =>
          OfflineGate(child: child ?? const SizedBox()),
      home:
          configured ? const _Root() : SetupRequiredScreen(detail: setupError),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  final AuthController _auth = AuthController();
  final HouseholdController _household = HouseholdController();

  /// Keeps the splash up long enough for its intro to play, even when the
  /// session is ready instantly.
  bool _splashShown = false;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_syncUser);
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _splashShown = true);
    });
  }

  void _syncUser() => _household.setUser(_auth.user);

  @override
  void dispose() {
    _auth.removeListener(_syncUser);
    _auth.dispose();
    _household.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_auth, _household]),
      builder: (context, _) {
        final splash = !_auth.ready || !_splashShown;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          switchInCurve: Curves.easeOut,
          child: splash
              ? const SplashScreen(key: ValueKey('splash'))
              : KeyedSubtree(key: const ValueKey('app'), child: _screen()),
        );
      },
    );
  }

  Widget _screen() {
    final auth = _auth;
    final state = _household;

    final user = auth.user;
    if (user == null) return SignInScreen(auth: auth);

    if (state.accessDenied) {
      return AccessDeniedScreen(
        uid: user.uid,
        message: state.error,
        onSignOut: auth.signOutUser,
      );
    }

    if (state.loading) {
      return const FullScreenLoader(label: 'Loading your household');
    }

    final household = state.household;
    if (household == null) {
      return OnboardingScreen(
        user: user,
        profile: state.profile,
        loadError: state.error,
        onSignOut: auth.signOutUser,
      );
    }

    return DashboardScreen(
      key: ValueKey(household.id),
      user: user,
      state: state,
      household: household,
      onSignOut: auth.signOutUser,
    );
  }
}
