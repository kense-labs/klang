// The K standard library: `time.tz` — pure-K RFC 8536 TZif (v1/v2/v3) binary
// timezone parser, fixed-offset zone builder (`UTC+08:00`), OS zoneinfo loader,
// and exact O(log n) transition lookup (`offset_at`, `to_local`, `from_local`).

namespace tz;

import std;
import os;
import time;

struct ZoneType {
    offset_sec: i32  = 0,
    is_dst:     bool = false,
    abbr_off:   i32  = 0,
    abbr_len:   i32  = 0,
}

root struct Location {
    name:        u8[>..]       = [],
    trans_times: i64[>..]      = [],
    trans_types: u8[>..]       = [],
    types:       ZoneType[>..] = [],
    abbrs:       u8[>..]       = [],
}

fn read_be32(b: const u8[:], off: i64) -> i32 {
    let u: u32 = ((b[off] as u32) << 24) |
                 ((b[off + 1] as u32) << 16) |
                 ((b[off + 2] as u32) << 8) |
                 b[off + 3];
    return u as! i32;
}

fn read_be64(b: const u8[:], off: i64) -> i64 {
    var u: u64 = 0;
    for i in 8 { u = (u << 8) | b[off + i]; }
    return u as! i64;
}

// Construct a fixed-offset Location (e.g. `UTC`, `Asia/Shanghai` +28800s).
fn fixed_zone(name: const u8[:], offset_sec: i32, out: Location&) {
    out.name.clear();
    out.name.append(name);
    out.trans_times.clear();
    out.trans_types.clear();
    out.types.clear();
    out.abbrs.clear();
    out.abbrs.append(name);
    out.types.push(ZoneType {
        offset_sec: offset_sec,
        is_dst:     false,
        abbr_off:   0,
        abbr_len:   name.len as! i32,
    });
}

// Parse fixed offset spec (`Z`, `UTC`, `+08:00`, `-05:30`, `UTC+08:00`, `UTC-05:00`).
fn parse_fixed_offset(spec: const u8[:], out: Location&) -> bool {
    if spec == "Z" || spec == "UTC" || spec == "GMT" {
        fixed_zone("UTC", 0, out);
        return true;
    }
    var p: i64 = 0;
    if spec.len >= 3 && spec[..3] == "UTC" { p = 3; }
    if p + 6 != spec.len { return false; }
    let sign_c = spec[p];
    if (sign_c != '+' && sign_c != '-') || spec[p + 3] != ':' { return false; }
    let h1 = spec[p + 1]; let h2 = spec[p + 2];
    let m1 = spec[p + 4]; let m2 = spec[p + 5];
    if h1 < '0' || h1 > '9' || h2 < '0' || h2 > '9' || m1 < '0' || m1 > '9' || m2 < '0' || m2 > '9' {
        return false;
    }
    let hh = ((h1 - '0') as i32) * 10 + (h2 - '0');
    let mm = ((m1 - '0') as i32) * 10 + (m2 - '0');
    if hh > 23 || mm > 59 { return false; }
    let secs = (hh * 3600 + mm * 60) * (if sign_c == '-' { -1 } else { 1 });
    fixed_zone(spec, secs, out);
    return true;
}

// Parse an RFC 8536 TZif binary blob (v1 32-bit or v2/v3 64-bit data block).
fn parse_tzif(name: const u8[:], data: const u8[:], out: Location&) -> bool {
    if data.len < 44 || data[..4] != "TZif" { return false; }
    let ver = data[4];
    let is_v2 = ver == '2' || ver == '3' || ver == '4';
    if ver != 0 && !is_v2 { return false; }

    var off:       i64 = 0;
    var time_size: i64 = 4;
    if is_v2 {
        // Skip the v1 header + v1 body to reach the 64-bit v2+ header.
        let v1_isut = read_be32(data, 20) as i64;
        let v1_isstd = read_be32(data, 24) as i64;
        let v1_leap = read_be32(data, 28) as i64;
        let v1_time = read_be32(data, 32) as i64;
        let v1_type = read_be32(data, 36) as i64;
        let v1_char = read_be32(data, 40) as i64;
        if v1_isut < 0 || v1_isstd < 0 || v1_leap < 0 || v1_time < 0 || v1_type <= 0 || v1_char < 0 {
            return false;
        }
        let v1_end = 44 + v1_time * 5 + v1_type * 6 + v1_char + v1_leap * 8 + v1_isstd + v1_isut;
        if v1_end + 44 > data.len || data[v1_end..v1_end + 4] != "TZif" { return false; }
        off = v1_end;
        time_size = 8;
    }

    let isut = read_be32(data, off + 20) as i64;
    let isstd = read_be32(data, off + 24) as i64;
    let leap = read_be32(data, off + 28) as i64;
    let ntime = read_be32(data, off + 32) as i64;
    let ntype = read_be32(data, off + 36) as i64;
    let nchar = read_be32(data, off + 40) as i64;
    if isut < 0 || isstd < 0 || leap < 0 || ntime < 0 || ntype <= 0 || nchar <= 0 || ntime > 65536 || ntype > 256 {
        return false;
    }
    let body = off + 44;
    let need = ntime * (time_size + 1) + ntype * 6 + nchar;
    if body + need > data.len { return false; }

    out.name.clear();
    out.name.append(name);
    out.trans_times.clear();
    out.trans_types.clear();
    out.types.clear();
    out.abbrs.clear();

    var p = body;
    for i in ntime {
        let t = if time_size == 8 { read_be64(data, p) } else { read_be32(data, p) as i64 };
        if i > 0 && t < out.trans_times[i - 1] { return false; }
        out.trans_times.push(t);
        p += time_size;
    }
    for _ in ntime {
        let ti = data[p];
        if ti >= ntype { return false; }
        out.trans_types.push(ti);
        p += 1;
    }
    let tt_start = p;
    let ab_start = tt_start + ntype * 6;
    out.abbrs.append(data[ab_start..ab_start + nchar]);

    for i in ntype {
        let tp = tt_start + i * 6;
        let gmtoff = read_be32(data, tp);
        let isdst = data[tp + 4] != 0;
        let ab_idx = data[tp + 5] as i64;
        if ab_idx >= nchar { return false; }
        var ab_len: i64 = 0;
        while ab_idx + ab_len < nchar && out.abbrs[ab_idx + ab_len] != 0 { ab_len += 1; }
        out.types.push(ZoneType {
            offset_sec: gmtoff,
            is_dst:     isdst,
            abbr_off:   ab_idx as! i32,
            abbr_len:   ab_len as! i32,
        });
    }
    return true;
}

// Built-in fixed-offset IANA zone fallback table for Windows, WASI, and minimal containers
// that do not ship `/usr/share/zoneinfo`.
fn lookup_builtin(name: const u8[:], out: Location&) -> bool {
    if name == "Etc/UTC" || name == "Etc/GMT" { fixed_zone("UTC", 0, out); return true; }
    if name == "Asia/Shanghai" || name == "Asia/Chongqing" || name == "Asia/Taipei" {
        fixed_zone("CST", 8 * 3600, out); return true;
    }
    if name == "Asia/Hong_Kong" { fixed_zone("HKT", 8 * 3600, out); return true; }
    if name == "Asia/Singapore" { fixed_zone("SGT", 8 * 3600, out); return true; }
    if name == "Asia/Tokyo" { fixed_zone("JST", 9 * 3600, out); return true; }
    if name == "Asia/Seoul" { fixed_zone("KST", 9 * 3600, out); return true; }
    if name == "Asia/Kolkata" { fixed_zone("IST", 5 * 3600 + 1800, out); return true; }
    if name == "Asia/Dubai" { fixed_zone("GST", 4 * 3600, out); return true; }
    if name == "Asia/Bangkok" || name == "Asia/Jakarta" { fixed_zone("ICT", 7 * 3600, out); return true; }
    if name == "Europe/Moscow" { fixed_zone("MSK", 3 * 3600, out); return true; }
    if name == "Africa/Johannesburg" { fixed_zone("SAST", 2 * 3600, out); return true; }
    if name == "America/Sao_Paulo" { fixed_zone("BRT", -3 * 3600, out); return true; }
    if name == "Pacific/Honolulu" { fixed_zone("HST", -10 * 3600, out); return true; }
    return false;
}

// Load a timezone by IANA name (`UTC`, `Asia/Shanghai`, `America/New_York`) or fixed offset (`UTC+08:00`).
// Searches standard POSIX zoneinfo roots (`/usr/share/zoneinfo`, `/var/db/timezone/zoneinfo`)
// and falls back to `lookup_builtin` on platforms without zoneinfo files (Windows / WASI).
fn load_location(name: const u8[:], out: Location&) -> bool {
    if name.len == 0 { return false; }
    if parse_fixed_offset(name, out) { return true; }
    // Reject path traversal in zone names before touching the filesystem.
    if name[0] == '/' || name[0] == '\\' { return false; }
    for i in name.len {
        if name[i] == '.' && i + 1 < name.len && name[i + 1] == '.' { return false; }
    }
    var raw: u8[>..] = [];
    var fp:  u8[>..] = [];
    fp.append("/usr/share/zoneinfo/");
    fp.append(name);
    if os::read_file(fp[..], raw) && parse_tzif(name, raw[..], out) { return true; }
    raw.clear();
    fp.clear();
    fp.append("/var/db/timezone/zoneinfo/");
    fp.append(name);
    if os::read_file(fp[..], raw) && parse_tzif(name, raw[..], out) { return true; }
    return lookup_builtin(name, out);
}

// Binary search active ZoneType index at `unix_sec` (returns 0 if empty/before first transition).
fn type_index_at(loc: Location&, unix_sec: i64) -> i64 {
    let n = loc.trans_times.len;
    if n == 0 || unix_sec < loc.trans_times[0] { return 0; }
    var lo: i64 = 0;
    var hi: i64 = n;
    while lo + 1 < hi {
        let mid = lo + (hi - lo) / 2;
        if loc.trans_times[mid] <= unix_sec { lo = mid; } else { hi = mid; }
    }
    return loc.trans_types[lo] as i64;
}

// Lookup `(utc_offset_sec, is_dst)` for `unix_sec` in `loc`.
fn offset_at(loc: Location&, unix_sec: i64) -> i32, bool {
    if loc.types.len == 0 { return 0, false; }
    let ti = type_index_at(loc, unix_sec);
    let zt = loc.types[ti];
    return zt.offset_sec, zt.is_dst;
}

// Append the zone abbreviation active at `unix_sec` (e.g. `EST`, `EDT`, `CST`) to `out`.
fn abbr_at(loc: Location&, unix_sec: i64, out: u8[>..]&) {
    if loc.types.len == 0 { return; }
    let ti = type_index_at(loc, unix_sec);
    let zt = loc.types[ti];
    out.append(loc.abbrs[zt.abbr_off..zt.abbr_off + zt.abbr_len]);
}

// Convert Unix UTC seconds to local civil DateTime in `loc`, plus `(offset_sec, is_dst)`.
fn to_local(loc: Location&, unix_sec: i64) -> time::UtcDateTime, i32, bool {
    let off, dst = offset_at(loc, unix_sec);
    let dt = time::unix_to_utc(unix_sec + off);
    return dt, off, dst;
}

// Convert local civil fields in `loc` back to Unix UTC seconds (iterative fixed-point over offset).
fn from_local(loc: Location&, dt: time::UtcDateTime) -> i64 {
    let naive = time::utc_to_unix(dt);
    let off0, _ = offset_at(loc, naive);
    let guess = naive - off0;
    let off1, _ = offset_at(loc, guess);
    return naive - off1;
}
