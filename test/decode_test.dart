// Blind Test B — DECODER tests for thai_promptpay.
//
// This file is an INDEPENDENT oracle derived solely from SPEC.md and
// lib/src/models.dart. It does NOT read or use the package's encoder. Reference
// payloads are hand-built here per the EMVCo TLV spec; a valid trailing CRC is
// attached using the package's `crc16ccitt` (anchored to the published check
// value 0x29B1), but the payload STRUCTURE is built by this file's own
// field-builder.

import 'package:test/test.dart';
import 'package:thai_promptpay/thai_promptpay.dart';

// ---------------------------------------------------------------------------
// Independent TLV field builder (per SPEC.md "Top-level fields" / "Tag 29").
// ---------------------------------------------------------------------------

/// Builds one TLV field: 2-digit tag + 2-digit length (value char count) + value.
String tlv(String tag, String value) {
  assert(tag.length == 2);
  final len = value.length.toString().padLeft(2, '0');
  assert(len.length == 2, 'value too long for 2-digit length: $value');
  return '$tag$len$value';
}

/// AID per SPEC tag 29 sub-tag 00.
const _aid = 'A000000677010111';

/// Builds the nested tag-29 value for a mobile proxy.
/// SPEC: sub-tag 01 = `0066` + 9 national digits (13 chars total).
String mobileTag29(String nineDigits) {
  assert(nineDigits.length == 9);
  return tlv('00', _aid) + tlv('01', '0066$nineDigits');
}

/// Builds the nested tag-29 value for a National ID proxy (sub-tag 02).
String nationalIdTag29(String id13) {
  assert(id13.length == 13);
  return tlv('00', _aid) + tlv('02', id13);
}

/// Builds the nested tag-29 value for an e-Wallet proxy (sub-tag 03).
String eWalletTag29(String ew15) {
  assert(ew15.length == 15);
  return tlv('00', _aid) + tlv('03', ew15);
}

/// Independent CRC-16/CCITT-FALSE (copied verbatim from SPEC.md reference).
/// Used to cross-check the package's crc16ccitt before we rely on it.
int refCrc16(String s) {
  var crc = 0xFFFF;
  for (final b in s.codeUnits) {
    crc ^= (b << 8) & 0xFFFF;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x8000) != 0
          ? ((crc << 1) ^ 0x1021) & 0xFFFF
          : (crc << 1) & 0xFFFF;
    }
  }
  return crc & 0xFFFF;
}

/// Assembles a full payload from a body (everything between PFI and the CRC
/// field, INCLUDING tags 00/01/29/53/54/58 as supplied) and appends a valid
/// CRC. `body` must already be the ordered concatenation of all non-CRC fields.
String withCrc(String body) {
  final preCrc = '${body}6304';
  final crc = refCrc16(preCrc); // independent oracle CRC
  return '$preCrc${crc.toRadixString(16).toUpperCase().padLeft(4, '0')}';
}

/// Convenience: build a complete top-level payload.
String buildPayload({
  required String tag29,
  String? amount, // decimal string for tag 54, or null
}) {
  final isDynamic = amount != null;
  final sb = StringBuffer();
  sb.write(tlv('00', '01')); // Payload Format Indicator
  sb.write(tlv('01', isDynamic ? '12' : '11')); // Point of Initiation
  sb.write(tlv('29', tag29)); // Merchant Account Info
  sb.write(tlv('53', '764')); // Currency THB
  if (amount != null) sb.write(tlv('54', amount)); // Amount
  sb.write(tlv('58', 'TH')); // Country
  return withCrc(sb.toString());
}

void main() {
  // -----------------------------------------------------------------------
  // CRC sanity: the package CRC must match the spec's published check value
  // and our independent reference, otherwise the oracle is unsound.
  // -----------------------------------------------------------------------
  group('crc16ccitt anchor', () {
    test('package CRC matches published check value 0x29B1', () {
      expect(crc16ccitt('123456789'), 0x29B1);
    });

    test('package CRC matches independent reference impl', () {
      for (final s in ['', 'A', 'TH6304', '00020101', 'hello world']) {
        expect(crc16ccitt(s), refCrc16(s), reason: 'mismatch on "$s"');
      }
    });
  });

  // -----------------------------------------------------------------------
  // 1. Hand-built valid reference payloads.
  // -----------------------------------------------------------------------
  group('valid payloads decode to expected structured fields', () {
    test('mobile 0812345678, no amount → static, no amount', () {
      final p = buildPayload(tag29: mobileTag29('812345678'));
      final out = decodePromptPay(p);
      expect(
        out.target,
        const PromptPayTarget(PromptPayType.mobile, '0812345678'),
      );
      expect(out.amountSatang, isNull);
      expect(out.isDynamic, isFalse);

      // tryDecode parity
      final t = tryDecodePromptPay(p);
      expect(t, isNotNull);
      expect(
          t!.target, const PromptPayTarget(PromptPayType.mobile, '0812345678'));
    });

    test('mobile with tag 01==12 and tag 54==100.00 → dynamic, 10000 satang',
        () {
      final p = buildPayload(tag29: mobileTag29('812345678'), amount: '100.00');
      final out = decodePromptPay(p);
      expect(
        out.target,
        const PromptPayTarget(PromptPayType.mobile, '0812345678'),
      );
      expect(out.amountSatang, 10000);
      expect(out.isDynamic, isTrue);
    });

    test('valid 13-digit National ID → PromptPayType.nationalId', () {
      // 1101002011008 — MOD-11 check digit computed independently.
      const id = '1101002011008';
      final p = buildPayload(tag29: nationalIdTag29(id));
      final out = decodePromptPay(p);
      expect(out.target.type, PromptPayType.nationalId);
      expect(out.target.value, id);
      expect(out.amountSatang, isNull);
      expect(out.isDynamic, isFalse);
    });

    test('15-digit e-Wallet → PromptPayType.eWallet', () {
      const ew = '004999000012345';
      final p = buildPayload(tag29: eWalletTag29(ew));
      final out = decodePromptPay(p);
      expect(out.target.type, PromptPayType.eWallet);
      expect(out.target.value, ew);
    });
  });

  // -----------------------------------------------------------------------
  // 2. CRC enforcement.
  // -----------------------------------------------------------------------
  group('CRC enforcement', () {
    test('flipping one CRC hex char → decode throws, tryDecode null', () {
      final p = buildPayload(tag29: mobileTag29('812345678'));
      // Flip the final hex char.
      final last = p[p.length - 1];
      final flipped = last == '0' ? '1' : '0';
      final bad = p.substring(0, p.length - 1) + flipped;
      expect(bad, isNot(equals(p)));

      expect(() => decodePromptPay(bad), throwsA(isA<PromptPayException>()));
      expect(tryDecodePromptPay(bad), isNull);
    });
  });

  // -----------------------------------------------------------------------
  // 3. Malformed inputs throw PromptPayException (which is FormatException),
  //    NOT RangeError; tryDecode returns null.
  // -----------------------------------------------------------------------
  group('malformed inputs', () {
    void expectMalformed(String label, String input) {
      test('$label → throws PromptPayException/FormatException', () {
        expect(
          () => decodePromptPay(input),
          allOf(
            throwsA(isA<PromptPayException>()),
            throwsA(isA<FormatException>()),
          ),
          reason: label,
        );
        // Must not be a RangeError.
        expect(() => decodePromptPay(input), throwsA(isNot(isA<RangeError>())));
        expect(tryDecodePromptPay(input), isNull, reason: '$label tryDecode');
      });
    }

    expectMalformed('empty string', '');

    // Truncated TLV: length field says 37 but value is shorter / overruns.
    expectMalformed(
      'truncated TLV (length overruns)',
      // tag 00 len 02 value 01, then tag 29 len 37 but only a few chars follow
      '000201${'2937' '0016A0'}',
    );

    // Non-numeric length field.
    expectMalformed(
      'non-numeric length field',
      '00XX01', // tag 00, length "XX" not digits
    );

    // tag-29 with no proxy sub-field (only AID, sub-tag 00 present).
    expectMalformed(
      'tag-29 with no proxy sub-field',
      buildPayload(tag29: tlv('00', _aid)),
    );

    // tag-29 with two proxies (01 and 02 both present).
    expectMalformed(
      'tag-29 with two proxies',
      buildPayload(
        tag29: tlv('00', _aid) +
            tlv('01', '0066812345678') +
            tlv('02', '1101002011008'),
      ),
    );

    // Totally non-PromptPay string.
    expectMalformed('totally non-PromptPay string', 'not a qr at all!!!');

    // CRC-valid but otherwise junk single field with no proxy / no tag 29.
    expectMalformed(
      'valid TLV but missing tag 29 entirely',
      withCrc(tlv('00', '01') + tlv('53', '764') + tlv('58', 'TH')),
    );
  });

  // -----------------------------------------------------------------------
  // 4. Round-trip via decode of an independently-built payload.
  // -----------------------------------------------------------------------
  group('decode of independently-built payloads (structured assertions)', () {
    test('mobile + amount round-trips structurally', () {
      final p = buildPayload(tag29: mobileTag29('812345678'), amount: '250.75');
      final out = decodePromptPay(p);
      expect(out, isA<PromptPayPayload>());
      expect(out.target.type, PromptPayType.mobile);
      expect(out.target.value, '0812345678');
      expect(out.amountSatang, 25075);
      expect(out.isDynamic, isTrue);
    });

    test('nationalId static round-trips structurally', () {
      const id = '1101002011008';
      final p = buildPayload(tag29: nationalIdTag29(id));
      final out = decodePromptPay(p);
      expect(
        out,
        equals(const PromptPayPayload(
          target: PromptPayTarget(PromptPayType.nationalId, '1101002011008'),
          amountSatang: null,
          isDynamic: false,
        )),
      );
    });
  });

  // -----------------------------------------------------------------------
  // 5. Amount parse edges.
  // -----------------------------------------------------------------------
  group('amount parse edges', () {
    final cases = <String, int>{
      '0.50': 50,
      '100': 10000,
      '100.5': 10050,
      '100.00': 10000,
      '100.50': 10050,
    };
    cases.forEach((amountStr, satang) {
      test('tag 54 "$amountStr" → $satang satang', () {
        final p =
            buildPayload(tag29: mobileTag29('812345678'), amount: amountStr);
        final out = decodePromptPay(p);
        expect(out.amountSatang, satang);
        expect(out.isDynamic, isTrue);
      });
    });
  });
}
