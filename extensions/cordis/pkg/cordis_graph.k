// Pure-K Cordis provider catalog, content-addressed graph resolver, lock
// verifier, and `resolve` CLI engine. Zero C or C++ dependencies.

namespace cordis_graph;

import std;
import os;
import json;

// ---- String / byte helpers --------------------------------------------------

struct Span {
    off: i64 = 0,
    len: i64 = 0,
}

fn span_str(pool: const u8[:], s: Span) -> const u8[:] {
    pool[s.off..(s.off + s.len)]
}

fn pool_put(pool: u8[>..]&, s: const u8[:]) -> Span {
    let o = pool.len;
    pool.append(s);
    Span { off: o, len: s.len }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    a == b
}

fn bytes_cmp(a: const u8[:], b: const u8[:]) -> i64 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in 0..n {
        if a[i] != b[i] {
            return if a[i] < b[i] { -1 } else { 1 };
        }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn has_nul(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] == 0 { return true; }
    }
    false
}

fn is_text(s: const u8[:]) -> bool {
    s.len > 0 && !has_nul(s)
}

fn is_name(s: const u8[:]) -> bool {
    if s.len == 0 { return false; }
    for i in 0..s.len {
        let c = s[i];
        let ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
        if !ok { return false; }
    }
    true
}

fn to_lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn is_alpha_ascii(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

// ---- UTF-8 safe JSON quoting ------------------------------------------------

fn utf8_seq_len(s: const u8[:], i: i64) -> i64 {
    let c = s[i];
    if c < 0x80 { return 1; }
    if (c & 0xE0) == 0xC0 {
        if i + 2 <= s.len && (s[i + 1] & 0xC0) == 0x80 && c >= 0xC2 { return 2; }
        return 0;
    }
    if (c & 0xF0) == 0xE0 {
        if i + 3 <= s.len && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80 {
            let cp = (((c & 0x0F) as u32) << 12) | (((s[i + 1] & 0x3F) as u32) << 6) | (s[i + 2] & 0x3F);
            if cp >= 0x800 && !(cp >= 0xD800 && cp <= 0xDFFF) { return 3; }
        }
        return 0;
    }
    if (c & 0xF8) == 0xF0 {
        if i + 4 <= s.len && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80 && (s[i + 3] & 0xC0) == 0x80 {
            let cp = (((c & 0x07) as u32) << 18) | (((s[i + 1] & 0x3F) as u32) << 12) |
                     (((s[i + 2] & 0x3F) as u32) << 6) | (s[i + 3] & 0x3F);
            if cp >= 0x10000 && cp <= 0x10FFFF { return 4; }
        }
        return 0;
    }
    0
}

fn json_quote(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    let hex = "0123456789abcdef";
    var i: i64 = 0;
    while i < s.len {
        let run = i;
        while i < s.len {
            let c = s[i];
            if c < 0x20 || c >= 0x80 || c == '"' || c == '\\' { break; }
            i += 1;
        }
        if i > run { out.append(s[run..i]); }
        if i >= s.len { break; }
        let c = s[i];
        if c >= 0x80 {
            let seq = utf8_seq_len(s, i);
            if seq == 0 {
                out.append("\\ufffd");
                i += 1;
            } else {
                out.append(s[i..(i + seq)]);
                i += seq;
            }
            continue;
        }
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == 8 { out.append("\\b"); }
        else if c == 12 { out.append("\\f"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else {
            out.append("\\u00");
            out.push(hex[(c >> 4) as i64]);
            out.push(hex[(c & 15) as i64]);
        }
        i += 1;
    }
    out.push('"');
}

fn json_member_str(out: u8[>..]&, comma: bool, k: const u8[:], v: const u8[:]) {
    if comma { out.push(','); }
    json_quote(out, k);
    out.push(':');
    json_quote(out, v);
}

fn json_member_i64(out: u8[>..]&, comma: bool, k: const u8[:], v: i64) {
    if comma { out.push(','); }
    json_quote(out, k);
    out.push(':');
    format(out, v);
}

fn json_key(out: u8[>..]&, comma: bool, k: const u8[:]) {
    if comma { out.push(','); }
    json_quote(out, k);
    out.push(':');
}

// ---- FIPS 180-4 SHA-256 (one-shot and streaming file digest) ----------------

const SHA256_K: u32[64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

struct Sha256State {
    h:      u32[8] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19],
    buf:    u8[64] = [0; 64],
    used:   i64    = 0,
    length: u64    = 0,
}

fn sha256_compress_block(st: Sha256State&, blk: const u8[:]) {
    if blk.len < 64 { return; }
    var w: u32[64] = [0; 64];
    for i in 0..16 {
        let p = i * 4;
        w[i] = ((blk[p] as u32) << 24) |
               ((blk[p + 1] as u32) << 16) |
               ((blk[p + 2] as u32) << 8) |
               blk[p + 3];
    }
    for i in 16..64 {
        let x = w[i - 15];
        let y = w[i - 2];
        let s0 = rotr(x, 7) ^ rotr(x, 18) ^ (x >> 3);
        let s1 = rotr(y, 17) ^ rotr(y, 19) ^ (y >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    var a = st.h[0];
    var b = st.h[1];
    var c = st.h[2];
    var d = st.h[3];
    var e = st.h[4];
    var f = st.h[5];
    var g = st.h[6];
    var h = st.h[7];
    for i in 0..64 {
        let se = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        let ch = (e & f) ^ (~e & g);
        let t1 = h + se + ch + SHA256_K[i] + w[i];
        let sa = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + sa + maj;
    }
    st.h[0] += a; st.h[1] += b; st.h[2] += c; st.h[3] += d;
    st.h[4] += e; st.h[5] += f; st.h[6] += g; st.h[7] += h;
}

fn sha256_compress(st: Sha256State&) {
    sha256_compress_block(st, st.buf[..]);
}

fn sha256_add(st: Sha256State&, data: const u8[:]) {
    st.length += data.len as u64;
    var off: i64 = 0;
    if st.used > 0 {
        let avail = 64 - st.used;
        let count = if data.len < avail { data.len } else { avail };
        for i in 0..count { st.buf[st.used + i] = data[i]; }
        st.used += count;
        off += count;
        if st.used == 64 {
            sha256_compress(st);
            st.used = 0;
        }
    }
    while off + 64 <= data.len {
        sha256_compress_block(st, data[off..(off + 64)]);
        off += 64;
    }
    if off < data.len {
        let rem = data.len - off;
        for i in 0..rem { st.buf[i] = data[off + i]; }
        st.used = rem;
    }
}

fn sha256_finish(st: Sha256State&, out: u8[>..]&) {
    st.buf[st.used] = 0x80;
    st.used += 1;
    if st.used > 56 {
        for i in st.used..64 { st.buf[i] = 0; }
        sha256_compress(st);
        st.used = 0;
    }
    for i in st.used..56 { st.buf[i] = 0; }
    let bits = st.length * 8;
    for i in 0..8 {
        st.buf[63 - i] = ((bits >> ((8 * i) as u64)) & 0xFF) as u8;
    }
    sha256_compress(st);
    let hex = "0123456789abcdef";
    for wi in 0..8 {
        let word = st.h[wi];
        var shift: i64 = 28;
        while shift >= 0 {
            out.push(hex[((word >> (shift as u32)) & 15) as i64]);
            shift -= 4;
        }
    }
}

fn sha256_hex(data: const u8[:], out: u8[>..]&) {
    var st = Sha256State {};
    sha256_add(st, data);
    sha256_finish(st, out);
}

fn sha256_file(path: const u8[:], out: u8[>..]&) -> bool {
    if stat_kind(path, true) != 1 { return false; }
    let id = os_reader::open(path);
    if id == 0 { return false; }
    defer os_reader::close(id);
    var st = Sha256State {};
    var chunk: u8[>..] = [];
    loop {
        chunk.clear();
        let got = os_reader::read(id, chunk, 65536);
        if got < 0 { return false; }
        if got == 0 { break; }
        sha256_add(st, chunk[..]);
    }
    sha256_finish(st, out);
    true
}

// ---- Path normalization helpers ---------------------------------------------

fn is_windows() -> bool {
    var hos: u8[>..] = [];
    if !host_os(hos) { return false; }
    bytes_eq(hos[..], "windows")
}

fn path_is_abs(p: const u8[:]) -> bool {
    if p.len == 0 { return false; }
    if p[0] == '/' || p[0] == '\\' { return true; }
    p.len >= 3 && is_alpha_ascii(p[0]) && p[1] == ':' && (p[2] == '/' || p[2] == '\\')
}

fn normalize_forward(raw: const u8[:], out: u8[>..]&) {
    var tmp: u8[>..] = [];
    for i in 0..raw.len {
        tmp.push(if raw[i] == '\\' { '/' } else { raw[i] });
    }
    var prefix: u8[>..] = [];
    var pos:    i64     = 0;
    if tmp.len >= 2 && is_alpha_ascii(tmp[0]) && tmp[1] == ':' {
        prefix.append(tmp[0..2]);
        pos = 2;
        if pos < tmp.len && tmp[pos] == '/' { prefix.push('/'); pos += 1; }
    } else if tmp.len >= 2 && tmp[0] == '/' && tmp[1] == '/' {
        prefix.append("//");
        pos = 2;
    } else if tmp.len >= 1 && tmp[0] == '/' {
        prefix.push('/');
        pos = 1;
    }
    let is_abs = prefix.len > 0 && prefix[prefix.len - 1] == '/';
    var seg_s: i64[>..] = [];
    var seg_e: i64[>..] = [];
    while pos < tmp.len {
        while pos < tmp.len && tmp[pos] == '/' { pos += 1; }
        if pos >= tmp.len { break; }
        let s = pos;
        while pos < tmp.len && tmp[pos] != '/' { pos += 1; }
        let e = pos;
        let slen = e - s;
        if slen == 1 && tmp[s] == '.' { continue; }
        if slen == 2 && tmp[s] == '.' && tmp[s + 1] == '.' {
            if seg_s.len > 0 {
                let ps = seg_s[seg_s.len - 1];
                let pe = seg_e[seg_e.len - 1];
                let prev_dotdot = (pe - ps == 2) && tmp[ps] == '.' && tmp[ps + 1] == '.';
                if !prev_dotdot {
                    seg_s.pop();
                    seg_e.pop();
                    continue;
                }
            }
            if is_abs { continue; }
        }
        seg_s.push(s);
        seg_e.push(e);
    }
    out.append(prefix[..]);
    for i in 0..seg_s.len {
        if i > 0 { out.push('/'); }
        out.append(tmp[seg_s[i]..seg_e[i]]);
    }
    if out.len == 0 { out.push('.'); }
}

fn abs_path(path: const u8[:], out: u8[>..]&) {
    let src = if path.len > 0 { path } else { "." };
    if path_is_abs(src) {
        normalize_forward(src, out);
        return;
    }
    var cur: u8[>..] = [];
    let _ = cwd(cur);
    var joined: u8[>..] = [];
    if cur.len > 0 {
        joined.append(cur[..]);
        joined.push('/');
    }
    joined.append(src);
    normalize_forward(joined[..], out);
}

fn dir_of(path: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' || path[i] == '\\' { last = i; }
    }
    if last < 0 { return ""; }
    path[0..(last + 1)]
}

fn join_path(base: const u8[:], rel: const u8[:], out: u8[>..]&) {
    if rel.len == 0 { out.append(base); return; }
    if base.len == 0 || path_is_abs(rel) { out.append(rel); return; }
    out.append(base);
    if out.len > 0 && out[out.len - 1] != '/' && out[out.len - 1] != '\\' {
        out.push('/');
    }
    out.append(rel);
}

fn weakly_canonical(path: const u8[:], out: u8[>..]&) {
    var ap: u8[>..] = [];
    abs_path(path, ap);
    var rp: u8[>..] = [];
    if realpath(ap[..], rp) && rp.len > 0 {
        normalize_forward(rp[..], out);
        return;
    }
    // Walk up until an existing ancestor resolves via realpath, then append suffix.
    var cut = ap.len;
    while cut > 1 {
        var slash: i64 = -1;
        var k = cut - 1;
        while k > 0 {
            if ap[k] == '/' { slash = k; break; }
            k -= 1;
        }
        if slash <= 0 { break; }
        rp.clear();
        if realpath(ap[0..slash], rp) && rp.len > 0 {
            var combined: u8[>..] = [];
            combined.append(rp[..]);
            combined.append(ap[slash..ap.len]);
            normalize_forward(combined[..], out);
            return;
        }
        cut = slash;
    }
    out.append(ap[..]);
}

fn artifact_key(path: const u8[:], follow_symlinks: bool, out: u8[>..]&) {
    if follow_symlinks { weakly_canonical(path, out); }
    else { out.append(path); }
    if is_windows() {
        for i in 0..out.len { out[i] = to_lower_ascii(out[i]); }
    }
}

// ---- Sorted string list/set backed by a byte pool ---------------------------

root struct StrList {
    pool:  u8[>..]   = [],
    items: Span[>..] = [],
}

fn strlist_clear(l: StrList&) {
    l.pool.clear();
    l.items.clear();
}

fn strlist_get(l: StrList&, i: i64) -> const u8[:] {
    span_str(l.pool[..], l.items[i])
}

fn strlist_push(l: StrList&, s: const u8[:]) {
    l.items.push(pool_put(l.pool, s));
}

fn strlist_insert_sorted(l: StrList&, s: const u8[:]) -> bool {
    var lo: i64 = 0;
    var hi = l.items.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(l.pool[..], l.items[mid]), s);
        if cmp == 0 { return false; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    let sp = pool_put(l.pool, s);
    l.items.push(sp);
    var k = l.items.len - 1;
    while k > lo {
        l.items[k] = l.items[k - 1];
        k -= 1;
    }
    l.items[lo] = sp;
    true
}

fn strlist_contains_sorted(l: StrList&, s: const u8[:]) -> bool {
    var lo: i64 = 0;
    var hi = l.items.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(l.pool[..], l.items[mid]), s);
        if cmp == 0 { return true; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    false
}

fn strlist_copy(dst: StrList&, src: StrList&) {
    for i in 0..src.items.len {
        strlist_push(dst, strlist_get(src, i));
    }
}

fn write_strlist_json(out: u8[>..]&, l: StrList&) {
    out.push('[');
    for i in 0..l.items.len {
        if i > 0 { out.push(','); }
        json_quote(out, strlist_get(l, i));
    }
    out.push(']');
}

fn spanlist_contains_sorted(pool: const u8[:], items: const Span[:], s: const u8[:]) -> bool {
    var lo: i64 = 0;
    var hi = items.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(pool, items[mid]), s);
        if cmp == 0 { return true; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    false
}

fn write_spanlist_json(out: u8[>..]&, pool: const u8[:], items: const Span[:]) {
    out.push('[');
    for i in 0..items.len {
        if i > 0 { out.push(','); }
        json_quote(out, span_str(pool, items[i]));
    }
    out.push(']');
}

fn spanlist_copy_from_strlist(dst_pool: u8[>..]&, dst_items: Span[>..]&, src: StrList&) {
    for i in 0..src.items.len {
        dst_items.push(pool_put(dst_pool, strlist_get(src, i)));
    }
}

fn spanlist_copy(dst_pool: u8[>..]&, dst_items: Span[>..]&, src_pool: const u8[:], src_items: const Span[:]) {
    for i in 0..src_items.len {
        dst_items.push(pool_put(dst_pool, span_str(src_pool, src_items[i])));
    }
}

// ---- GraphError -------------------------------------------------------------

root struct GraphError {
    code:       u8[>..]   = [],
    msg:        u8[>..]   = [],
    pool:       u8[>..]   = [],
    chain:      Span[>..] = [],
    candidates: Span[>..] = [],
}

fn graph_error_clear(e: GraphError&) {
    e.code.clear();
    e.msg.clear();
    e.pool.clear();
    e.chain.clear();
    e.candidates.clear();
}

fn graph_error_set(e: GraphError&, code: const u8[:], msg: const u8[:]) {
    if e.code.len == 0 {
        e.code.append(code);
        e.msg.append(msg);
    }
}

fn graph_error_set_full(e: GraphError&, code: const u8[:], chain: StrList&,
                        msg: const u8[:], candidates: StrList&) {
    graph_error_clear(e);
    e.code.append(code);
    e.msg.append(msg);
    if chain.items.len > 0 {
        e.msg.append(" [");
        for i in 0..chain.items.len {
            if i > 0 { e.msg.append(" -> "); }
            e.msg.append(strlist_get(chain, i));
        }
        e.msg.push(']');
        spanlist_copy_from_strlist(e.pool, e.chain, chain);
    }
    if candidates.items.len > 0 {
        spanlist_copy_from_strlist(e.pool, e.candidates, candidates);
    }
}

fn graph_error_wrap(e: GraphError&, code: const u8[:], msg: const u8[:], src: GraphError&) {
    graph_error_clear(e);
    e.code.append(code);
    e.msg.append(msg);
    spanlist_copy(e.pool, e.chain, src.pool[..], src.chain[..]);
    spanlist_copy(e.pool, e.candidates, src.pool[..], src.candidates[..]);
}

fn graph_error_data(e: GraphError&, out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_member_str(out, false, "code", e.code[..]);
    json_member_str(out, true, "message", e.msg[..]);
    json_key(out, true, "chain");
    write_spanlist_json(out, e.pool[..], e.chain[..]);
    json_key(out, true, "candidates");
    write_spanlist_json(out, e.pool[..], e.candidates[..]);
    out.push('}');
}

// ---- Core graph & catalog data structures -----------------------------------

struct LinkedProvider {
    id:         Span = Span {},
    service:    Span = Span {},
    version:    u32  = 1,
    executable: Span = Span {},
}

root struct LinkedList {
    pool:  u8[>..]             = [],
    items: LinkedProvider[>..] = [],
}

fn linked_add(l: LinkedList&, id: const u8[:], service: const u8[:], version: u32, exe: const u8[:]) {
    l.items.push(LinkedProvider {
        id:         pool_put(l.pool, id),
        service:    pool_put(l.pool, service),
        version:    version,
        executable: pool_put(l.pool, exe),
    });
}

struct ReqEntry {
    service: Span = Span {},
    min_ver: u32  = 1,
    max_ver: u32  = 4294967295,
}

struct InputEntry {
    name:   Span = Span {},
    path:   Span = Span {},
    digest: Span = Span {},
}

struct CatProvider {
    id:        Span = Span {},
    service:   Span = Span {},
    version:   u32  = 1,
    linked:    bool = false,
    artifact:  Span = Span {},
    cap_off:   i64  = 0,
    cap_len:   i64  = 0,
    req_off:   i64  = 0,
    req_len:   i64  = 0,
    input_off: i64  = 0,
    input_len: i64  = 0,
}

struct Selection {
    service: Span = Span {},
    id:      Span = Span {},
}

root struct Catalog {
    path:       u8[>..]          = [],
    pool:       u8[>..]          = [],
    providers:  CatProvider[>..] = [],  // sorted by id
    caps:       Span[>..]        = [],  // per-provider slices, each sorted
    reqs:       ReqEntry[>..]    = [],  // per-provider slices, each sorted by service
    inputs:     InputEntry[>..]  = [],  // per-provider slices, each sorted by name
    selections: Selection[>..]   = [],  // sorted by service
    grants:     Span[>..]        = [],
    version:    i64              = 0,
}

fn catalog_clear(c: Catalog&) {
    c.path.clear();
    c.pool.clear();
    c.providers.clear();
    c.caps.clear();
    c.reqs.clear();
    c.inputs.clear();
    c.selections.clear();
    c.grants.clear();
    c.version = 0;
}

fn catalog_enabled(c: Catalog&) -> bool { c.version != 0 }

struct ResProvider {
    service:   Span = Span {},
    id:        Span = Span {},
    version:   u32  = 1,
    linked:    bool = false,
    artifact:  Span = Span {},
    digest:    Span = Span {},
    cap_off:   i64  = 0,
    cap_len:   i64  = 0,
    req_off:   i64  = 0,
    req_len:   i64  = 0,
    input_off: i64  = 0,
    input_len: i64  = 0,
}

root struct Graph {
    root:             u8[>..]          = [],
    pool:             u8[>..]          = [],
    grants:           Span[>..]        = [],
    providers:        ResProvider[>..] = [], // sorted by service
    caps:             Span[>..]        = [],
    reqs:             ReqEntry[>..]    = [],
    inputs:           InputEntry[>..]  = [],
    identity:         u8[>..]          = [],
    activation_order: Span[>..]        = [],
}

fn graph_clear(g: Graph&) {
    g.root.clear();
    g.pool.clear();
    g.grants.clear();
    g.providers.clear();
    g.caps.clear();
    g.reqs.clear();
    g.inputs.clear();
    g.identity.clear();
    g.activation_order.clear();
}

fn graph_find_provider_idx(g: Graph&, service: const u8[:]) -> i64 {
    var lo: i64 = 0;
    var hi = g.providers.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(g.pool[..], g.providers[mid].service), service);
        if cmp == 0 { return mid; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    -1
}

// ---- JSON validation helpers ------------------------------------------------

fn field_allowed(k: const u8[:], allowed_nul: const u8[:]) -> bool {
    if allowed_nul.len == 0 { return true; }
    var pos: i64 = 0;
    while pos < allowed_nul.len {
        var end = pos;
        while end < allowed_nul.len && allowed_nul[end] != 0 { end += 1; }
        if bytes_eq(k, allowed_nul[pos..end]) { return true; }
        pos = end + 1;
    }
    false
}

fn check_object(n: json::Node?, where: const u8[:], allowed_nul: const u8[:], err: GraphError&) -> bool {
    guard n else {
        graph_error_set(err, "invalid_manifest", str(where, " must be an object")[..]);
        return false;
    }
    match n.val {
        Obj => {},
        _ => {
            graph_error_set(err, "invalid_manifest", str(where, " must be an object")[..]);
            return false;
        },
    }
    var seen = StrList {};
    var ch = n.first;
    while ch {
        if !strlist_insert_sorted(seen, ch.key) {
            graph_error_set(err, "invalid_manifest", str("duplicate field ", ch.key, " in ", where)[..]);
            return false;
        }
        if !field_allowed(ch.key, allowed_nul) {
            graph_error_set(err, "invalid_manifest", str("unknown field ", ch.key, " in ", where)[..]);
            return false;
        }
        ch .= ch.next;
    }
    true
}

fn text_field(n: json::Node?, where: const u8[:], err: GraphError&) -> const u8[:], bool {
    let s, ok = json::as_string(n);
    if !ok || !is_text(s) {
        graph_error_set(err, "invalid_manifest", str(where, " must be a nonempty string")[..]);
        return "", false;
    }
    return s, true;
}

fn name_field(n: json::Node?, where: const u8[:], err: GraphError&) -> const u8[:], bool {
    let s, ok = text_field(n, where, err);
    if !ok { return "", false; }
    if !is_name(s) {
        graph_error_set(err, "invalid_manifest", str("invalid name in ", where)[..]);
        return "", false;
    }
    return s, true;
}

fn version_field(n: json::Node?, where: const u8[:], err: GraphError&) -> u32, bool {
    guard n else {
        graph_error_set(err, "invalid_manifest", str(where, " must be a positive 32-bit integer")[..]);
        return 0, false;
    }
    match n.val {
        Int x => {
            if x.v >= 1 && x.v <= 4294967295 { return x.v as! u32, true; }
        },
        Num f => {
            if f.v >= 1.0 && f.v <= 4294967295.0 {
                let xi = f.v as! i64;
                if xi == f.v { return xi as! u32, true; }
            }
        },
        _ => {},
    }
    graph_error_set(err, "invalid_manifest", str(where, " must be a positive 32-bit integer")[..]);
    return 0, false;
}

fn parse_names(n: json::Node?, where: const u8[:], out: StrList&, err: GraphError&) -> bool {
    guard n else { return true; }
    match n.val {
        Arr => {},
        _ => {
            graph_error_set(err, "invalid_manifest", str(where, " must be an array of names")[..]);
            return false;
        },
    }
    var ch = n.first;
    while ch {
        let s, ok = name_field(ch, where, err);
        if !ok { return false; }
        if !strlist_insert_sorted(out, s) {
            graph_error_set(err, "invalid_manifest", str("duplicate name in ", where)[..]);
            return false;
        }
        ch .= ch.next;
    }
    true
}

// ---- Catalog lookups & insertions -------------------------------------------

fn cat_find_provider_idx(c: Catalog&, id: const u8[:]) -> i64 {
    var lo: i64 = 0;
    var hi = c.providers.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(c.pool[..], c.providers[mid].id), id);
        if cmp == 0 { return mid; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    -1
}

fn cat_insert_provider(c: Catalog&, p: CatProvider) -> bool {
    let id = span_str(c.pool[..], p.id);
    var lo: i64 = 0;
    var hi = c.providers.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(c.pool[..], c.providers[mid].id), id);
        if cmp == 0 { return false; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    c.providers.push(p);
    var k = c.providers.len - 1;
    while k > lo {
        c.providers[k] = c.providers[k - 1];
        k -= 1;
    }
    c.providers[lo] = p;
    true
}

fn cat_set_selection(c: Catalog&, service: const u8[:], id: const u8[:]) {
    var lo: i64 = 0;
    var hi = c.selections.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(c.pool[..], c.selections[mid].service), service);
        if cmp == 0 {
            c.selections[mid].id = pool_put(c.pool, id);
            return;
        }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    let sel = Selection {
        service: pool_put(c.pool, service),
        id:      pool_put(c.pool, id),
    };
    c.selections.push(sel);
    var k = c.selections.len - 1;
    while k > lo {
        c.selections[k] = c.selections[k - 1];
        k -= 1;
    }
    c.selections[lo] = sel;
}

fn cat_find_selection(c: Catalog&, service: const u8[:]) -> const u8[:], bool {
    var lo: i64 = 0;
    var hi = c.selections.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = bytes_cmp(span_str(c.pool[..], c.selections[mid].service), service);
        if cmp == 0 { return span_str(c.pool[..], c.selections[mid].id), true; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return "", false;
}

// ---- Catalog loading --------------------------------------------------------

fn catalog_load_bytes(path: const u8[:], text: const u8[:], linked: LinkedList&, out: Catalog&, err: GraphError&) -> bool {
    graph_error_clear(err);
    catalog_clear(out);
    abs_path(path, out.path);
    let mdir = dir_of(out.path[..]);

    var inner = GraphError {};
    var ok = true;
    if has_nul(text[..]) {
        graph_error_set(inner, "invalid_manifest", "NUL in Cordis manifest");
        ok = false;
    }
    var doc:     json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    var root:    json::Node?     = null;
    if ok {
        let r, perr = json::parse(text[..], doc, decoded);
        root .= r;
        if !root {
            graph_error_set(inner, "invalid_manifest", perr[..]);
            ok = false;
        }
    }
    if ok { ok = check_object(root, "manifest", "", inner); }
    var ver: u32 = 0;
    if ok {
        let v, vok = version_field(json::member(root, "version"), "manifest version", inner);
        ver = v;
        ok = vok;
    }
    if ok && ver != 1 && ver != 2 {
        graph_error_set(inner, "invalid_manifest", "expected Cordis manifest version 1 or 2");
        ok = false;
    }
    if ok { out.version = ver; }

    for li in 0..linked.items.len {
        if !ok { break; }
        let lp = linked.items[li];
        let lid = span_str(linked.pool[..], lp.id);
        let lsvc = span_str(linked.pool[..], lp.service);
        let lexe = span_str(linked.pool[..], lp.executable);
        if !is_name(lid) || !is_name(lsvc) || lp.version == 0 || lexe.len == 0 {
            graph_error_set(inner, "invalid_manifest", str("invalid linked Cordis provider ", lid)[..]);
            ok = false;
            break;
        }
        var exe_abs: u8[>..] = [];
        abs_path(lexe, exe_abs);
        let cp = CatProvider {
            id:       pool_put(out.pool, lid),
            service:  pool_put(out.pool, lsvc),
            version:  lp.version,
            linked:   true,
            artifact: pool_put(out.pool, exe_abs[..]),
        };
        if !cat_insert_provider(out, cp) {
            graph_error_set(inner, "invalid_manifest", str("invalid linked Cordis provider ", lid)[..]);
            ok = false;
            break;
        }
    }

    let entries = if ok { json::member(root, "providers") } else { null };
    if ok && !entries {
        graph_error_set(inner, "invalid_manifest", "expected a providers object");
        ok = false;
    }
    if ok { ok = check_object(entries, "providers", "", inner); }

    var artifact_paths = StrList {};
    if ok && entries {
        var ch = entries.first;
        while ok && ch {
            let pid = ch.key;
            if !is_text(pid) || cat_find_provider_idx(out, pid) >= 0 || (ver == 2 && !is_name(pid)) {
                graph_error_set(inner, "invalid_manifest", str("invalid or reserved Cordis provider ", pid)[..]);
                ok = false;
                break;
            }
            let where = str("provider ", pid);
            var prov = CatProvider {
                id:      pool_put(out.pool, pid),
                version: 1,
            };
            if ver == 1 {
                prov.service = pool_put(out.pool, "diagnostics");
                let lib_rel, lok = text_field(ch, where[..], inner);
                ok = lok;
                if ok {
                    var joined: u8[>..] = [];
                    var abs:    u8[>..] = [];
                    join_path(mdir, lib_rel, joined);
                    abs_path(joined[..], abs);
                    prov.artifact = pool_put(out.pool, abs[..]);
                }
            } else {
                ok = check_object(ch, where[..], "service\0version\0library\0capabilities\0requires\0inputs\0", inner);
                if ok {
                    let s, sok = name_field(json::member(ch, "service"), str(where[..], " service")[..], inner);
                    if sok { prov.service = pool_put(out.pool, s); }
                    ok = sok;
                }
                if ok {
                    let pv, pvok = version_field(json::member(ch, "version"), str(where[..], " version")[..], inner);
                    prov.version = pv;
                    ok = pvok;
                }
                if ok {
                    let lib_rel, lok = text_field(json::member(ch, "library"), str(where[..], " library")[..], inner);
                    if lok {
                        var joined: u8[>..] = [];
                        var abs:    u8[>..] = [];
                        join_path(mdir, lib_rel, joined);
                        abs_path(joined[..], abs);
                        prov.artifact = pool_put(out.pool, abs[..]);
                    }
                    ok = lok;
                }
                if ok {
                    var cl = StrList {};
                    ok = parse_names(json::member(ch, "capabilities"), str(where[..], " capabilities")[..], cl, inner);
                    if ok {
                        prov.cap_off = out.caps.len;
                        prov.cap_len = cl.items.len;
                        for ci in 0..cl.items.len {
                            out.caps.push(pool_put(out.pool, strlist_get(cl, ci)));
                        }
                    }
                }
                let reqs_node = if ok { json::member(ch, "requires") } else { null };
                if ok && reqs_node {
                    ok = check_object(reqs_node, str(where[..], " requires")[..], "", inner);
                    var tmp_reqs: ReqEntry[>..] = [];
                    var rch = reqs_node.first;
                    while ok && rch {
                        let rsvc = rch.key;
                        if !is_name(rsvc) {
                            graph_error_set(inner, "invalid_manifest", str("invalid required service in ", where[..])[..]);
                            ok = false; break;
                        }
                        ok = check_object(rch, str(where[..], " requires ", rsvc)[..], "minVersion\0maxVersion\0", inner);
                        var rmin: u32 = 1;
                        var rmax: u32 = 4294967295;
                        let min_n = json::member(rch, "minVersion");
                        let max_n = json::member(rch, "maxVersion");
                        if ok && min_n {
                            let mv, mok = version_field(min_n, "minVersion", inner);
                            rmin = mv; ok = mok;
                        }
                        if ok && max_n {
                            let mv, mok = version_field(max_n, "maxVersion", inner);
                            rmax = mv; ok = mok;
                        }
                        if ok && rmin > rmax {
                            graph_error_set(inner, "invalid_manifest", str("inverted version bounds for ", where[..], " -> ", rsvc)[..]);
                            ok = false; break;
                        }
                        if ok {
                            let sp = pool_put(out.pool, rsvc);
                            // Insert sorted by service name into tmp_reqs
                            var lo: i64 = 0;
                            var hi = tmp_reqs.len;
                            while lo < hi {
                                let mid = lo + (hi - lo) / 2;
                                if bytes_cmp(span_str(out.pool[..], tmp_reqs[mid].service), rsvc) < 0 { lo = mid + 1; }
                                else { hi = mid; }
                            }
                            let re = ReqEntry { service: sp, min_ver: rmin, max_ver: rmax };
                            tmp_reqs.push(re);
                            var k = tmp_reqs.len - 1;
                            while k > lo { tmp_reqs[k] = tmp_reqs[k - 1]; k -= 1; }
                            tmp_reqs[lo] = re;
                        }
                        rch .= rch.next;
                    }
                    if ok {
                        prov.req_off = out.reqs.len;
                        prov.req_len = tmp_reqs.len;
                        for ri in 0..tmp_reqs.len { out.reqs.push(tmp_reqs[ri]); }
                    }
                }
                let in_node = if ok { json::member(ch, "inputs") } else { null };
                if ok && in_node {
                    ok = check_object(in_node, str(where[..], " inputs")[..], "", inner);
                    var tmp_in: InputEntry[>..] = [];
                    var ich = in_node.first;
                    while ok && ich {
                        let iname = ich.key;
                        if !is_name(iname) {
                            graph_error_set(inner, "invalid_manifest", str("invalid input name in ", where[..])[..]);
                            ok = false; break;
                        }
                        let irel, iok = text_field(ich, str(where[..], " input ", iname)[..], inner);
                        ok = iok;
                        if ok {
                            var joined: u8[>..] = [];
                            var abs:    u8[>..] = [];
                            join_path(mdir, irel, joined);
                            abs_path(joined[..], abs);
                            let ie = InputEntry {
                                name: pool_put(out.pool, iname),
                                path: pool_put(out.pool, abs[..]),
                            };
                            var lo: i64 = 0;
                            var hi = tmp_in.len;
                            while lo < hi {
                                let mid = lo + (hi - lo) / 2;
                                if bytes_cmp(span_str(out.pool[..], tmp_in[mid].name), iname) < 0 { lo = mid + 1; }
                                else { hi = mid; }
                            }
                            tmp_in.push(ie);
                            var k = tmp_in.len - 1;
                            while k > lo { tmp_in[k] = tmp_in[k - 1]; k -= 1; }
                            tmp_in[lo] = ie;
                        }
                        ich .= ich.next;
                    }
                    if ok {
                        prov.input_off = out.inputs.len;
                        prov.input_len = tmp_in.len;
                        for ii in 0..tmp_in.len { out.inputs.push(tmp_in[ii]); }
                    }
                }
            }
            if ok {
                var akey: u8[>..] = [];
                artifact_key(span_str(out.pool[..], prov.artifact), ver == 2, akey);
                if !strlist_insert_sorted(artifact_paths, akey[..]) {
                    graph_error_set(inner, "invalid_manifest", "Cordis provider artifact paths must be distinct");
                    ok = false;
                }
            }
            if ok { let _ = cat_insert_provider(out, prov); }
            ch .= ch.next;
        }
    }

    if ok && ver == 1 {
        let sel = json::member(root, "diagnostics");
        if sel {
            let sid, sok = text_field(sel, "diagnostics selection", inner);
            ok = sok;
            if ok { cat_set_selection(out, "diagnostics", sid); }
        } else {
            cat_set_selection(out, "diagnostics", "builtin");
        }
    } else if ok {
        ok = check_object(root, "manifest", "version\0providers\0selections\0grants\0", inner);
        if ok {
            var gl = StrList {};
            ok = parse_names(json::member(root, "grants"), "manifest grants", gl, inner);
            if ok { spanlist_copy_from_strlist(out.pool, out.grants, gl); }
        }
        let sels = if ok { json::member(root, "selections") } else { null };
        if ok && sels {
            ok = check_object(sels, "selections", "", inner);
            var sch = sels.first;
            while ok && sch {
                if !is_name(sch.key) {
                    graph_error_set(inner, "invalid_manifest", "invalid service name in selections");
                    ok = false; break;
                }
                let sid, sok = name_field(sch, str("selection for ", sch.key)[..], inner);
                ok = sok;
                if ok { cat_set_selection(out, sch.key, sid); }
                sch .= sch.next;
            }
        }
    }

    if !ok {
        let m = str(inner.msg[..], " in ", out.path[..]);
        graph_error_wrap(err, if inner.code.len > 0 { inner.code[..] } else { "invalid_manifest" },
                         m[..], inner);
        catalog_clear(out);
        return false;
    }
    true
}

fn catalog_load(path: const u8[:], linked: LinkedList&, out: Catalog&, err: GraphError&) -> bool {
    graph_error_clear(err);
    catalog_clear(out);
    var ap: u8[>..] = [];
    abs_path(path, ap);
    var text: u8[>..] = [];
    if stat_kind(ap[..], true) != 1 || !read_file(ap[..], text) {
        graph_error_set(err, "unreadable_manifest", str("cannot read Cordis manifest ", ap[..])[..]);
        return false;
    }
    catalog_load_bytes(ap[..], text[..], linked, out, err)
}

// ---- Graph canonical JSON, lock verification & input verification -----------

fn graph_body(g: Graph&, out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_member_i64(out, false, "version", 1);
    json_member_str(out, true, "root", g.root[..]);
    json_key(out, true, "grants");
    write_spanlist_json(out, g.pool[..], g.grants[..]);
    json_key(out, true, "nodes");
    out.push('[');
    for i in 0..g.providers.len {
        let p = g.providers[i];
        if i > 0 { out.push(','); }
        out.push('{');
        json_member_str(out, false, "service", span_str(g.pool[..], p.service));
        json_member_str(out, true, "provider", span_str(g.pool[..], p.id));
        json_member_i64(out, true, "version", p.version);
        json_member_str(out, true, "kind", if p.linked { "linked" } else { "dynamic" });
        json_member_str(out, true, "sha256", span_str(g.pool[..], p.digest));
        json_key(out, true, "capabilities");
        out.push('[');
        for ci in 0..p.cap_len {
            if ci > 0 { out.push(','); }
            json_quote(out, span_str(g.pool[..], g.caps[p.cap_off + ci]));
        }
        out.push(']');
        json_key(out, true, "inputs");
        out.push('{');
        for ii in 0..p.input_len {
            let inp = g.inputs[p.input_off + ii];
            json_member_str(out, ii > 0, span_str(g.pool[..], inp.name), span_str(g.pool[..], inp.digest));
        }
        out.push('}');
        out.push('}');
    }
    out.push(']');
    json_key(out, true, "edges");
    out.push('[');
    var ecount: i64 = 0;
    for i in 0..g.providers.len {
        let p = g.providers[i];
        let from_s = span_str(g.pool[..], p.service);
        for ri in 0..p.req_len {
            let r = g.reqs[p.req_off + ri];
            if ecount > 0 { out.push(','); }
            out.push('{');
            json_member_str(out, false, "from", from_s);
            json_member_str(out, true, "to", span_str(g.pool[..], r.service));
            json_member_i64(out, true, "minVersion", r.min_ver);
            json_member_i64(out, true, "maxVersion", r.max_ver);
            out.push('}');
            ecount += 1;
        }
    }
    out.push(']');
    out.push('}');
}

fn graph_document(g: Graph&, out: u8[>..]&) {
    out.clear();
    var body: u8[>..] = [];
    graph_body(g, body);
    out.push('{');
    json_member_str(out, false, "identity", g.identity[..]);
    json_key(out, true, "graph");
    out.append(body[..]);
    out.push('}');
}

fn graph_dependency_chain(g: Graph&, service: const u8[:], out: StrList&) {
    strlist_clear(out);
    if g.providers.len == 0 { return; }
    let root_i = graph_find_provider_idx(g, g.root[..]);
    let target_i = graph_find_provider_idx(g, service);
    if root_i < 0 { return; }
    var parent: i64[>..] = [];
    for _ in 0..g.providers.len { parent.push(-2); }
    var queue: i64[>..] = [];
    parent[root_i] = -1;
    queue.push(root_i);
    var qh: i64 = 0;
    while qh < queue.len && (target_i < 0 || parent[target_i] == -2) {
        let cur = queue[qh];
        qh += 1;
        let p = g.providers[cur];
        for ri in 0..p.req_len {
            let dep = graph_find_provider_idx(g, span_str(g.pool[..], g.reqs[p.req_off + ri].service));
            if dep >= 0 && parent[dep] == -2 {
                parent[dep] = cur;
                queue.push(dep);
            }
        }
    }
    var rev = StrList {};
    var cur = if target_i >= 0 && parent[target_i] != -2 { target_i } else { root_i };
    while cur >= 0 {
        let p = g.providers[cur];
        let tag = str(span_str(g.pool[..], p.service), "=", span_str(g.pool[..], p.id));
        strlist_push(rev, tag[..]);
        cur = parent[cur];
    }
    var i = rev.items.len;
    while i > 0 {
        i -= 1;
        strlist_push(out, strlist_get(rev, i));
    }
}

recursive fn write_lock_value(out: u8[>..]&, n: json::Node?, err: GraphError&) -> bool {
    guard n else {
        graph_error_set(err, "invalid_manifest", "unexpected value in Cordis lock");
        return false;
    }
    match n.val {
        Str t => {
            json_quote(out, t.s);
            return true;
        },
        Int x => {
            if x.v >= 1 && x.v <= 4294967295 {
                format(out, x.v);
                return true;
            }
        },
        Num f => {
            if f.v >= 1.0 && f.v <= 4294967295.0 {
                let xi = f.v as! i64;
                if xi == f.v {
                    format(out, xi);
                    return true;
                }
            }
        },
        Arr => {
            out.push('[');
            var ch = n.first;
            var first = true;
            while ch {
                if !first { out.push(','); }
                first = false;
                if !write_lock_value(out, ch, err) { return false; }
                ch .= ch.next;
            }
            out.push(']');
            return true;
        },
        Obj => {
            if !check_object(n, "Cordis lock", "", err) { return false; }
            out.push('{');
            var ch = n.first;
            var first = true;
            while ch {
                json_key(out, !first, ch.key);
                first = false;
                if !write_lock_value(out, ch, err) { return false; }
                ch .= ch.next;
            }
            out.push('}');
            return true;
        },
        _ => {},
    }
    graph_error_set(err, "invalid_manifest", "unexpected value in Cordis lock");
    false
}

fn graph_verify_lock(g: Graph&, path: const u8[:], err: GraphError&) -> bool {
    graph_error_clear(err);
    var text: u8[>..] = [];
    if stat_kind(path, true) != 1 || !read_file(path, text) {
        graph_error_set(err, "unreadable_lock", str("cannot read Cordis lock ", path)[..]);
        return false;
    }
    var inner = GraphError {};
    var ok = true;
    if has_nul(text[..]) {
        graph_error_set(inner, "invalid_manifest", "NUL in Cordis lock");
        ok = false;
    }
    var doc:     json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    var lock:    json::Node?     = null;
    if ok {
        let r, perr = json::parse(text[..], doc, decoded);
        lock .= r;
        if !lock {
            graph_error_set(inner, "invalid_manifest", perr[..]);
            ok = false;
        }
    }
    if ok { ok = check_object(lock, "Cordis lock", "identity\0graph\0", inner); }
    var locked_id: u8[>..] = [];
    if ok {
        let lid, lok = text_field(json::member(lock, "identity"), "lock identity", inner);
        if lok { locked_id.append(lid); }
        ok = lok;
    }
    let locked_graph = if ok { json::member(lock, "graph") } else { null };
    if ok {
        var is_obj = false;
        if locked_graph {
            match locked_graph.val { Obj => { is_obj = true; }, _ => {} }
        }
        var lv: u32 = 0;
        var lvok = false;
        if is_obj { lv, lvok = version_field(json::member(locked_graph, "version"), "lock graph version", inner); }
        let lroot, _ = json::as_string(json::member(locked_graph, "root"));
        if !is_obj || !lvok || lv != 1 || !bytes_eq(lroot, g.root[..]) {
            if inner.code.len == 0 {
                graph_error_set(inner, "invalid_manifest", str("expected a version 1 lock graph rooted at ", g.root[..])[..]);
            }
            ok = false;
        }
    }
    if ok {
        var canonical: u8[>..] = [];
        ok = write_lock_value(canonical, locked_graph, inner);
        if ok {
            var hex: u8[>..] = [];
            sha256_hex(canonical[..], hex);
            let want = str("sha256:", hex[..]);
            if !bytes_eq(locked_id[..], want[..]) {
                graph_error_set(inner, "invalid_manifest", "lock graph digest does not match");
                ok = false;
            }
        }
    }
    if !ok {
        graph_error_set(err, "invalid_lock", str("invalid Cordis lock ", path, ": ", inner.msg[..])[..]);
        return false;
    }
    if bytes_eq(locked_id[..], g.identity[..]) { return true; }

    var cur_body: u8[>..] = [];
    graph_body(g, cur_body);
    var cur_doc: json::Node[>..] = [];
    var cur_dec: u8[>..]         = [];
    let cur_root, _ = json::parse(cur_body[..], cur_doc, cur_dec);
    let old_nodes = json::member(locked_graph, "nodes");
    let cur_nodes = json::member(cur_root, "nodes");
    var empty_cands = StrList {};
    if cur_nodes {
        var cn = cur_nodes.first;
        while cn {
            let svc, _ = json::as_string(json::member(cn, "service"));
            let cprov, _ = json::as_string(json::member(cn, "provider"));
            let csha, _ = json::as_string(json::member(cn, "sha256"));
            var old_node: json::Node? = null;
            if old_nodes {
                var on = old_nodes.first;
                while on {
                    let osvc, _ = json::as_string(json::member(on, "service"));
                    if bytes_eq(osvc, svc) { old_node .= on; break; }
                    on .= on.next;
                }
            }
            var ch = StrList {};
            graph_dependency_chain(g, svc, ch);
            if old_node {
                let oprov, _ = json::as_string(json::member(old_node, "provider"));
                if bytes_eq(oprov, cprov) {
                    let old_in = json::member(old_node, "inputs");
                    let cur_in = json::member(cn, "inputs");
                    if cur_in {
                        var ci = cur_in.first;
                        while ci {
                            let cdig, _ = json::as_string(ci);
                            let odig, _ = json::as_string(json::member(old_in, ci.key));
                            if !old_in || !bytes_eq(odig, cdig) {
                                graph_error_set_full(err, "stale_lock", ch,
                                                     str("Cordis tracked input ", ci.key, " differs from ", path)[..],
                                                     empty_cands);
                                return false;
                            }
                            ci .= ci.next;
                        }
                    }
                    let osha, _ = json::as_string(json::member(old_node, "sha256"));
                    if !bytes_eq(osha, csha) {
                        graph_error_set_full(err, "stale_lock", ch,
                                             str("Cordis provider artifact differs from ", path)[..],
                                             empty_cands);
                        return false;
                    }
                }
            }
            var actual:   u8[>..] = [];
            var expected: u8[>..] = [];
            var dummy = GraphError {};
            let _ = write_lock_value(actual, cn, dummy);
            if old_node { let _ = write_lock_value(expected, old_node, dummy); }
            if !bytes_eq(actual[..], expected[..]) {
                graph_error_set_full(err, "stale_lock", ch,
                                     str("Cordis provider selection differs from ", path)[..],
                                     empty_cands);
                return false;
            }
            cn .= cn.next;
        }
    }
    var rch = StrList {};
    graph_dependency_chain(g, g.root[..], rch);
    graph_error_set_full(err, "stale_lock", rch, str("Cordis graph differs from ", path)[..], empty_cands);
    false
}

struct DigestCacheEntry {
    path:   Span = Span {},
    ok:     bool = false,
    digest: Span = Span {},
}

root struct DigestCache {
    pool:    u8[>..]               = [],
    entries: DigestCacheEntry[>..] = [],
}

fn digest_cache_get(dc: DigestCache&, path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    for i in 0..dc.entries.len {
        if bytes_eq(span_str(dc.pool[..], dc.entries[i].path), path) {
            if dc.entries[i].ok { out.append(span_str(dc.pool[..], dc.entries[i].digest)); }
            return dc.entries[i].ok;
        }
    }
    var hex: u8[>..] = [];
    let ok = sha256_file(path, hex);
    let psp = pool_put(dc.pool, path);
    let dsp = if ok { pool_put(dc.pool, hex[..]) } else { Span {} };
    dc.entries.push(DigestCacheEntry { path: psp, ok: ok, digest: dsp });
    if ok { out.append(hex[..]); }
    ok
}

fn graph_verify_inputs(g: Graph&, err: GraphError&) -> bool {
    var cache = DigestCache {};
    var empty_cands = StrList {};
    var hex: u8[>..] = [];
    for i in 0..g.providers.len {
        let p = g.providers[i];
        let svc = span_str(g.pool[..], p.service);
        if !p.linked {
            let art = span_str(g.pool[..], p.artifact);
            let exp = span_str(g.pool[..], p.digest);
            if !digest_cache_get(cache, art, hex) || !bytes_eq(hex[..], exp) {
                var ch = StrList {};
                graph_dependency_chain(g, svc, ch);
                graph_error_set_full(err, "changed_input", ch,
                                     str("provider artifact changed after Cordis resolution: ", art)[..],
                                     empty_cands);
                return false;
            }
        }
        for k in 0..p.input_len {
            let inp = g.inputs[p.input_off + k];
            let ipath = span_str(g.pool[..], inp.path);
            let exp = span_str(g.pool[..], inp.digest);
            if !digest_cache_get(cache, ipath, hex) || !bytes_eq(hex[..], exp) {
                var ch = StrList {};
                graph_dependency_chain(g, svc, ch);
                graph_error_set_full(err, "changed_input", ch,
                                     str("tracked input ", span_str(g.pool[..], inp.name),
                                         " changed after Cordis resolution: ", ipath)[..],
                                     empty_cands);
                return false;
            }
        }
    }
    true
}

// ---- Graph resolution -------------------------------------------------------

struct ResolveFrame {
    service_idx: i64  = 0, // index into c.providers
    service:     Span = Span {},
    req_idx:     i64  = 0,
}

fn graph_insert_provider(g: Graph&, c: Catalog&, service: const u8[:], p_idx: i64) {
    let cp = c.providers[p_idx];
    var lo: i64 = 0;
    var hi = g.providers.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if bytes_cmp(span_str(g.pool[..], g.providers[mid].service), service) < 0 { lo = mid + 1; }
        else { hi = mid; }
    }
    let cap_off = g.caps.len;
    for ci in 0..cp.cap_len {
        g.caps.push(pool_put(g.pool, span_str(c.pool[..], c.caps[cp.cap_off + ci])));
    }
    let req_off = g.reqs.len;
    for ri in 0..cp.req_len {
        let r = c.reqs[cp.req_off + ri];
        g.reqs.push(ReqEntry {
            service: pool_put(g.pool, span_str(c.pool[..], r.service)),
            min_ver: r.min_ver,
            max_ver: r.max_ver,
        });
    }
    let rp = ResProvider {
        service:  pool_put(g.pool, service),
        id:       pool_put(g.pool, span_str(c.pool[..], cp.id)),
        version:  cp.version,
        linked:   cp.linked,
        artifact: pool_put(g.pool, span_str(c.pool[..], cp.artifact)),
        cap_off:  cap_off,
        cap_len:  cp.cap_len,
        req_off:  req_off,
        req_len:  cp.req_len,
    };
    g.providers.push(rp);
    var k = g.providers.len - 1;
    while k > lo { g.providers[k] = g.providers[k - 1]; k -= 1; }
    g.providers[lo] = rp;
}

fn catalog_resolve(c: Catalog&, service: const u8[:], selection_override: const u8[:],
                   out: Graph&, err: GraphError&) -> bool {
    graph_clear(out);
    if !catalog_enabled(c) {
        graph_error_set(err, "no_manifest", "Cordis requires a manifest");
        return false;
    }
    out.root.append(service);
    spanlist_copy(out.pool, out.grants, c.pool[..], c.grants[..]);

    var frame_pool: u8[>..]           = [];
    var stack:      ResolveFrame[>..] = [];
    var visiting = StrList {};
    var parent_svc = StrList {};
    var parent_par = StrList {};
    var chain = StrList {};
    var empty_cands = StrList {};

    fn schedule(name: const u8[:], min_v: u32, max_v: u32) -> bool {
        strlist_push(chain, name);
        var ov_buf: u8[>..] = [];
        var has_ov = false;
        if bytes_eq(name, service) && selection_override.len > 0 {
            ov_buf.append(selection_override);
            has_ov = true;
        } else {
            let sid, sok = cat_find_selection(c, name);
            if sok { ov_buf.append(sid); has_ov = true; }
        }
        var sel_idx: i64 = -1;
        if has_ov {
            let ov = ov_buf[..];
            let tag = str(name, "=", ov);
            chain.items[chain.items.len - 1] = pool_put(chain.pool, tag[..]);
            let idx = cat_find_provider_idx(c, ov);
            if idx < 0 || !bytes_eq(span_str(c.pool[..], c.providers[idx].service), name) {
                graph_error_set_full(err, "missing_provider", chain,
                                     str("no Cordis provider ", ov, " for ", name)[..], empty_cands);
                return false;
            }
            let pv = c.providers[idx].version;
            if pv < min_v || pv > max_v {
                graph_error_set_full(err, "incompatible_version", chain,
                                     str("Cordis ", name, " requires version ", min_v,
                                         " through ", max_v, ", but ", ov, " provides ", pv)[..], empty_cands);
                return false;
            }
            sel_idx = idx;
        } else {
            var eligible = StrList {};
            var any_for_svc = false;
            for i in 0..c.providers.len {
                if !bytes_eq(span_str(c.pool[..], c.providers[i].service), name) { continue; }
                any_for_svc = true;
                let pv = c.providers[i].version;
                if pv < min_v || pv > max_v { continue; }
                strlist_push(eligible, span_str(c.pool[..], c.providers[i].id));
                sel_idx = i;
            }
            if !any_for_svc {
                graph_error_set_full(err, "missing_provider", chain,
                                     str("no Cordis provider for ", name)[..], empty_cands);
                return false;
            }
            if eligible.items.len == 0 {
                graph_error_set_full(err, "incompatible_version", chain,
                                     str("no Cordis ", name, " provider in version range ",
                                         min_v, " through ", max_v)[..], empty_cands);
                return false;
            }
            if eligible.items.len > 1 {
                graph_error_set_full(err, "ambiguous_provider", chain,
                                     str("select a Cordis provider for ", name)[..], eligible);
                return false;
            }
            let pid = span_str(c.pool[..], c.providers[sel_idx].id);
            let tag = str(name, "=", pid);
            chain.items[chain.items.len - 1] = pool_put(chain.pool, tag[..]);
        }

        let cp = c.providers[sel_idx];
        let pid = span_str(c.pool[..], cp.id);
        let prev_idx = graph_find_provider_idx(out, name);
        if prev_idx >= 0 {
            let prev_id = span_str(out.pool[..], out.providers[prev_idx].id);
            if !bytes_eq(prev_id, pid) {
                var cands = StrList {};
                strlist_push(cands, prev_id);
                strlist_push(cands, pid);
                graph_error_set_full(err, "conflicting_provider", chain,
                                     str("Cordis ", name, " already resolves to ", prev_id)[..], cands);
                return false;
            }
            for vi in 0..visiting.items.len {
                if bytes_eq(strlist_get(visiting, vi), name) {
                    graph_error_set_full(err, "dependency_cycle", chain, "Cordis dependency cycle", empty_cands);
                    return false;
                }
            }
            chain.items.pop();
            return true;
        }
        for ci in 0..cp.cap_len {
            let cap = span_str(c.pool[..], c.caps[cp.cap_off + ci]);
            if !spanlist_contains_sorted(c.pool[..], c.grants[..], cap) {
                graph_error_set_full(err, "missing_capability", chain,
                                     str("Cordis provider ", pid, " requires grant ", cap)[..], empty_cands);
                return false;
            }
        }
        graph_insert_provider(out, c, name, sel_idx);
        let par_name = if stack.len > 0 { span_str(frame_pool[..], stack[stack.len - 1].service) } else { "" };
        strlist_push(parent_svc, name);
        strlist_push(parent_par, par_name);
        strlist_push(visiting, name);
        stack.push(ResolveFrame {
            service_idx: sel_idx,
            service:     pool_put(frame_pool, name),
            req_idx:     0,
        });
        true
    }

    if !schedule(service, 1, 4294967295) {
        graph_clear(out);
        return false;
    }
    while stack.len > 0 {
        let top = stack.len - 1;
        let cp = c.providers[stack[top].service_idx];
        if stack[top].req_idx >= cp.req_len {
            let fname = span_str(frame_pool[..], stack[top].service);
            out.activation_order.push(pool_put(out.pool, fname));
            for vi in 0..visiting.items.len {
                if bytes_eq(strlist_get(visiting, vi), fname) {
                    var k = vi;
                    while k + 1 < visiting.items.len {
                        visiting.items[k] = visiting.items[k + 1];
                        k += 1;
                    }
                    visiting.items.pop();
                    break;
                }
            }
            stack.pop();
            if chain.items.len > 0 { chain.items.pop(); }
            continue;
        }
        let req = c.reqs[cp.req_off + stack[top].req_idx];
        stack[top].req_idx += 1;
        if !schedule(span_str(c.pool[..], req.service), req.min_ver, req.max_ver) {
            graph_clear(out);
            return false;
        }
    }

    fn build_source_chain(start_svc: const u8[:], src_out: StrList&) {
        var rev = StrList {};
        var cur: u8[>..] = [];
        cur.append(start_svc);
        while cur.len > 0 {
            let pidx = graph_find_provider_idx(out, cur[..]);
            let pid = if pidx >= 0 { span_str(out.pool[..], out.providers[pidx].id) } else { "" };
            let tag = str(cur[..], "=", pid);
            strlist_push(rev, tag[..]);
            var next_par: u8[>..] = [];
            for pi in 0..parent_svc.items.len {
                if bytes_eq(strlist_get(parent_svc, pi), cur[..]) {
                    next_par.append(strlist_get(parent_par, pi));
                    break;
                }
            }
            cur.clear();
            cur.append(next_par[..]);
        }
        var ri = rev.items.len;
        while ri > 0 {
            ri -= 1;
            strlist_push(src_out, strlist_get(rev, ri));
        }
    }

    var dcache = DigestCache {};
    var hex: u8[>..] = [];
    for i in 0..out.providers.len {
        let svc_sp = out.providers[i].service;
        let id_sp = out.providers[i].id;
        let art_sp = out.providers[i].artifact;
        if !digest_cache_get(dcache, span_str(out.pool[..], art_sp), hex) {
            var sch = StrList {};
            build_source_chain(span_str(out.pool[..], svc_sp), sch);
            graph_error_set_full(err, "unreadable_input", sch,
                                 str("cannot read Cordis input ", span_str(out.pool[..], art_sp))[..], empty_cands);
            graph_clear(out);
            return false;
        }
        out.providers[i].digest = pool_put(out.pool, hex[..]);
        let cp_idx = cat_find_provider_idx(c, span_str(out.pool[..], id_sp));
        if cp_idx >= 0 {
            let cp = c.providers[cp_idx];
            out.providers[i].input_off = out.inputs.len;
            out.providers[i].input_len = cp.input_len;
            for ki in 0..cp.input_len {
                let cin = c.inputs[cp.input_off + ki];
                let ipath = span_str(c.pool[..], cin.path);
                if !digest_cache_get(dcache, ipath, hex) {
                    var sch = StrList {};
                    build_source_chain(span_str(out.pool[..], svc_sp), sch);
                    graph_error_set_full(err, "unreadable_input", sch,
                                         str("cannot read Cordis input ", ipath)[..], empty_cands);
                    graph_clear(out);
                    return false;
                }
                out.inputs.push(InputEntry {
                    name:   pool_put(out.pool, span_str(c.pool[..], cin.name)),
                    path:   pool_put(out.pool, ipath),
                    digest: pool_put(out.pool, hex[..]),
                });
            }
        }
    }

    var body: u8[>..] = [];
    graph_body(out, body);
    hex.clear();
    sha256_hex(body[..], hex);
    out.identity.append("sha256:");
    out.identity.append(hex[..]);
    true
}

// ---- Shared `resolve` CLI driver (for both `k-cordis` and `k cordis`) -------

fn resolve_takes_value(standalone: bool, opt: const u8[:]) -> bool {
    bytes_eq(opt, "--manifest") || bytes_eq(opt, "--provider") ||
    (standalone && bytes_eq(opt, "--builtin-artifact"))
}

fn emit_cli_error(e: GraphError&) -> i64 {
    var data: u8[>..] = [];
    graph_error_data(e, data);
    write_stdout("{\"error\":");
    write_stdout(data[..]);
    write_stdout("}\n");
    flush_stdout();
    1
}

fn cli_usage_error(msg: const u8[:]) -> i64 {
    var e = GraphError {};
    graph_error_set(e, "invalid_arguments", msg);
    emit_cli_error(e)
}

fn run_resolve_cli(argv: u8[:][:], standalone: bool, help: const u8[:], default_exe: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < argv.len {
        let a = argv[i];
        if bytes_eq(a, "--") { break; }
        if resolve_takes_value(standalone, a) && i + 1 < argv.len {
            i += 2;
            continue;
        }
        if bytes_eq(a, "--help") || bytes_eq(a, "-h") {
            write_stdout(help);
            flush_stdout();
            return 0;
        }
        i += 1;
    }
    if argv.len < 2 || !bytes_eq(argv[0], "resolve") || argv[1].len == 0 || argv[1][0] == '-' {
        return cli_usage_error("expected resolve <service> --manifest <file>");
    }

    var manifest: u8[>..] = [];
    var has_manifest = false;
    var provider: u8[>..] = [];
    var has_provider = false;
    var artifact: u8[>..] = [];
    var has_artifact = false;

    i = 2;
    while i < argv.len {
        let a = argv[i];
        var kind: i64 = 0;
        if bytes_eq(a, "--manifest") { kind = 1; }
        else if bytes_eq(a, "--provider") { kind = 2; }
        else if standalone && bytes_eq(a, "--builtin-artifact") { kind = 3; }
        else { return cli_usage_error(str("unexpected argument ", a)[..]); }

        if (kind == 1 && has_manifest) || (kind == 2 && has_provider) || (kind == 3 && has_artifact) {
            return cli_usage_error(str("duplicate option ", a)[..]);
        }
        if i + 1 >= argv.len || argv[i + 1].len == 0 ||
           resolve_takes_value(standalone, argv[i + 1]) || bytes_eq(argv[i + 1], "--") {
            return cli_usage_error(str(a, " requires a value")[..]);
        }
        i += 1;
        if kind == 1 { has_manifest = true; manifest.append(argv[i]); }
        else if kind == 2 { has_provider = true; provider.append(argv[i]); }
        else { has_artifact = true; artifact.append(argv[i]); }
        i += 1;
    }
    if !has_manifest { return cli_usage_error("--manifest is required"); }

    var linked = LinkedList {};
    var exe_abs: u8[>..] = [];
    if has_artifact { exe_abs.append(artifact[..]); }
    else { abs_path(default_exe, exe_abs); }
    linked_add(linked, "builtin", "diagnostics", 1, exe_abs[..]);

    var cat = Catalog {};
    var graph = Graph {};
    var err = GraphError {};
    if !catalog_load(manifest[..], linked, cat, err) ||
       !catalog_resolve(cat, argv[1], provider[..], graph, err) {
        return emit_cli_error(err);
    }
    var doc: u8[>..] = [];
    graph_document(graph, doc);
    doc.push('\n');
    write_stdout(doc[..]);
    flush_stdout();
    0
}
