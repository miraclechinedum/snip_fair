/// The `test_funds` block of `GET /wallet` and `GET /stylist/earnings`.
///
/// Present only for an account enrolled in app testing; absent (or null) for
/// everyone else. Test funds are a separate ledger on the server: they are
/// never part of the real wallet balance or real earnings, can't be withdrawn,
/// transferred, paid out or used outside test bookings, and their entries are
/// never mixed into the real transaction history.
///
/// Parsed by hand (no code generation) and defensively: an unreadable block
/// yields `null` so the real wallet still renders.
class TestFunds {
  const TestFunds({
    required this.balance,
    required this.label,
    required this.description,
    this.currency = 'ZAR',
    this.entries = const [],
  });

  /// Server label, normally `TEST FUNDS — NOT WITHDRAWABLE`.
  static const defaultLabel = 'TEST FUNDS — NOT WITHDRAWABLE';

  final num balance;
  final String currency;
  final String label;
  final String description;
  final List<TestFundsEntry> entries;

  /// Always false: shown so the UI never offers a withdrawal for test funds.
  bool get withdrawable => false;

  static TestFunds? tryParse(dynamic json) {
    if (json is! Map) return null;
    final balance = _num(json['balance']);
    if (balance == null) return null;
    final label = json['label'];
    final description = json['description'];
    final rawEntries = json['entries'];
    return TestFunds(
      balance: balance,
      currency: json['currency'] is String ? json['currency'] as String : 'ZAR',
      label: label is String && label.trim().isNotEmpty ? label : defaultLabel,
      description: description is String ? description : '',
      entries: rawEntries is List
          ? rawEntries
              .map(TestFundsEntry.tryParse)
              .whereType<TestFundsEntry>()
              .toList(growable: false)
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'balance': balance,
        'currency': currency,
        'withdrawable': false,
        'label': label,
        'description': description,
        'entries': entries.map((e) => e.toJson()).toList(),
      };
}

class TestFundsEntry {
  const TestFundsEntry({
    required this.id,
    required this.type,
    required this.label,
    required this.amount,
    this.balanceAfter,
    this.reference,
    this.appointmentId,
    this.createdAt,
  });

  final int id;
  final String type;
  final String label;

  /// Signed: positive adds to the test balance, negative spends it.
  final num amount;
  final num? balanceAfter;
  final String? reference;
  final int? appointmentId;
  final DateTime? createdAt;

  static TestFundsEntry? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _num(json['id']);
    final amount = _num(json['amount']);
    if (id == null || amount == null) return null;
    final type = json['type'] is String ? json['type'] as String : '';
    final label = json['label'];
    final appointmentId = _num(json['appointment_id']);
    final reference = json['reference'];
    final createdAt = json['created_at'];
    return TestFundsEntry(
      id: id.toInt(),
      type: type,
      label: label is String && label.isNotEmpty ? label : 'Test entry',
      amount: amount,
      balanceAfter: _num(json['balance_after']),
      reference: reference is String ? reference : null,
      appointmentId: appointmentId?.toInt(),
      createdAt: createdAt is String ? DateTime.tryParse(createdAt) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'label': label,
        'amount': amount,
        'balance_after': balanceAfter,
        'reference': reference,
        'appointment_id': appointmentId,
        'created_at': createdAt?.toIso8601String(),
      };
}

num? _num(dynamic v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v);
  return null;
}
