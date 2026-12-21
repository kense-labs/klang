// The K standard library: `cli`: POSIX/GNU-style command-line flag & positional
// argument parser with short flag clustering (`-vf`), `--flag=value`, `--` stop
// sentinel, strict integer/bool validation, and automatic `--help` formatting.

namespace cli;

import std;
import os;

const KIND_BOOL: i32 = 0;
const KIND_STR:  i32 = 1;
const KIND_I64:  i32 = 2;

struct FlagDef {
    long_name:    u8[..48]  = "",
    short_name:   u8        = 0,
    kind:         i32       = KIND_BOOL,
    default_str:  u8[..128] = "",
    default_i64:  i64       = 0,
    default_bool: bool      = false,
    help:         u8[..128] = "",
}

root struct Spec {
    flags: FlagDef[>..] = [],
}

root struct Args {
    buf:    u8[>..]  = [],
    starts: i64[>..] = [],
    lens:   i64[>..] = [],
}

root struct Parsed {
    set_flags:  bool[>..] = [],
    bool_vals:  bool[>..] = [],
    i64_vals:   i64[>..]  = [],
    str_buf:    u8[>..]   = [],
    str_starts: i64[>..]  = [],
    str_lens:   i64[>..]  = [],
    pos_buf:    u8[>..]   = [],
    pos_starts: i64[>..]  = [],
    pos_lens:   i64[>..]  = [],
    error:      u8[>..]   = [],
}

fn args_push(a: Args&, s: const u8[:]) {
    a.starts.push(a.buf.len);
    a.lens.push(s.len);
    a.buf.append(s);
}

fn args_count(a: Args&) -> i64 { return a.starts.len; }

fn args_at(a: Args&, idx: i64) -> const u8[:] {
    let s = a.starts[idx];
    return a.buf[s..s + a.lens[idx]];
}

// Populate `Args` from OS argv[1..] (skipping argv[0] program name).
fn args_from_os(a: Args&) {
    let n = arg_count();
    var tmp: u8[>..] = [];
    for i in 1..n {
        tmp.clear();
        arg(i, tmp);
        args_push(a, tmp[..]);
    }
}

fn add_bool(spec: Spec&, long_name: const u8[:], short_name: u8, default_val: bool, help: const u8[:]) -> i64 {
    var f = FlagDef { short_name: short_name, kind: KIND_BOOL, default_bool: default_val };
    f.long_name.append(long_name[..min(long_name.len, 48)]);
    f.help.append(help[..min(help.len, 128)]);
    let idx = spec.flags.len;
    spec.flags.push(f);
    return idx;
}

fn add_str(spec: Spec&, long_name: const u8[:], short_name: u8, default_val: const u8[:], help: const u8[:]) -> i64 {
    var f = FlagDef { short_name: short_name, kind: KIND_STR };
    f.long_name.append(long_name[..min(long_name.len, 48)]);
    f.default_str.append(default_val[..min(default_val.len, 128)]);
    f.help.append(help[..min(help.len, 128)]);
    let idx = spec.flags.len;
    spec.flags.push(f);
    return idx;
}

fn add_i64(spec: Spec&, long_name: const u8[:], short_name: u8, default_val: i64, help: const u8[:]) -> i64 {
    var f = FlagDef { short_name: short_name, kind: KIND_I64, default_i64: default_val };
    f.long_name.append(long_name[..min(long_name.len, 48)]);
    f.help.append(help[..min(help.len, 128)]);
    let idx = spec.flags.len;
    spec.flags.push(f);
    return idx;
}

fn find_long(spec: Spec&, name: const u8[:]) -> i64 {
    for i in spec.flags.len {
        if spec.flags[i].long_name[..] == name { return i; }
    }
    return -1;
}

fn find_short(spec: Spec&, ch: u8) -> i64 {
    if ch == 0 { return -1; }
    for i in spec.flags.len {
        if spec.flags[i].short_name == ch { return i; }
    }
    return -1;
}

fn parse_bool_val(s: const u8[:]) -> bool, bool {
    if s == "true" || s == "1" || s == "yes" { return true, true; }
    if s == "false" || s == "0" || s == "no" { return false, true; }
    return false, false;
}

fn set_flag_value(spec: Spec&, out: Parsed&, idx: i64, val: const u8[:]) -> bool {
    let k = spec.flags[idx].kind;
    if k == KIND_BOOL {
        let bv, ok = parse_bool_val(val);
        if !ok {
            out.error.clear();
            out.error.append("invalid boolean value for --");
            out.error.append(spec.flags[idx].long_name[..]);
            return false;
        }
        out.bool_vals[idx] = bv;
        out.set_flags[idx] = true;
        return true;
    }
    if k == KIND_I64 {
        let iv, ok = parse_int(val);
        if !ok {
            out.error.clear();
            out.error.append("invalid integer value for --");
            out.error.append(spec.flags[idx].long_name[..]);
            return false;
        }
        out.i64_vals[idx] = iv;
        out.set_flags[idx] = true;
        return true;
    }
    out.str_starts[idx] = out.str_buf.len;
    out.str_lens[idx] = val.len;
    out.str_buf.append(val);
    out.set_flags[idx] = true;
    return true;
}

// Parse `args` according to `spec` into `out`. Returns false and sets `out.error` on invalid usage.
fn parse(spec: Spec&, args: Args&, out: Parsed&) -> bool {
    out.set_flags.clear();
    out.bool_vals.clear();
    out.i64_vals.clear();
    out.str_buf.clear();
    out.str_starts.clear();
    out.str_lens.clear();
    out.pos_buf.clear();
    out.pos_starts.clear();
    out.pos_lens.clear();
    out.error.clear();

    for i in spec.flags.len {
        out.set_flags.push(false);
        out.bool_vals.push(spec.flags[i].default_bool);
        out.i64_vals.push(spec.flags[i].default_i64);
        out.str_starts.push(out.str_buf.len);
        out.str_lens.push(spec.flags[i].default_str.len);
        out.str_buf.append(spec.flags[i].default_str[..]);
    }

    var i: i64 = 0;
    var stop_flags = false;
    let n = args_count(args);
    while i < n {
        let tok = args_at(args, i);
        if stop_flags || tok.len < 2 || tok[0] != '-' {
            out.pos_starts.push(out.pos_buf.len);
            out.pos_lens.push(tok.len);
            out.pos_buf.append(tok);
            i += 1;
            continue;
        }
        if tok == "--" {
            stop_flags = true;
            i += 1;
            continue;
        }
        if tok[1] == '-' {
            let body = tok[2..];
            var eq: i64 = -1;
            for j in body.len { if body[j] == '=' { eq = j; break; } }
            let name = if eq >= 0 { body[..eq] } else { body };
            var idx = find_long(spec, name);
            if idx < 0 && eq < 0 && name.len > 3 && name[0..3] == "no-" {
                let neg_idx = find_long(spec, name[3..]);
                if neg_idx >= 0 && spec.flags[neg_idx].kind == KIND_BOOL {
                    out.bool_vals[neg_idx] = false;
                    out.set_flags[neg_idx] = true;
                    i += 1;
                    continue;
                }
            }
            if idx < 0 {
                out.error.append("unknown flag: --");
                out.error.append(name);
                return false;
            }
            if eq >= 0 {
                if !set_flag_value(spec, out, idx, body[eq + 1..]) { return false; }
                i += 1;
                continue;
            }
            if spec.flags[idx].kind == KIND_BOOL {
                out.bool_vals[idx] = true;
                out.set_flags[idx] = true;
                i += 1;
                continue;
            }
            if i + 1 >= n {
                out.error.append("missing value for --");
                out.error.append(name);
                return false;
            }
            if !set_flag_value(spec, out, idx, args_at(args, i + 1)) { return false; }
            i += 2;
            continue;
        }
        // Short flag(s): `-v`, `-abc`, `-p 8080`, `-p8080`
        var k: i64 = 1;
        while k < tok.len {
            let ch = tok[k];
            let idx = find_short(spec, ch);
            if idx < 0 {
                out.error.append("unknown flag: -");
                out.error.push(ch);
                return false;
            }
            if spec.flags[idx].kind == KIND_BOOL {
                out.bool_vals[idx] = true;
                out.set_flags[idx] = true;
                k += 1;
                continue;
            }
            if k + 1 < tok.len {
                if !set_flag_value(spec, out, idx, tok[k + 1..]) { return false; }
                break;
            }
            if i + 1 >= n {
                out.error.append("missing value for -");
                out.error.push(ch);
                return false;
            }
            if !set_flag_value(spec, out, idx, args_at(args, i + 1)) { return false; }
            i += 1;
            break;
        }
        i += 1;
    }
    return true;
}

fn is_set(p: Parsed&, idx: i64) -> bool { return p.set_flags[idx]; }
fn get_bool(p: Parsed&, idx: i64) -> bool { return p.bool_vals[idx]; }
fn get_i64(p: Parsed&, idx: i64) -> i64 { return p.i64_vals[idx]; }
fn get_str(p: Parsed&, idx: i64) -> const u8[:] {
    let s = p.str_starts[idx];
    return p.str_buf[s..s + p.str_lens[idx]];
}
fn pos_count(p: Parsed&) -> i64 { return p.pos_starts.len; }
fn pos_at(p: Parsed&, idx: i64) -> const u8[:] {
    let s = p.pos_starts[idx];
    return p.pos_buf[s..s + p.pos_lens[idx]];
}

// Render aligned CLI usage text into `out`.
fn format_help(spec: Spec&, prog: const u8[:], out: u8[>..]&) {
    out.append("Usage: ");
    out.append(prog);
    out.append(" [OPTIONS] [ARGS...]\n\nOptions:\n");
    for i in spec.flags.len {
        let f = spec.flags[i];
        out.append("  ");
        if f.short_name != 0 {
            out.push('-');
            out.push(f.short_name);
            out.append(", ");
        } else {
            out.append("    ");
        }
        out.append("--");
        out.append(f.long_name[..]);
        if f.kind == KIND_STR { out.append(" <str>"); }
        else if f.kind == KIND_I64 { out.append(" <int>"); }
        if f.help.len > 0 {
            out.append("  ");
            out.append(f.help[..]);
        }
        out.push('\n');
    }
}
