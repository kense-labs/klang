// Pure-K RFC 8949 CBOR (Concise Binary Object Representation) streaming encoder & decoder.
// Enforces strict bounds and nesting depth limits (max depth 64) against DoS bombs.
namespace cbor;

import std;
import binary;

let MAJOR_UINT:   u8 = 0;
let MAJOR_NEGINT: u8 = 1;
let MAJOR_BYTES:  u8 = 2;
let MAJOR_TEXT:   u8 = 3;
let MAJOR_ARRAY:  u8 = 4;
let MAJOR_MAP:    u8 = 5;
let MAJOR_TAG:    u8 = 6;
let MAJOR_SIMPLE: u8 = 7;

let MAX_DEPTH: i32 = 64;

struct Decoder {
    data: const u8[:] = "",
    pos:  i64         = 0,
}

// Formally verified RFC 8949 initial-byte major type & additional-info extractors (`by(bit_vector)`).
fn cbor_head_major(b: u8) -> u8
    ensures bounded: result <= 7
{
    ghost {
        prove((b >> 5) <= 7) by(bit_vector);
    }
    return b >> 5;
}

fn cbor_head_info(b: u8) -> u8
    ensures bounded: result <= 31
{
    ghost {
        prove((b & 31) <= 31) by(bit_vector);
    }
    return b & 31;
}

fn cbor_valid_depth(depth: i32) -> bool
    ensures valid: result == (0 <= depth && depth <= 64)
{
    return 0 <= depth && depth <= 64;
}

fn decoder_new(data: const u8[:]) -> Decoder {
    return Decoder { data: data, pos: 0 };
}

// ---- Encoder ----

fn write_head(major: u8, val: u64, out: u8[>..]&) {
    let mt = major << 5;
    if val < 24 {
        out.push(mt | (val as! u8));
    } else if val <= 0xff {
        out.push(mt | 24);
        out.push(val as! u8);
    } else if val <= 0xffff {
        out.push(mt | 25);
        out.push((val >> 8) as! u8);
        out.push((val & 0xff) as! u8);
    } else if val <= 0xffffffff {
        out.push(mt | 26);
        out.push((val >> 24) as! u8);
        out.push(((val >> 16) & 0xff) as! u8);
        out.push(((val >> 8) & 0xff) as! u8);
        out.push((val & 0xff) as! u8);
    } else {
        out.push(mt | 27);
        for i in 8 {
            let sh = ((7 - i) * 8) as! u64;
            out.push(((val >> sh) & 0xff) as! u8);
        }
    }
}

fn encode_uint(v: u64, out: u8[>..]&) { write_head(MAJOR_UINT, v, out); }

fn encode_int(v: i64, out: u8[>..]&) {
    if v >= 0 {
        write_head(MAJOR_UINT, v as u64, out);
    } else {
        // RFC 8949: major 1 encodes -1 - n, so n = (-1 - v). Compute safely even at i64.min.
        let n = (-(v + 1)) as u64;
        write_head(MAJOR_NEGINT, n, out);
    }
}

fn encode_bytes(b: const u8[:], out: u8[>..]&) {
    write_head(MAJOR_BYTES, b.len as u64, out);
    out.append(b);
}

fn encode_text(s: const u8[:], out: u8[>..]&) {
    write_head(MAJOR_TEXT, s.len as u64, out);
    out.append(s);
}

fn encode_array_hdr(len: u64, out: u8[>..]&) { write_head(MAJOR_ARRAY, len, out); }
fn encode_map_hdr(pairs: u64, out: u8[>..]&) { write_head(MAJOR_MAP, pairs, out); }
fn encode_tag(tag: u64, out: u8[>..]&) { write_head(MAJOR_TAG, tag, out); }
fn encode_bool(v: bool, out: u8[>..]&) { out.push(if v { 0xf5 } else { 0xf4 }); }
fn encode_null(out: u8[>..]&) { out.push(0xf6); }

fn encode_f64(v: f64, out: u8[>..]&) {
    let bits = binary::bits_of_f64(v);
    out.push(0xfb);
    for i in 8 {
        let sh = ((7 - i) * 8) as! u64;
        out.push(((bits >> sh) & 0xff) as! u8);
    }
}

// ---- Decoder ----

fn peek_major(dec: Decoder, major_out: u8&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    major_out = dec.data[dec.pos] >> 5;
    return true;
}

fn read_head(dec: Decoder&, major_out: u8&, val_out: u64&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let ib = dec.data[dec.pos];
    let mt = ib >> 5;
    let ai = ib & 31;
    var p = dec.pos + 1;
    var v: u64 = 0;
    if ai < 24 {
        v = ai;
    } else if ai == 24 {
        if p + 1 > dec.data.len { return false; }
        v = dec.data[p];
        p += 1;
    } else if ai == 25 {
        if p + 2 > dec.data.len { return false; }
        v = binary::u16be(dec.data, p);
        p += 2;
    } else if ai == 26 {
        if p + 4 > dec.data.len { return false; }
        v = binary::u32be(dec.data, p);
        p += 4;
    } else if ai == 27 {
        if p + 8 > dec.data.len { return false; }
        v = binary::u64be(dec.data, p);
        p += 8;
    } else {
        return false;
    }
    dec.pos = p;
    major_out = mt;
    val_out = v;
    return true;
}

fn decode_uint(dec: Decoder&, out: u64&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var v:  u64 = 0;
    if !read_head(dec, mt, v) || mt != MAJOR_UINT {
        dec.pos = save;
        return false;
    }
    out = v;
    return true;
}

fn decode_int(dec: Decoder&, out: i64&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var v:  u64 = 0;
    if !read_head(dec, mt, v) { return false; }
    if mt == MAJOR_UINT && v <= 0x7fffffffffffffff {
        out = v as! i64;
        return true;
    }
    if mt == MAJOR_NEGINT && v <= 0x7fffffffffffffff {
        out = -1 - (v as! i64);
        return true;
    }
    dec.pos = save;
    return false;
}

fn decode_bytes(dec: Decoder&, out: u8[>..]&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var n:  u64 = 0;
    if !read_head(dec, mt, n) || mt != MAJOR_BYTES || n > (dec.data.len - dec.pos) as u64 {
        dec.pos = save;
        return false;
    }
    let ln = n as! i64;
    out.append(dec.data[dec.pos..dec.pos + ln]);
    dec.pos += ln;
    return true;
}

fn decode_text(dec: Decoder&, out: u8[>..]&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var n:  u64 = 0;
    if !read_head(dec, mt, n) || mt != MAJOR_TEXT || n > (dec.data.len - dec.pos) as u64 {
        dec.pos = save;
        return false;
    }
    let ln = n as! i64;
    out.append(dec.data[dec.pos..dec.pos + ln]);
    dec.pos += ln;
    return true;
}

fn decode_array_hdr(dec: Decoder&, len_out: u64&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var n:  u64 = 0;
    if !read_head(dec, mt, n) || mt != MAJOR_ARRAY {
        dec.pos = save;
        return false;
    }
    len_out = n;
    return true;
}

fn decode_map_hdr(dec: Decoder&, pairs_out: u64&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var n:  u64 = 0;
    if !read_head(dec, mt, n) || mt != MAJOR_MAP {
        dec.pos = save;
        return false;
    }
    pairs_out = n;
    return true;
}

fn decode_tag(dec: Decoder&, tag_out: u64&) -> bool {
    let save = dec.pos;
    var mt: u8  = 0;
    var n:  u64 = 0;
    if !read_head(dec, mt, n) || mt != MAJOR_TAG {
        dec.pos = save;
        return false;
    }
    tag_out = n;
    return true;
}

fn decode_bool(dec: Decoder&, out: bool&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if b == 0xf4 { dec.pos += 1; out = false; return true; }
    if b == 0xf5 { dec.pos += 1; out = true; return true; }
    return false;
}

fn decode_null(dec: Decoder&) -> bool {
    if dec.pos >= dec.data.len || dec.data[dec.pos] != 0xf6 { return false; }
    dec.pos += 1;
    return true;
}

fn decode_f64(dec: Decoder&, out: f64&) -> bool {
    if dec.pos + 9 > dec.data.len || dec.data[dec.pos] != 0xfb { return false; }
    let bits = binary::u64be(dec.data, dec.pos + 1);
    dec.pos += 9;
    out = binary::f64_of_bits(bits);
    return true;
}

// Skip an arbitrary CBOR data item with bounded nesting depth (max 64).
recursive fn skip_value_depth(dec: Decoder&, depth: i32) -> bool {
    if depth > MAX_DEPTH || dec.pos >= dec.data.len { return false; }
    let save = dec.pos;
    var mt: u8  = 0;
    var v:  u64 = 0;
    if !read_head(dec, mt, v) { return false; }
    if mt == MAJOR_UINT || mt == MAJOR_NEGINT || mt == MAJOR_SIMPLE {
        return true;
    }
    if mt == MAJOR_BYTES || mt == MAJOR_TEXT {
        if v > (dec.data.len - dec.pos) as u64 { dec.pos = save; return false; }
        dec.pos += v as! i64;
        return true;
    }
    if mt == MAJOR_TAG {
        if !skip_value_depth(dec, depth + 1) { dec.pos = save; return false; }
        return true;
    }
    if mt == MAJOR_ARRAY {
        if v > (dec.data.len - dec.pos) as u64 { dec.pos = save; return false; }
        for _ in v as! i64 {
            if !skip_value_depth(dec, depth + 1) { dec.pos = save; return false; }
        }
        return true;
    }
    // MAJOR_MAP
    if v > ((dec.data.len - dec.pos) / 2) as u64 { dec.pos = save; return false; }
    for _ in v as! i64 {
        if !skip_value_depth(dec, depth + 1) || !skip_value_depth(dec, depth + 1) {
            dec.pos = save;
            return false;
        }
    }
    return true;
}

fn skip_value(dec: Decoder&) -> bool { return skip_value_depth(dec, 0); }
