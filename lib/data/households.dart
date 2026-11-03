/// All household and expense mutations live here so the widgets stay
/// presentational and every write has exactly one definition that matches
/// `firestore.rules`.
///
/// ## Why there is an `invites` collection
/// The obvious way to join a household is to query
/// `households where inviteCode == X`. That cannot be secured: a `list` on
/// `households` is either open to strangers or closed to non-members. Instead
/// each code gets its own `invites/{CODE}` document. Rules allow `get` on an
/// exact code and never `list`.
library;

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/errors.dart';
import '../core/invite.dart';
import '../core/money.dart';
import '../core/settlements.dart';
import '../core/types.dart';
import '../core/validation.dart';

FirebaseFirestore get _db => FirebaseFirestore.instance;

DocumentReference<Map<String, dynamic>> householdRef(String id) =>
    _db.collection('households').doc(id);
CollectionReference<Map<String, dynamic>> membersRef(String id) =>
    _db.collection('households').doc(id).collection('members');
DocumentReference<Map<String, dynamic>> memberRef(String id, String uid) =>
    membersRef(id).doc(uid);
CollectionReference<Map<String, dynamic>> expensesRef(String id) =>
    _db.collection('households').doc(id).collection('expenses');
CollectionReference<Map<String, dynamic>> auditLogsRef(String id) =>
    _db.collection('households').doc(id).collection('auditLogs');
CollectionReference<Map<String, dynamic>> settlementRecordsRef(String id) =>
    _db.collection('households').doc(id).collection('settlementRecords');
DocumentReference<Map<String, dynamic>> expenseRef(
        String id, String expenseId) =>
    expensesRef(id).doc(expenseId);
DocumentReference<Map<String, dynamic>> profileRef(String uid) =>
    _db.collection('users').doc(uid);
DocumentReference<Map<String, dynamic>> inviteRef(String code) =>
    _db.collection('invites').doc(code);

/// The profile fields refreshed from the Google account on every sign-in.
Map<String, dynamic> _identity(User user) => {
      'uid': user.uid,
      'displayName': safeMemberName(user.displayName, user.email ?? 'Roommate'),
      'email': user.email ?? '',
      'photoURL': user.photoURL,
    };

/// Creates the user profile document if this is their first sign-in, so
/// `users/{uid}` always exists before any household work.
Future<UserProfile> ensureProfile(User user) async {
  final ref = profileRef(user.uid);
  final snap = await ref.get();

  if (!snap.exists) {
    final profile = {
      ..._identity(user),
      'householdId': null,
      'householdIds': <String>[],
    };
    await withTimeout(ref.set(profile), 'create your profile');
    return UserProfile.fromMap(profile);
  }

  // Keep the display name and avatar in step with the Google account without
  // disturbing household membership.
  await withTimeout(ref.set(_identity(user), SetOptions(merge: true)),
      'refresh your profile');
  return UserProfile.fromMap({...?snap.data(), ..._identity(user)});
}

/// Creates a household, its first (admin) member and its invite code.
///
/// This runs as two writes rather than one batch on purpose: rules authorise
/// the member and invite documents by reading the household `createdBy`
/// field, and a batched write cannot see its own uncommitted documents.
Future<Household> createHousehold(User user, String rawName) async {
  final name = validateHouseholdName(rawName);
  if (!name.ok) throw AppError(name.error!);

  final ref = _db.collection('households').doc();
  final inviteCode = generateInviteCode();
  final createdAt = DateTime.now().millisecondsSinceEpoch;

  await withTimeout(
    ref.set({
      'name': name.value,
      'createdBy': user.uid,
      'inviteCode': inviteCode,
      'createdAt': createdAt,
    }),
    'create the household',
  );

  final member = Member(
    uid: user.uid,
    displayName: _identity(user)['displayName'] as String,
    email: user.email ?? '',
    photoURL: user.photoURL,
    joinedAt: createdAt,
    role: MemberRole.admin,
    joinedVia: '',
  );
  final invite = Invite(
    code: inviteCode,
    householdId: ref.id,
    householdName: name.value!,
    createdBy: user.uid,
    createdAt: createdAt,
  );

  final batch = _db.batch();
  batch.set(memberRef(ref.id, user.uid), member.toMap());
  batch.set(inviteRef(inviteCode), invite.toMap());
  batch.set(
    profileRef(user.uid),
    {
      ..._identity(user),
      'householdId': ref.id,
      'householdIds': FieldValue.arrayUnion([ref.id]),
    },
    SetOptions(merge: true),
  );
  await withTimeout(batch.commit(), 'set up the household');

  return Household(
    id: ref.id,
    name: name.value!,
    createdBy: user.uid,
    inviteCode: inviteCode,
    createdAt: createdAt,
  );
}

/// Resolves a typed code to its invite, or null when no such code exists.
Future<Invite?> lookupInvite(String rawCode) async {
  final code = normaliseInviteCode(rawCode);
  if (code.isEmpty) return null;
  final snap = await inviteRef(code).get();
  final data = snap.data();
  return snap.exists && data != null ? Invite.fromMap(data) : null;
}

/// True when the caller already has a membership row in this household.
///
/// Reading a household's members requires being one, so for somebody
/// redeeming an invite for a flat they have never been in the read is
/// *denied*, not empty — that denial means "not a member yet".
Future<bool> _alreadyJoined(String householdId, String uid) async {
  try {
    final snap = await memberRef(householdId, uid).get();
    return snap.exists;
  } catch (caught) {
    if (isPermissionDenied(caught)) return false;
    rethrow;
  }
}

class JoinResult {
  const JoinResult({
    required this.householdId,
    required this.householdName,
    required this.alreadyMember,
  });
  final String householdId;
  final String householdName;
  final bool alreadyMember;
}

/// Redeems an invite code. Joining an extra household never removes the user
/// from the ones they are already in.
Future<JoinResult> joinHouseholdByCode(User user, String rawCode) async {
  final code = normaliseInviteCode(rawCode);
  final invite = await lookupInvite(code);
  if (invite == null) {
    throw const AppError(
        'That invite code does not exist. Check it with your roommate.');
  }

  if (await _alreadyJoined(invite.householdId, user.uid)) {
    // Already in this flat, so make it the active one rather than failing.
    await withTimeout(
      profileRef(user.uid).set({
        'householdId': invite.householdId,
        'householdIds': FieldValue.arrayUnion([invite.householdId]),
      }, SetOptions(merge: true)),
      'switch to that household',
    );
    return JoinResult(
      householdId: invite.householdId,
      householdName: invite.householdName,
      alreadyMember: true,
    );
  }

  final member = Member(
    uid: user.uid,
    displayName: _identity(user)['displayName'] as String,
    email: user.email ?? '',
    photoURL: user.photoURL,
    joinedAt: DateTime.now().millisecondsSinceEpoch,
    role: MemberRole.member,
    joinedVia: code,
  );

  final batch = _db.batch();
  batch.set(memberRef(invite.householdId, user.uid), member.toMap());
  batch.set(
    profileRef(user.uid),
    {
      ..._identity(user),
      'householdId': invite.householdId,
      'householdIds': FieldValue.arrayUnion([invite.householdId]),
    },
    SetOptions(merge: true),
  );
  await withTimeout(batch.commit(), 'join the household');

  return JoinResult(
    householdId: invite.householdId,
    householdName: invite.householdName,
    alreadyMember: false,
  );
}

/// Points the dashboard at another household the user already belongs to.
Future<void> switchHousehold(String uid, String householdId) => withTimeout(
      profileRef(uid).set({
        'householdId': householdId,
        'householdIds': FieldValue.arrayUnion([householdId]),
      }, SetOptions(merge: true)),
      'switch household',
    );

/// Clears the active household without leaving it, which is how the UI
/// recovers when the current household has been deleted or access was revoked.
Future<void> clearActiveHousehold(String uid) => withTimeout(
      profileRef(uid).set({'householdId': null}, SetOptions(merge: true)),
      'clear the active household',
    );

Future<void> renameHousehold(String householdId, String rawName) async {
  final name = validateHouseholdName(rawName);
  if (!name.ok) throw AppError(name.error!);
  await withTimeout(
    householdRef(householdId).update({'name': name.value}),
    'rename the household',
  );
}

/// Issues a fresh code and deletes the old one, which immediately stops
/// anyone holding it from joining. Admins only, enforced by rules.
Future<String> rotateInviteCode(Household household, String uid) async {
  final code = generateInviteCode();
  final invite = Invite(
    code: code,
    householdId: household.id,
    householdName: household.name,
    createdBy: uid,
    createdAt: DateTime.now().millisecondsSinceEpoch,
  );

  final batch = _db.batch();
  batch.set(inviteRef(code), invite.toMap());
  batch.update(householdRef(household.id), {'inviteCode': code});
  await withTimeout(batch.commit(), 'issue a new invite code');

  // Deleted only after the new code is live, so a failure here can never
  // leave the household with no usable invite at all.
  if (household.inviteCode.isNotEmpty && household.inviteCode != code) {
    try {
      await inviteRef(household.inviteCode).delete();
    } catch (_) {
      // A stale invite row is harmless once the household stops pointing at it.
    }
  }
  return code;
}

/// Removes the user from a household. The creator cannot walk away while
/// other roommates remain, because nobody else could then manage the invite.
Future<String?> leaveHousehold(
  Household household,
  String uid,
  int memberCount,
  List<String> joinedHouseholdIds,
) async {
  if (household.createdBy == uid && memberCount > 1) {
    throw const AppError(
        'Make another roommate an admin before you leave this household.');
  }

  String? nextActive;
  for (final id in joinedHouseholdIds) {
    if (id != household.id) {
      nextActive = id;
      break;
    }
  }

  final batch = _db.batch();
  batch.delete(memberRef(household.id, uid));
  batch.set(
    profileRef(uid),
    {
      'householdId': nextActive,
      'householdIds': FieldValue.arrayRemove([household.id]),
    },
    SetOptions(merge: true),
  );
  await withTimeout(batch.commit(), 'leave the household');
  return nextActive;
}

/// Promotes or demotes a roommate. Admins only, enforced by rules.
Future<void> setMemberRole(
        String householdId, String memberUid, MemberRole role) =>
    withTimeout(
      memberRef(householdId, memberUid).update({'role': role.name}),
      'change that role',
    );

/// Removes a roommate from the household. Admins only, enforced by rules.
///
/// Their past expenses are deliberately left in place so the history of what
/// the flat actually spent stays intact; the settlement engine reports them as
/// belonging to a former member and leaves them out of the split.
Future<void> removeMember(String householdId, String memberUid) => withTimeout(
      memberRef(householdId, memberUid).delete(),
      'remove that roommate',
    );

/// Reads the names of the households a user belongs to, for the switcher.
/// Membership is required for each read, so a stale id simply resolves to "".
Future<Map<String, String>> fetchHouseholdNames(List<String> ids) async {
  final entries = await Future.wait(ids.map((id) async {
    try {
      final snap = await householdRef(id).get();
      final name = snap.exists ? (snap.data()?['name'] as String? ?? id) : '';
      return MapEntry(id, name);
    } catch (_) {
      // A household we can no longer read is simply not offered.
      return MapEntry(id, '');
    }
  }));
  return Map.fromEntries(entries.where((e) => e.value.isNotEmpty));
}

/* ----------------------------------------------------------- Expenses -- */

Map<String, dynamic> _auditEntry({
  required User actor,
  required String action,
  required String entityId,
  required String summary,
  required ExpenseData expense,
}) =>
    {
      'actorUid': actor.uid,
      'actorName': safeMemberName(actor.displayName, actor.email ?? 'Roommate'),
      'actorEmail': actor.email ?? '',
      'action': action,
      'entityId': entityId,
      'summary': summary,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'details': {
        'description': expense.description,
        'amountPaise': expense.amountPaise,
        'date': expense.date,
        'paidBy': expense.paidBy,
        'payerName': expense.payerName,
        'notes': expense.notes,
      },
    };

Future<void> createExpense(
    String householdId, ExpenseData data, User actor) async {
  final expense = expensesRef(householdId).doc();
  final audit = auditLogsRef(householdId).doc();
  final batch = _db.batch()
    ..set(expense, data.toMap())
    ..set(
        audit,
        _auditEntry(
          actor: actor,
          action: 'expense_added',
          entityId: expense.id,
          summary:
              'Added ${data.description} (${data.payerName}, ${formatPaise(data.amountPaise)})',
          expense: data,
        ));
  await withTimeout(batch.commit(), 'save the expense');
}

/// Overwrites an expense. `createdAt` is carried over from the original so
/// editing an old entry does not jump it to the top of the list.
Future<void> saveExpense(
    String householdId, String expenseId, ExpenseData data, User actor) async {
  final audit = auditLogsRef(householdId).doc();
  final batch = _db.batch()
    ..set(expenseRef(householdId, expenseId), data.toMap())
    ..set(
        audit,
        _auditEntry(
          actor: actor,
          action: 'expense_updated',
          entityId: expenseId,
          summary:
              'Updated ${data.description} (${data.payerName}, ${formatPaise(data.amountPaise)})',
          expense: data,
        ));
  await withTimeout(batch.commit(), 'update the expense');
}

Future<void> removeExpense(
    String householdId, Expense expense, User actor) async {
  final audit = auditLogsRef(householdId).doc();
  final batch = _db.batch()
    ..delete(expenseRef(householdId, expense.id))
    ..set(
        audit,
        _auditEntry(
          actor: actor,
          action: 'expense_deleted',
          entityId: expense.id,
          summary:
              'Deleted ${expense.description} (${expense.payerName}, ${formatPaise(expense.amountPaise)})',
          expense: expense,
        ));
  await withTimeout(batch.commit(), 'delete the expense');
}

/// Archives and removes all expenses in an inclusive date range as one
/// transaction. Firestore limits a transaction to 500 writes, so we reject
/// ranges that cannot be committed atomically before writing anything.
Future<void> startSettlementCycle({
  required String householdId,
  required String startDate,
  required String endDate,
  required User actor,
}) async {
  final recordRef = settlementRecordsRef(householdId).doc();
  final query = expensesRef(householdId)
      .where('date', isGreaterThanOrEqualTo: startDate)
      .where('date', isLessThanOrEqualTo: endDate);
  final expenseSnapshot =
      await withTimeout(query.get(), 'load expenses for settlement');
  if (expenseSnapshot.docs.isEmpty) {
    throw const AppError('There are no expenses in that date range.');
  }
  if (expenseSnapshot.docs.length > 499) {
    throw const AppError(
      'This range contains too many expenses to settle atomically. Choose a shorter date range (up to 499 expenses).',
    );
  }
  final memberSnapshot = await withTimeout(
      membersRef(householdId).get(), 'load household members for settlement');

  await withTimeout(_db.runTransaction((transaction) async {
    final currentExpenses = <DocumentSnapshot<Map<String, dynamic>>>[];
    for (final original in expenseSnapshot.docs) {
      final current = await transaction.get(original.reference);
      if (!current.exists) {
        throw const AppError(
            'An expense changed while this cycle was being prepared. Please try again.');
      }
      final currentDate = current.data()?['date'];
      if (currentDate is! String ||
          currentDate.compareTo(startDate) < 0 ||
          currentDate.compareTo(endDate) > 0) {
        throw const AppError(
            'An expense date changed while this cycle was being prepared. Please try again.');
      }
      currentExpenses.add(current);
    }
    final members = <Member>[];
    for (final original in memberSnapshot.docs) {
      final current = await transaction.get(original.reference);
      if (current.exists && current.data() != null) {
        members.add(Member.fromMap(current.id, current.data()!));
      }
    }
    members.sort((a, b) => a.uid.compareTo(b.uid));
    if (members.isEmpty) {
      throw const AppError(
          'Add a roommate before starting a settlement cycle.');
    }

    final archivedExpenses = currentExpenses.map((doc) {
      final data = doc.data();
      if (data == null) {
        throw const AppError(
            'An expense is missing. Please try the settlement again.');
      }
      return <String, dynamic>{'id': doc.id, ...data};
    }).toList()
      ..sort((a, b) {
        final dateOrder = (a['date'] as String).compareTo(b['date'] as String);
        return dateOrder != 0
            ? dateOrder
            : (a['id'] as String).compareTo(b['id'] as String);
      });

    // Documents have a 1 MiB limit. Fail with a clear message before the
    // transaction writes if a large notes-heavy history exceeds a safe size.
    if (utf8.encode(jsonEncode(archivedExpenses)).length > 700000) {
      throw const AppError(
        'These expense details are too large for one settlement record. Choose a shorter date range.',
      );
    }

    final settlement = calculateSettlement(
      [
        for (final member in members)
          SettlementMember(uid: member.uid, name: member.displayName),
      ],
      [
        for (final expense in archivedExpenses)
          SettlementExpense(
            paidBy: expense['paidBy'] as String? ?? '',
            amountPaise: expense['amountPaise'] as num? ?? 0,
          ),
      ],
    );
    final totalPaise = archivedExpenses.fold<int>(
      0,
      (total, expense) =>
          total + ((expense['amountPaise'] as num?)?.round() ?? 0),
    );
    final settledAt = DateTime.now().millisecondsSinceEpoch;
    final memberSnapshots = [
      for (final member in members)
        {'uid': member.uid, 'displayName': member.displayName},
    ];
    final transferSnapshots = [
      for (final transfer in settlement.transfers)
        {
          'fromUid': transfer.fromUid,
          'fromName': transfer.fromName,
          'toUid': transfer.toUid,
          'toName': transfer.toName,
          'amountPaise': transfer.amountPaise,
        },
    ];

    transaction.set(recordRef, {
      'startDate': startDate,
      'endDate': endDate,
      'totalPaise': totalPaise,
      'expenseCount': archivedExpenses.length,
      'settledAt': settledAt,
      'actorUid': actor.uid,
      'actorName': safeMemberName(actor.displayName, actor.email ?? 'Roommate'),
      'actorEmail': actor.email ?? '',
      'expenses': archivedExpenses,
      'members': memberSnapshots,
      'transfers': transferSnapshots,
      'ignoredExpenseCount': settlement.ignored.count,
      'ignoredExpensePaise': settlement.ignored.totalPaise,
    });
    for (final doc in currentExpenses) {
      transaction.delete(doc.reference);
    }
  }), 'settle the selected date range');
}
