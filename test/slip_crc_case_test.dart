import 'package:thai_promptpay/thai_promptpay.dart';
import 'package:test/test.dart';

// Locks the asymmetric CRC case rule: bank slips accept either case, TrueMoney
// slips are case-sensitive (lowercase only). Vectors are promptparse-generated.
void main() {
  // Bank slip (SCB 014) with its canonical uppercase CRC '17DF'.
  const bankUpper =
      '004100060000010103014022000111222233344ABCD125102TH910417DF';

  group('bank slip CRC is case-insensitive', () {
    test('uppercase CRC decodes', () {
      expect(decodeSlip(bankUpper), isA<BankSlip>());
    });

    test('lowercase CRC also decodes (same result)', () {
      final lower = bankUpper.replaceRange(
          bankUpper.length - 4, bankUpper.length, '17df');
      final a = decodeSlip(bankUpper) as BankSlip;
      final b = decodeSlip(lower) as BankSlip;
      expect(b.sendingBankCode, a.sendingBankCode);
      expect(b.transRef, a.transRef);
    });
  });

  group('TrueMoney slip CRC is case-sensitive (lowercase only)', () {
    // promptparse generate.trueMoneySlipVerify output (CRC tag 91 lowercase).
    const tmLower =
        '00490002010102010203P2P0314TXID12345678900408310520269104f05e';

    test('lowercase CRC decodes to a TrueMoneySlip', () {
      final s = decodeSlip(tmLower);
      expect(s, isA<TrueMoneySlip>());
      expect((s as TrueMoneySlip).eventType, 'P2P');
    });

    test('uppercased CRC is rejected', () {
      final tmUpper =
          tmLower.replaceRange(tmLower.length - 4, tmLower.length, 'F05E');
      expect(tryDecodeSlip(tmUpper), isNull);
      expect(() => decodeSlip(tmUpper), throwsA(isA<FormatException>()));
    });
  });
}
