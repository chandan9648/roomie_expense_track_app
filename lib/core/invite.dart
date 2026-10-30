/// Invite codes are join credentials: knowing one is enough to get into a
/// household, so they are generated with `Random.secure()` rather than a
/// predictable generator.
///
/// The alphabet drops the characters people mistype when reading a code aloud
/// (0/O, 1/I/L, U/V). Combined with rules that permit `get` on an exact code
/// but never `list`, guessing a code is not a practical attack. Codes can also
/// be rotated by an admin, which immediately invalidates the old one.
library;

import 'dart:math';

const String _alphabet = '23456789ABCDEFGHJKMNPQRSTWXYZ';
const int inviteCodeLength = 10;

String generateInviteCode([Random? random]) {
  final rng = random ?? Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < inviteCodeLength; i++) {
    final byte = rng.nextInt(256);
    buffer.write(_alphabet[byte % _alphabet.length]);
  }
  return buffer.toString();
}

/// Normalises what the user typed: trims, upper-cases, strips spaces and dashes.
String normaliseInviteCode(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

bool isPlausibleInviteCode(String raw) {
  final code = normaliseInviteCode(raw);
  // Older households created by the starter had 6-character codes, so anything
  // from 6 to 10 valid characters is accepted at the input layer.
  return code.length >= 6 &&
      code.length <= inviteCodeLength &&
      RegExp(r'^[A-Z0-9]+$').hasMatch(code);
}

/// "ABCD234XYZ" -> "ABCD-234X-YZ", easier to read out to a roommate.
String formatInviteCode(String code) =>
    code.replaceAllMapped(RegExp(r'(.{4})(?=.)'), (m) => '${m[1]}-');
