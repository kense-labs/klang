// The K standard library: `path`: cross-platform lexical path manipulation,
// traversal-safe joins (`safe_join`), relative path computation, and linear-time
// glob pattern matching (zero OS I/O, works identically on POSIX, Windows, and WASI).

namespace path;

import std;

fn is_sep(c: u8) -> bool { return c == '/' || c == '\\'; }

fn is_ascii_alpha(c: u8) -> bool {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

// Returns true if `p` starts with a Windows drive prefix like `C:` or `c:`.
fn has_drive(p: const u8[:]) -> bool {
    return p.len >= 2 && is_ascii_alpha(p[0]) && p[1] == ':';
}

// Returns true if `p` is an absolute POSIX path (`/foo`) or Windows drive path (`C:/foo`, `C:\foo`).
fn is_abs(p: const u8[:]) -> bool {
    if p.len == 0 { return false; }
    if is_sep(p[0]) { return true; }
    return p.len >= 3 && has_drive(p) && is_sep(p[2]);
}

// Appends the lexically cleaned POSIX-normalized form of `p` to `out`.
// Collapses repeated separators, resolves `.` and `..`, converts `\` to `/`,
// and preserves leading `/` or Windows drive prefixes (`C:/...`).
fn clean(p: const u8[:], out: u8[>..]&) {
    if p.len == 0 {
        out.push('.');
        return;
    }
    var pos: i64 = 0;
    var has_drv = false;
    var drv: u8 = 0;
    if has_drive(p) {
        has_drv = true;
        drv = p[0];
        pos = 2;
    }
    let rooted = pos < p.len && is_sep(p[pos]);
    var seg_starts: i64[>..] = [];
    var seg_lens:   i64[>..] = [];
    var up_count:   i64      = 0;
    while pos < p.len {
        while pos < p.len && is_sep(p[pos]) { pos += 1; }
        if pos >= p.len { break; }
        let start = pos;
        while pos < p.len && !is_sep(p[pos]) { pos += 1; }
        let slen = pos - start;
        let seg = p[start..pos];
        if seg == "." {
            continue;
        }
        if seg == ".." {
            if seg_starts.len > 0 {
                seg_starts.pop();
                seg_lens.pop();
            } else if !rooted {
                up_count += 1;
            }
            continue;
        }
        seg_starts.push(start);
        seg_lens.push(slen);
    }
    if has_drv {
        out.push(drv);
        out.push(':');
    }
    if rooted {
        out.push('/');
    }
    var wrote = false;
    for i in up_count {
        if wrote { out.push('/'); }
        out.append("..");
        wrote = true;
    }
    for i in seg_starts.len {
        if wrote { out.push('/'); }
        let s = seg_starts[i];
        out.append(p[s..s + seg_lens[i]]);
        wrote = true;
    }
    if !wrote && !rooted {
        out.push('.');
    }
}

// Joins two path components and appends the cleaned result to `out`.
// If `b` is absolute, `b` replaces `a`.
fn join(a: const u8[:], b: const u8[:], out: u8[>..]&) {
    if b.len == 0 {
        clean(a, out);
        return;
    }
    if a.len == 0 || is_abs(b) {
        clean(b, out);
        return;
    }
    var combined: u8[>..] = [];
    combined.append(a);
    if !is_sep(a[a.len - 1]) { combined.push('/'); }
    combined.append(b);
    clean(combined[..], out);
}

// Joins three path components and appends the cleaned result to `out`.
fn join3(a: const u8[:], b: const u8[:], c: const u8[:], out: u8[>..]&) {
    var ab: u8[>..] = [];
    join(a, b, ab);
    join(ab[..], c, out);
}

// Security-hardened join: resolves `rel` beneath `root` and appends the cleaned path to `out`.
// Rejects NUL bytes, absolute `rel` paths, Windows drive prefixes in `rel`, and any `..`
// traversal that would escape `root`. Leaves `out` unchanged on failure.
fn safe_join(root: const u8[:], rel: const u8[:], out: u8[>..]&) -> bool {
    if root.len == 0 { return false; }
    for i in root.len { if root[i] == 0 { return false; } }
    for i in rel.len { if rel[i] == 0 { return false; } }
    if is_abs(rel) || has_drive(rel) { return false; }
    var clean_rel: u8[>..] = [];
    clean(rel, clean_rel);
    if clean_rel[..] == ".." || (clean_rel.len >= 3 && clean_rel[0..3] == "../") {
        return false;
    }
    var clean_root: u8[>..] = [];
    clean(root, clean_root);
    if clean_rel[..] == "." {
        out.append(clean_root[..]);
        return true;
    }
    out.append(clean_root[..]);
    if clean_root[clean_root.len - 1] != '/' { out.push('/'); }
    out.append(clean_rel[..]);
    return true;
}

// Returns the last path element (trailing separators stripped), or "." for empty paths.
fn base(p: const u8[:]) -> const u8[:] {
    var end = p.len;
    while end > 0 && is_sep(p[end - 1]) { end -= 1; }
    if end == 0 {
        return if p.len > 0 { "/" } else { "." };
    }
    var i = end;
    while i > 0 && !is_sep(p[i - 1]) { i -= 1; }
    return p[i..end];
}

// Returns all but the last element of `p` (a slice of `p`, or "." / "/").
fn dir(p: const u8[:]) -> const u8[:] {
    var end = p.len;
    while end > 0 && is_sep(p[end - 1]) { end -= 1; }
    if end == 0 {
        return if p.len > 0 { "/" } else { "." };
    }
    var i = end;
    while i > 0 && !is_sep(p[i - 1]) { i -= 1; }
    if i == 0 { return "."; }
    var d_end = i;
    while d_end > 1 && is_sep(p[d_end - 1]) { d_end -= 1; }
    return p[..d_end];
}

// Returns the file extension including the leading '.' (e.g. ".tar.gz" -> ".gz"),
// or "" if there is no extension (dotfiles like ".bashrc" have no extension).
fn ext(p: const u8[:]) -> const u8[:] {
    let b = base(p);
    var i = b.len - 1;
    while i > 0 {
        if b[i] == '.' { return b[i..]; }
        i -= 1;
    }
    return "";
}

// Returns the file name without its final extension (e.g. "a/b.txt" -> "b").
fn stem(p: const u8[:]) -> const u8[:] {
    let b = base(p);
    let e = ext(b);
    return b[..b.len - e.len];
}

// Appends `p` with its extension replaced by `new_ext` (empty removes the extension).
fn with_ext(p: const u8[:], new_ext: const u8[:], out: u8[>..]&) {
    let e = ext(p);
    var end = p.len;
    while end > 0 && is_sep(p[end - 1]) { end -= 1; }
    out.append(p[..end - e.len]);
    if new_ext.len > 0 {
        if new_ext[0] != '.' { out.push('.'); }
        out.append(new_ext);
    }
}

// Computes a relative path from `base_p` to `target_p` (both must be both absolute or both relative).
fn relative(base_p: const u8[:], target_p: const u8[:], out: u8[>..]&) -> bool {
    var cb: u8[>..] = [];
    var ct: u8[>..] = [];
    clean(base_p, cb);
    clean(target_p, ct);
    if is_abs(cb[..]) != is_abs(ct[..]) { return false; }
    if has_drive(cb[..]) != has_drive(ct[..]) { return false; }
    if has_drive(cb[..]) && cb[0] != ct[0] { return false; }
    var b_starts: i64[>..] = [];
    var b_lens:   i64[>..] = [];
    var t_starts: i64[>..] = [];
    var t_lens:   i64[>..] = [];
    var i:        i64      = if has_drive(cb[..]) { 2 } else { 0 };
    while i < cb.len {
        while i < cb.len && cb[i] == '/' { i += 1; }
        let s = i;
        while i < cb.len && cb[i] != '/' { i += 1; }
        if i > s && cb[s..i] != "." { b_starts.push(s); b_lens.push(i - s); }
    }
    i = if has_drive(ct[..]) { 2 } else { 0 };
    while i < ct.len {
        while i < ct.len && ct[i] == '/' { i += 1; }
        let s = i;
        while i < ct.len && ct[i] != '/' { i += 1; }
        if i > s && ct[s..i] != "." { t_starts.push(s); t_lens.push(i - s); }
    }
    var common: i64 = 0;
    while common < b_starts.len && common < t_starts.len {
        let bs = b_starts[common];
        let ts = t_starts[common];
        if cb[bs..bs + b_lens[common]] != ct[ts..ts + t_lens[common]] { break; }
        common += 1;
    }
    if common < b_starts.len && cb[b_starts[common]..b_starts[common] + b_lens[common]] == ".." {
        return false;
    }
    var wrote = false;
    for k in common..b_starts.len {
        if wrote { out.push('/'); }
        out.append("..");
        wrote = true;
    }
    for k in common..t_starts.len {
        if wrote { out.push('/'); }
        let ts = t_starts[k];
        out.append(ct[ts..ts + t_lens[k]]);
        wrote = true;
    }
    if !wrote { out.push('.'); }
    return true;
}

// Helper for `[abc]` / `[a-z]` / `[!a-z]` character class matching at `pat[pi] == '['`.
// Returns (matched, next_pat_index); returns (false, -1) on malformed unclosed '['.
fn match_class(pat: const u8[:], pi: i64, ch: u8) -> bool, i64 {
    var i = pi + 1;
    var neg = false;
    if i < pat.len && (pat[i] == '!' || pat[i] == '^') {
        neg = true;
        i += 1;
    }
    var matched = false;
    var first = true;
    while i < pat.len {
        if pat[i] == ']' && !first {
            return if neg { !matched } else { matched }, i + 1;
        }
        first = false;
        let lo = pat[i];
        if i + 2 < pat.len && pat[i + 1] == '-' && pat[i + 2] != ']' {
            let hi = pat[i + 2];
            if ch >= lo && ch <= hi { matched = true; }
            i += 3;
        } else {
            if ch == lo { matched = true; }
            i += 1;
        }
    }
    return false, -1;
}

// Linear/polynomial-bounded glob matcher (immune to exponential backtracking).
// Supports `*` (any sequence of non-'/' chars), `?` (any single non-'/' char),
// and `[abc]` / `[a-z]` / `[!a-z]` character classes.
fn match_glob(pat: const u8[:], text: const u8[:]) -> bool {
    var pi:      i64 = 0;
    var ti:      i64 = 0;
    var star_pi: i64 = -1;
    var star_ti: i64 = 0;
    while ti < text.len {
        if pi < pat.len && pat[pi] == '*' {
            star_pi = pi;
            star_ti = ti;
            pi += 1;
            continue;
        }
        if pi < pat.len && pat[pi] == '?' && text[ti] != '/' {
            pi += 1;
            ti += 1;
            continue;
        }
        if pi < pat.len && pat[pi] == '[' && text[ti] != '/' {
            let ok, next_pi = match_class(pat, pi, text[ti]);
            if next_pi >= 0 && ok {
                pi = next_pi;
                ti += 1;
                continue;
            }
        } else if pi < pat.len && pat[pi] == text[ti] {
            pi += 1;
            ti += 1;
            continue;
        }
        if star_pi >= 0 && text[star_ti] != '/' {
            star_ti += 1;
            ti = star_ti;
            pi = star_pi + 1;
            continue;
        }
        return false;
    }
    while pi < pat.len && pat[pi] == '*' { pi += 1; }
    return pi == pat.len;
}
