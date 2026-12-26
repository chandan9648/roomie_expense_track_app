import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/core/errors.dart';

void main() {
  test('technical details never reach the user', () {
    final errors = <Object>[
      PlatformException(
          code: 'sign_in_failed',
          message: 'com.google.android.gms.common.api.ApiException: 10: '),
      PlatformException(code: 'exception', message: 'java.lang.Exception: x'),
      for (final code in [
        'invalid-credential',
        'operation-not-allowed',
        'internal-error',
        'app-not-authorized',
      ])
        FirebaseException(
            plugin: 'firebase_auth',
            code: code,
            message: 'SHA-1 missing in the Firebase console'),
      for (final code in ['unavailable', 'resource-exhausted', 'internal'])
        FirebaseException(
            plugin: 'cloud_firestore', code: code, message: 'Firestore RPC'),
      TimeoutException('Future not completed', const Duration(seconds: 12)),
      WriteTimeoutError('save the expense'),
      StateError('bad'),
    ];
    final technical = RegExp(
        r'SHA|Fire(base|store)|Exception|console|java|Future|Bad state',
        caseSensitive: false);
    for (final error in errors) {
      final message = describeError(error);
      expect(message, isNotEmpty);
      expect(message, isNot(matches(technical)), reason: '$error');
    }
  });

  test('messages written for the user are kept', () {
    expect(describeError(const AppError('That expense was deleted.')),
        'That expense was deleted.');
  });
}
