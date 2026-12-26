import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/ui/widgets/app_exit_guard.dart';
import 'package:roomie_hisab/main.dart';

void main() {
  testWidgets('offline root keeps the exit dialog visible and actionable',
      (tester) async {
    const connectivity =
        MethodChannel('dev.fluttercommunity.plus/connectivity');
    const status =
        MethodChannel('dev.fluttercommunity.plus/connectivity_status');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(connectivity, (_) async => ['none']);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(status, (_) async => null);
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(connectivity, null);
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(status, null);
    });
    await tester.pumpWidget(const RoomieHisabApp(configured: false));
    await tester.pump();
    // The screen waits for a second failed check before appearing.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No internet connection'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Exit App?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Exit App?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('root back asks for confirmation; Cancel keeps the app open',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: AppExitGuard(child: Scaffold(body: Text('Home')))));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Exit App?'), findsOneWidget);
    expect(find.text('Are you sure you want to close the application?'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Exit App?'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Exit App calls the Android system navigator', (tester) async {
    var exited = false;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exited = true;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester
        .pumpWidget(const MaterialApp(home: AppExitGuard(child: Scaffold())));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exit App'));
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('internal back handler runs without displaying an exit dialog',
      (tester) async {
    var returnedHome = false;
    await tester.pumpWidget(MaterialApp(
        home: AppExitGuard(
      onInternalBack: () => returnedHome = true,
      child: const Scaffold(),
    )));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(returnedHome, isTrue);
    expect(find.text('Exit App?'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a pushed screen closes normally without an exit dialog',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: AppExitGuard(
            child: Builder(
                builder: (context) => Scaffold(
                      body: TextButton(
                          onPressed: () => Navigator.of(context)
                                  .push(MaterialPageRoute<void>(
                                builder: (_) =>
                                    const Scaffold(body: Text('Details')),
                              )),
                          child: const Text('Open')),
                    )))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
    expect(find.text('Exit App?'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
