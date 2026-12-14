// Justfile-style declarative task runner for k.kcl (`k task` & `k <task>`).
import std;
import os;
import .fsutil;
import .strutil;
import .project_manifest;
import .project_graph;

fn kp_task_err(msg: const u8[:]) -> i64 {
    let out = str("k: ", msg, "\n");
    write_stderr(out);
    return 1;
}

fn kp_task_find(tbl: const KpTaskTable&, name: const u8[:]) -> i64 {
    for i in 0..tbl.tasks.len {
        if kp_task_slice(tbl, tbl.tasks[i].name) == name { return i; }
    }
    return -1;
}

fn kp_task_default_idx(tbl: const KpTaskTable&) -> i64 {
    let d = kp_task_find(tbl, "default");
    if d >= 0 { return d; }
    for i in 0..tbl.tasks.len {
        if !tbl.tasks[i].is_private { return i; }
    }
    return if tbl.tasks.len > 0 { 0 } else { -1 };
}

fn kp_task_read_file(file: const u8[:], tbl: KpTaskTable&, err: u8[>..]&) -> bool {
    var text: u8[>..] = [];
    if stat_kind(file, false) != 1 || stat_size(file, false) > 1048576 || !read_file(file, text) {
        format(err, "cannot read manifest ", file);
        return false;
    }
    if !kp_parse_manifest_tasks(text[..], tbl, err) {
        format(err, " in ", file);
        return false;
    }
    return true;
}

// Resolve `k.kcl` directory + workspace root. If `explicit` is non-empty, use it directly.
// If `want_task` is non-empty and not in the local `k.kcl`, falls back to the outer workspace `k.kcl`.
fn kp_task_load(explicit: const u8[:], want_task: const u8[:],
                tbl: KpTaskTable&, dir_out: u8[>..]&, root_out: u8[>..]&, err: u8[>..]&) -> bool {
    var local_dir: u8[>..] = [];
    if explicit.len > 0 {
        var abs: u8[>..] = [];
        if !realpath(explicit, abs) { fs_abs_path(explicit, abs); }
        let kind = stat_kind(abs[..], false);
        var mfile: u8[>..] = [];
        if kind == 2 {
            local_dir.append(abs[..]);
            fs_join_path(abs[..], "k.kcl", mfile);
        } else {
            mfile.append(abs[..]);
            local_dir.append(fs_parent_of(abs[..]));
        }
        if !kp_task_read_file(mfile[..], tbl, err) { return false; }
        dir_out.append(local_dir[..]);
        root_out.append(local_dir[..]);
        return true;
    }

    if !kp_discover(".", local_dir) {
        err.append("missing k.kcl (no tasks found)");
        return false;
    }
    var ws_root: u8[>..] = [];
    var ws_err:  u8[>..] = [];
    if !kp_workspace(local_dir[..], ws_root, ws_err) {
        ws_root.clear();
        ws_root.append(local_dir[..]);
    }
    let local_file = kp_join(local_dir[..], "k.kcl");
    if !kp_task_read_file(local_file[..], tbl, err) { return false; }

    // Fallback to outer workspace root if local k.kcl lacks the requested task (or has no tasks).
    let need_ws = ws_root[..] != local_dir[..] &&
                  ((want_task.len > 0 && kp_task_find(tbl, want_task) < 0) ||
                   (want_task.len == 0 && tbl.tasks.len == 0));
    if need_ws {
        var ws_tbl = KpTaskTable {};
        var werr: u8[>..] = [];
        let ws_file = kp_join(ws_root[..], "k.kcl");
        if kp_task_read_file(ws_file[..], ws_tbl, werr) &&
           ((want_task.len > 0 && kp_task_find(ws_tbl, want_task) >= 0) ||
            (want_task.len == 0 && ws_tbl.tasks.len > 0)) {
               tbl.pool.clear();  tbl.pool.append(ws_tbl.pool[..]);
               tbl.tasks.clear(); for x in ws_tbl.tasks { tbl.tasks.push(x); }
               tbl.deps.clear();  for x in ws_tbl.deps { tbl.deps.push(x); }
               tbl.args.clear();  for x in ws_tbl.args { tbl.args.push(x); }
               tbl.envs.clear();  for x in ws_tbl.envs { tbl.envs.push(x); }
               tbl.oses.clear();  for x in ws_tbl.oses { tbl.oses.push(x); }
               tbl.steps.clear(); for x in ws_tbl.steps { tbl.steps.push(x); }
               dir_out.append(ws_root[..]);
               root_out.append(ws_root[..]);
               return true;
           }
    }

    dir_out.append(local_dir[..]);
    root_out.append(ws_root[..]);
    return true;
}

// Fast lookup used by `cli_main.k` to allow bare `k <task_name> [args...]`.
fn kp_has_task(name: const u8[:]) -> bool {
    if !kp_task_name_valid(name) { return false; }
    var tbl = KpTaskTable {};
    var dir:  u8[>..] = [];
    var root: u8[>..] = [];
    var err:  u8[>..] = [];
    if !kp_task_load("", name, tbl, dir, root, err) { return false; }
    return kp_task_find(tbl, name) >= 0;
}

fn kp_task_host_os_norm(out: u8[>..]&) {
    var raw: u8[>..] = [];
    let _ = host_os(raw);
    if raw[..] == "darwin" || raw[..] == "macos" { out.append("macos"); }
    else if raw[..] == "windows" || raw[..] == "win32" { out.append("windows"); }
    else if raw.len > 0 { out.append(raw[..]); }
    else if fs_is_win() { out.append("windows"); }
    else { out.append("linux"); }
}

fn kp_task_os_allowed(tbl: const KpTaskTable&, t: const KpTask&, hos: const u8[:]) -> bool {
    if t.os_count == 0 { return true; }
    for i in 0..t.os_count {
        let want = kp_task_slice(tbl, tbl.oses[t.os_start + i]);
        if want == hos { return true; }
        if want == "darwin" && hos == "macos" { return true; }
        if (want == "unix" || want == "posix") && hos != "windows" { return true; }
    }
    return false;
}

// 3-color topological DFS for task dependencies (detects cycles, deduplicates diamonds).
recursive fn kp_task_dfs(tbl: const KpTaskTable&, idx: i64, state: i64[>..]&,
                         order: i64[>..]&, stack: i64[>..]&, err: u8[>..]&) -> bool {
    state[idx] = 1;
    stack.push(idx);
    let t = tbl.tasks[idx];
    for i in 0..t.dep_count {
        let dname = kp_task_slice(tbl, tbl.deps[t.dep_start + i]);
        let di = kp_task_find(tbl, dname);
        if di < 0 {
            format(err, "task '", kp_task_slice(tbl, t.name), "' depends on unknown task '", dname, "'");
            return false;
        }
        if state[di] == 1 {
            err.append("task dependency cycle detected: ");
            var started = false;
            for si in stack {
                if si == di { started = true; }
                if started {
                    err.append(kp_task_slice(tbl, tbl.tasks[si].name));
                    err.append(" -> ");
                }
            }
            err.append(dname);
            return false;
        }
        if state[di] == 0 {
            if !kp_task_dfs(tbl, di, state, order, stack, err) { return false; }
        }
    }
    stack.pop();
    state[idx] = 2;
    order.push(idx);
    return true;
}

fn kp_task_plan(tbl: const KpTaskTable&, target_idx: i64, order: i64[>..]&, err: u8[>..]&) -> bool {
    var state: i64[>..] = [];
    state.resize(tbl.tasks.len, 0);
    var stack: i64[>..] = [];
    return kp_task_dfs(tbl, target_idx, state, order, stack, err);
}

// Append a shell-safe token into `out` (used for {{ARGS}}).
fn kp_task_append_shell_arg(out: u8[>..]&, arg: const u8[:]) {
    var safe = arg.len > 0;
    for c in arg {
        let ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 (c >= '0' && c <= '9') || c == '.' || c == '_' ||
                 c == '/' || c == '@' || c == ':' || c == '+' || c == '-';
        if !ok { safe = false; break; }
    }
    if safe { out.append(arg); return; }
    if fs_is_win() {
        // cmd.exe /c: escape every metacharacter with '^' (avoiding "..." where '"' and '%VAR%' break out)
        if arg.len == 0 { out.append("\"\""); return; }
        for c in arg {
            if c == '\r' || c == '\n' || c == 0 { out.push(' '); continue; }
            if c == '%' { out.append("%%"); continue; }
            if c == ' ' || c == '\t' || c == '^' || c == '&' || c == '|' ||
               c == '<' || c == '>' || c == '(' || c == ')' || c == '"' ||
               c == '!' || c == ';' || c == ',' || c == '=' {
                out.push('^');
            }
            out.push(c);
        }
    } else {
        out.push('\'');
        for c in arg {
            if c == '\'' { out.append("'\\''"); } else { out.push(c); }
        }
        out.push('\'');
    }
}

// Parse .env file lines into NUL-separated `KEY=VAL\0` entries (never overriding existing OS env).
fn kp_task_load_dotenv(dir: const u8[:], rel: const u8[:], env_nul: u8[>..]&, err: u8[>..]&) -> bool {
    if rel.len == 0 { return true; }
    var path: u8[>..] = [];
    if fs_is_abs_path(rel) { path.append(rel); } else { fs_join_path(dir, rel, path); }
    var text: u8[>..] = [];
    if !file_exists(path[..]) {
        if rel == ".env" { return true; }
        format(err, "dotenv file not found: ", path[..]);
        return false;
    }
    if !read_file(path[..], text) {
        format(err, "cannot read dotenv file: ", path[..]);
        return false;
    }
    for raw_line in split(text[..], 10) {
        var line = trim(raw_line);
        if line.len == 0 || line[0] == '#' { continue; }
        if starts_with(line, "export ") { line = trim(line[7..]); }
        let k_raw, v_raw, ok = split_once(line, '=');
        if !ok { continue; }
        let k = trim(k_raw);
        if !kp_ident(k) { continue; }
        var existing: u8[>..] = [];
        if env(k, existing) { continue; }
        var v = trim(v_raw);
        if v.len >= 2 && ((v[0] == '"' && v[v.len - 1] == '"') || (v[0] == 39 && v[v.len - 1] == 39)) {
            v = v[1..(v.len - 1)];
        }
        env_nul.append(k);
        env_nul.push('=');
        env_nul.append(v);
        env_nul.push(0);
    }
    return true;
}

fn kp_task_lookup_env_nul(env_nul: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    var pos: i64 = 0;
    var found = false;
    while pos < env_nul.len {
        let e = sh_find_byte(env_nul, pos, 0);
        if e < 0 { break; }
        let entry = env_nul[pos..e];
        let k, v, ok = split_once(entry, '=');
        if ok && k == key {
            out.clear();
            out.append(v);
            found = true;
        }
        pos = e + 1;
    }
    return found;
}

fn kp_task_expand(tmpl: const u8[:], task_name: const u8[:],
                  exe:      const u8[:], dir: const u8[:], root: const u8[:],
                  hos:      const u8[:], harch: const u8[:], extra_args: const u8[:],
                  bind_nul: const u8[:], env_nul: const u8[:],
                  out: u8[>..]&, err: u8[>..]&) -> bool {
    var i: i64 = 0;
    while i < tmpl.len {
        if i + 3 < tmpl.len && tmpl[i] == '{' && tmpl[i + 1] == '{' && tmpl[i + 2] == '{' && tmpl[i + 3] == '{' {
            out.append("{{");
            i += 4;
            continue;
        }
        if i + 1 < tmpl.len && tmpl[i] == '{' && tmpl[i + 1] == '{' {
            let close = find(tmpl[(i + 2)..], "}}");
            if close < 0 {
                format(err, "unclosed '{{' template in task '", task_name, "'");
                return false;
            }
            let expr = trim(tmpl[(i + 2)..(i + 2 + close)]);
            i = i + 2 + close + 2;
            if expr == "K" { out.append(exe); continue; }
            if expr == "DIR" { out.append(dir); continue; }
            if expr == "ROOT" { out.append(root); continue; }
            if expr == "OS" { out.append(hos); continue; }
            if expr == "ARCH" { out.append(harch); continue; }
            if expr == "ARGS" { out.append(extra_args); continue; }
            if starts_with(expr, "env.") {
                let spec = expr[4..];
                let evk, fallback, has_fb = split_once(spec, '|');
                let k = trim(evk);
                var val: u8[>..] = [];
                if kp_task_lookup_env_nul(env_nul, k, val) {
                    out.append(val[..]);
                    continue;
                }
                if env(k, val) && val.len > 0 {
                    out.append(val[..]);
                    continue;
                }
                if has_fb {
                    out.append(fallback);
                    continue;
                }
                format(err, "environment variable '", k, "' is not set (referenced by task '", task_name, "')");
                return false;
            }
            var bound: u8[>..] = [];
            if kp_task_lookup_env_nul(bind_nul, expr, bound) {
                out.append(bound[..]);
                continue;
            }
            format(err, "unknown template variable '{{", expr, "}}' in task '", task_name, "'");
            return false;
        }
        out.push(tmpl[i]);
        i += 1;
    }
    return true;
}

fn kp_task_bind_args(tbl: const KpTaskTable&, t: const KpTask&,
                     raw_args_nul: const u8[:], raw_extra_nul: const u8[:],
                     bind_nul: u8[>..]&, extra_joined: u8[>..]&, err: u8[>..]&) -> bool {
    var vals_off: i64[>..]  = [];
    var vals_len: i64[>..]  = [];
    var assigned: bool[>..] = [];
    var val_pool: u8[>..]   = [];
    vals_off.resize(t.arg_count, -1);
    vals_len.resize(t.arg_count, 0);
    assigned.resize(t.arg_count, false);

    // Populate defaults first.
    for ai in 0..t.arg_count {
        let kv = tbl.args[t.arg_start + ai];
        if kv.val.off >= 0 {
            let def_s = kp_task_slice(tbl, kv.val);
            vals_off[ai] = val_pool.len;
            vals_len[ai] = def_s.len;
            val_pool.append(def_s);
            assigned[ai] = true;
        }
    }

    // Bind passed positional & key=value arguments; overflow goes to {{ARGS}}.
    var pos_cursor: i64 = 0;
    var p:          i64 = 0;
    while p < raw_args_nul.len {
        let e = sh_find_byte(raw_args_nul, p, 0);
        if e < 0 { break; }
        let tok = raw_args_nul[p..e];
        p = e + 1;
        if tok.len == 0 { continue; }
        let k, v, has_eq = split_once(tok, '=');
        var matched_named = false;
        if has_eq && kp_ident(k) {
            for ai in 0..t.arg_count {
                if kp_task_slice(tbl, tbl.args[t.arg_start + ai].key) == k {
                    vals_off[ai] = val_pool.len;
                    vals_len[ai] = v.len;
                    val_pool.append(v);
                    assigned[ai] = true;
                    matched_named = true;
                    break;
                }
            }
        }
        if matched_named { continue; }
        if pos_cursor < t.arg_count {
            vals_off[pos_cursor] = val_pool.len;
            vals_len[pos_cursor] = tok.len;
            val_pool.append(tok);
            assigned[pos_cursor] = true;
            pos_cursor += 1;
        } else {
            if extra_joined.len > 0 { extra_joined.push(' '); }
            kp_task_append_shell_arg(extra_joined, tok);
        }
    }

    // Append any explicit `-- ...` arguments to {{ARGS}}.
    p = 0;
    while p < raw_extra_nul.len {
        let e = sh_find_byte(raw_extra_nul, p, 0);
        if e < 0 { break; }
        let tok = raw_extra_nul[p..e];
        p = e + 1;
        if extra_joined.len > 0 { extra_joined.push(' '); }
        kp_task_append_shell_arg(extra_joined, tok);
    }

    for ai in 0..t.arg_count {
        let pname = kp_task_slice(tbl, tbl.args[t.arg_start + ai].key);
        if !assigned[ai] {
            format(err, "task '", kp_task_slice(tbl, t.name), "' missing required argument '", pname, "'");
            return false;
        }
        let vo = vals_off[ai];
        let vl = vals_len[ai];
        bind_nul.append(pname);
        bind_nul.push('=');
        if vo >= 0 && vl > 0 { bind_nul.append(val_pool[vo..(vo + vl)]); }
        bind_nul.push(0);
    }
    return true;
}

fn kp_task_print_list(tbl: const KpTaskTable&, dir: const u8[:], show_all: bool) {
    var out: u8[>..] = [];
    format(out, "Available tasks (", dir, "/k.kcl):\n");
    var shown:    i64      = 0;
    var max_w:    i64      = 0;
    var sigs_off: i64[>..] = [];
    var sigs_len: i64[>..] = [];
    var sig_pool: u8[>..]  = [];
    for i in 0..tbl.tasks.len {
        let t = tbl.tasks[i];
        let st = sig_pool.len;
        sig_pool.append(kp_task_slice(tbl, t.name));
        for ai in 0..t.arg_count {
            let kv = tbl.args[t.arg_start + ai];
            let k = kp_task_slice(tbl, kv.key);
            if kv.val.off >= 0 {
                format(sig_pool, " [", k, "=", kp_task_slice(tbl, kv.val), "]");
            } else {
                format(sig_pool, " <", k, ">");
            }
        }
        let ln = sig_pool.len - st;
        sigs_off.push(st);
        sigs_len.push(ln);
        if (!t.is_private || show_all) && ln > max_w { max_w = ln; }
    }
    for i in 0..tbl.tasks.len {
        let t = tbl.tasks[i];
        if t.is_private && !show_all { continue; }
        let sig = sig_pool[sigs_off[i]..(sigs_off[i] + sigs_len[i])];
        out.append("  ");
        out.append(sig);
        let desc = kp_task_slice(tbl, t.desc);
        if desc.len > 0 {
            let gap = max_w - sig.len + 2;
            for _ in 0..gap { out.push(' '); }
            out.append("# ");
            out.append(desc);
        }
        out.push('\n');
        shown += 1;
    }
    if shown == 0 { out.append("  (none)\n"); }
    write_stdout(out[..]);
    flush_stdout();
}

fn kp_task_print_show(tbl: const KpTaskTable&, idx: i64) {
    let t = tbl.tasks[idx];
    var out: u8[>..] = [];
    format(out, "task ", kp_task_slice(tbl, t.name), "\n");
    let desc = kp_task_slice(tbl, t.desc);
    if desc.len > 0 { format(out, "  desc: ", desc, "\n"); }
    if t.is_private { out.append("  private: true\n"); }
    if t.quiet { out.append("  quiet: true\n"); }
    let cw = kp_task_slice(tbl, t.cwd);
    if cw.len > 0 { format(out, "  cwd: ", cw, "\n"); }
    let de = kp_task_slice(tbl, t.dotenv);
    if de.len > 0 { format(out, "  dotenv: ", de, "\n"); }
    if t.os_count > 0 {
        out.append("  os: ");
        for i in 0..t.os_count {
            if i > 0 { out.append(", "); }
            out.append(kp_task_slice(tbl, tbl.oses[t.os_start + i]));
        }
        out.push('\n');
    }
    if t.dep_count > 0 {
        out.append("  deps: ");
        for i in 0..t.dep_count {
            if i > 0 { out.append(", "); }
            out.append(kp_task_slice(tbl, tbl.deps[t.dep_start + i]));
        }
        out.push('\n');
    }
    if t.arg_count > 0 {
        out.append("  args: ");
        for i in 0..t.arg_count {
            if i > 0 { out.append(", "); }
            let kv = tbl.args[t.arg_start + i];
            out.append(kp_task_slice(tbl, kv.key));
            if kv.val.off >= 0 { format(out, "=", kp_task_slice(tbl, kv.val)); }
        }
        out.push('\n');
    }
    if t.env_count > 0 {
        out.append("  env:\n");
        for i in 0..t.env_count {
            let kv = tbl.envs[t.env_start + i];
            format(out, "    ", kp_task_slice(tbl, kv.key), "=", kp_task_slice(tbl, kv.val), "\n");
        }
    }
    if t.step_count > 0 {
        out.append("  run:\n");
        for i in 0..t.step_count {
            format(out, "    ", kp_task_slice(tbl, tbl.steps[t.step_start + i]), "\n");
        }
    }
    write_stdout(out[..]);
    flush_stdout();
}

fn kp_task_exec_shell(cmd: const u8[:], workdir: const u8[:], env_nul: const u8[:]) -> i64 {
    var argv: u8[>..] = [];
    if fs_is_win() {
        argv.append("cmd\0/c\0");
        argv.append(cmd);
        argv.append("\0\0");
    } else {
        argv.append("/bin/sh\0-ec\0");
        argv.append(cmd);
        argv.append("\0\0");
    }
    var env_arg: u8[>..] = [];
    if env_nul.len > 0 {
        env_arg.append(env_nul);
        env_arg.push(0);
    }
    let pid = proc_spawn_ex(argv[..], workdir, env_arg[..], true, "", false, false);
    if pid <= 0 {
        return kp_task_err(str("failed to spawn shell for command: ", cmd));
    }
    let rc = proc_wait(pid);
    proc_close(pid);
    return rc as i64;
}

fn kp_task_run_one(tbl: const KpTaskTable&, idx: i64, is_target: bool,
                   exe:          const u8[:], dir: const u8[:], root: const u8[:],
                   hos:          const u8[:], harch: const u8[:],
                   raw_args_nul: const u8[:], raw_extra_nul: const u8[:],
                   dry_run: bool, global_quiet: bool) -> i64 {
    let t = tbl.tasks[idx];
    let tname = kp_task_slice(tbl, t.name);
    if !kp_task_os_allowed(tbl, t, hos) {
        return kp_task_err(str("task '", tname, "' is not supported on ", hos));
    }

    var bind_nul:     u8[>..] = [];
    var extra_joined: u8[>..] = [];
    var err:          u8[>..] = [];
    let a_nul = if is_target { raw_args_nul } else { "" };
    let e_nul = if is_target { raw_extra_nul } else { "" };
    if !kp_task_bind_args(tbl, t, a_nul, e_nul, bind_nul, extra_joined, err) {
        return kp_task_err(err[..]);
    }

    var env_nul: u8[>..] = [];
    let dotenv_rel = kp_task_slice(tbl, t.dotenv);
    if !kp_task_load_dotenv(dir, dotenv_rel, env_nul, err) {
        return kp_task_err(err[..]);
    }
    for ei in 0..t.env_count {
        let kv = tbl.envs[t.env_start + ei];
        let ek = kp_task_slice(tbl, kv.key);
        let ev_raw = kp_task_slice(tbl, kv.val);
        var ev_exp: u8[>..] = [];
        if !kp_task_expand(ev_raw, tname, exe, dir, root, hos, harch, extra_joined[..],
                           bind_nul[..], env_nul[..], ev_exp, err) {
            return kp_task_err(err[..]);
        }
        env_nul.append(ek);
        env_nul.push('=');
        env_nul.append(ev_exp[..]);
        env_nul.push(0);
    }

    var workdir: u8[>..] = [];
    let cwd_raw = kp_task_slice(tbl, t.cwd);
    if cwd_raw.len > 0 {
        var cwd_exp: u8[>..] = [];
        if !kp_task_expand(cwd_raw, tname, exe, dir, root, hos, harch, extra_joined[..],
                           bind_nul[..], env_nul[..], cwd_exp, err) {
            return kp_task_err(err[..]);
        }
        if fs_is_abs_path(cwd_exp[..]) { workdir.append(cwd_exp[..]); }
        else { fs_join_path(dir, cwd_exp[..], workdir); }
    } else {
        workdir.append(dir);
    }

    for si in 0..t.step_count {
        let raw_step = kp_task_slice(tbl, tbl.steps[t.step_start + si]);
        var expanded: u8[>..] = [];
        if !kp_task_expand(raw_step, tname, exe, dir, root, hos, harch, extra_joined[..],
                           bind_nul[..], env_nul[..], expanded, err) {
            return kp_task_err(err[..]);
        }
        var cmd = trim(expanded[..]);
        var step_quiet = global_quiet || t.quiet;
        var ignore_err = false;
        while cmd.len > 0 && (cmd[0] == '@' || cmd[0] == '-') {
            if cmd[0] == '@' { step_quiet = true; }
            else if cmd[0] == '-' { ignore_err = true; }
            cmd = trim(cmd[1..]);
        }
        if cmd.len == 0 { continue; }
        if dry_run {
            var line: u8[>..] = [];
            if cwd_raw.len > 0 { format(line, "[dry-run ", cwd_raw, "] "); }
            else { line.append("[dry-run] "); }
            line.append(cmd);
            line.push('\n');
            write_stdout(line[..]);
            flush_stdout();
            continue;
        }
        if !step_quiet {
            var echo: u8[>..] = [];
            format(echo, "==> ", cmd, "\n");
            write_stderr(echo[..]);
            flush_stderr();
        }
        let rc = kp_task_exec_shell(cmd, workdir[..], env_nul[..]);
        if rc != 0 && !ignore_err {
            return rc;
        }
    }
    return 0;
}

fn kp_task_command(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var list_mode = false;
    var show_all = false;
    var dry_run = false;
    var quiet = false;
    var show_name:      u8[>..] = [];
    var manifest_arg:   u8[>..] = [];
    var task_name:      u8[>..] = [];
    var task_args_nul:  u8[>..] = [];
    var extra_args_nul: u8[>..] = [];

    let parts = split(args_nul, 0);
    var i: i64 = 0;
    var after_dd = false;
    while i < parts.len {
        let a = parts[i];
        i += 1;
        if a.len == 0 { continue; }
        if after_dd {
            extra_args_nul.append(a);
            extra_args_nul.push(0);
            continue;
        }
        if a == "--" { after_dd = true; continue; }
        if task_name.len == 0 {
            if a == "-l" || a == "--list" { list_mode = true; continue; }
            if a == "-a" || a == "--all" { show_all = true; continue; }
            if a == "-n" || a == "--dry-run" { dry_run = true; continue; }
            if a == "-q" || a == "--quiet" { quiet = true; continue; }
            if a == "--show" {
                if i >= parts.len || parts[i].len == 0 { return kp_task_err("--show expects a task name"); }
                show_name.clear(); show_name.append(parts[i]); i += 1; continue;
            }
            if a == "-f" || a == "--manifest" {
                if i >= parts.len || parts[i].len == 0 { return kp_task_err(str(a, " expects a path")); }
                manifest_arg.clear(); manifest_arg.append(parts[i]); i += 1; continue;
            }
            if starts_with(a, "-") {
                return kp_task_err(str("unknown task option ", a, " (see k help task)"));
            }
            task_name.append(a);
        } else {
            task_args_nul.append(a);
            task_args_nul.push(0);
        }
    }

    let lookup_name = if show_name.len > 0 { show_name[..] } else { task_name[..] };
    var tbl = KpTaskTable {};
    var dir:  u8[>..] = [];
    var root: u8[>..] = [];
    var err:  u8[>..] = [];
    if !kp_task_load(manifest_arg[..], lookup_name, tbl, dir, root, err) {
        return kp_task_err(err[..]);
    }

    if list_mode {
        kp_task_print_list(tbl, dir[..], show_all);
        return 0;
    }

    if show_name.len > 0 {
        let si = kp_task_find(tbl, show_name[..]);
        if si < 0 { return kp_task_err(str("unknown task '", show_name[..], "'")); }
        kp_task_print_show(tbl, si);
        return 0;
    }

    let target_idx = if task_name.len > 0 { kp_task_find(tbl, task_name[..]) } else { kp_task_default_idx(tbl) };
    if target_idx < 0 {
        if task_name.len > 0 {
            return kp_task_err(str("unknown task '", task_name[..], "' (run k task --list)"));
        }
        return kp_task_err("no tasks defined in k.kcl");
    }

    var order: i64[>..] = [];
    if !kp_task_plan(tbl, target_idx, order, err) {
        return kp_task_err(err[..]);
    }

    var hos: u8[>..] = [];
    kp_task_host_os_norm(hos);
    var harch: u8[>..] = [];
    let _ = host_arch(harch);

    for oi in 0..order.len {
        let idx = order[oi];
        let is_target = idx == target_idx;
        let rc = kp_task_run_one(tbl, idx, is_target, exe, dir[..], root[..],
                                 hos[..], harch[..], task_args_nul[..], extra_args_nul[..],
                                 dry_run, quiet);
        if rc != 0 { return rc; }
    }
    return 0;
}
