import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/core/errors.dart';
import 'package:roomie_hisab/ui/widgets/confirm_dialog.dart';

Widget _host(FutureOr<void> Function() onSignOut) => MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => confirmSignOut(context, onSignOut),
          child: const Text('open'),
        ),
      ),
    );

void main() {
  testWidgets('waits for sign-out before closing', (tester) async {
    final done = Completer<void>();
    await tester.pumpWidget(_host(() => done.future));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out').last);
    await tester.pump();
    expect(find.text('Sign out?'), findsOneWidget, reason: 'still signing out');

    done.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsNothing);
  });

  testWidgets('a failed sign-out keeps the dialog open with the reason',
      (tester) async {
    await tester.pumpWidget(
        _host(() async => throw const AppError('Could not sign out.')));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out').last);
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);
    expect(find.text('Could not sign out.'), findsOneWidget);
  });

  testWidgets('a plain VoidCallback still works', (tester) async {
    var called = false;
    void onSignOut() => called = true;
    await tester.pumpWidget(_host(onSignOut));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out').last);
    await tester.pumpAndSettle();
    expect(called, isTrue);
    expect(find.text('Sign out?'), findsNothing);
  });
}
