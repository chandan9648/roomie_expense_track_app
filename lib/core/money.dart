/// Money helpers. Every amount in this app is an integer number of paise so
/// that sums and splits are exact; we only convert to rupees at the moment of
/// display.
library;

import 'package:intl/intl.dart';

const int maxAmountPaise = 1000000000; // ₹1,00,00,000 — a sane upper bound.

final NumberFormat _inr =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final NumberFormat _inrWhole =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

int _safe(num paise) => paise.isFinite ? paise.round() : 0;

/// "₹1,234.50" — always two decimals, never more.
String formatPaise(num paise) {
  final safe = _safe(paise);
  return _inr.format(safe / 100);
}

/// "₹1,235" for headline figures; drops decimals only when they are zero.
String formatPaiseCompact(num paise) {
  final safe = _safe(paise);
  return safe % 100 == 0 ? _inrWhole.format(safe / 100) : _inr.format(safe / 100);
}

class ParsedAmount {
  const ParsedAmount.ok(this.paise) : error = null;
  const ParsedAmount.error(this.error) : paise = 0;

  final int paise;
  final String? error;
  bool get ok => error == null;
}

final RegExp _amountPattern = RegExp(r'^\d*(\.\d{0,2})?$');

/// Parses a user-typed rupee amount into paise without going through binary
/// floating point for the fractional part, so "0.07" can never become 6 paise.
ParsedAmount parseAmountToPaise(String raw) {
  final value = raw.trim().replaceAll(RegExp(r'[₹,\s]'), '');
  if (value.isEmpty) return const ParsedAmount.error('Enter an amount.');
  if (!_amountPattern.hasMatch(value)) {
    return const ParsedAmount.error(
        'Use digits with up to 2 decimal places, e.g. 149.50');
  }

  final parts = value.split('.');
  final rupees = parts[0].isEmpty ? '0' : parts[0];
  final decimals = parts.length > 1 ? parts[1] : '';
  // BigInt keeps very long digit strings from overflowing before the check.
  final big = BigInt.parse(rupees) * BigInt.from(100) +
      BigInt.parse(decimals.padRight(2, '0'));

  if (big <= BigInt.zero) {
    return const ParsedAmount.error('Amount must be more than ₹0.');
  }
  if (big > BigInt.from(maxAmountPaise)) {
    return const ParsedAmount.error('That amount looks too large.');
  }
  return ParsedAmount.ok(big.toInt());
}

/// Paise back to an editable "10.50" string for form fields.
String paiseToInput(int paise) => (paise / 100).toStringAsFixed(2);
