import std;
import os;
import .fsutil;
import .strutil;
import .host_hooks;
import .project_graph;
import .project_manifest;

fn kp_error(s: const u8[:]) -> i64 {
    let msg = str("k: ", s, "\n"); write_stderr(msg); return 1;
}
fn kp_verify_is_smt(args: const u8[:]) -> bool {
    let parts = split(args, 0);
    for a in parts {
        if a.len == 0 { continue; }
        if a == "--solver" || a == "--timeout" || a == "--only" || a == "--json" ||
           a == "--no-cache" || a == "--freeze" || a == "--check-freeze" ||
           a == "--emit-repro" || a == "--replay" || a == "--no-mutant-check" ||
           a == "--cross-check" || a == "--stats" || a == "--sarif" ||
           a == "--proof-cert" || a == "--verify-cert" || a == "--emit-smt2" ||
           a == "--dir" || a == "--bmc" || a == "--emit-bmc" { return true; }
        if a.len >= 2 && a[a.len - 2] == '.' && a[a.len - 1] == 'k' { return true; }
    }
    return false;
}
fn kp_verb(verb: const u8[:], args: const u8[:]) -> bool {
    if verb == "verify" && kp_verify_is_smt(args) { return false; }
    for cmd in ["lock", "add", "remove", "install", "tree", "vendor", "audit", "verify", "publish"] {
        if cmd == verb { return true; }
    }
    return verb == "update" && sh_nul_contains(args, "--deps");
}
fn kp_edit(project: const u8[:], remove: bool, args: const u8[:], err: u8[>..]&) -> bool {
    var base = str(""); if !kp_workspace(project, base, err) { return false; }
    let ticket = kp_guard(base, err); if ticket < 0 { return false; }
    defer klang_sh_host_lock_release(ticket);
    var dev = false; var local = false; var name = str(""); var source = str(""); var rule = str(""); var pin = str("");
    let parts = split(args, 0); var i = 0;
    while i < parts.len {
        let a = parts[i]; i += 1; if a.len == 0 { continue; }
        if a == "--dev" { dev = true; continue; }
        if a[0] != '-' && source.len == 0 { source.append(a); continue; }
        if i >= parts.len || !kp_safe(parts[i]) { return kp_fail(err, "expected option value"); }
        if a == "--name" && name.len == 0 { name.append(parts[i]); }
        else if (a == "--path" || a == "--git") && source.len == 0 { local = a == "--path"; source.append(parts[i]); }
        else if a == "--version" && rule.len == 0 { rule.append(parts[i]); }
        else if a == "--ref" && pin.len == 0 { pin.append(parts[i]); }
        else { return kp_fail(err, "invalid dependency option"); }
        i += 1;
    }
    if !kp_safe(source) { return kp_fail(err, "expected a dependency"); }
    if remove { name.clear(); name.append(source); }
    else if name.len == 0 {
        let file = fs_filename_of(source);
        var start = if starts_with(file, "k-") { 2 } else { 0 };
        let end = if ends_with(file, ".git") { file.len - 4 } else { file.len };
        while start < end { let c = file[start]; name.push(if c == '-' { 95 } else { c }); start += 1; }
    }
    if !kp_ident(name) { return kp_fail(err, "invalid module name; use --name"); }
    let file = kp_join(project, "k.kcl"); var text = str(""); var next = str("");
    var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = [];
    if !read_file(file, text) || !kp_parse(text, m, deps, members, err) { return false; }
    for d in deps { if d.name[..] == name[..] {
        if !remove { return kp_fail(err, "dependency already exists"); }
        next.append(text[..d.start]); next.append(text[d.end..]);
    } }
    if remove && next.len == 0 { return kp_fail(err, "unknown dependency"); }
    if !remove {
        let pos = if dev { m.development } else { m.regular };
        if pos < 0 { format(next, text, "\n", if dev { "dev_dependencies" } else { "dependencies" }, " {"); }
        else { next.append(text[..pos]); }
        format(next, "\n    ", name, " = { ", if local { "path" } else { "git" }, " = \"", source, "\"");
        if rule.len > 0 { format(next, " version = \"", rule, "\""); }
        if pin.len > 0 || (!local && rule.len == 0) { format(next, " ref = \"", if pin.len > 0 { pin[..] } else { "main" }, "\""); }
        next.append(" }\n");
        if pos < 0 { next.append("}\n"); } else { next.append(text[pos..]); }
    }
    var check = KpMeta { .. }; deps.clear(); members.clear();
    if !kp_parse(next, check, deps, members, err) { return false; }
    var current = str("");
    if !read_file(file, current) || current[..] != text[..] || !write_file_atomic(file, next) { return kp_fail(err, "cannot replace changed manifest"); }
    write_stdout("Updated k.kcl. Run k lock to resolve dependencies.\n"); return true;
}
fn kp_run(exe: const u8[:], file: const u8[:], model: bool, offline: bool) -> i64 {
    var cmd = str(exe, "\0run\0--project-test\0--locked\0");
    if offline { cmd.append("--offline\0"); }
    format(cmd, file, "\0\0"); var output = str("");
    let code, flags = fs_run_proc_capture_ex(cmd, false, 120000, 33554432, output, true);
    if flags != 1 || code != 0 { write_stderr(output); return kp_error(str("failed to run ", file)); }
    if !model { write_stdout(output); return 0; }
    var count = 0;
    for line in split(output, 10) {
        if line.len == 0 { continue; }
        let row = split(line, 32); let index = str(count);
        if row.len != 4 || row[0] != index[..] || (row[1] != "0" && row[1] != "1") || row[1] != row[2] || row[3] != "1" {
            return kp_error(str("invalid or failing verification row: ", line)); }
        count += 1;
    }
    if count == 0 { return kp_error("empty verification evidence"); }
    let msg = str(count, " verification rows passed\n"); write_stdout(msg); return 0;
}
fn kp_publish(exe: const u8[:], project: const u8[:], m: KpMeta&, dry: bool, err: u8[>..]&, building: bool = false, locked: bool = true) -> bool {
    if !kp_ident(m.name) { return kp_fail(err, "local publication requires a module identifier"); }
    let entry = str(project, "/", m.name, ".k");
    if stat_kind(entry, false) != 1 { return kp_fail(err, "missing library module"); }
    var cmd = str(exe, "\0check\0--offline\0");
    if locked { cmd.append("--locked\0"); }
    format(cmd, entry, "\0\0"); var log = str("");
    let code, flags = fs_run_proc_capture(cmd, 120000, 4194304, log);
    if flags != 1 || code != 0 { return kp_fail(err, str("library check failed\n", log)); }
    var home = str(""); fs_klang_home(home);
    let dir = if building { str(project, "/build/", m.name) } else { str(home, "/registry/", m.name) };
    if starts_with(dir, project) && !building { return kp_fail(err, "registry inside package"); }
    var tmp = str(""); var sha = str("");
    if !kp_content(project, "", sha, err) { return false; }
    let dest = if building { str(dir, "/", m.version, "-", sha) } else { kp_join(dir, m.version) };
    let msg = str("Local package ", dest, " SHA-256 ", sha, "\n");
    if dry { write_stdout(msg); return true; }
    if building && stat_kind(dest, false) == 2 {
        var previous = str(""); if !kp_content(dest, "", previous, err) || previous[..] != sha[..] { return kp_fail(err, "modified source artifact"); }
        write_stdout(msg); return true;
    }
    if stat_kind(dest, false) != 0 || !fs_make_dirs(dir) || !fs_make_temp_dir_in(dir, "stage-", tmp) { return kp_fail(err, "cannot stage local version or already published"); }
    defer fs_remove_all(tmp);
    var copied = str("");
    if !kp_content(project, tmp, copied, err) || sha[..] != copied[..] || klang_sh_host_rename(tmp, dest) == 0 { return kp_fail(err, "cannot publish local version"); }
    write_stdout(msg); return true;
}
fn kp_command(exe: const u8[:], verb: const u8[:], args: const u8[:]) -> i64 {
    var project = str(""); var err = str("");
    if !kp_discover(".", project) { return kp_error("missing k.kcl"); }
    if verb == "add" || verb == "remove" {
        if !kp_edit(project, verb == "remove", args, err) { return kp_error(err); } return 0;
    }
    var mode = KpMode { offline: verb == "audit" || verb == "verify" || verb == "publish", tree: verb == "tree", vendor: verb == "vendor", refresh: verb == "update", .. };
    var dry = false; var locked = false;
    for a in split(args, 0) {
        if a.len == 0 || (verb == "update" && a == "--deps") { continue; }
        if a == "--offline" { mode.offline = true; }
        else if a == "--locked" { locked = true; }
        else if a == "--dry-run" && verb == "publish" { dry = true; }
        else { return kp_error(str("unknown option ", a)); }
    }
    var base = str(""); if !kp_workspace(project, base, err) { return kp_error(err); }
    let lock = kp_join(base, "k.lock");
    if locked && mode.refresh { return kp_error("cannot refresh with --locked"); }
    mode.write = !locked && (verb == "lock" || mode.refresh || (verb == "install" && !file_exists(lock)));
    mode.strict = !mode.write;
    var nodes: KpNode[>..<] = [];
    if !kp_resolve(project, mode, nodes, err) { return kp_error(err); }
    if verb == "verify" || verb == "publish" {
        var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = [];
        if !kp_read(project, m, deps, members, err) { return kp_error(err); }
        if verb == "publish" { if !kp_publish(exe, project, m, dry, err) { return kp_error(err); } return 0; }
        let test = str(project, "/", if m.tests.len > 0 { m.tests[..] } else { "tests" }, "/e2e.k");
        let model = str(project, "/", if m.verification.len > 0 { m.verification[..] } else { "verification" }, "/model.k");
        if kp_run(exe, test, false, true) != 0 { return 1; }
        return kp_run(exe, model, true, true);
    }
    if !mode.tree { write_stdout("Dependency graph verified\n"); } return 0;
}
