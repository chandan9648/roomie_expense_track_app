/// RoomieHisab — shared flat expenses, settled fairly. Flutter port of the
/// Next.js web app; talks to the same Firebase project and Firestore rules.
///
/// Routes between the five states the app can be in: unconfigured, checking
/// the session, signed out, without a household, and the dashboard itself.
library;

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/branding.dart';
import 'firebase_options.dart';
import 'state/app_binding.dart';
import 'state/auth_controller.dart';
import 'state/household_controller.dart';
import 'state/notification_controller.dart';
import 'ui/ads/ads.dart';
import 'ui/screens/dashboard_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/simple_screens.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/offline_gate.dart';
import 'ui/widgets/app_exit_guard.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Notification payloads are displayed by Android while the app is closed.
}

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
    if (kIsWeb) await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    if (NotificationController.supported) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    }
  } catch (e) {
    setupError = e.toString();
    debugPrint('Firebase init failed: $e');
  }
  // Ads never block startup: the SDK warms up while the splash plays.
  unawaited(Ads.initialize());
  runApp(
      RoomieHisabApp(configured: setupError == null, setupError: setupError));
}

class RoomieHisabApp extends StatelessWidget {
  const RoomieHisabApp({super.key, required this.configured, this.setupError});

  final bool configured;
  final String? setupError;

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Only a configured app has a Firebase to build the controllers on.
      initialBinding: configured ? AppBinding() : null,
      // Keep the connectivity overlay inside the root route, so confirmation
      // dialogs remain visible and usable above it while the phone is offline.
      home: OfflineGate(
        child: configured
            ? const _Root()
            : AppExitGuard(child: SetupRequiredScreen(detail: setupError)),
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  final AuthController _auth = Get.find();
  final HouseholdController _household = Get.find();

  /// Keeps the splash up long enough for its intro to play, even when the
  /// session is ready instantly.
  bool _splashShown = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _splashShown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The controllers are owned by GetX (see AppBinding); this widget only
    // rebuilds when either of them calls update().
    return GetBuilder<AuthController>(
      builder: (_) => GetBuilder<HouseholdController>(
        builder: (_) => GetBuilder<NotificationController>(builder: (_) {
          final splash = !_auth.ready || !_splashShown;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            switchInCurve: Curves.easeOut,
            child: splash
                ? const SplashScreen(key: ValueKey('splash'))
                : KeyedSubtree(key: const ValueKey('app'), child: _screen()),
          );
        }),
      ),
    );
  }

  Widget _screen() {
    final screen = _sessionScreen();
    return screen is DashboardScreen ? screen : AppExitGuard(child: screen);
  }

  Widget _sessionScreen() {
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

    final notifications = Get.find<NotificationController>();
    return DashboardScreen(
      key: ValueKey(household.id),
      user: user,
      state: state,
      household: household,
      onSignOut: auth.signOutUser,
      notificationRequest: notifications.openRequest,
      notificationTab: notifications.openedHouseholdId == household.id
          ? (notifications.openedTab == 'flat'
              ? DashTab.flat
              : DashTab.activity)
          : null,
    );
  }
}
