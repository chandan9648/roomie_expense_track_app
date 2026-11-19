/// Subscribes to the signed-in user's profile and, through it, to the active
/// household's document, members and expenses. Every listener is torn down
/// when the user signs out or switches household, so no stale snapshot can
/// arrive afterwards.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../core/errors.dart';
import '../core/types.dart';
import '../data/households.dart';

/// How many times a permission error may be treated as a passing auth problem
/// before it is taken at face value. Two retries covers a token that was still
/// being minted when the listeners attached.
const int _maxRecoveryAttempts = 2;
const Duration _recoveryDelay = Duration(milliseconds: 700);

/// Newest first, with a stable tiebreaker so equal dates do not jitter.
int _byRecency(Expense a, Expense b) {
  final byDate = b.date.compareTo(a.date);
  if (byDate != 0) return byDate;
  final byCreated = b.createdAt - a.createdAt;
  if (byCreated != 0) return byCreated;
  return a.id.compareTo(b.id);
}

enum _Membership { member, removed, unknown }

/// App-wide household state, registered once by `AppBinding`. Uses GetX's
/// `update()` so `GetBuilder` widgets rebuild only when a snapshot lands.
class HouseholdController extends GetxController {
  User? _user;

  UserProfile? _profile;
  bool _profileLoading = true;
  String _profileError = '';

  Household? _household;
  List<Member> _members = const [];
  List<Expense> _expenses = const [];
  List<AuditLog> _auditLogs = const [];
  List<SettlementRecord> _settlementRecords = const [];
  bool _householdLoading = false;
  bool _membersLoaded = false;
  bool _expensesLoaded = false;
  bool _auditLogsLoaded = false;
  bool _settlementRecordsLoaded = false;
  String _auditLogsError = '';
  String _settlementRecordsError = '';
  String _householdError = '';
  bool _accessDenied = false;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileSub;
  final List<StreamSubscription<dynamic>> _householdSubs = [];
  Timer? _retryTimer;
  String? _activeId;

  /// Bumped whenever listeners are rebuilt; async work from an older
  /// generation checks it and bails out (the hook's `cancelled` flag).
  int _profileGen = 0;
  int _householdGen = 0;

  UserProfile? get profile => _profile;
  Household? get household => _household;
  List<Member> get members => _members;
  List<Expense> get expenses => _expenses;
  List<AuditLog> get auditLogs => _auditLogs;
  List<AuditLog> get activityLogs {
    final items = [
      ..._auditLogs,
      for (final record in _settlementRecords)
        AuditLog(
          id: record.id,
          actorUid: record.actorUid,
          actorName: record.actorName,
          actorEmail: record.actorEmail,
          action: 'settlement_cycle_started',
          entityId: record.id,
          summary:
              'Started a settlement cycle for ${record.startDate} to ${record.endDate} (${record.expenseCount} expenses)',
          timestamp: record.settledAt,
          details: {
            'startDate': record.startDate,
            'endDate': record.endDate,
            'amountPaise': record.totalPaise,
            'expenseCount': record.expenseCount,
          },
        ),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return items;
  }

  bool get activityLogsLoading =>
      _activeId != null && (!_auditLogsLoaded || !_settlementRecordsLoaded);
  String get activityLogsError =>
      _auditLogsError.isNotEmpty ? _auditLogsError : _settlementRecordsError;

  bool get auditLogsLoading => _activeId != null && !_auditLogsLoaded;
  String get auditLogsError => _auditLogsError;
  List<SettlementRecord> get settlementRecords => _settlementRecords;
  bool get settlementRecordsLoading =>
      _activeId != null && !_settlementRecordsLoaded;
  String get settlementRecordsError => _settlementRecordsError;

  /// True while we still do not know whether the user has a household.
  bool get loading =>
      _user != null &&
      (_profileLoading ||
          (_activeId != null && (_householdLoading || !_membersLoaded)));

  String get error =>
      _profileError.isNotEmpty ? _profileError : _householdError;

  /// True until the first expenses snapshot lands, for the list skeleton.
  bool get expensesLoading => _activeId != null && !_expensesLoaded;

  /// Set when the active household rejected us, e.g. after being removed.
  bool get accessDenied => _accessDenied;

  /// The signed-in user's own membership row, if any.
  Member? get me {
    final uid = _user?.uid;
    if (uid == null) return null;
    for (final m in _members) {
      if (m.uid == uid) return m;
    }
    return null;
  }

  /// Called whenever the signed-in user changes.
  void setUser(User? user) {
    if (user?.uid == _user?.uid) return;
    _user = user;
    _attachProfile();
  }

  /* ---------------------------------------------------------- Profile -- */

  void _attachProfile() {
    _profileGen++;
    final gen = _profileGen;
    _profileSub?.cancel();
    _profileSub = null;
    _profile = null;
    _setActive(null);
    final user = _user;

    if (user == null) {
      _profile = null;
      _profileLoading = false;
      _profileError = '';
      _setActive(null);
      update();
      return;
    }

    _profileLoading = true;
    _profileError = '';
    update();

    // Attach the cached/live profile before refreshing identity. A slow or
    // offline write must not hide an existing household behind onboarding.
    _profileSub = profileRef(user.uid).snapshots().listen(
      (snap) {
        if (gen != _profileGen) return;
        final data = snap.data();
        _profile =
            snap.exists && data != null ? UserProfile.fromMap(data) : null;
        _profileLoading = false;
        _profileError = '';
        _setActive(_profile?.householdId);
        update();
      },
      onError: (Object caught) {
        if (gen != _profileGen) return;
        _profileError = describeError(caught);
        _profileLoading = false;
        update();
      },
    );

    () async {
      try {
        try {
          await ensureProfile(user);
        } catch (caught) {
          // The first write after a sign-in can land before the token does.
          if (!isPermissionDenied(caught)) rethrow;
          try {
            await user.getIdToken(true);
          } catch (_) {}
          if (gen != _profileGen) return;
          await ensureProfile(user);
        }
      } catch (caught) {
        if (gen != _profileGen) return;
        _profileError = describeError(caught);
        _profileLoading = false;
        update();
        return;
      }
    }();
  }

  /* -------------------------------------------------------- Household -- */

  void _setActive(String? id) {
    if (id == _activeId) return;
    _activeId = id;
    _attachHousehold();
  }

  void _detach() {
    for (final sub in _householdSubs) {
      sub.cancel();
    }
    _householdSubs.clear();
  }

  void _attachHousehold() {
    _householdGen++;
    final gen = _householdGen;
    _retryTimer?.cancel();
    _detach();

    final user = _user;
    final householdId = _activeId;
    if (user == null || householdId == null) {
      _household = null;
      _members = const [];
      _expenses = const [];
      _auditLogs = const [];
      _settlementRecords = const [];
      _householdLoading = false;
      _membersLoaded = false;
      _expensesLoaded = false;
      _auditLogsLoaded = false;
      _settlementRecordsLoaded = false;
      _auditLogsError = '';
      _settlementRecordsError = '';
      _householdError = '';
      _accessDenied = false;
      return;
    }

    var attempts = 0;
    var recovering = false;

    _householdLoading = true;
    _household = null;
    _members = const [];
    _expenses = const [];
    _auditLogs = const [];
    _settlementRecords = const [];
    _membersLoaded = false;
    _expensesLoaded = false;
    _auditLogsLoaded = false;
    _settlementRecordsLoaded = false;
    _auditLogsError = '';
    _settlementRecordsError = '';
    _householdError = '';
    _accessDenied = false;

    /// Reports the failure to the user and stops trying.
    void settle(Object caught) {
      if (gen != _householdGen) return;
      if (isPermissionDenied(caught)) _accessDenied = true;
      _householdError = describeError(caught);
      _householdLoading = false;
      _membersLoaded = true;
      _expensesLoaded = true;
      _auditLogsLoaded = true;
      _auditLogsError = describeError(caught);
      _settlementRecordsLoaded = true;
      _settlementRecordsError = describeError(caught);
      update();
    }

    late void Function(Object) fail;

    void attach() {
      _householdSubs.addAll([
        householdRef(householdId).snapshots().listen((snap) {
          if (gen != _householdGen) return;
          final data = snap.data();
          _household = snap.exists && data != null
              ? Household.fromMap(snap.id, data)
              : null;
          _householdLoading = false;
          update();
        }, onError: (Object e) => fail(e)),
        membersRef(householdId).snapshots().listen((snap) {
          if (gen != _householdGen) return;
          _members =
              snap.docs.map((d) => Member.fromMap(d.id, d.data())).toList();
          _membersLoaded = true;
          update();
        }, onError: (Object e) => fail(e)),
        expensesRef(householdId).snapshots().listen((snap) {
          if (gen != _householdGen) return;
          _expenses = snap.docs
              .map((d) => Expense.fromMap(d.id, d.data()))
              .toList()
            ..sort(_byRecency);
          _expensesLoaded = true;
          update();
        }, onError: (Object e) => fail(e)),
        auditLogsRef(householdId)
            .orderBy('timestamp', descending: true)
            .limit(100)
            .snapshots()
            .listen((snap) {
          if (gen != _householdGen) return;
          _auditLogs =
              snap.docs.map((d) => AuditLog.fromMap(d.id, d.data())).toList();
          _auditLogsLoaded = true;
          _auditLogsError = '';
          update();
        }, onError: (Object e) {
          if (gen != _householdGen) return;
          _auditLogsError = describeError(e);
          _auditLogsLoaded = true;
          update();
        }),
        settlementRecordsRef(householdId)
            .orderBy('settledAt', descending: true)
            .snapshots()
            .listen((snap) {
          if (gen != _householdGen) return;
          _settlementRecords = snap.docs
              .map((d) => SettlementRecord.fromMap(d.id, d.data()))
              .toList();
          _settlementRecordsLoaded = true;
          _settlementRecordsError = '';
          update();
        }, onError: (Object e) {
          if (gen != _householdGen) return;
          _settlementRecordsError = describeError(e);
          _settlementRecordsLoaded = true;
          update();
        }),
      ]);
    }

    /// Settles whether a permission error really means "you were removed".
    ///
    /// Firestore returns `permission-denied` both for someone who has lost
    /// access and for a listener that attached while the ID token was stale.
    /// Rules allow anyone signed in to read *their own* membership row, so the
    /// question can be asked directly after forcing a fresh token.
    Future<_Membership> confirmMembership() async {
      try {
        await user.getIdToken(true);
        final snap = await memberRef(householdId, user.uid).get();
        return snap.exists ? _Membership.member : _Membership.removed;
      } catch (_) {
        return _Membership.unknown;
      }
    }

    Future<void> recover(Object caught) async {
      // All three listeners come down: the denied one is already dead.
      _detach();
      attempts += 1;
      _householdLoading = true;
      update();

      final membership = await confirmMembership();
      if (gen != _householdGen) return;

      if (membership == _Membership.removed) {
        settle(caught);
        return;
      }

      debugPrint(
          '[household] permission denied on $householdId while membership reads '
          '"${membership.name}"; retrying ($attempts/$_maxRecoveryAttempts)');
      _retryTimer = Timer(_recoveryDelay * attempts, () {
        if (gen == _householdGen) attach();
      });
    }

    fail = (Object caught) {
      if (gen != _householdGen) return;
      if (!isPermissionDenied(caught) || attempts >= _maxRecoveryAttempts) {
        settle(caught);
        return;
      }
      // The three listeners fail together; one recovery covers them all.
      if (recovering) return;
      recovering = true;
      recover(caught).whenComplete(() => recovering = false);
    };

    attach();
  }

  /// Stops every listener and invalidates any async work still in flight.
  void _teardown() {
    _profileGen++;
    _householdGen++;
    _profileSub?.cancel();
    _profileSub = null;
    _retryTimer?.cancel();
    _detach();
  }

  @override
  void onClose() {
    _teardown();
    super.onClose();
  }

  @override
  void dispose() {
    _teardown();
    super.dispose();
  }
}
