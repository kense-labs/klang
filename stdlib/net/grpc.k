// The K standard library: `net.grpc` — pure-K gRPC Length-Prefixed Message
// wire framing (with optional transparent gzip compression & anti-OOM caps),
// canonical gRPC status codes, `grpc-timeout` codec, and `grpc-message` percent-encoding.

namespace grpc;

import std;
import compress.gzip;

// Canonical gRPC Status Codes (https://grpc.io/docs/guides/status-codes/)
const STATUS_OK:                  i32 = 0;
const STATUS_CANCELLED:           i32 = 1;
const STATUS_UNKNOWN:             i32 = 2;
const STATUS_INVALID_ARGUMENT:    i32 = 3;
const STATUS_DEADLINE_EXCEEDED:   i32 = 4;
const STATUS_NOT_FOUND:           i32 = 5;
const STATUS_ALREADY_EXISTS:      i32 = 6;
const STATUS_PERMISSION_DENIED:   i32 = 7;
const STATUS_RESOURCE_EXHAUSTED:  i32 = 8;
const STATUS_FAILED_PRECONDITION: i32 = 9;
const STATUS_ABORTED:             i32 = 10;
const STATUS_OUT_OF_RANGE:        i32 = 11;
const STATUS_UNIMPLEMENTED:       i32 = 12;
const STATUS_INTERNAL:            i32 = 13;
const STATUS_UNAVAILABLE:         i32 = 14;
const STATUS_DATA_LOSS:           i32 = 15;
const STATUS_UNAUTHENTICATED:     i32 = 16;

const DEFAULT_MAX_MSG_BYTES: i64 = 4194304; // 4 MiB standard gRPC limit

const STATUS_NAMES: const u8[:] = "OK\nCANCELLED\nUNKNOWN\nINVALID_ARGUMENT\nDEADLINE_EXCEEDED\nNOT_FOUND\nALREADY_EXISTS\nPERMISSION_DENIED\nRESOURCE_EXHAUSTED\nFAILED_PRECONDITION\nABORTED\nOUT_OF_RANGE\nUNIMPLEMENTED\nINTERNAL\nUNAVAILABLE\nDATA_LOSS\nUNAUTHENTICATED\n";

fn status_name(code: i32) -> const u8[:] {
    var row: i32 = 0;
    var pos: i64 = 0;
    while pos < STATUS_NAMES.len {
        let start = pos;
        while pos < STATUS_NAMES.len && STATUS_NAMES[pos] != '\n' { pos += 1; }
        if row == code { return STATUS_NAMES[start..pos]; }
        row += 1;
        pos += 1;
    }
    return "UNKNOWN";
}

// Encode a 5-byte gRPC Length-Prefixed-Message frame: `[compressed:1][len:4 BE][payload]`.
fn encode_frame(msg: const u8[:], compress_gzip: bool, out: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    if compress_gzip {
        if !gzip::compress(msg, 6, payload) { return false; }
    } else {
        payload.append(msg);
    }
    if payload.len > 2147483647 { return false; }
    let ln = payload.len as! u32;
    out.push(if compress_gzip { 1 } else { 0 });
    out.push(((ln >> 24) & 0xff) as! u8);
    out.push(((ln >> 16) & 0xff) as! u8);
    out.push(((ln >> 8) & 0xff) as! u8);
    out.push((ln & 0xff) as! u8);
    out.append(payload[..]);
    return true;
}

// Decode a 5-byte gRPC Length-Prefixed-Message frame with strict `max_msg_bytes` anti-OOM enforcement.
// Returns `STATUS_OK` on success, `STATUS_RESOURCE_EXHAUSTED` if oversized, `STATUS_INTERNAL` on framing/codec error.
fn decode_frame(src: const u8[:], max_msg_bytes: i64, msg_out: u8[>..]&, consumed: i64&) -> i32 {
    consumed = 0;
    if src.len < 5 || max_msg_bytes <= 0 { return STATUS_INTERNAL; }
    let comp = src[0];
    if comp != 0 && comp != 1 { return STATUS_INTERNAL; }
    let plen: i64 = ((src[1] as u32) << 24) | ((src[2] as u32) << 16) | ((src[3] as u32) << 8) | src[4];
    if plen > max_msg_bytes { return STATUS_RESOURCE_EXHAUSTED; }
    if 5 + plen > src.len { return STATUS_INTERNAL; }
    let body = src[5..5 + plen];
    if comp == 1 {
        let dec = gzip::decompress(body, max_msg_bytes, msg_out);
        if dec < 0 { return STATUS_INTERNAL; }
    } else {
        msg_out.append(body);
    }
    consumed = 5 + plen;
    return STATUS_OK;
}

// Parse gRPC over HTTP/2 `grpc-timeout` header (`<1..8 digits><H|M|S|m|u|n>`) into exact nanoseconds.
fn parse_timeout_ns(s: const u8[:]) -> i64, bool {
    if s.len < 2 || s.len > 9 { return 0, false; }
    let unit = s[s.len - 1];
    var val: i64 = 0;
    for i in s.len - 1 {
        let c = s[i];
        if c < '0' || c > '9' { return 0, false; }
        val = val * 10 + (c - '0');
    }
    if unit == 'n' { return val, true; }
    if unit == 'u' { return val * 1000, true; }
    if unit == 'm' { return val * 1000000, true; }
    if unit == 'S' { return val * 1000000000, true; }
    if unit == 'M' { return val * 60000000000, true; }
    if unit == 'H' {
        if val > 2562047 { return 9223372036854775807, true; }
        return val * 3600000000000, true;
    }
    return 0, false;
}

// Format a millisecond timeout into canonical `grpc-timeout` header syntax (e.g. `1500m`, `60S`).
fn format_timeout_ms(timeout_ms: i64, out: u8[>..]&) {
    let clamped = if timeout_ms < 0 { 0 } else if timeout_ms > 99999999000 { 99999999000 } else { timeout_ms };
    if clamped >= 1000 && clamped % 1000 == 0 {
        format_int(out, clamped / 1000, 10, 0, ' ');
        out.push('S');
    } else {
        let m = if clamped > 99999999 { 99999999 } else { clamped };
        format_int(out, m, 10, 0, ' ');
        out.push('m');
    }
}

fn hex_upper(n: u8) -> u8 {
    return if n < 10 { '0' + n } else { 'A' + (n - 10) };
}

fn hex_val(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'A' && c <= 'F' { return 10 + (c - 'A'); }
    if c >= 'a' && c <= 'f' { return 10 + (c - 'a'); }
    return -1;
}

// Percent-encode `grpc-message` header value per gRPC HTTP/2 spec (printable ASCII except `%` stays literal).
fn encode_message(msg: const u8[:], out: u8[>..]&) {
    for i in msg.len {
        let c = msg[i];
        if c >= 0x20 && c <= 0x7e && c != '%' {
            out.push(c);
        } else {
            out.push('%');
            out.push(hex_upper((c >> 4) & 0x0f));
            out.push(hex_upper(c & 0x0f));
        }
    }
}

// Decode percent-encoded `grpc-message` header value (passes invalid `%` sequences through verbatim per spec).
fn decode_message(hdr: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < hdr.len {
        if hdr[i] == '%' && i + 2 < hdr.len {
            let h = hex_val(hdr[i + 1]);
            let l = hex_val(hdr[i + 2]);
            if h >= 0 && l >= 0 {
                out.push(((h << 4) | l) as! u8);
                i += 3;
                continue;
            }
        }
        out.push(hdr[i]);
        i += 1;
    }
}
