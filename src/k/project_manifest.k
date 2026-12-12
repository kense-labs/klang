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
        if !dep && section != "package" && section != "workspace" && section != "build" && section != "test" && section != "verification" && section != "toolchain" { return false; }
        if dev { m.development = c.pos; } else if dep { m.regular = c.pos; }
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
                let value = kp_string(s, c); if !kp_safe(value) || value.len > 1023 { return false; }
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
