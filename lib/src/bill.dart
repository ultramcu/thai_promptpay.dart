import 'crc.dart';
import 'decode.dart';
import 'models.dart';
import 'util.dart';

/// Builds a PromptPay **Bill Payment** (EMVCo tag 30) QR payload string.
///
/// [billerId] must be 13 or 15 ASCII digits. [ref1] is required (charset
/// `[0-9A-Za-z]`, length 1..20); [ref2] is optional with the same rules.
/// [amountSatang] is optional integer satang (>= 0; null = static QR with no
/// amount). Throws [PromptPayException] on any invalid input.
///
/// Field order matches the community references (maythiwat/promptparse,
/// mrwan2546/promptparse-go): `00 01 30 53 58 [54] 63` — note the amount tag
/// `54` is appended **after** `58` for bill payment.
String encodeBillPayment({
  required String billerId,
  required String ref1,
  String? ref2,
  int? amountSatang,
}) {
  _validateBillerId(billerId);
  _validateRef(ref1, 'ref1', required: true);
  if (ref2 != null) {
    _validateRef(ref2, 'ref2', required: true);
  }

  // Build the tag-30 nested TLV: AID, billerId, ref1, [ref2].
  final inner = StringBuffer()
    ..write(field(subBillAid, kBillAid))
    ..write(field(subBillerId, billerId))
    ..write(field(subRef1, ref1));
  if (ref2 != null) {
    inner.write(field(subRef2, ref2));
  }

  final out = StringBuffer()
    ..write(field(tagFormat, '01'))
    ..write(field(tagInitMethod, amountSatang != null ? '12' : '11'))
    ..write(field(tagBillPayment, inner.toString()))
    ..write(field(tagCurrency, kCurrencyThb))
    ..write(field(tagCountry, kCountryTh));
  if (amountSatang != null) {
    // satangToAmountString rejects negative amounts.
    out.write(field(tagAmount, satangToAmountString(amountSatang)));
  }

  // Append the CRC tag+length prefix, CRC the whole string, append 4 hex chars.
  out.write('${tagCrc}04');
  final crc = crc16ccitt(out.toString());
  out.write(crc.toRadixString(16).toUpperCase().padLeft(4, '0'));
  return out.toString();
}

/// Parses a tag-30 Bill Payment payload (verifies CRC). Throws
/// [PromptPayException] on a malformed payload, CRC mismatch, or a non-bill
/// (e.g. tag-29 personal) payload. A tag-62 additional-data block, if present,
/// is tolerated and ignored.
BillPaymentPayload decodeBillPayment(String payload) {
  if (payload.length < 8) {
    throw PromptPayException('thai_promptpay: payload too short', payload);
  }

  // --- CRC verify -----------------------------------------------------------
  final n = payload.length;
  final crcPrefixStart = n - 8; // index of '6304'
  final crcPrefix = payload.substring(crcPrefixStart, crcPrefixStart + 4);
  if (crcPrefix != '$tagCrc' '04') {
    throw PromptPayException(
      'thai_promptpay: payload does not end with CRC field (6304)',
      payload,
    );
  }
  final given = payload.substring(n - 4);
  if (!_isHex4(given)) {
    throw PromptPayException(
      'thai_promptpay: CRC value is not 4 hex digits',
      payload,
    );
  }
  final over = payload.substring(0, n - 4); // everything incl. '6304'
  final computed = crc16ccitt(over) & 0xFFFF;
  final givenVal = int.parse(given, radix: 16);
  if (computed != givenVal) {
    throw PromptPayException(
      'thai_promptpay: CRC mismatch '
      '(have ${given.toUpperCase()}, want '
      '${computed.toRadixString(16).toUpperCase().padLeft(4, '0')})',
      payload,
    );
  }

  // --- Top-level TLV walk ---------------------------------------------------
  final fields = walkTlv(payload, 'payload');

  String? initMethod;
  String? bill30;
  String? amountStr;
  var sawCrc = false;
  for (final f in fields) {
    switch (f.tag) {
      case tagInitMethod:
        initMethod = f.value;
        break;
      case tagBillPayment:
        if (bill30 != null) {
          throw PromptPayException(
            'thai_promptpay: duplicate tag 30',
            payload,
          );
        }
        bill30 = f.value;
        break;
      case tagAmount:
        amountStr = f.value;
        break;
      case tagMerchantPromptPay:
        throw PromptPayException(
          'thai_promptpay: this is a personal PromptPay QR (tag 29); '
          'use decodePromptPay/decodeAny',
          payload,
        );
      case tagCrc:
        sawCrc = true;
        break;
      // tagAdditional (62) and any other top-level tags are tolerated/ignored.
      default:
        break;
    }
  }
  if (!sawCrc) {
    throw PromptPayException(
      'thai_promptpay: misaligned TLV (CRC field not parsed cleanly)',
      payload,
    );
  }
  if (bill30 == null) {
    throw PromptPayException(
      'thai_promptpay: missing Bill Payment tag 30',
      payload,
    );
  }

  // --- Tag 30 recurse -------------------------------------------------------
  final subs = walkTlv(bill30, 'tag 30');
  String? aid;
  String? billerId;
  String? ref1;
  String? ref2;
  for (final s in subs) {
    switch (s.tag) {
      case subBillAid:
        aid = s.value;
        break;
      case subBillerId:
        billerId = s.value;
        break;
      case subRef1:
        ref1 = s.value;
        break;
      case subRef2:
        ref2 = s.value;
        break;
      default:
        // Unknown sub-tag — tolerate (forward compatibility).
        break;
    }
  }

  if (aid != kBillAid) {
    throw PromptPayException(
      'thai_promptpay: tag 30 AID mismatch (expected $kBillAid)',
      aid,
    );
  }
  if (billerId == null) {
    throw PromptPayException(
      'thai_promptpay: tag 30 missing biller ID (01)',
      payload,
    );
  }
  _validateBillerId(billerId);
  if (ref1 == null) {
    throw PromptPayException(
      'thai_promptpay: tag 30 missing ref1 (02)',
      payload,
    );
  }
  _validateRef(ref1, 'ref1', required: true);
  if (ref2 != null) {
    _validateRef(ref2, 'ref2', required: true);
  }

  final amountSatang =
      amountStr == null ? null : amountStringToSatang(amountStr);

  final bool isDynamic;
  if (initMethod == null || initMethod == '11') {
    isDynamic = false;
  } else if (initMethod == '12') {
    isDynamic = true;
  } else {
    throw PromptPayException(
      'thai_promptpay: invalid Point of Initiation Method (tag 01)',
      initMethod,
    );
  }

  return BillPaymentPayload(
    billerId: billerId,
    ref1: ref1,
    ref2: ref2,
    amountSatang: amountSatang,
    isDynamic: isDynamic,
  );
}

/// Like [decodeBillPayment] but returns null instead of throwing on bad input.
BillPaymentPayload? tryDecodeBillPayment(String payload) {
  try {
    return decodeBillPayment(payload);
  } on FormatException {
    return null;
  }
}

/// Decodes ANY PromptPay QR — personal (tag 29) or bill payment (tag 30) —
/// returning the sealed [PromptPayQrPayload] union. Throws [PromptPayException]
/// if the payload is neither.
PromptPayQrPayload decodeAny(String payload) {
  // Verify + walk once to decide which kind this is, without double-throwing.
  if (payload.length < 8) {
    throw PromptPayException('thai_promptpay: payload too short', payload);
  }
  final fields = walkTlv(payload, 'payload');
  var sawBill = false;
  var sawPersonal = false;
  for (final f in fields) {
    if (f.tag == tagBillPayment) sawBill = true;
    if (f.tag == tagMerchantPromptPay) sawPersonal = true;
  }
  if (sawBill && !sawPersonal) {
    return decodeBillPayment(payload);
  }
  if (sawPersonal && !sawBill) {
    return decodePromptPay(payload);
  }
  if (sawBill && sawPersonal) {
    throw PromptPayException(
      'thai_promptpay: payload has both tag 29 and tag 30',
      payload,
    );
  }
  throw PromptPayException(
    'thai_promptpay: not a PromptPay QR (no tag 29 or tag 30)',
    payload,
  );
}

void _validateBillerId(String billerId) {
  if (!isAllDigits(billerId) ||
      (billerId.length != 13 && billerId.length != 15)) {
    throw PromptPayException(
      'thai_promptpay: biller ID must be 13 or 15 digits',
      billerId,
    );
  }
}

void _validateRef(String ref, String name, {required bool required}) {
  if (ref.isEmpty) {
    if (required) {
      throw PromptPayException('thai_promptpay: $name is required', ref);
    }
    return;
  }
  if (ref.length > 20) {
    throw PromptPayException(
      'thai_promptpay: $name must be 1..20 characters',
      ref,
    );
  }
  for (var i = 0; i < ref.length; i++) {
    final c = ref.codeUnitAt(i);
    final isDigit = c >= 0x30 && c <= 0x39;
    final isUpper = c >= 0x41 && c <= 0x5A;
    final isLower = c >= 0x61 && c <= 0x7A;
    if (!isDigit && !isUpper && !isLower) {
      throw PromptPayException(
        'thai_promptpay: $name must match [0-9A-Za-z]',
        ref,
      );
    }
  }
}

/// True iff [s] is exactly four hexadecimal digits (either case).
bool _isHex4(String s) {
  if (s.length != 4) return false;
  for (var i = 0; i < 4; i++) {
    final c = s.codeUnitAt(i);
    final isDigit = c >= 0x30 && c <= 0x39;
    final isUpper = c >= 0x41 && c <= 0x46; // A-F
    final isLower = c >= 0x61 && c <= 0x66; // a-f
    if (!isDigit && !isUpper && !isLower) return false;
  }
  return true;
}
