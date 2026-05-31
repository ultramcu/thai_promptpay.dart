/// Offline decoder for the **Slip Verify Mini-QR** — the small QR printed on a
/// Thai bank or TrueMoney transfer slip used to *verify* a completed transfer.
///
/// This is a SEPARATE concept from a payable PromptPay/Bill QR: it is a
/// receipt-verification code, so it is modelled by its own [SlipData] type and
/// never produces a [PromptPayQrPayload].
///
/// The structure is EMVCo TLV with decimal 2-digit lengths:
///   - tag `00` = root template holding the slip data as nested TLV
///   - tag `51` = country (`TH`, bank slip only)
///   - tag `91` = CRC-16/CCITT-FALSE over everything up to and including `9104`
///
/// Spec verified against `maythiwat/promptparse` (MIT) and cross-checked with
/// SCB's "extracting data from mini QR" documentation. See NOTICE.md.
library;

import 'banks.dart';
import 'crc.dart';
import 'models.dart';
import 'util.dart';

/// Slip Verify Mini-QR top-level tags.
const String _slipTagRoot = '00';
const String _slipTagCountry = '51';
const String _slipTagCrc = '91';

/// Root (`00`) sub-tags.
const String _slipSubKind = '00';

/// Discriminator value for a bank slip (`00>00`).
const String _kindBank = '000001';

/// Discriminator value for a TrueMoney slip (`00>00`, paired with `00>01==01`).
const String _kindTrueMoneyOuter = '01';
const String _kindTrueMoneyInner = '01';

/// Common supertype of a decoded slip-verification QR: either a [BankSlip] or a
/// [TrueMoneySlip].
///
/// Returned by [decodeSlip]; `switch` over it exhaustively (it is `sealed`).
sealed class SlipData {
  /// Const supertype constructor.
  const SlipData();
}

/// A decoded **bank** Slip Verify Mini-QR.
///
/// Carries the BOT [sendingBankCode] (3 digits), the resolved [bank] (`null`
/// when the code is unknown — never throws), the bank's [transRef] transaction
/// reference, and the [countryCode] (`'TH'`).
class BankSlip extends SlipData {
  /// Creates a decoded bank slip.
  const BankSlip({
    required this.sendingBankCode,
    required this.bank,
    required this.transRef,
    required this.countryCode,
  });

  /// The 3-digit BOT sending-bank code (`00>01`).
  final String sendingBankCode;

  /// The resolved bank for [sendingBankCode], or `null` if the code is unknown.
  final ThaiBank? bank;

  /// The transaction reference (`00>02`).
  final String transRef;

  /// The country code (`51`), e.g. `'TH'`.
  final String countryCode;

  @override
  bool operator ==(Object other) =>
      other is BankSlip &&
      other.sendingBankCode == sendingBankCode &&
      other.bank == bank &&
      other.transRef == transRef &&
      other.countryCode == countryCode;

  @override
  int get hashCode => Object.hash(sendingBankCode, bank, transRef, countryCode);

  @override
  String toString() =>
      'BankSlip(sendingBankCode: $sendingBankCode, bank: $bank, '
      'transRef: $transRef, countryCode: $countryCode)';
}

/// A decoded **TrueMoney** Slip Verify Mini-QR.
///
/// Carries the [eventType] (e.g. `'P2P'`, `00>02`), the [transactionId]
/// (`00>03`) and the [date] in `DDMMYYYY` form (`00>04`).
class TrueMoneySlip extends SlipData {
  /// Creates a decoded TrueMoney slip.
  const TrueMoneySlip({
    required this.eventType,
    required this.transactionId,
    required this.date,
  });

  /// The event type, e.g. `'P2P'` (`00>02`).
  final String eventType;

  /// The transaction id (`00>03`).
  final String transactionId;

  /// The transaction date in `DDMMYYYY` form (`00>04`).
  final String date;

  @override
  bool operator ==(Object other) =>
      other is TrueMoneySlip &&
      other.eventType == eventType &&
      other.transactionId == transactionId &&
      other.date == date;

  @override
  int get hashCode => Object.hash(eventType, transactionId, date);

  @override
  String toString() => 'TrueMoneySlip(eventType: $eventType, '
      'transactionId: $transactionId, date: $date)';
}

/// Decodes a **Slip Verify Mini-QR** [payload] into [SlipData], verifying the
/// CRC. Throws [PromptPayException] (a [FormatException]) on a malformed
/// payload or CRC mismatch. Never throws on an unknown bank code (the bank is
/// resolved to `null`). This is an offline decoder — no network calls.
SlipData decodeSlip(String payload) {
  // --- Locate the CRC field --------------------------------------------------
  // The CRC field is '91' '04' <4 hex>; the CRC covers everything up to and
  // including the '9104' prefix. Locate the LAST '9104' so a '9104' that happens
  // to appear earlier inside a value is not mistaken for the CRC field.
  final crcTagPrefix = '$_slipTagCrc' '04';
  final crcPrefixStart = payload.lastIndexOf(crcTagPrefix);
  if (crcPrefixStart < 0) {
    throw PromptPayException(
      'thai_promptpay: slip payload has no CRC field (9104)',
      payload,
    );
  }
  final over = payload.substring(0, crcPrefixStart + 4); // incl. '9104'
  final given = payload.substring(crcPrefixStart + 4);
  if (given.length != 4 || !_isHex(given)) {
    throw PromptPayException(
      'thai_promptpay: slip CRC value must be 4 hex digits',
      payload,
    );
  }
  final computed = crc16ccitt(over) & 0xFFFF;
  final givenVal = int.parse(given, radix: 16);

  // --- Top-level TLV walk ----------------------------------------------------
  final fields = walkTlv(payload, 'slip');
  String? rootValue;
  String? countryCode;
  var sawCrc = false;
  for (final f in fields) {
    switch (f.tag) {
      case _slipTagRoot:
        if (rootValue != null) {
          throw PromptPayException(
            'thai_promptpay: duplicate slip root tag 00',
            payload,
          );
        }
        rootValue = f.value;
        break;
      case _slipTagCountry:
        countryCode = f.value;
        break;
      case _slipTagCrc:
        sawCrc = true;
        break;
      default:
        // Tolerate unknown top-level tags (forward compatibility).
        break;
    }
  }
  if (!sawCrc) {
    // The TLV walk must land exactly on the CRC field; otherwise the payload is
    // misaligned (e.g. a non-slip QR whose bytes happen to contain '9104').
    throw PromptPayException(
      'thai_promptpay: misaligned slip TLV (CRC field not parsed cleanly)',
      payload,
    );
  }
  if (rootValue == null) {
    throw PromptPayException(
      'thai_promptpay: slip has no root template (tag 00)',
      payload,
    );
  }

  // --- Root sub-fields -------------------------------------------------------
  final subs = walkTlv(rootValue, 'slip root');
  final byTag = <String, String>{};
  for (final s in subs) {
    // Keep the first occurrence of each sub-tag.
    byTag.putIfAbsent(s.tag, () => s.value);
  }
  final kind = byTag[_slipSubKind];
  if (kind == null) {
    throw PromptPayException(
      'thai_promptpay: slip root missing discriminator (00>00)',
      payload,
    );
  }

  // --- Dispatch on variant ---------------------------------------------------
  if (kind == _kindBank) {
    // Bank slip: CRC is compared case-INsensitively (uppercase).
    if (computed != givenVal) {
      throw PromptPayException(
        _crcMsg(given, computed),
        payload,
      );
    }
    final sendingBankCode = byTag['01'];
    final transRef = byTag['02'];
    if (sendingBankCode == null) {
      throw PromptPayException(
        'thai_promptpay: bank slip missing sending-bank code (00>01)',
        payload,
      );
    }
    if (transRef == null) {
      throw PromptPayException(
        'thai_promptpay: bank slip missing transRef (00>02)',
        payload,
      );
    }
    return BankSlip(
      sendingBankCode: sendingBankCode,
      bank: thaiBankByCode(sendingBankCode),
      transRef: transRef,
      countryCode: countryCode ?? kCountryTh,
    );
  }

  if (kind == _kindTrueMoneyOuter && byTag['01'] == _kindTrueMoneyInner) {
    // TrueMoney slip: CRC is case-SENSITIVE (lowercase as generated). We compare
    // the numeric value, then require the given case to match the generated
    // lowercase form.
    final wantLower = computed.toRadixString(16).padLeft(4, '0'); // lowercase
    final givenForCompare =
        payload.substring(crcPrefixStart + 4).padLeft(4, '0');
    if (computed != givenVal || givenForCompare != wantLower) {
      throw PromptPayException(
        _crcMsg(givenForCompare, computed),
        payload,
      );
    }
    final eventType = byTag['02'];
    final transactionId = byTag['03'];
    final date = byTag['04'];
    if (eventType == null || transactionId == null || date == null) {
      throw PromptPayException(
        'thai_promptpay: TrueMoney slip missing eventType/transactionId/date '
        '(00>02 / 00>03 / 00>04)',
        payload,
      );
    }
    return TrueMoneySlip(
      eventType: eventType,
      transactionId: transactionId,
      date: date,
    );
  }

  throw PromptPayException(
    'thai_promptpay: unrecognized slip variant (00>00 = "$kind")',
    payload,
  );
}

/// Like [decodeSlip] but returns `null` instead of throwing on bad input.
SlipData? tryDecodeSlip(String payload) {
  try {
    return decodeSlip(payload);
  } on FormatException {
    return null;
  }
}

String _crcMsg(String given, int computed) =>
    'thai_promptpay: slip CRC mismatch '
    '(have ${given.toUpperCase()}, want '
    '${computed.toRadixString(16).toUpperCase().padLeft(4, '0')})';

/// True iff [s] is non-empty and all hexadecimal digits (either case).
bool _isHex(String s) {
  if (s.isEmpty) return false;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    final isDigit = c >= 0x30 && c <= 0x39;
    final isUpper = c >= 0x41 && c <= 0x46; // A-F
    final isLower = c >= 0x61 && c <= 0x66; // a-f
    if (!isDigit && !isUpper && !isLower) return false;
  }
  return true;
}
