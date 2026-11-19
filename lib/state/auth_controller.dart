/// Google sign-in, native on Android.
///
/// The web app needed popup/redirect juggling and an in-app-browser check
/// because Google refuses OAuth inside embedded web views. A Flutter app signs
/// in through Google Play services instead, which has none of those problems.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/errors.dart';

/// App-wide session, registered once by `AppBinding` and read with
/// `Get.find<AuthController>()`. Still a [Listenable], so it works with
/// `GetBuilder` and `ListenableBuilder` alike.
class AuthController extends GetxController with WidgetsBindingObserver {
  AuthController({FirebaseAuth? firebaseAuth, GoogleSignIn? googleSignIn})
      : _firebase = firebaseAuth ?? FirebaseAuth.instance,
        _google =
            googleSignIn ?? GoogleSignIn(scopes: const ['email', 'profile']) {
    // Native Firebase Auth persists its refresh token securely across process
    // death and device restarts. Never replace it with a Google silent login.
    _user = _firebase.currentUser;
    _sub = _firebase.idTokenChanges().listen(
      (user) {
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
      },
      onError: (Object e) {
        logAuthError('auth-state', e);
        _error = describeError(e);
        _user = _firebase.currentUser;
        _ready = true;
        update();
        if (_user != null) unawaited(validateSession());
      },
    );
  }

  final FirebaseAuth _firebase;
  final GoogleSignIn _google;
  StreamSubscription<User?>? _sub;
  Future<void> Function()? beforeSignOut;
  void Function()? onSignOutFailed;

  User? _user;
  bool _ready = false;
  bool _signingIn = false;
  bool _signingOut = false;
  bool _validating = false;
  String? _validatedUid;
  DateTime? _lastValidation;
  String _error = '';

  User? get user => _user;

  /// False until Firebase has told us whether a session exists.
  bool get ready => _ready;
  bool get signingIn => _signingIn;
  String get error => _error;

  void clearError() {
    _error = '';
    update();
  }

  Future<void> signIn() async {
    if (_signingIn || _signingOut || _user != null) return;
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
      final tokens = await account.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: tokens.idToken,
        accessToken: tokens.accessToken,
      );
      await _firebase.signInWithCredential(credential);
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
      await _google.signOut();
    } catch (e) {
      // The Firebase session below is what actually matters.
      logAuthError('google-sign-out', e);
    }
    try {
      await _firebase.signOut();
      _validatedUid = null;
    } catch (e) {
      logAuthError('sign-out', e);
      onSignOutFailed?.call();
      rethrow;
    }
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
  }

  /// A network failure must never turn a persisted session into a logout.
  /// Only an explicit server rejection requires the user to authenticate again.
  Future<void> validateSession() async {
    final current = _firebase.currentUser;
    if (_validating || _signingOut || current == null) return;
    _validating = true;
    _validatedUid = current.uid;
    try {
      await current.reload().timeout(const Duration(seconds: 12));
      await current.getIdToken(true).timeout(const Duration(seconds: 12));
      _lastValidation = DateTime.now();
    } on FirebaseAuthException catch (e) {
      logAuthError('session-validation', e);
      if (_firebase.currentUser?.uid != current.uid) return;
      if (const {
        'user-disabled',
        'user-not-found',
        'user-token-expired',
        'invalid-user-token'
      }.contains(e.code)) {
        // Revoked credentials cannot be kept valid by client persistence.
        try {
          await beforeSignOut?.call();
        } catch (error) {
          logAuthError('revoked-session-notifications', error);
        }
        await _firebase.signOut();
        _error = e.code == 'user-disabled'
            ? 'This account has been disabled.'
            : 'Your session is no longer valid. Please sign in again.';
        update();
      }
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
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _sub = null;
    super.onClose();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
