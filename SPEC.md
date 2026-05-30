# PromptPay / EMVCo QR payload spec (implementation reference)

PromptPay QR is an **EMVCo Merchant-Presented Mode** QR. The payload is a string
of **TLV** fields: each field is `Tag` (2 ASCII digits) + `Length` (2 ASCII
digits, the value's character count) + `Value`. Fields concatenate in ascending
tag order. The final field is a CRC over the whole string.

## Top-level fields (the ones we emit)

| Tag | Name | Value |
|-----|------|-------|
| `00` | Payload Format Indicator | `01` |
| `01` | Point of Initiation Method | `11` = static (no/!reusable amount), `12` = dynamic (one-time, used when an amount is present) |
| `29` | Merchant Account Information — PromptPay | nested TLV (see below) |
| `53` | Transaction Currency | `764` (THB, ISO 4217) |
| `54` | Transaction Amount | decimal string, e.g. `100.00` — **only when an amount is set** |
| `58` | Country Code | `TH` |
| `63` | CRC | 4 uppercase hex chars (see CRC below) |

Convention: include `01` = `12` when an amount is present, else `11`.

## Tag 29 — PromptPay merchant account (nested TLV)

| Sub-tag | Name | Value |
|---------|------|-------|
| `00` | Application ID (AID) | `A000000677010111` (16 chars) |
| `01` | Mobile number | `00` + `66` + the 9 national digits, e.g. `0066812345678` (13 chars) |
| `02` | National ID / Tax ID | the 13-digit number as-is |
| `03` | e-Wallet ID | the 15-digit e-Wallet number as-is |

Exactly **one** of `01` / `02` / `03` is present per QR.

### Proxy value formatting

- **Mobile**: take a Thai mobile number, strip non-digits and any `+66` / `66` /
  leading `0` country/trunk prefix down to the **9 national digits**, then emit
  `0066` + those 9 digits (total 13). e.g. `081-234-5678` → `0066812345678`.
  (thainum's `normalizeThaiPhone` gives `+66812345678`; drop the `+66` to get the
  9 digits, then prepend `0066`.)
- **National ID / Tax ID**: 13 digits, no formatting. Validate with thainum's
  `isValidThaiId` (13-digit MOD-11). Tax ID for a person == National ID.
- **e-Wallet**: 15 digits, as-is (length-validated only).

## Transaction Amount (tag 54)

Money is handled in **integer satang** (1 baht = 100 satang) to stay exact (no
`double`). When an amount is set, emit it as `"<baht>.<2-digit-satang>"`, e.g.
`10000` satang → `100.00`, `10050` → `100.50`, `50` → `0.50`. On decode, parse
the decimal back to integer satang (`100` → `10000`, `100.5` → `10050`).

## CRC — tag 63 (CRC-16/CCITT-FALSE)

- Algorithm: **CRC-16/CCITT-FALSE** — polynomial `0x1021`, initial value
  `0xFFFF`, **no** input/output reflection, xorout `0x0000`.
- Compute it over the **entire payload string including the CRC tag+length
  prefix `6304`** (i.e. build everything, append the literal `"6304"`, then run
  the CRC over that whole ASCII string).
- Emit the result as **4 uppercase hex digits**, zero-padded. The final payload
  ends with `6304` + those 4 hex chars.

Reference CRC-16/CCITT-FALSE (verify your impl against this independent one):

```
int crc16(String s) {
  var crc = 0xFFFF;
  for (final b in s.codeUnits) {
    crc ^= (b << 8) & 0xFFFF;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) & 0xFFFF : (crc << 1) & 0xFFFF;
    }
  }
  return crc & 0xFFFF;
}
```

(Known check value: CRC-16/CCITT-FALSE of the ASCII string `"123456789"` is
`0x29B1`.)

## Worked structure — mobile `0812345678`, no amount

```
00 02 01                                            Payload Format Indicator
01 02 11                                            Static
29 37 0016A000000677010111 0113 0066812345678       PromptPay: AID + mobile
53 03 764                                            THB
58 02 TH                                             Thailand
63 04 <CRC>                                          CRC over everything incl "6304"
```

Concatenated (before CRC):
`00020101021129370016A0000006770101110113006681234567 8` … `53037645802TH6304`
then append the 4-hex CRC. (Do NOT hard-code a CRC you have not computed with an
independent CRC-16/CCITT-FALSE implementation — derive/verify it.)

## Decode (reverse)

Walk the TLV: read tag(2) + len(2) + value(len), repeat. Recurse into tag `29`.
Then:
1. Verify the CRC: recompute CRC-16/CCITT-FALSE over everything up to and
   including `6304`, compare to the trailing 4 hex chars. Mismatch → throw.
2. Extract the proxy (29→01/02/03) → `PromptPayTarget`.
3. Extract amount (54) → integer satang (null if absent).
4. Round-trip guarantee: `decode(encode(x)) == x` and `encode(decode(p)) == p`
   for canonical inputs.

Malformed input (truncated TLV, bad length, unknown/duplicate proxy, bad CRC,
non-numeric where digits expected) throws `PromptPayException`
(implements `FormatException`); `tryDecode*` returns `null`.
