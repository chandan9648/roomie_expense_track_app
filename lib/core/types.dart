/// Shared domain types. Money is always stored and computed as integer paise.
///
/// Field names match the Firestore documents written by the original web app
/// exactly, so `firestore.rules` and all existing data keep working unchanged.
library;

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return 0;
}

String _asString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

enum MemberRole {
  admin,
  member;

  static MemberRole parse(Object? raw) =>
      raw == 'admin' ? MemberRole.admin : MemberRole.member;
}

class Household {
  const Household({
    required this.id,
    required this.name,
    required this.createdBy,
    required this.inviteCode,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String createdBy;
  final String inviteCode;
  final int createdAt;

  factory Household.fromMap(String id, Map<String, dynamic> data) => Household(
        id: id,
        name: _asString(data['name']),
        createdBy: _asString(data['createdBy']),
        inviteCode: _asString(data['inviteCode']),
        createdAt: _asInt(data['createdAt']),
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'createdBy': createdBy,
        'inviteCode': inviteCode,
        'createdAt': createdAt,
      };
}

class Member {
  const Member({
    required this.uid,
    required this.displayName,
    required this.email,
    required this.photoURL,
    required this.joinedAt,
    required this.role,
    required this.joinedVia,
  });

  final String uid;
  final String displayName;
  final String email;
  final String? photoURL;
  final int joinedAt;
  final MemberRole role;

  /// The invite code this member redeemed, "" for the household creator.
  final String joinedVia;

  factory Member.fromMap(String uid, Map<String, dynamic> data) => Member(
        uid: uid,
        displayName: _asString(data['displayName'], 'Roommate'),
        email: _asString(data['email']),
        photoURL:
            data['photoURL'] is String ? data['photoURL'] as String : null,
        joinedAt: _asInt(data['joinedAt']),
        role: MemberRole.parse(data['role']),
        joinedVia: _asString(data['joinedVia']),
      );

  Map<String, dynamic> toMap() => {
        'uid': uid,
        'displayName': displayName,
        'email': email,
        'photoURL': photoURL,
        'joinedAt': joinedAt,
        'role': role.name,
        'joinedVia': joinedVia,
      };
}

/// An expense as it is written to Firestore — the id comes from the document.
class ExpenseData {
  const ExpenseData({
    required this.description,
    required this.amountPaise,
    required this.date,
    required this.paidBy,
    required this.payerName,
    required this.notes,
    required this.createdAt,
  });

  final String description;

  /// Integer paise. 1050 === ₹10.50
  final int amountPaise;

  /// ISO calendar day, "YYYY-MM-DD", in the user's local time.
  final String date;
  final String paidBy;
  final String payerName;
  final String notes;
  final int createdAt;

  Map<String, dynamic> toMap() => {
        'description': description,
        'amountPaise': amountPaise,
        'date': date,
        'paidBy': paidBy,
        'payerName': payerName,
        'notes': notes,
        'createdAt': createdAt,
      };
}

class Expense extends ExpenseData {
  const Expense({
    required this.id,
    required super.description,
    required super.amountPaise,
    required super.date,
    required super.paidBy,
    required super.payerName,
    required super.notes,
    required super.createdAt,
  });

  final String id;

  factory Expense.fromMap(String id, Map<String, dynamic> data) => Expense(
        id: id,
        description: _asString(data['description']),
        amountPaise: _asInt(data['amountPaise']),
        date: _asString(data['date']),
        paidBy: _asString(data['paidBy']),
        payerName: _asString(data['payerName']),
        notes: _asString(data['notes']),
        createdAt: _asInt(data['createdAt']),
      );
}

class AuditLog {
  const AuditLog({
    required this.id,
    required this.actorUid,
    required this.actorName,
    required this.actorEmail,
    required this.action,
    required this.entityId,
    required this.summary,
    required this.timestamp,
    required this.details,
  });

  final String id;
  final String actorUid;
  final String actorName;
  final String actorEmail;
  final String action;
  final String entityId;
  final String summary;
  final int timestamp;
  final Map<String, dynamic> details;

  factory AuditLog.fromMap(String id, Map<String, dynamic> data) => AuditLog(
        id: id,
        actorUid: _asString(data['actorUid']),
        actorName: _asString(data['actorName'], 'Roommate'),
        actorEmail: _asString(data['actorEmail']),
        action: _asString(data['action']),
        entityId: _asString(data['entityId']),
        summary: _asString(data['summary']),
        timestamp: _asInt(data['timestamp']),
        details: data['details'] is Map
            ? Map<String, dynamic>.from(data['details'] as Map)
            : const {},
      );
}

class SettlementRecord {
  const SettlementRecord({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.totalPaise,
    required this.expenseCount,
    required this.settledAt,
    required this.actorUid,
    required this.actorName,
    required this.actorEmail,
    required this.expenses,
    required this.members,
    required this.transfers,
    required this.ignoredExpenseCount,
    required this.ignoredExpensePaise,
  });

  final String id;
  final String startDate;
  final String endDate;
  final int totalPaise;
  final int expenseCount;
  final int settledAt;
  final String actorUid;
  final String actorName;
  final String actorEmail;
  final List<Map<String, dynamic>> expenses;
  final List<Map<String, dynamic>> members;
  final List<Map<String, dynamic>> transfers;
  final int ignoredExpenseCount;
  final int ignoredExpensePaise;

  factory SettlementRecord.fromMap(String id, Map<String, dynamic> data) =>
      SettlementRecord(
        id: id,
        startDate: _asString(data['startDate']),
        endDate: _asString(data['endDate']),
        totalPaise: _asInt(data['totalPaise']),
        expenseCount: _asInt(data['expenseCount']),
        settledAt: _asInt(data['settledAt']),
        actorUid: _asString(data['actorUid']),
        actorName: _asString(data['actorName'], 'Roommate'),
        actorEmail: _asString(data['actorEmail']),
        expenses: _asMapList(data['expenses']),
        members: _asMapList(data['members']),
        transfers: _asMapList(data['transfers']),
        ignoredExpenseCount: _asInt(data['ignoredExpenseCount']),
        ignoredExpensePaise: _asInt(data['ignoredExpensePaise']),
      );
}

List<Map<String, dynamic>> _asMapList(Object? value) => value is List
    ? value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList()
    : const [];

class UserProfile {
  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.email,
    required this.photoURL,
    required this.householdId,
    required this.householdIds,
  });

  final String uid;
  final String displayName;
  final String email;
  final String? photoURL;

  /// The household the dashboard is currently showing.
  final String? householdId;

  /// Every household this user belongs to, for explicit switching.
  final List<String> householdIds;

  factory UserProfile.fromMap(Map<String, dynamic> data) => UserProfile(
        uid: _asString(data['uid']),
        displayName: _asString(data['displayName']),
        email: _asString(data['email']),
        photoURL:
            data['photoURL'] is String ? data['photoURL'] as String : null,
        householdId: data['householdId'] is String
            ? data['householdId'] as String
            : null,
        householdIds: (data['householdIds'] is List)
            ? (data['householdIds'] as List).whereType<String>().toList()
            : const [],
      );
}

/// A top-level `invites/{CODE}` document. This exists so that a prospective
/// member can resolve a code to a household *without* being able to read,
/// query or enumerate the `households` collection. Rules permit `get` on an
/// exact code and never `list`.
class Invite {
  const Invite({
    required this.code,
    required this.householdId,
    required this.householdName,
    required this.createdBy,
    required this.createdAt,
  });

  final String code;
  final String householdId;
  final String householdName;
  final String createdBy;
  final int createdAt;

  factory Invite.fromMap(Map<String, dynamic> data) => Invite(
        code: _asString(data['code']),
        householdId: _asString(data['householdId']),
        householdName: _asString(data['householdName']),
        createdBy: _asString(data['createdBy']),
        createdAt: _asInt(data['createdAt']),
      );

  Map<String, dynamic> toMap() => {
        'code': code,
        'householdId': householdId,
        'householdName': householdName,
        'createdBy': createdBy,
        'createdAt': createdAt,
      };
}
