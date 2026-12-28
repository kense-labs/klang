// Pure-K main CLI driver (replaces src/main.cpp).

import os;
import .strutil;
import .fsutil;
import .cli_help;
import .cli_completion;
import .cli_diag;
import .cli_project;
import .project_manifest;
import .project_graph;
import .project_cli;
import .project_tasks;
import .cli_doctor;
import .cli_test;
import .cli_update;
import .cli_shader;
import .artifact_cache;
import .builtin;
import .toolchain;
import .packages;
import .program_load;
import .build_driver;
import .embed_pack;
import .dap_host;
import .dap_session;
import .compiler.ast;
import .compiler.program;
import .compiler.bce;
import .compiler.cg_state;
import .compiler.mc_isa;
import .compiler.lsp_analysis;
import .compiler.lsp_server;

const SH_CLI_RC_RUN_JIT: i64 = 256;

const SH_CLI_VERBS_NUL: const u8[:] =
    "add\0remove\0install\0lock\0tree\0audit\0vendor\0verify\0query\0api\0ide\0fix\0mcp\0publish\0sbom\0symbolize\0task\0init\0new\0run\0build\0test\0check\0claims\0doc\0fetch\0cache\0format\0doctor\0toolchain\0update\0version\0lsp\0dap\0completion\0help\0";

const SH_CLI_VERBS_NL: const u8[:] =
    "add\nremove\ninstall\nlock\ntree\naudit\nvendor\nverify\nquery\napi\nide\nfix\nmcp\npublish\nsbom\nsymbolize\ntask\ninit\nnew\nrun\nbuild\ntest\ncheck\nclaims\ndoc\nfetch\ncache\nformat\ndoctor\ntoolchain\nupdate\nversion\nlsp\ndap\ncompletion\nhelp\n";

struct CliDiagRel {
    msg_o:   i64 = 0, msg_l: i64 = 0,
    fileidx: i64 = -1,
    line:    i64 = 0, col: i64 = 0, eline: i64 = 0, ecol: i64 = 0,
}

struct CliDiagFix {
    title_o: i64 = 0, title_l: i64 = 0,
    repl_o:  i64 = 0, repl_l: i64 = 0,
    fileidx: i64 = -1,
    line:    i64 = 0, col: i64 = 0, eline: i64 = 0, ecol: i64 = 0,
}

struct CliDiag {
    is_warn:   bool = false,
    msg_o:     i64  = 0, msg_l: i64 = 0,
    txt_o:     i64  = 0, txt_l: i64 = 0,
    src_o:     i64  = 0, src_l: i64 = 0,
    fileidx:   i64  = -1,
    line:      i64  = 0, col: i64 = 0, eline: i64 = 0, ecol: i64 = 0,
    rel_start: i64  = 0, rel_count: i64 = 0,
    fix_start: i64  = 0, fix_count: i64 = 0,
}

root struct CliDiagBag {
    str_buf:     u8[>..]         = [],
    diags:       CliDiag[>..]    = [],
    rels:        CliDiagRel[>..] = [],
    fixes:       CliDiagFix[>..] = [],
    warned_nul:  u8[>..]         = [],
    detail_key:  u8[>..]         = [],
    detail_json: u8[>..]         = [],
    err_count:   i64             = 0,
}

fn cli_is_hex_char(c: u8) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

fn cli_symbolize_addr(bin_path: const u8[:], addr: const u8[:], out: u8[>..]&) -> bool {
    var cmd:  u8[>..] = [];
    var tool: u8[>..] = [];
    if fs_find_on_path("atos", tool) {
        cmd.append(tool[..]); cmd.push(0);
        cmd.append("-o"); cmd.push(0);
        cmd.append(bin_path); cmd.push(0);
        cmd.append(addr); cmd.push(0); cmd.push(0);
    } else if fs_find_on_path("llvm-symbolizer", tool) {
        cmd.append(tool[..]); cmd.push(0);
        cmd.append("-e"); cmd.push(0);
        cmd.append(bin_path); cmd.push(0);
        cmd.append("-s"); cmd.push(0);
        cmd.append("-C"); cmd.push(0);
        cmd.append(addr); cmd.push(0); cmd.push(0);
    } else if fs_find_on_path("addr2line", tool) {
        cmd.append(tool[..]); cmd.push(0);
        cmd.append("-f"); cmd.push(0);
        cmd.append("-C"); cmd.push(0);
        cmd.append("-e"); cmd.push(0);
        cmd.append(bin_path); cmd.push(0);
        cmd.append(addr); cmd.push(0); cmd.push(0);
    } else {
        return false;
    }
    var raw: u8[>..] = [];
    let code, flags = fs_run_proc_capture(cmd[..], 10000, 65536, raw);
    if flags != 1 || code != 0 || raw.len == 0 { return false; }
    // Collapse newlines into " (" ... ")" or single-line symbol description.
    var line1_end: i64 = 0;
    while line1_end < raw.len && raw[line1_end] != '\n' && raw[line1_end] != '\r' { line1_end += 1; }
    if line1_end == 0 { return false; }
    out.append(raw[..line1_end]);
    return true;
}

fn cli_run_symbolize(args_nul: const u8[:]) -> i64 {
    var bin_path:   u8[>..] = [];
    var trace_path: u8[>..] = [];
    var p:          i64     = 0;
    while p < args_nul.len {
        let nul = sh_find_byte(args_nul, p, 0);
        if nul < 0 { break; }
        let a = args_nul[p..nul];
        p = nul + 1;
        if a.len == 0 { continue; }
        if bin_path.len == 0 { bin_path.append(a); }
        else if trace_path.len == 0 { trace_path.append(a); }
        else {
            write_stderr("k symbolize: too many arguments (usage: k symbolize <binary> <trace-file>)\n");
            return 1;
        }
    }
    if bin_path.len == 0 || trace_path.len == 0 {
        write_stderr("usage: k symbolize <binary> <trace-or-folded-file>\n");
        return 1;
    }
    if stat_kind(bin_path[..], true) != 1 {
        write_stderr("k symbolize: binary not found\n");
        return 1;
    }
    var text: u8[>..] = [];
    if !read_file(trace_path[..], text) {
        write_stderr("k symbolize: cannot read trace file\n");
        return 1;
    }
    var out: u8[>..] = [];
    var i:   i64     = 0;
    while i < text.len {
        if i + 2 < text.len && text[i] == '0' && (text[i + 1] == 'x' || text[i + 1] == 'X') && cli_is_hex_char(text[i + 2]) {
            var j = i + 2;
            while j < text.len && cli_is_hex_char(text[j]) { j += 1; }
            let tok = text[i..j];
            var sym: u8[>..] = [];
            if cli_symbolize_addr(bin_path[..], tok, sym) {
                out.append(sym[..]);
            } else {
                out.append(tok);
            }
            i = j;
        } else {
            out.push(text[i]);
            i += 1;
        }
    }
    write_stdout(out[..]);
    flush_stdout();
    return 0;
}

fn cli_bag_reset(bag: CliDiagBag&) {
    bag.str_buf.clear();
    bag.diags.clear();
    bag.rels.clear();
    bag.warned_nul.clear();
    bag.detail_key.clear();
    bag.detail_json.clear();
    bag.err_count = 0;
}

fn cli_bag_add_simple(bag: CliDiagBag&, is_warn: bool, msg: const u8[:], jsondiag: bool, use_color: bool) {
    if !jsondiag { sh_print_diag(msg, use_color); }
    let mo = bag.str_buf.len;
    bag.str_buf.append(msg);
    bag.diags.push(CliDiag {
        is_warn:   is_warn,
        msg_o:     mo, msg_l: msg.len,
        txt_o:     mo, txt_l: msg.len,
        fileidx:   -1,
        line:      0, col: 0, eline: 0, ecol: 0,
        rel_start: bag.rels.len, rel_count: 0,
    });
    if !is_warn { bag.err_count += 1; }
}

fn cli_bag_add_ext_err(bag: CliDiagBag&, reply: const u8[:], jsondiag: bool, use_color: bool) {
    var cur = ShCursor { pos: 0 };
    let sa, sb = sh_cur_str(reply, cur);
    let ka, kb = sh_cur_str(reply, cur);
    let ja, jb = sh_cur_str(reply, cur);
    let ma, mb = sh_cur_str(reply, cur);
    let src = reply[sa..sb];
    let msg = reply[ma..mb];
    bag.detail_key.clear(); bag.detail_key.append(reply[ka..kb]);
    bag.detail_json.clear(); bag.detail_json.append(reply[ja..jb]);
    if !jsondiag { sh_print_diag(msg, use_color); }
    let mo = bag.str_buf.len; bag.str_buf.append(msg);
    let so = bag.str_buf.len; bag.str_buf.append(src);
    bag.diags.push(CliDiag {
        is_warn:   false,
        msg_o:     mo, msg_l: msg.len,
        txt_o:     mo, txt_l: msg.len,
        src_o:     so, src_l: src.len,
        fileidx:   -1,
        line:      0, col: 0, eline: 0, ecol: 0,
        rel_start: bag.rels.len, rel_count: 0,
    });
    bag.err_count += 1;
}

fn cli_render_json_diags(bag: CliDiagBag&, out: u8[>..]&) {
    var packed: u8[>..] = [];
    packed.append(bag.detail_key[..]); packed.push(0);
    packed.append(bag.detail_json[..]); packed.push(0);
    sh_append_i64(packed, bag.diags.len); packed.push(0);
    for i in 0..bag.diags.len {
        let d = bag.diags[i];
        packed.push(if d.is_warn { '1' } else { '0' }); packed.push(0);
        packed.append(bag.str_buf[d.msg_o..(d.msg_o + d.msg_l)]); packed.push(0);
        packed.append(bag.str_buf[d.src_o..(d.src_o + d.src_l)]); packed.push(0);
        let valid = d.fileidx >= 0 && d.fileidx < g_pl_srcs.len;
        packed.push(if valid { '1' } else { '0' }); packed.push(0);
        if valid { packed.append(pl_slice(g_pl_srcs[d.fileidx].path)); }
        packed.push(0);
        sh_append_i64(packed, d.line); packed.push(0);
        sh_append_i64(packed, d.col); packed.push(0);
        sh_append_i64(packed, d.eline); packed.push(0);
        sh_append_i64(packed, d.ecol); packed.push(0);
        sh_append_i64(packed, d.rel_count); packed.push(0);
        for ri in 0..d.rel_count {
            let r = bag.rels[d.rel_start + ri];
            packed.append(bag.str_buf[r.msg_o..(r.msg_o + r.msg_l)]); packed.push(0);
            let rvalid = r.fileidx >= 0 && r.fileidx < g_pl_srcs.len;
            packed.push(if rvalid { '1' } else { '0' }); packed.push(0);
            if rvalid { packed.append(pl_slice(g_pl_srcs[r.fileidx].path)); }
            packed.push(0);
            sh_append_i64(packed, r.line); packed.push(0);
            sh_append_i64(packed, r.col); packed.push(0);
            sh_append_i64(packed, r.eline); packed.push(0);
            sh_append_i64(packed, r.ecol); packed.push(0);
        }
        packed.append(bag.str_buf[d.txt_o..(d.txt_o + d.txt_l)]); packed.push(0);
        sh_append_i64(packed, d.fix_count); packed.push(0);
        for fi in 0..d.fix_count {
            let fx = bag.fixes[d.fix_start + fi];
            packed.append(bag.str_buf[fx.title_o..(fx.title_o + fx.title_l)]); packed.push(0);
            let fvalid = fx.fileidx >= 0 && fx.fileidx < g_pl_srcs.len;
            if fvalid { packed.append(pl_slice(g_pl_srcs[fx.fileidx].path)); }
            packed.push(0);
            sh_append_i64(packed, fx.line); packed.push(0);
            sh_append_i64(packed, fx.col); packed.push(0);
            sh_append_i64(packed, fx.eline); packed.push(0);
            sh_append_i64(packed, fx.ecol); packed.push(0);
            packed.append(bag.str_buf[fx.repl_o..(fx.repl_o + fx.repl_l)]); packed.push(0);
        }
    }
    sh_render_diagnostics_json_v2(out, packed[..]);
}

fn cli_path_key(path: const u8[:], out: u8[>..]&) {
    var abs: u8[>..] = [];
    fs_abs_path(path, abs);
    sh_pkg_forward_slashes(abs[..], out);
    if fs_is_win() {
        for i in 0..out.len { out[i] = sh_to_lower(out[i]); }
    }
}

fn cli_resolve_file(path: const u8[:]) -> i64 {
    if path.len == 0 { return -1; }
    for i in 0..g_pl_srcs.len {
        if sh_bytes_eq(pl_slice(g_pl_srcs[i].path), path) { return i; }
    }
    var pk: u8[>..] = [];
    cli_path_key(path, pk);
    for i in 0..g_pl_srcs.len {
        var spk: u8[>..] = [];
        cli_path_key(pl_slice(g_pl_srcs[i].path), spk);
        if sh_bytes_eq(spk[..], pk[..]) { return i; }
    }
    var loaded: u8[>..] = [];
    if fs_read_source(path, loaded) {
        let idx = g_pl_srcs.len;
        g_pl_srcs.push(PlSource {
            path: pl_intern(path),
            text: pl_intern(loaded[..]),
            pkg:  -1,
        });
        return idx;
    }
    -1
}

// Emits packed compiler diagnostics into `bag`. Returns true if a locationless fatal error was encountered
// (written to `fatal_err`), false otherwise.
fn cli_emit_dpack(dpack: const u8[:], bag: CliDiagBag&, jsondiag: bool, use_color: bool,
                  fatal_err: u8[>..]&) -> bool {
    var cur = ShCursor { pos: 0 };
    while cur.pos < dpack.len {
        let wa, wb = sh_cur_str(dpack, cur);
        if cur.pos >= dpack.len && wb == wa { break; }
        let pa, pb = sh_cur_str(dpack, cur);
        let ln = sh_cur_i64(dpack, cur);
        let col = sh_cur_i64(dpack, cur);
        let eln = sh_cur_i64(dpack, cur);
        let ecol = sh_cur_i64(dpack, cur);
        let ma, mb = sh_cur_str(dpack, cur);
        let rcnt = sh_cur_i64(dpack, cur);

        let is_warn = wb > wa && dpack[wa] == '1';
        let fpath = dpack[pa..pb];
        let msg = dpack[ma..mb];
        let fileidx = cli_resolve_file(fpath);

        let rel_start = bag.rels.len;
        for _ in 0..rcnt {
            let rpa, rpb = sh_cur_str(dpack, cur);
            let rln = sh_cur_i64(dpack, cur);
            let rcol = sh_cur_i64(dpack, cur);
            let reln = sh_cur_i64(dpack, cur);
            let recol = sh_cur_i64(dpack, cur);
            let rma, rmb = sh_cur_str(dpack, cur);
            let rmo = bag.str_buf.len;
            bag.str_buf.append(dpack[rma..rmb]);
            bag.rels.push(CliDiagRel {
                msg_o:   rmo, msg_l: rmb - rma,
                fileidx: cli_resolve_file(dpack[rpa..rpb]),
                line:    rln, col: rcol, eline: reln, ecol: recol,
            });
        }
        let fcnt = sh_cur_i64(dpack, cur);
        let fix_start = bag.fixes.len;
        for _ in 0..fcnt {
            let fpa, fpb = sh_cur_str(dpack, cur);
            let fln = sh_cur_i64(dpack, cur);
            let fcol = sh_cur_i64(dpack, cur);
            let feln = sh_cur_i64(dpack, cur);
            let fecol = sh_cur_i64(dpack, cur);
            let fta, ftb = sh_cur_str(dpack, cur);
            let fra, frb = sh_cur_str(dpack, cur);
            let fto = bag.str_buf.len; bag.str_buf.append(dpack[fta..ftb]);
            let fro = bag.str_buf.len; bag.str_buf.append(dpack[fra..frb]);
            bag.fixes.push(CliDiagFix {
                title_o: fto, title_l: ftb - fta,
                repl_o:  fro, repl_l: frb - fra,
                fileidx: cli_resolve_file(dpack[fpa..fpb]),
                line:    fln, col: fcol, eline: feln, ecol: fecol,
            });
        }
        if is_warn {
            if fileidx >= 0 && pl_pkg_is_fetched_or_builtin(fileidx) && sh_contains(msg, "deprecated") {
                continue;
            }
            var key: u8[>..] = [];
            key.append(fpath); key.push(':');
            sh_append_i64(key, ln); key.push(':');
            sh_append_i64(key, col); key.push(':');
            key.append(msg);
            if sh_nul_contains(bag.warned_nul[..], key[..]) { continue; }
            bag.warned_nul.append(key[..]);
            bag.warned_nul.push(0);
        } else if fpath.len == 0 && ln == 0 && rcnt == 0 {
            fatal_err.append(msg);
            return true;
        }
        var rendered: u8[>..] = [];
        if fileidx >= 0 && fileidx < g_pl_srcs.len {
            sh_render_diag_text(rendered, pl_slice(g_pl_srcs[fileidx].path),
                                pl_slice(g_pl_srcs[fileidx].text),
                                ln, col, eln, ecol, is_warn, msg);
        } else {
            sh_render_diag_text(rendered, "", "", ln, col, eln, ecol, is_warn, msg);
        }
        for ri in rel_start..bag.rels.len {
            let r = bag.rels[ri];
            rendered.append("\n  ");
            rendered.append(bag.str_buf[r.msg_o..(r.msg_o + r.msg_l)]);
        }
        if !jsondiag { sh_print_diag(rendered[..], use_color); }
        let mo = bag.str_buf.len; bag.str_buf.append(msg);
        let to = bag.str_buf.len; bag.str_buf.append(rendered[..]);
        bag.diags.push(CliDiag {
            is_warn:   is_warn,
            msg_o:     mo, msg_l: msg.len,
            txt_o:     to, txt_l: rendered.len,
            fileidx:   fileidx,
            line:      ln, col: col, eline: eln, ecol: ecol,
            rel_start: rel_start, rel_count: bag.rels.len - rel_start,
            fix_start: fix_start, fix_count: bag.fixes.len - fix_start,
        });
        if !is_warn { bag.err_count += 1; }
    }
    false
}

fn cli_unpack_u64(buf: const u8[:], pos: i64&) -> bool, u64 {
    if pos + 8 > buf.len { return false, 0; }
    var v: u64 = 0;
    for i in 0..8 {
        v = v | ((buf[pos + i] as u64) << ((i * 8) as u64));
    }
    pos += 8;
    return true, v;
}

fn cli_unpack_sec(buf: const u8[:], pos: i64&, o_out: i64&, l_out: i64&) -> bool {
    let ok, n = cli_unpack_u64(buf, pos);
    if !ok || pos + (n as i64) > buf.len { return false; }
    o_out = pos;
    l_out = n as i64;
    pos += l_out;
    true
}

fn cli_usage_error(verb: const u8[:], wants_json: bool, msg: const u8[:]) -> i64 {
    if wants_json {
        var bag = CliDiagBag {};
        cli_bag_add_simple(bag, false, msg, true, false);
        var js: u8[>..] = [];
        cli_render_json_diags(bag, js);
        if verb == "run" || verb.len == 0 { write_stderr(js[..]); flush_stderr(); }
        else { write_stdout(js[..]); flush_stdout(); }
    } else {
        var m: u8[>..] = [];
        m.append(msg); m.push('\n');
        write_stderr(m[..]);
    }
    1
}

fn cli_run_doctor(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var parsed: u8[>..] = [];
    if !sh_doctor_parse_args(args_nul, parsed) { return 1; }
    var cur = ShCursor { pos: 0 };
    let ja, jb = sh_cur_str(parsed[..], cur);
    let as_json = jb > ja && parsed[ja] == '1';
    let ca, cb = sh_cur_str(parsed[..], cur);
    let sa, sb = sh_cur_str(parsed[..], cur);
    let la, lb = sh_cur_str(parsed[..], cur);
    let ccreq = parsed[ca..cb];
    let stdlib_arg = parsed[sa..sb];
    let lldb_ov = parsed[la..lb];

    var cver:      u8[>..] = []; klang_sh_host_version(); fs_read_host_reply(cver);
    var rver:      u8[>..] = []; sh_runtime_version(rver);
    var ext_sdirs: u8[>..] = []; let _ = lsp_host_ext_call(10, exe, "", ext_sdirs);
    var ext_prof:  u8[>..] = []; let _ = lsp_host_ext_call(11, "profile", "", ext_prof);
    var sdirs_nul: u8[>..] = []; fs_stdlib_dirs("", exe, ext_sdirs[..], sdirs_nul);
    var jitlib:    u8[>..] = []; fs_jit_lib_path(fs_dir_of(exe), jitlib);

    var probe: u8[>..] = [];
    probe.push(if as_json { '1' } else { '0' }); probe.push(0);
    probe.append(exe); probe.push(0);
    probe.append(cver[..]); probe.push(0);
    probe.append(rver[..]); probe.push(0);
    if ext_prof.len > 0 { probe.append(ext_prof[..]); probe.push(0); }
    else { probe.append("pure core\0"); }
    probe.append(stdlib_arg); probe.push(0);
    sh_append_i64(probe, bd_nul_count(sdirs_nul[..])); probe.push(0);
    probe.append(sdirs_nul[..]);
    probe.append(jitlib[..]); probe.push(0);
    probe.append(ccreq); probe.push(0);

    var tc_pack: u8[>..] = [];
    var why:     u8[>..] = [];
    var tc_err:  u8[>..] = [];
    let rc = sh_tc_find_toolchain(ccreq, false, true, tc_pack, why, tc_err);
    if rc < 0 {
        probe.append("0\0");
        probe.append(tc_err[..]); probe.push(0);
        probe.append("0\0\0\0\0\0\0\0");
    } else {
        let havecc = rc > 0;
        var tc = ShTc {};
        if havecc { bd_tc_unpack(tc_pack[..], tc); }
        var cm_extra: u8[>..] = [];
        if fs_is_win() { sh_tc_vs_cmake_dirs(cm_extra); }
        var cm_p: u8[>..] = []; var cm_v: u8[>..] = [];
        sh_tc_find_tool("cmake", cm_extra[..], cm_p, cm_v);
        var git_p: u8[>..] = []; var git_v: u8[>..] = [];
        sh_tc_find_tool("git", "", git_p, git_v);

        probe.append("1\0\0");
        probe.push(if havecc { '1' } else { '0' }); probe.push(0);
        if havecc { probe.append(bd_tc_desc(tc, tc_pack[..])); } probe.push(0);
        if havecc { probe.append(bd_tc_cc(tc, tc_pack[..])); } probe.push(0);
        probe.append(cm_v[..]); probe.push(0);
        probe.append(cm_p[..]); probe.push(0);
        probe.append(git_v[..]); probe.push(0);
        probe.append(git_p[..]); probe.push(0);
    }

    var builtins_nul: u8[>..] = [];
    var bcnt:         i64     = 0;
    sh_builtin_installed_imports(builtins_nul, bcnt);
    var bcsv: u8[>..] = [];
    var bp:   i64     = 0;
    while bp < builtins_nul.len {
        let be = sh_find_byte(builtins_nul[..], bp, 0);
        if be < 0 { break; }
        if bcsv.len > 0 { bcsv.append(", "); }
        bcsv.append(builtins_nul[bp..be]);
        bp = be + 1;
    }
    probe.append(bcsv[..]); probe.push(0);

    var lldb_dap: u8[>..] = [];
    if lldb_ov.len > 0 {
        if file_exists(lldb_ov) { lldb_dap.append(lldb_ov); }
        else { let _ = fs_find_on_path(lldb_ov, lldb_dap); }
    } else {
        let _ = sh_dap_find_lldb_dap("", lldb_dap);
    }
    probe.append(lldb_dap[..]); probe.push(0);

    var kh: u8[>..] = [];
    fs_klang_home(kh);
    probe.append(kh[..]); probe.push(0);
    sh_run_doctor(probe[..])
}

fn cli_run_lsp(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var stdlib:       u8[>..] = [];
    var ext_opts_nul: u8[>..] = [];
    var probe = false;
    var pos: i64 = 0;
    while pos < args_nul.len {
        let end = sh_find_byte(args_nul, pos, 0);
        if end < 0 { break; }
        let a = args_nul[pos..end];
        pos = end + 1;
        if sh_bytes_eq(a, "--probe") {
            probe = true;
            continue;
        }
        if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 {
                stdlib.clear();
                stdlib.append(args_nul[pos..e2]);
                pos = e2 + 1;
                continue;
            }
        }
        if sh_bytes_eq(a, "--stdio") { continue; }
        let has_next = pos < args_nul.len;
        var e2: i64 = -1;
        if has_next { e2 = sh_find_byte(args_nul, pos, 0); }
        var amode: u8[>..] = "lsp\0";
        amode.push(if e2 >= 0 { '1' } else { '0' });
        var bargs: u8[>..] = [];
        bargs.append(a); bargs.push(0);
        if e2 >= 0 { bargs.append(args_nul[pos..e2]); bargs.push(0); }
        var erep: u8[>..] = [];
        let prc = lsp_host_ext_call(16, amode[..], bargs[..], erep);
        if prc == 1 {
            ext_opts_nul.append(erep[..]);
            continue;
        }
        if prc == 2 && e2 >= 0 {
            ext_opts_nul.append(erep[..]);
            pos = e2 + 1;
            continue;
        }
        var msg: u8[>..] = "k lsp: unknown or incomplete option ";
        msg.append(a); msg.push('\n');
        write_stderr(msg[..]);
        return 1;
    }
    if probe {
        write_stdout("k lsp 3.17\n");
        flush_stdout();
        return 0;
    }
    var erep: u8[>..] = [];
    let arc = lsp_host_ext_call(4, exe, ext_opts_nul[..], erep);
    if arc >= 100 { return arc - 100; }
    let orc = lsp_host_ext_call(3, exe, ext_opts_nul[..], erep);
    if orc == -2 {
        erep.push('\n');
        write_stderr(erep[..]);
        return 1;
    }
    var ext_sdirs: u8[>..] = [];
    let _ = lsp_host_ext_call(10, exe, "", ext_sdirs);
    var rver: u8[>..] = [];
    sh_runtime_version(rver);
    let code = sh_run_lsp_loop(exe, stdlib[..], rver[..], ext_sdirs[..]);
    let _ = lsp_host_ext_call(5, "", "", erep);
    klang_sh_host_fast_exit(code);
    code
}

fn cli_assemble_c(filename: const u8[:], c_predefs: const u8[:], c_head: const u8[:],
                  c_result:    const u8[:], c_code: const u8[:], extra_c_decls: const u8[:],
                  embed_c:     const u8[:],
                  c_usestasks: bool, separate: bool,
                  embedded:    bool, wasi: bool, coverage: bool, cdefines_nul: const u8[:],
                  includes_nul: const u8[:], outfile: const u8[:], out: u8[>..]&) {
    out.append("/* Generated by the K compiler from ");
    out.append(filename);
    out.append(". Do not edit.\n   Names from the program carry a _g suffix, which keeps them clear of\n   the C keywords, of the runtime's k_ names and of whatever this\n   platform's headers declare; a namespaced name ns::x is ns_x_g followed\n   by the namespace's length. An --include header names them that way.");
    if separate {
        out.append("\n   Link it with the runtime that `k --emit-runtime` writes. */\n\n#define K_SEPARATE_RUNTIME 1\n");
        if !embedded {
            out.append("#define K_RUNTIME_VERSION ");
            sh_runtime_version(out);
            out.push('\n');
        }
    } else {
        out.append(" */\n\n");
    }
    out.append(c_predefs);
    if wasi { out.append("#define K_TARGET_WASI 1\n"); }
    var dp: i64 = 0;
    while dp < cdefines_nul.len {
        let de = sh_find_byte(cdefines_nul, dp, 0);
        if de < 0 { break; }
        let d = cdefines_nul[dp..de];
        dp = de + 1;
        let eq = sh_find_byte(d, 0, '=');
        out.append("#define ");
        if eq < 0 {
            out.append(d); out.append(" 1\n");
        } else {
            out.append(d[0..eq]); out.push(' ');
            out.append(d[(eq + 1)..d.len]); out.push('\n');
        }
    }
    if embedded {
        out.append("#define K_EMBEDDED_JIT 1\n");
        sh_runtime_sections("jit_c.h\0", false, out);
    }
    var tasks: u8[>..] = [];
    if c_usestasks {
        sh_runtime_sections("runtime_tasks.h\0", coverage, tasks);
        if !wasi {
            out.append("#ifndef K_NEED_TASK_WAIT\n#define K_NEED_TASK_WAIT 1\n#endif\n");
        }
    }
    if separate {
        sh_runtime_sections("runtime.h\0", coverage, out);
        out.append(tasks[..]);
        out.append(c_head);
        sh_runtime_sections("runtime_ext.h\0", coverage, out);
    } else {
        sh_runtime_sections("runtime.h\0runtime_impl.h\0runtime_threads.h\0", coverage, out);
        out.append(tasks[..]);
        out.append(c_head);
        sh_runtime_sections("runtime_ext.h\0runtime_os.h\0", coverage, out);
    }
    // K_TLS is empty inside TinyCC. Never silently share included C state.
    if embedded && includes_nul.len > 0 {
        out.append("#undef K_TLS\n#define K_TLS _Thread_local\n");
    }
    out.append("\n/* ---- includes ---- */\n");
    var ip: i64 = 0;
    while ip < includes_nul.len {
        let ie = sh_find_byte(includes_nul, ip, 0);
        if ie < 0 { break; }
        let raw_inc = includes_nul[ip..ie];
        ip = ie + 1;
        var inc: u8[>..] = [];
        if file_exists(raw_inc) {
            if embedded { fs_abs_path(raw_inc, inc); }
            else if outfile.len > 0 { fs_relative_to(raw_inc, fs_dir_of(outfile), inc); }
            else { inc.append(raw_inc); }
        } else {
            inc.append(raw_inc);
        }
        out.append("#include \"");
        sh_pkg_forward_slashes(inc[..], out);
        out.append("\"\n");
    }
    out.append(c_result);
    if embed_c.len > 0 { out.append(embed_c); }
    if embed_c.len > 0 {
        let marker = "k_program_init(argc, argv);\n";
        let mpos = sh_embed_find_sub(c_code, marker);
        if mpos >= 0 {
            let cut = mpos + marker.len;
            out.append(c_code[0..cut]);
            out.append("    k_embed_register(k_embedded_assets_zip, (int64_t)sizeof(k_embedded_assets_zip));\n");
            out.append(c_code[cut..c_code.len]);
        } else {
            out.append(c_code);
        }
    } else {
        out.append(c_code);
    }
    if extra_c_decls.len > 0 { out.append(extra_c_decls); }
    if embedded {
        out.append("\nvoid k_jit_cleanup(void) { free(k_stks); k_stks = NULL; k_nstks = 0; }\n");
    }
}

fn cli_append_shard_suffix(out: u8[>..]&, idx: i64) {
    out.push('_');
    out.push(('0' + (idx / 10)) as u8);
    out.push(('0' + (idx % 10)) as u8);
    out.append(".c");
}

fn sh_shard_cost(s: const u8[:]) -> i64
    ensures non_neg: result >= 0
{
    // Compiler optimization time correlates more closely with dense token/byte
    // volume than newline count; pre-charging Shard 0 balances all shards.
    return s.len;
}

fn cli_write_sharded_c(filename: const u8[:], c_predefs: const u8[:], c_head: const u8[:],
                       c_result:      const u8[:], c_callable: const u8[:], c_disp: const u8[:],
                       c_thv:         const u8[:], c_code: const u8[:], unit_ends: const i64[:],
                       extra_c_decls: const u8[:], embed_c: const u8[:],
                       c_usestasks:   bool, separate: bool, wasi: bool, coverage: bool,
                       cdefines_nul:  const u8[:], includes_nul: const u8[:],
                       outfile:       const u8[:], nshards: i64, if_changed: bool, stats: bool,
                       msgs_to_stderr: bool, fatal_err: u8[>..]&) -> bool {
    let base = if sh_ends_with(outfile, ".c") { outfile[0..(outfile.len - 2)] } else { outfile };
    var slash: i64 = -1;
    var bi_s:  i64 = 0;
    while bi_s < base.len {
        if base[bi_s] == '/' || base[bi_s] == '\\' { slash = bi_s; }
        bi_s += 1;
    }
    let stem_name = if slash >= 0 { base[(slash + 1)..base.len] } else { base };
    var hdr_inc: u8[>..] = [];
    hdr_inc.append(stem_name);
    hdr_inc.append("_common.h");
    var hdr_path: u8[>..] = [];
    hdr_path.append(base);
    hdr_path.append("_common.h");

    // 1. Emit shared internal header (<base>_common.h)
    var hdr: u8[>..] = [];
    hdr.append("/* Generated by the K compiler from ");
    hdr.append(filename);
    hdr.append(" (shared shard header). Do not edit. */\n#ifndef K_SHARD_COMMON_H\n#define K_SHARD_COMMON_H\n\n");
    hdr.append("#define K_SHARDED 1\n#define K_SEPARATE_RUNTIME 1\n");
    if separate {
        hdr.append("#define K_RUNTIME_VERSION ");
        sh_runtime_version(hdr);
        hdr.push('\n');
    }
    hdr.append("#if (defined(__GNUC__) || defined(__clang__)) && !defined(_WIN32) && !defined(__TINYC__)\n");
    hdr.append("#define K_SHARD_VIS __attribute__((visibility(\"hidden\")))\n");
    hdr.append("#else\n#define K_SHARD_VIS\n#endif\n");
    hdr.append("#define K_SHARD_FN K_SHARD_VIS\n");
    hdr.append("#ifdef K_SHARD_PRIMARY\n#define K_SHARD_DEF K_SHARD_VIS\n#define K_SHARD_INIT(...) = __VA_ARGS__\n");
    hdr.append("#else\n#define K_SHARD_DEF extern K_SHARD_VIS\n#define K_SHARD_INIT(...)\n#endif\n\n");
    hdr.append(c_predefs);
    if wasi { hdr.append("#define K_TARGET_WASI 1\n"); }
    var dp: i64 = 0;
    while dp < cdefines_nul.len {
        let de = sh_find_byte(cdefines_nul, dp, 0);
        if de < 0 { break; }
        let d = cdefines_nul[dp..de];
        dp = de + 1;
        let eq = sh_find_byte(d, 0, '=');
        hdr.append("#define ");
        if eq < 0 {
            hdr.append(d); hdr.append(" 1\n");
        } else {
            hdr.append(d[0..eq]); hdr.push(' ');
            hdr.append(d[(eq + 1)..d.len]); hdr.push('\n');
        }
    }
    var tasks: u8[>..] = [];
    if c_usestasks {
        sh_runtime_sections("runtime_tasks.h\0", coverage, tasks);
        if !wasi {
            hdr.append("#ifndef K_NEED_TASK_WAIT\n#define K_NEED_TASK_WAIT 1\n#endif\n");
        }
    }
    sh_runtime_sections("runtime.h\0", coverage, hdr);
    hdr.append(tasks[..]);
    hdr.append(c_head);
    sh_runtime_sections("runtime_ext.h\0", coverage, hdr);
    hdr.append("\n/* ---- includes ---- */\n");
    var ip: i64 = 0;
    while ip < includes_nul.len {
        let ie = sh_find_byte(includes_nul, ip, 0);
        if ie < 0 { break; }
        let raw_inc = includes_nul[ip..ie];
        ip = ie + 1;
        var inc: u8[>..] = [];
        if file_exists(raw_inc) {
            fs_relative_to(raw_inc, fs_dir_of(outfile), inc);
        } else {
            inc.append(raw_inc);
        }
        hdr.append("#include \"");
        sh_pkg_forward_slashes(inc[..], hdr);
        hdr.append("\"\n");
    }
    hdr.append(c_result);
    hdr.append("\n#endif /* K_SHARD_COMMON_H */\n");
    let wrote_hdr = if if_changed { fs_write_file_if_changed(hdr_path[..], hdr[..]) }
                    else { fs_write_making_dirs(hdr_path[..], hdr[..]) };
    if !wrote_hdr {
        fatal_err.append("cannot write shard header: "); fatal_err.append(hdr_path[..]);
        return false;
    }
    var total_bytes: i64 = hdr.len;

    // 2. Partition top-level function units in c_code across nshards by cost
    // (bytes + line weight), pre-charging Shard 0 with runtime/tail/embed overhead.
    // 2. Pre-build Shard 0 runtime and partition top-level units by estimated compile cost
    var s0_rt: u8[>..] = [];
    if !separate {
        sh_runtime_sections("runtime_impl.h\0runtime_threads.h\0runtime_os.h\0", coverage, s0_rt);
    }
    let split_end = if unit_ends.len > 0 { unit_ends[unit_ends.len - 1] } else { 0 };
    var slo: i64[64] = [-1; 64];
    var shi: i64[64] = [0; 64];
    if split_end <= 1073741824 && cg_split_c_valid(nshards) {
        let s0_fixed = sh_shard_cost(s0_rt[..]) + sh_shard_cost(c_callable) +
                       sh_shard_cost(c_disp) + sh_shard_cost(c_thv) +
                       sh_shard_cost(embed_c) + sh_shard_cost(c_code[split_end..c_code.len]) +
                       sh_shard_cost(extra_c_decls);
        var ucosts:    i64[>..] = [];
        var rem_units: i64      = 0;
        var prev:      i64      = 0;
        var ui:        i64      = 0;
        while ui < unit_ends.len {
            let uend = unit_ends[ui];
            let c = sh_shard_cost(c_code[prev..uend]);
            ucosts.push(c);
            rem_units += c;
            prev = uend;
            ui += 1;
        }
        var b:   i64 = 0;
        var cur: i64 = s0_fixed;
        var tgt: i64 = (s0_fixed + rem_units) / nshards;
        prev = 0;
        ui = 0;
        while ui < unit_ends.len {
            let uend = unit_ends[ui];
            let uc = ucosts[ui];
            while b + 1 < nshards && (cur >= tgt || (cur > 0 && cur + uc > tgt + uc / 2)) {
                b += 1;
                cur = 0;
                tgt = rem_units / (nshards - b);
            }
            if slo[b] < 0 { slo[b] = prev; }
            shi[b] = uend;
            cur += uc;
            rem_units -= uc;
            prev = uend;
            ui += 1;
        }
    } else if unit_ends.len > 0 {
        slo[0] = 0;
        shi[0] = split_end;
    }

    // 3. Emit each shard (<base>_00.c .. <base>_{N-1:02d}.c)
    var s: i64 = 0;
    while s < nshards {
        var spath: u8[>..] = [];
        spath.append(base);
        cli_append_shard_suffix(spath, s);
        var buf: u8[>..] = [];
        buf.append("/* Generated by the K compiler from ");
        buf.append(filename);
        buf.append(" (shard ");
        sh_append_i64(buf, s);
        buf.push('/');
        sh_append_i64(buf, nshards);
        buf.append("). Do not edit. */\n");
        if s == 0 { buf.append("#define K_SHARD_PRIMARY 1\n"); }
        buf.append("#include \"");
        buf.append(hdr_inc[..]);
        buf.append("\"\n\n");
        if s == 0 && !separate {
            buf.append(s0_rt[..]);
            buf.push('\n');
        }
        if s == 0 {
            buf.append("/* ---- code ---- */\n");
            buf.append(c_callable);
            buf.append(c_disp);
            buf.append(c_thv);
        }
        if slo[s] >= 0 && shi[s] > slo[s] {
            buf.append(c_code[slo[s]..shi[s]]);
        }
        if s == 0 {
            if embed_c.len > 0 { buf.append(embed_c); }
            let tail = c_code[split_end..c_code.len];
            if embed_c.len > 0 {
                let marker = "k_program_init(argc, argv);\n";
                let mpos = sh_embed_find_sub(tail, marker);
                if mpos >= 0 {
                    let cut = mpos + marker.len;
                    buf.append(tail[0..cut]);
                    buf.append("    k_embed_register(k_embedded_assets_zip, (int64_t)sizeof(k_embedded_assets_zip));\n");
                    buf.append(tail[cut..tail.len]);
                } else {
                    buf.append(tail);
                }
            } else {
                buf.append(tail);
            }
            if extra_c_decls.len > 0 { buf.append(extra_c_decls); }
        }
        let wrote_sh = if if_changed { fs_write_file_if_changed(spath[..], buf[..]) }
                       else { fs_write_making_dirs(spath[..], buf[..]) };
        if !wrote_sh {
            fatal_err.append("cannot write shard file: "); fatal_err.append(spath[..]);
            return false;
        }
        total_bytes += buf.len;
        s += 1;
    }
    if stats {
        var sm: u8[>..] = "wrote "; sm.append(hdr_path[..]); sm.append(" + ");
        sh_append_i64(sm, nshards); sm.append(" C shards (");
        sh_append_i64(sm, total_bytes); sm.append(" bytes total)\n");
        bd_write_msg(msgs_to_stderr, sm[..]);
    }
    return true;
}

fn cli_find_tc(wasi: bool, ape: bool, dryrun: bool, ccrequest: const u8[:],
               tclooked: bool&, havetc: bool&,
               tc: ShTc&, tc_pack: u8[>..]&, tcwhy: u8[>..]&, err: u8[>..]&) -> bool {
    if !tclooked {
        tclooked = true;
        if wasi {
            var compiler: u8[>..] = [];
            compiler.append(ccrequest);
            if compiler.len == 0 {
                var sdk: u8[>..] = [];
                if env("WASI_SDK_PATH", sdk) && sdk.len > 0 {
                    fs_join_path(sdk[..], if fs_is_win() { "bin/clang.exe" } else { "bin/clang" }, compiler);
                }
            }
            if compiler.len > 0 {
                let rc = sh_tc_find_toolchain(compiler[..], false, !dryrun, tc_pack, tcwhy, err);
                if rc < 0 { return false; }
                havetc = rc > 0;
            } else {
                tcwhy.append("WASI SDK clang not found. Set WASI_SDK_PATH or pass --cc PATH.");
                havetc = false;
            }
            if havetc {
                bd_tc_unpack(tc_pack[..], tc);
                if !sh_bytes_eq(bd_tc_style(tc, tc_pack[..]), "cc") {
                    tcwhy.clear();
                    tcwhy.append("the WASI target requires WASI SDK clang, not an MSVC-style compiler");
                    havetc = false;
                } else {
                    // Append "-wasm32-wasip1" to tc.id inside tc_pack.
                    var new_id: u8[>..] = [];
                    new_id.append(bd_tc_id(tc, tc_pack[..]));
                    new_id.append("-wasm32-wasip1");
                    tc.id_o = tc_pack.len;
                    tc.id_l = new_id.len;
                    tc_pack.append(new_id[..]);
                }
            }
        } else if ape {
            var compiler: u8[>..] = [];
            compiler.append(ccrequest);
            if compiler.len == 0 {
                var cpath: u8[>..] = [];
                if env("COSMOCC_PATH", cpath) && cpath.len > 0 {
                    if is_dir(cpath[..]) {
                        fs_join_path(cpath[..], if fs_is_win() { "bin/cosmocc.exe" } else { "bin/cosmocc" }, compiler);
                    } else {
                        compiler.append(cpath[..]);
                    }
                } else {
                    let _ = fs_find_on_path("cosmocc", compiler);
                }
            }
            if compiler.len > 0 {
                let rc = sh_tc_find_toolchain(compiler[..], false, !dryrun, tc_pack, tcwhy, err);
                if rc < 0 { return false; }
                havetc = rc > 0;
            } else {
                tcwhy.append("Cosmopolitan cosmocc not found. Set COSMOCC_PATH or pass --cc PATH (https://cosmo.zip).");
                havetc = false;
            }
            if havetc {
                bd_tc_unpack(tc_pack[..], tc);
                if !sh_bytes_eq(bd_tc_style(tc, tc_pack[..]), "cc") {
                    tcwhy.clear();
                    tcwhy.append("the APE target requires a POSIX/cosmocc compiler, not an MSVC-style compiler");
                    havetc = false;
                } else {
                    var new_id: u8[>..] = [];
                    new_id.append(bd_tc_id(tc, tc_pack[..]));
                    new_id.append("-ape");
                    tc.id_o = tc_pack.len;
                    tc.id_l = new_id.len;
                    tc_pack.append(new_id[..]);
                }
            }
        } else {
            let rc = sh_tc_find_toolchain(ccrequest, false, !dryrun, tc_pack, tcwhy, err);
            if rc < 0 { return false; }
            havetc = rc > 0;
            if havetc { bd_tc_unpack(tc_pack[..], tc); }
        }
    }
    if !havetc {
        err.append(tcwhy[..]);
        return false;
    }
    true
}

struct CliConfig {
    exe_o:             i64         = 0, exe_l: i64 = 0,
    verb_o:            i64         = 0, verb_l: i64 = 0,
    outname_o:         i64         = 0, outname_l: i64 = 0,
    header_o:          i64         = 0, header_l: i64 = 0,
    dmap_o:            i64         = 0, dmap_l: i64 = 0,
    natvis_o:          i64         = 0, natvis_l: i64 = 0,
    stdlib_o:          i64         = 0, stdlib_l: i64 = 0,
    dumpfile_o:        i64         = 0, dumpfile_l: i64 = 0,
    diagfile_o:        i64         = 0, diagfile_l: i64 = 0,
    ccreq_o:           i64         = 0, ccreq_l: i64 = 0,
    build_exe_o:       i64         = 0, build_exe_l: i64 = 0,
    cdefines_o:        i64         = 0, cdefines_l: i64 = 0,
    includes_o:        i64         = 0, includes_l: i64 = 0,
    embed_dirs_o:      i64         = 0, embed_dirs_l: i64 = 0,
    progargs_o:        i64         = 0, progargs_l: i64 = 0,
    ext_opts_o:        i64         = 0, ext_opts_l: i64 = 0,
    claims_only_o:     i64         = 0, claims_only_l: i64 = 0,
    verify_solver_o:   i64         = 0, verify_solver_l: i64 = 0,
    verify_freeze_o:   i64         = 0, verify_freeze_l: i64 = 0,
    verify_chkfrz_o:   i64         = 0, verify_chkfrz_l: i64 = 0,
    verify_repro_o:    i64         = 0, verify_repro_l: i64 = 0,
    verify_bmc_o:      i64         = 0, verify_bmc_l: i64 = 0,
    verify_sarif_o:    i64         = 0, verify_sarif_l: i64 = 0,
    verify_cert_o:     i64         = 0, verify_cert_l: i64 = 0,
    verify_chkcert_o:  i64         = 0, verify_chkcert_l: i64 = 0,
    verify_smt2_o:     i64         = 0, verify_smt2_l: i64 = 0,
    query_sub_o:       i64         = 0, query_sub_l: i64 = 0,
    query_tgt_o:       i64         = 0, query_tgt_l: i64 = 0,
    query_store_o:     i64         = 0, query_store_l: i64 = 0,
    verify_timeout_ms: i64         = 5000,
    verify_unwind:     i64         = 16,
    verify_no_cache:   bool        = false, verify_replay: bool = false, verify_no_mutant: bool = false,
    verify_bmc_mode:   bool        = false,
    verify_cross_chk:  bool        = false,
    verify_profile:    bool        = false,
    dump:              bool        = false, dumpdocs: bool = false, tokens: bool = false, parseonly: bool = false,
    specs:             bool        = false, nocgen: bool = false, roundtrip: bool = false, multitest: bool = false,
    nobce:             bool        = false, bcetest: bool = false, bcelines: bool = false, norfcheck: bool = false,
    noelide:           bool        = false, norestrict: bool = false, stacks: bool = false, stats: bool = false,
    claims_mode:       bool        = false, claims_json: bool = false, claims_fail_ffi: bool = false,
    verify_mode:       bool        = false,
    query_mode:        bool        = false,
    mc_fb_report:      bool        = false, mc_fb_json: bool = false,
    jit:               bool        = false, standalone: bool = false, shared: bool = false, library: bool = false,
    wasi:              bool        = false, ape: bool = false, lto: bool = false, native_cpu: bool = false, coverage: bool = false,
    native_backend:    bool        = false,
    native_target:     u8          = 0,
    debug:             bool        = false, verbose: bool = false, dryrun: bool = false, jsondiag: bool = false,
    use_color:         bool        = false, msgs_to_stderr: bool = false,
    optlevel:          i64         = 2, fetch_mode: i64 = 0, locked: bool = false, project_test: bool = false,
    split_c:           i64         = 1,
    buildopts:         ShBuildOpts = ShBuildOpts {},
}

fn cli_cfg_s(cfg_buf: const u8[:], o: i64, l: i64) -> const u8[:] { cfg_buf[o..(o + l)] }

fn cli_write_diagnostics(cfg: CliConfig, cfg_buf: const u8[:], bag: CliDiagBag&, written: bool&) -> bool {
    if !cfg.jsondiag || written { return true; }
    written = true;
    var data: u8[>..] = [];
    cli_render_json_diags(bag, data);
    let diagfile = cli_cfg_s(cfg_buf, cfg.diagfile_o, cfg.diagfile_l);
    if diagfile.len == 0 {
        if cfg.jit && !cfg.nocgen && !cfg.parseonly {
            write_stderr(data[..]);
            flush_stderr();
        } else {
            write_stdout(data[..]);
            flush_stdout();
        }
        return true;
    }
    if fs_write_making_dirs(diagfile, data[..]) { return true; }
    var m: u8[>..] = "cannot write diagnostics file: ";
    m.append(diagfile); m.push('\n');
    write_stderr(m[..]);
    false
}

fn cli_run_ext_inspect(root_path: const u8[:], bag: CliDiagBag&, jsondiag: bool, use_color: bool) -> bool {
    if g_prog_files.len == 0 { return true; }
    var snap_buf: u8[>..] = [];
    sh_append_i64(snap_buf, g_prog_files.len); snap_buf.push(0);
    for fi in 0..g_prog_files.len {
        let fp = ast_str(g_prog_files[fi].path);
        let ft = if fi < g_prog_file_srcs.len { ast_str(g_prog_file_srcs[fi]) } else { "" };
        sh_append_i64(snap_buf, fp.len); snap_buf.push(0); snap_buf.append(fp);
        sh_append_i64(snap_buf, ft.len); snap_buf.push(0); snap_buf.append(ft);
    }
    let total_d = g_ast_diags.len + g_bce_cf_fails.len;
    sh_append_i64(snap_buf, total_d); snap_buf.push(0);
    for di in 0..g_ast_diags.len {
        let d = g_ast_diags[di];
        snap_buf.push(if d.is_warn { '1' } else { '0' }); snap_buf.push(0);
        sh_append_i64(snap_buf, d.fileidx); snap_buf.push(0);
        sh_append_i64(snap_buf, d.line); snap_buf.push(0);
        sh_append_i64(snap_buf, d.col); snap_buf.push(0);
        sh_append_i64(snap_buf, d.end_line); snap_buf.push(0);
        sh_append_i64(snap_buf, d.end_col); snap_buf.push(0);
        let dm = ast_str(d.msg);
        sh_append_i64(snap_buf, dm.len); snap_buf.push(0); snap_buf.append(dm);
    }
    for ci in 0..g_bce_cf_fails.len {
        let cf = g_bce_cf_fails[ci];
        snap_buf.push('0'); snap_buf.push(0);
        sh_append_i64(snap_buf, cf.fileidx); snap_buf.push(0);
        sh_append_i64(snap_buf, cf.line); snap_buf.push(0);
        sh_append_i64(snap_buf, cf.col); snap_buf.push(0);
        sh_append_i64(snap_buf, 0); snap_buf.push(0);
        sh_append_i64(snap_buf, 0); snap_buf.push(0);
        let cm = ast_str(cf.msg);
        sh_append_i64(snap_buf, cm.len); snap_buf.push(0); snap_buf.append(cm);
    }
    var erep: u8[>..] = [];
    let irc = lsp_host_ext_call(14, root_path, snap_buf[..], erep);
    if irc == -2 {
        cli_bag_add_ext_err(bag, erep[..], jsondiag, use_color);
        return false;
    }
    if irc != 1 || erep.len == 0 { return true; }
    var cur = ShCursor { pos: 0 };
    let sa, sb = sh_cur_str(erep[..], cur);
    let src = erep[sa..sb];
    let n = sh_cur_i64(erep[..], cur);
    var saw_err = false;
    for _ in 0..n {
        let is_w = sh_cur_i64(erep[..], cur) != 0;
        let dfi = sh_cur_i64(erep[..], cur);
        let dln = sh_cur_i64(erep[..], cur);
        let dcol = sh_cur_i64(erep[..], cur);
        let deln = sh_cur_i64(erep[..], cur);
        let decol = sh_cur_i64(erep[..], cur);
        let ma, mb = sh_cur_str(erep[..], cur);
        let msg = erep[ma..mb];
        var fidx:     i64     = -1;
        var rendered: u8[>..] = [];
        if dfi >= 0 && dfi < g_prog_files.len {
            let fpath = ast_str(g_prog_files[dfi].path);
            let ftext = if dfi < g_prog_file_srcs.len { ast_str(g_prog_file_srcs[dfi]) } else { "" };
            fidx = cli_resolve_file(fpath);
            sh_render_diag_text(rendered, fpath, ftext, dln, dcol, deln, decol, is_w, msg);
        } else {
            sh_render_diag_text(rendered, "", "", dln, dcol, deln, decol, is_w, msg);
        }
        if !jsondiag { sh_print_diag(rendered[..], use_color); }
        let mo = bag.str_buf.len; bag.str_buf.append(msg);
        let to = bag.str_buf.len; bag.str_buf.append(rendered[..]);
        let so = bag.str_buf.len; bag.str_buf.append(src);
        bag.diags.push(CliDiag {
            is_warn:   is_w,
            msg_o:     mo, msg_l: msg.len,
            txt_o:     to, txt_l: rendered.len,
            src_o:     so, src_l: src.len,
            fileidx:   fidx,
            line:      dln, col: dcol, eline: deln, ecol: decol,
            rel_start: bag.rels.len, rel_count: 0,
        });
        if !is_w { bag.err_count += 1; saw_err = true; }
    }
    !saw_err
}

fn cli_run_one(file: const u8[:], cfg: CliConfig, cfg_buf: const u8[:],
               tclooked: bool&, havetc: bool&,
               tc: ShTc&, tc_pack: u8[>..]&, tcwhy: u8[>..]&) -> i64 {
    let exe = cli_cfg_s(cfg_buf, cfg.exe_o, cfg.exe_l);
    let verb = cli_cfg_s(cfg_buf, cfg.verb_o, cfg.verb_l);
    let headername = cli_cfg_s(cfg_buf, cfg.header_o, cfg.header_l);
    let debugmapname = cli_cfg_s(cfg_buf, cfg.dmap_o, cfg.dmap_l);
    let natvisname = cli_cfg_s(cfg_buf, cfg.natvis_o, cfg.natvis_l);
    let stdlibdir = cli_cfg_s(cfg_buf, cfg.stdlib_o, cfg.stdlib_l);
    let dumpfile = cli_cfg_s(cfg_buf, cfg.dumpfile_o, cfg.dumpfile_l);
    let ccreq = cli_cfg_s(cfg_buf, cfg.ccreq_o, cfg.ccreq_l);
    let build_exe = cli_cfg_s(cfg_buf, cfg.build_exe_o, cfg.build_exe_l);
    let cdefines_nul = cli_cfg_s(cfg_buf, cfg.cdefines_o, cfg.cdefines_l);
    let base_incs_nul = cli_cfg_s(cfg_buf, cfg.includes_o, cfg.includes_l);
    let progargs_nul = cli_cfg_s(cfg_buf, cfg.progargs_o, cfg.progargs_l);
    let ext_opts_nul = cli_cfg_s(cfg_buf, cfg.ext_opts_o, cfg.ext_opts_l);

    var outfile: u8[>..] = [];
    let raw_out = cli_cfg_s(cfg_buf, cfg.outname_o, cfg.outname_l);
    if cfg.multitest && raw_out.len > 0 {
        let stem = fs_path_stem(file);
        for i in 0..raw_out.len {
            if raw_out[i] == '%' { outfile.append(stem); }
            else { outfile.push(raw_out[i]); }
        }
    } else {
        outfile.append(raw_out);
    }

    var includes_nul: u8[>..] = [];
    var builddir:     u8[>..] = [];
    if verb == "build" {
        sh_program_build_dir(file, builddir);
        if cfg.wasi { builddir.append("/wasm32-wasip1"); }
        else if cfg.ape { builddir.append("/ape"); }
        outfile.clear();
        outfile.append(builddir[..]);
        outfile.push('/');
        outfile.append(fs_path_stem(file));
        outfile.append(".c");
        var ip: i64 = 0;
        while ip < base_incs_nul.len {
            let ie = sh_find_byte(base_incs_nul, ip, 0);
            if ie < 0 { break; }
            let inc = base_incs_nul[ip..ie];
            ip = ie + 1;
            if file_exists(inc) { fs_abs_path(inc, includes_nul); }
            else { includes_nul.append(inc); }
            includes_nul.push(0);
        }
    } else {
        includes_nul.append(base_incs_nul);
    }

    var bag = CliDiagBag {};
    var diag_written = false;
    var fatal_err:     u8[>..]  = [];
    var cache_lk:      i64      = -1;
    var build_lk:      i64      = -1;
    var native_leases: i64[>..] = [];
    var ext_sess_open = false;
    var ext_has_insp = false;
    var ext_cache_id: u8[>..] = [];
    var ext_c_decls:  u8[>..] = [];

    defer {
        if ext_sess_open {
            var _ed: u8[>..] = [];
            let _ = lsp_host_ext_call(15, "", "", _ed);
        }
        for li in 0..native_leases.len {
            if native_leases[li] >= 0 { klang_sh_host_lock_release(native_leases[li]); }
        }
        if build_lk >= 0 { klang_sh_host_lock_release(build_lk); }
        if cache_lk >= 0 { klang_sh_host_lock_release(cache_lk); }
    }

    var code: i64 = 0;
    var done = false;

    if ext_opts_nul.len > 0 {
        var sa: u8[>..] = [];
        sa.append(verb); sa.push(0);
        sa.append("0\0");
        sa.append(exe); sa.push(0);
        var srep: u8[>..] = [];
        let src = lsp_host_ext_call(13, sa[..], ext_opts_nul, srep);
        if src == -1 {
            return cli_usage_error(verb, cfg.jsondiag, srep[..]);
        } else if src == -2 {
            cli_bag_add_ext_err(bag, srep[..], cfg.jsondiag, cfg.use_color);
            code = 1;
            done = true;
        } else if src == 1 {
            ext_sess_open = true;
            var scur = ShCursor { pos: 0 };
            ext_has_insp = sh_cur_i64(srep[..], scur) != 0;
            let ca, cb = sh_cur_str(srep[..], scur);
            ext_cache_id.append(srep[ca..cb]);
            if scur.pos < srep.len { ext_c_decls.append(srep[scur.pos..srep.len]); }
        }
    }

    if verb == "build" && !cfg.dryrun {
        var clp: u8[>..] = [];
        if !sh_build_cache_lock_path(clp, fatal_err) { done = true; code = 1; }
        if !done {
            cache_lk = klang_sh_host_lock_acquire(clp[..], "waiting for the build cache", 1);
            if cache_lk < 0 { fs_read_host_err(fatal_err); done = true; code = 1; }
        }
        if !done && !fs_make_dirs(builddir[..]) {
            fatal_err.append("cannot create "); fatal_err.append(builddir[..]);
            done = true; code = 1;
        }
        if !done {
            var blp: u8[>..] = []; blp.append(builddir[..]); blp.append("/build.lock");
            build_lk = klang_sh_host_lock_acquire(blp[..], "waiting for another build of this program", 0);
            if build_lk < 0 { fs_read_host_err(fatal_err); done = true; code = 1; }
        }
    }

    // --tokens
    if !done && cfg.tokens {
        var contents: u8[>..] = [];
        if !fs_read_source(file, contents) {
            fatal_err.append("cannot open file: "); fatal_err.append(file);
            code = 1;
        } else {
            var tok_out: u8[>..] = [];
            if sh_dump_tokens_into(file, contents[..], tok_out) != 0 {
                fatal_err.append(tok_out[..]);
                code = 1;
            } else {
                write_stdout(tok_out[..]);
                code = 0;
            }
        }
        done = true;
    }

    // Load program package graph + optional K_TEST_CASE_FN overlay.
    var sdirs_base_nul: u8[>..] = [];
    var sdirs_nul:      u8[>..] = [];
    var test_overlay:   u8[>..] = [];
    var has_overlay = false;
    if !done {
        var ext_sdirs: u8[>..] = [];
        let _ = lsp_host_ext_call(10, exe, "", ext_sdirs);
        fs_stdlib_dirs(stdlibdir, exe, ext_sdirs[..], sdirs_base_nul);
        var tf: u8[>..] = [];
        if (env("K_TEST_CASE_FN", tf) && tf.len > 0) || (env("K_TEST_DOC_OVERLAY", tf) && tf.len > 0) {
            has_overlay = sh_build_test_overlay_file(file, test_overlay);
        }
        if !sh_program_load(file, sdirs_base_nul[..], fs_dir_of(exe), cfg.fetch_mode,
                            test_overlay[..], has_overlay, fatal_err, cfg.locked, cfg.project_test) {
            done = true;
            code = 1;
        } else {
            // Emit ref-mismatch warnings collected during package graph load.
            for wi in 0..g_pl_warns.len {
                let w = g_pl_warns[wi];
                let wmsg = pl_slice(w.msg);
                let fp = if w.fileidx >= 0 && w.fileidx < g_pl_srcs.len {
                    pl_slice(g_pl_srcs[w.fileidx].path)
                } else { "" };
                var wkey: u8[>..] = [];
                wkey.append(fp); wkey.push(':');
                sh_append_i64(wkey, w.line); wkey.push(':');
                sh_append_i64(wkey, w.col); wkey.push(':');
                wkey.append(wmsg);
                bag.warned_nul.append(wkey[..]); bag.warned_nul.push(0);
                var rendered: u8[>..] = [];
                if w.fileidx >= 0 && w.fileidx < g_pl_srcs.len {
                    sh_render_diag_text(rendered, fp, pl_slice(g_pl_srcs[w.fileidx].text),
                                        w.line, w.col, w.eline, w.ecol, true, wmsg);
                } else {
                    sh_render_diag_text(rendered, "", "", w.line, w.col, w.eline, w.ecol, true, wmsg);
                }
                if !cfg.jsondiag { sh_print_diag(rendered[..], cfg.use_color); }
                let mo = bag.str_buf.len; bag.str_buf.append(wmsg);
                let to = bag.str_buf.len; bag.str_buf.append(rendered[..]);
                bag.diags.push(CliDiag {
                    is_warn:   true,
                    msg_o:     mo, msg_l: wmsg.len,
                    txt_o:     to, txt_l: rendered.len,
                    fileidx:   w.fileidx,
                    line:      w.line, col: w.col, eline: w.eline, ecol: w.ecol,
                    rel_start: bag.rels.len, rel_count: 0,
                });
            }
            sh_pl_build_sdirs_nul(sdirs_base_nul[..], sdirs_nul);
        }
    }

    // Frontend-only modes: --dump-docs, --dump (outside `k check`), --roundtrip, --dump-file, --parse.
    var dumped: u8[>..] = [];
    var ran_frontend = false;
    if !done && cfg.dumpdocs {
        var fout: u8[>..] = [];
        let frc = sh_frontend_program_into(file, sdirs_nul[..], test_overlay[..], has_overlay, 2, fout);
        var pos: i64 = 0;
        var o1:  i64 = 0; var l1: i64 = 0;
        var o2:  i64 = 0; var l2: i64 = 0;
        var o3:  i64 = 0; var l3: i64 = 0;
        if frc != 0 {
            if cli_unpack_sec(fout[..], pos, o1, l1) &&
               cli_unpack_sec(fout[..], pos, o2, l2) &&
               cli_unpack_sec(fout[..], pos, o3, l3) {
                if !cli_emit_dpack(fout[o1..(o1 + l1)], bag, cfg.jsondiag, cfg.use_color, fatal_err) &&
                   bag.err_count == 0 {
                    fatal_err.append(fout[o2..(o2 + l2)]);
                }
            } else {
                fatal_err.append(fout[..]);
            }
            code = 1;
        } else if cli_unpack_sec(fout[..], pos, o1, l1) &&
                  cli_unpack_sec(fout[..], pos, o2, l2) &&
                  cli_unpack_sec(fout[..], pos, o3, l3) {
            if cli_emit_dpack(fout[o3..(o3 + l3)], bag, cfg.jsondiag, cfg.use_color, fatal_err) {
                code = 1;
            } else {
                write_stdout(fout[o1..(o1 + l1)]);
                code = 0;
            }
        } else {
            fatal_err.append("internal: failed to unpack K frontend output");
            code = 1;
        }
        done = true;
    }

    if !done && cfg.dump && verb != "check" {
        var fout: u8[>..] = [];
        let frc = sh_frontend_program_into(file, sdirs_nul[..], test_overlay[..], has_overlay, 1, fout);
        var pos: i64 = 0;
        var o1:  i64 = 0; var l1: i64 = 0;
        var o2:  i64 = 0; var l2: i64 = 0;
        var o3:  i64 = 0; var l3: i64 = 0;
        if frc != 0 {
            if cli_unpack_sec(fout[..], pos, o1, l1) &&
               cli_unpack_sec(fout[..], pos, o2, l2) &&
               cli_unpack_sec(fout[..], pos, o3, l3) {
                if !cli_emit_dpack(fout[o1..(o1 + l1)], bag, cfg.jsondiag, cfg.use_color, fatal_err) &&
                   bag.err_count == 0 {
                    fatal_err.append(fout[o2..(o2 + l2)]);
                }
            } else {
                fatal_err.append(fout[..]);
            }
            code = 1;
        } else if cli_unpack_sec(fout[..], pos, o1, l1) &&
                  cli_unpack_sec(fout[..], pos, o2, l2) &&
                  cli_unpack_sec(fout[..], pos, o3, l3) {
            if cli_emit_dpack(fout[o3..(o3 + l3)], bag, cfg.jsondiag, cfg.use_color, fatal_err) {
                code = 1;
            } else {
                write_stdout(fout[o1..(o1 + l1)]);
                code = 0;
            }
        } else {
            fatal_err.append("internal: failed to unpack K frontend output");
            code = 1;
        }
        done = true;
    }

    if !done && (cfg.dump || cfg.roundtrip || dumpfile.len > 0 || cfg.parseonly) {
        var fout: u8[>..] = [];
        let frc = sh_frontend_program_into(file, sdirs_nul[..], test_overlay[..], has_overlay, 3, fout);
        var pos: i64 = 0;
        var o1:  i64 = 0; var l1: i64 = 0;
        var o2:  i64 = 0; var l2: i64 = 0;
        var o3:  i64 = 0; var l3: i64 = 0;
        if frc != 0 {
            if cli_unpack_sec(fout[..], pos, o1, l1) &&
               cli_unpack_sec(fout[..], pos, o2, l2) &&
               cli_unpack_sec(fout[..], pos, o3, l3) {
                if dumpfile.len > 0 && l3 > 0 {
                    if !write_file(dumpfile, fout[o3..(o3 + l3)]) {
                        fatal_err.append("cannot write dump file: "); fatal_err.append(dumpfile);
                    }
                }
                if fatal_err.len == 0 &&
                   !cli_emit_dpack(fout[o1..(o1 + l1)], bag, cfg.jsondiag, cfg.use_color, fatal_err) &&
                   bag.err_count == 0 {
                    fatal_err.append(fout[o2..(o2 + l2)]);
                }
            } else {
                fatal_err.append(fout[..]);
            }
            code = 1;
            done = true;
        } else if cli_unpack_sec(fout[..], pos, o1, l1) &&
                  cli_unpack_sec(fout[..], pos, o2, l2) &&
                  cli_unpack_sec(fout[..], pos, o3, l3) {
            dumped.append(fout[o1..(o1 + l1)]);
            ran_frontend = true;
            if cli_emit_dpack(fout[o3..(o3 + l3)], bag, cfg.jsondiag, cfg.use_color, fatal_err) {
                code = 1;
                done = true;
            }
            if !done && dumpfile.len > 0 && !write_file(dumpfile, dumped[..]) {
                fatal_err.append("cannot write dump file: "); fatal_err.append(dumpfile);
                code = 1;
                done = true;
            }
            if !done && cfg.stats { bd_write_msg(cfg.msgs_to_stderr, fout[o2..(o2 + l2)]); }
            if !done && cfg.roundtrip {
                var rpath: u8[>..] = [];
                if dumpfile.len > 0 { rpath.append(dumpfile); }
                else { rpath.append(file); rpath.append(".dump"); }
                var rerr: u8[>..] = [];
                if sh_roundtrip_check_into(dumped[..], rpath[..], sdirs_nul[..], rerr) != 0 {
                    fatal_err.append(rerr[..]);
                    code = 1;
                    done = true;
                } else if cfg.stats {
                    var sm: u8[>..] = "roundtrip ok: ";
                    sh_append_i64(sm, dumped.len);
                    sm.append(" bytes of dump\n");
                    bd_write_msg(cfg.msgs_to_stderr, sm[..]);
                }
            }
            if !done && cfg.parseonly { code = 0; done = true; }
        } else {
            fatal_err.append("internal: failed to unpack K frontend output");
            code = 1;
            done = true;
        }
    }

    // Main compiler pipeline: typecheck -> opt -> bce -> codegen.
    var program:            u8[>..]  = [];
    var generated_debugmap: u8[>..]  = [];
    var generated_natvis:   u8[>..]  = [];
    var jit_dbg_fns:        u8[>..]  = [];
    var nativepkgs:         i64[>..] = [];

    if !done {
        var rt_h:     u8[>..] = []; let _ = sh_runtime_file_get("runtime.h", rt_h);
        var rt_ext:   u8[>..] = []; let _ = sh_runtime_file_get("runtime_ext.h", rt_ext);
        var scfg_buf: u8[>..] = [];
        sh_stack_config_of(rt_h[..], cdefines_nul, cfg.wasi, scfg_buf);
        var sc_cur = ShCursor { pos: 0 };
        let stk_reserve = sh_cur_u64(scfg_buf[..], sc_cur);
        let stk_gap = sh_cur_u64(scfg_buf[..], sc_cur);
        let stk_budget = sh_cur_u64(scfg_buf[..], sc_cur);
        let stk_max = sh_cur_u64(scfg_buf[..], sc_cur) as i64;

        var sh_flags: i64 = 0;
        if cfg.norfcheck { sh_flags |= 1; }
        if cfg.library { sh_flags |= 2; }
        if cfg.shared { sh_flags |= 4; }
        if cfg.noelide { sh_flags |= 8; }
        if cfg.wasi { sh_flags |= 16; }
        if cfg.debug || cfg.coverage { sh_flags |= 32; }
        if cfg.nobce { sh_flags |= 64; }
        if cfg.stacks { sh_flags |= 128; }
        if cfg.nocgen { sh_flags |= 256; }
        if has_overlay { sh_flags |= 512; }
        if cfg.specs { sh_flags |= 1024; }
        if cfg.stats { sh_flags |= 2048; }
        if cfg.bcelines { sh_flags |= 4096; }
        if cfg.bcetest { sh_flags |= 8192; }
        if headername.len > 0 { sh_flags |= 16384; }
        if cfg.stats && !ran_frontend { sh_flags |= 32768; }
        sh_flags |= 65536; // Read g_cg_predefs/head/result directly without copying into comp_out
        if ext_has_insp { sh_flags |= 131072; }
        if cfg.native_backend { sh_flags |= 262144; g_mc_target = cfg.native_target; }
        else if cfg.mc_fb_report { g_mc_target = cfg.native_target; }
        if cfg.claims_mode { sh_flags |= 524288; }
        if cfg.claims_json { sh_flags |= 1048576; }
        if cfg.claims_fail_ffi { sh_flags |= 2097152; }
        if cfg.norestrict { sh_flags |= 4194304; }
        if cfg.mc_fb_report { sh_flags |= 8388608; }
        if cfg.mc_fb_json { sh_flags |= 16777216; }
        if cfg.verify_mode { sh_flags |= 33554432; }
        if cfg.query_mode { sh_flags |= 67108864; }
        g_sh_query_subcmd.clear();
        if cfg.query_sub_l > 0 { g_sh_query_subcmd.append(cli_cfg_s(cfg_buf, cfg.query_sub_o, cfg.query_sub_l)); }
        g_sh_query_target.clear();
        if cfg.query_tgt_l > 0 { g_sh_query_target.append(cli_cfg_s(cfg_buf, cfg.query_tgt_o, cfg.query_tgt_l)); }
        g_sh_query_store.clear();
        if cfg.query_store_l > 0 { g_sh_query_store.append(cli_cfg_s(cfg_buf, cfg.query_store_o, cfg.query_store_l)); }
        g_sh_claims_only.clear();
        if cfg.claims_only_l > 0 {
            g_sh_claims_only.append(cli_cfg_s(cfg_buf, cfg.claims_only_o, cfg.claims_only_l));
        }
        g_sh_verify_solver.clear();
        if cfg.verify_solver_l > 0 {
            g_sh_verify_solver.append(cli_cfg_s(cfg_buf, cfg.verify_solver_o, cfg.verify_solver_l));
        }
        g_sh_verify_freeze.clear();
        if cfg.verify_freeze_l > 0 {
            g_sh_verify_freeze.append(cli_cfg_s(cfg_buf, cfg.verify_freeze_o, cfg.verify_freeze_l));
        }
        g_sh_verify_check_freeze.clear();
        if cfg.verify_chkfrz_l > 0 {
            g_sh_verify_check_freeze.append(cli_cfg_s(cfg_buf, cfg.verify_chkfrz_o, cfg.verify_chkfrz_l));
        }
        g_sh_verify_emit_repro.clear();
        if cfg.verify_repro_l > 0 {
            g_sh_verify_emit_repro.append(cli_cfg_s(cfg_buf, cfg.verify_repro_o, cfg.verify_repro_l));
        }
        g_sh_verify_emit_bmc.clear();
        if cfg.verify_bmc_l > 0 {
            g_sh_verify_emit_bmc.append(cli_cfg_s(cfg_buf, cfg.verify_bmc_o, cfg.verify_bmc_l));
        }
        g_sh_verify_sarif.clear();
        if cfg.verify_sarif_l > 0 {
            g_sh_verify_sarif.append(cli_cfg_s(cfg_buf, cfg.verify_sarif_o, cfg.verify_sarif_l));
        }
        g_sh_verify_cert.clear();
        if cfg.verify_cert_l > 0 {
            g_sh_verify_cert.append(cli_cfg_s(cfg_buf, cfg.verify_cert_o, cfg.verify_cert_l));
        }
        g_sh_verify_check_cert.clear();
        if cfg.verify_chkcert_l > 0 {
            g_sh_verify_check_cert.append(cli_cfg_s(cfg_buf, cfg.verify_chkcert_o, cfg.verify_chkcert_l));
        }
        g_sh_verify_emit_smt2.clear();
        if cfg.verify_smt2_l > 0 {
            g_sh_verify_emit_smt2.append(cli_cfg_s(cfg_buf, cfg.verify_smt2_o, cfg.verify_smt2_l));
        }
        g_sh_verify_exe.clear();
        if cfg.exe_l > 0 {
            g_sh_verify_exe.append(cli_cfg_s(cfg_buf, cfg.exe_o, cfg.exe_l));
        }
        g_sh_verify_timeout_ms = cfg.verify_timeout_ms;
        g_sh_verify_no_cache = cfg.verify_no_cache;
        g_sh_verify_replay = cfg.verify_replay;
        g_sh_verify_no_mutant = cfg.verify_no_mutant;
        g_sh_verify_bmc = cfg.verify_bmc_mode;
        g_sh_verify_cross_check = cfg.verify_cross_chk;
        g_sh_verify_stats = cfg.stats;
        g_sh_verify_profile = cfg.verify_profile;
        g_sh_verify_unwind = cfg.verify_unwind;
        g_sh_split_c = cfg.split_c;

        var comp_out: u8[>..] = [];
        let crc = sh_compile_fs_into(file, sdirs_nul[..], test_overlay[..], rt_ext[..],
                                     cfg.optlevel, sh_flags, stk_max,
                                     if cfg.wasi { 4 } else { 8 },
                                     stk_reserve, stk_gap, stk_budget, comp_out);
        if crc != 0 {
            var pos: i64 = 0;
            var o1:  i64 = 0; var l1: i64 = 0;
            var o2:  i64 = 0; var l2: i64 = 0;
            var o3:  i64 = 0; var l3: i64 = 0;
            if cli_unpack_sec(comp_out[..], pos, o1, l1) &&
               cli_unpack_sec(comp_out[..], pos, o2, l2) &&
               cli_unpack_sec(comp_out[..], pos, o3, l3) {
                if l3 > 0 { bd_write_msg(cfg.msgs_to_stderr, comp_out[o3..(o3 + l3)]); }
                let had_fatal = cli_emit_dpack(comp_out[o1..(o1 + l1)], bag, cfg.jsondiag, cfg.use_color, fatal_err);
                if crc == 2 {
                    write_stderr(comp_out[o2..(o2 + l2)]);
                } else if !had_fatal && bag.err_count == 0 {
                    fatal_err.append(comp_out[o2..(o2 + l2)]);
                }
            } else {
                fatal_err.append(comp_out[..]);
            }
            if ext_has_insp && crc == 1 {
                let _ = cli_run_ext_inspect(file, bag, cfg.jsondiag, cfg.use_color);
            }
            code = 1;
            done = true;
        } else {
            var pos: i64 = 0;
            let fok, fout_bits = cli_unpack_u64(comp_out[..], pos);
            var so: i64[14] = [0; 14];
            var sl: i64[14] = [0; 14];
            var uok = fok;
            for si in 0..14 {
                if uok { uok = cli_unpack_sec(comp_out[..], pos, so[si], sl[si]); }
            }
            if !uok {
                fatal_err.append("internal: failed to unpack K compiler output");
                code = 1;
                done = true;
            } else {
                let usesthreads = (fout_bits & 1) != 0;
                let usestasks = (fout_bits & 2) != 0;
                let has_dllibs = (fout_bits & 4) != 0;
                // Sections: 0=predefs, 1=head, 2=result, 3=header, 4=debugmap, 5=natvis,
                //           6=stacks, 7=used_pkgs, 8=debugfns, 9=specs, 10=stats, 11=bcelines,
                //           12=bcetest, 13=diags.
                if cli_emit_dpack(comp_out[so[13]..(so[13] + sl[13])], bag, cfg.jsondiag, cfg.use_color, fatal_err) {
                    code = 1;
                    done = true;
                }
                if !done && ext_has_insp {
                    if !cli_run_ext_inspect(file, bag, cfg.jsondiag, cfg.use_color) {
                        code = 1;
                        done = true;
                    }
                }
                if !done {
                    if cfg.dump { write_stdout(dumped[..]); }
                    if cfg.specs { write_stdout(comp_out[so[9]..(so[9] + sl[9])]); }
                    if cfg.stats { bd_write_msg(cfg.msgs_to_stderr, comp_out[so[10]..(so[10] + sl[10])]); }
                    if cfg.bcelines { bd_write_msg(cfg.msgs_to_stderr, comp_out[so[11]..(so[11] + sl[11])]); }
                    if cfg.bcetest { bd_write_msg(cfg.msgs_to_stderr, comp_out[so[12]..(so[12] + sl[12])]); }
                    if cfg.claims_mode {
                        write_stdout(g_sh_claims_out[..]);
                        flush_stdout();
                        code = g_sh_claims_rc;
                        done = true;
                    } else if cfg.verify_mode {
                        write_stdout(g_sh_verify_out[..]);
                        flush_stdout();
                        code = g_sh_verify_rc;
                        done = true;
                    } else if cfg.query_mode {
                        write_stdout(g_sh_query_out[..]);
                        flush_stdout();
                        code = g_sh_query_rc;
                        done = true;
                    } else if cfg.mc_fb_report {
                        write_stdout(g_sh_mcfb_out[..]);
                        flush_stdout();
                        code = if g_mc_fallbacks.len > 0 { 1 } else { 0 };
                        done = true;
                    } else if cfg.nocgen && !cfg.stacks { code = 0; done = true; }
                    else {
                        if cfg.stacks { bd_write_msg(cfg.msgs_to_stderr, comp_out[so[6]..(so[6] + sl[6])]); }
                        if cfg.nocgen { code = 0; done = true; }
                    }
                }
                if !done {
                    for pi in 0..g_pl_pkgs.len {
                        includes_nul.append(pl_slice(g_pl_pkgs[pi].cheaders));
                    }
                    sh_native_packages_used(comp_out[so[7]..(so[7] + sl[7])], nativepkgs);
                    if cfg.wasi {
                        if usesthreads {
                            fatal_err.append("the WASI target does not support worker threads");
                            code = 1; done = true;
                        } else if has_dllibs {
                            fatal_err.append("the WASI target does not support dynamic extern libraries");
                            code = 1; done = true;
                        } else {
                            for ni in 0..nativepkgs.len {
                                let p = g_pl_pkgs[nativepkgs[ni]];
                                if p.cmake_target.len > 0 {
                                    fatal_err.append("the WASI target does not support CMake package builds");
                                    code = 1; done = true; break;
                                }
                                if p.builtin >= 0 {
                                    fatal_err.append("the WASI target does not support builtin native packages");
                                    code = 1; done = true; break;
                                }
                            }
                        }
                    }
                }
                if !done && cfg.native_backend {
                    var nat_out: u8[>..] = [];
                    if build_exe.len > 0 { nat_out.append(build_exe); }
                    else if raw_out.len > 0 { nat_out.append(raw_out); }
                    else {
                        nat_out.append(fs_path_stem(file));
                        if cfg.native_target == MC_TGT_WINDOWS_X64 { nat_out.append(".exe"); }
                    }
                    if !fs_write_making_dirs(nat_out[..], g_mc_bin_out[..]) {
                        fatal_err.append("cannot write native executable: "); fatal_err.append(nat_out[..]);
                        code = 1;
                    } else {
                        if cfg.native_target != MC_TGT_WINDOWS_X64 { let _ = chmod(nat_out[..], 493); } // 0o755
                        var bm: u8[>..] = "built "; bm.append(nat_out[..]);
                        if cfg.stats || cfg.verbose {
                            if cfg.native_target == MC_TGT_LINUX_X64 { bm.append(" (native x86_64 ELF64, "); }
                            else if cfg.native_target == MC_TGT_LINUX_ARM64 { bm.append(" (native arm64 ELF64, "); }
                            else if cfg.native_target == MC_TGT_WINDOWS_X64 { bm.append(" (native x86_64 PE32+, "); }
                            else { bm.append(" (native arm64 Mach-O, "); }
                            sh_append_i64(bm, g_mc_bin_out.len);
                            bm.append(" bytes)");
                        }
                        bm.push('\n');
                        bd_write_msg(cfg.msgs_to_stderr, bm[..]);
                        code = 0;
                    }
                    done = true;
                }
                if !done && outfile.len > 0 && !cfg.dryrun {
                    var embed_c: u8[>..] = [];
                    let edirs = cli_cfg_s(cfg_buf, cfg.embed_dirs_o, cfg.embed_dirs_l);
                    if edirs.len > 0 && !sh_embed_pack_dirs_c(edirs, embed_c, fatal_err) {
                        code = 1; done = true;
                    }
                    if !done {
                        if cfg.split_c > 1 {
                            if !cli_write_sharded_c(file, g_cg_predefs[..], g_cg_head[..], g_cg_result[..],
                                                    g_cg_callable_code[..], g_cg_dispcode[..], g_cg_task_holder_code[..],
                                                    g_cg_code[..], g_cg_unit_ends[..],
                                                    ext_c_decls[..], embed_c[..], usestasks, !cfg.standalone,
                                                    cfg.wasi, cfg.coverage, cdefines_nul, includes_nul[..],
                                                    outfile[..], cfg.split_c, verb == "build", cfg.stats, cfg.msgs_to_stderr, fatal_err) {
                                code = 1; done = true;
                            }
                        } else {
                            var csrc: u8[>..] = [];
                            cli_assemble_c(file, g_cg_predefs[..], g_cg_head[..], g_cg_result[..], g_cg_code[..],
                                           ext_c_decls[..], embed_c[..], usestasks, !cfg.standalone, false, cfg.wasi, cfg.coverage,
                                           cdefines_nul, includes_nul[..], outfile[..], csrc);
                            let wrote = if verb == "build" { fs_write_file_if_changed(outfile[..], csrc[..]) }
                                        else { fs_write_making_dirs(outfile[..], csrc[..]) };
                            if !wrote {
                                fatal_err.append("cannot write output file: "); fatal_err.append(outfile[..]);
                                code = 1; done = true;
                            } else if cfg.stats {
                                var sm: u8[>..] = "wrote "; sm.append(outfile[..]); sm.append(" (");
                                sh_append_i64(sm, csrc.len); sm.append(" bytes)\n");
                                bd_write_msg(cfg.msgs_to_stderr, sm[..]);
                            }
                        }
                    }
                }
                if !done && headername.len > 0 {
                    let hdr = comp_out[so[3]..(so[3] + sl[3])];
                    if !fs_write_making_dirs(headername, hdr) {
                        fatal_err.append("cannot write export header: "); fatal_err.append(headername);
                        code = 1; done = true;
                    } else if cfg.stats {
                        var sm: u8[>..] = "wrote "; sm.append(headername); sm.append(" (");
                        sh_append_i64(sm, hdr.len); sm.append(" bytes)\n");
                        bd_write_msg(cfg.msgs_to_stderr, sm[..]);
                    }
                }
                if !done && cfg.debug && sl[4] > 0 {
                    let dmap = comp_out[so[4]..(so[4] + sl[4])];
                    if debugmapname.len > 0 {
                        if !fs_write_making_dirs(debugmapname, dmap) {
                            fatal_err.append("cannot write debug map: "); fatal_err.append(debugmapname);
                            code = 1; done = true;
                        } else if cfg.stats {
                            var sm: u8[>..] = "wrote "; sm.append(debugmapname); sm.append(" (");
                            sh_append_i64(sm, dmap.len); sm.append(" bytes)\n");
                            bd_write_msg(cfg.msgs_to_stderr, sm[..]);
                        }
                    } else if verb == "build" {
                        generated_debugmap.append(dmap);
                    }
                }
                if !done && cfg.debug && sl[5] > 0 {
                    let nv = comp_out[so[5]..(so[5] + sl[5])];
                    if natvisname.len > 0 {
                        if !fs_write_making_dirs(natvisname, nv) {
                            fatal_err.append("cannot write natvis: "); fatal_err.append(natvisname);
                            code = 1; done = true;
                        } else if cfg.stats {
                            var sm: u8[>..] = "wrote "; sm.append(natvisname); sm.append(" (");
                            sh_append_i64(sm, nv.len); sm.append(" bytes)\n");
                            bd_write_msg(cfg.msgs_to_stderr, sm[..]);
                        }
                    } else if verb == "build" {
                        generated_natvis.append(nv);
                    }
                }
                if !done && cfg.jit {
                    if cfg.debug { jit_dbg_fns.append(comp_out[so[8]..(so[8] + sl[8])]); }
                    cli_assemble_c(file, g_cg_predefs[..], g_cg_head[..], g_cg_result[..], g_cg_code[..],
                                   ext_c_decls[..], "", usestasks, true, true, cfg.wasi, cfg.coverage,
                                   cdefines_nul, includes_nul[..], outfile[..], program);
                }
            }
        }
    }

    // `k build` native linking phase.
    if !done && verb == "build" {
        if !cli_find_tc(cfg.wasi, cfg.ape, cfg.dryrun, ccreq, tclooked, havetc, tc, tc_pack, tcwhy, fatal_err) {
            code = 1; done = true;
        }
        var rsps_nul: u8[>..] = [];
        if !done {
            for ni in 0..nativepkgs.len {
                let pkg = nativepkgs[ni];
                let p = g_pl_pkgs[pkg];
                if p.builtin >= 0 {
                    var rsp: u8[>..] = [];
                    if !sh_builtin_package_link_file(p.builtin, bd_tc_style(tc, tc_pack[..]),
                                                     fs_dir_of(exe), rsp, fatal_err) {
                        code = 1; done = true; break;
                    }
                    rsps_nul.append(rsp[..]); rsps_nul.push(0);
                    continue;
                }
                var rsp:   u8[>..] = [];
                var jlib:  u8[>..] = [];
                var lease: i64     = -1;
                let nb_rc = sh_build_native_part(pkg, file, tc, tc_pack[..], cfg.buildopts,
                                                 cfg.msgs_to_stderr, false, rsp, jlib, lease, fatal_err);
                if lease >= 0 { native_leases.push(lease); }
                if nb_rc <= 0 {
                    if nb_rc == 0 && cfg.jsondiag {
                        fatal_err.append("cannot build native package ");
                        fatal_err.append(pl_slice(p.name));
                    }
                    code = 1; done = true; break;
                }
                rsps_nul.append(rsp[..]); rsps_nul.push(0);
            }
        }
        if !done {
            var seed_dir: u8[>..] = [];
            seed_dir.append(fs_dir_of(exe)); seed_dir.append("native-runtime");
            let brc = sh_build_executable(file, outfile[..], builddir[..], tc, tc_pack[..],
                                          cfg.buildopts, build_exe, cfg.msgs_to_stderr,
                                          rsps_nul[..], pl_slice(g_pl_pkgs[0].output),
                                          seed_dir[..], includes_nul.len == 0 && cdefines_nul.len == 0,
                                          generated_debugmap[..], generated_natvis[..], ext_cache_id[..], fatal_err);
            if brc < 0 {
                code = 1;
            } else if brc != 0 {
                if cfg.jsondiag {
                    fatal_err.append("native build failed for "); fatal_err.append(file);
                }
                code = brc;
            } else {
                code = 0;
            }
            done = true;
        }
    }

    // `k run` JIT handoff phase (returns SH_CLI_RC_RUN_JIT so C main runs TinyCC + user main after k_exit).
    if !done && program.len > 0 {
        klang_sh_host_jit_clear();
        var jitopts = ShBuildOpts {};
        jitopts.verbose = cfg.verbose;
        jitopts.offline = cfg.fetch_mode == 2;
        for ni in 0..nativepkgs.len {
            let pkg = nativepkgs[ni];
            let p = g_pl_pkgs[pkg];
            if p.builtin >= 0 {
                klang_sh_host_jit_add_builtin(p.builtin);
                continue;
            }
            if cache_lk < 0 {
                var clp: u8[>..] = [];
                if !sh_build_cache_lock_path(clp, fatal_err) { code = 1; done = true; break; }
                cache_lk = klang_sh_host_lock_acquire(clp[..], "waiting for the build cache", 1);
                if cache_lk < 0 { fs_read_host_err(fatal_err); code = 1; done = true; break; }
            }
            if !cli_find_tc(cfg.wasi, cfg.ape, false, ccreq, tclooked, havetc, tc, tc_pack, tcwhy, fatal_err) {
                code = 1; done = true; break;
            }
            var rsp:   u8[>..] = [];
            var jlib:  u8[>..] = [];
            var lease: i64     = -1;
            let nb_rc = sh_build_native_part(pkg, file, tc, tc_pack[..], jitopts,
                                             cfg.msgs_to_stderr, true, rsp, jlib, lease, fatal_err);
            if nb_rc <= 0 {
                if lease >= 0 { native_leases.push(lease); }
                if nb_rc == 0 && cfg.jsondiag {
                    fatal_err.append("cannot build native package ");
                    fatal_err.append(pl_slice(p.name));
                }
                code = 1; done = true; break;
            }
            var dl_err: u8[>..] = [];
            if !fs_jit_add_dylib(jlib[..], dl_err) {
                if lease >= 0 { native_leases.push(lease); }
                fatal_err.append("cannot load the package ");
                fatal_err.append(pl_slice(p.name));
                fatal_err.append("'s library: ");
                fatal_err.append(dl_err[..]);
                code = 1; done = true; break;
            }
            if lease >= 0 { klang_sh_host_lock_keep(lease); }
        }
        if !done {
            if !cli_write_diagnostics(cfg, cfg_buf, bag, diag_written) {
                klang_sh_host_jit_clear();
                return 1;
            }
            var jitlib_path: u8[>..] = [];
            fs_jit_lib_path(fs_dir_of(exe), jitlib_path);
            klang_sh_host_jit_prepare(program[..], jitlib_path[..], file, progargs_nul,
                                      if cfg.debug { jit_dbg_fns[..] } else { "" },
                                      if cfg.debug { 1 } else { 0 });
            flush_stdout();
            flush_stderr();
            return SH_CLI_RC_RUN_JIT;
        }
    }

    if fatal_err.len > 0 {
        cli_bag_add_simple(bag, false, fatal_err[..], cfg.jsondiag, cfg.use_color);
        code = 1;
    }
    if !cli_write_diagnostics(cfg, cfg_buf, bag, diag_written) { return 1; }
    flush_stdout();
    flush_stderr();
    code
}

// Entry point called by `src/k_main.c`.
// `args_nul` contains `argv[1..argc)`, each NUL-terminated.
fn sh_cli_main(args_nul: const u8[:]) -> i64 {
    var exe: u8[>..] = [];
    klang_sh_host_exe_path();
    fs_read_host_reply(exe);

    var a_off: i64[>..] = [];
    var a_len: i64[>..] = [];
    var pos:   i64      = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        a_off.push(pos);
        a_len.push(nul - pos);
        pos = nul + 1;
    }

    // Lazy-load optional compiler extensions (e.g. Cordis) only when needed so
    // core CLI invocations (`build`, `run`, `check`, `verify`, `test`, `format`)
    // never dlopen or execute metadata IPCs at startup.
    var ext_verbs_loaded = false;
    var ext_help_loaded = false;
    var ext_verbs_nul:    u8[>..] = [];
    var ext_verbs_nl:     u8[>..] = [];
    var ext_overview:     u8[>..] = [];
    var ext_help_kv:      u8[>..] = [];
    var ext_compile_opts: u8[>..] = [];
    var ext_lsp_usage:    u8[>..] = [];
    var ext_lsp_opts:     u8[>..] = [];
    var all_verbs_nul:    u8[>..] = [];
    all_verbs_nul.append(SH_CLI_VERBS_NUL);
    var all_verbs_nl: u8[>..] = [];
    all_verbs_nl.append(SH_CLI_VERBS_NL);

    var verb:     u8[>..] = [];
    var firstarg: i64     = 0;
    if a_off.len > 0 {
        let a0 = args_nul[a_off[0]..(a_off[0] + a_len[0])];
        if sh_nul_contains(SH_CLI_VERBS_NUL, a0) {
            verb.append(a0);
            firstarg = 1;
        } else if a0.len > 0 && a0[0] != '-' {
            var a0_has_path = false;
            for k in 0..a0.len {
                if a0[k] == '/' || a0[k] == '\\' || a0[k] == '.' { a0_has_path = true; break; }
            }
            if !a0_has_path {
                let _ = lsp_host_ext_call(11, "verbs_nul", "", ext_verbs_nul);
                let _ = lsp_host_ext_call(11, "verbs_nl", "", ext_verbs_nl);
                ext_verbs_loaded = true;
                all_verbs_nul.append(ext_verbs_nul[..]);
                all_verbs_nl.append(ext_verbs_nl[..]);
                if sh_nul_contains(ext_verbs_nul[..], a0) {
                    verb.append(a0);
                    firstarg = 1;
                }
            }
        }
    }

    var use_color = klang_sh_host_stderr_color(0) != 0;
    var wants_json = false;
    var dryrun = false;
    var diagnostics_file: u8[>..] = [];

    var i = firstarg;
    while i < a_off.len {
        let arg = args_nul[a_off[i]..(a_off[i] + a_len[i])];
        if arg == "--" { break; }
        if arg == "--help" || arg == "-h" {
            if !ext_help_loaded {
                let _ = lsp_host_ext_call(11, "overview", "", ext_overview);
                let _ = lsp_host_ext_call(11, "help_kv", "", ext_help_kv);
                let _ = lsp_host_ext_call(11, "compile_opts", "", ext_compile_opts);
                let _ = lsp_host_ext_call(11, "lsp_usage", "", ext_lsp_usage);
                let _ = lsp_host_ext_call(11, "lsp_opts", "", ext_lsp_opts);
                ext_help_loaded = true;
            }
            var h: u8[>..] = [];
            let _ = sh_build_help_text(h, verb[..], ext_overview[..], ext_compile_opts[..],
                                       ext_lsp_usage[..], ext_lsp_opts[..], ext_help_kv[..]);
            write_stdout(h[..]);
            flush_stdout();
            return 0;
        }
        if arg == "--dry-run" { dryrun = true; }
        if sh_takes_value(verb[..], arg) && i + 1 < a_off.len {
            let nxt = args_nul[a_off[i + 1]..(a_off[i + 1] + a_len[i + 1])];
            if nxt != "--" {
                i += 1;
                if arg == "--diagnostics" { wants_json = nxt == "json"; }
                if arg == "--diagnostics-file" {
                    diagnostics_file.clear();
                    diagnostics_file.append(nxt);
                }
            }
        }
        i += 1;
    }

    // Typo suggestion for unknown bare first word.
    if verb.len == 0 && a_off.len > 0 {
        let v = args_nul[a_off[0]..(a_off[0] + a_len[0])];
        if v.len > 0 && v[0] != '-' {
            var has_path_ch = false;
            for k in 0..v.len {
                if v[k] == '/' || v[k] == '\\' || v[k] == '.' { has_path_ch = true; break; }
            }
            if !has_path_ch && stat_kind(v, true) == 0 {
                if kp_has_task(v) {
                    return kp_task_command(exe, args_nul[..]);
                }
                var near: u8[>..] = [];
                var best: i64     = 3;
                var vp:   i64     = 0;
                while vp < all_verbs_nul.len {
                    let ve = sh_find_byte(all_verbs_nul[..], vp, 0);
                    if ve < 0 { break; }
                    let known = all_verbs_nul[vp..ve];
                    let d = sh_command_score(v, known);
                    if d < best { best = d; near.clear(); near.append(known); }
                    vp = ve + 1;
                }
                var m: u8[>..] = "klang: unknown command ";
                m.append(v);
                if near.len > 0 { m.append(": did you mean "); m.append(near[..]); m.push('?'); }
                m.append(" (k help lists the commands)\n");
                write_stderr(m[..]);
                return 1;
            }
        }
    }

    let rest_nul = if firstarg < a_off.len { args_nul[a_off[firstarg]..args_nul.len] } else { "" };

    if verb[..] == "completion" {
        if !ext_verbs_loaded {
            let _ = lsp_host_ext_call(11, "verbs_nul", "", ext_verbs_nul);
            let _ = lsp_host_ext_call(11, "verbs_nl", "", ext_verbs_nl);
            all_verbs_nul.append(ext_verbs_nul[..]);
            all_verbs_nl.append(ext_verbs_nl[..]);
            ext_verbs_loaded = true;
        }
        if !ext_help_loaded {
            let _ = lsp_host_ext_call(11, "overview", "", ext_overview);
            let _ = lsp_host_ext_call(11, "help_kv", "", ext_help_kv);
            let _ = lsp_host_ext_call(11, "compile_opts", "", ext_compile_opts);
            let _ = lsp_host_ext_call(11, "lsp_usage", "", ext_lsp_usage);
            let _ = lsp_host_ext_call(11, "lsp_opts", "", ext_lsp_opts);
            ext_help_loaded = true;
        }
        let shell = if a_off.len > 1 { args_nul[a_off[1]..(a_off[1] + a_len[1])] } else { "" };
        var script: u8[>..] = [];
        let ok = sh_build_completion_script(script, shell, ext_overview[..], ext_compile_opts[..],
                                            ext_lsp_usage[..], ext_lsp_opts[..], all_verbs_nl[..], ext_help_kv[..]);
        if !ok || script.len == 0 || a_off.len > 2 {
            var m: u8[>..] = "k completion takes bash, zsh, fish or powershell";
            if shell.len > 0 { m.append(", not "); m.append(shell); }
            m.push('\n');
            write_stderr(m[..]);
            return 1;
        }
        write_stdout(script[..]);
        flush_stdout();
        return 0;
    }
    if verb[..] == "help" {
        if a_off.len > 2 {
            write_stderr("k help takes at most one topic\n");
            return 1;
        }
        if !ext_verbs_loaded {
            let _ = lsp_host_ext_call(11, "verbs_nul", "", ext_verbs_nul);
            let _ = lsp_host_ext_call(11, "verbs_nl", "", ext_verbs_nl);
            all_verbs_nul.append(ext_verbs_nul[..]);
            all_verbs_nl.append(ext_verbs_nl[..]);
            ext_verbs_loaded = true;
        }
        if !ext_help_loaded {
            let _ = lsp_host_ext_call(11, "overview", "", ext_overview);
            let _ = lsp_host_ext_call(11, "help_kv", "", ext_help_kv);
            let _ = lsp_host_ext_call(11, "compile_opts", "", ext_compile_opts);
            let _ = lsp_host_ext_call(11, "lsp_usage", "", ext_lsp_usage);
            let _ = lsp_host_ext_call(11, "lsp_opts", "", ext_lsp_opts);
            ext_help_loaded = true;
        }
        let topic = if a_off.len > 1 { args_nul[a_off[1]..(a_off[1] + a_len[1])] } else { "" };
        if topic == "--man" {
            var ver: u8[>..] = []; klang_sh_host_version(); fs_read_host_reply(ver);
            var man: u8[>..] = [];
            sh_build_man_page(man, ver[..], ext_overview[..], ext_compile_opts[..],
                              ext_lsp_usage[..], ext_lsp_opts[..], all_verbs_nl[..], ext_help_kv[..]);
            write_stdout(man[..]);
            flush_stdout();
            return 0;
        }
        var help: u8[>..] = [];
        if !sh_build_help_text(help, topic, ext_overview[..], ext_compile_opts[..],
                               ext_lsp_usage[..], ext_lsp_opts[..], ext_help_kv[..]) || help.len == 0 {
            var m: u8[>..] = "no help on ";
            m.append(topic); m.append(": k help lists the commands\n");
            write_stderr(m[..]);
            return 1;
        }
        write_stdout(help[..]);
        flush_stdout();
        return 0;
    }
    if verb[..] == "version" || (verb.len == 0 && a_off.len > 0 && args_nul[a_off[0]..(a_off[0] + a_len[0])] == "--version") {
        if a_off.len != 1 {
            write_stderr("k version takes no arguments\n");
            return 1;
        }
        var ver:  u8[>..] = []; klang_sh_host_version(); fs_read_host_reply(ver);
        var rver: u8[>..] = []; sh_runtime_version(rver);
        var m:    u8[>..] = "k "; m.append(ver[..]); m.append(" (runtime "); m.append(rver[..]); m.append(")\n");
        write_stdout(m[..]);
        flush_stdout();
        return 0;
    }
    if kp_verb(verb, rest_nul) { return kp_command(exe, verb, rest_nul); }
    if verb[..] == "task" { return kp_task_command(exe, rest_nul); }
    if verb[..] == "init" { return sh_run_init_or_new(false, rest_nul); }
    if verb[..] == "new" { return sh_run_init_or_new(true, rest_nul); }
    if verb[..] == "doc" { return klang_sh_run_doc(rest_nul, if use_color { 1 } else { 0 }); }
    if verb[..] == "api" { return sh_run_api(exe[..], rest_nul); }
    if verb[..] == "ide" { return sh_run_ide(exe[..], rest_nul); }
    if verb[..] == "fix" { return sh_run_fix(exe[..], rest_nul); }
    if verb[..] == "mcp" { return sh_run_mcp(exe[..], rest_nul); }
    if verb[..] == "test" { return sh_run_test(exe[..], rest_nul); }
    if verb[..] == "doctor" { return cli_run_doctor(exe[..], rest_nul); }
    if verb[..] == "update" {
        var ver: u8[>..] = []; klang_sh_host_version(); fs_read_host_reply(ver);
        return sh_run_update(exe[..], ver[..], rest_nul);
    }
    if verb[..] == "cache" { return sh_run_cache(rest_nul, use_color); }
    if verb[..] == "lsp" { return cli_run_lsp(exe[..], rest_nul); }
    if verb[..] == "dap" { return sh_run_dap(exe[..], rest_nul); }
    if verb[..] == "format" {
        klang_sh_host_set_binary_stdio();
        return klang_sh_run_format(rest_nul, if use_color { 1 } else { 0 });
    }
    if verb[..] == "symbolize" { return cli_run_symbolize(rest_nul); }
    if verb[..] == "toolchain" { return sh_run_toolchain(rest_nul, use_color); }
    if verb.len > 0 && sh_nul_contains(ext_verbs_nul[..], verb[..]) {
        var va: u8[>..] = [];
        va.append(verb[..]); va.push(0);
        va.append(exe[..]); va.push(0);
        var vrep: u8[>..] = [];
        let vrc = lsp_host_ext_call(12, va[..], rest_nul, vrep);
        if vrc >= 100 { return vrc - 100; }
    }

    // Compile / run / build / check / fetch option parsing.
    var outname:        u8[>..] = [];
    var headername:     u8[>..] = [];
    var debugmapname:   u8[>..] = [];
    var natvisname:     u8[>..] = [];
    var stdlibdir:      u8[>..] = [];
    var shaderfile:     u8[>..] = [];
    var shadersource:   u8[>..] = [];
    var dumpfile:       u8[>..] = [];
    var ccrequest:      u8[>..] = [];
    var target:         u8[>..] = [];
    var cdefines_nul:   u8[>..] = [];
    var progargs_nul:   u8[>..] = [];
    var includes_nul:   u8[>..] = [];
    var embed_dirs_nul: u8[>..] = [];
    var ext_opts_nul:   u8[>..] = [];
    var files_nul:      u8[>..] = [];
    var file_count:     i64     = 0;

    var dump = false; var dumpdocs = false; var tokens = false; var parseonly = false; var specs = false;
    var nocgen = false; var roundtrip = false; var multitest = false;
    var nobce = false; var bcetest = false; var bcelines = false; var norfcheck = false;
    var noelide = false; var norestrict = false; var stacks = false; var stats = false;
    var claims_only: u8[>..] = [];
    var claims_json = false; var claims_fail_ffi = false;
    var verify_solver:     u8[>..] = [];
    var verify_freeze:     u8[>..] = [];
    var verify_chkfrz:     u8[>..] = [];
    var verify_repro:      u8[>..] = [];
    var verify_emit_bmc:   u8[>..] = [];
    var verify_sarif:      u8[>..] = [];
    var verify_cert:       u8[>..] = [];
    var verify_chkcert:    u8[>..] = [];
    var verify_smt2:       u8[>..] = [];
    var verify_dir:        u8[>..] = [];
    var query_sub:         u8[>..] = [];
    var query_tgt:         u8[>..] = [];
    var query_store:       u8[>..] = [];
    var verify_timeout_ms: i64     = 5000;
    var verify_unwind:     i64     = 16;
    var verify_no_cache = false;
    var verify_replay = false;
    var verify_no_mutant = false;
    var verify_bmc_mode = false;
    var verify_cross_chk = false;
    var verify_profile = false;
    var mc_fb_report = false; var mc_fb_json = false;
    var forcejit = false; var standalone = false; var shared = false;
    var native_backend = false;
    var lto = false; var native_cpu = false; var coverage = false;
    var debug = false; var verbose = false;
    var optlevel: i64 = 2;
    var optset = false;
    var split_c:    i64 = 1;
    var build_jobs: i64 = 0;
    var project_test = false; var locked = false;
    var fetch_mode: i64 = if verb[..] == "check" { 2 } else { 0 };
    var offline_requested = false;

    i = firstarg;
    while i < a_off.len {
        let arg = args_nul[a_off[i]..(a_off[i] + a_len[i])];
        if arg == "--" {
            if verb.len > 0 && verb[..] != "run" {
                var m: u8[>..] = "k "; m.append(verb[..]); m.append(" does not take program arguments after --");
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
            var j = i + 1;
            while j < a_off.len {
                progargs_nul.append(args_nul[a_off[j]..(a_off[j] + a_len[j])]);
                progargs_nul.push(0);
                j += 1;
            }
            break;
        }
        if sh_takes_value(verb[..], arg) &&
           (i + 1 >= a_off.len || args_nul[a_off[i + 1]..(a_off[i + 1] + a_len[i + 1])] == "--") {
            var m: u8[>..] = []; m.append(arg); m.append(" requires a value");
            return cli_usage_error(verb[..], wants_json, m[..]);
        }
        if arg == "--dump" { dump = true; }
        else if arg == "--tokens" { tokens = true; }
        else if arg == "--parse" { parseonly = true; }
        else if arg == "--roundtrip" { roundtrip = true; }
        else if arg == "--dump-file" && i + 1 < a_off.len {
            i += 1; dumpfile.clear(); dumpfile.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--specs" { specs = true; }
        else if arg == "--stacks" { stacks = true; }
        else if arg == "--stack-reserve" && i + 1 < a_off.len {
            i += 1;
            let raw = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            let ok, sz = sh_parse_size(raw);
            if !ok || sz < 65536 || sz > 281474976710656 {
                var m: u8[>..] = "--stack-reserve takes a size from 64 KB to 256 TB (2^48, k_spec.md 10.4), with an optional K, M, G or T suffix: ";
                m.append(raw); m.push('\n');
                write_stderr(m[..]);
                return 1;
            }
            cdefines_nul.append("K_STACK_RESERVE=");
            sh_append_u64(cdefines_nul, sz);
            cdefines_nul.append("ull\0");
        }
        else if arg == "--check" { nocgen = true; }
        else if arg == "--diagnostics" && i + 1 < a_off.len {
            i += 1;
            let how = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            if how != "json" && how != "text" {
                var m: u8[>..] = "--diagnostics takes json or text, not "; m.append(how);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
        }
        else if arg == "--diagnostics-file" && i + 1 < a_off.len { i += 1; }
        else if arg == "--no-bce" { nobce = true; }
        else if arg == "--bce-test" { bcetest = true; }
        else if arg == "--bce-lines" { bcelines = true; }
        else if arg == "--unsafe-no-rf-check" { norfcheck = true; }
        else if arg == "--no-copy-elision" { noelide = true; }
        else if arg == "--no-restrict" { norestrict = true; }
        else if arg == "--native-fallback-report" { mc_fb_report = true; }
        else if arg == "--native-fallback-report=json" { mc_fb_report = true; mc_fb_json = true; }
        else if arg == "--only" && i + 1 < a_off.len {
            i += 1; claims_only.clear(); claims_only.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--json" && (verb[..] == "claims" || verb[..] == "verify" || verb[..] == "query") { claims_json = true; }
        else if arg == "--store" && verb[..] == "query" && i + 1 < a_off.len {
            i += 1; query_store.clear(); query_store.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--fail-on-assumed-ffi" && verb[..] == "claims" { claims_fail_ffi = true; }
        else if arg == "--solver" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_solver.clear(); verify_solver.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--freeze" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_freeze.clear(); verify_freeze.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--check-freeze" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_chkfrz.clear(); verify_chkfrz.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--emit-repro" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_repro.clear(); verify_repro.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--emit-bmc" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_emit_bmc.clear(); verify_emit_bmc.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--sarif" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_sarif.clear(); verify_sarif.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--proof-cert" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_cert.clear(); verify_cert.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--verify-cert" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_chkcert.clear(); verify_chkcert.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--emit-smt2" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_smt2.clear(); verify_smt2.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--dir" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1; verify_dir.clear(); verify_dir.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--bmc" && verb[..] == "verify" { verify_bmc_mode = true; }
        else if arg == "--cross-check" && verb[..] == "verify" { verify_cross_chk = true; }
        else if arg == "--profile" && verb[..] == "verify" { verify_profile = true; }
        else if arg == "--unwind" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1;
            let raw = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            let ok_u, uv = sh_parse_u64_dec(raw);
            if !ok_u || uv == 0 || uv > 10000 {
                var m: u8[>..] = "--unwind takes iterations in 1..10000, not "; m.append(raw);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
            verify_unwind = uv as i64;
        }
        else if arg == "--no-cache" && verb[..] == "verify" { verify_no_cache = true; }
        else if arg == "--replay" && verb[..] == "verify" { verify_replay = true; }
        else if arg == "--no-mutant-check" && verb[..] == "verify" { verify_no_mutant = true; }
        else if arg == "--timeout" && verb[..] == "verify" && i + 1 < a_off.len {
            i += 1;
            let raw = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            let ok_t, tv = sh_parse_u64_dec(raw);
            if !ok_t || tv == 0 || tv > 600000 {
                var m: u8[>..] = "--timeout takes milliseconds in 1..600000, not "; m.append(raw);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
            verify_timeout_ms = tv as i64;
        }
        else if arg == "--jit" { forcejit = true; }
        else if arg == "--standalone" { standalone = true; }
        else if sh_starts_with(arg, "--split-c=") {
            let raw = arg[10..arg.len];
            let ok_sc, scv = sh_parse_u64_dec(raw);
            if !ok_sc || !cg_split_c_valid(scv as i64) {
                var m: u8[>..] = "--split-c takes a shard count in 1..64, not "; m.append(raw);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
            split_c = scv as i64;
        }
        else if arg == "--split-c" && i + 1 < a_off.len {
            i += 1;
            let raw = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            let ok_sc, scv = sh_parse_u64_dec(raw);
            if !ok_sc || !cg_split_c_valid(scv as i64) {
                var m: u8[>..] = "--split-c takes a shard count in 1..64, not "; m.append(raw);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
            split_c = scv as i64;
        }
        else if (arg == "-j" || arg == "--jobs") && i + 1 < a_off.len {
            i += 1;
            let raw = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            if sh_bytes_eq(raw, "auto") {
                build_jobs = 0;
            } else {
                let ok_j, jv = sh_parse_u64_dec(raw);
                if !ok_j || !cg_split_c_valid(jv as i64) {
                    var m: u8[>..] = "--jobs takes 'auto' or an integer in 1..64, not "; m.append(raw);
                    return cli_usage_error(verb[..], wants_json, m[..]);
                }
                build_jobs = jv as i64;
            }
        }
        else if sh_starts_with(arg, "--jobs=") {
            let raw = arg[7..arg.len];
            if sh_bytes_eq(raw, "auto") {
                build_jobs = 0;
            } else {
                let ok_j, jv = sh_parse_u64_dec(raw);
                if !ok_j || !cg_split_c_valid(jv as i64) {
                    var m: u8[>..] = "--jobs takes 'auto' or an integer in 1..64, not "; m.append(raw);
                    return cli_usage_error(verb[..], wants_json, m[..]);
                }
                build_jobs = jv as i64;
            }
        }
        else if sh_starts_with(arg, "--backend=") {
            let be = arg[10..arg.len];
            if be == "native" { native_backend = true; }
            else if be == "c" { native_backend = false; }
            else {
                var m: u8[>..] = "--backend takes native or c, not "; m.append(be);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
        }
        else if arg == "--backend" && i + 1 < a_off.len {
            i += 1;
            let be = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            if be == "native" { native_backend = true; }
            else if be == "c" { native_backend = false; }
            else {
                var m: u8[>..] = "--backend takes native or c, not "; m.append(be);
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
        }
        else if arg == "--shared" { shared = true; }
        else if arg == "--multi-test" { multitest = true; }
        else if arg == "--gen-runtime-header" {
            if dryrun { return cli_usage_error(verb[..], wants_json, "--dry-run cannot generate the runtime header"); }
            var msg: u8[>..] = [];
            var err: u8[>..] = [];
            if !sh_gen_runtime_header(exe[..], msg, err) {
                sh_print_diag(err[..], use_color);
                return 1;
            }
            write_stdout(msg[..]);
            flush_stdout();
            return 0;
        }
        else if arg == "--emit-runtime" && i + 1 < a_off.len {
            if dryrun { return cli_usage_error(verb[..], wants_json, "--dry-run cannot write the runtime source"); }
            i += 1;
            let path = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            var src: u8[>..] = [];
            sh_runtime_object_source(src);
            if !write_file(path, src[..]) {
                var m: u8[>..] = "cannot write output file: "; m.append(path); m.push('\n');
                write_stderr(m[..]);
                return 1;
            }
            var m: u8[>..] = "wrote "; m.append(path); m.append(" (");
            sh_append_i64(m, src.len); m.append(" bytes)\n");
            write_stdout(m[..]);
            flush_stdout();
            return 0;
        }
        else if arg == "--compile-shader" && i + 1 < a_off.len {
            i += 1; shaderfile.clear(); shaderfile.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--shader-source" && i + 1 < a_off.len {
            i += 1; shadersource.clear(); shadersource.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg.len > 7 && sh_starts_with(arg, "--") && sh_ends_with(arg, "-link") && i + 1 < a_off.len {
            i += 1;
            let style = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            var lp:  u8[>..] = [];
            var err: u8[>..] = [];
            if !sh_builtin_link_file(arg[2..(arg.len - 5)], style, fs_dir_of(exe[..]), lp, err) {
                sh_print_diag(err[..], use_color);
                return 1;
            }
            lp.push('\n');
            write_stdout(lp[..]);
            flush_stdout();
            return 0;
        }
        else if arg == "-O0" { optlevel = 0; optset = true; }
        else if arg == "-O1" { optlevel = 1; optset = true; }
        else if arg == "-O2" { optlevel = 2; optset = true; }
        else if arg == "-O3" { optlevel = 3; optset = true; }
        else if arg == "--lto" { lto = true; }
        else if arg == "--cpu=native" { native_cpu = true; }
        else if arg == "-o" && i + 1 < a_off.len {
            i += 1; outname.clear(); outname.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--header" && i + 1 < a_off.len {
            i += 1; headername.clear(); headername.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--debug-map" && i + 1 < a_off.len {
            i += 1; debugmapname.clear(); debugmapname.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--natvis" && i + 1 < a_off.len {
            i += 1; natvisname.clear(); natvisname.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--include" && i + 1 < a_off.len {
            i += 1; includes_nul.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]); includes_nul.push(0);
        }
        else if arg == "--stdlib" && i + 1 < a_off.len {
            i += 1; stdlibdir.clear(); stdlibdir.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--cc" && i + 1 < a_off.len {
            i += 1; ccrequest.clear(); ccrequest.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if arg == "--target" && i + 1 < a_off.len {
            i += 1; target.clear(); target.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        }
        else if sh_starts_with(arg, "--target=") {
            target.clear(); target.append(arg[9..]);
        }
        else if arg == "--embed" && i + 1 < a_off.len {
            i += 1; embed_dirs_nul.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]); embed_dirs_nul.push(0);
        }
        else if sh_starts_with(arg, "--embed=") {
            embed_dirs_nul.append(arg[8..]); embed_dirs_nul.push(0);
        }
        else if arg == "--debug" { debug = true; cdefines_nul.append("K_DEBUG=1\0"); }
        else if arg == "--coverage" { coverage = true; }
        else if arg == "-v" { verbose = true; }
        else if arg == "--stats" { stats = true; }
        else if arg == "--color" && i + 1 < a_off.len {
            i += 1;
            let when = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            if when != "auto" && when != "always" && when != "never" {
                var m: u8[>..] = "--color takes auto, always or never, not ";
                m.append(when); m.push('\n');
                write_stderr(m[..]);
                return 1;
            }
            use_color = if when == "always" { klang_sh_host_stderr_color(1) != 0 }
                        else if when == "auto" { klang_sh_host_stderr_color(0) != 0 }
                        else { false };
        }
        else if arg == "--dry-run" { /* already handled */ }
        else if arg == "--project-test" { project_test = true; }
        else if arg == "--locked" { locked = true; }
        else if arg == "--update" { if !offline_requested { fetch_mode = 1; } }
        else if arg == "--offline" { offline_requested = true; fetch_mode = 2; }
        else if arg == "--dump-docs" { dumpdocs = true; }
        else if arg == "-D" && i + 1 < a_off.len {
            i += 1; cdefines_nul.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]); cdefines_nul.push(0);
        }
        else if arg.len > 2 && arg[0] == '-' && arg[1] == 'D' {
            cdefines_nul.append(arg[2..arg.len]); cdefines_nul.push(0);
        }
        else if arg.len > 0 && arg[0] == '-' {
            let has_next = i + 1 < a_off.len;
            var amode: u8[>..] = "compile\0";
            amode.push(if has_next { '1' } else { '0' });
            var bargs: u8[>..] = [];
            bargs.append(arg); bargs.push(0);
            if has_next {
                bargs.append(args_nul[a_off[i + 1]..(a_off[i + 1] + a_len[i + 1])]);
                bargs.push(0);
            }
            var erep: u8[>..] = [];
            let prc = lsp_host_ext_call(16, amode[..], bargs[..], erep);
            if prc == 1 {
                ext_opts_nul.append(erep[..]);
            } else if prc == 2 && has_next {
                ext_opts_nul.append(erep[..]);
                i += 1;
            } else {
                var m: u8[>..] = "unknown option: "; m.append(arg); m.append(" (k --help lists them)");
                return cli_usage_error(verb[..], wants_json, m[..]);
            }
        }
        else {
            if verb[..] == "query" && query_sub.len == 0 {
                query_sub.append(arg);
            } else if verb[..] == "query" && query_tgt.len == 0 &&
                      (query_sub[..] == "def" || query_sub[..] == "callers" ||
                       query_sub[..] == "callees" || query_sub[..] == "impact" ||
                       query_sub[..] == "caps") {
                          query_tgt.append(arg);
                      } else {
                          files_nul.append(arg); files_nul.push(0);
                          file_count += 1;
                      }
        }
        i += 1;
    }

    if dryrun && verb[..] != "build" {
        return cli_usage_error(verb[..], wants_json, "--dry-run is an option of k build");
    }
    if dryrun && (fetch_mode == 1 || dumpfile.len > 0 || headername.len > 0 ||
                  debugmapname.len > 0 || natvisname.len > 0 || diagnostics_file.len > 0) {
        return cli_usage_error(verb[..], wants_json, "--dry-run cannot refresh packages or write requested output files");
    }
    if dryrun { fetch_mode = 2; }
    if diagnostics_file.len > 0 && (!wants_json || multitest) {
        return cli_usage_error(verb[..], wants_json, "--diagnostics-file requires --diagnostics json and a single input");
    }
    if wants_json && diagnostics_file.len == 0 && (tokens || dump || dumpdocs || specs || multitest) {
        return cli_usage_error(verb[..], wants_json, "text output in JSON diagnostics mode requires --diagnostics-file");
    }
    if (debug || coverage) && !optset { optlevel = 0; }
    if verbose || dryrun { klang_sh_host_progress_plain(); }
    let wasi = target[..] == "wasm32-wasip1" || target[..] == "wasm32-wasi";
    let ape = target[..] == "ape" || target[..] == "cosmopolitan";
    let nat_tgt_mac = target[..] == "arm64-apple-darwin" || target[..] == "aarch64-apple-darwin" || target[..] == "arm64-macos";
    let nat_tgt_lin = target[..] == "x86_64-unknown-linux-gnu" || target[..] == "x86_64-linux" || target[..] == "amd64-linux";
    let nat_tgt_lin_a64 = target[..] == "aarch64-unknown-linux-gnu" || target[..] == "aarch64-linux" || target[..] == "arm64-linux" || target[..] == "linux-arm64";
    let nat_tgt_win = target[..] == "x86_64-pc-windows-msvc" || target[..] == "x86_64-windows" || target[..] == "amd64-windows";
    let nat_tgt_explicit = nat_tgt_mac || nat_tgt_lin || nat_tgt_lin_a64 || nat_tgt_win;
    if target.len > 0 &&
       ((verb[..] != "build" && !(verb.len == 0 && outname.len > 0)) || (!wasi && !ape && target[..] != "native" && !(native_backend && nat_tgt_explicit))) {
        return cli_usage_error(verb[..], wants_json, "k build (or k -o) supports --target native, wasm32-wasip1, ape, or (with --backend=native) arm64-apple-darwin / aarch64-unknown-linux-gnu / x86_64-unknown-linux-gnu / x86_64-pc-windows-msvc");
    }
    if embed_dirs_nul.len > 0 && (verb[..] != "build" && !(verb.len == 0 && outname.len > 0)) {
        return cli_usage_error(verb[..], wants_json, "--embed is an option of k build (or k -o)");
    }
    if embed_dirs_nul.len > 0 && shared {
        return cli_usage_error(verb[..], wants_json, "--embed cannot be combined with --shared");
    }
    if wasi && (shared || forcejit || norfcheck) {
        return cli_usage_error(verb[..], wants_json, "the WASI target requires an executable with safe reference checks");
    }
    if ape && (shared || forcejit || coverage || native_cpu || lto) {
        return cli_usage_error(verb[..], wants_json, "--shared, --lto, --cpu=native and --coverage are not supported for the APE target");
    }
    if shared && verb[..] != "build" {
        return cli_usage_error(verb[..], wants_json, "--shared is an option of k build");
    }
    if (lto || native_cpu || coverage) && verb[..] != "build" {
        return cli_usage_error(verb[..], wants_json, "--lto, --cpu=native and --coverage are options of k build");
    }
    if wasi && (lto || native_cpu || coverage) {
        return cli_usage_error(verb[..], wants_json, "--lto, --cpu=native and --coverage are not supported for the WASI target");
    }

    if locked && fetch_mode == 1 { return cli_usage_error(verb, wants_json, "cannot combine --locked and --update"); }
    if file_count == 0 && (verb[..] == "run" || verb[..] == "build" || verb[..] == "check" || verb[..] == "fetch") {
        var project = str("");
        if kp_discover(".", project) {
            var meta = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = []; var err = str("");
            if !kp_read(project, meta, deps, members, err) { return kp_error(err); }
            let entry = if meta.entry.len > 0 { str(meta.entry) } else { str("main.k") };
            let file = kp_join(project, entry);
            files_nul.append(file); files_nul.push(0); file_count = 1;
            if verb[..] == "build" && outname.len == 0 && meta.output.len > 0 {
                let module = str(meta.name, ".k");
                if !shared && entry[..] == module[..] && meta.output[..] == "build" {
                    var src = str("");
                    if read_file(file, src) && starts_with(src, "namespace ") {
                        if !kp_publish(exe, project, meta, dryrun, err, true, locked) { return kp_error(err); }
                        return 0;
                    }
                }
                let dir = kp_join(project, meta.output);
                if !dryrun && !fs_make_dirs(dir) { return kp_error("cannot create build output directory"); }
                format(outname, dir, "/", fs_path_stem(entry));
            }
        }
    }
    var buildopts = ShBuildOpts {};
    var build_exe: u8[>..] = [];
    if verb[..] == "run" {
        if outname.len > 0 { return cli_usage_error(verb[..], wants_json, "k run takes no -o: it compiles and runs in this process"); }
        forcejit = true;
    } else if verb[..] == "check" {
        if tokens || parseonly || dumpdocs || outname.len > 0 || headername.len > 0 || dumpfile.len > 0 ||
           debugmapname.len > 0 || natvisname.len > 0 || forcejit {
            return cli_usage_error(verb[..], wants_json, "k check requires typechecking and does not write files; see k help internals");
        }
        nocgen = true;
    } else if verb[..] == "claims" {
        if tokens || parseonly || dumpdocs || outname.len > 0 || headername.len > 0 || dumpfile.len > 0 ||
           debugmapname.len > 0 || natvisname.len > 0 || forcejit || nobce {
            return cli_usage_error(verb[..], wants_json, "k claims runs typechecking and BCE and does not write files");
        }
        nocgen = true;
    } else if verb[..] == "verify" {
        if tokens || parseonly || dumpdocs || outname.len > 0 || headername.len > 0 || dumpfile.len > 0 ||
           debugmapname.len > 0 || natvisname.len > 0 || forcejit || nobce {
            return cli_usage_error(verb[..], wants_json, "k verify runs modular BCE and SMT verification and does not write files");
        }
        if !optset { optlevel = 0; }
        nocgen = true;
    } else if verb[..] == "query" {
        if query_sub.len == 0 {
            return cli_usage_error(verb[..], wants_json, "usage: k query <list|def|callers|callees|impact|store-sync|store-diff> [target] <file.k> [--json]");
        }
        if !optset { optlevel = 0; }
        nocgen = true;
        nobce = true;
    } else if verb[..] == "fetch" {
        parseonly = true;
    } else if verb[..] == "build" {
        if nocgen || tokens || parseonly || dump || dumpdocs || forcejit {
            return cli_usage_error(verb[..], wants_json, "k build requires native code generation; use k check or see k help internals");
        }
        if multitest || (headername.len > 0 && !shared) {
            return cli_usage_error(verb[..], wants_json, "k build takes one program, and --header only with --shared");
        }
        if shared || wasi || ape { standalone = true; }
        var rt_env: u8[>..] = [];
        let inst_rt = !wasi && !ape && env("K_INSTRUMENT_RUNTIME_DIR", rt_env) && rt_env.len > 0;
        buildopts = ShBuildOpts {
            debug:   debug, verbose: verbose, dryrun: dryrun, standalone: standalone,
            shared:  shared, offline: fetch_mode == 2, wasi: wasi, ape: ape, opt_level: optlevel,
            lto:     lto, native_cpu: native_cpu, coverage: coverage, instrument_runtime: inst_rt,
            split_c: split_c, jobs: build_jobs,
        };
        build_exe.append(outname[..]);
        outname.clear();
    }

    if verb[..] == "verify" && verify_dir.len > 0 {
        var dir_err: u8[>..] = [];
        if !fs_collect_k_files(verify_dir[..], false, files_nul, dir_err) {
            if dir_err.len > 0 { write_stderr(dir_err[..]); write_stderr("\n"); }
            else { write_stderr("k verify --dir: failed to scan directory\n"); }
            return 1;
        }
        var dp: i64 = 0;
        while dp < files_nul.len {
            let de = sh_find_byte(files_nul[..], dp, 0);
            if de < 0 { break; }
            file_count += 1;
            dp = de + 1;
        }
        if file_count == 0 {
            write_stderr("k verify --dir: no .k files found\n");
            return 1;
        }
    }
    if file_count > 1 && !multitest && !(verb[..] == "verify" && verify_dir.len > 0) {
        return cli_usage_error(verb[..], wants_json, "multiple input files given");
    }
    if shaderfile.len > 0 {
        if ext_opts_nul.len > 0 {
            var sa: u8[>..] = [];
            sa.append(verb[..]); sa.push(0);
            sa.append("1\0");
            sa.append(exe[..]); sa.push(0);
            var srep: u8[>..] = [];
            let src = lsp_host_ext_call(13, sa[..], ext_opts_nul[..], srep);
            if src == 1 { let _ = lsp_host_ext_call(15, "", "", srep); }
            else if src == -1 { return cli_usage_error(verb[..], wants_json, srep[..]); }
            else if src == -2 {
                var bag = CliDiagBag {};
                cli_bag_add_ext_err(bag, srep[..], wants_json, use_color);
                if wants_json {
                    var js: u8[>..] = [];
                    cli_render_json_diags(bag, js);
                    write_stdout(js[..]); flush_stdout();
                }
                return 1;
            }
        }
        var sout: u8[>..] = [];
        var serr: u8[>..] = [];
        if !sh_dump_shader(shaderfile[..], shadersource[..], sout, serr) {
            sh_print_diag(serr[..], use_color);
            return 1;
        }
        write_stdout(sout[..]);
        flush_stdout();
        return 0;
    }
    if file_count == 0 {
        if wants_json { return cli_usage_error(verb[..], true, "no input file given"); }
        if !ext_help_loaded {
            let _ = lsp_host_ext_call(11, "overview", "", ext_overview);
            let _ = lsp_host_ext_call(11, "help_kv", "", ext_help_kv);
            let _ = lsp_host_ext_call(11, "compile_opts", "", ext_compile_opts);
            let _ = lsp_host_ext_call(11, "lsp_usage", "", ext_lsp_usage);
            let _ = lsp_host_ext_call(11, "lsp_opts", "", ext_lsp_opts);
            ext_help_loaded = true;
        }
        var help: u8[>..] = [];
        let _ = sh_build_help_text(help, verb[..], ext_overview[..], ext_compile_opts[..],
                                   ext_lsp_usage[..], ext_lsp_opts[..], ext_help_kv[..]);
        let cut = sh_find_sub(help[..], 0, "\n\n");
        var m: u8[>..] = [];
        if cut >= 0 { m.append(help[0..(cut + 1)]); } else { m.append(help[..]); }
        m.push('\n');
        if verb.len == 0 {
            m.append("k --help lists the commands and common options.\n");
        } else {
            m.append("k "); m.append(verb[..]); m.append(" --help lists its options.\n");
        }
        write_stderr(m[..]);
        return 1;
    }

    var native_target: u8 = MC_TGT_MACOS_ARM64;
    {
        var hos: u8[>..] = [];
        var har: u8[>..] = [];
        let ok_h = host_os(hos) && host_arch(har);
        let is_arm64 = ok_h && (sh_bytes_eq(har[..], "arm64") || sh_bytes_eq(har[..], "aarch64"));
        let is_x64 = ok_h && (sh_bytes_eq(har[..], "x86_64") || sh_bytes_eq(har[..], "amd64"));
        var host_supported = false;
        if ok_h && sh_bytes_eq(hos[..], "darwin") && is_arm64 {
            native_target = MC_TGT_MACOS_ARM64; host_supported = true;
        } else if ok_h && sh_bytes_eq(hos[..], "linux") && is_arm64 {
            native_target = MC_TGT_LINUX_ARM64; host_supported = true;
        } else if ok_h && sh_bytes_eq(hos[..], "linux") && is_x64 {
            native_target = MC_TGT_LINUX_X64; host_supported = true;
        } else if ok_h && sh_bytes_eq(hos[..], "windows") && is_x64 {
            native_target = MC_TGT_WINDOWS_X64; host_supported = true;
        }
        if nat_tgt_mac { native_target = MC_TGT_MACOS_ARM64; host_supported = true; }
        else if nat_tgt_lin { native_target = MC_TGT_LINUX_X64; host_supported = true; }
        else if nat_tgt_lin_a64 { native_target = MC_TGT_LINUX_ARM64; host_supported = true; }
        else if nat_tgt_win { native_target = MC_TGT_WINDOWS_X64; host_supported = true; }
        if native_backend {
            if !host_supported {
                return cli_usage_error(verb[..], wants_json,
                                       "--backend=native supports arm64-apple-darwin, aarch64-unknown-linux-gnu, x86_64-unknown-linux-gnu, and x86_64-pc-windows-msvc");
            }
            if wasi || ape || shared || headername.len > 0 || embed_dirs_nul.len > 0 {
                return cli_usage_error(verb[..], wants_json,
                                       "--backend=native cannot be combined with --target=wasi, --target=ape, --embed, --shared, or --header yet");
            }
        }
    }
    let jit = verb[..] != "build" && !native_backend && (forcejit || outname.len == 0);
    if headername.len > 0 && (jit || multitest) {
        write_stderr("--header requires C output for a single input file\n");
        return 1;
    }
    if split_c > 1 && (jit || multitest || native_backend) {
        return cli_usage_error(verb[..], wants_json, "--split-c requires C output (-o out.c) or k build for a single input file");
    }
    let library = headername.len > 0 || shared;
    if multitest && (tokens || dumpfile.len > 0 || progargs_nul.len > 0 ||
                     (outname.len > 0 && sh_find_byte(outname[..], 0, '%') < 0) ||
                     (jit && !nocgen && !parseonly && !dump)) {
        write_stderr("--multi-test runs no programs and writes no dump files: it takes --check, --parse, --dump or an -o with a %, and no --tokens, --dump-file, --jit or program arguments\n");
        return 1;
    }

    var cfg_buf: u8[>..] = [];
    var cfg = CliConfig {
        verify_timeout_ms: verify_timeout_ms,
        verify_unwind:     verify_unwind,
        verify_no_cache:   verify_no_cache, verify_replay: verify_replay, verify_no_mutant: verify_no_mutant,
        verify_bmc_mode:   verify_bmc_mode,
        verify_cross_chk:  verify_cross_chk,
        verify_profile:    verify_profile,
        dump:              dump, dumpdocs: dumpdocs, tokens: tokens, parseonly: parseonly, specs: specs,
        nocgen:            nocgen, roundtrip: roundtrip, multitest: multitest,
        nobce:             nobce, bcetest: bcetest, bcelines: bcelines, norfcheck: norfcheck,
        noelide:           noelide, norestrict: norestrict, stacks: stacks, stats: stats,
        claims_mode:       verb[..] == "claims", claims_json: claims_json, claims_fail_ffi: claims_fail_ffi,
        verify_mode:       verb[..] == "verify",
        query_mode:        verb[..] == "query",
        mc_fb_report:      mc_fb_report, mc_fb_json: mc_fb_json,
        jit:               jit, standalone: standalone, shared: shared, library: library,
        wasi:              wasi, ape: ape, lto: lto, native_cpu: native_cpu, coverage: coverage,
        native_backend:    native_backend,
        native_target:     native_target,
        debug:             debug, verbose: verbose, dryrun: dryrun, jsondiag: wants_json,
        use_color:         use_color, msgs_to_stderr: jit || wants_json,
        optlevel:          optlevel, fetch_mode: fetch_mode, locked: locked, project_test: project_test,
        split_c:           split_c, buildopts: buildopts,
    };
    cfg.exe_o = cfg_buf.len; cfg.exe_l = exe.len; cfg_buf.append(exe[..]);
    cfg.verb_o = cfg_buf.len; cfg.verb_l = verb.len; cfg_buf.append(verb[..]);
    cfg.outname_o = cfg_buf.len; cfg.outname_l = outname.len; cfg_buf.append(outname[..]);
    cfg.header_o = cfg_buf.len; cfg.header_l = headername.len; cfg_buf.append(headername[..]);
    cfg.dmap_o = cfg_buf.len; cfg.dmap_l = debugmapname.len; cfg_buf.append(debugmapname[..]);
    cfg.natvis_o = cfg_buf.len; cfg.natvis_l = natvisname.len; cfg_buf.append(natvisname[..]);
    cfg.stdlib_o = cfg_buf.len; cfg.stdlib_l = stdlibdir.len; cfg_buf.append(stdlibdir[..]);
    cfg.dumpfile_o = cfg_buf.len; cfg.dumpfile_l = dumpfile.len; cfg_buf.append(dumpfile[..]);
    cfg.diagfile_o = cfg_buf.len; cfg.diagfile_l = diagnostics_file.len; cfg_buf.append(diagnostics_file[..]);
    cfg.ccreq_o = cfg_buf.len; cfg.ccreq_l = ccrequest.len; cfg_buf.append(ccrequest[..]);
    cfg.build_exe_o = cfg_buf.len; cfg.build_exe_l = build_exe.len; cfg_buf.append(build_exe[..]);
    cfg.cdefines_o = cfg_buf.len; cfg.cdefines_l = cdefines_nul.len; cfg_buf.append(cdefines_nul[..]);
    cfg.includes_o = cfg_buf.len; cfg.includes_l = includes_nul.len; cfg_buf.append(includes_nul[..]);
    cfg.embed_dirs_o = cfg_buf.len; cfg.embed_dirs_l = embed_dirs_nul.len; cfg_buf.append(embed_dirs_nul[..]);
    cfg.progargs_o = cfg_buf.len; cfg.progargs_l = progargs_nul.len; cfg_buf.append(progargs_nul[..]);
    cfg.ext_opts_o = cfg_buf.len; cfg.ext_opts_l = ext_opts_nul.len; cfg_buf.append(ext_opts_nul[..]);
    cfg.claims_only_o = cfg_buf.len; cfg.claims_only_l = claims_only.len; cfg_buf.append(claims_only[..]);
    cfg.verify_solver_o = cfg_buf.len; cfg.verify_solver_l = verify_solver.len; cfg_buf.append(verify_solver[..]);
    cfg.verify_freeze_o = cfg_buf.len; cfg.verify_freeze_l = verify_freeze.len; cfg_buf.append(verify_freeze[..]);
    cfg.verify_chkfrz_o = cfg_buf.len; cfg.verify_chkfrz_l = verify_chkfrz.len; cfg_buf.append(verify_chkfrz[..]);
    cfg.verify_repro_o = cfg_buf.len; cfg.verify_repro_l = verify_repro.len; cfg_buf.append(verify_repro[..]);
    cfg.verify_bmc_o = cfg_buf.len; cfg.verify_bmc_l = verify_emit_bmc.len; cfg_buf.append(verify_emit_bmc[..]);
    cfg.verify_sarif_o = cfg_buf.len; cfg.verify_sarif_l = verify_sarif.len; cfg_buf.append(verify_sarif[..]);
    cfg.verify_cert_o = cfg_buf.len; cfg.verify_cert_l = verify_cert.len; cfg_buf.append(verify_cert[..]);
    cfg.verify_chkcert_o = cfg_buf.len; cfg.verify_chkcert_l = verify_chkcert.len; cfg_buf.append(verify_chkcert[..]);
    cfg.verify_smt2_o = cfg_buf.len; cfg.verify_smt2_l = verify_smt2.len; cfg_buf.append(verify_smt2[..]);
    cfg.query_sub_o = cfg_buf.len; cfg.query_sub_l = query_sub.len; cfg_buf.append(query_sub[..]);
    cfg.query_tgt_o = cfg_buf.len; cfg.query_tgt_l = query_tgt.len; cfg_buf.append(query_tgt[..]);
    cfg.query_store_o = cfg_buf.len; cfg.query_store_l = query_store.len; cfg_buf.append(query_store[..]);

    var tclooked = false;
    var havetc = false;
    var tc = ShTc {};
    var tc_pack: u8[>..] = [];
    var tcwhy:   u8[>..] = [];

    if verb[..] == "verify" && verify_dir.len > 0 {
        var any_fail = false;
        var vp: i64 = 0;
        while vp < files_nul.len {
            let ve = sh_find_byte(files_nul[..], vp, 0);
            if ve < 0 { break; }
            let vf = files_nul[vp..ve];
            vp = ve + 1;
            let rc = cli_run_one(vf, cfg, cfg_buf[..], tclooked, havetc, tc, tc_pack, tcwhy);
            if rc != 0 { any_fail = true; }
        }
        return if any_fail { 1 } else { 0 };
    }
    if !multitest {
        let f_end = sh_find_byte(files_nul[..], 0, 0);
        return cli_run_one(files_nul[0..f_end], cfg, cfg_buf[..], tclooked, havetc, tc, tc_pack, tcwhy);
    }

    var fp: i64 = 0;
    while fp < files_nul.len {
        let fe = sh_find_byte(files_nul[..], fp, 0);
        if fe < 0 { break; }
        let f = files_nul[fp..fe];
        fp = fe + 1;
        let rc = cli_run_one(f, cfg, cfg_buf[..], tclooked, havetc, tc, tc_pack, tcwhy);
        var mark: u8[>..] = "\n==== k --multi-test: exit ";
        sh_append_i64(mark, rc);
        mark.push(' ');
        mark.append(f);
        mark.push('\n');
        flush_stdout();
        write_stdout(mark[..]);
        flush_stdout();
        flush_stderr();
        write_stderr(mark[..]);
        flush_stderr();
    }
    0
}
