import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:roomie_hisab/state/auth_controller.dart';

class TestUser extends Fake implements User {
  TestUser(this.uid);
  @override
  final String uid;
  Object? rejection;
  int refreshes = 0;
  @override
  Future<void> reload() async {
    if (rejection != null) throw rejection!;
  }

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    if (forceRefresh) refreshes++;
    return 'test-token';
  }
}

class TestAuth extends Fake implements FirebaseAuth {
  TestAuth(this.currentUser);
  @override
  User? currentUser;
  final events = StreamController<User?>.broadcast();
  int signOuts = 0;
  @override
  Stream<User?> idTokenChanges() => events.stream;
  @override
  Future<void> signOut() async {
    signOuts++;
    currentUser = null;
    events.add(null);
  }
}

class TestGoogle extends Fake implements GoogleSignIn {
  int signOuts = 0;
  @override
  Future<GoogleSignInAccount?> signOut() async {
    signOuts++;
    return null;
  }
}

Future<void> drain() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestUser user;
  late TestAuth auth;
  late TestGoogle google;
  late AuthController controller;
  setUp(() {
    user = TestUser('alice');
    auth = TestAuth(user);
    google = TestGoogle();
    controller = AuthController(firebaseAuth: auth, googleSignIn: google);
  });
  tearDown(() async {
    controller.onClose();
    await auth.events.close();
  });

  test('restores Firebase user and waits for first auth event before routing',
      () async {
    expect(controller.user, same(user));
    expect(controller.ready, isFalse);
    auth.events.add(user);
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.user, same(user));
    expect(user.refreshes, 1);
    expect(auth.signOuts, 0);
    await controller.signIn();
    expect(google.signOuts, 0);
  });

  test('token refresh events retain session and do not repeatedly reload it',
      () async {
    auth.events.add(user);
    await drain();
    auth.events.add(user);
    await drain();
    expect(controller.user, same(user));
    expect(user.refreshes, 1);
    expect(auth.signOuts, 0);
  });

  test('offline validation keeps the persisted user signed in', () async {
    user.rejection = FirebaseAuthException(code: 'network-request-failed');
    auth.events.add(user);
    await drain();
    expect(controller.user, same(user));
    expect(controller.ready, isTrue);
    expect(auth.signOuts, 0);
  });

  test('auth stream failure falls back to current persisted session', () async {
    auth.events.addError(FirebaseAuthException(code: 'network-request-failed'));
    await drain();
    expect(controller.user, same(user));
    expect(controller.ready, isTrue);
    expect(auth.signOuts, 0);
  });

  for (final code in [
    'user-disabled',
    'user-not-found',
    'user-token-expired',
    'invalid-user-token'
  ]) {
    test(
        'server rejection $code requires reauthentication even if push cleanup fails',
        () async {
      user.rejection = FirebaseAuthException(code: code);
      controller.beforeSignOut =
          () async => throw StateError('offline push cleanup');
      auth.events.add(user);
      await drain();
      expect(auth.signOuts, 1);
      expect(controller.user, isNull);
      expect(controller.error, isNotEmpty);
    });
  }

  test('explicit logout awaits notification cleanup before clearing Firebase',
      () async {
    final cleanup = Completer<void>();
    controller.beforeSignOut = () => cleanup.future;
    final logout = controller.signOutUser();
    await drain();
    expect(auth.signOuts, 0);
    cleanup.complete();
    await logout;
    await drain();
    expect(auth.signOuts, 1);
    expect(controller.user, isNull);
  });
}
