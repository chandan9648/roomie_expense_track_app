import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/ui/widgets/offline_gate.dart';

const _methods = MethodChannel('dev.fluttercommunity.plus/connectivity');
const _events = EventChannel('dev.fluttercommunity.plus/connectivity_status');
final _offline = find.text('No internet connection');

void main() {
  late List<String> networks;
  late Future<bool> Function() probe;
  late MockStreamHandlerEventSink events;

  Future<void> pumpGate(WidgetTester tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_methods, (_) async => networks);
    messenger.setMockStreamHandler(_events,
        MockStreamHandler.inline(onListen: (_, sink) {
      events = sink;
    }));
    addTearDown(() {
      messenger.setMockMethodCallHandler(_methods, null);
      messenger.setMockStreamHandler(_events, null);
    });
    await tester.pumpWidget(MaterialApp(
        home: OfflineGate(probe: () => probe(), child: const Text('App'))));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester, [Duration wait = Duration.zero]) async {
    await tester.pump(wait);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  setUp(() {
    networks = ['wifi'];
    probe = () async => true;
  });

  testWidgets('one failed check while joining Wi-Fi shows nothing',
      (tester) async {
    var calls = 0;
    probe = () async => ++calls > 1;
    await pumpGate(tester);
    await settle(tester);
    expect(_offline, findsNothing);
    await settle(tester, const Duration(seconds: 2));
    expect(calls, 2);
    expect(_offline, findsNothing);
    await close(tester);
  });

  testWidgets('Wi-Fi without internet shows the screen, then clears itself',
      (tester) async {
    var online = false;
    probe = () async => online;
    await pumpGate(tester);
    await settle(tester, const Duration(seconds: 2));
    expect(_offline, findsOneWidget);
    online = true;
    await settle(tester, const Duration(seconds: 4));
    expect(_offline, findsNothing);
    await close(tester);
  });

  testWidgets('reconnecting clears the screen even while an old check hangs',
      (tester) async {
    networks = ['none'];
    await pumpGate(tester);
    await settle(tester, const Duration(seconds: 2));
    expect(_offline, findsOneWidget);

    // A check starts on a network that never answers...
    final hung = Completer<bool>();
    networks = ['mobile'];
    probe = () => hung.future;
    events.success(['mobile']);
    await settle(tester);
    expect(_offline, findsOneWidget);

    // ...and Wi-Fi arrives before it gives up.
    networks = ['wifi'];
    probe = () async => true;
    events.success(['wifi']);
    await settle(tester);
    expect(_offline, findsNothing);

    hung.complete(false);
    await settle(tester, const Duration(seconds: 5));
    expect(_offline, findsNothing);
    await close(tester);
  });

  testWidgets('a check that fails in the background is ignored on return',
      (tester) async {
    await pumpGate(tester);
    await settle(tester);
    final background = Completer<bool>();
    probe = () => background.future;
    events.success(['mobile']);
    await tester.pump();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    background.complete(false);
    await settle(tester, const Duration(seconds: 10));
    expect(_offline, findsNothing);

    probe = () async => true;
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
    expect(_offline, findsNothing);
    await close(tester);
  });
}
