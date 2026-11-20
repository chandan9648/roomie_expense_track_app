import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:roomie_hisab/state/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestUser extends Fake implements User {
  TestUser(this.uid);
  @override
  final String uid;
  Object? rejection;
  int refreshes = 0;
  int tokenRequests = 0;
  int reloads = 0;
  @override
  Future<void> reload() async {
    reloads++;
    if (rejection != null) throw rejection!;
  }

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    tokenRequests++;
    if (forceRefresh) refreshes++;
    if (rejection != null) throw rejection!;
    return 'test-token';
  }
}

class TestAuth extends Fake implements FirebaseAuth {
  TestAuth(this.currentUser);
  @override
  User? currentUser;
  final events = StreamController<User?>.broadcast();
  int signOuts = 0;
  int signIns = 0;
  User? nextUser;
  Completer<void>? pendingSignIn;
  @override
  Stream<User?> idTokenChanges() => events.stream;
  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    signIns++;
    await pendingSignIn?.future;
    currentUser = nextUser;
    events.add(currentUser);
    return TestCredential(currentUser);
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    currentUser = null;
    events.add(null);
  }
}

class TestCredential extends Fake implements UserCredential {
  TestCredential(this.user);
  @override
  final User? user;
}

class TestTokens extends Fake implements GoogleSignInAuthentication {
  @override
  String get idToken => 'google-id-token';
  @override
  String get accessToken => 'google-access-token';
}

class TestAccount extends Fake implements GoogleSignInAccount {
  @override
  Future<GoogleSignInAuthentication> get authentication async => TestTokens();
}

class TestGoogle extends Fake implements GoogleSignIn {
  int signOuts = 0;
  int silentSignIns = 0;
  int interactiveSignIns = 0;
  GoogleSignInAccount? account;
  Completer<GoogleSignInAccount?>? pendingSignIn;
  Object? restorationError;
  Object? signOutError;
  @override
  Future<GoogleSignInAccount?> signInSilently({
    bool suppressErrors = true,
    bool reAuthenticate = false,
  }) async {
    silentSignIns++;
    if (restorationError != null) throw restorationError!;
    return pendingSignIn == null ? account : await pendingSignIn!.future;
  }

  @override
  Future<GoogleSignInAccount?> signIn() async {
    interactiveSignIns++;
    return account;
  }

  @override
  Future<GoogleSignInAccount?> signOut() async {
    signOuts++;
    if (signOutError != null) throw signOutError!;
    return null;
  }
}

class TestPreferences extends Fake implements SharedPreferencesAsync {
  final values = <String, bool>{};
  bool? get explicitlySignedOut => values['auth.explicitSignOut'];
  @override
  Future<bool?> getBool(String key) async => values[key];
  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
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
  late TestPreferences preferences;
  late AuthController controller;
  AuthController createController() => AuthController(
        firebaseAuth: auth,
        googleSignIn: google,
        sessionPreferences: preferences,
      );
  setUp(() {
    user = TestUser('alice');
    auth = TestAuth(user)..nextUser = user;
    google = TestGoogle();
    preferences = TestPreferences();
    controller = createController();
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
    expect(user.tokenRequests, 1);
    expect(user.refreshes, 0);
    expect(user.reloads, 0);
    expect(auth.signOuts, 0);
    expect(google.silentSignIns, 0);
    await controller.signIn();
    expect(google.signOuts, 0);
  });

  test('cold start silently recovers a missing Firebase session before routing',
      () async {
    auth.currentUser = null;
    google.pendingSignIn = Completer<GoogleSignInAccount?>();
    auth.events.add(null);
    await drain();
    expect(controller.ready, isFalse);
    expect(google.silentSignIns, 1);
    auth.events.add(null);
    await drain();
    expect(controller.ready, isFalse);

    google.pendingSignIn!.complete(TestAccount());
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.user, same(user));
    expect(auth.signIns, 1);
    expect(google.interactiveSignIns, 0);
    expect(google.signOuts, 0);
    expect(auth.signOuts, 0);
  });

  test('a first launch without a Google account finishes on sign-in', () async {
    auth.currentUser = null;
    auth.events.add(null);
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.user, isNull);
    expect(controller.error, isEmpty);
    expect(auth.signIns, 0);
    expect(google.interactiveSignIns, 0);
  });

  test('sign-in-required during recovery is a normal signed-out launch',
      () async {
    auth.currentUser = null;
    google.restorationError = PlatformException(code: 'sign_in_required');
    auth.events.add(null);
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.error, isEmpty);
    expect(auth.signOuts, 0);
  });

  test('native restoration wins while silent Google recovery is pending',
      () async {
    auth.currentUser = null;
    google.pendingSignIn = Completer<GoogleSignInAccount?>();
    auth.events.add(null);
    await drain();
    auth.currentUser = user;
    auth.events.add(user);
    await drain();
    google.pendingSignIn!.complete(TestAccount());
    await drain();
    expect(controller.user, same(user));
    expect(controller.ready, isTrue);
    expect(auth.signIns, 0);
    expect(auth.signOuts, 0);
  });

  test('network error in recovery finishes without clearing authentication',
      () async {
    auth.currentUser = null;
    google.restorationError = PlatformException(code: 'network_error');
    auth.events.add(null);
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.error, contains('Network error'));
    expect(auth.signOuts, 0);
    expect(google.signOuts, 0);
    expect(preferences.explicitlySignedOut, isNull);
  });

  test('closing a controller during recovery cannot sign Firebase in later',
      () async {
    auth.currentUser = null;
    google.pendingSignIn = Completer<GoogleSignInAccount?>();
    auth.events.add(null);
    await drain();
    controller.onClose();
    google.pendingSignIn!.complete(TestAccount());
    await drain();
    expect(auth.signIns, 0);
    expect(auth.signOuts, 0);
  });

  test('explicit logout stays logged out after restart if Google cleanup fails',
      () async {
    auth.events.add(user);
    await drain();
    google.account = TestAccount();
    google.signOutError = PlatformException(code: 'network_error');
    await controller.signOutUser();
    await drain();
    expect(preferences.explicitlySignedOut, isTrue);

    controller.onClose();
    controller = createController();
    auth.events.add(null);
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.user, isNull);
    expect(google.silentSignIns, 0);
    expect(auth.signIns, 0);
  });

  test('successful manual login enables recovery on a later cold start',
      () async {
    preferences.values['auth.explicitSignOut'] = true;
    auth.currentUser = null;
    google.account = TestAccount();
    auth.events.add(null);
    await drain();
    await controller.signIn();
    await drain();
    expect(preferences.explicitlySignedOut, isFalse);
    expect(controller.user, same(user));

    controller.onClose();
    auth.currentUser = null;
    controller = createController();
    auth.events.add(null);
    await drain();
    expect(controller.user, same(user));
    expect(google.silentSignIns, 1);
    expect(google.interactiveSignIns, 1);
  });

  test('logout waits for in-flight Firebase recovery before clearing session',
      () async {
    auth.currentUser = null;
    auth.pendingSignIn = Completer<void>();
    google.account = TestAccount();
    auth.events.add(null);
    await drain();
    expect(auth.signIns, 1);
    final logout = controller.signOutUser();
    await drain();
    expect(auth.signOuts, 0);
    auth.pendingSignIn!.complete();
    await logout;
    await drain();
    expect(controller.user, isNull);
    expect(auth.signOuts, 1);
    expect(preferences.explicitlySignedOut, isTrue);
  });

  test('removing the app and recreating its controller keeps a saved session',
      () async {
    auth.events.add(user);
    await drain();
    controller.didChangeAppLifecycleState(AppLifecycleState.detached);
    controller.onClose();
    expect(auth.signOuts, 0);
    expect(google.signOuts, 0);
    expect(preferences.explicitlySignedOut, isNull);

    controller = createController();
    auth.events.add(user);
    await drain();
    expect(controller.user, same(user));
    expect(controller.ready, isTrue);
    expect(google.silentSignIns, 0);
  });

  test('token refresh events retain session and do not repeatedly reload it',
      () async {
    auth.events.add(user);
    await drain();
    auth.events.add(user);
    await drain();
    expect(controller.user, same(user));
    expect(user.tokenRequests, 1);
    expect(user.refreshes, 0);
    expect(user.reloads, 0);
    expect(auth.signOuts, 0);
  });

  test('session loss after startup recovers without a manual login', () async {
    auth.events.add(user);
    await drain();
    google.pendingSignIn = Completer<GoogleSignInAccount?>();
    auth.currentUser = null;
    auth.events.add(null);
    await drain();
    expect(controller.ready, isFalse);
    expect(google.silentSignIns, 1);

    google.pendingSignIn!.complete(TestAccount());
    await drain();
    expect(controller.ready, isTrue);
    expect(controller.user, same(user));
    expect(auth.signIns, 1);
    expect(auth.signOuts, 0);
    expect(google.signOuts, 0);
    expect(google.interactiveSignIns, 0);
    expect(preferences.explicitlySignedOut, isNull);
  });

  test('offline background and resume never log the user out', () async {
    user.rejection = FirebaseAuthException(code: 'network-request-failed');
    auth.events.add(user);
    await drain();
    controller.didChangeAppLifecycleState(AppLifecycleState.inactive);
    controller.didChangeAppLifecycleState(AppLifecycleState.hidden);
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await drain();
    expect(controller.user, same(user));
    expect(user.tokenRequests, 2);
    expect(user.refreshes, 0);
    expect(user.reloads, 0);
    expect(auth.signOuts, 0);
    expect(google.signOuts, 0);
    expect(preferences.explicitlySignedOut, isNull);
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
    test('refresh error $code does not clear credentials or record a logout',
        () async {
      user.rejection = FirebaseAuthException(code: code);
      var notificationCleanups = 0;
      controller.beforeSignOut = () async => notificationCleanups++;
      auth.events.add(user);
      await drain();
      expect(auth.signOuts, 0);
      expect(google.signOuts, 0);
      expect(controller.user, same(user));
      expect(controller.error, isNotEmpty);
      expect(preferences.explicitlySignedOut, isNull);
      expect(notificationCleanups, 0);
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
