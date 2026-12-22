// The K standard library: `encoding.bech32`: BIP-173 Bech32 and BIP-350 Bech32m
// checksummed human-readable encoding with 8<->5 bit group conversion.

namespace bech32;

import std;

const SPEC_BECH32:  u32          = 1;
const SPEC_BECH32M: u32          = 0x2bc830a3;
const CHARSET:      const u8[32] = "qpzry9x8gf2tvdw0s3jn54khce6mua7l";

// Formally verified BIP-173/350 bit-group and HRP nibble extractors (`by(bit_vector)`).
fn bech32_valid_bits(b: i32) -> bool
    ensures ok: result == (1 <= b && b <= 8)
{
    return 1 <= b && b <= 8;
}

fn bech32_hrp_high(c: u8) -> u8
    ensures hi_bound: result <= 7
{
    ghost {
        prove((c >> 5) <= 7) by(bit_vector);
    }
    return c >> 5;
}

fn bech32_hrp_low(c: u8) -> u8
    ensures lo_bound: result <= 31
{
    ghost {
        prove((c & 31) <= 31) by(bit_vector);
    }
    return c & 31;
}

fn polymod_step(chk: u32, v: u32) -> u32 {
    let b = chk >> 25;
    var c = ((chk & 0x1ffffff) << 5) ^ v;
    if (b & 1) != 0 { c ^= 0x3b6a57b2; }
    if (b & 2) != 0 { c ^= 0x26508e6d; }
    if (b & 4) != 0 { c ^= 0x1ea119fa; }
    if (b & 8) != 0 { c ^= 0x3d4233dd; }
    if (b & 16) != 0 { c ^= 0x2a1462b3; }
    return c;
}

fn hrp_polymod(hrp_lower: const u8[:]) -> u32 {
    var chk: u32 = 1;
    for i in hrp_lower.len { chk = polymod_step(chk, hrp_lower[i] >> 5); }
    chk = polymod_step(chk, 0);
    for i in hrp_lower.len { chk = polymod_step(chk, hrp_lower[i] & 31); }
    return chk;
}

fn char_to_val(c: u8) -> i32 {
    var lo = c;
    if lo >= 'A' && lo <= 'Z' { lo = lo - 'A' + 'a'; }
    for i in 32 {
        if CHARSET[i] == lo { return i as! i32; }
    }
    return -1;
}

// Convert between bit-width groups (typically 8 -> 5 with pad_tail=true, or 5 -> 8 with pad_tail=false).
fn convert_bits(src: const u8[:], from_bits: i32, to_bits: i32,
                pad_tail: bool, out: u8[>..]&) -> bool {
    if from_bits <= 0 || from_bits > 8 || to_bits <= 0 || to_bits > 8 { return false; }
    let start_len = out.len;
    let maxv:   u32 = (1 << (to_bits as! u32)) - 1;
    let max_in: u32 = (1 << (from_bits as! u32)) - 1;
    var acc:  u32 = 0;
    var bits: i32 = 0;
    for i in src.len {
        let v: u32 = src[i];
        if v > max_in {
            out.resize(start_len);
            return false;
        }
        acc = (acc << (from_bits as! u32)) | v;
        bits += from_bits;
        while bits >= to_bits {
            bits -= to_bits;
            out.push(((acc >> (bits as! u32)) & maxv) as! u8);
        }
    }
    if pad_tail {
        if bits > 0 {
            out.push(((acc << ((to_bits - bits) as! u32)) & maxv) as! u8);
        }
    } else if bits >= from_bits || ((acc << ((to_bits - bits) as! u32)) & maxv) != 0 {
        out.resize(start_len);
        return false;
    }
    return true;
}

// Encode `hrp` + 5-bit `data5` values into a Bech32 (`SPEC_BECH32`) or Bech32m (`SPEC_BECH32M`) string.
fn encode(hrp: const u8[:], data5: const u8[:], spec: u32, out: u8[>..]&) -> bool {
    if hrp.len == 0 || hrp.len > 83 { return false; }
    if spec != SPEC_BECH32 && spec != SPEC_BECH32M { return false; }
    var hrp_lo: u8[>..] = [];
    for i in hrp.len {
        let c = hrp[i];
        if c < 33 || c > 126 { return false; }
        hrp_lo.push(if c >= 'A' && c <= 'Z' { c - 'A' + 'a' } else { c });
    }
    var chk = hrp_polymod(hrp_lo[..]);
    for i in data5.len {
        if data5[i] >= 32 { return false; }
        chk = polymod_step(chk, data5[i]);
    }
    for _ in 6 { chk = polymod_step(chk, 0); }
    chk ^= spec;

    out.append(hrp_lo[..]);
    out.push('1');
    for i in data5.len { out.push(CHARSET[data5[i]]); }
    for i in 6 {
        let shift: u32 = ((5 - i) * 5) as! u32;
        out.push(CHARSET[(chk >> shift) & 31]);
    }
    return true;
}

// Decode a Bech32 or Bech32m string, writing lowercased HRP, 5-bit payload, and detected spec.
fn decode(s: const u8[:], hrp_out: u8[>..]&, data5_out: u8[>..]&, spec_out: u32&) -> bool {
    if s.len < 8 || s.len > 1023 { return false; }
    var has_lower = false;
    var has_upper = false;
    var sep: i64 = -1;
    for i in s.len {
        let c = s[i];
        if c < 33 || c > 126 { return false; }
        if c >= 'a' && c <= 'z' { has_lower = true; }
        if c >= 'A' && c <= 'Z' { has_upper = true; }
        if c == '1' { sep = i; }
    }
    if has_lower && has_upper { return false; }
    if sep < 1 || sep > 83 || sep + 7 > s.len { return false; }

    var hrp_lo: u8[>..] = [];
    for i in sep {
        let c = s[i];
        hrp_lo.push(if c >= 'A' && c <= 'Z' { c - 'A' + 'a' } else { c });
    }
    var vals: u8[>..] = [];
    var chk = hrp_polymod(hrp_lo[..]);
    var i = sep + 1;
    while i < s.len {
        let v = char_to_val(s[i]);
        if v < 0 { return false; }
        vals.push(v as! u8);
        chk = polymod_step(chk, v as! u32);
        i += 1;
    }
    if chk != SPEC_BECH32 && chk != SPEC_BECH32M { return false; }

    hrp_out.append(hrp_lo[..]);
    let data_len = vals.len - 6;
    if data_len > 0 { data5_out.append(vals[0..data_len]); }
    spec_out = chk;
    return true;
}
