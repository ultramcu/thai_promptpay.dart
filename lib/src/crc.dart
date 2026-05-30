/// CRC-16/CCITT-FALSE (polynomial 0x1021, init 0xFFFF, no reflection, xorout 0)
/// over the ASCII bytes of [data]. See SPEC.md. Used to compute and verify the
/// PromptPay tag-63 checksum.
///
/// Check value: `crc16ccitt('123456789') == 0x29B1`.
int crc16ccitt(String data) {
  var crc = 0xFFFF;
  for (final b in data.codeUnits) {
    crc ^= (b << 8) & 0xFFFF;
    for (var i = 0; i < 8; i++) {
      if ((crc & 0x8000) != 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      } else {
        crc = (crc << 1) & 0xFFFF;
      }
    }
  }
  return crc & 0xFFFF;
}
