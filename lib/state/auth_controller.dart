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
import 'package:google_sign_in/google_sign_in.dart';

import '../core/errors.dart';

class AuthController extends ChangeNotifier {
  AuthController() {
    _sub = FirebaseAuth.instance.authStateChanges().listen(
      (user) {
        _user = user;
        _ready = true;
        if (user != null) _error = '';
        notifyListeners();
      },
      onError: (Object e) {
        logAuthError('auth-state', e);
        _error = describeError(e);
        _ready = true;
        notifyListeners();
      },
    );
  }

  final GoogleSignIn _google = GoogleSignIn(scopes: const ['email', 'profile']);
  StreamSubscription<User?>? _sub;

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
    notifyListeners();
  }

  Future<void> signIn() async {
    if (_signingIn) return;
    _signingIn = true;
    _error = '';
    notifyListeners();
    try {
      // Always let the roommate pick an account rather than silently reusing one.
      try {
        await _google.signOut();
      } catch (_) {}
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
      notifyListeners();
    }
  }

  Future<void> signOutUser() async {
    try {
      await _google.signOut();
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
