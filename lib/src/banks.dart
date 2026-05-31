/// Thai bank identification for Slip Verify Mini-QR decoding.
///
/// The 3-digit codes are the Bank of Thailand (BOT) sending-bank codes carried
/// in a bank slip's `00>01` field. Lookup is pure and offline.
library;

/// A Thai bank identified by its 3-digit BOT code, with English and Thai names.
class ThaiBank {
  /// Creates a bank entry.
  const ThaiBank(this.code, this.nameEn, this.nameTh);

  /// The 3-digit BOT bank code (e.g. `'014'`).
  final String code;

  /// The English bank name (e.g. `'Siam Commercial Bank'`).
  final String nameEn;

  /// The Thai bank name (may be empty for banks with no common Thai name).
  final String nameTh;

  @override
  bool operator ==(Object other) =>
      other is ThaiBank &&
      other.code == code &&
      other.nameEn == nameEn &&
      other.nameTh == nameTh;

  @override
  int get hashCode => Object.hash(code, nameEn, nameTh);

  @override
  String toString() => 'ThaiBank($code, $nameEn, $nameTh)';
}

/// All known BOT 3-digit sending-bank codes, keyed by code.
///
/// Source: Bank of Thailand bank codes, cross-referenced with the 2C2P
/// payout-bank-code table.
const Map<String, ThaiBank> _kThaiBanks = {
  '002': ThaiBank('002', 'Bangkok Bank', 'ธนาคารกรุงเทพ'),
  '004': ThaiBank('004', 'Kasikornbank', 'ธนาคารกสิกรไทย'),
  '006': ThaiBank('006', 'Krung Thai Bank', 'ธนาคารกรุงไทย'),
  '011': ThaiBank('011', 'TMBThanachart Bank (ttb)', 'ธนาคารทหารไทยธนชาต'),
  '014': ThaiBank('014', 'Siam Commercial Bank', 'ธนาคารไทยพาณิชย์'),
  '017': ThaiBank('017', 'Citibank', ''),
  '020': ThaiBank('020', 'Standard Chartered Bank (Thai)', ''),
  '022': ThaiBank('022', 'CIMB Thai Bank', 'ธนาคารซีไอเอ็มบีไทย'),
  '024': ThaiBank('024', 'United Overseas Bank (Thai)', 'ธนาคารยูโอบี'),
  '025': ThaiBank('025', 'Bank of Ayudhya (Krungsri)', 'ธนาคารกรุงศรีอยุธยา'),
  '030': ThaiBank('030', 'Government Savings Bank', 'ธนาคารออมสิน'),
  '031': ThaiBank('031', 'HSBC', ''),
  '033': ThaiBank('033', 'Government Housing Bank', 'ธนาคารอาคารสงเคราะห์'),
  '034': ThaiBank(
    '034',
    'Bank for Agriculture and Agricultural Cooperatives (BAAC)',
    'ธนาคารเพื่อการเกษตรและสหกรณ์การเกษตร',
  ),
  '035': ThaiBank(
    '035',
    'Export-Import Bank of Thailand (EXIM)',
    'ธนาคารเพื่อการส่งออกและนำเข้าแห่งประเทศไทย',
  ),
  '065': ThaiBank('065', 'Thanachart Bank', 'ธนาคารธนชาต'),
  '066': ThaiBank(
    '066',
    'Islamic Bank of Thailand',
    'ธนาคารอิสลามแห่งประเทศไทย',
  ),
  '067': ThaiBank('067', 'Tisco Bank', 'ธนาคารทิสโก้'),
  '069':
      ThaiBank('069', 'Kiatnakin Phatra Bank (KKP)', 'ธนาคารเกียรตินาคินภัทร'),
  '070': ThaiBank('070', 'ICBC (Thai)', ''),
  '071': ThaiBank('071', 'Thai Credit Bank', 'ธนาคารไทยเครดิต'),
  '073': ThaiBank(
    '073',
    'Land and Houses Bank (LH Bank)',
    'ธนาคารแลนด์ แอนด์ เฮ้าส์',
  ),
};

/// Returns the [ThaiBank] for a 3-digit BOT [code], or `null` if unknown.
///
/// Never throws; an unknown or malformed code simply yields `null`.
ThaiBank? thaiBankByCode(String code) => _kThaiBanks[code];
