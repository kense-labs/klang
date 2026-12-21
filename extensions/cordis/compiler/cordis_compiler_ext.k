// Pure-K Cordis compiler & LSP extension adapter (compiled via `k build --shared`
// into `libk_cordis_ext`, loaded dynamically by `k` ONLY when K_ENABLE_CORDIS=ON).
// Replaces cordis_compiler_ext.cpp, cordis_diagnostics.h, and src/compiler_extension.h.

import std;
import os;
import json;
import ffi;
import cordis_service from "../pkg";

const CORDIS_HELP: const u8[:] =
    "usage: k cordis resolve service --manifest file [--provider id]\n\nPrints the content-addressed provider graph as JSON. It reads local files\nand resolves the selected service without loading provider code.\n\nOptions:\n  --manifest file       Read the Cordis provider catalog.\n  --provider id         Override the root service's selection.\n";

const COMPILE_HELP_OPTS: const u8[:] =
    "  --cordis-manifest file\n                        Select trusted diagnostics providers for this invocation.\n  --cordis-lock file    Verify the provider graph before activating it. Generate\n                        the lock with k lsp --cordis-manifest file --cordis-graph.\n                        Supply both options together.\n";

const LSP_HELP_USAGE: const u8[:] =
    " [--cordis-manifest file]\n       k lsp --cordis-manifest file --cordis-graph";

const LSP_HELP_OPTS: const u8[:] =
    "  --cordis-manifest file\n                        Select trusted native diagnostics providers for this server.\n  --cordis-graph        Print the resolved graph or error as JSON without activation.\n";

const K_CORDIS_ERROR:   u32 = 1;
const K_CORDIS_WARNING: u32 = 2;

extern ptr fn call_diag_inspect(fp: u64, state: u64, snap: u64, emit_cb: u64, ctx: u64);

// ---- Reference-counted diagnostic provider generations ----------------------

struct DiagGen {
    alive:     bool               = false,
    pins:      i64                = 0,
    handle:    u64                = 0,
    api:       u64                = 0,
    state:     u64                = 0,
    id:        cordis_graph::Span = cordis_graph::Span {},
    snap_dir:  cordis_graph::Span = cordis_graph::Span {},
    snap_file: cordis_graph::Span = cordis_graph::Span {},
}

var g_gen_pool: u8[>..]      = [];
var g_gens:     DiagGen[>..] = [];

fn gen_release(idx: i64) {
    if idx < 0 || idx >= g_gens.len { return; }
    if !g_gens[idx].alive { return; }
    g_gens[idx].pins -= 1;
    if g_gens[idx].pins > 0 { return; }
    let g = g_gens[idx];
    g_gens[idx].alive = false;
    g_gens[idx].handle = 0;
    g_gens[idx].api = 0;
    g_gens[idx].state = 0;
    cordis_service::stop_and_close_provider(
        g.handle, g.api, g.state,
        cordis_graph::span_str(g_gen_pool[..], g.snap_dir),
        cordis_graph::span_str(g_gen_pool[..], g.snap_file));
}

fn gen_pin(idx: i64) -> i64 {
    if idx < 0 || idx >= g_gens.len || !g_gens[idx].alive { return -1; }
    g_gens[idx].pins += 1;
    idx
}

// ---- Session state (separate LSP and Compile sessions) ----------------------

var g_lsp_active: bool                  = false;
var g_lsp_cat:    cordis_graph::Catalog = cordis_graph::Catalog {};
var g_lsp_graph:  cordis_graph::Graph   = cordis_graph::Graph {};
var g_lsp_gen:    i64                   = -1;

var g_cmp_active: bool                  = false;
var g_cmp_cat:    cordis_graph::Catalog = cordis_graph::Catalog {};
var g_cmp_graph:  cordis_graph::Graph   = cordis_graph::Graph {};
var g_cmp_gen:    i64                   = -1;
var g_cmp_doc:    u8[>..]               = [];

// Active inspection sink buffer (serialized per call).
var g_emit_files_count: i64     = 0;
var g_emit_count:       i64     = 0;
var g_emit_buf:         u8[>..] = [];

export raw "k_cordis_ext_emit_cb" fn ext_emit_cb(ctx: u64, d: u64) -> i32 {
    let _ = ctx;
    if d == 0 { return 0; }
    let file_index = ffi::load_i32(d);
    let line = ffi::load_i32(d + 4);
    let col = ffi::load_i32(d + 8);
    let end_line = ffi::load_i32(d + 12);
    let end_col = ffi::load_i32(d + 16);
    let sev = ffi::load_u32(d + 20);
    let msg_ptr = ffi::load_u64(d + 24);
    let msg_len = ffi::load_u64(d + 32);

    if file_index < 0 || file_index >= g_emit_files_count { return 0; }
    if line <= 0 || col < 0 || end_line < 0 || end_col < 0 { return 0; }
    if end_line > 0 {
        if col == 0 || end_col == 0 { return 0; }
        if end_line < line || (end_line == line && end_col < col) { return 0; }
    } else if end_col != 0 {
        return 0;
    }
    if sev != K_CORDIS_WARNING && sev != K_CORDIS_ERROR { return 0; }
    if msg_ptr == 0 || msg_len == 0 || msg_len > 16777216 { return 0; }

    g_emit_count += 1;
    g_emit_buf.push(if sev == K_CORDIS_WARNING { '1' } else { '0' });
    g_emit_buf.push(0);
    format(g_emit_buf, file_index); g_emit_buf.push(0);
    format(g_emit_buf, line);       g_emit_buf.push(0);
    format(g_emit_buf, col);        g_emit_buf.push(0);
    format(g_emit_buf, end_line);   g_emit_buf.push(0);
    format(g_emit_buf, end_col);    g_emit_buf.push(0);
    let _ = ffi::bytes(msg_ptr, msg_len as! i64, g_emit_buf);
    g_emit_buf.push(0);
    1
}

// ---- Wire / reply helpers ---------------------------------------------------

fn set_reply(reply_out: u64, reply_len_out: u64, data: const u8[:]) {
    if reply_out == 0 || reply_len_out == 0 { return; }
    let buf = if cordis_service::fault_inject("cordis.ext.reply_oom") { 0 } else { ffi::alloc(data.len + 1) };
    if buf == 0 {
        ffi::store_u64(reply_out, 0);
        ffi::store_u64(reply_len_out, 0);
        return;
    }
    if data.len > 0 { let _ = ffi::write_bytes(buf, data); }
    ffi::store_u8(buf + (data.len as u64), 0);
    ffi::store_u64(reply_out, buf);
    ffi::store_u64(reply_len_out, data.len as u64);
}

fn next_nul(s: const u8[:], pos: i64&) -> const u8[:] {
    if pos >= s.len { return ""; }
    var i = pos;
    while i < s.len && s[i] != 0 { i += 1; }
    let r = s[pos..i];
    pos = if i < s.len { i + 1 } else { s.len };
    r
}

fn parse_i64_tok(tok: const u8[:]) -> i64 {
    if tok.len == 0 { return 0; }
    var neg = false;
    var i: i64 = 0;
    if tok[0] == '-' { neg = true; i = 1; }
    var v: i64 = 0;
    while i < tok.len {
        let c = tok[i];
        if c < '0' || c > '9' { break; }
        v = v * 10 + (c - '0');
        i += 1;
    }
    if neg { -v } else { v }
}

fn next_i64(s: const u8[:], pos: i64&) -> i64 {
    parse_i64_tok(next_nul(s, pos))
}

fn next_bytes(s: const u8[:], pos: i64&) -> const u8[:] {
    let n = next_i64(s, pos);
    if n <= 0 || pos + n > s.len { return ""; }
    let r = s[pos..(pos + n)];
    pos += n;
    r
}

fn pack_ext_error(e: cordis_graph::GraphError&, out: u8[>..]&) {
    out.clear();
    out.append("cordis"); out.push(0);
    out.append("cordis"); out.push(0);
    var data: u8[>..] = [];
    cordis_graph::graph_error_data(e, data);
    out.append(data[..]); out.push(0);
    out.append(e.msg[..]); out.push(0);
}

fn escape_c_string(s: const u8[:], out: u8[>..]&) {
    out.push('"');
    for i in 0..s.len {
        let c = s[i];
        if c == '\\' || c == '"' {
            out.push('\\');
            out.push(c);
        } else if c < 0x20 || c >= 0x7F {
            out.push('\\');
            out.push('0' + ((c >> 6) & 7));
            out.push('0' + ((c >> 3) & 7));
            out.push('0' + (c & 7));
        } else {
            out.push(c);
        }
    }
    out.push('"');
}

// ---- Diagnostics provider activation & inspection ---------------------------

fn read_diag_catalog(manifest: const u8[:], exe: const u8[:],
                     out: cordis_graph::Catalog&, err: cordis_graph::GraphError&) -> bool {
    var linked = cordis_graph::LinkedList {};
    cordis_graph::linked_add(linked, "builtin", "diagnostics", 1, exe);
    cordis_graph::catalog_load(manifest, linked, out, err)
}

fn activate_diag_graph(resolved: cordis_graph::Graph&, cur_gen: i64&,
                       err: cordis_graph::GraphError&) -> bool {
    cordis_graph::graph_error_clear(err);
    let pidx = cordis_graph::graph_find_provider_idx(resolved, "diagnostics");
    if pidx < 0 { return false; }
    let p = resolved.providers[pidx];
    let pid = cordis_graph::span_str(resolved.pool[..], p.id);
    if resolved.providers.len > 1 {
        var ch = cordis_graph::StrList {};
        cordis_graph::strlist_push(ch, str("diagnostics=", pid)[..]);
        var empty = cordis_graph::StrList {};
        cordis_graph::graph_error_set_full(
            err, "unsupported_service", ch,
            "the language server can only activate the diagnostics service", empty);
        return false;
    }
    var new_gen: i64 = -1;
    if !p.linked {
        let art = cordis_graph::span_str(resolved.pool[..], p.artifact);
        let dig = cordis_graph::span_str(resolved.pool[..], p.digest);
        var h:     u64     = 0;
        var api:   u64     = 0;
        var state: u64     = 0;
        var sdir:  u8[>..] = [];
        var sfile: u8[>..] = [];
        var emsg:  u8[>..] = [];
        let rc = cordis_service::load_and_start_provider(
            art, dig, "diagnostics", "k_cordis_diagnostics_v1", pid, 1, 32, 24,
            h, api, state, sdir, sfile, emsg);
        if rc != cordis_service::ERR_OK {
            let code = if rc == cordis_service::ERR_CHANGED { "changed_input" }
                       else if rc == cordis_service::ERR_ABI { "incompatible_abi" }
                       else { "activation_failed" };
            var ch = cordis_graph::StrList {};
            cordis_graph::strlist_push(ch, str("diagnostics=", pid)[..]);
            var empty = cordis_graph::StrList {};
            cordis_graph::graph_error_set_full(err, code, ch, emsg[..], empty);
            return false;
        }
        new_gen = g_gens.len;
        g_gens.push(DiagGen {
            alive:     true,
            pins:      1,
            handle:    h,
            api:       api,
            state:     state,
            id:        cordis_graph::pool_put(g_gen_pool, pid),
            snap_dir:  cordis_graph::pool_put(g_gen_pool, sdir[..]),
            snap_file: cordis_graph::pool_put(g_gen_pool, sfile[..]),
        });
    }
    if cordis_service::fault_inject("cordis.ext.verify_fail") || !cordis_graph::graph_verify_inputs(resolved, err) {
        if new_gen >= 0 { gen_release(new_gen); }
        return false;
    }
    let old = cur_gen;
    cur_gen = new_gen;
    if old >= 0 { gen_release(old); }
    true
}

fn inspect_with_gen(gen_idx: i64, root: const u8[:], packed_snap: const u8[:],
                    out_packed: u8[>..]&) -> bool {
    out_packed.clear();
    if gen_idx < 0 || gen_idx >= g_gens.len || !g_gens[gen_idx].alive { return false; }
    let g = g_gens[gen_idx];
    let inspect_fp = ffi::load_u64(g.api + 24);
    if inspect_fp == 0 { return false; }

    var pos: i64 = 0;
    let nf = next_i64(packed_snap, pos);
    let src_arr = if nf > 0 { ffi::alloc(nf * 32) } else { 0 };
    defer if src_arr != 0 { ffi::free(src_arr); }
    for i in 0..nf {
        let p = next_bytes(packed_snap, pos);
        let t = next_bytes(packed_snap, pos);
        let base = src_arr + ((i * 32) as u64);
        ffi::store_u64(base, ffi::slice_ptr(p));
        ffi::store_u64(base + 8, p.len as u64);
        ffi::store_u64(base + 16, ffi::slice_ptr(t));
        ffi::store_u64(base + 24, t.len as u64);
    }

    let nd = next_i64(packed_snap, pos);
    let diag_arr = if nd > 0 { ffi::alloc(nd * 40) } else { 0 };
    defer if diag_arr != 0 { ffi::free(diag_arr); }
    for i in 0..nd {
        let warn = next_i64(packed_snap, pos) != 0;
        let fi = next_i64(packed_snap, pos) as! i32;
        let ln = next_i64(packed_snap, pos) as! i32;
        let cl = next_i64(packed_snap, pos) as! i32;
        let el = next_i64(packed_snap, pos) as! i32;
        let ec = next_i64(packed_snap, pos) as! i32;
        let msg = next_bytes(packed_snap, pos);
        let base = diag_arr + ((i * 40) as u64);
        ffi::store_i32(base, fi);
        ffi::store_i32(base + 4, ln);
        ffi::store_i32(base + 8, cl);
        ffi::store_i32(base + 12, el);
        ffi::store_i32(base + 16, ec);
        ffi::store_u32(base + 20, if warn { K_CORDIS_WARNING } else { K_CORDIS_ERROR });
        ffi::store_u64(base + 24, ffi::slice_ptr(msg));
        ffi::store_u64(base + 32, msg.len as u64);
    }

    let snap = ffi::alloc(48);
    defer if snap != 0 { ffi::free(snap); }
    ffi::store_u64(snap, ffi::slice_ptr(root));
    ffi::store_u64(snap + 8, root.len as u64);
    ffi::store_u64(snap + 16, src_arr);
    ffi::store_u64(snap + 24, nf as u64);
    ffi::store_u64(snap + 32, diag_arr);
    ffi::store_u64(snap + 40, nd as u64);

    g_emit_files_count = nf;
    g_emit_count = 0;
    g_emit_buf.clear();
    call_diag_inspect(inspect_fp, g.state, snap, c_fn_ptr(ext_emit_cb), 0);

    out_packed.append("cordis/");
    out_packed.append(cordis_graph::span_str(g_gen_pool[..], g.id));
    out_packed.push(0);
    format(out_packed, g_emit_count);
    out_packed.push(0);
    out_packed.append(g_emit_buf[..]);
    true
}

fn lsp_active_id() -> const u8[:] {
    if g_lsp_gen >= 0 && g_lsp_gen < g_gens.len && g_gens[g_lsp_gen].alive {
        return cordis_graph::span_str(g_gen_pool[..], g_gens[g_lsp_gen].id);
    }
    "builtin"
}

fn lsp_reset() {
    if g_lsp_gen >= 0 {
        gen_release(g_lsp_gen);
        g_lsp_gen = -1;
    }
    cordis_graph::graph_clear(g_lsp_graph);
    cordis_graph::catalog_clear(g_lsp_cat);
    g_lsp_active = false;
}

fn cmp_reset() {
    if g_cmp_gen >= 0 {
        gen_release(g_cmp_gen);
        g_cmp_gen = -1;
    }
    cordis_graph::graph_clear(g_cmp_graph);
    cordis_graph::catalog_clear(g_cmp_cat);
    g_cmp_doc.clear();
    g_cmp_active = false;
}

// ---- Main C-ABI extension dispatcher (`k_cordis_ext_dispatch`) --------------

export raw "k_cordis_ext_free" fn cordis_ext_free(p: u64) {
    ffi::free(p);
}

export raw "k_cordis_ext_dispatch" fn cordis_ext_dispatch(
    ctx:       u64, op: i64,
    a_ptr:     u64, a_len: i64,
    b_ptr:     u64, b_len: i64,
    reply_out: u64, reply_len_out: u64,
) -> i64 {
    let _ = ctx;
    var a_buf: u8[>..] = [];
    if a_ptr != 0 && a_len > 0 { let _ = ffi::bytes(a_ptr, a_len, a_buf); }
    var b_buf: u8[>..] = [];
    if b_ptr != 0 && b_len > 0 { let _ = ffi::bytes(b_ptr, b_len, b_buf); }
    let a = a_buf[..];
    let b = b_buf[..];

    if op == 0 {
        // Experimental LSP capabilities
        if !g_lsp_active || !cordis_graph::catalog_enabled(g_lsp_cat) { return 0; }
        set_reply(reply_out, reply_len_out, "{\"klangCordisDiagnostics\":1,\"klangCordisGraph\":1}");
        return 1;
    }

    if op == 1 {
        // Handle custom LSP request
        if !g_lsp_active { return 0; }
        if cordis_graph::bytes_eq(a, "klang/cordis/selectDiagnostics") {
            var doc:     json::Node[>..] = [];
            var decoded: u8[>..]         = [];
            let root, _ = json::parse(b, doc, decoded);
            let params = if root { json::member(root, "params") } else { null };
            var prov_buf: u8[>..] = [];
            var prov_ok = false;
            if params {
                let ps, pok = json::as_string(json::member(params, "provider"));
                if pok { prov_buf.append(ps); prov_ok = true; }
            }
            if !prov_ok || prov_buf.len == 0 {
                var rep: u8[>..] = [];
                rep.append("32602"); rep.push(0);
                rep.append("expected a Cordis diagnostics provider identifier"); rep.push(0);
                set_reply(reply_out, reply_len_out, rep[..]);
                return 2;
            }
            let pid = prov_buf[..];
            var dirty = false;
            if g_lsp_graph.identity.len == 0 || !cordis_graph::bytes_eq(lsp_active_id(), pid) {
                var resolved = cordis_graph::Graph {};
                var err = cordis_graph::GraphError {};
                if !cordis_graph::catalog_resolve(g_lsp_cat, "diagnostics", pid, resolved, err) ||
                   !activate_diag_graph(resolved, g_lsp_gen, err) {
                    var rep: u8[>..] = [];
                    rep.append("32000"); rep.push(0);
                    rep.append(err.msg[..]); rep.push(0);
                    var ed: u8[>..] = [];
                    cordis_graph::graph_error_data(err, ed);
                    rep.append(ed[..]);
                    set_reply(reply_out, reply_len_out, rep[..]);
                    return 2;
                }
                let _ = cordis_graph::catalog_resolve(g_lsp_cat, "diagnostics", pid, g_lsp_graph, err);
                dirty = true;
            }
            var rep: u8[>..] = [];
            rep.append("{\"provider\":");
            cordis_graph::json_quote(rep, lsp_active_id());
            rep.push('}');
            set_reply(reply_out, reply_len_out, rep[..]);
            return (if dirty { 4 } else { 0 }) | 1;
        }
        if cordis_graph::bytes_eq(a, "klang/cordis/graph") {
            if g_lsp_graph.identity.len > 0 {
                var gdoc: u8[>..] = [];
                cordis_graph::graph_document(g_lsp_graph, gdoc);
                set_reply(reply_out, reply_len_out, gdoc[..]);
                return 1;
            }
            return 3;
        }
        return 0;
    }

    if op == 2 {
        // LSP Inspect with current active provider
        if !g_lsp_active || g_lsp_gen < 0 { return 0; }
        let p = gen_pin(g_lsp_gen);
        if p < 0 { return 0; }
        var out: u8[>..] = [];
        let ok = inspect_with_gen(p, a, b, out);
        gen_release(p);
        if !ok { return 0; }
        set_reply(reply_out, reply_len_out, out[..]);
        return 1;
    }

    if op == 3 {
        // Create LSP session
        lsp_reset();
        var manifest: u8[>..] = [];
        var pos:      i64     = 0;
        while pos < b.len {
            let k = next_nul(b, pos);
            if k.len == 0 && pos >= b.len { break; }
            let v = next_nul(b, pos);
            if cordis_graph::bytes_eq(k, "--cordis-manifest") {
                manifest.clear();
                manifest.append(v);
            }
        }
        if manifest.len == 0 { return 0; }
        var err = cordis_graph::GraphError {};
        if !read_diag_catalog(manifest[..], a, g_lsp_cat, err) ||
           !cordis_graph::catalog_resolve(g_lsp_cat, "diagnostics", "", g_lsp_graph, err) ||
           !activate_diag_graph(g_lsp_graph, g_lsp_gen, err) {
            set_reply(reply_out, reply_len_out, err.msg[..]);
            lsp_reset();
            return -2;
        }
        g_lsp_active = true;
        return 1;
    }

    if op == 4 {
        // Run LSP pre-server action (--cordis-graph)
        var manifest: u8[>..] = [];
        var print_graph = false;
        var pos: i64 = 0;
        while pos < b.len {
            let k = next_nul(b, pos);
            if k.len == 0 && pos >= b.len { break; }
            let v = next_nul(b, pos);
            if cordis_graph::bytes_eq(k, "--cordis-manifest") {
                manifest.clear();
                manifest.append(v);
            } else if cordis_graph::bytes_eq(k, "--cordis-graph") {
                print_graph = true;
            }
        }
        if !print_graph { return 0; }
        var cat = cordis_graph::Catalog {};
        var graph = cordis_graph::Graph {};
        var err = cordis_graph::GraphError {};
        var ok = true;
        if manifest.len > 0 {
            ok = read_diag_catalog(manifest[..], a, cat, err);
        }
        if ok {
            ok = cordis_graph::catalog_resolve(cat, "diagnostics", "", graph, err);
        }
        if ok {
            var gdoc: u8[>..] = [];
            cordis_graph::graph_document(graph, gdoc);
            gdoc.push('\n');
            write_stdout(gdoc[..]);
            flush_stdout();
            return 100;
        }
        var ed: u8[>..] = [];
        cordis_graph::graph_error_data(err, ed);
        write_stdout("{\"error\":");
        write_stdout(ed[..]);
        write_stdout("}\n");
        flush_stdout();
        return 101;
    }

    if op == 5 {
        lsp_reset();
        return 1;
    }

    if op == 6 {
        return if g_lsp_active && g_lsp_gen >= 0 && g_gens[g_lsp_gen].alive { 1 } else { 0 };
    }

    if op == 10 {
        // AppendModuleDirs
        let exedir = cordis_graph::dir_of(a);
        var out: u8[>..] = [];
        out.append(exedir); out.append("extensions/cordis/pkg/"); out.push(0);
        out.append(exedir); out.append("../extensions/cordis/pkg/"); out.push(0);
        out.append(exedir); out.append("../../extensions/cordis/pkg/"); out.push(0);
        out.append(exedir); out.append("../../../extensions/cordis/pkg/"); out.push(0);
        var env_pkg: u8[>..] = [];
        if env("K_CORDIS_PKG_PATH", env_pkg) && env_pkg.len > 0 {
            out.append(env_pkg[..]); out.push('/'); out.push(0);
        }
        out.append("extensions/cordis/pkg/"); out.push(0);
        set_reply(reply_out, reply_len_out, out[..]);
        return 1;
    }

    if op == 11 {
        // CLI metadata / help strings
        var out: u8[>..] = [];
        if cordis_graph::bytes_eq(a, "verbs_nul") {
            out.append("cordis"); out.push(0);
        } else if cordis_graph::bytes_eq(a, "verbs_nl") {
            out.append("cordis\n");
        } else if cordis_graph::bytes_eq(a, "overview") {
            out.append("  cordis     Resolve a provider graph as a lock document.\n");
        } else if cordis_graph::bytes_eq(a, "help_kv") {
            out.append("cordis"); out.push(0);
            out.append(CORDIS_HELP); out.push(0);
        } else if cordis_graph::bytes_eq(a, "compile_opts") {
            out.append(COMPILE_HELP_OPTS);
        } else if cordis_graph::bytes_eq(a, "lsp_usage") {
            out.append(LSP_HELP_USAGE);
        } else if cordis_graph::bytes_eq(a, "lsp_opts") {
            out.append(LSP_HELP_OPTS);
        } else if cordis_graph::bytes_eq(a, "profile") {
            out.append("with cordis");
        }
        if out.len == 0 { return 0; }
        set_reply(reply_out, reply_len_out, out[..]);
        return 1;
    }

    if op == 12 {
        // RunCliVerb (`k cordis ...`)
        var pos: i64 = 0;
        let verb = next_nul(a, pos);
        let exe = next_nul(a, pos);
        if !cordis_graph::bytes_eq(verb, "cordis") { return 101; }
        var args_pool:  u8[>..]                 = [];
        var args_spans: cordis_graph::Span[>..] = [];
        var bp:         i64                     = 0;
        while bp < b.len {
            let tok = next_nul(b, bp);
            args_spans.push(cordis_graph::pool_put(args_pool, tok));
        }
        var argv: u8[:][>..] = [];
        for i in 0..args_spans.len {
            let sp = args_spans[i];
            argv.push(args_pool[sp.off..(sp.off + sp.len)]);
        }
        let rc = cordis_graph::run_resolve_cli(argv[..], false, CORDIS_HELP, exe);
        flush_stdout();
        flush_stderr();
        return 100 + rc;
    }

    if op == 13 {
        // CreateCompileSession
        cmp_reset();
        var pos: i64 = 0;
        let verb = next_nul(a, pos);
        let has_shader = next_i64(a, pos) != 0;
        let exe = next_nul(a, pos);
        var manifest: u8[>..] = [];
        var has_manifest = false;
        var lock: u8[>..] = [];
        var has_lock = false;
        var bp: i64 = 0;
        while bp < b.len {
            let k = next_nul(b, bp);
            if k.len == 0 && bp >= b.len { break; }
            let v = next_nul(b, bp);
            if cordis_graph::bytes_eq(k, "--cordis-manifest") {
                has_manifest = true;
                manifest.clear();
                manifest.append(v);
            } else if cordis_graph::bytes_eq(k, "--cordis-lock") {
                has_lock = true;
                lock.clear();
                lock.append(v);
            }
        }
        if !has_manifest && !has_lock { return 0; }
        if (!cordis_graph::bytes_eq(verb, "check") && !cordis_graph::bytes_eq(verb, "build")) ||
           has_shader || !has_manifest || manifest.len == 0 || !has_lock || lock.len == 0 {
            set_reply(reply_out, reply_len_out,
                      "k check and k build require --cordis-manifest and --cordis-lock together");
            return -1;
        }
        var err = cordis_graph::GraphError {};
        if !read_diag_catalog(manifest[..], exe, g_cmp_cat, err) ||
           !cordis_graph::catalog_resolve(g_cmp_cat, "diagnostics", "", g_cmp_graph, err) ||
           !cordis_graph::graph_verify_lock(g_cmp_graph, lock[..], err) ||
           !activate_diag_graph(g_cmp_graph, g_cmp_gen, err) {
            var rep: u8[>..] = [];
            pack_ext_error(err, rep);
            set_reply(reply_out, reply_len_out, rep[..]);
            cmp_reset();
            return -2;
        }
        g_cmp_active = true;
        cordis_graph::graph_document(g_cmp_graph, g_cmp_doc);
        var rep: u8[>..] = [];
        rep.push(if g_cmp_gen >= 0 { '1' } else { '0' });
        rep.push(0);
        rep.append(g_cmp_graph.identity[..]);
        rep.push(0);
        if g_cmp_doc.len > 0 {
            rep.append("\n#ifdef _WIN32\n__declspec(dllexport)\n#elif defined(__GNUC__)\n__attribute__((used))\n#endif\nconst char k_cordis_build_graph[] = ");
            escape_c_string(g_cmp_doc[..], rep);
            rep.append(";\n");
        }
        set_reply(reply_out, reply_len_out, rep[..]);
        return 1;
    }

    if op == 14 {
        // Compile session Inspect
        if !g_cmp_active || g_cmp_gen < 0 { return 0; }
        var out: u8[>..] = [];
        if !inspect_with_gen(g_cmp_gen, a, b, out) { return 0; }
        var err = cordis_graph::GraphError {};
        if !cordis_graph::graph_verify_inputs(g_cmp_graph, err) {
            var rep: u8[>..] = [];
            pack_ext_error(err, rep);
            set_reply(reply_out, reply_len_out, rep[..]);
            return -2;
        }
        set_reply(reply_out, reply_len_out, out[..]);
        return 1;
    }

    if op == 15 {
        cmp_reset();
        return 1;
    }

    if op == 16 {
        // ParseCompileOption / ParseLspOption
        var pos: i64 = 0;
        let mode = next_nul(a, pos);
        let has_next = next_i64(a, pos) != 0;
        var bp: i64 = 0;
        let arg0 = next_nul(b, bp);
        let arg1 = if has_next { next_nul(b, bp) } else { "" };
        if cordis_graph::bytes_eq(mode, "compile") {
            if (cordis_graph::bytes_eq(arg0, "--cordis-manifest") || cordis_graph::bytes_eq(arg0, "--cordis-lock")) && has_next {
                var rep: u8[>..] = [];
                rep.append(arg0); rep.push(0);
                rep.append(arg1); rep.push(0);
                set_reply(reply_out, reply_len_out, rep[..]);
                return 2;
            }
            return 0;
        }
        if cordis_graph::bytes_eq(mode, "lsp") {
            if cordis_graph::bytes_eq(arg0, "--cordis-manifest") && has_next && arg1.len > 0 {
                var rep: u8[>..] = [];
                rep.append("--cordis-manifest"); rep.push(0);
                rep.append(arg1); rep.push(0);
                set_reply(reply_out, reply_len_out, rep[..]);
                return 2;
            }
            if cordis_graph::bytes_eq(arg0, "--cordis-graph") {
                var rep: u8[>..] = [];
                rep.append("--cordis-graph"); rep.push(0);
                rep.append("1"); rep.push(0);
                set_reply(reply_out, reply_len_out, rep[..]);
                return 1;
            }
            return 0;
        }
        return 0;
    }

    if op == 20 {
        // Pin active LSP inspector generation (returns gen_idx + 1, or 0 if builtin/none)
        if !g_lsp_active || g_lsp_gen < 0 { return 0; }
        let p = gen_pin(g_lsp_gen);
        return if p >= 0 { p + 1 } else { 0 };
    }

    if op == 21 {
        // Inspect with pinned generation: a = "<pin_id>\0<root>", b = packed snapshot
        var pos: i64 = 0;
        let pin_id = next_i64(a, pos);
        let root = next_nul(a, pos);
        if pin_id <= 0 { return 0; }
        var out: u8[>..] = [];
        if !inspect_with_gen(pin_id - 1, root, b, out) { return 0; }
        set_reply(reply_out, reply_len_out, out[..]);
        return 1;
    }

    if op == 22 {
        // Unpin generation: a = "<pin_id>"
        var pos: i64 = 0;
        let pin_id = next_i64(a, pos);
        if pin_id <= 0 { return 0; }
        gen_release(pin_id - 1);
        return 1;
    }

    0
}
