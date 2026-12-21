// The K standard library: `semver`: Semantic Versioning 2.0.0 parser,
// formatter, §11 precedence comparator, and version constraint matcher
// (`=`, `>=`, `<=`, `>`, `<`, `^`, `~`, `*`, comma-separated AND clauses).

namespace semver;

import std;

struct Version {
    major: i64      = 0,
    minor: i64      = 0,
    patch: i64      = 0,
    pre:   u8[..64] = "",
    build: u8[..64] = "",
}

fn is_ident_char(c: u8) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') ||
           (c >= 'a' && c <= 'z') || c == '-';
}

fn is_all_digits(s: const u8[:]) -> bool {
    if s.len == 0 { return false; }
    for i in s.len { if s[i] < '0' || s[i] > '9' { return false; } }
    return true;
}

fn parse_num_ident(s: const u8[:]) -> i64, bool {
    if s.len == 0 { return 0, false; }
    if s.len > 1 && s[0] == '0' { return 0, false; } // SemVer 2.0.0 forbids leading zeros
    var v: i64 = 0;
    for i in s.len {
        if s[i] < '0' || s[i] > '9' { return 0, false; }
        if v > 922337203685477580 { return 0, false; }
        v = v * 10 + (s[i] - '0');
    }
    return v, true;
}

fn validate_dot_idents(s: const u8[:], is_pre: bool) -> bool {
    if s.len == 0 || s.len > 64 { return false; }
    var pos: i64 = 0;
    loop {
        var end = pos;
        while end < s.len && s[end] != '.' {
            if !is_ident_char(s[end]) { return false; }
            end += 1;
        }
        let id = s[pos..end];
        if id.len == 0 { return false; }
        if is_pre && is_all_digits(id) && id.len > 1 && id[0] == '0' { return false; }
        if end >= s.len { return true; }
        pos = end + 1;
    }
}

// Strict SemVer 2.0.0 parse (`MAJOR.MINOR.PATCH[-PRERELEASE][+BUILD]`).
// Optional leading `v` is rejected to keep strict SemVer compliance.
fn parse(raw: const u8[:]) -> Version, bool {
    var s = raw;
    var build:    const u8[:] = "";
    var plus_pos: i64         = -1;
    for i in s.len { if s[i] == '+' { plus_pos = i; break; } }
    if plus_pos >= 0 {
        build = s[plus_pos + 1..];
        if !validate_dot_idents(build, false) { return Version { .. }, false; }
        s = s[..plus_pos];
    }
    var pre:      const u8[:] = "";
    var dash_pos: i64         = -1;
    for i in s.len { if s[i] == '-' { dash_pos = i; break; } }
    if dash_pos >= 0 {
        pre = s[dash_pos + 1..];
        if !validate_dot_idents(pre, true) { return Version { .. }, false; }
        s = s[..dash_pos];
    }
    var d1: i64 = -1;
    var d2: i64 = -1;
    for i in s.len {
        if s[i] == '.' {
            if d1 < 0 { d1 = i; }
            else if d2 < 0 { d2 = i; }
            else { return Version { .. }, false; }
        }
    }
    if d1 <= 0 || d2 <= d1 + 1 || d2 + 1 >= s.len { return Version { .. }, false; }
    let maj, ok1 = parse_num_ident(s[..d1]);
    let min_v, ok2 = parse_num_ident(s[d1 + 1..d2]);
    let pat, ok3 = parse_num_ident(s[d2 + 1..]);
    if !ok1 || !ok2 || !ok3 { return Version { .. }, false; }
    var v = Version { major: maj, minor: min_v, patch: pat };
    if pre.len > 0 { v.pre.append(pre); }
    if build.len > 0 { v.build.append(build); }
    return v, true;
}

fn format(v: Version, out: u8[>..]&) {
    format(out, v.major);
    out.push('.');
    format(out, v.minor);
    out.push('.');
    format(out, v.patch);
    if v.pre.len > 0 {
        out.push('-');
        out.append(v.pre[..]);
    }
    if v.build.len > 0 {
        out.push('+');
        out.append(v.build[..]);
    }
}

fn cmp_str(a: const u8[:], b: const u8[:]) -> i32 {
    let n = min(a.len, b.len);
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

// SemVer 2.0.0 §11 precedence comparison (-1, 0, 1). Build metadata is ignored.
fn cmp(a: Version, b: Version) -> i32 {
    if a.major != b.major { return if a.major < b.major { -1 } else { 1 }; }
    if a.minor != b.minor { return if a.minor < b.minor { -1 } else { 1 }; }
    if a.patch != b.patch { return if a.patch < b.patch { -1 } else { 1 }; }
    if a.pre.len == 0 && b.pre.len == 0 { return 0; }
    if a.pre.len == 0 { return 1; }  // release > pre-release
    if b.pre.len == 0 { return -1; }
    var pa: i64 = 0;
    var pb: i64 = 0;
    while pa < a.pre.len && pb < b.pre.len {
        var ea = pa;
        while ea < a.pre.len && a.pre[ea] != '.' { ea += 1; }
        var eb = pb;
        while eb < b.pre.len && b.pre[eb] != '.' { eb += 1; }
        let ia = a.pre[pa..ea];
        let ib = b.pre[pb..eb];
        let na = is_all_digits(ia);
        let nb = is_all_digits(ib);
        if na && nb {
            let va, _ = parse_num_ident(ia);
            let vb, _ = parse_num_ident(ib);
            if va != vb { return if va < vb { -1 } else { 1 }; }
        } else if na != nb {
            return if na { -1 } else { 1 }; // numeric < alphanumeric
        } else {
            let c = cmp_str(ia, ib);
            if c != 0 { return c; }
        }
        pa = if ea < a.pre.len { ea + 1 } else { a.pre.len };
        pb = if eb < b.pre.len { eb + 1 } else { b.pre.len };
    }
    if pa < a.pre.len { return 1; }
    if pb < b.pre.len { return -1; }
    return 0;
}

fn trim_sp(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

fn match_clause(v: Version, clause: const u8[:]) -> bool, bool {
    let c = trim_sp(clause);
    if c.len == 0 { return false, false; }
    if c == "*" { return true, true; }
    if c.len >= 2 && c[0] == '>' && c[1] == '=' {
        let rv, ok = parse(trim_sp(c[2..]));
        if !ok { return false, false; }
        return cmp(v, rv) >= 0, true;
    }
    if c.len >= 2 && c[0] == '<' && c[1] == '=' {
        let rv, ok = parse(trim_sp(c[2..]));
        if !ok { return false, false; }
        return cmp(v, rv) <= 0, true;
    }
    if c[0] == '>' {
        let rv, ok = parse(trim_sp(c[1..]));
        if !ok { return false, false; }
        return cmp(v, rv) > 0, true;
    }
    if c[0] == '<' {
        let rv, ok = parse(trim_sp(c[1..]));
        if !ok { return false, false; }
        return cmp(v, rv) < 0, true;
    }
    if c[0] == '=' {
        let rv, ok = parse(trim_sp(c[1..]));
        if !ok { return false, false; }
        return cmp(v, rv) == 0, true;
    }
    if c[0] == '^' {
        let rv, ok = parse(trim_sp(c[1..]));
        if !ok { return false, false; }
        if cmp(v, rv) < 0 { return false, true; }
        var hi = Version { .. };
        if rv.major > 0 { hi = Version { major: rv.major + 1 }; }
        else if rv.minor > 0 { hi = Version { minor: rv.minor + 1 }; }
        else { hi = Version { patch: rv.patch + 1 }; }
        return cmp(v, hi) < 0, true;
    }
    if c[0] == '~' {
        let rv, ok = parse(trim_sp(c[1..]));
        if !ok { return false, false; }
        let hi = Version { major: rv.major, minor: rv.minor + 1 };
        return cmp(v, rv) >= 0 && cmp(v, hi) < 0, true;
    }
    let rv, ok = parse(c);
    if !ok { return false, false; }
    return cmp(v, rv) == 0, true;
}

// Match `v` against a comma-separated AND constraint (e.g. `>=1.2.0, <2.0.0` or `^1.4.0`).
// Returns (matched, constraint_valid).
fn matches(v: Version, req: const u8[:]) -> bool, bool {
    var pos: i64 = 0;
    var all_ok = true;
    while pos <= req.len {
        var end = pos;
        while end < req.len && req[end] != ',' { end += 1; }
        let m, ok = match_clause(v, req[pos..end]);
        if !ok { return false, false; }
        if !m { all_ok = false; }
        if end >= req.len { break; }
        pos = end + 1;
    }
    return all_ok, true;
}
