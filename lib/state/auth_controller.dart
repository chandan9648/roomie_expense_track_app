/// Google sign-in, native on Android.
///
/// The web app needed popup/redirect juggling and an in-app-browser check
/// because Google refuses OAuth inside embedded web views. A Flutter app signs
/// in through Google Play services instead, which has none of those problems.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/errors.dart';

/// App-wide session, registered once by `AppBinding` and read with
/// `Get.find<AuthController>()`. Still a [Listenable], so it works with
/// `GetBuilder` and `ListenableBuilder` alike.
class AuthController extends GetxController {
  AuthController() {
    _sub = FirebaseAuth.instance.authStateChanges().listen(
      (user) {
        _user = user;
        _ready = true;
        if (user != null) _error = '';
        update();
      },
      onError: (Object e) {
        logAuthError('auth-state', e);
        _error = describeError(e);
        _ready = true;
        update();
      },
    );
  }

  final GoogleSignIn _google = GoogleSignIn(scopes: const ['email', 'profile']);
  StreamSubscription<User?>? _sub;
  Future<void> Function()? beforeSignOut;
  void Function()? onSignOutFailed;

  User? _user;
  bool _ready = false;
  bool _signingIn = false;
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
    if (_signingIn) return;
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
      await FirebaseAuth.instance.signInWithCredential(credential);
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
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      logAuthError('sign-out', e);
      onSignOutFailed?.call();
      rethrow;
    }
  }

  @override
  void onClose() {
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
