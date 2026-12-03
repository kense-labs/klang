// Stage-1 self-hosted K implementation of the DAP session state, memory cache,
// LLDB frame/global variable lookup, and K value decoder (formerly in `src/dap.h`).

import std;
import json;
import binary;
import .strutil;
import .dap_helpers;
import .dap_map;
import .dap_host;

fn dap_backend_req(cmd: const u8[:], args_json: const u8[:], has_args: bool, resp_out: u8[>..]&) -> bool {
    sh_dap_backend_req(cmd, args_json, has_args, resp_out)
}

// --- Session state (per-stop caches, handles, breakpoints) ------------------

let DAP_HANDLE_BASE:     i64 = 100000;
let DAP_HANDLE_LOCALS:   i64 = 0;
let DAP_HANDLE_GLOBALS:  i64 = 1;
let DAP_HANDLE_FIELDS:   i64 = 2;
let DAP_HANDLE_ELEMENTS: i64 = 3;

struct DapFrameInfo {
    lldb_id: i64     = 0,
    cname:   DapSpan = DapSpan {},
    line:    i64     = 0,
    fn_idx:  i64     = -1,
}

struct DapLldbVar {
    name:     DapSpan = DapSpan {},
    value:    DapSpan = DapSpan {},
    type_str: DapSpan = DapSpan {},
    mem_ref:  DapSpan = DapSpan {},
    var_ref:  i64     = 0,
}

struct DapLldbFrameVars {
    frame_id: i64 = 0,
    vars_off: i64 = 0,
    vars_len: i64 = 0,
}

struct DapGlobalAddrCache {
    key:  DapSpan = DapSpan {},
    addr: u64     = 0,
}

struct DapMemPage {
    page_addr: u64 = 0,
    off:       i64 = 0,
    len:       i64 = 0,
}

struct DapNamedChild {
    name:         DapSpan = DapSpan {},
    addr:         u64     = 0,
    type_id:      DapSpan = DapSpan {},
    inline_bytes: bool    = false,
}

struct DapVarHandle {
    kind:          i64     = 0,
    frame_id:      i64     = 0,
    fields_off:    i64     = 0,
    fields_len:    i64     = 0,
    data_addr:     u64     = 0,
    count:         i64     = 0,
    elem_size:     i64     = 0,
    elem_type:     DapSpan = DapSpan {},
    elem_bytes:    bool    = false,
    var_addrs_off: i64     = 0,
    var_addrs_len: i64     = 0,
}

var g_dap_client_seq:         i64  = 1;
var g_dap_fail_bps_installed: bool = false;
var g_dap_auto_step_depth:    i64  = 0;

// Persistent user function breakpoints (stored as raw JSON snippets).
var g_dap_user_fn_bp_strs: u8[>..<]      = [];
var g_dap_user_fn_bps:     DapSpan[>..<] = [];

// Per-stop caches (cleared on every stopped / continued / terminated / exited).
var g_dap_stop_strs:        u8[>..<]                 = [];
var g_dap_dec_strs:         u8[>..<]                 = [];
var g_dap_rec_spans:        DapSpan[>..<]            = [];
var g_dap_rec_addrs:        u64[>..<]                = [];
var g_dap_rec_children:     DapNamedChild[>..<]      = [];
var g_dap_frame_map:        DapFrameInfo[>..<]       = [];
var g_dap_lldb_vars:        DapLldbVar[>..<]         = [];
var g_dap_lldb_frames:      DapLldbFrameVars[>..<]   = [];
var g_dap_global_addrs:     DapGlobalAddrCache[>..<] = [];
var g_dap_mem_data:         u8[>..<]                 = [];
var g_dap_mem_pages:        DapMemPage[>..<]         = [];
var g_dap_handle_children:  DapNamedChild[>..<]      = [];
var g_dap_handle_var_addrs: u64[>..<]                = [];
var g_dap_handles:          DapVarHandle[>..<]       = [];

var g_dap_exc_active: bool    = false;
var g_dap_exc_id:     DapSpan = DapSpan {};
var g_dap_exc_desc:   DapSpan = DapSpan {};
var g_dap_exc_file:   DapSpan = DapSpan {};
var g_dap_exc_line:   i64     = 0;

fn dap_sstr(sp: DapSpan) -> const u8[:] {
    return dap_pool_get(g_dap_stop_strs[..], sp);
}

fn dap_dstr(sp: DapSpan) -> const u8[:] {
    return dap_pool_get(g_dap_dec_strs[..], sp);
}

fn dap_dadd(s: const u8[:]) -> DapSpan {
    return dap_pool_add(g_dap_dec_strs, s);
}

fn dap_clear_stop_caches() {
    g_dap_stop_strs.clear();
    g_dap_dec_strs.clear();
    g_dap_rec_spans.clear();
    g_dap_rec_addrs.clear();
    g_dap_rec_children.clear();
    g_dap_frame_map.clear();
    g_dap_lldb_vars.clear();
    g_dap_lldb_frames.clear();
    g_dap_global_addrs.clear();
    g_dap_mem_data.clear();
    g_dap_mem_pages.clear();
    g_dap_handle_children.clear();
    g_dap_handle_var_addrs.clear();
    g_dap_handles.clear();
    g_dap_exc_active = false;
    g_dap_exc_id = DapSpan {};
    g_dap_exc_desc = DapSpan {};
    g_dap_exc_file = DapSpan {};
    g_dap_exc_line = 0;
}

fn dap_reset_session() {
    dap_map_clear();
    dap_clear_stop_caches();
    g_dap_client_seq = 1;
    g_dap_fail_bps_installed = false;
    g_dap_auto_step_depth = 0;
    g_dap_user_fn_bp_strs.clear();
    g_dap_user_fn_bps.clear();
}

fn dap_alloc_handle(h: DapVarHandle) -> i64 {
    let idx = g_dap_handles.len;
    g_dap_handles.push(h);
    return DAP_HANDLE_BASE + idx;
}

fn dap_find_frame_idx(frame_id: i64) -> i64 {
    for i in g_dap_frame_map.len {
        if g_dap_frame_map[i].lldb_id == frame_id { return i; }
    }
    return -1;
}

fn dap_set_frame_info(frame_id: i64, cname: const u8[:], line: i64, fn_idx: i64) {
    let cn = dap_pool_add(g_dap_stop_strs, cname);
    let idx = dap_find_frame_idx(frame_id);
    if idx >= 0 {
        g_dap_frame_map[idx] = DapFrameInfo { lldb_id: frame_id, cname: cn, line: line, fn_idx: fn_idx };
        return;
    }
    g_dap_frame_map.push(DapFrameInfo { lldb_id: frame_id, cname: cn, line: line, fn_idx: fn_idx });
}

// --- Memory reading & decoding ----------------------------------------------

fn dap_read_mem_exact(addr: u64, count: i64, out: u8[>..]&) -> bool {
    if addr == 0 || count <= 0 { return count == 0; }
    var hex: u8[>..] = [];
    sh_dap_hex_addr(addr, hex);
    var args: u8[>..] = [];
    args.push('{');
    var w = false;
    dap_j_kv_str(args, w, "memoryReference", hex[..]);
    dap_j_kv_i64(args, w, "count", count);
    args.push('}');
    var resp_raw: u8[>..] = [];
    if !dap_backend_req("readMemory", args[..], true, resp_raw) { return false; }
    var doc: json::Node[>..] = [];
    var dec: u8[>..]         = [];
    let root, err = json::parse(resp_raw[..], doc, dec);
    if err.len > 0 || !dap_j_member_bool(root, "success", false) { return false; }
    let b = json::member(root, "body");
    guard b else { return false; }
    let data = dap_j_member_str(b, "data");
    var bytes: u8[>..] = [];
    if !sh_dap_decode_base64(data, bytes) { return false; }
    if bytes.len < count { return false; }
    out.append(bytes[..]);
    return true;
}

fn dap_find_mem_page(page: u64) -> i64 {
    for i in g_dap_mem_pages.len {
        if g_dap_mem_pages[i].page_addr == page { return i; }
    }
    return -1;
}

fn dap_read_mem(addr: u64, count: i64, out: u8[>..]&) -> bool {
    if count == 0 { return true; }
    if addr == 0 || count < 0 || count > 1048576 { return false; }
    let PAGE: u64 = 4096;
    var cur = addr;
    var rem = count;
    while rem > 0 {
        let page = cur & ~(PAGE - 1);
        let off = (cur - page) as! i64;
        var take = (PAGE as! i64) - off;
        if rem < take { take = rem; }
        var pidx = dap_find_mem_page(page);
        if pidx < 0 {
            var pbuf: u8[>..] = [];
            if dap_read_mem_exact(page, 4096, pbuf) {
                let doff = g_dap_mem_data.len;
                g_dap_mem_data.append(pbuf[..]);
                pidx = g_dap_mem_pages.len;
                g_dap_mem_pages.push(DapMemPage { page_addr: page, off: doff, len: pbuf.len });
            } else {
                var exact: u8[>..] = [];
                if !dap_read_mem_exact(cur, take, exact) { return false; }
                out.append(exact[..take]);
                cur += take as u64;
                rem -= take;
                continue;
            }
        }
        let mp = g_dap_mem_pages[pidx];
        if mp.len < off + take { return false; }
        out.append(g_dap_mem_data[mp.off + off..mp.off + off + take]);
        cur += take as u64;
        rem -= take;
    }
    return true;
}

fn dap_read_uint_le(addr: u64, nbytes: i64) -> u64, bool {
    if nbytes <= 0 || nbytes > 8 { return 0, false; }
    var buf: u8[>..] = [];
    if !dap_read_mem(addr, nbytes, buf) { return 0, false; }
    var val: u64 = 0;
    for i in nbytes {
        val |= (buf[i] as u64) << ((i * 8) as u64);
    }
    return val, true;
}

fn dap_read_ptr(addr: u64) -> u64, bool {
    return dap_read_uint_le(addr, g_dap_pointer_bytes);
}

fn dap_read_uleb(addr: u64) -> u64, i64, bool {
    var val:    u64 = 0;
    var nbytes: i64 = 0;
    for i in 10 {
        var buf: u8[>..] = [];
        if !dap_read_mem(addr + (i as u64), 1, buf) { return 0, 0, false; }
        let b = buf[0];
        val |= ((b & 0x7F) as u64) << ((i * 7) as u64);
        nbytes = i + 1;
        if (b & 0x80) == 0 { return val, nbytes, true; }
    }
    return 0, 0, false;
}

fn dap_sign_extend(u: u64, bits: i64) -> i64 {
    if bits >= 64 { return u as! i64; }
    let sign: u64 = (1 as u64) << ((bits - 1) as u64);
    return ((u ^ sign) - sign) as! i64;
}

fn dap_looks_like_utf8(bytes: const u8[:], n: i64) -> bool {
    var i = 0;
    while i < n {
        let c = bytes[i];
        if c == 0 { return false; }
        if c < 0x20 && c != '\n' && c != '\r' && c != '\t' { return false; }
        if c == 0x7F { return false; }
        if c < 0x80 { i++; continue; }
        let slen = sh_utf8_seq_len(bytes[..n], i);
        if slen == 0 { return false; }
        i += slen;
    }
    return true;
}

fn dap_format_quoted_bytes(out: u8[>..]&, bytes: const u8[:], n: i64, truncated: bool) {
    out.push('"');
    for i in n {
        let c = bytes[i];
        if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '"' { out.append("\\\""); }
        else { out.push(c); }
    }
    if truncated { out.append("..."); }
    out.push('"');
}

// --- LLDB frame local & global address lookup -------------------------------

fn dap_resolve_global_addr(frame_id: i64, cname: const u8[:], storage: const u8[:]) -> u64 {
    var key: u8[>..] = [];
    key.append(storage);
    key.push(':');
    key.append(cname);
    for i in g_dap_global_addrs.len {
        if dap_sstr(g_dap_global_addrs[i].key) == key[..] {
            return g_dap_global_addrs[i].addr;
        }
    }
    var expr: u8[>..] = [];
    if storage == "global_block" {
        expr.append("&k_globals_main.");
        expr.append(cname);
    } else {
        expr.push('&');
        expr.append(cname);
    }
    var args: u8[>..] = [];
    args.push('{');
    var w = false;
    dap_j_kv_i64(args, w, "frameId", frame_id);
    dap_j_kv_str(args, w, "expression", expr[..]);
    dap_j_kv_str(args, w, "context", "watch");
    args.push('}');
    var resp_raw: u8[>..] = [];
    var addr:     u64     = 0;
    if dap_backend_req("evaluate", args[..], true, resp_raw) {
        var doc: json::Node[>..] = [];
        var dec: u8[>..]         = [];
        let root, err = json::parse(resp_raw[..], doc, dec);
        if err.len == 0 && dap_j_member_bool(root, "success", false) {
            let b = json::member(root, "body");
            if b {
                let mr = dap_j_member_str(b, "memoryReference");
                let ok1, v1 = sh_dap_parse_hex_addr(mr);
                if ok1 {
                    addr = v1;
                } else {
                    let ok2, v2 = sh_dap_parse_hex_addr(dap_j_member_str(b, "result"));
                    if ok2 { addr = v2; }
                }
            }
        }
    }
    g_dap_global_addrs.push(DapGlobalAddrCache {
        key:  dap_pool_add(g_dap_stop_strs, key[..]),
        addr: addr,
    });
    return addr;
}

fn dap_get_lldb_frame_vars(frame_id: i64) -> i64, i64 {
    for i in g_dap_lldb_frames.len {
        if g_dap_lldb_frames[i].frame_id == frame_id {
            return g_dap_lldb_frames[i].vars_off, g_dap_lldb_frames[i].vars_len;
        }
    }
    let off = g_dap_lldb_vars.len;
    var sc_args: u8[>..] = [];
    sc_args.push('{');
    var w = false;
    dap_j_kv_i64(sc_args, w, "frameId", frame_id);
    sc_args.push('}');
    var sc_resp: u8[>..] = [];
    if dap_backend_req("scopes", sc_args[..], true, sc_resp) {
        var doc: json::Node[>..] = [];
        var dec: u8[>..]         = [];
        let root, err = json::parse(sc_resp[..], doc, dec);
        if err.len == 0 && dap_j_member_bool(root, "success", false) {
            let sb = json::member(root, "body");
            var sc = dap_j_arr_first(json::member(sb, "scopes"));
            while sc {
                let hint = dap_j_member_str(sc, "presentationHint");
                let sname = dap_j_member_str(sc, "name");
                if hint == "locals" || sname == "Locals" {
                    let vref = dap_j_member_i64(sc, "variablesReference", 0);
                    if vref > 0 {
                        var v_args: u8[>..] = [];
                        v_args.push('{');
                        var w2 = false;
                        dap_j_kv_i64(v_args, w2, "variablesReference", vref);
                        v_args.push('}');
                        var v_resp: u8[>..] = [];
                        if dap_backend_req("variables", v_args[..], true, v_resp) {
                            var vdoc: json::Node[>..] = [];
                            var vdec: u8[>..]         = [];
                            let vroot, verr = json::parse(v_resp[..], vdoc, vdec);
                            if verr.len == 0 && dap_j_member_bool(vroot, "success", false) {
                                let vb = json::member(vroot, "body");
                                var vc = dap_j_arr_first(json::member(vb, "variables"));
                                while vc {
                                    g_dap_lldb_vars.push(DapLldbVar {
                                        name:     dap_pool_add(g_dap_stop_strs, dap_j_member_str(vc, "name")),
                                        value:    dap_pool_add(g_dap_stop_strs, dap_j_member_str(vc, "value")),
                                        type_str: dap_pool_add(g_dap_stop_strs, dap_j_member_str(vc, "type")),
                                        mem_ref:  dap_pool_add(g_dap_stop_strs, dap_j_member_str(vc, "memoryReference")),
                                        var_ref:  dap_j_member_i64(vc, "variablesReference", 0),
                                    });
                                    vc .= vc.next;
                                }
                                break;
                            }
                        }
                    }
                }
                sc .= sc.next;
            }
        }
    }
    let len = g_dap_lldb_vars.len - off;
    g_dap_lldb_frames.push(DapLldbFrameVars { frame_id: frame_id, vars_off: off, vars_len: len });
    return off, len;
}

fn dap_find_lldb_var(off: i64, len: i64, name: const u8[:]) -> i64 {
    var found = -1;
    for i in len {
        if dap_sstr(g_dap_lldb_vars[off + i].name) == name { found = off + i; }
    }
    return found;
}

fn dap_resolve_local_addr(frame_id: i64, loc_idx: i64) -> u64, bool {
    let loc = g_dap_locals[loc_idx];
    if loc.alias_global.len > 0 {
        let a = dap_resolve_global_addr(frame_id, dap_mstr(loc.alias_global), dap_mstr(loc.alias_global_storage));
        return a, a != 0;
    }
    let voff, vlen = dap_get_lldb_frame_vars(frame_id);
    var base_addr: u64 = 0;
    let cname = dap_mstr(loc.cname);
    let lv_idx = dap_find_lldb_var(voff, vlen, cname);
    if lv_idx >= 0 {
        let ok, v = sh_dap_parse_hex_addr(dap_sstr(g_dap_lldb_vars[lv_idx].mem_ref));
        if ok { base_addr = v; }
    }
    if base_addr == 0 {
        var expr: u8[>..] = [];
        expr.push('&');
        expr.append(cname);
        var args: u8[>..] = [];
        args.push('{');
        var w = false;
        dap_j_kv_i64(args, w, "frameId", frame_id);
        dap_j_kv_str(args, w, "expression", expr[..]);
        dap_j_kv_str(args, w, "context", "watch");
        args.push('}');
        var resp_raw: u8[>..] = [];
        if dap_backend_req("evaluate", args[..], true, resp_raw) {
            var doc: json::Node[>..] = [];
            var dec: u8[>..]         = [];
            let root, err = json::parse(resp_raw[..], doc, dec);
            if err.len == 0 && dap_j_member_bool(root, "success", false) {
                let b = json::member(root, "body");
                if b {
                    let ok1, v1 = sh_dap_parse_hex_addr(dap_j_member_str(b, "memoryReference"));
                    if ok1 {
                        base_addr = v1;
                    } else {
                        let ok2, v2 = sh_dap_parse_hex_addr(dap_j_member_str(b, "result"));
                        if ok2 { base_addr = v2; }
                    }
                }
            }
        }
    }
    if base_addr == 0 { return 0, false; }
    if loc.indirect {
        let ptr, ok = dap_read_ptr(base_addr);
        return ptr, ok && ptr != 0;
    }
    return base_addr, true;
}

fn dap_active_locals_for_frame(fi_idx: i64, out: i64[>..<]&) {
    out.clear();
    if fi_idx < 0 { return; }
    let fi = g_dap_frame_map[fi_idx];
    if fi.fn_idx < 0 { return; }
    let dfn = g_dap_fns[fi.fn_idx];
    for i in dfn.locals_len {
        let lidx = dfn.locals_off + i;
        let loc = g_dap_locals[lidx];
        var visible = loc.param || loc.captured;
        if !visible {
            let after_decl = if loc.for_binder { loc.decl_line <= fi.line } else { loc.decl_line < fi.line };
            let before_end = loc.end_line <= 0 || fi.line <= loc.end_line;
            visible = after_decl && before_end;
        }
        if !visible { continue; }
        let kname = dap_mstr(loc.kname);
        var slot = -1;
        for j in out.len {
            if dap_mstr(g_dap_locals[out[j]].kname) == kname {
                slot = j;
                break;
            }
        }
        if slot < 0 {
            out.push(lidx);
        } else {
            out[slot] = lidx;
        }
    }
}

// --- Recursive K value decoder ----------------------------------------------

struct DapDecodedVal {
    text:           DapSpan = DapSpan {},
    type_name:      DapSpan = DapSpan {},
    child_ref:      i64     = 0,
    named_vars:     i64     = 0,
    indexed_vars:   i64     = 0,
    bytes_consumed: i64     = 0,
}

recursive fn dap_decode_array_view(frame_id: i64, data_addr: u64, len: i64,
                                   t_idx: i64, depth: i64, create_handle: bool) -> DapDecodedVal {
    let t = g_dap_types[t_idx];
    var r = DapDecodedVal { type_name: dap_dadd(dap_mstr(t.kname)) };
    if len < 0 {
        r.text = dap_dadd("<invalid length>");
        return r;
    }
    if len == 0 {
        r.text = dap_dadd(if t.is_u8 { "\"\"" } else { "[]" });
        return r;
    }
    if data_addr == 0 {
        r.text = dap_dadd("<null data>");
        return r;
    }
    if t.is_u8 {
        let MAX_STR = 128;
        let n = if len < MAX_STR { len } else { MAX_STR };
        var buf: u8[>..] = [];
        if dap_read_mem(data_addr, n, buf) && dap_looks_like_utf8(buf[..], n) {
            var q: u8[>..] = [];
            dap_format_quoted_bytes(q, buf[..], n, len > MAX_STR);
            r.text = dap_dadd(q[..]);
            return r;
        }
    }
    let PREVIEW = 8;
    let show = if len < PREVIEW { len } else { PREVIEW };
    let sp_base = g_dap_rec_spans.len;
    let va_base = g_dap_rec_addrs.len;
    if !t.elem_bytes && t.elem_size >= 0 {
        for i in show {
            let ev = dap_decode_value(frame_id, data_addr + ((i * t.elem_size) as u64),
                                      dap_mstr(t.elem), false, depth + 1, false);
            g_dap_rec_spans.push(ev.text);
        }
    } else {
        var cur = data_addr;
        let walk_limit = if len < 64 { len } else { 64 };
        for i in walk_limit {
            g_dap_rec_addrs.push(cur);
            let ev = dap_decode_value(frame_id, cur, dap_mstr(t.elem), true, depth + 1, false);
            if i < show {
                g_dap_rec_spans.push(ev.text);
            }
            if ev.bytes_consumed <= 0 { break; }
            cur += ev.bytes_consumed as u64;
        }
    }
    let shown_cnt = g_dap_rec_spans.len - sp_base;
    let va_cnt = g_dap_rec_addrs.len - va_base;
    {
        var s: u8[>..] = [];
        s.push('[');
        for i in shown_cnt {
            if i > 0 { s.append(", "); }
            s.append(dap_dstr(g_dap_rec_spans[sp_base + i]));
        }
        if len > show {
            s.append(", ... (len=");
            format(s, len);
            s.push(')');
        }
        s.push(']');
        r.text = dap_dadd(s[..]);
    }
    g_dap_rec_spans.pop_n(shown_cnt);
    if create_handle && len > 0 {
        let va_off = g_dap_handle_var_addrs.len;
        for i in va_cnt {
            g_dap_handle_var_addrs.push(g_dap_rec_addrs[va_base + i]);
        }
        let cnt = if t.elem_bytes { va_cnt } else { len };
        let h = DapVarHandle {
            kind:          DAP_HANDLE_ELEMENTS,
            frame_id:      frame_id,
            data_addr:     data_addr,
            count:         cnt,
            elem_size:     t.elem_size,
            elem_type:     dap_pool_add(g_dap_stop_strs, dap_mstr(t.elem)),
            elem_bytes:    t.elem_bytes,
            var_addrs_off: va_off,
            var_addrs_len: va_cnt,
        };
        r.indexed_vars = cnt;
        r.child_ref = dap_alloc_handle(h);
    }
    g_dap_rec_addrs.pop_n(va_cnt);
    return r;
}

recursive fn dap_decode_struct_like(frame_id: i64, addr: u64, sname: const u8[:],
                                    kname:    const u8[:], fields_off: i64, fields_len: i64,
                                    is_bytes: bool, is_root: bool, depth: i64,
                                    create_handle: bool) -> DapDecodedVal {
    var r = DapDecodedVal { type_name: dap_dadd(kname) };
    let sp_base = g_dap_rec_spans.len;
    let ch_base = g_dap_rec_children.len;
    var cursor = addr;
    var total_consumed: i64 = 0;
    let MAX_INLINE = 4;
    for i in fields_len {
        let f = g_dap_fields[fields_off + i];
        var faddr: u64 = 0;
        var finline = false;
        if is_bytes {
            cursor += f.pad_before as u64;
            total_consumed += f.pad_before;
            faddr = cursor;
            finline = true;
        } else {
            faddr = addr + (f.offset as u64);
            finline = false;
        }
        var fv = DapDecodedVal {};
        var nc_addr: u64 = 0;
        var nc_inline = false;
        if is_root && f.root_ref {
            let ptr, pok = dap_read_ptr(faddr);
            if !pok || ptr == 0 {
                fv.text = dap_dadd("null");
            } else {
                let ft_idx = dap_map_find_type(dap_mstr(f.type_id));
                let ft_bytes = ft_idx >= 0 && g_dap_types[ft_idx].bytes;
                fv = dap_decode_value(frame_id, ptr, dap_mstr(f.type_id), ft_bytes, depth + 1, false);
                nc_addr = ptr;
                nc_inline = ft_bytes;
            }
        } else {
            fv = dap_decode_value(frame_id, faddr, dap_mstr(f.type_id), finline, depth + 1, false);
            nc_addr = faddr;
            nc_inline = finline;
            if is_bytes {
                cursor += fv.bytes_consumed as u64;
                total_consumed += fv.bytes_consumed;
            }
        }
        if i < MAX_INLINE {
            g_dap_rec_spans.push(fv.text);
        }
        if create_handle && nc_addr != 0 {
            g_dap_rec_children.push(DapNamedChild {
                name:         dap_pool_add(g_dap_stop_strs, dap_mstr(f.name)),
                addr:         nc_addr,
                type_id:      dap_pool_add(g_dap_stop_strs, dap_mstr(f.type_id)),
                inline_bytes: nc_inline,
            });
        }
    }
    let shown_cnt = g_dap_rec_spans.len - sp_base;
    let ch_cnt = g_dap_rec_children.len - ch_base;
    {
        var s: u8[>..] = [];
        if sname.len > 0 {
            s.append(sname);
            s.append(" {");
        } else {
            s.push('{');
        }
        for i in shown_cnt {
            let f = g_dap_fields[fields_off + i];
            s.append(if i > 0 { ", " } else { " " });
            s.append(dap_mstr(f.name));
            s.append(": ");
            s.append(dap_dstr(g_dap_rec_spans[sp_base + i]));
        }
        if fields_len > MAX_INLINE { s.append(", ..."); }
        if fields_len > 0 { s.push(' '); }
        s.push('}');
        r.text = dap_dadd(s[..]);
    }
    g_dap_rec_spans.pop_n(shown_cnt);
    r.bytes_consumed = total_consumed;
    if create_handle && ch_cnt > 0 {
        let ch_off = g_dap_handle_children.len;
        for i in ch_cnt {
            g_dap_handle_children.push(g_dap_rec_children[ch_base + i]);
        }
        let h = DapVarHandle {
            kind:       DAP_HANDLE_FIELDS,
            frame_id:   frame_id,
            fields_off: ch_off,
            fields_len: ch_cnt,
        };
        r.named_vars = ch_cnt;
        r.child_ref = dap_alloc_handle(h);
    }
    g_dap_rec_children.pop_n(ch_cnt);
    return r;
}

recursive fn dap_decode_value(frame_id: i64, addr: u64, type_id: const u8[:],
                              inline_bytes: bool, depth: i64, create_handle: bool) -> DapDecodedVal {
    var r = DapDecodedVal {};
    let t_idx = dap_map_find_type(type_id);
    if t_idx < 0 {
        r.text = dap_dadd("<unknown>");
        return r;
    }
    let t = g_dap_types[t_idx];
    r.type_name = dap_dadd(dap_mstr(t.kname));
    if depth > 6 {
        r.text = dap_dadd("...");
        if t.size > 0 { r.bytes_consumed = t.size; }
        return r;
    }
    if addr == 0 {
        r.text = dap_dadd("<unavailable>");
        return r;
    }

    if t.bytes && !inline_bytes {
        let ptr, ok = dap_read_ptr(addr);
        if !ok { r.text = dap_dadd("<unreadable>"); return r; }
        if ptr == 0 { r.text = dap_dadd("null"); return r; }
        return dap_decode_value(frame_id, ptr, type_id, true, depth, create_handle);
    }

    let kind = dap_mstr(t.kind);
    if kind == "int" {
        let nbytes = t.bits / 8;
        let u, ok = dap_read_uint_le(addr, nbytes);
        if !ok { r.text = dap_dadd("<unreadable>"); return r; }
        r.bytes_consumed = nbytes;
        var s: u8[>..] = [];
        if t.is_signed { format(s, dap_sign_extend(u, t.bits)); }
        else { format(s, u); }
        r.text = dap_dadd(s[..]);
        return r;
    }
    if kind == "varint" {
        let u, nb, ok = dap_read_uleb(addr);
        if !ok { r.text = dap_dadd("<unreadable>"); return r; }
        r.bytes_consumed = nb;
        var s: u8[>..] = [];
        format(s, u);
        r.text = dap_dadd(s[..]);
        return r;
    }
    if kind == "float" {
        var buf: u8[>..] = [];
        var s:   u8[>..] = [];
        if t.bits == 32 {
            if !dap_read_mem(addr, 4, buf) { r.text = dap_dadd("<unreadable>"); return r; }
            let fv, _ = binary::read_f32le(buf[..], 0);
            dap_fmt_f32_g(s, fv);
            r.bytes_consumed = 4;
        } else {
            if !dap_read_mem(addr, 8, buf) { r.text = dap_dadd("<unreadable>"); return r; }
            let dv, _ = binary::read_f64le(buf[..], 0);
            dap_fmt_f64_g(s, dv);
            r.bytes_consumed = 8;
        }
        r.text = dap_dadd(s[..]);
        return r;
    }
    if kind == "bool" {
        let u, ok = dap_read_uint_le(addr, 1);
        if !ok { r.text = dap_dadd("<unreadable>"); return r; }
        r.text = dap_dadd(if u != 0 { "true" } else { "false" });
        r.bytes_consumed = 1;
        return r;
    }
    if kind == "callable" {
        var s: u8[>..] = [];
        s.append("<fn ");
        s.append(dap_mstr(t.kname));
        s.push('>');
        r.text = dap_dadd(s[..]);
        r.bytes_consumed = if t.size > 0 { t.size } else { 0 };
        return r;
    }
    if kind == "slice" {
        let data, ok1 = dap_read_ptr(addr);
        let len_u, ok2 = dap_read_uint_le(addr + (g_dap_pointer_bytes as u64), 8);
        if !ok1 || !ok2 { r.text = dap_dadd("<unreadable>"); return r; }
        r = dap_decode_array_view(frame_id, data, len_u as! i64, t_idx, depth, create_handle);
        r.bytes_consumed = g_dap_pointer_bytes + 8;
        return r;
    }
    if kind == "array" {
        let akind = dap_mstr(t.akind);
        if akind == "fixed" {
            r = dap_decode_array_view(frame_id, addr, t.count, t_idx, depth, create_handle);
            r.bytes_consumed = if t.size > 0 { t.size } else { 0 };
            return r;
        }
        if akind == "limited" {
            if !t.bytes {
                let len_u, ok = dap_read_uint_le(addr, t.len_bits / 8);
                if !ok { r.text = dap_dadd("<unreadable>"); return r; }
                r = dap_decode_array_view(frame_id, addr + (t.data_offset as u64), len_u as! i64,
                                          t_idx, depth, create_handle);
                r.bytes_consumed = if t.size > 0 { t.size } else { 0 };
                return r;
            }
            let cap_u, ok1 = dap_read_uint_le(addr, 4);
            let len_u, ok2 = dap_read_uint_le(addr + 4, 4);
            if !ok1 || !ok2 { r.text = dap_dadd("<unreadable>"); return r; }
            r = dap_decode_array_view(frame_id, addr + 8, len_u as! i64, t_idx, depth, create_handle);
            let esz = if t.elem_size > 0 { t.elem_size } else { 0 };
            r.bytes_consumed = 8 + (cap_u as! i64) * esz;
            return r;
        }
        if akind == "resizable" {
            let base, ok1 = dap_read_ptr(addr);
            let len_u, ok2 = dap_read_uint_le(addr + (g_dap_pointer_bytes as u64), 8);
            if !ok1 || !ok2 { r.text = dap_dadd("<unreadable>"); return r; }
            r = dap_decode_array_view(frame_id, base, len_u as! i64, t_idx, depth, create_handle);
            r.bytes_consumed = g_dap_pointer_bytes + 8;
            return r;
        }
        if akind == "var" {
            var len_u: u64 = 0;
            var pref:  i64 = 0;
            if t.len_varint {
                let lu, nb, ok = dap_read_uleb(addr);
                if !ok { r.text = dap_dadd("<unreadable>"); return r; }
                len_u = lu;
                pref = nb;
            } else {
                pref = t.len_bits / 8;
                let lu, ok = dap_read_uint_le(addr, pref);
                if !ok { r.text = dap_dadd("<unreadable>"); return r; }
                len_u = lu;
            }
            r = dap_decode_array_view(frame_id, addr + (pref as u64), len_u as! i64,
                                      t_idx, depth, create_handle);
            if !t.elem_bytes && t.elem_size >= 0 {
                r.bytes_consumed = pref + (len_u as! i64) * t.elem_size;
            } else {
                var cur = addr + (pref as u64);
                var wi: u64 = 0;
                while wi < len_u && wi < 256 {
                    let ev = dap_decode_value(frame_id, cur, dap_mstr(t.elem), true, depth + 1, false);
                    if ev.bytes_consumed <= 0 { break; }
                    cur += ev.bytes_consumed as u64;
                    wi++;
                }
                r.bytes_consumed = (cur - addr) as! i64;
            }
            return r;
        }
    }
    if kind == "struct" {
        r = dap_decode_struct_like(frame_id, addr, dap_mstr(t.sname), dap_mstr(t.kname),
                                   t.fields_off, t.fields_len, t.bytes, t.root, depth, create_handle);
        if !t.bytes && t.size > 0 { r.bytes_consumed = t.size; }
        return r;
    }
    if kind == "enum" {
        let tag, ok = dap_read_uint_le(addr, t.tag_size);
        if !ok { r.text = dap_dadd("<unreadable>"); return r; }
        var matched = -1;
        for i in t.variants_len {
            if (g_dap_variants[t.variants_off + i].tag as! u64) == tag {
                matched = t.variants_off + i;
                break;
            }
        }
        if matched < 0 {
            var s: u8[>..] = [];
            s.append("<invalid tag ");
            format(s, tag);
            s.push('>');
            r.text = dap_dadd(s[..]);
            if !t.bytes && t.size > 0 { r.bytes_consumed = t.size; }
            return r;
        }
        let v = g_dap_variants[matched];
        var vn_sp = DapSpan {};
        {
            var vname: u8[>..] = [];
            let ename = dap_mstr(t.ename);
            if ename.len > 0 {
                vname.append(ename);
                vname.push('.');
            }
            vname.append(dap_mstr(v.name));
            vn_sp = dap_dadd(vname[..]);
        }
        let fixed_sz = if t.size > t.tag_size { t.size } else { t.tag_size };
        if v.fields_len == 0 {
            r.text = vn_sp;
            r.bytes_consumed = if t.bytes { t.tag_size } else { fixed_sz };
            return r;
        }
        r = dap_decode_struct_like(frame_id, addr + (t.tag_size as u64), dap_dstr(vn_sp), dap_mstr(t.kname),
                                   v.fields_off, v.fields_len, t.bytes, false, depth, create_handle);
        r.bytes_consumed = if t.bytes { t.tag_size + r.bytes_consumed } else { fixed_sz };
        return r;
    }
    if kind == "ref" {
        var target_addr: u64 = 0;
        var consumed = if t.size > 0 { t.size } else { 0 };
        if t.rel_bits > 0 {
            let nbytes = t.rel_bits / 8;
            let raw, ok = dap_read_uint_le(addr, nbytes);
            if !ok { r.text = dap_dadd("<unreadable>"); return r; }
            consumed = nbytes;
            if raw == 0 && t.optional {
                r.text = dap_dadd("null");
                r.bytes_consumed = consumed;
                return r;
            }
            let pool = dap_mstr(t.pool);
            if pool.len > 0 {
                let paddr = dap_resolve_global_addr(frame_id, pool, dap_mstr(t.pool_storage));
                var pbase: u64 = 0;
                var pok = false;
                if paddr != 0 { pbase, pok = dap_read_ptr(paddr); }
                if paddr == 0 || !pok || pbase == 0 {
                    r.text = dap_dadd("<unreadable pool ref>");
                    r.bytes_consumed = consumed;
                    return r;
                }
                target_addr = pbase - 1 + raw;
            } else {
                target_addr = ((addr as! i64) + dap_sign_extend(raw, t.rel_bits)) as! u64;
            }
        } else if t.rel_varint {
            let raw, nb, ok = dap_read_uleb(addr);
            if !ok { r.text = dap_dadd("<unreadable>"); return r; }
            consumed = nb;
            if raw == 0 && t.optional {
                r.text = dap_dadd("null");
                r.bytes_consumed = consumed;
                return r;
            }
            let pool = dap_mstr(t.pool);
            if pool.len > 0 {
                let paddr = dap_resolve_global_addr(frame_id, pool, dap_mstr(t.pool_storage));
                var pbase: u64 = 0;
                var pok = false;
                if paddr != 0 { pbase, pok = dap_read_ptr(paddr); }
                if paddr == 0 || !pok || pbase == 0 {
                    r.text = dap_dadd("<unreadable pool ref>");
                    r.bytes_consumed = consumed;
                    return r;
                }
                target_addr = pbase - 1 + raw;
            } else {
                let zig = ((raw >> 1) ^ (0 - (raw & 1))) as! i64;
                target_addr = ((addr as! i64) + zig) as! u64;
            }
        } else {
            let ta, ok = dap_read_ptr(addr);
            if !ok { r.text = dap_dadd("<unreadable>"); return r; }
            target_addr = ta;
            if target_addr == 0 {
                r.text = dap_dadd("null");
                r.bytes_consumed = consumed;
                return r;
            }
        }
        let inner = dap_decode_value(frame_id, target_addr, dap_mstr(t.target),
                                     t.target_bytes, depth + 1, create_handle);
        if t.optional {
            r.text = inner.text;
        } else {
            var s: u8[>..] = [];
            s.push('&');
            s.append(dap_dstr(inner.text));
            r.text = dap_dadd(s[..]);
        }
        r.child_ref = inner.child_ref;
        r.named_vars = inner.named_vars;
        r.indexed_vars = inner.indexed_vars;
        r.bytes_consumed = consumed;
        return r;
    }

    var s: u8[>..] = [];
    s.push('<');
    s.append(dap_mstr(t.kname));
    s.push('>');
    r.text = dap_dadd(s[..]);
    r.bytes_consumed = if t.size > 0 { t.size } else { 0 };
    return r;
}

fn dap_decode_local(frame_id: i64, loc_idx: i64, create_handle: bool) -> DapDecodedVal {
    let loc = g_dap_locals[loc_idx];
    let addr, ok = dap_resolve_local_addr(frame_id, loc_idx);
    if !ok {
        var r = DapDecodedVal { text: dap_dadd("<unavailable>") };
        let tit = dap_map_find_type(dap_mstr(loc.type_id));
        if tit >= 0 { r.type_name = dap_dadd(dap_mstr(g_dap_types[tit].kname)); }
        return r;
    }
    if loc.direct_pointee {
        let tit = dap_map_find_type(dap_mstr(loc.type_id));
        if tit >= 0 && dap_mstr(g_dap_types[tit].kind) == "ref" {
            let t = g_dap_types[tit];
            let inner = dap_decode_value(frame_id, addr, dap_mstr(t.target), false, 0, create_handle);
            var dv = DapDecodedVal {
                type_name:      dap_dadd(dap_mstr(t.kname)),
                child_ref:      inner.child_ref,
                named_vars:     inner.named_vars,
                indexed_vars:   inner.indexed_vars,
                bytes_consumed: inner.bytes_consumed,
            };
            if t.optional {
                dv.text = inner.text;
            } else {
                var s: u8[>..] = [];
                s.push('&');
                s.append(dap_dstr(inner.text));
                dv.text = dap_dadd(s[..]);
            }
            return dv;
        }
    }
    return dap_decode_value(frame_id, addr, dap_mstr(loc.type_id), false, 0, create_handle);
}

fn dap_write_variable_json(out: u8[>..]&, name: const u8[:], dv: DapDecodedVal&) {
    out.push('{');
    var w = false;
    dap_j_kv_str(out, w, "name", name);
    dap_j_kv_str(out, w, "value", dap_dstr(dv.text));
    let tn = dap_dstr(dv.type_name);
    if tn.len > 0 { dap_j_kv_str(out, w, "type", tn); }
    dap_j_kv_i64(out, w, "variablesReference", dv.child_ref);
    if dv.named_vars > 0 { dap_j_kv_i64(out, w, "namedVariables", dv.named_vars); }
    if dv.indexed_vars > 0 { dap_j_kv_i64(out, w, "indexedVariables", dv.indexed_vars); }
    out.push('}');
}
