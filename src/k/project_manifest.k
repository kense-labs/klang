// Declarative KCL project grammar. No expression evaluation or environment expansion.
import std;
import os;
import .fsutil;
import .sha256;

struct KpMeta {
    snapshot: u8[..64]   = "",
    name:     u8[..127]  = "", version: u8[..127] = "", toolchain: u8[..127] = "",
    entry:    u8[..1023] = "", output: u8[..1023] = "",
    tests:    u8[..1023] = "", verification: u8[..1023] = "",
    regular:  i64        = -1, development: i64 = -1, workspace: bool = false,
    has_caps: bool       = false, caps_mask: u32 = 0,
}
struct KpDep {
    name:  u8[..127] = "", source: u8[..1023] = "", rule: u8[..255] = "", pin: u8[..255] = "",
    local: bool      = false, dev: bool = false, start: i64 = 0, end: i64 = 0,
}
struct KpMember { path: u8[..1023] = "" }
struct KpCursor { pos: i64 = 0, line: i64 = 1 }

fn kp_safe(s: const u8[:]) -> bool {
    if s.len == 0 { return false; }
    for c in s { if c < 32 || c == 127 || c == 34 || c == 92 { return false; } }
    return true;
}
fn kp_ident(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 127 || ascii::is_digit(s[0]) { return false; }
    for c in s { if !ascii::is_alnum(c) && c != 95 { return false; } }
    return true;
}
fn kp_skip(s: const u8[:], c: KpCursor&) {
    while c.pos < s.len {
        let ch = s[c.pos];
        if ch == 35 || starts_with(s[c.pos..], "//") {
            while c.pos < s.len && s[c.pos] != 10 { c.pos += 1; }
        } else if contains(" \n\r\t", ch) {
            if ch == 10 { c.line += 1; } c.pos += 1;
        } else { break; }
    }
}
fn kp_take(s: const u8[:], c: KpCursor&, ch: u8) -> bool {
    kp_skip(s, c);
    if c.pos >= s.len || s[c.pos] != ch { return false; }
    c.pos += 1; return true;
}
fn kp_key(s: const u8[:], c: KpCursor&) -> const u8[:] {
    kp_skip(s, c); let p = c.pos;
    while c.pos < s.len && (ascii::is_alnum(s[c.pos]) || s[c.pos] == '_') { c.pos += 1; }
    return s[p..c.pos];
}
fn kp_string(s: const u8[:], c: KpCursor&) -> const u8[:] {
    if !kp_take(s, c, 34) { return ""; }
    let p = c.pos;
    while c.pos < s.len && s[c.pos] != 34 { c.pos += 1; }
    if c.pos == s.len { return ""; }
    c.pos += 1; return s[p..c.pos - 1];
}
fn kp_separator(s: const u8[:], c: KpCursor&) {
    if !kp_take(s, c, ',') { kp_take(s, c, ';'); }
}
// Adapted from kense-labs/k-build-semver (MIT), see project notice.

fn kp_numeric(s: const u8[:]) -> bool { if s.len == 0 { return false; } for c in s { if !ascii::is_digit(c) { return false; } } return true; }
fn kp_labels(s: const u8[:], pre: bool) -> bool {
    if s.len == 0 { return false; }
    for x in split(s, '.') { if x.len == 0 || (pre && x.len > 1 && x[0] == '0' && kp_numeric(x)) { return false; }
        for c in x { if !ascii::is_alnum(c) && c != '-' { return false; } } } return true;
}
fn kp_valid(s: const u8[:]) -> bool {
    let body, build, b = split_once(s, '+'); if b && !kp_labels(build, false) { return false; }
    let core, pre, p = split_once(body, '-'); if p && !kp_labels(pre, true) { return false; }
    let parts = split(core, '.'); if parts.len != 3 { return false; }
    for x in parts { if !kp_numeric(x) || (x.len > 1 && x[0] == '0') { return false; } }
    return true;
}
fn kp_compare_part(a: const u8[:], b: const u8[:]) -> i64 {
    let x = kp_numeric(a); let y = kp_numeric(b); if x != y { return if x { -1 } else { 1 }; }
    if x { if a.len < b.len { return -1; } if a.len > b.len { return 1; } }
    for i in min(a.len, b.len) { if a[i] != b[i] { return if a[i] < b[i] { -1 } else { 1 }; } }
    return sign(a.len - b.len);
}
fn kp_compare(a: const u8[:], b: const u8[:]) -> i64 {
    if !kp_valid(a) || !kp_valid(b) { return -2; }
    let u, ba, ha = split_once(a, '+'); let v, bb, hb = split_once(b, '+');
    let ca, pa, x = split_once(u, '-'); let cb, pb, y = split_once(v, '-');
    let f = split(ca, '.'); let g = split(cb, '.');
    for i in 3 { let c = kp_compare_part(f[i], g[i]); if c != 0 { return c; } }
    if x != y { return if x { -1 } else { 1 }; }
    let p = split(pa, '.'); let q = split(pb, '.'); for i in min(p.len, q.len) { let c = kp_compare_part(p[i], q[i]); if c != 0 { return c; } }
    return sign(p.len - q.len);
}
fn kp_matches(rule: const u8[:], v: const u8[:]) -> bool {
    for op in [">=", "<=", ">", "<", "="] { if starts_with(rule, op) {
        let c = kp_compare(v, rule[op.len..]); if c == -2 { return false; }
        return (c == 0 && contains(op, '=')) || (c > 0 && op[0] == '>') || (c < 0 && op[0] == '<');
    } }
    return kp_compare(v, rule) == 0;
}

fn kp_rule(rule: const u8[:]) -> bool {
    if rule.len == 0 || rule == "*" { return true; }
    for op in ["<=", ">=", "<", ">", "=", "^", "~"] {
        if starts_with(rule, op) { return kp_valid(rule[op.len..]); }
    }
    return kp_valid(rule);
}
fn kp_accept(rule: const u8[:], v: const u8[:]) -> bool {
    if !kp_valid(v) { return false; }
    let release, build, has = split_once(v, '+');
    if contains(release, 45) {
        var i = 0; while i < rule.len && !ascii::is_digit(rule[i]) { i += 1; }
        let base, tail, pre = split_once(rule[i..], '-');
        let core, rest, ok = split_once(release, '-');
        if !pre || core != base { return false; }
    }
    if rule.len == 0 || rule == "*" { return true; }
    if rule[0] != '^' && rule[0] != '~' { return kp_matches(rule, v); }
    let floor = rule[1..]; if kp_compare(v, floor) < 0 { return false; }
    let f = split(floor, '.'); let a = split(v, '.');
    if f[0] != a[0] { return false; }
    if rule[0] == '^' && f[0] != "0" { return true; }
    if f[1] != a[1] { return false; }
    if rule[0] == '~' || f[1] != "0" { return true; }
    let left, extra, b = split_once(floor, '+'); let core, pre, p = split_once(left, '-');
    let actual, tail, h = split_once(release, '-'); return core == actual;
}
fn kp_dependency(s: const u8[:], c: KpCursor&, d: KpDep&) -> bool {
    if !kp_take(s, c, '=') || !kp_take(s, c, '{') { return false; }
    while !kp_take(s, c, '}') {
        let key = kp_key(s, c); if !kp_take(s, c, '=') { return false; }
        let v = kp_string(s, c); if !kp_safe(v) { return false; }
        if (key == "path" || key == "git") && d.source.len == 0 && v.len <= 1023 {
            d.source = v; d.local = key == "path";
        } else if key == "version" && d.rule.len == 0 && v.len <= 255 && kp_rule(v) { d.rule = v; }
        else if key == "ref" && d.pin.len == 0 && v.len <= 255 { d.pin = v; }
        else { return false; }
        kp_separator(s, c);
    }
    if d.source.len == 0 { return false; }
    if d.local { return d.pin.len == 0; }
    return d.source[0] != '-' && ((d.pin.len > 0 && d.pin[0] != '-' && d.rule.len == 0) || (d.pin.len == 0 && d.rule.len > 0));
}
pure fn kp_cap_bit(tok: const u8[:]) -> u32
    ensures valid_bit: result <= 512
{
    if tok == "Fs" { return 1; }
    if tok == "Net" { return 2; }
    if tok == "Clock" { return 4; }
    if tok == "Rand" { return 8; }
    if tok == "Env" { return 16; }
    if tok == "Proc" { return 32; }
    if tok == "Console" { return 64; }
    if tok == "Threads" { return 128; }
    if tok == "Ffi" { return 256; }
    if tok == "Async" { return 512; }
    return 0;
}

fn kp_parse_caps_csv(raw: const u8[:], out_mask: u32&) -> bool {
    out_mask = 0;
    var i: i64 = 0;
    while i < raw.len {
        while i < raw.len && (raw[i] == ' ' || raw[i] == '\t') { i += 1; }
        if i >= raw.len { break; }
        let start = i;
        while i < raw.len && raw[i] != ',' { i += 1; }
        var end = i;
        while end > start && (raw[end - 1] == ' ' || raw[end - 1] == '\t') { end -= 1; }
        if end == start { return false; }
        let bit = kp_cap_bit(raw[start..end]);
        if bit == 0 { return false; }
        out_mask = out_mask | bit;
        if i < raw.len && raw[i] == ',' {
            i += 1;
            var j = i;
            while j < raw.len && (raw[j] == ' ' || raw[j] == '\t') { j += 1; }
            if j >= raw.len { return false; }
        }
    }
    return true;
}

fn kp_parse(s: const u8[:], m: KpMeta&, deps: KpDep[>..]&, members: KpMember[>..]&, err: u8[>..]&) -> bool {
    var c = KpCursor { .. }; var seen = str("\n"); var ok = false;
    defer { if !ok { format(err, "k.kcl line ", c.line, ": invalid, duplicate or missing field"); } }
    if s.len > 1048576 || contains(s, 0) { return false; }
    loop {
        kp_skip(s, c); if c.pos == s.len { break; }
        let section = kp_key(s, c); let mark = str("\n", section, "\n");
        if section.len == 0 || find(seen, mark) >= 0 || !kp_take(s, c, '{') { return false; }
        format(seen, section, "\n");
        let dev = section == "dev_dependencies"; let dep = dev || section == "dependencies";
        if section == "tasks" { var dt = KpTaskTable {}; if !kp_parse_tasks_body(s, c, dt, err) { return false; } kp_separator(s, c); continue; }
        if !dep && section != "package" && section != "workspace" && section != "build" && section != "test" && section != "verification" && section != "toolchain" { return false; } if dev { m.development = c.pos; } else if dep { m.regular = c.pos; }
        var keys = str("\n");
        while !kp_take(s, c, '}') {
            let start = c.pos; let key = kp_key(s, c); let token = str("\n", key, "\n");
            if !kp_ident(key) || find(keys, token) >= 0 { return false; }
            format(keys, key, "\n");
            if dep {
                for d in deps { if d.name[..] == key { return false; } }
                var d = KpDep { .. }; d.name = key; d.dev = dev; d.start = start;
                if !kp_dependency(s, c, d) { format(err, "dependency ", key, " in "); return false; }
                d.end = c.pos;
                kp_separator(s, c);
                if c.pos > d.end && (s[c.pos - 1] == ',' || s[c.pos - 1] == ';') { d.end = c.pos; }
                deps.push(d); continue;
            }
            if !kp_take(s, c, '=') { return false; }
            if section == "workspace" && key == "members" {
                if !kp_take(s, c, '[') { return false; }
                m.workspace = true;
                while !kp_take(s, c, ']') {
                    let path = kp_string(s, c);
                    if path.len > 1023 || !kp_safe(path) || fs_is_abs_path(path) { return false; }
                    for part in split(path, '/') { if part == ".." || part == "." || part.len == 0 { return false; } }
                    for other in members { if other.path[..] == path { return false; } }
                    members.push(KpMember { path }); kp_take(s, c, ',');
                }
            } else {
                let p0 = c.pos;
                let value = kp_string(s, c);
                if section == "package" && key == "capabilities" {
                    if c.pos == p0 || value.len > 1023 || (value.len > 0 && !kp_safe(value)) { return false; }
                    var cmask: u32 = 0;
                    if !kp_parse_caps_csv(value, cmask) { return false; }
                    m.has_caps = true;
                    m.caps_mask = cmask;
                } else {
                    if !kp_safe(value) || value.len > 1023 { return false; }
                    if section == "package" {
                        if key == "name" && kp_package_name(value) { m.name = value; }
                        else if key == "version" && value.len <= 127 && kp_valid(value) { m.version = value; }
                        else if key != "license" && key != "description" && key != "edition" { return false; }
                    } else if section == "build" && key == "entry" { m.entry = value; }
                    else if section == "build" && key == "output" { m.output = value; }
                    else if section == "test" && key == "directory" { m.tests = value; }
                    else if section == "verification" && key == "directory" { m.verification = value; }
                    else if section == "toolchain" && key == "version" && value.len <= 127 && kp_rule(value) { m.toolchain = value; }
                    else { return false; }
                }
            }
            kp_separator(s, c);
        }
        kp_separator(s, c);
    }
    if (m.name.len == 0 || m.version.len == 0) && !(m.workspace && members.len > 0 && m.name.len == 0 && m.version.len == 0) { return false; }
    for path in [m.entry[..], m.output[..], m.tests[..], m.verification[..]] {
        if path.len == 0 { continue; }
        if fs_is_abs_path(path) { return false; }
        for component in split(path, '/') { if component == ".." { return false; } }
    }
    ok = true; return true;
}

fn kp_package_name(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 127 || name[0] == '-' || name[name.len - 1] == '-' { return false; }
    for c in name { if !ascii::is_alnum(c) && c != '_' && c != '-' { return false; } }
    return true;
}

// ---------------------------------------------------------------------------
// Declarative `tasks { ... }` block (justfile-style task recipes in k.kcl)
// Parsed strictly declaratively: zero command execution or env expansion here.
// ---------------------------------------------------------------------------

struct KpSpan {
    off: i64 = 0,
    len: i64 = 0,
}

struct KpTaskKV {
    key: KpSpan = KpSpan {},
    val: KpSpan = KpSpan {},
}

struct KpTask {
    name:       KpSpan = KpSpan {},
    desc:       KpSpan = KpSpan {},
    cwd:        KpSpan = KpSpan {},
    dotenv:     KpSpan = KpSpan {},
    quiet:      bool   = false,
    is_private: bool   = false,
    dep_start:  i64    = 0, dep_count: i64 = 0,
    arg_start:  i64    = 0, arg_count: i64 = 0,
    env_start:  i64    = 0, env_count: i64 = 0,
    os_start:   i64    = 0, os_count: i64 = 0,
    step_start: i64    = 0, step_count: i64 = 0,
}

root struct KpTaskTable {
    pool:  u8[>..]       = [],
    tasks: KpTask[>..]   = [],
    deps:  KpSpan[>..]   = [],
    args:  KpTaskKV[>..] = [],
    envs:  KpTaskKV[>..] = [],
    oses:  KpSpan[>..]   = [],
    steps: KpSpan[>..]   = [],
}

fn kp_task_pool_put(tbl: KpTaskTable&, s: const u8[:]) -> KpSpan {
    let off = tbl.pool.len;
    tbl.pool.append(s);
    return KpSpan { off: off, len: s.len };
}

fn kp_task_slice(tbl: const KpTaskTable&, sp: KpSpan) -> const u8[:] {
    if sp.off < 0 || sp.len <= 0 || sp.off + sp.len > tbl.pool.len { return ""; }
    return tbl.pool[sp.off..(sp.off + sp.len)];
}

fn kp_task_name_valid(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 127 { return false; }
    if !ascii::is_alpha(s[0]) && s[0] != '_' { return false; }
    for c in s {
        if !ascii::is_alnum(c) && c != '_' && c != '-' && c != ':' { return false; }
    }
    return true;
}

fn kp_task_key(s: const u8[:], c: KpCursor&) -> const u8[:] {
    kp_skip(s, c);
    let p = c.pos;
    while c.pos < s.len && (ascii::is_alnum(s[c.pos]) || s[c.pos] == '_' || s[c.pos] == '-' || s[c.pos] == ':') {
        c.pos += 1;
    }
    return s[p..c.pos];
}

fn kp_task_dedent(raw: const u8[:], out: u8[>..]&) {
    var start: i64 = 0;
    if starts_with(raw, "\r\n") { start = 2; }
    else if starts_with(raw, "\n") { start = 1; }
    let body = raw[start..];
    var min_ind: i64 = 1000000;
    var p:       i64 = 0;
    while p < body.len {
        var e = p;
        while e < body.len && body[e] != 10 { e += 1; }
        var ind: i64 = 0;
        while p + ind < e && (body[p + ind] == ' ' || body[p + ind] == '\t') { ind += 1; }
        if p + ind < e && body[p + ind] != '\r' {
            if ind < min_ind { min_ind = ind; }
        }
        p = if e < body.len { e + 1 } else { body.len };
    }
    if min_ind == 1000000 { min_ind = 0; }
    p = 0;
    while p < body.len {
        var e = p;
        while e < body.len && body[e] != 10 { e += 1; }
        var strip = min_ind;
        if strip > e - p { strip = e - p; }
        var is_blank = true;
        for k in p..e { if body[k] != ' ' && body[k] != '\t' && body[k] != '\r' { is_blank = false; break; } }
        if !is_blank { out.append(body[(p + strip)..e]); }
        if e < body.len { out.push('\n'); p = e + 1; } else { break; }
    }
    while out.len > 0 && (out[out.len - 1] == '\n' || out[out.len - 1] == ' ' || out[out.len - 1] == '\t') {
        out.pop();
    }
}

fn kp_task_string(s: const u8[:], c: KpCursor&, out: u8[>..]&) -> bool {
    kp_skip(s, c);
    if c.pos >= s.len { return false; }
    // Triple-quoted multi-line string: """..."""
    if starts_with(s[c.pos..], "\"\"\"") {
        c.pos += 3;
        let start = c.pos;
        while c.pos + 2 < s.len {
            if s[c.pos] == 34 && s[c.pos + 1] == 34 && s[c.pos + 2] == 34 {
                let raw = s[start..c.pos];
                c.pos += 3;
                kp_task_dedent(raw, out);
                return true;
            }
            if s[c.pos] == 10 { c.line += 1; }
            if s[c.pos] == 0 { return false; }
            c.pos += 1;
        }
        return false;
    }
    // Single-quoted raw string: '...'
    if s[c.pos] == 39 {
        c.pos += 1;
        let start = c.pos;
        while c.pos < s.len && s[c.pos] != 39 {
            if s[c.pos] == 0 || s[c.pos] == 10 || s[c.pos] == 13 { return false; }
            c.pos += 1;
        }
        if c.pos >= s.len { return false; }
        out.append(s[start..c.pos]);
        c.pos += 1;
        return true;
    }
    // Double-quoted string with minimal escapes: \" \\ \n \r \t
    if s[c.pos] != 34 { return false; }
    c.pos += 1;
    while c.pos < s.len && s[c.pos] != 34 {
        let ch = s[c.pos];
        if ch == 0 || ch == 10 || ch == 13 { return false; }
        if ch == 92 {
            c.pos += 1;
            if c.pos >= s.len { return false; }
            let esc = s[c.pos];
            if esc == 34 { out.push(34); }
            else if esc == 92 { out.push(92); }
            else if esc == 'n' { out.push(10); }
            else if esc == 'r' { out.push(13); }
            else if esc == 't' { out.push(9); }
            else { return false; }
            c.pos += 1;
            continue;
        }
        if ch < 32 && ch != 9 { return false; }
        out.push(ch);
        c.pos += 1;
    }
    if c.pos >= s.len { return false; }
    c.pos += 1;
    return true;
}

fn kp_task_bool(s: const u8[:], c: KpCursor&, out: bool&) -> bool {
    let kw = kp_key(s, c);
    if kw == "true" { out = true; return true; }
    if kw == "false" { out = false; return true; }
    return false;
}

fn kp_task_str_list(s: const u8[:], c: KpCursor&, tbl: KpTaskTable&, dst: KpSpan[>..]&, allow_single: bool) -> bool {
    kp_skip(s, c);
    if c.pos < s.len && s[c.pos] == '[' {
        c.pos += 1;
        while !kp_take(s, c, ']') {
            var item: u8[>..] = [];
            if !kp_task_string(s, c, item) { return false; }
            dst.push(kp_task_pool_put(tbl, item[..]));
            kp_separator(s, c);
        }
        return true;
    }
    if allow_single {
        var one: u8[>..] = [];
        if !kp_task_string(s, c, one) { return false; }
        dst.push(kp_task_pool_put(tbl, one[..]));
        return true;
    }
    return false;
}

fn kp_task_os_valid(v: const u8[:]) -> bool {
    return v == "macos" || v == "darwin" || v == "linux" || v == "windows" || v == "unix" || v == "posix";
}

fn kp_parse_task_entry(s: const u8[:], c: KpCursor&, name: const u8[:], tbl: KpTaskTable&, err: u8[>..]&) -> bool {
    var t = KpTask {
        name:       kp_task_pool_put(tbl, name),
        is_private: starts_with(name, "_"),
        ..
    };
    kp_skip(s, c);
    if c.pos >= s.len { return false; }

    // 1. Shorthand string recipe: name = "cmd" / 'cmd' / """..."""
    if s[c.pos] == 34 || s[c.pos] == 39 {
        var cmd: u8[>..] = [];
        if !kp_task_string(s, c, cmd) || trim(cmd[..]).len == 0 { return false; }
        t.step_start = tbl.steps.len;
        tbl.steps.push(kp_task_pool_put(tbl, cmd[..]));
        t.step_count = 1;
        tbl.tasks.push(t);
        return true;
    }
    // 2. Shorthand list recipe: name = ["cmd1", "cmd2"]
    if s[c.pos] == '[' {
        t.step_start = tbl.steps.len;
        if !kp_task_str_list(s, c, tbl, tbl.steps, false) { return false; }
        t.step_count = tbl.steps.len - t.step_start;
        if t.step_count == 0 { return false; }
        tbl.tasks.push(t);
        return true;
    }
    // 3. Structured recipe: name = { desc = ..., deps = [...], args = [...], env = {...}, cwd = ..., run = ... }
    if !kp_take(s, c, '{') { return false; }
    var seen = str("\n");
    var tmp_deps:  KpSpan[>..]   = [];
    var tmp_args:  KpTaskKV[>..] = [];
    var tmp_envs:  KpTaskKV[>..] = [];
    var tmp_oses:  KpSpan[>..]   = [];
    var tmp_steps: KpSpan[>..]   = [];
    while !kp_take(s, c, '}') {
        let field = kp_key(s, c);
        let mark = str("\n", field, "\n");
        if field.len == 0 || find(seen, mark) >= 0 || !kp_take(s, c, '=') { return false; }
        format(seen, field, "\n");
        if field == "desc" {
            var v: u8[>..] = [];
            if !kp_task_string(s, c, v) { return false; }
            t.desc = kp_task_pool_put(tbl, v[..]);
        } else if field == "cwd" {
            var v: u8[>..] = [];
            if !kp_task_string(s, c, v) || v.len == 0 { return false; }
            t.cwd = kp_task_pool_put(tbl, v[..]);
        } else if field == "quiet" {
            var b = false;
            if !kp_task_bool(s, c, b) { return false; }
            t.quiet = b;
        } else if field == "private" {
            var b = false;
            if !kp_task_bool(s, c, b) { return false; }
            if b { t.is_private = true; }
        } else if field == "dotenv" {
            kp_skip(s, c);
            if c.pos < s.len && (s[c.pos] == 34 || s[c.pos] == 39) {
                var v: u8[>..] = [];
                if !kp_task_string(s, c, v) { return false; }
                t.dotenv = kp_task_pool_put(tbl, v[..]);
            } else {
                var b = false;
                if !kp_task_bool(s, c, b) { return false; }
                if b { t.dotenv = kp_task_pool_put(tbl, ".env"); }
            }
        } else if field == "deps" {
            if !kp_task_str_list(s, c, tbl, tmp_deps, true) { return false; }
            for sp in tmp_deps {
                if !kp_task_name_valid(kp_task_slice(tbl, sp)) { return false; }
            }
        } else if field == "os" {
            if !kp_task_str_list(s, c, tbl, tmp_oses, true) { return false; }
            for sp in tmp_oses {
                if !kp_task_os_valid(kp_task_slice(tbl, sp)) { return false; }
            }
        } else if field == "run" {
            if !kp_task_str_list(s, c, tbl, tmp_steps, true) { return false; }
        } else if field == "args" {
            var raw_args: KpSpan[>..] = [];
            if !kp_task_str_list(s, c, tbl, raw_args, true) { return false; }
            var seen_arg = str("\n");
            for sp in raw_args {
                let spec = kp_task_slice(tbl, sp);
                let pname, pdef, has_def = split_once(spec, '=');
                if !kp_ident(pname) { return false; }
                let amark = str("\n", pname, "\n");
                if find(seen_arg, amark) >= 0 { return false; }
                format(seen_arg, pname, "\n");
                let ksp = kp_task_pool_put(tbl, pname);
                let vsp = if has_def { kp_task_pool_put(tbl, pdef) } else { KpSpan { off: -1, len: 0 } };
                tmp_args.push(KpTaskKV { key: ksp, val: vsp });
            }
        } else if field == "env" {
            if !kp_take(s, c, '{') { return false; }
            var seen_env = str("\n");
            while !kp_take(s, c, '}') {
                let ek = kp_key(s, c);
                let emark = str("\n", ek, "\n");
                if !kp_ident(ek) || find(seen_env, emark) >= 0 || !kp_take(s, c, '=') { return false; }
                format(seen_env, ek, "\n");
                var ev: u8[>..] = [];
                if !kp_task_string(s, c, ev) { return false; }
                tmp_envs.push(KpTaskKV { key: kp_task_pool_put(tbl, ek), val: kp_task_pool_put(tbl, ev[..]) });
                kp_separator(s, c);
            }
        } else {
            format(err, "unknown task field '", field, "' in ");
            return false;
        }
        kp_separator(s, c);
    }
    if tmp_steps.len == 0 && tmp_deps.len == 0 {
        format(err, "task '", name, "' needs 'run' or 'deps' in ");
        return false;
    }
    t.dep_start = tbl.deps.len;   for x in tmp_deps { tbl.deps.push(x); } t.dep_count = tmp_deps.len;
    t.arg_start = tbl.args.len;   for x in tmp_args { tbl.args.push(x); } t.arg_count = tmp_args.len;
    t.env_start = tbl.envs.len;   for x in tmp_envs { tbl.envs.push(x); } t.env_count = tmp_envs.len;
    t.os_start = tbl.oses.len;    for x in tmp_oses { tbl.oses.push(x); } t.os_count = tmp_oses.len;
    t.step_start = tbl.steps.len; for x in tmp_steps { tbl.steps.push(x); } t.step_count = tmp_steps.len;
    tbl.tasks.push(t);
    return true;
}

fn kp_parse_tasks_body(s: const u8[:], c: KpCursor&, tbl: KpTaskTable&, err: u8[>..]&) -> bool {
    var seen_tasks = str("\n");
    while !kp_take(s, c, '}') {
        let name = kp_task_key(s, c);
        let mark = str("\n", name, "\n");
        if !kp_task_name_valid(name) || find(seen_tasks, mark) >= 0 || !kp_take(s, c, '=') {
            return false;
        }
        format(seen_tasks, name, "\n");
        if !kp_parse_task_entry(s, c, name, tbl, err) { return false; }
        kp_separator(s, c);
    }
    return true;
}

// Parse `tasks { ... }` from a k.kcl manifest (also accepts standalone tasks-only k.kcl files).
fn kp_parse_manifest_tasks(s: const u8[:], tbl: KpTaskTable&, err: u8[>..]&) -> bool {
    var c = KpCursor { .. };
    var seen = str("\n");
    var ok = false;
    defer { if !ok { format(err, "k.kcl line ", c.line, ": invalid task definition"); } }
    if s.len > 1048576 || contains(s, 0) { return false; }
    var m = KpMeta { .. };
    var deps:    KpDep[>..]    = [];
    var members: KpMember[>..] = [];
    loop {
        kp_skip(s, c);
        if c.pos == s.len { break; }
        let section = kp_key(s, c);
        let mark = str("\n", section, "\n");
        if section.len == 0 || find(seen, mark) >= 0 || !kp_take(s, c, '{') { return false; }
        format(seen, section, "\n");
        if section == "tasks" {
            if !kp_parse_tasks_body(s, c, tbl, err) { return false; }
            kp_separator(s, c);
            continue;
        }
        // Validate any non-tasks sections identically to kp_parse.
        let dev = section == "dev_dependencies";
        let dep = dev || section == "dependencies";
        if !dep && section != "package" && section != "workspace" && section != "build" &&
           section != "test" && section != "verification" && section != "toolchain" {
            return false;
        }
        var keys = str("\n");
        while !kp_take(s, c, '}') {
            let key = kp_key(s, c);
            let token = str("\n", key, "\n");
            if !kp_ident(key) || find(keys, token) >= 0 { return false; }
            format(keys, key, "\n");
            if dep {
                var d = KpDep { .. }; d.name = key; d.dev = dev;
                if !kp_dependency(s, c, d) { return false; }
                deps.push(d);
                kp_separator(s, c);
                continue;
            }
            if !kp_take(s, c, '=') { return false; }
            if section == "workspace" && key == "members" {
                if !kp_take(s, c, '[') { return false; }
                while !kp_take(s, c, ']') {
                    let p = kp_string(s, c);
                    if !kp_safe(p) { return false; }
                    members.push(KpMember { path: p });
                    kp_take(s, c, ',');
                }
            } else {
                let v = kp_string(s, c);
                if !kp_safe(v) { return false; }
                let _ = m.workspace;
            }
            kp_separator(s, c);
        }
        kp_separator(s, c);
    }
    ok = true;
    return true;
}
