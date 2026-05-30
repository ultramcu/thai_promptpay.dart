// Shared low-level helpers + EMVCo/PromptPay constants. Used by both the encoder
// and decoder so the two stay consistent (round-trip safe). Pure; the only
// dependency is thainum (mobile normalization).
import 'package:thainum/thainum.dart' as thainum;

import 'models.dart';

// EMVCo / PromptPay constants.
const String kAid = 'A000000677010111'; // PromptPay Application ID (tag 29-00)
const String kCurrencyThb = '764'; // ISO 4217 THB
const String kCountryTh = 'TH';

// Top-level tags.
const String tagFormat = '00';
const String tagInitMethod = '01';
const String tagMerchantPromptPay = '29';
const String tagCurrency = '53';
const String tagAmount = '54';
const String tagCountry = '58';
const String tagCrc = '63';

// Tag 29 sub-tags.
const String subAid = '00';
const String subMobile = '01';
const String subNationalId = '02';
const String subEWallet = '03';

/// True iff [s] is non-empty and all ASCII digits.
bool isAllDigits(String s) {
  if (s.isEmpty) return false;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c < 0x30 || c > 0x39) return false;
  }
  return true;
}

/// Emits one EMVCo TLV field: [tag] + 2-digit length + [value]. Throws if the
/// value is longer than 99 characters (EMVCo length is two digits).
String field(String tag, String value) {
  final len = value.length;
  if (len > 99) {
    throw PromptPayException(
        'thai_promptpay: field value too long for tag $tag');
  }
  return '$tag${len.toString().padLeft(2, '0')}$value';
}

/// Strips a Thai mobile number to its 9 national digits (drops `+66`/`66`/
/// leading `0`/separators), then returns the PromptPay proxy `0066` + 9 digits
/// (13 chars). Uses thainum's [thainum.normalizeThaiPhone] to validate/normalize.
/// Throws [PromptPayException] if it is not a valid 10-digit Thai mobile.
String mobileToProxy(String phone) {
  String e164;
  try {
    e164 = thainum.normalizeThaiPhone(phone); // e.g. '+66812345678'
  } on FormatException catch (e) {
    throw PromptPayException(
        'thai_promptpay: invalid mobile number', phone, e.offset);
  }
  // normalizeThaiPhone yields '+66' + national digits; take the national digits.
  final national =
      e164.startsWith('+66') ? e164.substring(3) : e164.replaceAll('+', '');
  if (national.length != 9 || !isAllDigits(national)) {
    throw PromptPayException(
        'thai_promptpay: not a 10-digit Thai mobile', phone);
  }
  return '0066$national';
}

/// Inverse of [mobileToProxy]: a `0066`+9-digit proxy → the 10-digit local
/// number `0` + 9 digits. Throws on a malformed proxy.
String proxyToMobile(String proxy) {
  if (proxy.length == 13 && proxy.startsWith('0066') && isAllDigits(proxy)) {
    return '0${proxy.substring(4)}';
  }
  throw PromptPayException('thai_promptpay: malformed mobile proxy', proxy);
}

/// Formats an integer satang amount as the EMVCo amount string `'<baht>.<ss>'`
/// (always two fractional digits): 10000 → '100.00', 10050 → '100.50',
/// 50 → '0.50'. Negative amounts are rejected.
String satangToAmountString(int satang) {
  if (satang < 0) {
    throw PromptPayException(
        'thai_promptpay: amount cannot be negative', '$satang');
  }
  final baht = satang ~/ 100;
  final cents = satang % 100;
  return '$baht.${cents.toString().padLeft(2, '0')}';
}

/// Parses an EMVCo amount string (e.g. '100', '100.5', '100.50') into integer
/// satang. Throws [PromptPayException] on a malformed amount.
int amountStringToSatang(String amount) {
  final dot = amount.indexOf('.');
  final intPart = dot < 0 ? amount : amount.substring(0, dot);
  var frac = dot < 0 ? '' : amount.substring(dot + 1);
  if (intPart.isEmpty || !isAllDigits(intPart)) {
    throw PromptPayException('thai_promptpay: malformed amount', amount);
  }
  if (frac.isEmpty) {
    frac = '00';
  } else {
    if (!isAllDigits(frac)) {
      throw PromptPayException('thai_promptpay: malformed amount', amount);
    }
    if (frac.length == 1) frac = '${frac}0';
    if (frac.length > 2) {
      throw PromptPayException(
          'thai_promptpay: amount finer than satang', amount);
    }
  }
  return int.parse(intPart) * 100 + int.parse(frac);
}
