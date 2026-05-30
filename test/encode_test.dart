// Blind ENCODER tests for package:thai_promptpay.
//
// These tests are written WITHOUT reading lib/src/encode.dart or
// lib/src/crc.dart. The expected payloads are hand-assembled from SPEC.md using
// an INDEPENDENT TLV field-builder (`_tlv`) and an INDEPENDENT CRC-16/CCITT-FALSE
// (`_crc16`) defined locally in this file. The point is to catch a structural /
// CRC bug, not to rubber-stamp the implementation.

import 'package:test/test.dart';
import 'package:thai_promptpay/thai_promptpay.dart';

// ---------------------------------------------------------------------------
// Independent oracle (derived only from SPEC.md, not from the package source).
// ---------------------------------------------------------------------------

/// CRC-16/CCITT-FALSE: poly 0x1021, init 0xFFFF, no reflection, xorout 0x0000.
int _crc16(String s) {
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

/// Build one TLV field: Tag(2) + Length(2, value char count) + Value.
String _tlv(String tag, String value) {
  final len = value.length.toString().padLeft(2, '0');
  return '$tag$len$value';
}

/// Append the CRC over the whole string including the literal `6304` prefix.
String _withCrc(String body) {
  final pre = '${body}6304';
  final hex = _crc16(pre).toRadixString(16).toUpperCase().padLeft(4, '0');
  return pre + hex;
}

const _aid = 'A000000677010111';

/// Hand-assemble a full expected PromptPay payload from parts.
String _expected({
  required String tag29Inner, // the value of tag 29 (AID + proxy sub-TLV)
  String? amount, // formatted amount string for tag 54, or null
}) {
  final poi = amount == null ? '11' : '12';
  var body = _tlv('00', '01') + _tlv('01', poi) + _tlv('29', tag29Inner);
  body += _tlv('53', '764');
  if (amount != null) body += _tlv('54', amount);
  body += _tlv('58', 'TH');
  return _withCrc(body);
}

String _mobileInner(String nineDigits) =>
    _tlv('00', _aid) + _tlv('01', '0066$nineDigits');
String _nidInner(String id) => _tlv('00', _aid) + _tlv('02', id);
String _ewInner(String id) => _tlv('00', _aid) + _tlv('03', id);

/// Independent thainum-style 13-digit Thai ID MOD-11 check, for picking a valid ID.
bool _validThaiId(String id) {
  if (!RegExp(r'^\d{13}$').hasMatch(id)) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    sum += int.parse(id[i]) * (13 - i);
  }
  final check = (11 - (sum % 11)) % 10;
  return check == int.parse(id[12]);
}

void main() {
  group('crc16ccitt anchor', () {
    test('published check value 0x29B1 for "123456789"', () {
      expect(crc16ccitt('123456789'), 0x29B1);
    });

    test('agrees with independent CRC-16/CCITT-FALSE on several strings', () {
      for (final s in <String>[
        '',
        'A',
        '123456789',
        '00020101',
        'HELLO WORLD',
        '6304',
        '00020101021129370016A0000006770101110113006681234567853037645802TH6304',
      ]) {
        expect(crc16ccitt(s), _crc16(s), reason: 'CRC mismatch for "$s"');
      }
    });
  });

  group('mobile encoding (hand-assembled oracle)', () {
    // SPEC worked example prefix (no amount):
    //   00020101021129370016A000000677010111011300668123456785...TH6304
    // 9 national digits of 0812345678 = 812345678.
    final expectedNoAmount = _expected(tag29Inner: _mobileInner('812345678'));

    test('matches SPEC worked-structure prefix (incl. tag 29)', () {
      // Independent check that our oracle reproduces the SPEC's documented prefix.
      expect(
        expectedNoAmount.startsWith(
          '00020101021129370016A000000677010111011300668123456785',
        ),
        isTrue,
        reason: 'oracle prefix: $expectedNoAmount',
      );
      // Full structure ends with country code + CRC tag.
      expect(expectedNoAmount.contains('5802TH6304'), isTrue);
      expect(expectedNoAmount.length, 4 + expectedNoAmount.length - 4);
    });

    test('promptPayMobile("0812345678") == hand-built payload', () {
      expect(promptPayMobile('0812345678'), expectedNoAmount);
    });

    test('accepts formatted input 081-234-5678', () {
      expect(promptPayMobile('081-234-5678'), expectedNoAmount);
    });

    test('via encodePromptPay with explicit target', () {
      final t = PromptPayTarget(PromptPayType.mobile, '0812345678');
      expect(encodePromptPay(target: t), expectedNoAmount);
    });

    test('with amount 10000 satang → 01==12, tag 54==100.00', () {
      final expected = _expected(
        tag29Inner: _mobileInner('812345678'),
        amount: '100.00',
      );
      expect(promptPayMobile('0812345678', amountSatang: 10000), expected);
      // Structural sanity: dynamic POI and amount tag present.
      expect(expected.startsWith('000201010212'), isTrue);
      expect(expected.contains('5406100.00'), isTrue);
    });
  });

  group('National ID encoding', () {
    const nid = '1101700230708';

    test('chosen National ID passes MOD-11 (independent check)', () {
      expect(_validThaiId(nid), isTrue);
    });

    test('promptPayNationalId → tag 29 sub-tag 02', () {
      final expected = _expected(tag29Inner: _nidInner(nid));
      expect(promptPayNationalId(nid), expected);
      // sub-tag 02 with length 13 carrying the id.
      expect(expected.contains('0213$nid'), isTrue);
    });

    test('with amount 5000 satang → 50.00, dynamic', () {
      final expected = _expected(tag29Inner: _nidInner(nid), amount: '50.00');
      expect(promptPayNationalId(nid, amountSatang: 5000), expected);
    });
  });

  group('e-Wallet encoding', () {
    const ew = '004999000000001'; // 15 digits

    test('promptPayEWallet → tag 29 sub-tag 03', () {
      final expected = _expected(tag29Inner: _ewInner(ew));
      expect(promptPayEWallet(ew), expected);
      expect(expected.contains('0315$ew'), isTrue);
    });
  });

  group('amount formatting edges', () {
    test('50 satang → 0.50', () {
      final expected = _expected(
        tag29Inner: _mobileInner('812345678'),
        amount: '0.50',
      );
      expect(promptPayMobile('0812345678', amountSatang: 50), expected);
      expect(expected.contains('54040.50'), isTrue);
    });

    test('10050 satang → 100.50', () {
      final expected = _expected(
        tag29Inner: _mobileInner('812345678'),
        amount: '100.50',
      );
      expect(promptPayMobile('0812345678', amountSatang: 10050), expected);
      expect(expected.contains('5406100.50'), isTrue);
    });

    test('10000 satang → 100.00 (trailing zeros kept)', () {
      final expected = _expected(
        tag29Inner: _mobileInner('812345678'),
        amount: '100.00',
      );
      expect(promptPayMobile('0812345678', amountSatang: 10000), expected);
    });
  });

  group('validation throws PromptPayException (a FormatException)', () {
    test('too-short mobile "123"', () {
      expect(
        () => promptPayMobile('123'),
        throwsA(isA<PromptPayException>()
            .having((e) => e, 'is FormatException', isA<FormatException>())),
      );
    });

    test('garbage mobile', () {
      expect(() => promptPayMobile('not-a-phone'),
          throwsA(isA<PromptPayException>()));
    });

    test('National ID failing MOD-11', () {
      // 1101700230709 = valid id with last digit perturbed → bad checksum.
      expect(_validThaiId('1101700230709'), isFalse);
      expect(() => promptPayNationalId('1101700230709'),
          throwsA(isA<PromptPayException>()));
    });

    test('National ID wrong length', () {
      expect(() => promptPayNationalId('110170023070'),
          throwsA(isA<PromptPayException>()));
    });

    test('e-Wallet not 15 digits', () {
      expect(
          () => promptPayEWallet('12345'), throwsA(isA<PromptPayException>()));
      expect(
          () => promptPayEWallet('0049990000000012'), // 16 digits
          throwsA(isA<PromptPayException>()));
    });

    test('negative amountSatang', () {
      expect(() => promptPayMobile('0812345678', amountSatang: -1),
          throwsA(isA<PromptPayException>()));
    });

    test('PromptPayException is a FormatException', () {
      const e = PromptPayException('x');
      expect(e, isA<FormatException>());
    });
  });
}
