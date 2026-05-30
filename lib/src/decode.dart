import 'crc.dart';
import 'models.dart';
import 'util.dart';

/// One parsed EMVCo TLV field.
class _Tlv {
  const _Tlv(this.tag, this.value);
  final String tag;
  final String value;
}

/// Walks an EMVCo TLV string from index 0 to its end, returning the fields in
/// order. Every slice is bounds-checked so malformed input throws a
/// [PromptPayException] (never a RangeError). [where] names the context for
/// error messages (e.g. the top level or tag 29).
List<_Tlv> _walkTlv(String s, String where) {
  final out = <_Tlv>[];
  var i = 0;
  final n = s.length;
  while (i < n) {
    // Need at least tag(2) + len(2) before the value.
    if (i + 4 > n) {
      throw PromptPayException(
        'thai_promptpay: truncated TLV header in $where',
        s,
        i,
      );
    }
    final tag = s.substring(i, i + 2);
    final lenStr = s.substring(i + 2, i + 4);
    if (!isAllDigits(tag) || !isAllDigits(lenStr)) {
      throw PromptPayException(
        'thai_promptpay: non-numeric TLV tag/length in $where',
        s,
        i,
      );
    }
    final len = int.parse(lenStr);
    final valStart = i + 4;
    final valEnd = valStart + len;
    if (valEnd > n) {
      throw PromptPayException(
        'thai_promptpay: TLV length overruns string in $where',
        s,
        i,
      );
    }
    final value = s.substring(valStart, valEnd);
    out.add(_Tlv(tag, value));
    i = valEnd;
  }
  return out;
}

/// Parses a PromptPay (EMVCo) QR payload string into a [PromptPayPayload],
/// verifying the CRC. Throws [PromptPayException] on a malformed payload or a
/// CRC mismatch. See SPEC.md.
PromptPayPayload decodePromptPay(String payload) {
  if (payload.length < 8) {
    throw PromptPayException('thai_promptpay: payload too short', payload);
  }

  // --- CRC verify -----------------------------------------------------------
  // The payload must end with '63' '04' <4 hex>. The CRC is computed over
  // everything up to and including the '6304' prefix.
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
  // The 4 trailing chars must be hex.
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
  final fields = _walkTlv(payload, 'payload');

  String? initMethod;
  String? merchant29;
  String? amountStr;
  var sawCrc = false;
  for (final f in fields) {
    switch (f.tag) {
      case tagInitMethod:
        initMethod = f.value;
        break;
      case tagMerchantPromptPay:
        if (merchant29 != null) {
          throw PromptPayException(
            'thai_promptpay: duplicate tag 29',
            payload,
          );
        }
        merchant29 = f.value;
        break;
      case tagAmount:
        amountStr = f.value;
        break;
      case tagCrc:
        sawCrc = true;
        break;
      default:
        // Other top-level tags (00/53/58/…) are accepted but unused.
        break;
    }
  }
  if (!sawCrc) {
    // Should not happen given the prefix check above, but be defensive: the
    // TLV walk must have landed exactly on the CRC field.
    throw PromptPayException(
      'thai_promptpay: misaligned TLV (CRC field not parsed cleanly)',
      payload,
    );
  }
  if (merchant29 == null) {
    throw PromptPayException(
      'thai_promptpay: missing PromptPay merchant tag 29',
      payload,
    );
  }

  // --- Tag 29 recurse -------------------------------------------------------
  final target = _decodeMerchant(merchant29, payload);

  // --- Amount ---------------------------------------------------------------
  final amountSatang =
      amountStr == null ? null : amountStringToSatang(amountStr);

  // --- isDynamic ------------------------------------------------------------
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

  return PromptPayPayload(
    target: target,
    amountSatang: amountSatang,
    isDynamic: isDynamic,
  );
}

/// Decodes a tag-29 nested TLV value into a [PromptPayTarget]. Validates the
/// AID and requires exactly one of mobile(01)/nationalId(02)/eWallet(03).
PromptPayTarget _decodeMerchant(String value, String source) {
  final subs = _walkTlv(value, 'tag 29');

  String? aid;
  PromptPayTarget? target;
  for (final s in subs) {
    switch (s.tag) {
      case subAid:
        aid = s.value;
        break;
      case subMobile:
        _requireSingleProxy(target, source);
        target = PromptPayTarget(PromptPayType.mobile, proxyToMobile(s.value));
        break;
      case subNationalId:
        _requireSingleProxy(target, source);
        final id = s.value;
        if (id.length != 13 || !isAllDigits(id)) {
          throw PromptPayException(
            'thai_promptpay: national ID must be 13 digits',
            id,
          );
        }
        target = PromptPayTarget(PromptPayType.nationalId, id);
        break;
      case subEWallet:
        _requireSingleProxy(target, source);
        final w = s.value;
        if (w.length != 15 || !isAllDigits(w)) {
          throw PromptPayException(
            'thai_promptpay: e-Wallet ID must be 15 digits',
            w,
          );
        }
        target = PromptPayTarget(PromptPayType.eWallet, w);
        break;
      default:
        // Unknown sub-tag — tolerate (forward compatibility).
        break;
    }
  }

  if (aid != kAid) {
    throw PromptPayException(
      'thai_promptpay: tag 29 AID mismatch (expected $kAid)',
      aid,
    );
  }
  if (target == null) {
    throw PromptPayException(
      'thai_promptpay: tag 29 has no proxy (01/02/03)',
      source,
    );
  }
  return target;
}

void _requireSingleProxy(PromptPayTarget? existing, String source) {
  if (existing != null) {
    throw PromptPayException(
      'thai_promptpay: tag 29 has more than one proxy (01/02/03)',
      source,
    );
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

/// Like [decodePromptPay] but returns null instead of throwing on bad input.
PromptPayPayload? tryDecodePromptPay(String payload) {
  try {
    return decodePromptPay(payload);
  } on FormatException {
    return null;
  }
}
