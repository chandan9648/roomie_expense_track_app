/// Google sign-in, native on Android.
///
/// The web app needed popup/redirect juggling and an in-app-browser check
/// because Google refuses OAuth inside embedded web views. A Flutter app signs
/// in through Google Play services instead, which has none of those problems.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors.dart';

/// App-wide session, registered once by `AppBinding` and read with
/// `Get.find<AuthController>()`. Still a [Listenable], so it works with
/// `GetBuilder` and `ListenableBuilder` alike.
class AuthController extends GetxController with WidgetsBindingObserver {
  AuthController({
    FirebaseAuth? firebaseAuth,
    GoogleSignIn? googleSignIn,
    SharedPreferencesAsync? sessionPreferences,
  })  : _firebase = firebaseAuth ?? FirebaseAuth.instance,
        _preferences = sessionPreferences ?? SharedPreferencesAsync(),
        _google =
            googleSignIn ?? GoogleSignIn(scopes: const ['email', 'profile']) {
    // Prefer Firebase's persisted session. Recover through Google if a cold
    // start or a later token refresh loses the session without a manual logout.
    _user = _firebase.currentUser;
    _sub = _firebase.idTokenChanges().listen(
      _onAuthChanged,
      onError: (Object e) {
        logAuthError('auth-state', e);
        _error = describeError(e);
        _onAuthChanged(_firebase.currentUser);
      },
    );
  }

  final FirebaseAuth _firebase;
  final GoogleSignIn _google;
  final SharedPreferencesAsync _preferences;
  static const _signedOutKey = 'auth.explicitSignOut';
  StreamSubscription<User?>? _sub;
  Future<void>? _restoration;
  Future<void> Function()? beforeSignOut;
  void Function()? onSignOutFailed;

  User? _user;
  bool _ready = false;
  bool _receivedAuthEvent = false;
  bool _closed = false;
  bool _signingIn = false;
  bool _signingOut = false;
  bool _validating = false;
  String? _validatedUid;
  DateTime? _lastValidation;
  String _error = '';

  User? get user => _user;

  /// False until Firebase and any cold-start recovery have resolved.
  bool get ready => _ready;
  bool get signingIn => _signingIn;
  String get error => _error;

  void _onAuthChanged(User? user) {
    if (_closed) return;
    final initial = !_receivedAuthEvent;
    _receivedAuthEvent = true;
    if (initial) {
      user ??= _firebase.currentUser;
    }
    if (user == null && !kIsWeb && !_signingOut && (initial || _user != null)) {
      if (_restoration == null) {
        _ready = false;
        _restoration = _restoreSession();
        update();
      }
      return;
    }
    // Keep the splash visible while recovery is still in progress.
    if (user == null && _restoration != null && !_signingOut) return;
    _setUser(user);
  }

  void _setUser(User? user) {
    if (_closed) return;
    _user = user;
    if (user == null) {
      _validatedUid = null;
      _lastValidation = null;
    }
    _ready = true;
    if (user != null) _error = '';
    update();
    if (user != null && _validatedUid != user.uid) {
      unawaited(validateSession());
    }
  }

  Future<void> _restoreSession() async {
    try {
      if (await _preferences.getBool(_signedOutKey) == true) return;
      if (_closed || _signingOut || _firebase.currentUser != null) return;
      final account = await _google
          .signInSilently(suppressErrors: false)
          .timeout(const Duration(seconds: 12));
      if (account == null || _closed || _signingOut) return;
      final credential = await _credentialFor(account);
      // A native auth event may have restored Firebase while Google loaded.
      if (_closed || _signingOut || _firebase.currentUser != null) return;
      await _firebase.signInWithCredential(credential);
    } catch (e) {
      if (e is! PlatformException || e.code != 'sign_in_required') {
        logAuthError('session-restore', e);
        // Nobody asked to sign in yet, so a failed attempt just leads to the
        // sign-in screen. Only a connection problem is worth mentioning.
        if (e is TimeoutException ||
            (e is PlatformException && e.code == 'network_error') ||
            errorCode(e).endsWith('network-request-failed')) {
          _error = describeError(e);
        }
      }
    } finally {
      _restoration = null;
      if (!_signingOut) _setUser(_firebase.currentUser);
    }
  }

  Future<AuthCredential> _credentialFor(GoogleSignInAccount account) async {
    final tokens =
        await account.authentication.timeout(const Duration(seconds: 12));
    return GoogleAuthProvider.credential(
      idToken: tokens.idToken,
      accessToken: tokens.accessToken,
    );
  }

  void clearError() {
    _error = '';
    update();
  }

  Future<void> signIn() async {
    if (!_ready || _signingIn || _signingOut || _user != null) return;
    _signingIn = true;
    _error = '';
    update();
    try {
      // Always let the roommate pick an account rather than silently reusing one.
      try {
        await _google.signOut();
      } catch (e) {
        // Only clears the remembered account; sign-in can still go ahead.
        logAuthError('google-reset', e);
      }
      final account = await _google.signIn();
      if (account == null) {
        _error = 'Sign-in was cancelled.';
        return;
      }
      final credential = await _credentialFor(account);
      await _firebase.signInWithCredential(credential);
      await _preferences.setBool(_signedOutKey, false);
    } on PlatformException catch (e) {
      logAuthError('google', e);
      _error = describeError(e);
    } catch (e) {
      logAuthError('firebase', e);
      _error = describeError(e);
    } finally {
      _signingIn = false;
      update();
    }
  }

  /// Throws if Firebase cannot sign out, so the confirmation dialog can show
  /// why instead of closing as if it had worked.
  Future<void> signOutUser() async {
    if (_signingOut) return;
    _signingOut = true;
    try {
      // If Firebase recovery is already in flight, clear it before completing
      // logout so a late sign-in result cannot bring the account back.
      await _restoration;
      await _signOut();
    } finally {
      _signingOut = false;
    }
  }

  Future<void> _signOut() async {
    try {
      await beforeSignOut?.call();
    } catch (e) {
      onSignOutFailed?.call();
      throw const AppError(
          'Could not disconnect notifications. Check your internet and try signing out again.');
    }
    try {
      await _clearSession();
      _setUser(null);
    } catch (e) {
      logAuthError('sign-out', e);
      onSignOutFailed?.call();
      rethrow;
    }
  }

  Future<void> _clearSession() async {
    // Store only logout intent, never credentials. This also prevents recovery
    // on the next launch if Google's local sign-out fails.
    await _preferences.setBool(_signedOutKey, true);
    try {
      await _google.signOut();
    } catch (e) {
      logAuthError('google-sign-out', e);
    }
    await _firebase.signOut();
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Firebase renews expired tokens itself. A refresh failure must not erase
  /// the saved login or mark it as a deliberate logout.
  Future<void> validateSession() async {
    final current = _firebase.currentUser;
    if (_validating || _signingOut || current == null) return;
    _validating = true;
    _validatedUid = current.uid;
    try {
      await current.getIdToken().timeout(const Duration(seconds: 12));
      _lastValidation = DateTime.now();
    } on FirebaseAuthException catch (e) {
      logAuthError('session-validation', e);
      if (_firebase.currentUser?.uid != current.uid) return;
      // Firebase still enforces account validity on every protected request.
      // Only signOutUser may clear credentials and disable silent recovery.
      _error = describeError(e);
      update();
    } catch (e) {
      logAuthError('session-validation', e);
    } finally {
      _validating = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (_lastValidation == null ||
            DateTime.now().difference(_lastValidation!) >
                const Duration(minutes: 5))) {
      unawaited(validateSession());
    }
  }

  @override
  void onClose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _sub = null;
    super.onClose();
  }

  @override
  void dispose() {
    _closed = true;
    _sub?.cancel();
    super.dispose();
  }
}
