// The K standard library: `encoding.asn1`: ITU-T X.690 strict ASN.1 DER
// Tag-Length-Value (TLV), unsigned integer, and Object Identifier (OID) codec.

namespace asn1;

import std;

const TAG_BOOL:          u8 = 0x01;
const TAG_INT:           u8 = 0x02;
const TAG_BIT_STR:       u8 = 0x03;
const TAG_OCTET_STR:     u8 = 0x04;
const TAG_NULL:          u8 = 0x05;
const TAG_OID:           u8 = 0x06;
const TAG_UTF8_STR:      u8 = 0x0c;
const TAG_PRINTABLE_STR: u8 = 0x13;
const TAG_IA5_STR:       u8 = 0x16;
const TAG_UTC_TIME:      u8 = 0x17;
const TAG_GEN_TIME:      u8 = 0x18;
const TAG_SEQ:           u8 = 0x30;
const TAG_SET:           u8 = 0x31;

struct Tlv {
    tag:       u8  = 0,
    value_off: i64 = 0,
    value_len: i64 = 0,
    next_off:  i64 = 0,
}

// Parse one strict DER TLV element starting at `pos` in `data`.
// Rejects indefinite lengths, non-minimal long forms, and out-of-bounds lengths.
fn read_tlv(data: const u8[:], pos: i64, out: Tlv&) -> bool {
    if pos < 0 || pos + 2 > data.len { return false; }
    let tag = data[pos];
    let lb = data[pos + 1];
    var voff: i64 = pos + 2;
    var vlen: i64 = 0;

    if (lb & 0x80) == 0 {
        vlen = lb;
    } else {
        let nbytes: i64 = lb & 0x7f;
        if nbytes == 0 || nbytes > 4 || voff + nbytes > data.len { return false; }
        // Strict DER: no leading zero byte in multi-byte length.
        if data[voff] == 0 { return false; }
        for i in nbytes {
            vlen = (vlen << 8) | data[voff + i];
        }
        // Strict DER: length < 128 must use short form.
        if vlen < 128 { return false; }
        voff += nbytes;
    }

    if voff + vlen > data.len { return false; }
    out = Tlv {
        tag:       tag,
        value_off: voff,
        value_len: vlen,
        next_off:  voff + vlen,
    };
    return true;
}

// Write a canonical DER length for `vlen >= 0`.
fn write_len(vlen: i64, out: u8[>..]&) {
    if vlen < 128 {
        out.push(vlen as! u8);
        return;
    }
    var buf: u8[8] = [0; 8];
    var n:   i64   = 0;
    var x = vlen;
    while x > 0 {
        buf[n] = (x & 0xff) as! u8;
        x >>= 8;
        n += 1;
    }
    out.push((0x80 | n) as! u8);
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}

// Encode a DER TLV element with `tag` and raw `value` bytes.
fn write_tlv(tag: u8, value: const u8[:], out: u8[>..]&) {
    out.push(tag);
    write_len(value.len, out);
    if value.len > 0 { out.append(value); }
}

// Encode DER NULL (05 00).
fn write_null(out: u8[>..]&) {
    out.push(TAG_NULL);
    out.push(0);
}

// Encode DER BOOLEAN (01 01 00|ff).
fn write_bool(v: bool, out: u8[>..]&) {
    out.push(TAG_BOOL);
    out.push(1);
    out.push(if v { 0xff } else { 0x00 });
}

// Decode a strict DER BOOLEAN value slice.
fn decode_bool(val: const u8[:], out: bool&) -> bool {
    if val.len != 1 { return false; }
    if val[0] == 0x00 {
        out = false;
        return true;
    }
    if val[0] == 0xff {
        out = true;
        return true;
    }
    return false;
}

// Encode an unsigned 64-bit integer as a canonical DER INTEGER TLV.
fn write_u64(v: u64, out: u8[>..]&) {
    var tmp: u8[9] = [0; 9];
    var n:   i64   = 0;
    if v == 0 {
        tmp[0] = 0;
        n = 1;
    } else {
        var x = v;
        while x > 0 {
            tmp[n] = (x & 0xff) as! u8;
            x >>= 8;
            n += 1;
        }
        // Prefix 0x00 if MSB is set so DER treats the integer as non-negative.
        if (tmp[n - 1] & 0x80) != 0 {
            tmp[n] = 0;
            n += 1;
        }
    }
    out.push(TAG_INT);
    out.push(n as! u8);
    while n > 0 {
        n -= 1;
        out.push(tmp[n]);
    }
}

// Decode a non-negative DER INTEGER value slice into u64 with strict minimality checks.
fn decode_u64(val: const u8[:], out: u64&) -> bool {
    if val.len == 0 || (val[0] & 0x80) != 0 { return false; }
    if val.len > 1 && val[0] == 0 && (val[1] & 0x80) == 0 { return false; }
    var start: i64 = if val[0] == 0 && val.len > 1 { 1 } else { 0 };
    if val.len - start > 8 { return false; }
    var acc: u64 = 0;
    while start < val.len {
        acc = (acc << 8) | val[start];
        start += 1;
    }
    out = acc;
    return true;
}

fn append_vlq(v: u64, out: u8[>..]&) {
    var buf: u8[10] = [0; 10];
    var n:   i64    = 0;
    var x = v;
    buf[0] = (x & 0x7f) as! u8;
    n = 1;
    x >>= 7;
    while x > 0 {
        buf[n] = (0x80 | (x & 0x7f)) as! u8;
        x >>= 7;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}

// Encode a dotted OID string (e.g. "1.2.840.113549.1.1.11") into raw DER OID content bytes.
fn encode_oid(dotted: const u8[:], out: u8[>..]&) -> bool {
    if dotted.len < 3 { return false; }
    var arcs: u64[>..] = [];
    var pos:  i64      = 0;
    while pos < dotted.len {
        var acc:    u64 = 0;
        var digits: i64 = 0;
        while pos < dotted.len && dotted[pos] != '.' {
            let c = dotted[pos];
            if c < '0' || c > '9' { return false; }
            if digits == 1 && acc == 0 { return false; }
            acc = acc * 10 + (c - '0');
            digits += 1;
            pos += 1;
        }
        if digits == 0 { return false; }
        arcs.push(acc);
        if pos < dotted.len {
            pos += 1;
            if pos == dotted.len { return false; }
        }
    }
    if arcs.len < 2 || arcs[0] > 2 { return false; }
    if arcs[0] < 2 && arcs[1] >= 40 { return false; }

    append_vlq(arcs[0] * 40 + arcs[1], out);
    var i: i64 = 2;
    while i < arcs.len {
        append_vlq(arcs[i], out);
        i += 1;
    }
    return true;
}

// Encode a dotted OID string as a complete DER OBJECT IDENTIFIER TLV.
fn write_oid(dotted: const u8[:], out: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    if !encode_oid(dotted, body) { return false; }
    write_tlv(TAG_OID, body[..], out);
    return true;
}

fn append_u64_dec(v: u64, out: u8[>..]&) {
    if v == 0 {
        out.push('0');
        return;
    }
    var buf: u8[20] = [0; 20];
    var n:   i64    = 0;
    var x = v;
    while x > 0 {
        buf[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}

// Decode raw DER OID content bytes into a dotted string appended to `out`.
fn decode_oid(val: const u8[:], out: u8[>..]&) -> bool {
    if val.len == 0 { return false; }
    let start_len = out.len;
    var pos: i64 = 0;
    var first = true;
    while pos < val.len {
        // Strict DER: base-128 subidentifier must not start with 0x80.
        if val[pos] == 0x80 {
            out.resize(start_len);
            return false;
        }
        var acc:   u64 = 0;
        var steps: i64 = 0;
        while true {
            if pos >= val.len || steps >= 9 {
                out.resize(start_len);
                return false;
            }
            let b = val[pos];
            pos += 1;
            steps += 1;
            acc = (acc << 7) | (b & 0x7f);
            if (b & 0x80) == 0 { break; }
        }
        if first {
            first = false;
            var a0: u64 = 0;
            var a1: u64 = 0;
            if acc < 40 {
                a0 = 0;
                a1 = acc;
            } else if acc < 80 {
                a0 = 1;
                a1 = acc - 40;
            } else {
                a0 = 2;
                a1 = acc - 80;
            }
            append_u64_dec(a0, out);
            out.push('.');
            append_u64_dec(a1, out);
        } else {
            out.push('.');
            append_u64_dec(acc, out);
        }
    }
    return true;
}
