// Native single-file embedded asset reader (`k build --embed <dir>`).
// Backed by a deterministic stored PKZIP archive placed in a code-sign-safe
// read-only binary section (`__DATA,__k_assets` / `.k_assets` / `.kassets`)
// and parsed in pure K via `archive.zip` with zero filesystem I/O.

namespace embed;

import archive.zip;

extern fn raw_size() -> i64 = "k_embed_size";
extern fn raw_copy(out: u8[>..]&) -> bool = "k_embed_copy";

// Return the first byte index after any leading `./` prefixes.
fn strip_dot_slash_offset(raw: const u8[:]) -> i64
    requires raw.len >= 0 && raw.len <= 1073741824
    ensures in_bounds: result >= 0 && result <= raw.len
{
    var start: i64 = 0;
    while start + 1 < raw.len && raw[start] == '.' && raw[start + 1] == '/'
        invariant start >= 0 && start <= raw.len
    {
        start += 2;
    }
    return start;
}

// Clamp an entry count to a non-negative bound.
fn nonneg_count(n: i64) -> i64
    ensures nonneg: result >= 0 && ((n >= 0 && result == n) || (n < 0 && result == 0))
{
    return if n < 0 { 0 } else { n };
}

// Normalize a relative asset lookup path (strips leading `./` prefixes,
// validates safe POSIX relative path with no `..`, `\`, NUL, or drive letter).
fn normalize_path(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if raw.len > 65535 { return false; }
    let start = strip_dot_slash_offset(raw);
    let trimmed = raw[start..raw.len];
    if !zip::is_safe_path(trimmed) { return false; }
    out.append(trimmed);
    return true;
}

// Returns true when this binary was built with `k build --embed <dir>`.
fn has_assets() -> bool {
    return raw_size() > 0;
}

// Copies the raw embedded PKZIP archive bytes into `out`.
fn archive_bytes(out: u8[>..]&) -> bool {
    out.clear();
    return raw_copy(out);
}

// Returns the number of embedded files (0 if no assets are embedded or corrupt).
fn asset_count() -> i64 {
    var raw: u8[>..] = [];
    if !raw_copy(raw) { return 0; }
    var arch = zip::Archive {};
    if !zip::parse(raw[..], arch) { return 0; }
    return nonneg_count(zip::entry_count(arch));
}

// Returns true if `path` exists in the embedded archive.
fn exists(path: const u8[:]) -> bool {
    var norm: u8[>..] = [];
    if !normalize_path(path, norm) { return false; }
    var raw: u8[>..] = [];
    if !raw_copy(raw) { return false; }
    var arch = zip::Archive {};
    if !zip::parse(raw[..], arch) { return false; }
    let n = zip::entry_count(arch);
    for i in 0..n {
        if zip::entry_name(arch, i) == norm[..] { return true; }
    }
    return false;
}

// Reads the raw bytes of embedded file `path` into `out` (appends after clearing `out`).
fn read_bytes(path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var norm: u8[>..] = [];
    if !normalize_path(path, norm) { return false; }
    var raw: u8[>..] = [];
    if !raw_copy(raw) { return false; }
    var arch = zip::Archive {};
    if !zip::parse(raw[..], arch) { return false; }
    let n = zip::entry_count(arch);
    for i in 0..n {
        if zip::entry_name(arch, i) == norm[..] {
            out.append(zip::entry_data(raw[..], arch, i));
            return true;
        }
    }
    return false;
}

// Reads the UTF-8 text of embedded file `path` into `out`.
fn read_text(path: const u8[:], out: u8[>..]&) -> bool {
    return read_bytes(path, out);
}

// Writes all embedded asset paths (newline-separated, deterministic sorted order)
// into `out`, returning the total entry count.
fn list_paths(out: u8[>..]&) -> i64 {
    out.clear();
    var raw: u8[>..] = [];
    if !raw_copy(raw) { return 0; }
    var arch = zip::Archive {};
    if !zip::parse(raw[..], arch) { return 0; }
    let n = nonneg_count(zip::entry_count(arch));
    for i in 0..n {
        if i > 0 { out.push('\n'); }
        out.append(zip::entry_name(arch, i));
    }
    return n;
}
