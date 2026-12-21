// The K standard library: `net.stomp` — pure-K STOMP 1.2 messaging frame codec
// with header value escaping (`\r`, `\n`, `\c`, `\\`), NUL framing, and formally
// verified frame bounds invariants.

namespace stomp;

import std;

const STOMP_CONNECT:    i32 = 0;
const STOMP_CONNECTED:  i32 = 1;
const STOMP_SEND:       i32 = 2;
const STOMP_SUBSCRIBE:  i32 = 3;
const STOMP_MESSAGE:    i32 = 4;
const STOMP_ACK:        i32 = 5;
const STOMP_DISCONNECT: i32 = 6;
const STOMP_ERROR:      i32 = 7;

root struct Frame {
    cmd:      u8[>..]  = [],
    hdr_pool: u8[>..]  = [],
    k_offs:   i64[>..] = [],
    k_lens:   i64[>..] = [],
    v_offs:   i64[>..] = [],
    v_lens:   i64[>..] = [],
    body:     u8[>..]  = [],
}

fn stomp_valid_cmd_id(id: i32) -> bool
    ensures valid: result == (id >= 0 && id <= 7)
{
    return id >= 0 && id <= 7;
}

fn stomp_frame_body_len(frame_len: i64, body_off: i64) -> i64
    requires 0 <= frame_len && frame_len <= 100000000 && 0 <= body_off && body_off <= frame_len
    ensures bounded: 0 <= result && result <= frame_len && result == frame_len - body_off
{
    return frame_len - body_off;
}

fn stomp_escape_worst_len(raw_len: i64) -> i64
    requires 0 <= raw_len && raw_len <= 100000000
    ensures bounded: result == raw_len * 2 && result >= raw_len
{
    return raw_len * 2;
}

fn reset(f: Frame&) {
    f.cmd.clear();
    f.hdr_pool.clear();
    f.k_offs.clear();
    f.k_lens.clear();
    f.v_offs.clear();
    f.v_lens.clear();
    f.body.clear();
}

fn set_command(f: Frame&, cmd: const u8[:]) {
    f.cmd.clear();
    f.cmd.append(cmd);
}

fn add_header(f: Frame&, key: const u8[:], val: const u8[:]) {
    let ko = f.hdr_pool.len;
    f.hdr_pool.append(key);
    let vo = f.hdr_pool.len;
    f.hdr_pool.append(val);
    f.k_offs.push(ko);
    f.k_lens.push(key.len);
    f.v_offs.push(vo);
    f.v_lens.push(val.len);
}

fn set_body(f: Frame&, body: const u8[:]) {
    f.body.clear();
    f.body.append(body);
}

fn get_header(f: const Frame&, key: const u8[:], out: u8[>..]&) -> bool {
    for i in f.k_offs.len {
        let ko = f.k_offs[i];
        if f.hdr_pool[ko..ko + f.k_lens[i]] == key {
            let vo = f.v_offs[i];
            out.append(f.hdr_pool[vo..vo + f.v_lens[i]]);
            return true;
        }
    }
    return false;
}

fn escape_header(raw: const u8[:], out: u8[>..]&) {
    for c in raw {
        if c == '\r' { out.append("\\r"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == ':' { out.append("\\c"); }
        else if c == '\\' { out.append("\\\\"); }
        else { out.push(c); }
    }
}

fn unescape_header(raw: const u8[:], out: u8[>..]&) -> bool {
    var i: i64 = 0;
    while i < raw.len {
        if raw[i] == '\\' {
            if i + 1 >= raw.len { return false; }
            let nc = raw[i + 1];
            if nc == 'r' { out.push('\r'); }
            else if nc == 'n' { out.push('\n'); }
            else if nc == 'c' { out.push(':'); }
            else if nc == '\\' { out.push('\\'); }
            else { return false; }
            i += 2;
        } else {
            out.push(raw[i]);
            i += 1;
        }
    }
    return true;
}

fn encode_frame(f: const Frame&, out: u8[>..]&) -> bool {
    if f.cmd.len == 0 { return false; }
    out.append(f.cmd[..]);
    out.push('\n');
    for i in f.k_offs.len {
        let ko = f.k_offs[i];
        let vo = f.v_offs[i];
        escape_header(f.hdr_pool[ko..ko + f.k_lens[i]], out);
        out.push(':');
        escape_header(f.hdr_pool[vo..vo + f.v_lens[i]], out);
        out.push('\n');
    }
    out.push('\n');
    out.append(f.body[..]);
    out.push(0);
    return true;
}

fn decode_frame(raw: const u8[:], out: Frame&) -> bool {
    reset(out);
    var nul: i64 = -1;
    for i in raw.len {
        if raw[i] == 0 { nul = i; break; }
    }
    if nul <= 0 { return false; }
    var pos: i64 = 0;
    var eol = pos;
    while eol < nul && raw[eol] != '\n' { eol += 1; }
    if eol == pos || eol >= nul { return false; }
    let cmd_end = if eol > pos && raw[eol - 1] == '\r' { eol - 1 } else { eol };
    out.cmd.append(raw[pos..cmd_end]);
    pos = eol + 1;
    while pos < nul {
        if raw[pos] == '\n' { pos += 1; break; }
        var le = pos;
        while le < nul && raw[le] != '\n' { le += 1; }
        if le >= nul { return false; }
        let line_end = if le > pos && raw[le - 1] == '\r' { le - 1 } else { le };
        var colon: i64 = -1;
        var j = pos;
        while j < line_end {
            if raw[j] == ':' { colon = j; break; }
            j += 1;
        }
        if colon <= pos { return false; }
        var uk: u8[>..] = [];
        var uv: u8[>..] = [];
        if !unescape_header(raw[pos..colon], uk) { return false; }
        if !unescape_header(raw[colon + 1..line_end], uv) { return false; }
        add_header(out, uk[..], uv[..]);
        pos = le + 1;
    }
    let blen = stomp_frame_body_len(nul, pos);
    if blen > 0 { out.body.append(raw[pos..pos + blen]); }
    return true;
}
