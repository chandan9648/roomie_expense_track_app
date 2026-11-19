import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../data/households.dart';

/// Owns this installation's private FCM registration, including token rotation,
/// account changes, notification permissions and taps after a cold launch.
class NotificationController extends GetxController
    with WidgetsBindingObserver {
  NotificationController(
      {FirebaseMessaging? messaging, FirebaseFirestore? firestore})
      : _messaging = messaging ?? FirebaseMessaging.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  static const _native = MethodChannel('roomiehisab/notifications');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _db;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Future<void> _work = Future.value();
  String? _uid;
  String? _token;
  int _generation = 0;
  bool _suspended = false;
  bool _needsTokenReset = false;
  Timer? _retry;
  int _retries = 0;
  Map<String, dynamic>? _pendingTap;
  bool _opening = false;
  final Set<String> _shownEvents = {};
  String? _openedEvent;

  bool enabled = false;
  bool busy = false;
  String error = '';
  String? openedHouseholdId;
  String openedTab = 'activity';
  int openRequest = 0;

  @override
  void onInit() {
    super.onInit();
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    _native.setMethodCallHandler((call) async {
      if (call.method == 'tap' && call.arguments is String) {
        _acceptNativeTap(call.arguments as String);
      }
    });
    _subscriptions.addAll([
      _messaging.onTokenRefresh
          .listen((_) => syncToken(), onError: (Object e) => _report(e)),
      FirebaseMessaging.onMessage.listen(_showForeground),
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _acceptTap(m.data)),
    ]);
    unawaited(_readInitialTap());
  }

  Future<void> _readInitialTap() async {
    try {
      final message = await _messaging.getInitialMessage();
      if (message != null) _acceptTap(message.data);
      final payload = await _native.invokeMethod<String>('initialTap');
      if (payload != null) _acceptNativeTap(payload);
    } catch (e) {
      _report(e);
    }
  }

  void _acceptNativeTap(String payload) {
    try {
      _acceptTap(Map<String, dynamic>.from(jsonDecode(payload) as Map));
    } catch (e) {
      _report(e);
    }
  }

  void setUser(User? user) {
    if (_uid == user?.uid) return;
    final previousUid = _uid;
    _generation++;
    _uid = user?.uid;
    _token = null;
    _suspended = false;
    _retry?.cancel();
    _retries = 0;
    enabled = false;
    error = '';
    openedHouseholdId = null;
    _openedEvent = null;
    _shownEvents.clear();
    if (previousUid != null && supported) {
      _needsTokenReset = true;
      // Also revoke the installation token after an auth-state logout that
      // did not originate from the logout button (for example a revoked user).
      _work = _work.then((_) async {
        try {
          await _messaging.deleteToken().timeout(const Duration(seconds: 12));
          _needsTokenReset = false;
          await _native.invokeMethod<void>('clear');
        } catch (e) {
          debugPrint('Notification account cleanup failed: $e');
        }
      });
    }
    if (user != null) {
      syncToken();
      unawaited(_openPendingTap());
    } else {
      _pendingTap = null;
    }
    update();
  }

  /// Serialisation prevents a late registration racing with logout cleanup.
  void syncToken() {
    if (!supported || _uid == null || _suspended) return;
    final generation = _generation;
    _work = _work.then((_) => _sync(generation));
  }

  DocumentReference<Map<String, dynamic>> _device(String uid, String token) =>
      _db
          .collection('users')
          .doc(uid)
          .collection('devices')
          .doc(sha256.convert(utf8.encode(token)).toString());

  Future<void> _sync(int generation) async {
    final uid = _uid;
    if (uid == null || generation != _generation || _suspended) return;
    busy = true;
    error = '';
    update();
    try {
      if (_needsTokenReset) {
        // Do not map a previous account's still-valid token to a new account
        // after a failed revocation. Retry revocation before registration.
        await _messaging.deleteToken().timeout(const Duration(seconds: 12));
        _needsTokenReset = false;
      }
      await _native.invokeMethod<void>('initialize');
      final permission = await _messaging.requestPermission();
      if (generation != _generation || _suspended) return;
      final allowed =
          permission.authorizationStatus == AuthorizationStatus.authorized &&
              await _native.invokeMethod<bool>('enabled') == true;
      if (!allowed) {
        enabled = false;
        final token = _token ?? await _messaging.getToken();
        if (token != null && generation == _generation && !_suspended) {
          await _device(uid, token)
              .delete()
              .timeout(const Duration(seconds: 12));
        }
        return;
      }
      final token = await _messaging.getToken();
      if (generation != _generation || _suspended) return;
      if (token == null) throw StateError('Push token is not available yet.');
      final oldToken = _token;
      _token = token;
      await _device(uid, token).set({
        'token': token,
        'platform': 'android',
        'updatedAt': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 12));
      if (oldToken != null && oldToken != token) {
        await _device(uid, oldToken)
            .delete()
            .timeout(const Duration(seconds: 12));
      }
      if (generation != _generation || _suspended) return;
      enabled = true;
      _retries = 0;
      _retry?.cancel();
      unawaited(_openPendingTap());
    } catch (e) {
      if (generation != _generation || _suspended) return;
      enabled = false;
      _report(e);
      if (_retries++ < 3) {
        _retry?.cancel();
        _retry = Timer(Duration(seconds: 10 * _retries), syncToken);
      }
    } finally {
      busy = false;
      update();
    }
  }

  /// Called while Firebase auth is still valid. No device remains subscribed
  /// to the previous account when a different roommate signs in on this phone.
  Future<void> prepareSignOut() async {
    if (!supported) return;
    _suspended = true;
    _generation++;
    _retry?.cancel();
    await _work;
    final uid = _uid;
    Object? registrationError;
    try {
      final token = _token ?? await _messaging.getToken();
      if (uid != null && token != null) {
        await _device(uid, token).delete().timeout(const Duration(seconds: 12));
      }
    } catch (e) {
      registrationError = e;
    }
    // Either revoking FCM's token or deleting its server registration safely
    // disconnects this installation, including before rules are deployed.
    try {
      await _messaging.deleteToken().timeout(const Duration(seconds: 12));
    } catch (e) {
      if (registrationError != null) rethrow;
      debugPrint('Push token reset failed: $e');
    }
    await _native.invokeMethod<void>('clear');
    _pendingTap = null;
    _token = null;
    enabled = false;
    update();
  }

  void resumeAfterFailedSignOut() {
    _suspended = false;
    syncToken();
  }

  Future<void> openSettings() => _native.invokeMethod<void>('settings');

  Future<void> _showForeground(RemoteMessage message) async {
    if (_suspended || _uid == null || message.data['recipientUid'] != _uid) {
      return;
    }
    try {
      // Also reject an in-flight push if membership was revoked after sending.
      final hid = message.data['householdId'];
      if (hid == null ||
          !(await memberRef(hid, _uid!, firestore: _db)
                  .get(const GetOptions(source: Source.server)))
              .exists) {
        return;
      }
      if (_suspended || message.data['recipientUid'] != _uid) return;
      final event = message.data['eventId'];
      if (event == null || _shownEvents.contains(event)) return;
      _shownEvents.add(event);
      await _native.invokeMethod<void>('show', {
        'title': message.notification?.title,
        'body': message.notification?.body,
        'data': message.data,
      });
      if (_shownEvents.length > 200) _shownEvents.remove(_shownEvents.first);
    } catch (e) {
      debugPrint('Foreground notification failed: $e');
    }
  }

  void _acceptTap(Map<String, dynamic> data) {
    if (data['householdId'] is! String || data['recipientUid'] is! String) {
      return;
    }
    _pendingTap = data;
    unawaited(_openPendingTap());
  }

  Future<void> _openPendingTap() async {
    final data = _pendingTap;
    final uid = _uid;
    if (_opening || data == null || uid == null || _suspended) return;
    if (data['recipientUid'] != uid) {
      _pendingTap = null;
      return;
    }
    if (data['eventId'] != null && data['eventId'] == _openedEvent) {
      _pendingTap = null;
      return;
    }
    _opening = true;
    final generation = _generation;
    try {
      final hid = data['householdId'] as String;
      final member = await memberRef(hid, uid, firestore: _db)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 12));
      if (generation != _generation || _suspended) return;
      if (!member.exists) {
        _pendingTap = null;
        return;
      }
      await switchHousehold(uid, hid, firestore: _db);
      if (generation != _generation || _suspended) return;
      openedHouseholdId = hid;
      openedTab = data['tab'] == 'flat' ? 'flat' : 'activity';
      openRequest++;
      _openedEvent = data['eventId'] as String?;
      if (identical(_pendingTap, data)) _pendingTap = null;
      update();
    } catch (e) {
      _report(e);
    } finally {
      _opening = false;
      if (_pendingTap != null && !identical(_pendingTap, data)) {
        unawaited(_openPendingTap());
      }
    }
  }

  void _report(Object e) {
    debugPrint('Notifications: $e');
    error =
        'Could not connect notifications. Check your internet and tap Retry.';
    update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncToken();
      unawaited(_openPendingTap());
    }
  }

  @override
  void onClose() {
    _generation++;
    _retry?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    if (supported) {
      WidgetsBinding.instance.removeObserver(this);
      _native.setMethodCallHandler(null);
    }
    super.onClose();
  }
}
