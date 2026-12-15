// Pure-K MessagePack binary serialization codec (full spec + bounded MAX_DEPTH = 64 skip).
namespace msgpack;

import std;
import binary;

const MAX_DEPTH: i32 = 64;

struct Decoder {
    data: const u8[:] = "",
    pos:  i64         = 0,
}

fn decoder_new(data: const u8[:]) -> Decoder { return Decoder { data: data, pos: 0 }; }

fn push_u16be(v: u16, out: u8[>..]&) {
    out.push((v >> 8) as! u8);
    out.push((v & 0xff) as! u8);
}

fn push_u32be(v: u32, out: u8[>..]&) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn push_u64be(v: u64, out: u8[>..]&) {
    for i in 8 {
        let sh = ((7 - i) * 8) as! u64;
        out.push(((v >> sh) & 0xff) as! u8);
    }
}

// ---- Encoder ----

fn encode_nil(out: u8[>..]&) { out.push(0xc0); }
fn encode_bool(v: bool, out: u8[>..]&) { out.push(if v { 0xc3 } else { 0xc2 }); }

fn encode_uint(v: u64, out: u8[>..]&) {
    if v <= 0x7f {
        out.push(v as! u8);
    } else if v <= 0xff {
        out.push(0xcc);
        out.push(v as! u8);
    } else if v <= 0xffff {
        out.push(0xcd);
        push_u16be(v as! u16, out);
    } else if v <= 0xffffffff {
        out.push(0xce);
        push_u32be(v as! u32, out);
    } else {
        out.push(0xcf);
        push_u64be(v, out);
    }
}

fn encode_int(v: i64, out: u8[>..]&) {
    if v >= 0 {
        encode_uint(v as u64, out);
    } else if v >= -32 {
        out.push((v as! i8) as! u8);
    } else if v >= -128 {
        out.push(0xd0);
        out.push((v as! i8) as! u8);
    } else if v >= -32768 {
        out.push(0xd1);
        push_u16be((v as! i16) as! u16, out);
    } else if v >= -2147483648 {
        out.push(0xd2);
        push_u32be((v as! i32) as! u32, out);
    } else {
        out.push(0xd3);
        push_u64be(v as! u64, out);
    }
}

fn encode_f32(v: f32, out: u8[>..]&) {
    out.push(0xca);
    push_u32be(binary::bits_of_f32(v), out);
}

fn encode_f64(v: f64, out: u8[>..]&) {
    out.push(0xcb);
    push_u64be(binary::bits_of_f64(v), out);
}

fn encode_str(s: const u8[:], out: u8[>..]&) {
    let n = s.len as u64;
    if n <= 31 {
        out.push((0xa0 | n) as! u8);
    } else if n <= 0xff {
        out.push(0xd9);
        out.push(n as! u8);
    } else if n <= 0xffff {
        out.push(0xda);
        push_u16be(n as! u16, out);
    } else {
        out.push(0xdb);
        push_u32be(n as! u32, out);
    }
    out.append(s);
}

fn encode_bin(b: const u8[:], out: u8[>..]&) {
    let n = b.len as u64;
    if n <= 0xff {
        out.push(0xc4);
        out.push(n as! u8);
    } else if n <= 0xffff {
        out.push(0xc5);
        push_u16be(n as! u16, out);
    } else {
        out.push(0xc6);
        push_u32be(n as! u32, out);
    }
    out.append(b);
}

fn encode_array_hdr(len: u32, out: u8[>..]&) {
    if len <= 15 {
        out.push((0x90 | len) as! u8);
    } else if len <= 0xffff {
        out.push(0xdc);
        push_u16be(len as! u16, out);
    } else {
        out.push(0xdd);
        push_u32be(len, out);
    }
}

fn encode_map_hdr(pairs: u32, out: u8[>..]&) {
    if pairs <= 15 {
        out.push((0x80 | pairs) as! u8);
    } else if pairs <= 0xffff {
        out.push(0xde);
        push_u16be(pairs as! u16, out);
    } else {
        out.push(0xdf);
        push_u32be(pairs, out);
    }
}

// ---- Decoder ----

fn decode_nil(dec: Decoder&) -> bool {
    if dec.pos >= dec.data.len || dec.data[dec.pos] != 0xc0 { return false; }
    dec.pos += 1;
    return true;
}

fn decode_bool(dec: Decoder&, out: bool&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if b == 0xc2 { dec.pos += 1; out = false; return true; }
    if b == 0xc3 { dec.pos += 1; out = true; return true; }
    return false;
}

fn decode_uint(dec: Decoder&, out: u64&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if b <= 0x7f { dec.pos += 1; out = b; return true; }
    if b == 0xcc && dec.pos + 2 <= dec.data.len {
        out = dec.data[dec.pos + 1];
        dec.pos += 2;
        return true;
    }
    if b == 0xcd && dec.pos + 3 <= dec.data.len {
        out = binary::u16be(dec.data, dec.pos + 1);
        dec.pos += 3;
        return true;
    }
    if b == 0xce && dec.pos + 5 <= dec.data.len {
        out = binary::u32be(dec.data, dec.pos + 1);
        dec.pos += 5;
        return true;
    }
    if b == 0xcf && dec.pos + 9 <= dec.data.len {
        out = binary::u64be(dec.data, dec.pos + 1);
        dec.pos += 9;
        return true;
    }
    return false;
}

fn decode_int(dec: Decoder&, out: i64&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if b <= 0x7f { dec.pos += 1; out = b; return true; }
    if b >= 0xe0 { dec.pos += 1; out = b as! i8; return true; }
    if b == 0xd0 && dec.pos + 2 <= dec.data.len {
        out = dec.data[dec.pos + 1] as! i8;
        dec.pos += 2;
        return true;
    }
    if b == 0xd1 && dec.pos + 3 <= dec.data.len {
        out = binary::u16be(dec.data, dec.pos + 1) as! i16;
        dec.pos += 3;
        return true;
    }
    if b == 0xd2 && dec.pos + 5 <= dec.data.len {
        out = binary::u32be(dec.data, dec.pos + 1) as! i32;
        dec.pos += 5;
        return true;
    }
    if b == 0xd3 && dec.pos + 9 <= dec.data.len {
        out = binary::u64be(dec.data, dec.pos + 1) as! i64;
        dec.pos += 9;
        return true;
    }
    var u: u64 = 0;
    let save = dec.pos;
    if decode_uint(dec, u) && u <= 0x7fffffffffffffff {
        out = u as! i64;
        return true;
    }
    dec.pos = save;
    return false;
}

fn decode_f32(dec: Decoder&, out: f32&) -> bool {
    if dec.pos + 5 > dec.data.len || dec.data[dec.pos] != 0xca { return false; }
    out = binary::f32_of_bits(binary::u32be(dec.data, dec.pos + 1));
    dec.pos += 5;
    return true;
}

fn decode_f64(dec: Decoder&, out: f64&) -> bool {
    if dec.pos + 9 > dec.data.len || dec.data[dec.pos] != 0xcb { return false; }
    out = binary::f64_of_bits(binary::u64be(dec.data, dec.pos + 1));
    dec.pos += 9;
    return true;
}

fn read_str_len(dec: Decoder&, n_out: i64&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if (b & 0xe0) == 0xa0 { dec.pos += 1; n_out = b & 0x1f; return true; }
    if b == 0xd9 && dec.pos + 2 <= dec.data.len {
        n_out = dec.data[dec.pos + 1];
        dec.pos += 2;
        return true;
    }
    if b == 0xda && dec.pos + 3 <= dec.data.len {
        n_out = binary::u16be(dec.data, dec.pos + 1);
        dec.pos += 3;
        return true;
    }
    if b == 0xdb && dec.pos + 5 <= dec.data.len {
        n_out = binary::u32be(dec.data, dec.pos + 1);
        dec.pos += 5;
        return true;
    }
    return false;
}

fn decode_str(dec: Decoder&, out: u8[>..]&) -> bool {
    let save = dec.pos;
    var n: i64 = 0;
    if !read_str_len(dec, n) || n > dec.data.len - dec.pos {
        dec.pos = save;
        return false;
    }
    out.append(dec.data[dec.pos..dec.pos + n]);
    dec.pos += n;
    return true;
}

fn read_bin_len(dec: Decoder&, n_out: i64&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if b == 0xc4 && dec.pos + 2 <= dec.data.len {
        n_out = dec.data[dec.pos + 1];
        dec.pos += 2;
        return true;
    }
    if b == 0xc5 && dec.pos + 3 <= dec.data.len {
        n_out = binary::u16be(dec.data, dec.pos + 1);
        dec.pos += 3;
        return true;
    }
    if b == 0xc6 && dec.pos + 5 <= dec.data.len {
        n_out = binary::u32be(dec.data, dec.pos + 1);
        dec.pos += 5;
        return true;
    }
    return false;
}

fn decode_bin(dec: Decoder&, out: u8[>..]&) -> bool {
    let save = dec.pos;
    var n: i64 = 0;
    if !read_bin_len(dec, n) || n > dec.data.len - dec.pos {
        dec.pos = save;
        return false;
    }
    out.append(dec.data[dec.pos..dec.pos + n]);
    dec.pos += n;
    return true;
}

fn decode_array_hdr(dec: Decoder&, len_out: u32&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if (b & 0xf0) == 0x90 { dec.pos += 1; len_out = b & 0x0f; return true; }
    if b == 0xdc && dec.pos + 3 <= dec.data.len {
        len_out = binary::u16be(dec.data, dec.pos + 1);
        dec.pos += 3;
        return true;
    }
    if b == 0xdd && dec.pos + 5 <= dec.data.len {
        len_out = binary::u32be(dec.data, dec.pos + 1);
        dec.pos += 5;
        return true;
    }
    return false;
}

fn decode_map_hdr(dec: Decoder&, pairs_out: u32&) -> bool {
    if dec.pos >= dec.data.len { return false; }
    let b = dec.data[dec.pos];
    if (b & 0xf0) == 0x80 { dec.pos += 1; pairs_out = b & 0x0f; return true; }
    if b == 0xde && dec.pos + 3 <= dec.data.len {
        pairs_out = binary::u16be(dec.data, dec.pos + 1);
        dec.pos += 3;
        return true;
    }
    if b == 0xdf && dec.pos + 5 <= dec.data.len {
        pairs_out = binary::u32be(dec.data, dec.pos + 1);
        dec.pos += 5;
        return true;
    }
    return false;
}

// Skip any MessagePack value with strict depth limit `MAX_DEPTH = 64`.
recursive fn skip_value_depth(dec: Decoder&, depth: i32) -> bool {
    if depth > MAX_DEPTH || dec.pos >= dec.data.len { return false; }
    let save = dec.pos;
    var bv = false;
    if decode_nil(dec) || decode_bool(dec, bv) { return true; }
    var iv: i64 = 0;
    var uv: u64 = 0;
    if decode_int(dec, iv) || decode_uint(dec, uv) { return true; }
    var fv32: f32 = 0.0;
    var fv64: f64 = 0.0;
    if decode_f32(dec, fv32) || decode_f64(dec, fv64) { return true; }
    var slen: i64 = 0;
    if read_str_len(dec, slen) || read_bin_len(dec, slen) {
        if slen > dec.data.len - dec.pos { dec.pos = save; return false; }
        dec.pos += slen;
        return true;
    }
    var cnt: u32 = 0;
    if decode_array_hdr(dec, cnt) {
        if cnt > dec.data.len - dec.pos { dec.pos = save; return false; }
        for _ in cnt as i64 {
            if !skip_value_depth(dec, depth + 1) { dec.pos = save; return false; }
        }
        return true;
    }
    if decode_map_hdr(dec, cnt) {
        if cnt > (dec.data.len - dec.pos) / 2 { dec.pos = save; return false; }
        for _ in cnt as i64 {
            if !skip_value_depth(dec, depth + 1) || !skip_value_depth(dec, depth + 1) {
                dec.pos = save;
                return false;
            }
        }
        return true;
    }
    return false;
}

fn skip_value(dec: Decoder&) -> bool { return skip_value_depth(dec, 0); }
