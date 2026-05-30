import 'package:thainum/thainum.dart' as thainum;

import 'crc.dart';
import 'models.dart';
import 'util.dart';

/// Builds a PromptPay (EMVCo) QR payload string paying [target], optionally for
/// [amountSatang] (integer satang; null = no amount → static QR). See SPEC.md.
String encodePromptPay({required PromptPayTarget target, int? amountSatang}) {
  // Build the tag-29 nested TLV: AID, then exactly one proxy sub-field.
  final inner = StringBuffer()..write(field(subAid, kAid));
  switch (target.type) {
    case PromptPayType.mobile:
      // mobileToProxy validates a 10-digit Thai mobile (throws on bad input).
      inner.write(field(subMobile, mobileToProxy(target.value)));
    case PromptPayType.nationalId:
      final id = target.value;
      if (id.length != 13 || !isAllDigits(id) || !thainum.isValidThaiId(id)) {
        throw PromptPayException(
          'thai_promptpay: invalid 13-digit Thai National ID / Tax ID',
          id,
        );
      }
      inner.write(field(subNationalId, id));
    case PromptPayType.eWallet:
      final wallet = target.value;
      if (wallet.length != 15 || !isAllDigits(wallet)) {
        throw PromptPayException(
          'thai_promptpay: invalid 15-digit e-Wallet ID',
          wallet,
        );
      }
      inner.write(field(subEWallet, wallet));
  }

  final out = StringBuffer()
    ..write(field(tagFormat, '01'))
    ..write(field(tagInitMethod, amountSatang != null ? '12' : '11'))
    ..write(field(tagMerchantPromptPay, inner.toString()))
    ..write(field(tagCurrency, kCurrencyThb));
  if (amountSatang != null) {
    // satangToAmountString rejects negative amounts.
    out.write(field(tagAmount, satangToAmountString(amountSatang)));
  }
  out.write(field(tagCountry, kCountryTh));

  // Append the CRC tag+length prefix, CRC the whole string, append 4 hex chars.
  out.write('${tagCrc}04');
  final crc = crc16ccitt(out.toString());
  out.write(crc.toRadixString(16).toUpperCase().padLeft(4, '0'));
  return out.toString();
}

/// Convenience: PromptPay QR to a Thai mobile number (10-digit local form).
String promptPayMobile(String phone, {int? amountSatang}) => encodePromptPay(
      target: PromptPayTarget(PromptPayType.mobile, phone),
      amountSatang: amountSatang,
    );

/// Convenience: PromptPay QR to a 13-digit National ID / personal Tax ID.
String promptPayNationalId(String id, {int? amountSatang}) => encodePromptPay(
      target: PromptPayTarget(PromptPayType.nationalId, id),
      amountSatang: amountSatang,
    );

/// Convenience: PromptPay QR to a 15-digit e-Wallet ID.
String promptPayEWallet(String walletId, {int? amountSatang}) =>
    encodePromptPay(
      target: PromptPayTarget(PromptPayType.eWallet, walletId),
      amountSatang: amountSatang,
    );
