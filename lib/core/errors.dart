/// Turns errors into something a roommate can act on. Technical detail (SHA-1,
/// Firebase, exception text) never reaches the screen; it goes to the log.
library;

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String _normaliseCode(String code) => code.replaceAll('_', '-');

const _unexpected = 'Something went wrong. Please try again.';
const _signInUnavailable =
    'Google sign-in is not available right now. Please try again in a little while.';

String _unrecognised(Object? error) {
  debugPrint('[error] $error');
  return _unexpected;
}

String describeError(Object? error) {
  if (error is FirebaseException) {
    final code = _normaliseCode(error.code);
    final plugin = error.plugin;
    final isAuth = plugin == 'firebase_auth';
    final key = isAuth && !code.startsWith('auth/') ? 'auth/$code' : code;
    switch (key) {
      case 'permission-denied':
        return 'You do not have permission for that. You may have been removed from this household.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Cannot reach the server. Check your internet connection and try again.';
      case 'failed-precondition':
        return 'That action conflicted with a change someone else just made. Please try again.';
      case 'not-found':
        return 'That record no longer exists.';
      case 'resource-exhausted':
        return 'The service is busy right now. Try again in a little while.';
      case 'unauthenticated':
      case 'auth/user-token-expired':
      case 'auth/invalid-user-token':
      case 'auth/user-not-found':
        return 'Your session expired. Please sign in again.';
      case 'auth/network-request-failed':
        return 'Network error during sign-in. Check your connection and try again.';
      case 'auth/operation-not-allowed':
        return _signInUnavailable;
      case 'auth/too-many-requests':
        return 'Too many sign-in attempts. Wait a minute and try again.';
      case 'auth/user-disabled':
        return 'This account has been disabled.';
      case 'auth/account-exists-with-different-credential':
        return 'An account already exists with this email using a different sign-in method.';
      case 'auth/invalid-credential':
        return 'Google sign-in did not complete. Please try again.';
      case 'auth/internal-error':
        return 'Google sign-in failed unexpectedly. Please try again.';
      default:
        return _unrecognised(error);
    }
  }
  if (error is PlatformException) {
    switch (error.code) {
      case 'sign_in_canceled':
        return 'Sign-in was cancelled.';
      case 'network_error':
        return 'Network error during sign-in. Check your connection and try again.';
      case 'sign_in_failed':
        // "ApiException: 10" in the log means the SHA-1 of the key that signed
        // this build is not registered in the Firebase console.
        return _signInUnavailable;
    }
    return _unrecognised(error);
  }
  if (error is WriteTimeoutError) return error.message;
  if (error is AppError) return error.message;
  if (error is TimeoutException) {
    return 'This is taking too long. Check your internet connection and try again.';
  }
  return _unrecognised(error);
}

/// The Firebase code behind an error, or "" when it is not a Firebase error.
String errorCode(Object? error) =>
    error is FirebaseException ? _normaliseCode(error.code) : '';

/// Sign-in failures are reported to the user in plain words, which drops the
/// detail needed to diagnose them. The debug console keeps that detail.
void logAuthError(String stage, Object? error) {
  debugPrint('[auth] $stage failed (${errorCode(error).isEmpty ? 'no code' : errorCode(error)}) $error');
}

/// True for the one error we want to render as a dedicated access screen.
bool isPermissionDenied(Object? error) =>
    error is FirebaseException && _normaliseCode(error.code) == 'permission-denied';

/// A plain, user-facing failure raised by the app itself.
class AppError implements Exception {
  const AppError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Firestore settles a write only once the server acknowledges it. When the
/// backend is unreachable the SDK queues the write and retries indefinitely,
/// so a naive `await` would leave a button spinning forever with no error.
///
/// [withTimeout] puts a ceiling on that wait. It does **not** cancel the
/// write: Firestore still delivers it if the connection recovers, which is why
/// the message says the change was not confirmed rather than that it failed.
const Duration writeTimeout = Duration(seconds: 12);

class WriteTimeoutError implements Exception {
  WriteTimeoutError(String action)
      : message = 'Could not reach the server to $action. Check your internet '
            'connection. If the change went through, it will appear shortly.';
  final String message;
  @override
  String toString() => message;
}

Future<T> withTimeout<T>(Future<T> work, String action,
    [Duration ms = writeTimeout]) {
  return work.timeout(ms, onTimeout: () => throw WriteTimeoutError(action));
}
