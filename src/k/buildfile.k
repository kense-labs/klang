// Pure-K buildfile parser, K_HOME/config loader, and package sidecar loader
// (replaces src/buildfile.h and src/packages.h:LoadSidecar).

import os;
import .strutil;
import .fsutil;
import .cli_diag;
import .packages;
import .compiler.token;
import .compiler.lexer;

fn sh_bf_err(src: const u8[:], pos: i64, msg: const u8[:], err: u8[>..]&) {
    err.clear();
    if pos < g_toks.len {
        let tk = g_toks[pos];
        if tk.kind == TK_ERROR {
            let le = g_lex_errs[tk.aux as i64];
            let lcol: i64 = if le.caret >= le.line_off { ((le.caret - le.line_off) as i64) + 1 } else { 1 };
            sh_append_i64(err, le.line); err.push(0);
            sh_append_i64(err, lcol); err.push(0);
            sh_append_i64(err, le.line); err.push(0);
            sh_append_i64(err, lcol + 1); err.push(0);
            err.append(g_lex_strs[le.msg_off..(le.msg_off + le.msg_len)]); err.push(0);
            return;
        }
        let col = (tk.off - tk.line_off) + 1;
        let raw = lex_tok_raw(src, tk);
        var has_nl = false;
        var k: i64 = 0;
        while k < raw.len {
            if raw[k] == '\n' { has_nl = true; break; }
            k += 1;
        }
        let elen = if !has_nl && raw.len > 0 { raw.len } else { 1 };
        sh_append_i64(err, tk.line); err.push(0);
        sh_append_i64(err, col); err.push(0);
        sh_append_i64(err, tk.line); err.push(0);
        sh_append_i64(err, col + elen); err.push(0);
        err.append(msg); err.push(0);
        return;
    }
    err.push('1'); err.push(0);
    err.push('0'); err.push(0);
    err.push('0'); err.push(0);
    err.push('0'); err.push(0);
    err.append(msg); err.push(0);
}

recursive fn sh_bf_parse_val(src: const u8[:], pos: i64&, out: u8[>..]&, err: u8[>..]&, depth: i32 = 0) -> bool {
    if depth > 64 {
        sh_bf_err(src, pos, "list nesting depth exceeds limit", err);
        return false;
    }
    if pos >= g_toks.len || g_toks[pos].kind == TK_ERROR {
        sh_bf_err(src, pos, "expected a string, an integer, true, false or a [list]", err);
        return false;
    }
    let tk = g_toks[pos];
    if tk.kind == TK_STRLIT {
        out.push('S');
        out.append(lex_tok_str_val(src, tk));
        out.push(0);
        pos += 1;
        return true;
    }
    if tk.kind == TK_INTLIT {
        out.push('I');
        sh_append_i64(out, g_lex_i64s[tk.aux as i64]);
        out.push(0);
        pos += 1;
        return true;
    }
    if tk.kind == TK_TRUE || tk.kind == TK_FALSE {
        out.push('B');
        out.push(if tk.kind == TK_TRUE { '1' } else { '0' });
        out.push(0);
        pos += 1;
        return true;
    }
    if tk.kind == TK_LBRACKET {
        pos += 1;
        out.push('L');
        while pos < g_toks.len && g_toks[pos].kind != TK_RBRACKET {
            if !sh_bf_parse_val(src, pos, out, err, depth + 1) { return false; }
            if pos < g_toks.len && g_toks[pos].kind == TK_COMMA {
                pos += 1;
            } else if pos >= g_toks.len || g_toks[pos].kind != TK_RBRACKET {
                sh_bf_err(src, pos, "expected , or ] in a list", err);
                return false;
            }
        }
        if pos >= g_toks.len || g_toks[pos].kind != TK_RBRACKET {
            sh_bf_err(src, pos, "expected , or ] in a list", err);
            return false;
        }
        pos += 1;
        out.push('E');
        return true;
    }
    sh_bf_err(src, pos, "expected a string, an integer, true, false or a [list]", err);
    return false;
}

fn sh_bf_parse_buf(src: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    lex_all(src);
    var seen_keys: u8[>..]  = [];
    var seen_off:  u32[>..] = [];
    var seen_len:  u32[>..] = [];
    var pos:       i64      = 0;
    while pos < g_toks.len && g_toks[pos].kind != TK_EOF {
        if g_toks[pos].kind != TK_IDENT {
            sh_bf_err(src, pos, "expected a key (an identifier) at the start of an entry", err);
            return false;
        }
        let key = lex_tok_raw(src, g_toks[pos]);
        pos += 1;
        if pos >= g_toks.len || g_toks[pos].kind != TK_ASSIGN {
            var m: u8[>..] = [];
            m.append("expected = after the key ");
            m.append(key);
            sh_bf_err(src, pos, m[..], err);
            return false;
        }
        pos += 1;
        out.append(key);
        out.push(0);
        if !sh_bf_parse_val(src, pos, out, err) { return false; }
        if pos >= g_toks.len || g_toks[pos].kind != TK_SEMI {
            var m: u8[>..] = [];
            m.append("expected ; after the value of ");
            m.append(key);
            sh_bf_err(src, pos, m[..], err);
            return false;
        }
        pos += 1;
        var dup = false;
        var si: i64 = 0;
        while si < seen_off.len {
            if seen_len[si] == key.len &&
               sh_bytes_eq(seen_keys[seen_off[si]..(seen_off[si] + seen_len[si])], key) {
                dup = true;
                break;
            }
            si += 1;
        }
        if dup {
            var m: u8[>..] = [];
            m.append("the key ");
            m.append(key);
            m.append(" is given twice");
            sh_bf_err(src, pos, m[..], err);
            return false;
        }
        seen_off.push(seen_keys.len as u32);
        seen_len.push(key.len as u32);
        seen_keys.append(key);
    }
    true
}

fn sh_bf_format_parse_err(path: const u8[:], src: const u8[:], err_pack: const u8[:], out: u8[>..]&) {
    var cur = ShCursor { pos: 0 };
    let line = sh_cur_i64(err_pack, cur);
    let col = sh_cur_i64(err_pack, cur);
    let eline = sh_cur_i64(err_pack, cur);
    let ecol = sh_cur_i64(err_pack, cur);
    let ma, mb = sh_cur_str(err_pack, cur);
    sh_render_diag_text(out, path, src, line, col, eline, ecol, false, err_pack[ma..mb]);
}

// Skips one packed buildfile value starting at `pos` (iterative, supports nested lists).
fn sh_bf_skip_val(buf: const u8[:], pos: i64&) {
    var depth: i64 = 0;
    while pos < buf.len {
        let tag = buf[pos];
        pos += 1;
        if tag == 'S' || tag == 'I' || tag == 'B' {
            let nul = sh_find_byte(buf, pos, 0);
            pos = if nul < 0 { buf.len } else { nul + 1 };
            if depth == 0 { return; }
        } else if tag == 'L' {
            depth += 1;
        } else if tag == 'E' {
            if depth > 0 { depth -= 1; }
            if depth == 0 { return; }
        } else {
            return;
        }
    }
}

// Finds `want_key` in packed buildfile buffer. Returns value offset or -1.
fn sh_bf_find_key(buf: const u8[:], want_key: const u8[:]) -> i64 {
    var pos: i64 = 0;
    while pos < buf.len {
        let nul = sh_find_byte(buf, pos, 0);
        if nul < 0 { break; }
        let k = buf[pos..nul];
        pos = nul + 1;
        let vpos = pos;
        if sh_bytes_eq(k, want_key) { return vpos; }
        sh_bf_skip_val(buf, pos);
    }
    -1
}

fn sh_bf_check_keys(buf: const u8[:], path: const u8[:], known_nul: const u8[:], err: u8[>..]&) -> bool {
    var pos: i64 = 0;
    while pos < buf.len {
        let nul = sh_find_byte(buf, pos, 0);
        if nul < 0 { break; }
        let k = buf[pos..nul];
        pos = nul + 1;
        sh_bf_skip_val(buf, pos);
        var found = false;
        var kp: i64 = 0;
        while kp < known_nul.len {
            let ke = sh_find_byte(known_nul, kp, 0);
            if ke < 0 { break; }
            if sh_bytes_eq(k, known_nul[kp..ke]) { found = true; break; }
            kp = ke + 1;
        }
        if !found {
            err.append(path);
            err.append(": unknown key ");
            err.append(k);
            err.append(" (the keys are ");
            var lp: i64 = 0;
            var first = true;
            while lp < known_nul.len {
                let le = sh_find_byte(known_nul, lp, 0);
                if le < 0 { break; }
                if !first { err.append(", "); }
                err.append(known_nul[lp..le]);
                first = false;
                lp = le + 1;
            }
            err.push(')');
            return false;
        }
    }
    true
}

fn sh_bf_get_str(buf: const u8[:], path: const u8[:], key: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    let vp = sh_bf_find_key(buf, key);
    if vp < 0 { return true; }
    if vp >= buf.len || buf[vp] != 'S' {
        err.append(path); err.append(": "); err.append(key); err.append(" must be a string");
        return false;
    }
    let nul = sh_find_byte(buf, vp + 1, 0);
    let end = if nul < 0 { buf.len } else { nul };
    out.append(buf[(vp + 1)..end]);
    true
}

fn sh_bf_get_bool(buf: const u8[:], path: const u8[:], key: const u8[:], err: u8[>..]&) -> bool, bool {
    let vp = sh_bf_find_key(buf, key);
    if vp < 0 { return true, false; }
    if vp >= buf.len || buf[vp] != 'B' {
        err.append(path); err.append(": "); err.append(key); err.append(" must be true or false");
        return false, false;
    }
    return true, vp + 1 < buf.len && buf[vp + 1] == '1';
}

// Appends NUL-terminated string items into `out_nul` and increments `count`.
fn sh_bf_append_strings(buf: const u8[:], path: const u8[:], key: const u8[:],
                        out_nul: u8[>..]&, count: i64&, err: u8[>..]&) -> bool {
    let vp = sh_bf_find_key(buf, key);
    if vp < 0 { return true; }
    if vp >= buf.len { return true; }
    if buf[vp] == 'S' {
        let nul = sh_find_byte(buf, vp + 1, 0);
        let end = if nul < 0 { buf.len } else { nul };
        out_nul.append(buf[(vp + 1)..end]);
        out_nul.push(0);
        count += 1;
        return true;
    }
    if buf[vp] != 'L' {
        err.append(path); err.append(": "); err.append(key); err.append(" must be a list of strings");
        return false;
    }
    var p = vp + 1;
    while p < buf.len && buf[p] != 'E' {
        if buf[p] != 'S' {
            err.append(path); err.append(": "); err.append(key); err.append(" must be a list of strings");
            return false;
        }
        let nul = sh_find_byte(buf, p + 1, 0);
        let end = if nul < 0 { buf.len } else { nul };
        out_nul.append(buf[(p + 1)..end]);
        out_nul.push(0);
        count += 1;
        p = if nul < 0 { buf.len } else { nul + 1 };
    }
    true
}

// Loads K_HOME/config (`cc = "...";`).
// Returns: 0 = file missing, 1 = ok (`out` = cc value), -1 = error (`out` = error text).
fn sh_load_cc_config(path: const u8[:], out: u8[>..]&) -> i64 {
    var src: u8[>..] = [];
    if !fs_read_source(path, src) { return 0; }
    var packed: u8[>..] = [];
    var epack:  u8[>..] = [];
    if !sh_bf_parse_buf(src[..], packed, epack) {
        sh_bf_format_parse_err(path, src[..], epack[..], out);
        return -1;
    }
    if !sh_bf_check_keys(packed[..], path, "cc\0", out) { return -1; }
    if !sh_bf_get_str(packed[..], path, "cc", out, out) { return -1; }
    1
}

fn sh_bf_pack_list(buf: const u8[:], path: const u8[:], pkg_root: const u8[:],
                   key: const u8[:], plat_suffix: const u8[:], resolve_paths: bool,
                   out: u8[>..]&, err: u8[>..]&) -> bool {
    var items: u8[>..] = [];
    var count: i64     = 0;
    if !sh_bf_append_strings(buf, path, key, items, count, err) { return false; }
    var pkey: u8[>..] = [];
    pkey.append(key);
    pkey.append(plat_suffix);
    if !sh_bf_append_strings(buf, path, pkey[..], items, count, err) { return false; }
    sh_append_i64(out, count);
    out.push(0);
    var pos: i64 = 0;
    while pos < items.len {
        let nul = sh_find_byte(items[..], pos, 0);
        if nul < 0 { break; }
        let elem = items[pos..nul];
        pos = nul + 1;
        if resolve_paths && !sh_pkg_is_absolute_source(elem) {
            var joined: u8[>..] = [];
            joined.append(pkg_root);
            joined.append(elem);
            var abs: u8[>..] = [];
            fs_abs_path(joined[..], abs);
            out.append(abs[..]);
            out.push(0);
        } else {
            out.append(elem);
            out.push(0);
        }
    }
    true
}

// Loads a package/program `.build` sidecar.
// Returns: 0 = file missing, -1 = error (`out` = error text),
//          1 = ok (`out` = packed NUL-delimited lists & scalars for Package).
fn sh_load_sidecar(sidecar_path: const u8[:], pkg_root: const u8[:], is_program: bool, out: u8[>..]&) -> i64 {
    var src: u8[>..] = [];
    if !fs_read_source(sidecar_path, src) { return 0; }
    var packed: u8[>..] = [];
    var epack:  u8[>..] = [];
    if !sh_bf_parse_buf(src[..], packed, epack) {
        sh_bf_format_parse_err(sidecar_path, src[..], epack[..], out);
        return -1;
    }

    var known: u8[>..] = [];
    known.append("cmake_target\0cmake_options\0main_thread_only\0exclude\0");
    let list_keys = "c_sources\0c_include\0c_headers\0c_defines\0c_flags_cc\0c_flags_msvc\0c_libs\0dylibs\0";
    let suffixes = "\0_windows\0_linux\0_macos\0";
    var lp: i64 = 0;
    while lp < list_keys.len {
        let le = sh_find_byte(list_keys, lp, 0);
        if le < 0 { break; }
        let lk = list_keys[lp..le];
        lp = le + 1;
        var sp: i64 = 0;
        while sp < suffixes.len {
            let se = sh_find_byte(suffixes, sp, 0);
            if se < 0 { break; }
            known.append(lk);
            known.append(suffixes[sp..se]);
            known.push(0);
            sp = se + 1;
        }
    }
    if is_program { known.append("output\0"); }
    if !sh_bf_check_keys(packed[..], sidecar_path, known[..], out) { return -1; }

    var os_buf: u8[>..] = [];
    let _ = host_os(os_buf);
    let plat_suffix: const u8[:] = if sh_bytes_eq(os_buf[..], "windows") { "_windows" }
                                   else if sh_bytes_eq(os_buf[..], "darwin") { "_macos" }
                                   else { "_linux" };

    var res: u8[>..] = [];
    var err: u8[>..] = [];
    let has_cs_pos = res.len;
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_sources", plat_suffix, true, res, err) {
        out.append(err[..]); return -1;
    }
    let cs_nul = sh_find_byte(res[..], has_cs_pos, 0);
    let has_csources = cs_nul > has_cs_pos && sh_parse_i64_dec(res[has_cs_pos..cs_nul]) > 0;
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_include", plat_suffix, true, res, err) {
        out.append(err[..]); return -1;
    }
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_headers", plat_suffix, true, res, err) {
        out.append(err[..]); return -1;
    }
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_defines", plat_suffix, false, res, err) {
        out.append(err[..]); return -1;
    }
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_flags_cc", plat_suffix, false, res, err) {
        out.append(err[..]); return -1;
    }
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_flags_msvc", plat_suffix, false, res, err) {
        out.append(err[..]); return -1;
    }
    if !sh_bf_pack_list(packed[..], sidecar_path, pkg_root, "c_libs", plat_suffix, false, res, err) {
        out.append(err[..]); return -1;
    }

    var cmake_target: u8[>..] = [];
    if !sh_bf_get_str(packed[..], sidecar_path, "cmake_target", cmake_target, err) {
        out.append(err[..]); return -1;
    }
    res.append(cmake_target[..]);
    res.push(0);

    var cm_opts: u8[>..] = [];
    var cm_cnt:  i64     = 0;
    if !sh_bf_append_strings(packed[..], sidecar_path, "cmake_options", cm_opts, cm_cnt, err) {
        out.append(err[..]); return -1;
    }
    sh_append_i64(res, cm_cnt); res.push(0);
    res.append(cm_opts[..]);

    let mto_ok, mto_val = sh_bf_get_bool(packed[..], sidecar_path, "main_thread_only", err);
    if !mto_ok { out.append(err[..]); return -1; }
    res.push(if mto_val { '1' } else { '0' }); res.push(0);

    var excl_items: u8[>..] = [];
    var excl_cnt:   i64     = 0;
    if !sh_bf_append_strings(packed[..], sidecar_path, "exclude", excl_items, excl_cnt, err) {
        out.append(err[..]); return -1;
    }
    sh_append_i64(res, excl_cnt); res.push(0);
    var ep: i64 = 0;
    while ep < excl_items.len {
        let nul = sh_find_byte(excl_items[..], ep, 0);
        if nul < 0 { break; }
        var joined: u8[>..] = [];
        joined.append(pkg_root);
        joined.append(excl_items[ep..nul]);
        ep = nul + 1;
        var abs: u8[>..] = [];
        fs_abs_path(joined[..], abs);
        while abs.len > 1 && abs[abs.len - 1] == '/' { abs.pop(); }
        res.append(abs[..]);
        res.push('/');
        res.push(0);
    }

    var prog_output: u8[>..] = [];
    if is_program {
        if !sh_bf_get_str(packed[..], sidecar_path, "output", prog_output, err) {
            out.append(err[..]); return -1;
        }
        if prog_output.len > 0 {
            if prog_output[0] == '/' || prog_output[0] == '\\' ||
               (prog_output.len >= 2 && prog_output[1] == ':') {
                out.append(sidecar_path);
                out.append(": output must be a relative filename inside the project");
                return -1;
            }
            var pi: i64 = 0;
            while pi < prog_output.len {
                if prog_output[pi] == '/' || prog_output[pi] == '\\' || prog_output[pi] == 0 {
                    out.append(sidecar_path);
                    out.append(": output must not contain path separators");
                    return -1;
                }
                pi += 1;
            }
            if sh_bytes_eq(prog_output[..], ".") || sh_bytes_eq(prog_output[..], "..") {
                out.append(sidecar_path);
                out.append(": output must be a valid filename");
                return -1;
            }
        }
    }
    res.append(prog_output[..]); res.push(0);

    // Parse dylibs + platform suffixes into parallel arrays for duplicate detection and packing.
    var dy_names: u8[>..]  = [];
    var dy_n_off: i64[>..] = [];
    var dy_n_len: i64[>..] = [];
    var dy_vals:  u8[>..]  = [];
    var dy_v_off: i64[>..] = [];    // 4 slots per dylib: 0=any, 1=win, 2=linux, 3=macos
    var dy_v_len: i64[>..] = [];

    var sp2:  i64 = 0;
    var sidx: i64 = 0;
    while sp2 < suffixes.len {
        let se2 = sh_find_byte(suffixes, sp2, 0);
        if se2 < 0 { break; }
        let suf = suffixes[sp2..se2];
        sp2 = se2 + 1;
        var dkey: u8[>..] = [];
        dkey.append("dylibs");
        dkey.append(suf);
        var entries: u8[>..] = [];
        var ecnt:    i64     = 0;
        if !sh_bf_append_strings(packed[..], sidecar_path, dkey[..], entries, ecnt, err) {
            out.append(err[..]); return -1;
        }
        var dp: i64 = 0;
        while dp < entries.len {
            let dnul = sh_find_byte(entries[..], dp, 0);
            if dnul < 0 { break; }
            let item = entries[dp..dnul];
            dp = dnul + 1;
            let eq = sh_find_byte(item, 0, '=');
            if eq <= 0 || eq + 1 >= item.len {
                out.append(sidecar_path);
                out.append(": ");
                out.append(dkey[..]);
                out.append(" entry \"");
                out.append(item);
                out.append("\" is written name=spelling");
                return -1;
            }
            let dname = item[0..eq];
            let dspell = item[(eq + 1)..item.len];
            var found_idx: i64 = -1;
            for di in 0..dy_n_off.len {
                if dy_n_len[di] == dname.len &&
                   sh_bytes_eq(dy_names[dy_n_off[di]..(dy_n_off[di] + dy_n_len[di])], dname) {
                    found_idx = di;
                    break;
                }
            }
            if found_idx < 0 {
                found_idx = dy_n_off.len;
                dy_n_off.push(dy_names.len);
                dy_n_len.push(dname.len);
                dy_names.append(dname);
                for _ in 0..4 {
                    dy_v_off.push(0);
                    dy_v_len.push(0);
                }
            }
            let slot = found_idx * 4 + sidx;
            if dy_v_len[slot] > 0 {
                out.append(sidecar_path);
                out.append(": ");
                out.append(dkey[..]);
                out.append(" maps ");
                out.append(dname);
                out.append(" twice");
                return -1;
            }
            dy_v_off[slot] = dy_vals.len;
            dy_v_len[slot] = dspell.len;
            dy_vals.append(dspell);
        }
        sidx += 1;
    }

    if has_csources && cmake_target.len > 0 {
        out.append(sidecar_path);
        out.append(": a package has either c_sources or a cmake_target");
        return -1;
    }

    sh_append_i64(res, dy_n_off.len); res.push(0);
    for di in 0..dy_n_off.len {
        res.append(dy_names[dy_n_off[di]..(dy_n_off[di] + dy_n_len[di])]); res.push(0);
        for si in 0..4 {
            let slot = di * 4 + si;
            if dy_v_len[slot] > 0 {
                res.append(dy_vals[dy_v_off[slot]..(dy_v_off[slot] + dy_v_len[slot])]);
            }
            res.push(0);
        }
    }
    out.append(res[..]);
    1
}
