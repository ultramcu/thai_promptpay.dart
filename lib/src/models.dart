/// The kind of PromptPay proxy a QR pays to.
enum PromptPayType {
  /// A Thai mobile number (encoded as `0066` + 9 national digits).
  mobile,

  /// A 13-digit Thai National ID / personal Tax ID.
  nationalId,

  /// A 15-digit e-Wallet ID.
  eWallet,
}

/// The recipient a PromptPay QR pays to: a [type] and its normalized [value].
///
/// [value] is the human-facing identifier:
/// - [PromptPayType.mobile] → the 10-digit local number, e.g. `'0812345678'`.
/// - [PromptPayType.nationalId] → the 13-digit ID.
/// - [PromptPayType.eWallet] → the 15-digit e-Wallet ID.
class PromptPayTarget {
  /// Creates a target of [type] holding [value].
  const PromptPayTarget(this.type, this.value);

  /// The proxy kind.
  final PromptPayType type;

  /// The normalized identifier (see the class doc for the form per [type]).
  final String value;

  @override
  bool operator ==(Object other) =>
      other is PromptPayTarget && other.type == type && other.value == value;

  @override
  int get hashCode => Object.hash(type, value);

  @override
  String toString() => 'PromptPayTarget(${type.name}, $value)';
}

/// Common supertype of a decoded PromptPay QR: either a personal
/// [PromptPayPayload] (EMVCo tag 29) or a [BillPaymentPayload] (tag 30).
///
/// Returned by `decodeAny`; `switch` over it exhaustively (it is `sealed`).
sealed class PromptPayQrPayload {
  /// Const supertype constructor.
  const PromptPayQrPayload();
}

/// A decoded PromptPay payload: who it pays ([target]), the optional amount in
/// integer satang ([amountSatang], 1 baht = 100 satang), and whether it was a
/// one-time dynamic QR ([isDynamic], EMVCo tag 01 == `12`).
class PromptPayPayload extends PromptPayQrPayload {
  /// Creates a decoded payload value.
  const PromptPayPayload({
    required this.target,
    this.amountSatang,
    this.isDynamic = false,
  });

  /// The recipient.
  final PromptPayTarget target;

  /// The amount in integer satang, or null when the QR carries no amount.
  final int? amountSatang;

  /// True when the QR is a one-time/dynamic QR (Point of Initiation == `12`).
  final bool isDynamic;

  @override
  bool operator ==(Object other) =>
      other is PromptPayPayload &&
      other.target == target &&
      other.amountSatang == amountSatang &&
      other.isDynamic == isDynamic;

  @override
  int get hashCode => Object.hash(target, amountSatang, isDynamic);

  @override
  String toString() =>
      'PromptPayPayload($target, amountSatang: $amountSatang, isDynamic: $isDynamic)';
}

/// A decoded PromptPay **Bill Payment** payload (EMVCo tag 30).
///
/// Carries the [billerId] (a 13- or 15-digit biller identifier), the required
/// [ref1] reference, an optional [ref2], the optional amount in integer satang
/// ([amountSatang], 1 baht = 100 satang) and whether it was a one-time/dynamic
/// QR ([isDynamic], EMVCo tag 01 == `12`).
class BillPaymentPayload extends PromptPayQrPayload {
  /// Creates a decoded bill-payment value.
  const BillPaymentPayload({
    required this.billerId,
    required this.ref1,
    this.ref2,
    this.amountSatang,
    this.isDynamic = false,
  });

  /// The biller identifier (13 or 15 digits).
  final String billerId;

  /// The primary reference (Ref1). Required, charset `[0-9A-Za-z]`, 1..20.
  final String ref1;

  /// The secondary reference (Ref2), or null when absent.
  final String? ref2;

  /// The amount in integer satang, or null when the QR carries no amount.
  final int? amountSatang;

  /// True when the QR is a one-time/dynamic QR (Point of Initiation == `12`).
  final bool isDynamic;

  @override
  bool operator ==(Object other) =>
      other is BillPaymentPayload &&
      other.billerId == billerId &&
      other.ref1 == ref1 &&
      other.ref2 == ref2 &&
      other.amountSatang == amountSatang &&
      other.isDynamic == isDynamic;

  @override
  int get hashCode =>
      Object.hash(billerId, ref1, ref2, amountSatang, isDynamic);

  @override
  String toString() =>
      'BillPaymentPayload(billerId: $billerId, ref1: $ref1, ref2: $ref2, '
      'amountSatang: $amountSatang, isDynamic: $isDynamic)';
}

/// Thrown when a PromptPay payload or input cannot be built or parsed.
///
/// Implements [FormatException] so callers that catch [FormatException] also
/// catch this.
class PromptPayException implements FormatException {
  /// Creates a [PromptPayException] with a [message] and optional [source]/[offset].
  const PromptPayException(this.message, [this.source, this.offset]);

  @override
  final String message;

  @override
  final dynamic source;

  @override
  final int? offset;

  @override
  String toString() {
    final src = source;
    if (src is String) return 'PromptPayException: $message ("$src")';
    return 'PromptPayException: $message';
  }
}
