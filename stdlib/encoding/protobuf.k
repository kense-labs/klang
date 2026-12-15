// Pure-K Protocol Buffers v3 binary wire format encoder & decoder.
// Supports varint, ZigZag signed integers, fixed32/64, IEEE-754 f32/f64, length-delimited
// bytes/strings/submessages, and bounded unknown-field skipping.
namespace protobuf;

import std;
import binary;

const WIRE_VARINT: u8 = 0;
const WIRE_I64:    u8 = 1;
const WIRE_LEN:    u8 = 2;
const WIRE_I32:    u8 = 5;

struct Reader {
    data: const u8[:] = "",
    pos:  i64         = 0,
}

fn reader_new(data: const u8[:]) -> Reader {
    return Reader { data: data, pos: 0 };
}

fn has_more(r: Reader) -> bool { return r.pos < r.data.len; }

// ---- ZigZag encoding for sint32 / sint64 ----

fn zigzag_encode(v: i64) -> u64 {
    let u = v as! u64;
    let sign = (v >> 63) as! u64;
    return (u << 1) ^ sign;
}

fn zigzag_decode(u: u64) -> i64 {
    return ((u >> 1) ^ (0 - (u & 1))) as! i64;
}

// ---- Wire Encoder ----

fn write_varint(v_in: u64, out: u8[>..]&) {
    var v = v_in;
    while v >= 0x80 {
        out.push(((v & 0x7f) | 0x80) as! u8);
        v = v >> 7;
    }
    out.push(v as! u8);
}

fn write_tag(field_num: u32, wire_type: u8, out: u8[>..]&) {
    let tag: u64 = ((field_num as u64) << 3) | wire_type;
    write_varint(tag, out);
}

fn write_u64_field(field_num: u32, v: u64, out: u8[>..]&) {
    write_tag(field_num, WIRE_VARINT, out);
    write_varint(v, out);
}

fn write_sint64_field(field_num: u32, v: i64, out: u8[>..]&) {
    write_tag(field_num, WIRE_VARINT, out);
    write_varint(zigzag_encode(v), out);
}

fn write_bool_field(field_num: u32, v: bool, out: u8[>..]&) {
    write_tag(field_num, WIRE_VARINT, out);
    out.push(if v { 1 } else { 0 });
}

fn write_fixed32(v: u32, out: u8[>..]&) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

fn write_fixed64(v: u64, out: u8[>..]&) {
    for i in 8 {
        let sh = (i * 8) as! u64;
        out.push(((v >> sh) & 0xff) as! u8);
    }
}

fn write_f32_field(field_num: u32, v: f32, out: u8[>..]&) {
    write_tag(field_num, WIRE_I32, out);
    write_fixed32(binary::bits_of_f32(v), out);
}

fn write_f64_field(field_num: u32, v: f64, out: u8[>..]&) {
    write_tag(field_num, WIRE_I64, out);
    write_fixed64(binary::bits_of_f64(v), out);
}

fn write_bytes_field(field_num: u32, data: const u8[:], out: u8[>..]&) {
    write_tag(field_num, WIRE_LEN, out);
    write_varint(data.len as u64, out);
    out.append(data);
}

// ---- Wire Decoder ----

fn read_varint(r: Reader&, out: u64&) -> bool {
    var acc:   u64 = 0;
    var shift: u64 = 0;
    let save = r.pos;
    for step in 10 {
        if r.pos >= r.data.len { r.pos = save; return false; }
        let b = r.data[r.pos];
        r.pos += 1;
        if step == 9 {
            if b > 1 { r.pos = save; return false; }
            out = acc | (((b & 0x7f) as u64) << shift);
            return true;
        }
        acc = acc | (((b & 0x7f) as u64) << shift);
        if (b & 0x80) == 0 {
            out = acc;
            return true;
        }
        shift += 7;
    }
    return false;
}

fn read_tag(r: Reader&, field_num: u32&, wire_type: u8&) -> bool {
    let save = r.pos;
    var raw: u64 = 0;
    if !read_varint(r, raw) { return false; }
    let wt = (raw & 7) as! u8;
    let fn_u64 = raw >> 3;
    if fn_u64 == 0 || fn_u64 > 536870911 { r.pos = save; return false; } // RFC/Proto max field number 2^29-1
    if wt != WIRE_VARINT && wt != WIRE_I64 && wt != WIRE_LEN && wt != WIRE_I32 {
        r.pos = save;
        return false;
    }
    field_num = fn_u64 as! u32;
    wire_type = wt;
    return true;
}

fn read_sint64(r: Reader&, out: i64&) -> bool {
    var u: u64 = 0;
    if !read_varint(r, u) { return false; }
    out = zigzag_decode(u);
    return true;
}

fn read_fixed32(r: Reader&, out: u32&) -> bool {
    if r.pos + 4 > r.data.len { return false; }
    out = binary::u32le(r.data, r.pos);
    r.pos += 4;
    return true;
}

fn read_fixed64(r: Reader&, out: u64&) -> bool {
    if r.pos + 8 > r.data.len { return false; }
    out = binary::u64le(r.data, r.pos);
    r.pos += 8;
    return true;
}

fn read_f32(r: Reader&, out: f32&) -> bool {
    var bits: u32 = 0;
    if !read_fixed32(r, bits) { return false; }
    out = binary::f32_of_bits(bits);
    return true;
}

fn read_f64(r: Reader&, out: f64&) -> bool {
    var bits: u64 = 0;
    if !read_fixed64(r, bits) { return false; }
    out = binary::f64_of_bits(bits);
    return true;
}

// Read a length-delimited field's raw byte slice bounds `(start, len)` without copying.
fn read_bytes_span(r: Reader&, start_out: i64&, len_out: i64&) -> bool {
    let save = r.pos;
    var n: u64 = 0;
    if !read_varint(r, n) { return false; }
    if n > (r.data.len - r.pos) as u64 { r.pos = save; return false; }
    let ln = n as! i64;
    start_out = r.pos;
    len_out = ln;
    r.pos += ln;
    return true;
}

fn read_bytes(r: Reader&, out: u8[>..]&) -> bool {
    var st: i64 = 0;
    var ln: i64 = 0;
    if !read_bytes_span(r, st, ln) { return false; }
    out.append(r.data[st..st + ln]);
    return true;
}

// Skip an unknown field payload given its `wire_type`.
fn skip_field(r: Reader&, wire_type: u8) -> bool {
    if wire_type == WIRE_VARINT {
        var dummy: u64 = 0;
        return read_varint(r, dummy);
    }
    if wire_type == WIRE_I64 {
        var dummy: u64 = 0;
        return read_fixed64(r, dummy);
    }
    if wire_type == WIRE_LEN {
        var st: i64 = 0;
        var ln: i64 = 0;
        return read_bytes_span(r, st, ln);
    }
    if wire_type == WIRE_I32 {
        var dummy: u32 = 0;
        return read_fixed32(r, dummy);
    }
    return false;
}
