// The K standard library: `http.h2` — pure-K RFC 9113 HTTP/2 wire framing,
// connection/stream flow-control & state machine (with CVE-2023-44487 Rapid-Reset
// defense), and RFC 7541 HPACK static + bounded dynamic header compression.

namespace http_h2;

import std;

const PREFACE: const u8[:] = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";

// RFC 9113 §6 Frame Types
const FRAME_DATA:          u8 = 0x0;
const FRAME_HEADERS:       u8 = 0x1;
const FRAME_PRIORITY:      u8 = 0x2;
const FRAME_RST_STREAM:    u8 = 0x3;
const FRAME_SETTINGS:      u8 = 0x4;
const FRAME_PUSH_PROMISE:  u8 = 0x5;
const FRAME_PING:          u8 = 0x6;
const FRAME_GOAWAY:        u8 = 0x7;
const FRAME_WINDOW_UPDATE: u8 = 0x8;
const FRAME_CONTINUATION:  u8 = 0x9;

// Frame Flags
const FLAG_END_STREAM:  u8 = 0x01;
const FLAG_ACK:         u8 = 0x01;
const FLAG_END_HEADERS: u8 = 0x04;
const FLAG_PADDED:      u8 = 0x08;
const FLAG_PRIORITY:    u8 = 0x20;

// RFC 9113 §7 Error Codes
const ERR_NO_ERROR:          i32 = 0x0;
const ERR_PROTOCOL:          i32 = 0x1;
const ERR_INTERNAL:          i32 = 0x2;
const ERR_FLOW_CONTROL:      i32 = 0x3;
const ERR_SETTINGS_TIMEOUT:  i32 = 0x4;
const ERR_STREAM_CLOSED:     i32 = 0x5;
const ERR_FRAME_SIZE:        i32 = 0x6;
const ERR_REFUSED_STREAM:    i32 = 0x7;
const ERR_CANCEL:            i32 = 0x8;
const ERR_COMPRESSION:       i32 = 0x9;
const ERR_ENHANCE_YOUR_CALM: i32 = 0xb;

// RFC 9113 §6.5.2 Settings Identifiers
const SET_HEADER_TABLE_SIZE:      u16 = 0x1;
const SET_ENABLE_PUSH:            u16 = 0x2;
const SET_MAX_CONCURRENT_STREAMS: u16 = 0x3;
const SET_INITIAL_WINDOW_SIZE:    u16 = 0x4;
const SET_MAX_FRAME_SIZE:         u16 = 0x5;
const SET_MAX_HEADER_LIST_SIZE:   u16 = 0x6;

// Protocol Bounds
const DEFAULT_WINDOW:     i64 = 65535;
const MAX_WINDOW:         i64 = 2147483647;
const MIN_MAX_FRAME:      i64 = 16384;
const MAX_MAX_FRAME:      i64 = 16777215;
const DEFAULT_RST_BUDGET: i64 = 100;

// HPACK Header Encoding Modes
const HPACK_INDEX:     i32 = 0;
const HPACK_NO_INDEX:  i32 = 1;
const HPACK_NEVER_IDX: i32 = 2;

// Stream States
const STATE_IDLE:               i32 = 0;
const STATE_OPEN:               i32 = 1;
const STATE_HALF_CLOSED_LOCAL:  i32 = 2;
const STATE_HALF_CLOSED_REMOTE: i32 = 3;
const STATE_CLOSED:             i32 = 4;

fn is_valid_preface(b: const u8[:]) -> bool {
    return b.len >= 24 && b[..24] == PREFACE;
}

fn push_be16(out: u8[>..]&, v: u16) {
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn push_be24(out: u8[>..]&, v: u32) {
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn push_be32(out: u8[>..]&, v: u32) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn read_be16(b: const u8[:], off: i64) -> u16 {
    return (((b[off] as u16) << 8) | b[off + 1]);
}

fn read_be24(b: const u8[:], off: i64) -> u32 {
    return ((b[off] as u32) << 16) | ((b[off + 1] as u32) << 8) | b[off + 2];
}

fn read_be32(b: const u8[:], off: i64) -> u32 {
    return ((b[off] as u32) << 24) |
           ((b[off + 1] as u32) << 16) |
           ((b[off + 2] as u32) << 8) |
           b[off + 3];
}

// ============================================================================
// RFC 9113 Wire Framing
// ============================================================================

struct FrameHeader {
    length:     u32 = 0,
    frame_type: u8  = 0,
    flags:      u8  = 0,
    stream_id:  u32 = 0,
}

fn encode_frame_header(h: FrameHeader, out: u8[>..]&) {
    push_be24(out, h.length & 0xffffff);
    out.push(h.frame_type);
    out.push(h.flags);
    push_be32(out, h.stream_id & 0x7fffffff);
}

fn encode_frame(frame_type: u8, flags: u8, stream_id: u32, payload: const u8[:],
                max_frame_size: i64, out: u8[>..]&) -> bool {
    if max_frame_size < MIN_MAX_FRAME || max_frame_size > MAX_MAX_FRAME { return false; }
    if payload.len > max_frame_size { return false; }
    encode_frame_header(FrameHeader {
        length:     payload.len as! u32,
        frame_type: frame_type,
        flags:      flags,
        stream_id:  stream_id & 0x7fffffff,
    }, out);
    out.append(payload);
    return true;
}

fn decode_frame_header(src: const u8[:], max_frame_size: i64, out: FrameHeader&) -> bool {
    if src.len < 9 || max_frame_size < MIN_MAX_FRAME || max_frame_size > MAX_MAX_FRAME { return false; }
    let ln = read_be24(src, 0);
    if ln > max_frame_size { return false; }
    out = FrameHeader {
        length:     ln,
        frame_type: src[3],
        flags:      src[4],
        stream_id:  read_be32(src, 5) & 0x7fffffff,
    };
    return true;
}

// Decode a complete frame from `src`, returning header and payload byte offset/length.
fn decode_frame(src: const u8[:], max_frame_size: i64, hdr_out: FrameHeader&,
                payload_off: i64&, payload_len: i64&) -> bool {
    if !decode_frame_header(src, max_frame_size, hdr_out) { return false; }
    let plen: i64 = hdr_out.length;
    if 9 + plen > src.len { return false; }
    payload_off = 9;
    payload_len = plen;
    return true;
}

fn encode_settings_param(id: u16, val: u32, out: u8[>..]&) {
    push_be16(out, id);
    push_be32(out, val);
}

fn decode_settings(payload: const u8[:], ids: u16[>..]&, vals: u32[>..]&) -> bool {
    if payload.len % 6 != 0 { return false; }
    var off: i64 = 0;
    while off < payload.len {
        ids.push(read_be16(payload, off));
        vals.push(read_be32(payload, off + 2));
        off += 6;
    }
    return true;
}

fn encode_window_update(stream_id: u32, inc: u32, out: u8[>..]&) -> bool {
    if inc == 0 || inc > MAX_WINDOW { return false; }
    var pay: u8[>..] = [];
    push_be32(pay, inc & 0x7fffffff);
    return encode_frame(FRAME_WINDOW_UPDATE, 0, stream_id, pay[..], MIN_MAX_FRAME, out);
}

fn decode_window_update(payload: const u8[:]) -> u32, bool {
    if payload.len != 4 { return 0, false; }
    let inc = read_be32(payload, 0) & 0x7fffffff;
    if inc == 0 { return 0, false; }
    return inc, true;
}

fn encode_rst_stream(stream_id: u32, err_code: i32, out: u8[>..]&) -> bool {
    if stream_id == 0 { return false; }
    var pay: u8[>..] = [];
    push_be32(pay, err_code as! u32);
    return encode_frame(FRAME_RST_STREAM, 0, stream_id, pay[..], MIN_MAX_FRAME, out);
}

fn decode_rst_stream(payload: const u8[:]) -> u32, bool {
    if payload.len != 4 { return 0, false; }
    return read_be32(payload, 0), true;
}

fn encode_goaway(last_stream_id: u32, err_code: i32, debug: const u8[:], out: u8[>..]&) -> bool {
    var pay: u8[>..] = [];
    push_be32(pay, last_stream_id & 0x7fffffff);
    push_be32(pay, err_code as! u32);
    pay.append(debug);
    return encode_frame(FRAME_GOAWAY, 0, 0, pay[..], MIN_MAX_FRAME, out);
}

fn decode_goaway(payload: const u8[:], last_sid: u32&, err_code: u32&) -> bool {
    if payload.len < 8 { return false; }
    last_sid = read_be32(payload, 0) & 0x7fffffff;
    err_code = read_be32(payload, 4);
    return true;
}

fn encode_ping(ack: bool, opaque8: const u8[:], out: u8[>..]&) -> bool {
    if opaque8.len != 8 { return false; }
    return encode_frame(FRAME_PING, if ack { FLAG_ACK } else { 0 }, 0, opaque8, MIN_MAX_FRAME, out);
}

// ============================================================================
// RFC 7541 HPACK Static & Bounded Dynamic Header Compression
// ============================================================================

// All 61 RFC 7541 Appendix A static table entries (`name\tvalue\n`).
const STATIC_TABLE_DATA: const u8[:] = ":authority\t\n:method\tGET\n:method\tPOST\n:path\t/\n:path\t/index.html\n:scheme\thttp\n:scheme\thttps\n:status\t200\n:status\t204\n:status\t206\n:status\t304\n:status\t400\n:status\t404\n:status\t500\naccept-charset\t\naccept-encoding\tgzip, deflate\naccept-language\t\naccept-ranges\t\naccept\t\naccess-control-allow-origin\t\nage\t\nallow\t\nauthorization\t\ncache-control\t\ncontent-disposition\t\ncontent-encoding\t\ncontent-language\t\ncontent-length\t\ncontent-location\t\ncontent-range\t\ncontent-type\t\ncookie\t\ndate\t\netag\t\nexpect\t\nexpires\t\nfrom\t\nhost\t\nif-match\t\nif-modified-since\t\nif-none-match\t\nif-range\t\nif-unmodified-since\t\nlast-modified\t\nlink\t\nlocation\t\nmax-forwards\t\nproxy-authenticate\t\nproxy-authorization\t\nrange\t\nreferer\t\nrefresh\t\nretry-after\t\nserver\t\nset-cookie\t\nstrict-transport-security\t\ntransfer-encoding\t\nuser-agent\t\nvary\t\nvia\t\nwww-authenticate\t\n";

fn static_table_get(idx: i64, name_out: u8[>..]&, val_out: u8[>..]&) -> bool {
    var row: i64 = 1;
    var pos: i64 = 0;
    while pos < STATIC_TABLE_DATA.len {
        let start = pos;
        var tab: i64 = -1;
        while pos < STATIC_TABLE_DATA.len && STATIC_TABLE_DATA[pos] != '\n' {
            if STATIC_TABLE_DATA[pos] == '\t' { tab = pos; }
            pos += 1;
        }
        if row == idx {
            name_out.append(STATIC_TABLE_DATA[start..tab]);
            val_out.append(STATIC_TABLE_DATA[tab + 1..pos]);
            return true;
        }
        row += 1;
        pos += 1;
    }
    return false;
}

// RFC 7541 §5.1 integer encoding with N-bit prefix (`prefix_bits` in 1..8).
fn hpack_encode_int(prefix_bits: i32, first_mask: u8, value: i64, out: u8[>..]&) -> bool {
    if prefix_bits < 1 || prefix_bits > 8 || value < 0 { return false; }
    let max_p: i64 = (1 << prefix_bits) - 1;
    if value < max_p {
        out.push(first_mask | (value as! u8));
        return true;
    }
    out.push(first_mask | (max_p as! u8));
    var rem = value - max_p;
    while rem >= 128 {
        out.push(((rem & 0x7f) | 0x80) as! u8);
        rem >>= 7;
    }
    out.push(rem as! u8);
    return true;
}

// RFC 7541 §5.1 integer decoding with strict 56-bit overflow guard.
fn hpack_decode_int(src: const u8[:], pos: i64&, prefix_bits: i32) -> i64, bool {
    if prefix_bits < 1 || prefix_bits > 8 || pos < 0 || pos >= src.len { return 0, false; }
    let mask: i64 = (1 << prefix_bits) - 1;
    var val: i64 = src[pos] & mask;
    pos += 1;
    if val < mask { return val, true; }
    var shift: i64 = 0;
    while pos < src.len {
        let b = src[pos];
        pos += 1;
        if shift > 56 { return 0, false; }
        let chunk: i64 = (b & 0x7f);
        val += chunk << shift;
        if (b & 0x80) == 0 { return val, true; }
        shift += 7;
    }
    return 0, false;
}

struct DynEntry {
    n_off: i64 = 0,
    n_len: i64 = 0,
    v_off: i64 = 0,
    v_len: i64 = 0,
}

root struct HpackTable {
    max_size: i64           = 4096,
    cur_size: i64           = 0,
    pool:     u8[>..]       = [],
    entries:  DynEntry[>..] = [],
}

fn hpack_table_init(t: HpackTable&, max_size: i64 = 4096) {
    t.max_size = if max_size < 0 { 0 } else { max_size };
    t.cur_size = 0;
    t.pool.clear();
    t.entries.clear();
}

fn hpack_evict(t: HpackTable&) {
    // Oldest entries sit at index 0; newest sits at `entries.len - 1`.
    var drop: i64 = 0;
    while drop < t.entries.len && t.cur_size > t.max_size {
        let e = t.entries[drop];
        t.cur_size -= e.n_len + e.v_len + 32;
        drop += 1;
    }
    if drop > 0 {
        let remain = t.entries.len - drop;
        for i in remain { t.entries[i] = t.entries[drop + i]; }
        t.entries.resize(remain);
        if remain == 0 { t.pool.clear(); }
    }
}

fn hpack_table_set_max(t: HpackTable&, max_size: i64) {
    t.max_size = if max_size < 0 { 0 } else { max_size };
    hpack_evict(t);
}

// Insert `(name, val)` into the dynamic table (RFC 7541 §4.1: 32-byte per-entry overhead).
fn hpack_table_insert(t: HpackTable&, name: const u8[:], val: const u8[:]) {
    let esize = name.len + val.len + 32;
    if esize > t.max_size {
        t.entries.clear();
        t.pool.clear();
        t.cur_size = 0;
        return;
    }
    t.cur_size += esize;
    let no = t.pool.len;
    t.pool.append(name);
    let vo = t.pool.len;
    t.pool.append(val);
    t.entries.push(DynEntry { n_off: no, n_len: name.len, v_off: vo, v_len: val.len });
    hpack_evict(t);
}

// Lookup 1-based HPACK index (1..61 = static table, 62+ = dynamic table newest-first).
fn hpack_table_get(t: HpackTable&, idx: i64, name_out: u8[>..]&, val_out: u8[>..]&) -> bool {
    if idx <= 61 { return static_table_get(idx, name_out, val_out); }
    let d_off = idx - 62;
    if d_off >= t.entries.len { return false; }
    let e = t.entries[t.entries.len - 1 - d_off];
    name_out.append(t.pool[e.n_off..e.n_off + e.n_len]);
    val_out.append(t.pool[e.v_off..e.v_off + e.v_len]);
    return true;
}

fn hpack_find_match(t: HpackTable&, name: const u8[:], val: const u8[:],
                    exact_idx: i64&, name_idx: i64&) {
    exact_idx = 0;
    name_idx = 0;
    var sn: u8[>..] = [];
    var sv: u8[>..] = [];
    for idx in 1..62 {
        sn.clear();
        sv.clear();
        let _ = static_table_get(idx, sn, sv);
        if sn[..] == name {
            if name_idx == 0 { name_idx = idx; }
            if sv[..] == val {
                exact_idx = idx;
                return;
            }
        }
    }
    for d in t.entries.len {
        let e = t.entries[t.entries.len - 1 - d];
        let en = t.pool[e.n_off..e.n_off + e.n_len];
        let ev = t.pool[e.v_off..e.v_off + e.v_len];
        if en == name {
            if name_idx == 0 { name_idx = 62 + d; }
            if ev == val {
                exact_idx = 62 + d;
                return;
            }
        }
    }
}

// RFC 7541 Appendix B canonical Huffman bit lengths for symbols 0..255.
const HPACK_HUFF_LENS: u8[256] = [
    13, 23, 28, 28, 28, 28, 28, 28, 28, 24, 30, 28, 28, 30, 28, 28,
    28, 28, 28, 28, 28, 28, 30, 28, 28, 28, 28, 28, 28, 28, 28, 28,
    6, 10, 10, 12, 13, 6, 8, 11, 10, 10, 8, 11, 8, 6, 6, 6,
    5, 5, 5, 6, 6, 6, 6, 6, 6, 6, 7, 8, 15, 6, 12, 10,
    13, 6, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    7, 7, 7, 7, 7, 7, 7, 7, 8, 7, 8, 13, 19, 13, 14, 6,
    15, 5, 6, 5, 6, 5, 6, 6, 6, 5, 7, 7, 6, 6, 6, 5,
    6, 7, 6, 5, 5, 6, 7, 7, 7, 7, 7, 15, 11, 14, 13, 28,
    20, 22, 20, 20, 22, 22, 22, 23, 22, 23, 23, 23, 23, 23, 24, 23,
    24, 24, 22, 23, 24, 23, 23, 23, 23, 21, 22, 23, 22, 23, 23, 24,
    22, 21, 20, 22, 22, 23, 23, 21, 23, 22, 22, 24, 21, 22, 23, 23,
    21, 21, 22, 21, 23, 22, 23, 23, 20, 22, 22, 22, 23, 22, 22, 23,
    26, 26, 20, 19, 22, 23, 22, 25, 26, 26, 26, 27, 27, 26, 24, 25,
    19, 21, 26, 27, 27, 26, 27, 24, 21, 21, 26, 26, 28, 27, 27, 27,
    20, 24, 20, 21, 22, 21, 21, 23, 22, 22, 25, 25, 24, 24, 26, 23,
    26, 27, 26, 26, 27, 27, 27, 27, 27, 28, 27, 27, 27, 27, 27, 26,
];

struct HuffTable {
    codes:    u32[256] = [0; 256],
    min_code: u32[31]  = [0; 31],
    count:    u32[31]  = [0; 31],
    offset:   i32[31]  = [0; 31],
    syms:     u8[256]  = [0; 256],
}

fn huff_build_table() -> HuffTable {
    var ht = HuffTable { .. };
    var code:     u32 = 0;
    var prev_len: i64 = 0;
    var idx:      i32 = 0;
    for blen in 5..31 {
        ht.offset[blen] = idx;
        var first = true;
        var cnt: u32 = 0;
        for sym in 256 {
            if HPACK_HUFF_LENS[sym] == blen {
                if prev_len > 0 { code <<= ((blen - prev_len) as! u32); }
                if first {
                    ht.min_code[blen] = code;
                    first = false;
                }
                ht.codes[sym] = code;
                ht.syms[idx] = sym as! u8;
                idx += 1;
                code += 1;
                cnt += 1;
                prev_len = blen;
            }
        }
        ht.count[blen] = cnt;
    }
    return ht;
}

// RFC 7541 Appendix B Huffman-encode `src` into `out` (MSB-first + EOS 1-bit padding).
fn hpack_huffman_encode(src: const u8[:], out: u8[>..]&) {
    let ht = huff_build_table();
    var acc:   u64 = 0;
    var nbits: i32 = 0;
    for i in src.len {
        let sym = src[i];
        let blen: i32 = HPACK_HUFF_LENS[sym];
        acc = (acc << (blen as! u64)) | ht.codes[sym];
        nbits += blen;
        while nbits >= 8 {
            nbits -= 8;
            out.push(((acc >> (nbits as! u64)) & 0xff) as! u8);
        }
    }
    if nbits > 0 {
        let pbits: u64 = (8 - nbits) as! u64;
        let last = ((acc << pbits) | ((1 << pbits) - 1)) & 0xff;
        out.push(last as! u8);
    }
}

// RFC 7541 §5.2 strict Huffman decoder: rejects non-EOS padding, >=8-bit overlong padding, and explicit EOS.
fn hpack_huffman_decode(src: const u8[:], out: u8[>..]&) -> bool {
    let ht = huff_build_table();
    var code: u32 = 0;
    var blen: i32 = 0;
    for i in src.len {
        let b = src[i];
        var bit: i32 = 7;
        while bit >= 0 {
            let bbit: u32 = ((b >> (bit as! u8)) & 1);
            code = (code << 1) | bbit;
            blen += 1;
            if blen > 30 { return false; }
            let cnt = ht.count[blen];
            if cnt > 0 && code >= ht.min_code[blen] && code < ht.min_code[blen] + cnt {
                let sidx = ht.offset[blen] + ((code - ht.min_code[blen]) as! i32);
                out.push(ht.syms[sidx]);
                code = 0;
                blen = 0;
            }
            bit -= 1;
        }
    }
    if blen >= 8 { return false; }
    if blen > 0 {
        let one:      u32 = 1;
        let pad_mask: u32 = (one << (blen as! u32)) - 1;
        if code != pad_mask { return false; }
    }
    return true;
}

fn hpack_encode_str_raw(s: const u8[:], out: u8[>..]&) {
    let _ = hpack_encode_int(7, 0x00, s.len, out);
    out.append(s);
}

fn hpack_encode_str_huffman(s: const u8[:], out: u8[>..]&) {
    var hbuf: u8[>..] = [];
    hpack_huffman_encode(s, hbuf);
    let _ = hpack_encode_int(7, 0x80, hbuf.len, out);
    out.append(hbuf[..]);
}

fn hpack_decode_str_raw(src: const u8[:], pos: i64&, out: u8[>..]&) -> bool {
    if pos >= src.len { return false; }
    let is_huff = (src[pos] & 0x80) != 0;
    let slen, ok = hpack_decode_int(src, pos, 7);
    if !ok || slen < 0 || pos + slen > src.len { return false; }
    let raw = src[pos..pos + slen];
    pos += slen;
    if is_huff { return hpack_huffman_decode(raw, out); }
    out.append(raw);
    return true;
}

// Encode one header field using RFC 7541 indexed or literal representations.
fn hpack_encode_header(t: HpackTable&, name: const u8[:], val: const u8[:],
                       mode: i32, out: u8[>..]&) {
    var exact_idx: i64 = 0;
    var name_idx:  i64 = 0;
    hpack_find_match(t, name, val, exact_idx, name_idx);
    if exact_idx > 0 && mode != HPACK_NEVER_IDX {
        let _ = hpack_encode_int(7, 0x80, exact_idx, out);
        return;
    }
    let pbits: i32 = if mode == HPACK_INDEX { 6 } else { 4 };
    let mask:  u8  = if mode == HPACK_INDEX { 0x40 } else if mode == HPACK_NEVER_IDX { 0x10 } else { 0x00 };
    let _ = hpack_encode_int(pbits, mask, name_idx, out);
    if name_idx == 0 { hpack_encode_str_raw(name, out); }
    hpack_encode_str_raw(val, out);
    if mode == HPACK_INDEX { hpack_table_insert(t, name, val); }
}

root struct HeaderList {
    pool:    u8[>..]       = [],
    entries: DynEntry[>..] = [],
}

fn header_list_clear(h: HeaderList&) {
    h.pool.clear();
    h.entries.clear();
}

fn header_list_push(h: HeaderList&, name: const u8[:], val: const u8[:]) {
    let no = h.pool.len;
    h.pool.append(name);
    let vo = h.pool.len;
    h.pool.append(val);
    h.entries.push(DynEntry { n_off: no, n_len: name.len, v_off: vo, v_len: val.len });
}

fn header_name(h: HeaderList&, idx: i64) -> const u8[:] {
    let e = h.entries[idx];
    return h.pool[e.n_off..e.n_off + e.n_len];
}

fn header_val(h: HeaderList&, idx: i64) -> const u8[:] {
    let e = h.entries[idx];
    return h.pool[e.v_off..e.v_off + e.v_len];
}

// Decode an RFC 7541 header block into `out`, enforcing max header count & total byte limits.
fn hpack_decode_block(t: HpackTable&, src: const u8[:], out: HeaderList&,
                      max_headers: i64 = 256, max_bytes: i64 = 65536) -> bool {
    header_list_clear(out);
    var pos:   i64     = 0;
    var bytes: i64     = 0;
    var nm:    u8[>..] = [];
    var vl:    u8[>..] = [];
    while pos < src.len {
        let b = src[pos];
        if (b & 0x80) != 0 {
            // Indexed Header Field (§6.1)
            let idx, ok = hpack_decode_int(src, pos, 7);
            if !ok || idx <= 0 { return false; }
            nm.clear();
            vl.clear();
            if !hpack_table_get(t, idx, nm, vl) { return false; }
            bytes += nm.len + vl.len;
            if out.entries.len >= max_headers || bytes > max_bytes { return false; }
            header_list_push(out, nm[..], vl[..]);
        } else if (b & 0xe0) == 0x20 {
            // Dynamic Table Size Update (§6.3)
            let nsz, ok = hpack_decode_int(src, pos, 5);
            if !ok || nsz > 65536 { return false; }
            hpack_table_set_max(t, nsz);
        } else {
            // Literal Header Field (§6.2.1 incremental / §6.2.2 without / §6.2.3 never)
            let is_inc = (b & 0xc0) == 0x40;
            let pbits: i32 = if is_inc { 6 } else { 4 };
            let nidx, ok_i = hpack_decode_int(src, pos, pbits);
            if !ok_i { return false; }
            nm.clear();
            vl.clear();
            if nidx > 0 {
                var dummy: u8[>..] = [];
                if !hpack_table_get(t, nidx, nm, dummy) { return false; }
            } else {
                if !hpack_decode_str_raw(src, pos, nm) { return false; }
            }
            if !hpack_decode_str_raw(src, pos, vl) { return false; }
            bytes += nm.len + vl.len;
            if out.entries.len >= max_headers || bytes > max_bytes { return false; }
            header_list_push(out, nm[..], vl[..]);
            if is_inc { hpack_table_insert(t, nm[..], vl[..]); }
        }
    }
    return true;
}

// ============================================================================
// RFC 9113 Stream State Machine, Flow Control & CVE-2023-44487 Rapid-Reset Defense
// ============================================================================

struct H2Stream {
    id:       u32 = 0,
    state:    i32 = STATE_IDLE,
    send_win: i64 = DEFAULT_WINDOW,
    recv_win: i64 = DEFAULT_WINDOW,
}

root struct H2Conn {
    is_client:      bool          = true,
    send_win:       i64           = DEFAULT_WINDOW,
    recv_win:       i64           = DEFAULT_WINDOW,
    init_win:       i64           = DEFAULT_WINDOW,
    max_concurrent: i64           = 100,
    max_frame_size: i64           = MIN_MAX_FRAME,
    last_local_id:  u32           = 0,
    last_remote_id: u32           = 0,
    rst_count:      i64           = 0,
    rst_budget:     i64           = DEFAULT_RST_BUDGET,
    streams:        H2Stream[>..] = [],
}

fn h2_init(c: H2Conn&, is_client: bool, max_concurrent: i64 = 100,
           max_frame_size: i64 = MIN_MAX_FRAME, rst_budget: i64 = DEFAULT_RST_BUDGET) {
    c.is_client = is_client;
    c.send_win = DEFAULT_WINDOW;
    c.recv_win = DEFAULT_WINDOW;
    c.init_win = DEFAULT_WINDOW;
    c.max_concurrent = if max_concurrent < 1 { 1 } else { max_concurrent };
    c.max_frame_size = if max_frame_size < MIN_MAX_FRAME { MIN_MAX_FRAME }
        else if max_frame_size > MAX_MAX_FRAME { MAX_MAX_FRAME }
        else { max_frame_size };
    c.last_local_id = 0;
    c.last_remote_id = 0;
    c.rst_count = 0;
    c.rst_budget = if rst_budget < 1 { 1 } else { rst_budget };
    c.streams.clear();
}

fn h2_find_stream(c: H2Conn&, stream_id: u32) -> i64 {
    for i in c.streams.len {
        if c.streams[i].id == stream_id { return i; }
    }
    return -1;
}

fn h2_active_streams(c: H2Conn&) -> i64 {
    var cnt: i64 = 0;
    for i in c.streams.len {
        if c.streams[i].state != STATE_CLOSED { cnt += 1; }
    }
    return cnt;
}

// Open a new stream enforcing RFC 9113 §5.1.1 odd/even parity, strict monotonicity, and concurrency cap.
fn h2_open_stream(c: H2Conn&, stream_id: u32, is_local: bool) -> i32 {
    if stream_id == 0 { return ERR_PROTOCOL; }
    let expect_odd = if is_local { c.is_client } else { !c.is_client };
    if ((stream_id & 1) == 1) != expect_odd { return ERR_PROTOCOL; }
    let prev = if is_local { c.last_local_id } else { c.last_remote_id };
    if stream_id <= prev { return ERR_PROTOCOL; }
    if h2_active_streams(c) >= c.max_concurrent { return ERR_REFUSED_STREAM; }
    if is_local { c.last_local_id = stream_id; } else { c.last_remote_id = stream_id; }
    c.streams.push(H2Stream {
        id:       stream_id,
        state:    STATE_OPEN,
        send_win: c.init_win,
        recv_win: c.init_win,
    });
    return ERR_NO_ERROR;
}

// Consume `n` flow-control bytes from both connection and stream send windows.
fn h2_consume_send_window(c: H2Conn&, stream_id: u32, n: i64) -> bool {
    if n < 0 || n > c.send_win { return false; }
    let idx = h2_find_stream(c, stream_id);
    if idx < 0 || c.streams[idx].state == STATE_CLOSED || n > c.streams[idx].send_win { return false; }
    c.send_win -= n;
    c.streams[idx].send_win -= n;
    return true;
}

// Apply an RFC 9113 §6.9.1 WINDOW_UPDATE increment to connection (`stream_id == 0`) or a stream.
fn h2_apply_window_update(c: H2Conn&, stream_id: u32, inc: u32) -> i32 {
    if inc == 0 { return ERR_PROTOCOL; }
    let delta: i64 = inc;
    if stream_id == 0 {
        if delta > MAX_WINDOW - c.send_win { return ERR_FLOW_CONTROL; }
        c.send_win += delta;
        return ERR_NO_ERROR;
    }
    let idx = h2_find_stream(c, stream_id);
    if idx < 0 { return ERR_STREAM_CLOSED; }
    if delta > MAX_WINDOW - c.streams[idx].send_win { return ERR_FLOW_CONTROL; }
    c.streams[idx].send_win += delta;
    return ERR_NO_ERROR;
}

// Transition stream state on END_STREAM flag (OPEN -> HALF_CLOSED -> CLOSED).
fn h2_end_stream(c: H2Conn&, stream_id: u32, is_local: bool) -> i32 {
    let idx = h2_find_stream(c, stream_id);
    if idx < 0 { return ERR_STREAM_CLOSED; }
    let st = c.streams[idx].state;
    if st == STATE_CLOSED { return ERR_STREAM_CLOSED; }
    if st == STATE_OPEN {
        c.streams[idx].state = if is_local { STATE_HALF_CLOSED_LOCAL } else { STATE_HALF_CLOSED_REMOTE };
        return ERR_NO_ERROR;
    }
    if (st == STATE_HALF_CLOSED_LOCAL && !is_local) || (st == STATE_HALF_CLOSED_REMOTE && is_local) {
        c.streams[idx].state = STATE_CLOSED;
        return ERR_NO_ERROR;
    }
    return ERR_STREAM_CLOSED;
}

// Handle RST_STREAM with CVE-2023-44487 Rapid-Reset budget enforcement.
fn h2_reset_stream(c: H2Conn&, stream_id: u32) -> i32 {
    let idx = h2_find_stream(c, stream_id);
    if idx < 0 { return ERR_PROTOCOL; }
    c.streams[idx].state = STATE_CLOSED;
    c.rst_count += 1;
    if c.rst_count > c.rst_budget { return ERR_ENHANCE_YOUR_CALM; }
    return ERR_NO_ERROR;
}
