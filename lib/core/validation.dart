/// Input validation shared by the forms and mirrored in `firestore.rules`, so a
/// hand-crafted write is rejected by the server even if it never touches the UI.
library;

import 'dates.dart';

class Limits {
  static const int description = 80;
  static const int notes = 200;
  static const int householdName = 60;
  static const int memberName = 80;
}

/// Nothing in a household budget predates the app; guards against typo'd years.
const String _earliestDate = '2020-01-01';

class Validated<T> {
  const Validated.ok(T this.value) : error = null;
  const Validated.error(String this.error) : value = null;

  final T? value;
  final String? error;
  bool get ok => error == null;
}

String collapseWhitespace(String raw) =>
    raw.trim().replaceAll(RegExp(r'\s+'), ' ');

Validated<String> validateDescription(String raw) {
  final value = collapseWhitespace(raw);
  if (value.isEmpty) return const Validated.error('Enter what was bought.');
  if (value.length > Limits.description) {
    return const Validated.error(
        'Keep the item under ${Limits.description} characters.');
  }
  return Validated.ok(value);
}

Validated<String> validateNotes(String raw) {
  final value = raw.trim();
  if (value.length > Limits.notes) {
    return const Validated.error('Keep notes under ${Limits.notes} characters.');
  }
  return Validated.ok(value);
}

Validated<String> validateHouseholdName(String raw) {
  final value = collapseWhitespace(raw);
  if (value.isEmpty) return const Validated.error('Give your flat a name.');
  if (value.length > Limits.householdName) {
    return const Validated.error(
        'Keep the name under ${Limits.householdName} characters.');
  }
  return Validated.ok(value);
}

/// Accepts a real calendar day that is not in the future. Tomorrow is allowed
/// so a roommate in a different timezone can still log today's purchase.
Validated<String> validateExpenseDate(String raw, [DateTime? now]) {
  final value = raw.trim();
  if (!isValidDateISO(value)) return const Validated.error('Pick a valid date.');
  if (value.compareTo(_earliestDate) < 0) {
    return const Validated.error('That date is too far in the past.');
  }
  final n = now ?? DateTime.now();
  final limit = todayISO(DateTime(n.year, n.month, n.day + 1));
  if (value.compareTo(limit) > 0) {
    return const Validated.error('You cannot log an expense in the future.');
  }
  return Validated.ok(value);
}

/// Trims a Google display name down to something that fits the rules.
String safeMemberName(String? raw, [String fallback = 'Roommate']) {
  final value = collapseWhitespace(raw ?? '');
  if (value.isEmpty) return fallback;
  return value.length > Limits.memberName
      ? value.substring(0, Limits.memberName)
      : value;
}
