import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_hisab/state/notification_controller.dart';

class PushUser extends Fake implements User {
  PushUser(this.uid);
  @override
  final String uid;
}

class Permission extends Fake implements NotificationSettings {
  Permission(this.authorizationStatus);
  @override
  final AuthorizationStatus authorizationStatus;
}

class Messaging extends Fake implements FirebaseMessaging {
  final refresh = StreamController<String>.broadcast();
  String token = 'phone-token';
  bool allowed = true;
  int revoked = 0;
  Object? revokeError;
  RemoteMessage? initialMessage;
  @override
  Stream<String> get onTokenRefresh => refresh.stream;
  @override
  Future<String?> getToken({String? vapidKey}) async => token;
  @override
  Future<RemoteMessage?> getInitialMessage() async {
    await Future<void>.delayed(Duration.zero);
    return initialMessage;
  }

  @override
  Future<void> deleteToken() async {
    revoked++;
    if (revokeError != null) throw revokeError!;
  }

  @override
  Future<NotificationSettings> requestPermission({
    bool alert = true,
    bool announcement = false,
    bool badge = true,
    bool carPlay = false,
    bool criticalAlert = false,
    bool provisional = false,
    bool sound = true,
    bool providesAppNotificationSettings = false,
  }) async =>
      Permission(allowed
          ? AuthorizationStatus.authorized
          : AuthorizationStatus.denied);
}

class Store extends Fake implements FirebaseFirestore {
  final rows = <String, Map<String, dynamic>>{};
  final writes = <String>[];
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      Entries(this, path);
}

// The SDK seals its interfaces for production subclasses. These test doubles
// implement only the Firestore operations exercised by token/tap handling.
// ignore: subtype_of_sealed_class
class Entries extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  Entries(this.store, this.path);
  final Store store;
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      Entry(store, '${this.path}/$path');
}

// ignore: subtype_of_sealed_class
class Entry extends Fake implements DocumentReference<Map<String, dynamic>> {
  Entry(this.store, this.path);
  final Store store;
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      Entries(store, '$path/$collectionPath');
  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    store.writes.add(path);
    store.rows[path] = data;
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get(
          [GetOptions? options]) async =>
      Snapshot(store.rows[path]);

  @override
  Future<void> delete() async {
    store.rows.remove(path);
  }
}

// ignore: subtype_of_sealed_class
class Snapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  Snapshot(this.value);
  final Map<String, dynamic>? value;
  @override
  bool get exists => value != null;
}

Future<void> flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String device(String uid, String token) =>
    'users/$uid/devices/${sha256.convert(utf8.encode(token))}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('roomiehisab/notifications');
  late Messaging messaging;
  late Store store;
  late NotificationController controller;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messaging = Messaging();
    store = Store();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      return call.method == 'enabled' ? true : null;
    });
    controller = NotificationController(messaging: messaging, firestore: store);
    controller.onInit();
  });
  tearDown(() async {
    controller.onClose();
    await messaging.refresh.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('registers the installation privately under the authenticated user',
      () async {
    controller.setUser(PushUser('alice'));
    await flush();
    expect(controller.enabled, isTrue);
    expect(store.rows[device('alice', messaging.token)]?['token'],
        messaging.token);
    expect(
        store.rows[device('alice', messaging.token)]?['platform'], 'android');
  });

  test(
      'token refresh replaces the old registration without deleting other devices',
      () async {
    controller.setUser(PushUser('alice'));
    await flush();
    store.rows[device('alice', 'tablet-token')] = {'token': 'tablet-token'};
    messaging.token = 'rotated-token';
    messaging.refresh.add(messaging.token);
    await flush();
    expect(store.rows.containsKey(device('alice', 'phone-token')), isFalse);
    expect(store.rows.containsKey(device('alice', 'rotated-token')), isTrue);
    expect(store.rows.containsKey(device('alice', 'tablet-token')), isTrue);
  });

  test(
      'denying notification permission removes registration and disables delivery',
      () async {
    controller.setUser(PushUser('alice'));
    await flush();
    messaging.allowed = false;
    controller.syncToken();
    await flush();
    expect(controller.enabled, isFalse);
    expect(store.rows, isEmpty);
  });

  test(
      'logout drains registration work, removes the device and revokes its token',
      () async {
    controller.setUser(PushUser('alice'));
    await controller.prepareSignOut();
    await flush();
    expect(store.rows, isEmpty);
    expect(messaging.revoked, 1);
    expect(controller.enabled, isFalse);
    messaging.refresh.add('ignored-during-logout');
    await flush();
    expect(store.rows, isEmpty);
  });

  test(
      'an external auth logout revokes push access before another account registers',
      () async {
    controller.setUser(PushUser('alice'));
    await flush();
    controller.setUser(null);
    messaging.token = 'bob-token';
    controller.setUser(PushUser('bob'));
    await flush();
    expect(messaging.revoked, 1);
    expect(store.rows.containsKey(device('bob', 'bob-token')), isTrue);
  });

  test(
      'failed account token revocation blocks new account registration until retry succeeds',
      () async {
    controller.setUser(PushUser('alice'));
    await flush();
    messaging.revokeError = StateError('network');
    controller.setUser(null);
    controller.setUser(PushUser('bob'));
    await flush();
    expect(store.rows.containsKey(device('bob', messaging.token)), isFalse);
    expect(controller.enabled, isFalse);
    messaging.revokeError = null;
    controller.syncToken();
    await flush();
    expect(store.rows.containsKey(device('bob', messaging.token)), isTrue);
  });

  test(
      'a cold-launch tap opens only the recipient account and an accessible household',
      () async {
    store.rows['households/H1/members/alice'] = {};
    messaging.initialMessage = const RemoteMessage(data: {
      'householdId': 'H1',
      'recipientUid': 'alice',
      'eventId': 'event-1',
      'tab': 'activity',
    });
    controller.setUser(PushUser('alice'));
    await flush();
    expect(controller.openedHouseholdId, 'H1');
    expect(controller.openedTab, 'activity');
    expect(store.rows['users/alice']?['householdId'], 'H1');
    expect(controller.openRequest, 1);
    ServicesBinding.instance.channelBuffers.push(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
            MethodCall('tap', jsonEncode(messaging.initialMessage!.data))),
        (_) {});
    await flush();
    expect(controller.openRequest, 1,
        reason: 'duplicate native tap must not route twice');
  });

  for (final recipient in ['alice', 'bob']) {
    test('tap for $recipient never bypasses account or membership checks',
        () async {
      messaging.initialMessage = RemoteMessage(data: {
        'householdId': 'H1',
        'recipientUid': recipient,
        'eventId': 'event-1',
        'tab': 'flat',
      });
      controller.setUser(PushUser('alice'));
      await flush();
      expect(controller.openedHouseholdId, isNull);
      expect(store.rows['users/alice'], isNull);
    });
  }
}
