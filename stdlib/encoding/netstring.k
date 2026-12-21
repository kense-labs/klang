// The K standard library: `encoding.netstring` — pure-K DJB Netstring
// (`<len>:<payload>,`) encoder and streaming decoder with formally verified
// wire-length and frame-boundary invariants.

namespace netstring;

import std;

fn ns_wire_len(digits: i64, payload_len: i64) -> i64
    requires 1 <= digits && digits <= 10 && 0 <= payload_len && payload_len <= 100000000
    ensures exact: result == digits + 1 + payload_len + 1 && result >= 3
{
    return digits + 1 + payload_len + 1;
}

fn ns_payload_end(start: i64, payload_len: i64) -> i64
    requires 0 <= start && start <= 100000000 && 0 <= payload_len && payload_len <= 100000000
    ensures exact: result == start + payload_len && result >= start
{
    return start + payload_len;
}

fn ns_has_complete_frame(total_len: i64, payload_start: i64, payload_len: i64) -> bool
    requires 0 <= total_len && total_len <= 100000000 && 0 <= payload_start && payload_start <= 100000000 && 0 <= payload_len && payload_len <= 100000000
    ensures exact: result == (payload_start + payload_len + 1 <= total_len)
{
    return payload_start + payload_len + 1 <= total_len;
}

fn encode(payload: const u8[:], out: u8[>..]&) -> i64 {
    let before = out.len;
    format(out, payload.len);
    let digits = out.len - before;
    out.push(':');
    out.append(payload);
    out.push(',');
    return ns_wire_len(digits, payload.len);
}

fn decode_one(raw: const u8[:], pos: i64, out: u8[>..]&, next_pos: i64&) -> bool {
    if pos < 0 || pos >= raw.len { return false; }
    var p = pos;
    var plen:   i64 = 0;
    var digits: i64 = 0;
    while p < raw.len && raw[p] >= '0' && raw[p] <= '9' {
        if digits == 1 && plen == 0 { return false; } // Leading zero forbidden by DJB spec
        if digits >= 9 { return false; }
        plen = plen * 10 + (raw[p] - '0');
        digits += 1;
        p += 1;
    }
    if digits == 0 || p >= raw.len || raw[p] != ':' { return false; }
    let start = p + 1;
    if !ns_has_complete_frame(raw.len, start, plen) { return false; }
    let end = ns_payload_end(start, plen);
    if raw[end] != ',' { return false; }
    out.append(raw[start..end]);
    next_pos = end + 1;
    return true;
}

fn count_frames(raw: const u8[:]) -> i64 {
    var pos:     i64     = 0;
    var cnt:     i64     = 0;
    var scratch: u8[>..] = [];
    while pos < raw.len {
        scratch.clear();
        var np: i64 = 0;
        if !decode_one(raw, pos, scratch, np) { return -1; }
        pos = np;
        cnt += 1;
    }
    return cnt;
}
