// Pure-K Cordis source transform driver (`k-cordis-source`).
// Replaces extensions/cordis/src/source_driver.cpp, src/process.cpp, and src/progress.cpp.

import std;
import os;
import json;
import ffi;
import cordis_service from "../pkg";

const SERVICE_NAME: const u8[:] = "source-transform";

const USAGE: const u8[:] =
    "usage: k-cordis-source check|build --manifest FILE --lock FILE [--compiler K]\n       [--root DIRECTORY] [--input RELATIVE_FILE ...] [--cc COMPILER] [-o BUNDLE] ENTRY\n";

extern ptr fn call_transform_v1(fp: u64, state: u64, req: u64, emit: u64, ctx: u64) -> i32;
extern ptr fn call_last_error_v1(fp: u64, state: u64, emit: u64, ctx: u64) -> i32;

// ---- Helpers ----------------------------------------------------------------

fn fault_inject(name: const u8[:]) -> bool {
    var v: u8[>..] = [];
    if !env("K_TEST_FAULT_INJECT", v) || v.len == 0 { return false; }
    var pos: i64 = 0;
    while pos <= v.len {
        var end = pos;
        while end < v.len && v[end] != ',' { end += 1; }
        if cordis_graph::bytes_eq(v[pos..end], name) { return true; }
        pos = end + 1;
    }
    false
}

fn is_win() -> bool {
    var hos: u8[>..] = [];
    if !host_os(hos) { return false; }
    cordis_graph::bytes_eq(hos[..], "windows")
}

fn fold_lower(s: const u8[:], out: u8[>..]&) {
    for i in 0..s.len {
        let c = s[i];
        out.push(if c >= 'A' && c <= 'Z' { c + 32 } else { c });
    }
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    cordis_graph::bytes_eq(s[(s.len - suf.len)..s.len], suf)
}

fn starts_with(s: const u8[:], pfx: const u8[:]) -> bool {
    if pfx.len > s.len { return false; }
    cordis_graph::bytes_eq(s[0..pfx.len], pfx)
}

fn has_sep(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] == '/' || s[i] == '\\' { return true; }
    }
    false
}

fn is_logical_path(name: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    var lower: u8[>..] = [];
    fold_lower(name, lower);
    var pos: i64 = 0;
    loop {
        var slash = pos;
        while slash < lower.len && lower[slash] != '/' { slash += 1; }
        let part = lower[pos..slash];
        if part.len == 0 || part[part.len - 1] == '.' { return false; }
        for i in 0..part.len {
            let ch = part[i];
            let ok = (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') ||
                     ch == '-' || ch == '_' || ch == '.';
            if !ok { return false; }
        }
        var dot: i64 = 0;
        while dot < part.len && part[dot] != '.' { dot += 1; }
        let stem = part[0..dot];
        if cordis_graph::bytes_eq(stem, "con") || cordis_graph::bytes_eq(stem, "prn") ||
           cordis_graph::bytes_eq(stem, "aux") || cordis_graph::bytes_eq(stem, "nul") {
            return false;
        }
        if stem.len == 4 && (starts_with(stem, "com") || starts_with(stem, "lpt")) &&
           stem[3] >= '0' && stem[3] <= '9' {
            return false;
        }
        if slash >= lower.len { break; }
        pos = slash + 1;
    }
    true
}

fn mkdir_p(dir: const u8[:]) -> bool {
    if dir.len == 0 { return true; }
    if stat_kind(dir, true) == 2 { return true; }
    var cur: u8[>..] = [];
    var i:   i64     = 0;
    if dir.len >= 1 && dir[0] == '/' { cur.push('/'); i = 1; }
    while i < dir.len {
        while i < dir.len && (dir[i] == '/' || dir[i] == '\\') { i += 1; }
        if i >= dir.len { break; }
        let s = i;
        while i < dir.len && dir[i] != '/' && dir[i] != '\\' { i += 1; }
        if cur.len > 0 && cur[cur.len - 1] != '/' { cur.push('/'); }
        cur.append(dir[s..i]);
        if stat_kind(cur[..], true) != 2 {
            let _ = make_dir(cur[..]);
        }
    }
    stat_kind(dir, true) == 2
}

fn remove_tree(root: const u8[:]) {
    if stat_kind(root, false) == 0 { return; }
    var dirs = cordis_graph::StrList {};
    var order = cordis_graph::StrList {};
    cordis_graph::strlist_push(dirs, root);
    var head: i64 = 0;
    while head < dirs.items.len {
        let cur = cordis_graph::strlist_get(dirs, head);
        head += 1;
        let k = stat_kind(cur, false);
        if k == 2 {
            cordis_graph::strlist_push(order, cur);
            var listing: u8[>..] = [];
            if list_dir(cur, listing) {
                var s: i64 = 0;
                for i in 0..listing.len {
                    if listing[i] == '\n' {
                        if i > s {
                            let ch = str(cur, "/", listing[s..i]);
                            cordis_graph::strlist_push(dirs, ch[..]);
                        }
                        s = i + 1;
                    }
                }
                if s < listing.len {
                    let ch = str(cur, "/", listing[s..listing.len]);
                    cordis_graph::strlist_push(dirs, ch[..]);
                }
            }
        } else if k != 0 {
            let _ = delete_file(cur);
        }
    }
    var i = order.items.len - 1;
    while i >= 0 {
        let _ = delete_dir(cordis_graph::strlist_get(order, i));
        i -= 1;
    }
}

fn parent_dir(path: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' || path[i] == '\\' { last = i; }
    }
    if last < 0 { return ""; }
    if last == 0 { return "/"; }
    path[0..last]
}

fn write_making_dirs(path: const u8[:], data: const u8[:]) -> bool {
    let pd = parent_dir(path);
    if pd.len > 0 && !mkdir_p(pd) { return false; }
    write_file(path, data)
}

fn canonical_path(path: const u8[:], out: u8[>..]&) -> bool {
    var ap: u8[>..] = [];
    cordis_graph::abs_path(path, ap);
    var rp: u8[>..] = [];
    if !realpath(ap[..], rp) || rp.len == 0 { return false; }
    cordis_graph::normalize_forward(rp[..], out);
    true
}

fn is_under(child: const u8[:], root: const u8[:]) -> bool {
    if child.len < root.len || !starts_with(child, root) { return false; }
    if child.len == root.len { return true; }
    if root.len > 0 && root[root.len - 1] == '/' { return true; }
    child[root.len] == '/'
}

fn rel_under(child: const u8[:], root: const u8[:]) -> const u8[:] {
    if !is_under(child, root) { return ""; }
    if child.len == root.len { return "."; }
    var off = root.len;
    if off > 0 && root[off - 1] != '/' && off < child.len && child[off] == '/' { off += 1; }
    child[off..child.len]
}

fn find_on_path(cmd: const u8[:], out: u8[>..]&) -> bool {
    if cmd.len == 0 { return false; }
    if has_sep(cmd) {
        if stat_kind(cmd, true) == 1 {
            cordis_graph::abs_path(cmd, out);
            return true;
        }
        return false;
    }
    var penv: u8[>..] = [];
    if !env("PATH", penv) { return false; }
    let sep: u8 = if is_win() { ';' } else { ':' };
    var pos: i64 = 0;
    while pos <= penv.len {
        var end = pos;
        while end < penv.len && penv[end] != sep { end += 1; }
        if end > pos {
            var cand: u8[>..] = [];
            cordis_graph::join_path(penv[pos..end], cmd, cand);
            if stat_kind(cand[..], true) == 1 {
                cordis_graph::abs_path(cand[..], out);
                return true;
            }
            if is_win() && !ends_with(cand[..], ".exe") {
                cand.append(".exe");
                if stat_kind(cand[..], true) == 1 {
                    cordis_graph::abs_path(cand[..], out);
                    return true;
                }
            }
        }
        pos = end + 1;
    }
    false
}

fn file_identity(path: const u8[:], out: u8[>..]&) -> bool {
    if stat_kind(path, true) != 1 { return false; }
    let sz = stat_size(path, true);
    let mt = stat_mtime(path, true);
    let md = stat_mode(path, true);
    format(out, sz, ":", mt, ":", md);
    true
}

// ---- Error reporting --------------------------------------------------------

fn report_error(msg: const u8[:], has_ge: bool, ge: cordis_graph::GraphError&,
                diag_file: const u8[:], line: i32, col: i32, end_line: i32, end_col: i32) {
    var out: u8[>..] = [];
    out.append("[{\"severity\":\"error\",\"source\":\"cordis/source-transform\",\"message\":");
    cordis_graph::json_quote(out, msg);
    if diag_file.len > 0 {
        out.append(",\"file\":");
        cordis_graph::json_quote(out, diag_file);
        out.append(",\"line\":"); format(out, line);
        out.append(",\"col\":"); format(out, col);
        if end_line > 0 && end_col > 0 {
            out.append(",\"endLine\":"); format(out, end_line);
            out.append(",\"endCol\":"); format(out, end_col);
        }
    }
    if has_ge {
        out.append(",\"cordis\":");
        var ed: u8[>..] = [];
        cordis_graph::graph_error_data(ge, ed);
        out.append(ed[..]);
    }
    out.append("}]\n");
    write_stdout(out[..]);
    flush_stdout();
}

// ---- Data structures for inputs, outputs, spans -----------------------------

struct ProjectInput {
    name:   cordis_graph::Span = cordis_graph::Span {},
    path:   cordis_graph::Span = cordis_graph::Span {},
    text:   cordis_graph::Span = cordis_graph::Span {},
    digest: cordis_graph::Span = cordis_graph::Span {},
}

struct OutFile {
    name: cordis_graph::Span = cordis_graph::Span {},
    text: cordis_graph::Span = cordis_graph::Span {},
}

struct MapSpan {
    generated: cordis_graph::Span = cordis_graph::Span {},
    offset:    i64                = 0,
    source:    i64                = 0,
    original:  i64                = 0,
    size:      i64                = 0,
}

// Global capture buffers for C-ABI transform & last_error callbacks.
var g_in_pool: u8[>..]           = [];
var g_inputs:  ProjectInput[>..] = [];

var g_out_pool:  u8[>..]      = [];
var g_out_entry: u8[>..]      = [];
var g_out_mods:  OutFile[>..] = [];       // sorted by name
var g_out_arts:  OutFile[>..] = [];       // sorted by name
var g_out_spans: MapSpan[>..] = [];       // sorted by (generated, offset)
var g_has_out:   bool         = false;
var g_cap_err:   u8[>..]      = [];

var g_td_has:   bool    = false;
var g_td_msg:   u8[>..] = [];
var g_td_file:  u8[>..] = [];
var g_td_line:  i32     = 0;
var g_td_col:   i32     = 0;
var g_td_eline: i32     = 0;
var g_td_ecol:  i32     = 0;

fn copy_ctext(ptr: u64, sz: u64, out: u8[>..]&) -> bool {
    if sz == 0 { return true; }
    if ptr == 0 || sz > 67108864 { return false; }
    ffi::bytes(ptr, sz as! i64, out)
}

fn find_mod_idx(name: const u8[:]) -> i64 {
    var lo: i64 = 0;
    var hi = g_out_mods.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = cordis_graph::bytes_cmp(cordis_graph::span_str(g_out_pool[..], g_out_mods[mid].name), name);
        if cmp == 0 { return mid; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    -1
}

fn insert_out_file(arr: OutFile[>..]&, name: const u8[:], text: const u8[:]) {
    var lo: i64 = 0;
    var hi = arr.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if cordis_graph::bytes_cmp(cordis_graph::span_str(g_out_pool[..], arr[mid].name), name) < 0 { lo = mid + 1; }
        else { hi = mid; }
    }
    let item = OutFile {
        name: cordis_graph::pool_put(g_out_pool, name),
        text: cordis_graph::pool_put(g_out_pool, text),
    };
    arr.push(item);
    var k = arr.len - 1;
    while k > lo { arr[k] = arr[k - 1]; k -= 1; }
    arr[lo] = item;
}

fn copy_out_files(items_ptr: u64, count: u64, is_mods: bool, dst: OutFile[>..]&) -> bool {
    if count > 0 && items_ptr == 0 {
        g_cap_err.append("missing output files");
        return false;
    }
    var seen_folded = cordis_graph::StrList {};
    var i: u64 = 0;
    while i < count {
        let base = items_ptr + i * 32;
        let p_ptr = ffi::load_u64(base);
        let p_sz = ffi::load_u64(base + 8);
        let c_ptr = ffi::load_u64(base + 16);
        let c_sz = ffi::load_u64(base + 24);
        var nm: u8[>..] = [];
        if !copy_ctext(p_ptr, p_sz, nm) {
            g_cap_err.append("invalid source transform byte slice");
            return false;
        }
        if !is_logical_path(nm[..]) {
            g_cap_err.append("invalid relative source or artifact name: ");
            g_cap_err.append(nm[..]);
            return false;
        }
        var fl: u8[>..] = [];
        fold_lower(nm[..], fl);
        if !cordis_graph::strlist_insert_sorted(seen_folded, fl[..]) {
            g_cap_err.append("duplicate output path: ");
            g_cap_err.append(nm[..]);
            return false;
        }
        var txt: u8[>..] = [];
        if !copy_ctext(c_ptr, c_sz, txt) {
            g_cap_err.append("invalid source transform byte slice");
            return false;
        }
        if is_mods && (!ends_with(nm[..], ".k") || cordis_graph::has_nul(txt[..])) {
            g_cap_err.append("generated source must be a K module: ");
            g_cap_err.append(nm[..]);
            return false;
        }
        insert_out_file(dst, nm[..], txt[..]);
        i += 1;
    }
    true
}

fn fits(length: i64, start: u64, sz: u64) -> bool {
    let lu = length as u64;
    start <= lu && sz <= lu - start
}

export raw "k_cordis_source_emit_cb" fn source_emit_cb(ctx: u64, res: u64) -> i32 {
    let _ = ctx;
    if g_cap_err.len > 0 { return 0; }
    if res == 0 || g_has_out {
        g_cap_err.append("expected one result from the source transform");
        return 0;
    }
    let e_ptr = ffi::load_u64(res);
    let e_sz = ffi::load_u64(res + 8);
    let mods_ptr = ffi::load_u64(res + 16);
    let arts_ptr = ffi::load_u64(res + 24);
    let mod_cnt = ffi::load_u64(res + 32);
    let art_cnt = ffi::load_u64(res + 40);
    let spans_ptr = ffi::load_u64(res + 48);
    let span_cnt = ffi::load_u64(res + 56);

    var entry: u8[>..] = [];
    if !copy_ctext(e_ptr, e_sz, entry) {
        g_cap_err.append("invalid source transform byte slice");
        return 0;
    }
    if !is_logical_path(entry[..]) {
        g_cap_err.append("invalid relative source or artifact name: ");
        g_cap_err.append(entry[..]);
        return 0;
    }
    g_out_entry.clear();
    g_out_entry.append(entry[..]);

    if !copy_out_files(mods_ptr, mod_cnt, true, g_out_mods) { return 0; }
    if !copy_out_files(arts_ptr, art_cnt, false, g_out_arts) { return 0; }
    if find_mod_idx(g_out_entry[..]) < 0 {
        g_cap_err.append("source transform did not emit the entry module");
        return 0;
    }
    if span_cnt > 0 && spans_ptr == 0 {
        g_cap_err.append("missing source spans");
        return 0;
    }
    var si: u64 = 0;
    while si < span_cnt {
        let base = spans_ptr + si * 48;
        let gp_ptr = ffi::load_u64(base);
        let gp_sz = ffi::load_u64(base + 8);
        let goff = ffi::load_u64(base + 16);
        let sidx = ffi::load_u64(base + 24);
        let soff = ffi::load_u64(base + 32);
        let ssz = ffi::load_u64(base + 40);
        var gname: u8[>..] = [];
        if !copy_ctext(gp_ptr, gp_sz, gname) {
            g_cap_err.append("invalid source transform byte slice");
            return 0;
        }
        let midx = find_mod_idx(gname[..]);
        if ssz == 0 || midx < 0 || sidx >= (g_inputs.len as u64) ||
           !fits(g_out_mods[midx].text.len, goff, ssz) ||
           !fits(g_inputs[sidx as! i64].text.len, soff, ssz) {
            g_cap_err.append("source span refers outside the generated or original source");
            return 0;
        }
        let sp = MapSpan {
            generated: cordis_graph::pool_put(g_out_pool, gname[..]),
            offset:    goff as! i64,
            source:    sidx as! i64,
            original:  soff as! i64,
            size:      ssz as! i64,
        };
        // Insert sorted by (generated, offset)
        var lo: i64 = 0;
        var hi = g_out_spans.len;
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            let cmp = cordis_graph::bytes_cmp(
                cordis_graph::span_str(g_out_pool[..], g_out_spans[mid].generated), gname[..]);
            if cmp < 0 || (cmp == 0 && g_out_spans[mid].offset < sp.offset) { lo = mid + 1; }
            else { hi = mid; }
        }
        g_out_spans.push(sp);
        var k = g_out_spans.len - 1;
        while k > lo { g_out_spans[k] = g_out_spans[k - 1]; k -= 1; }
        g_out_spans[lo] = sp;
        si += 1;
    }
    for i in 1..g_out_spans.len {
        let a = g_out_spans[i - 1];
        let b = g_out_spans[i];
        if cordis_graph::bytes_eq(cordis_graph::span_str(g_out_pool[..], a.generated),
                                  cordis_graph::span_str(g_out_pool[..], b.generated)) &&
           b.offset < a.offset + a.size {
            g_cap_err.append("overlapping source spans");
            return 0;
        }
    }
    g_has_out = true;
    1
}

export raw "k_cordis_source_err_cb" fn source_err_cb(ctx: u64, d: u64) -> i32 {
    let _ = ctx;
    if d == 0 || g_td_has { return 0; }
    let fi = ffi::load_i32(d);
    let ln = ffi::load_i32(d + 4);
    let cl = ffi::load_i32(d + 8);
    let el = ffi::load_i32(d + 12);
    let ec = ffi::load_i32(d + 16);
    let mptr = ffi::load_u64(d + 24);
    let msz = ffi::load_u64(d + 32);
    var msg: u8[>..] = [];
    if !copy_ctext(mptr, msz, msg) || msg.len == 0 || fi < -1 { return 0; }
    g_td_file.clear();
    if fi >= 0 {
        if fi >= g_inputs.len || ln < 1 || cl < 1 { return 0; }
        g_td_file.append(cordis_graph::span_str(g_in_pool[..], g_inputs[fi].path));
    }
    g_td_msg.clear();
    g_td_msg.append(msg[..]);
    g_td_line = ln;
    g_td_col = cl;
    g_td_eline = el;
    g_td_ecol = ec;
    g_td_has = true;
    1
}

// ---- JSON diagnostic remapping & output -------------------------------------

fn json_pos_num(n: json::Node?, max_val: i64) -> i64, bool {
    guard n else { return 0, false; }
    match n.val {
        Int x => {
            if x.v >= 1 && x.v <= max_val { return x.v, true; }
        },
        Num f => {
            if f.v >= 1.0 && f.v <= max_val {
                let xi = f.v as! i64;
                if xi == f.v { return xi, true; }
            }
        },
        _ => {},
    }
    return 0, false;
}

fn byte_offset_of(text: const u8[:], line_n: json::Node?, col_n: json::Node?) -> i64, bool {
    let line, lok = json_pos_num(line_n, text.len + 1);
    let col, cok = json_pos_num(col_n, text.len + 1);
    if !lok || !cok { return 0, false; }
    var start: i64 = 0;
    var row:   i64 = 1;
    while row < line {
        var found: i64 = -1;
        for i in start..text.len {
            if text[i] == '\n' { found = i; break; }
        }
        if found < 0 { return 0, false; }
        start = found + 1;
        row += 1;
    }
    var end = text.len;
    for i in start..text.len {
        if text[i] == '\n' { end = i; break; }
    }
    let c0 = col - 1;
    if c0 > end - start { return 0, false; }
    return start + c0, true;
}

fn line_col_of(text: const u8[:], offset: i64) -> i64, i64 {
    var row: i64 = 1;
    var col: i64 = 1;
    var i:   i64 = 0;
    while i < offset && i < text.len {
        if text[i] == '\n' { row += 1; col = 1; }
        else { col += 1; }
        i += 1;
    }
    return row, col;
}

recursive fn write_json_node(out: u8[>..]&, n: json::Node?) {
    guard n else { out.append("null"); return; }
    match n.val {
        Null => { out.append("null"); },
        Bool b => { out.append(if b.v { "true" } else { "false" }); },
        Int x => { format(out, x.v); },
        Num f => { json::format_number(out, f.v); },
        Str s => { cordis_graph::json_quote(out, s.s); },
        Arr => {
            out.push('[');
            var ch = n.first;
            var first = true;
            while ch {
                if !first { out.push(','); }
                first = false;
                write_json_node(out, ch);
                ch .= ch.next;
            }
            out.push(']');
        },
        Obj => {
            out.push('{');
            var ch = n.first;
            var first = true;
            while ch {
                cordis_graph::json_key(out, !first, ch.key);
                first = false;
                write_json_node(out, ch);
                ch .= ch.next;
            }
            out.push('}');
        },
    }
}

fn resolve_issue_remap(issue: json::Node?, modules_dir: const u8[:]) -> i64, i64, i64, i64, bool, i64, i64 {
    let fstr, fok = json::as_string(json::member(issue, "file"));
    if !fok || fstr.len == 0 { return -1, -1, 0, 0, false, 0, 0; }
    var norm: u8[>..] = [];
    cordis_graph::normalize_forward(fstr, norm);
    var rel: u8[>..] = [];
    if cordis_graph::path_is_abs(norm[..]) {
        rel.append(rel_under(norm[..], modules_dir));
    } else {
        rel.append(norm[..]);
    }
    let matched_mod = find_mod_idx(rel[..]);
    if matched_mod < 0 { return -1, -1, 0, 0, false, 0, 0; }
    let mtext = cordis_graph::span_str(g_out_pool[..], g_out_mods[matched_mod].text);
    let start_off, sok = byte_offset_of(mtext, json::member(issue, "line"), json::member(issue, "col"));
    let end_off, eok = byte_offset_of(mtext, json::member(issue, "endLine"), json::member(issue, "endCol"));
    if sok {
        for si in 0..g_out_spans.len {
            let sp = g_out_spans[si];
            if cordis_graph::bytes_eq(cordis_graph::span_str(g_out_pool[..], sp.generated), rel[..]) &&
               start_off >= sp.offset && start_off - sp.offset < sp.size {
                let inp = g_inputs[sp.source];
                let itext = cordis_graph::span_str(g_in_pool[..], inp.text);
                let nl, nc = line_col_of(itext, sp.original + start_off - sp.offset);
                if eok && end_off >= start_off && end_off - sp.offset <= sp.size {
                    let nel, nec = line_col_of(itext, sp.original + end_off - sp.offset);
                    return matched_mod, si, nl, nc, true, nel, nec;
                }
                return matched_mod, si, nl, nc, false, 0, 0;
            }
        }
    }
    return matched_mod, -1, 0, 0, false, 0, 0;
}

fn native_display_path(path: u8[>..]&) {
    if is_win() {
        for i in path.len {
            if path[i] == '/' { path[i] = '\\'; }
        }
    }
}

recursive fn write_remapped_issue(out: u8[>..]&, issue: json::Node?, modules_dir: const u8[:]) {
    guard issue else { out.append("null"); return; }
    var is_obj = false;
    match issue.val { Obj => { is_obj = true; }, _ => {} }
    if !is_obj {
        write_json_node(out, issue);
        return;
    }

    let matched_mod, mapped_span, new_line, new_col, has_new_end, new_eline, new_ecol =
        resolve_issue_remap(issue, modules_dir);

    out.push('{');
    var first = true;
    var ch = issue.first;
    while ch {
        let k = ch.key;
        if matched_mod >= 0 && cordis_graph::bytes_eq(k, "text") {
            ch .= ch.next;
            continue;
        }
        if mapped_span >= 0 && (cordis_graph::bytes_eq(k, "line") || cordis_graph::bytes_eq(k, "col") ||
                                cordis_graph::bytes_eq(k, "endLine") || cordis_graph::bytes_eq(k, "endCol")) {
            ch .= ch.next;
            continue;
        }
        cordis_graph::json_key(out, !first, k);
        first = false;
        if matched_mod >= 0 && cordis_graph::bytes_eq(k, "file") {
            if mapped_span >= 0 {
                let inp = g_inputs[g_out_spans[mapped_span].source];
                var original: u8[>..] = [];
                original.append(cordis_graph::span_str(g_in_pool[..], inp.path));
                native_display_path(original);
                cordis_graph::json_quote(out, original[..]);
            } else {
                let mname = cordis_graph::span_str(g_out_pool[..], g_out_mods[matched_mod].name);
                out.push('"');
                out.append("source/");
                // mname is a logical path (ASCII alphanumeric/._-/ only)
                out.append(mname);
                out.push('"');
            }
        } else if cordis_graph::bytes_eq(k, "related") {
            var is_arr = false;
            match ch.val { Arr => { is_arr = true; }, _ => {} }
            if is_arr {
                out.push('[');
                var rch = ch.first;
                var rfirst = true;
                while rch {
                    if !rfirst { out.push(','); }
                    rfirst = false;
                    write_remapped_issue(out, rch, modules_dir);
                    rch .= rch.next;
                }
                out.push(']');
            } else {
                write_json_node(out, ch);
            }
        } else {
            write_json_node(out, ch);
        }
        ch .= ch.next;
    }
    if mapped_span >= 0 {
        cordis_graph::json_member_i64(out, !first, "line", new_line);
        cordis_graph::json_member_i64(out, true, "col", new_col);
        if has_new_end {
            cordis_graph::json_member_i64(out, true, "endLine", new_eline);
            cordis_graph::json_member_i64(out, true, "endCol", new_ecol);
        }
    }
    out.push('}');
}

fn write_receipt(graph: cordis_graph::Graph&, compiler_sha: const u8[:], prog_sha: const u8[:], out: u8[>..]&) {
    out.clear();
    out.push('{');
    cordis_graph::json_member_i64(out, false, "version", 1);
    cordis_graph::json_member_str(out, true, "entry", g_out_entry[..]);
    cordis_graph::json_member_str(out, true, "compiler_sha256", compiler_sha);
    cordis_graph::json_member_str(out, true, "program_sha256", prog_sha);
    cordis_graph::json_key(out, true, "cordis");
    var gdoc: u8[>..] = [];
    cordis_graph::graph_document(graph, gdoc);
    out.append(gdoc[..]);
    cordis_graph::json_key(out, true, "inputs");
    out.push('{');
    for i in 0..g_inputs.len {
        cordis_graph::json_member_str(out, i > 0,
            cordis_graph::span_str(g_in_pool[..], g_inputs[i].name),
            cordis_graph::span_str(g_in_pool[..], g_inputs[i].digest));
    }
    out.push('}');
    cordis_graph::json_key(out, true, "modules");
    out.push('{');
    var h: u8[>..] = [];
    for i in 0..g_out_mods.len {
        h.clear();
        cordis_graph::sha256_hex(cordis_graph::span_str(g_out_pool[..], g_out_mods[i].text), h);
        cordis_graph::json_member_str(out, i > 0,
            cordis_graph::span_str(g_out_pool[..], g_out_mods[i].name), h[..]);
    }
    out.push('}');
    cordis_graph::json_key(out, true, "artifacts");
    out.push('{');
    for i in 0..g_out_arts.len {
        h.clear();
        cordis_graph::sha256_hex(cordis_graph::span_str(g_out_pool[..], g_out_arts[i].text), h);
        cordis_graph::json_member_str(out, i > 0,
            cordis_graph::span_str(g_out_pool[..], g_out_arts[i].name), h[..]);
    }
    out.push('}');
    cordis_graph::json_key(out, true, "spans");
    out.push('[');
    for i in 0..g_out_spans.len {
        let sp = g_out_spans[i];
        if i > 0 { out.push(','); }
        out.push('{');
        cordis_graph::json_member_str(out, false, "generated",
            cordis_graph::span_str(g_out_pool[..], sp.generated));
        cordis_graph::json_member_i64(out, true, "offset", sp.offset);
        cordis_graph::json_member_str(out, true, "source",
            cordis_graph::span_str(g_in_pool[..], g_inputs[sp.source].name));
        cordis_graph::json_member_i64(out, true, "source_offset", sp.original);
        cordis_graph::json_member_i64(out, true, "size", sp.size);
        out.push('}');
    }
    out.push(']');
    out.push('}');
    out.push('\n');
}

fn run_subprocess(argv_nul: const u8[:], cwd_path: const u8[:],
                  out_stdout: u8[>..]&, out_stderr: u8[>..]&) -> bool, i32 {
    let pid = proc_spawn_ex(argv_nul, cwd_path, "", true, "", true, true);
    if pid < 0 { return false, 1; }
    defer proc_close(pid);
    var out_open = true;
    var err_open = true;
    while out_open || err_open {
        let mask = proc_poll(pid, 50);
        if mask < 0 { break; }
        if out_open && ((mask & 1) != 0 || (mask & 4) != 0) {
            while out_open {
                let n = proc_read_out(pid, out_stdout, 65536);
                if n == 0 || n == -1 { out_open = false; break; }
                if n == -2 { break; }
            }
        }
        if err_open && ((mask & 2) != 0 || (mask & 4) != 0) {
            while err_open {
                let n = proc_read_err(pid, out_stderr, 65536);
                if n == 0 || n == -1 { err_open = false; break; }
                if n == -2 { break; }
            }
        }
        if (mask & 4) != 0 && !out_open && !err_open { break; }
    }
    let rc = proc_wait(pid);
    return true, rc;
}

fn main() {
    let av = args();
    if av.len == 2 && cordis_graph::bytes_eq(av[1], "--help") {
        write_stdout(USAGE);
        flush_stdout();
        return;
    }
    var dummy_ge = cordis_graph::GraphError {};
    var stage_dir: u8[>..] = [];
    var keep_stage = false;
    fn cleanup_stage() {
        if !keep_stage && stage_dir.len > 0 {
            remove_tree(stage_dir[..]);
            stage_dir.clear();
        }
    }
    defer cleanup_stage();
    fn fail_msg(m: const u8[:]) {
        cleanup_stage();
        report_error(m, false, dummy_ge, "", 0, 0, 0, 0);
        exit(1);
    }
    fn fail_ge(ge: cordis_graph::GraphError&) {
        cleanup_stage();
        report_error(ge.msg[..], true, ge, "", 0, 0, 0, 0);
        exit(1);
    }

    if av.len < 2 { fail_msg(USAGE); }
    let action = av[1];
    if !cordis_graph::bytes_eq(action, "check") && !cordis_graph::bytes_eq(action, "build") {
        fail_msg(USAGE);
    }
    let is_build = cordis_graph::bytes_eq(action, "build");

    var opt_compiler: u8[>..] = "k";
    var opt_root:     u8[>..] = ".";
    var opt_manifest: u8[>..] = [];
    var opt_lock:     u8[>..] = [];
    var opt_out:      u8[>..] = [];
    var opt_cc:       u8[>..] = [];
    var entry_arg:    u8[>..] = [];
    var extra_inputs = cordis_graph::StrList {};
    var seen_flags = cordis_graph::StrList {};

    var ai: i64 = 2;
    while ai < av.len {
        let a = av[ai];
        if cordis_graph::bytes_eq(a, "--input") {
            ai += 1;
            if ai >= av.len { fail_msg(USAGE); }
            cordis_graph::strlist_push(extra_inputs, av[ai]);
        } else if cordis_graph::bytes_eq(a, "--compiler") || cordis_graph::bytes_eq(a, "--root") ||
                  cordis_graph::bytes_eq(a, "--manifest") || cordis_graph::bytes_eq(a, "--lock") ||
                  cordis_graph::bytes_eq(a, "-o") || cordis_graph::bytes_eq(a, "--cc") {
            if !cordis_graph::strlist_insert_sorted(seen_flags, a) { fail_msg(USAGE); }
            ai += 1;
            if ai >= av.len || av[ai].len == 0 { fail_msg(USAGE); }
            if cordis_graph::bytes_eq(a, "--compiler") { opt_compiler.clear(); opt_compiler.append(av[ai]); }
            else if cordis_graph::bytes_eq(a, "--root") { opt_root.clear(); opt_root.append(av[ai]); }
            else if cordis_graph::bytes_eq(a, "--manifest") { opt_manifest.append(av[ai]); }
            else if cordis_graph::bytes_eq(a, "--lock") { opt_lock.append(av[ai]); }
            else if cordis_graph::bytes_eq(a, "-o") { opt_out.append(av[ai]); }
            else { opt_cc.append(av[ai]); }
        } else if a.len > 0 && a[0] != '-' && entry_arg.len == 0 {
            entry_arg.append(a);
        } else {
            fail_msg(USAGE);
        }
        ai += 1;
    }
    if opt_manifest.len == 0 || opt_lock.len == 0 || entry_arg.len == 0 { fail_msg(USAGE); }
    if is_build {
        if opt_out.len == 0 { fail_msg(USAGE); }
    } else {
        if opt_out.len > 0 || opt_cc.len > 0 { fail_msg(USAGE); }
    }

    var compiler: u8[>..] = [];
    if !find_on_path(opt_compiler[..], compiler) {
        fail_msg(str("cannot find the K compiler: ", opt_compiler[..])[..]);
    }
    var comp_id:  u8[>..] = [];
    var comp_sha: u8[>..] = [];
    if !file_identity(compiler[..], comp_id) ||
       (is_build && !cordis_graph::sha256_file(compiler[..], comp_sha)) {
        fail_msg("cannot read the K compiler");
    }

    var cfg_home: u8[>..] = [];
    var has_cfg_home = false;
    var raw_home: u8[>..] = [];
    if env("K_HOME", raw_home) && raw_home.len > 0 {
        cordis_graph::abs_path(raw_home[..], cfg_home);
        has_cfg_home = true;
    }

    var root: u8[>..] = [];
    if !canonical_path(opt_root[..], root) {
        fail_msg(str("cannot read input ", opt_root[..])[..]);
    }

    // Collect project inputs (entry first, then --input in order).
    var src_names = cordis_graph::StrList {};
    cordis_graph::strlist_push(src_names, entry_arg[..]);
    for i in 0..extra_inputs.items.len {
        cordis_graph::strlist_push(src_names, cordis_graph::strlist_get(extra_inputs, i));
    }
    var seen_in = cordis_graph::StrList {};
    for i in 0..src_names.items.len {
        let nm = cordis_graph::strlist_get(src_names, i);
        if !is_logical_path(nm) {
            fail_msg(str("invalid relative source or artifact name: ", nm)[..]);
        }
        var joined: u8[>..] = [];
        cordis_graph::join_path(root[..], nm, joined);
        var cpath: u8[>..] = [];
        if !canonical_path(joined[..], cpath) {
            fail_msg(str("cannot read input ", joined[..])[..]);
        }
        if !is_under(cpath[..], root[..]) || cordis_graph::bytes_eq(cpath[..], root[..]) {
            fail_msg(str("source is outside the project: ", nm)[..]);
        }
        var fl: u8[>..] = [];
        fold_lower(nm, fl);
        if !cordis_graph::strlist_insert_sorted(seen_in, fl[..]) {
            fail_msg(str("duplicate source input: ", nm)[..]);
        }
        var txt: u8[>..] = [];
        if stat_kind(cpath[..], true) != 1 || !read_file(cpath[..], txt) {
            fail_msg(str("cannot read input ", cpath[..])[..]);
        }
        var dig: u8[>..] = [];
        cordis_graph::sha256_hex(txt[..], dig);
        g_inputs.push(ProjectInput {
            name:   cordis_graph::pool_put(g_in_pool, nm),
            path:   cordis_graph::pool_put(g_in_pool, cpath[..]),
            text:   cordis_graph::pool_put(g_in_pool, txt[..]),
            digest: cordis_graph::pool_put(g_in_pool, dig[..]),
        });
    }

    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var graph = cordis_graph::Graph {};
    var ge = cordis_graph::GraphError {};
    if !cordis_graph::catalog_load(opt_manifest[..], linked, cat, ge) ||
       !cordis_graph::catalog_resolve(cat, SERVICE_NAME, "", graph, ge) ||
       !cordis_graph::graph_verify_lock(graph, opt_lock[..], ge) ||
       !cordis_graph::graph_verify_inputs(graph, ge) {
        fail_ge(ge);
    }

    fn verify_all() {
        var ve = cordis_graph::GraphError {};
        if !cordis_graph::graph_verify_inputs(graph, ve) ||
           !cordis_graph::graph_verify_lock(graph, opt_lock[..], ve) {
            fail_ge(ve);
        }
        for i in 0..g_inputs.len {
            let nm = cordis_graph::span_str(g_in_pool[..], g_inputs[i].name);
            let want_p = cordis_graph::span_str(g_in_pool[..], g_inputs[i].path);
            let want_d = cordis_graph::span_str(g_in_pool[..], g_inputs[i].digest);
            var joined: u8[>..] = [];
            cordis_graph::join_path(root[..], nm, joined);
            var cp: u8[>..] = [];
            var cd: u8[>..] = [];
            if !canonical_path(joined[..], cp) || !cordis_graph::bytes_eq(cp[..], want_p) ||
               !cordis_graph::sha256_file(want_p, cd) || !cordis_graph::bytes_eq(cd[..], want_d) {
                fail_msg(str("project source changed after capture: ", nm)[..]);
            }
        }
        var cur_id: u8[>..] = [];
        if !file_identity(compiler[..], cur_id) || !cordis_graph::bytes_eq(cur_id[..], comp_id[..]) {
            fail_msg("K compiler changed during source build");
        }
    }

    var dest: u8[>..] = [];
    if is_build {
        cordis_graph::abs_path(opt_out[..], dest);
        if dest.len > 1 && dest[dest.len - 1] == '/' { dest.pop(); }
        if stat_kind(dest[..], false) != 0 {
            fail_msg(str("output already exists: ", dest[..])[..]);
        }
        if has_cfg_home {
            var wc_home: u8[>..] = [];
            var wc_dest: u8[>..] = [];
            cordis_graph::weakly_canonical(cfg_home[..], wc_home);
            cordis_graph::weakly_canonical(dest[..], wc_dest);
            if is_under(wc_home[..], wc_dest[..]) {
                fail_msg("K_HOME must be outside the output bundle");
            }
        }
        let pd = parent_dir(dest[..]);
        if pd.len > 0 && !mkdir_p(pd) {
            fail_msg(str("cannot create output directory: ", pd)[..]);
        }
    }

    // Run source-transform provider
    let pidx = cordis_graph::graph_find_provider_idx(graph, SERVICE_NAME);
    let prov = graph.providers[pidx];
    var dep_chain = cordis_graph::StrList {};
    cordis_graph::graph_dependency_chain(graph, SERVICE_NAME, dep_chain);
    var empty_cands = cordis_graph::StrList {};
    if prov.linked || graph.providers.len != 1 {
        cordis_graph::graph_error_set_full(
            ge, "unsupported_service", dep_chain,
            "the source driver accepts one dynamic source transform in ABI v1", empty_cands);
        fail_ge(ge);
    }

    // Read provider tracked inputs
    var set_pool:  u8[>..]                 = [];
    var set_names: cordis_graph::Span[>..] = [];
    var set_texts: cordis_graph::Span[>..] = [];
    for ii in 0..prov.input_len {
        let inp = graph.inputs[prov.input_off + ii];
        let iname = cordis_graph::span_str(graph.pool[..], inp.name);
        let ipath = cordis_graph::span_str(graph.pool[..], inp.path);
        let idig = cordis_graph::span_str(graph.pool[..], inp.digest);
        var txt: u8[>..] = [];
        if stat_kind(ipath, true) != 1 || !read_file(ipath, txt) {
            fail_msg(str("cannot read input ", ipath)[..]);
        }
        var dig: u8[>..] = [];
        cordis_graph::sha256_hex(txt[..], dig);
        if !cordis_graph::bytes_eq(dig[..], idig) {
            fail_msg(str("tracked input changed while reading ", iname)[..]);
        }
        set_names.push(cordis_graph::pool_put(set_pool, iname));
        set_texts.push(cordis_graph::pool_put(set_pool, txt[..]));
    }

    if fault_inject("cordis.source.artifact_changed") {
        cordis_graph::graph_error_set_full(ge, "changed_input", dep_chain, "injected artifact drift", empty_cands);
        fail_ge(ge);
    }

    var h:     u64     = 0;
    var api:   u64     = 0;
    var state: u64     = 0;
    var sdir:  u8[>..] = [];
    var sfile: u8[>..] = [];
    var emsg:  u8[>..] = [];
    let lrc = cordis_service::load_and_start_provider(
        cordis_graph::span_str(graph.pool[..], prov.artifact),
        cordis_graph::span_str(graph.pool[..], prov.digest),
        SERVICE_NAME, "k_cordis_source_transform_v1",
        cordis_graph::span_str(graph.pool[..], prov.id),
        1, 32, 24,
        h, api, state, sdir, sfile, emsg);
    if lrc != cordis_service::ERR_OK {
        let code = if lrc == cordis_service::ERR_CHANGED { "changed_input" }
                   else if lrc == cordis_service::ERR_ABI { "incompatible_abi" }
                   else { "source_transform_failed" };
        cordis_graph::graph_error_set_full(ge, code, dep_chain, emsg[..], empty_cands);
        fail_ge(ge);
    }

    let src_arr = if g_inputs.len > 0 { ffi::alloc(g_inputs.len * 32) } else { 0 };
    for i in 0..g_inputs.len {
        let nm = cordis_graph::span_str(g_in_pool[..], g_inputs[i].name);
        let tx = cordis_graph::span_str(g_in_pool[..], g_inputs[i].text);
        let base = src_arr + ((i * 32) as u64);
        ffi::store_u64(base, ffi::slice_ptr(nm));
        ffi::store_u64(base + 8, nm.len as u64);
        ffi::store_u64(base + 16, ffi::slice_ptr(tx));
        ffi::store_u64(base + 24, tx.len as u64);
    }
    let inp_arr = if set_names.len > 0 { ffi::alloc(set_names.len * 32) } else { 0 };
    for i in 0..set_names.len {
        let nm = cordis_graph::span_str(set_pool[..], set_names[i]);
        let tx = cordis_graph::span_str(set_pool[..], set_texts[i]);
        let base = inp_arr + ((i * 32) as u64);
        ffi::store_u64(base, ffi::slice_ptr(nm));
        ffi::store_u64(base + 8, nm.len as u64);
        ffi::store_u64(base + 16, ffi::slice_ptr(tx));
        ffi::store_u64(base + 24, tx.len as u64);
    }
    let req = ffi::alloc(32);
    ffi::store_u64(req, src_arr);
    ffi::store_u64(req + 8, g_inputs.len as u64);
    ffi::store_u64(req + 16, inp_arr);
    ffi::store_u64(req + 24, set_names.len as u64);

    let transform_fp = ffi::load_u64(api + 24);
    let tr_status = call_transform_v1(transform_fp, state, req, c_fn_ptr(source_emit_cb), 0);

    var has_td = false;
    if g_cap_err.len == 0 && tr_status != 0 {
        let api_sz = ffi::load_u32(api + 4);
        if api_sz >= 40 {
            let le_fp = ffi::load_u64(api + 32);
            if le_fp != 0 {
                let emitted = call_last_error_v1(le_fp, state, c_fn_ptr(source_err_cb), 0);
                if emitted != 0 && g_td_has { has_td = true; }
            }
        }
    }

    ffi::free(req);
    if src_arr != 0 { ffi::free(src_arr); }
    if inp_arr != 0 { ffi::free(inp_arr); }
    cordis_service::stop_and_close_provider(h, api, state, sdir[..], sfile[..]);

    if g_cap_err.len > 0 {
        cordis_graph::graph_error_set_full(ge, "source_transform_failed", dep_chain, g_cap_err[..], empty_cands);
        fail_ge(ge);
    }
    if has_td {
        report_error(g_td_msg[..], false, dummy_ge, g_td_file[..], g_td_line, g_td_col, g_td_eline, g_td_ecol);
        exit(1);
    }
    if tr_status != 0 || !g_has_out {
        cordis_graph::graph_error_set_full(ge, "source_transform_failed", dep_chain,
                                           str("source transform failed with status ", tr_status)[..], empty_cands);
        fail_ge(ge);
    }

    verify_all();

    // Stage generated files into private temp directory
    var stage_parent: u8[>..] = [];
    if is_build {
        let pd = parent_dir(dest[..]);
        stage_parent.append(if pd.len > 0 { pd } else { "." });
    } else {
        if !temp_dir(stage_parent) { fail_msg("cannot create a private source build directory"); }
    }
    for attempt in 0..32 {
        let r1 = random_seed();
        let r2 = random_seed();
        let cand = str(stage_parent[..], "/.k-source-", r1, "-", r2);
        if !fault_inject("cordis.source.stage_create") && stat_kind(cand[..], false) == 0 && make_dir(cand[..]) {
            if !is_win() {
                if fault_inject("cordis.source.stage_perm") || !chmod(cand[..], 448) {
                    let _ = delete_dir(cand[..]);
                    fail_msg("cannot protect the private source directory: permission denied");
                }
            }
            stage_dir.append(cand[..]);
            break;
        }
    }
    if stage_dir.len == 0 { fail_msg("cannot create a private source build directory"); }

    var modules_dir: u8[>..] = [];
    cordis_graph::join_path(stage_dir[..], "source", modules_dir);
    for i in 0..g_out_mods.len {
        var mp: u8[>..] = [];
        cordis_graph::join_path(modules_dir[..], cordis_graph::span_str(g_out_pool[..], g_out_mods[i].name), mp);
        if !write_making_dirs(mp[..], cordis_graph::span_str(g_out_pool[..], g_out_mods[i].text)) {
            fail_msg(str("cannot write ", mp[..])[..]);
        }
    }
    for i in 0..g_out_arts.len {
        var ap:   u8[>..] = [];
        var adir: u8[>..] = [];
        cordis_graph::join_path(stage_dir[..], "assets", adir);
        cordis_graph::join_path(adir[..], cordis_graph::span_str(g_out_pool[..], g_out_arts[i].name), ap);
        if !write_making_dirs(ap[..], cordis_graph::span_str(g_out_pool[..], g_out_arts[i].text)) {
            fail_msg(str("cannot write ", ap[..])[..]);
        }
    }

    let prog_name = if is_win() { "program.exe" } else { "program" };
    var staged_prog: u8[>..] = [];
    cordis_graph::join_path(stage_dir[..], prog_name, staged_prog);

    var cmd_argv: u8[>..] = [];
    cmd_argv.append(compiler[..]); cmd_argv.push(0);
    cmd_argv.append(if is_build { "build" } else { "check" }); cmd_argv.push(0);
    cmd_argv.append("--offline"); cmd_argv.push(0);
    cmd_argv.append("--diagnostics"); cmd_argv.push(0);
    cmd_argv.append("json"); cmd_argv.push(0);
    cmd_argv.append("./"); cmd_argv.append(g_out_entry[..]); cmd_argv.push(0);
    if is_build {
        cmd_argv.append("-o"); cmd_argv.push(0);
        cmd_argv.append(staged_prog[..]); cmd_argv.push(0);
        if opt_cc.len > 0 {
            cmd_argv.append("--cc"); cmd_argv.push(0);
            if has_sep(opt_cc[..]) {
                var cc_abs: u8[>..] = [];
                cordis_graph::abs_path(opt_cc[..], cc_abs);
                cmd_argv.append(cc_abs[..]);
            } else {
                cmd_argv.append(opt_cc[..]);
            }
            cmd_argv.push(0);
        }
    }
    // The final argument already ends in NUL. Windows reads another as an empty argument.

    var cache_dir: u8[>..] = [];
    cordis_graph::join_path(stage_dir[..], "cache", cache_dir);
    let _ = setenv("K_HOME", if has_cfg_home { cfg_home[..] } else { cache_dir[..] });

    var proc_out: u8[>..] = [];
    var proc_err: u8[>..] = [];
    let started, code = run_subprocess(cmd_argv[..], modules_dir[..], proc_out, proc_err);
    if is_build && code == 0 {
        let eol = if ends_with(proc_err[..], "\r\n") { "\r\n" } else { "\n" };
        let built = str("built ", staged_prog[..], eol);
        if ends_with(proc_err[..], built[..]) {
            proc_err.pop_n(built.len);
        }
    }
    if proc_err.len > 0 {
        write_stderr(proc_err[..]);
        flush_stderr();
    }
    if !started { fail_msg("failed to launch K compiler"); }
    if proc_out.len == 0 {
        fail_msg(str("K compiler returned no diagnostics (status ", code, ")")[..]);
    }

    var diag_doc: json::Node[>..] = [];
    var diag_dec: u8[>..]         = [];
    let diag_root, perr = json::parse(proc_out[..], diag_doc, diag_dec);
    var is_arr = false;
    if diag_root {
        match diag_root.val { Arr => { is_arr = true; }, _ => {} }
    }
    if !diag_root || !is_arr {
        fail_msg(if perr.len > 0 { perr[..] } else { "expected a JSON diagnostic array from K" });
    }

    var norm_mods_dir: u8[>..] = [];
    cordis_graph::normalize_forward(modules_dir[..], norm_mods_dir);
    var remapped_json: u8[>..] = [];
    remapped_json.push('[');
    var first = true;
    var ch = diag_root.first;
    while ch {
        if !first { remapped_json.push(','); }
        first = false;
        write_remapped_issue(remapped_json, ch, norm_mods_dir[..]);
        ch .= ch.next;
    }
    remapped_json.push(']');
    remapped_json.push('\n');

    verify_all();

    if is_build && code == 0 {
        var prog_sha: u8[>..] = [];
        if !cordis_graph::sha256_file(staged_prog[..], prog_sha) {
            fail_msg("K did not produce a native program");
        }
        if !has_cfg_home { remove_tree(cache_dir[..]); }
        var rcpt: u8[>..] = [];
        write_receipt(graph, comp_sha[..], prog_sha[..], rcpt);
        var rcpt_path: u8[>..] = [];
        cordis_graph::join_path(stage_dir[..], "source-build.json", rcpt_path);
        if !write_making_dirs(rcpt_path[..], rcpt[..]) {
            fail_msg(str("cannot write ", rcpt_path[..])[..]);
        }
        if stat_kind(dest[..], false) != 0 {
            fail_msg(str("output already exists: ", dest[..])[..]);
        }
        if !rename_file(stage_dir[..], dest[..]) {
            fail_msg(str("cannot move output bundle into place: ", dest[..])[..]);
        }
        keep_stage = true;
        var final_prog: u8[>..] = [];
        cordis_graph::join_path(dest[..], prog_name, final_prog);
        native_display_path(final_prog);
        write_stderr(str("built ", final_prog[..], "\n")[..]);
        flush_stderr();
    }

    write_stdout(remapped_json[..]);
    flush_stdout();
    cleanup_stage();
    if code != 0 { exit(if code < 0 { 1 } else { code }); }
}
