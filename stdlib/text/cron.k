// Pure-K 5-field POSIX/Vixie cron expression parser and UTC next-run scheduler.
// Supports `*`, values, ranges (`a-b`), steps (`*/n`, `a-b/n`), comma lists,
// and `@hourly`/`@daily`/`@weekly`/`@monthly`/`@yearly` aliases.
namespace cron;

import std;
import time;

struct Schedule {
    min_mask: u64  = 0, // bits 0..59
    hr_mask:  u32  = 0, // bits 0..23
    dom_mask: u32  = 0, // bits 1..31
    mon_mask: u16  = 0, // bits 1..12
    dow_mask: u8   = 0, // bits 0..6 (0 = Sunday; 7 normalized to 0)
    dom_star: bool = false,
    dow_star: bool = false,
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn parse_u32_range(s: const u8[:], pos: i64&, out: i64&) -> bool {
    let start = pos;
    var v: i64 = 0;
    while pos < s.len && s[pos] >= '0' && s[pos] <= '9' {
        v = v * 10 + (s[pos] - '0');
        if v > 1000 { return false; }
        pos += 1;
    }
    if pos == start { return false; }
    out = v;
    return true;
}

fn parse_field(field: const u8[:], lo: i64, hi: i64, norm_seven: bool, mask_out: u64&, is_star: bool&) -> bool {
    if field.len == 0 { return false; }
    is_star = field.len == 1 && field[0] == '*';
    var mask: u64 = 0;
    var i:    i64 = 0;
    while i < field.len {
        var end = i;
        while end < field.len && field[end] != ',' { end += 1; }
        let part = field[i..end];
        if part.len == 0 { return false; }

        var slash: i64 = -1;
        for k in part.len { if part[k] == '/' { slash = k; break; } }
        var step: i64 = 1;
        let base = if slash >= 0 { part[..slash] } else { part };
        if slash >= 0 {
            var sp = slash + 1;
            if !parse_u32_range(part, sp, step) || sp != part.len || step <= 0 { return false; }
        }

        var rlo = lo;
        var rhi = hi;
        if base.len == 1 && base[0] == '*' {
            // full range [lo..hi]
        } else {
            var bp: i64 = 0;
            if !parse_u32_range(base, bp, rlo) { return false; }
            if bp < base.len {
                if base[bp] != '-' { return false; }
                bp += 1;
                if !parse_u32_range(base, bp, rhi) || bp != base.len { return false; }
            } else {
                rhi = if slash >= 0 { hi } else { rlo };
            }
            let max_in = if norm_seven { 7 } else { hi };
            if rlo < lo || rhi > max_in || rlo > rhi { return false; }
        }

        var v = rlo;
        while v <= rhi {
            let bit = if norm_seven && v == 7 { 0 } else { v };
            mask = mask | (1 << (bit as! u64));
            v += step;
        }
        if end == field.len { break; }
        i = end + 1;
        if i == field.len { return false; } // trailing comma
    }
    mask_out = mask;
    return true;
}

// Parse a 5-field cron expression (`min hour dom month dow`) or `@hourly`/`@daily`/`@weekly`/`@monthly`/`@yearly`.
fn parse(expr_in: const u8[:], out: Schedule&) -> bool {
    var expr = expr_in;
    if bytes_eq(expr, "@hourly") { expr = "0 * * * *"; }
    else if bytes_eq(expr, "@daily") || bytes_eq(expr, "@midnight") { expr = "0 0 * * *"; }
    else if bytes_eq(expr, "@weekly") { expr = "0 0 * * 0"; }
    else if bytes_eq(expr, "@monthly") { expr = "0 0 1 * *"; }
    else if bytes_eq(expr, "@yearly") || bytes_eq(expr, "@annually") { expr = "0 0 1 1 *"; }

    var f_start: i64[5] = [0; 5];
    var f_end:   i64[5] = [0; 5];
    var nf:      i64    = 0;
    var i:       i64    = 0;
    while i < expr.len {
        while i < expr.len && (expr[i] == ' ' || expr[i] == '\t') { i += 1; }
        if i >= expr.len { break; }
        if nf >= 5 { return false; }
        f_start[nf] = i;
        while i < expr.len && expr[i] != ' ' && expr[i] != '\t' { i += 1; }
        f_end[nf] = i;
        nf += 1;
    }
    if nf != 5 { return false; }

    var m_min: u64 = 0; var s_min = false;
    var m_hr:  u64 = 0; var s_hr = false;
    var m_dom: u64 = 0; var s_dom = false;
    var m_mon: u64 = 0; var s_mon = false;
    var m_dow: u64 = 0; var s_dow = false;

    if !parse_field(expr[f_start[0]..f_end[0]], 0, 59, false, m_min, s_min) { return false; }
    if !parse_field(expr[f_start[1]..f_end[1]], 0, 23, false, m_hr, s_hr) { return false; }
    if !parse_field(expr[f_start[2]..f_end[2]], 1, 31, false, m_dom, s_dom) { return false; }
    if !parse_field(expr[f_start[3]..f_end[3]], 1, 12, false, m_mon, s_mon) { return false; }
    if !parse_field(expr[f_start[4]..f_end[4]], 0, 6, true, m_dow, s_dow) { return false; }

    out = Schedule {
        min_mask: m_min,
        hr_mask:  m_hr as! u32,
        dom_mask: m_dom as! u32,
        mon_mask: m_mon as! u16,
        dow_mask: m_dow as! u8,
        dom_star: s_dom,
        dow_star: s_dow,
    };
    return true;
}

fn day_matches(s: Schedule, day: u8, weekday: u8) -> bool {
    let dm = ((s.dom_mask >> day) & 1) != 0;
    let wm = ((s.dow_mask >> weekday) & 1) != 0;
    if !s.dom_star && !s.dow_star { return dm || wm; } // Vixie cron OR semantics when both restricted
    return dm && wm;
}

// True if UTC timestamp `unix_sec` falls in a minute matched by `s`.
fn matches(s: Schedule, unix_sec: i64) -> bool {
    let dt = time::unix_to_utc(unix_sec);
    if ((s.mon_mask >> dt.month) & 1) == 0 { return false; }
    if !day_matches(s, dt.day, dt.weekday) { return false; }
    if ((s.hr_mask >> dt.hour) & 1) == 0 { return false; }
    return ((s.min_mask >> dt.minute) & 1) != 0;
}

// Compute the earliest UTC Unix timestamp strictly greater than `unix_sec` (on a `:00` minute boundary)
// matching `s`, searching up to 4 years ahead (handles leap day Feb 29).
fn next_after(s: Schedule, unix_sec: i64, next_out: i64&) -> bool {
    var t = (div_euclid(unix_sec, 60) + 1) * 60;
    let limit = t + 4 * 366 * 86400;
    while t <= limit {
        let dt = time::unix_to_utc(t);
        if ((s.mon_mask >> dt.month) & 1) == 0 {
            var ny = dt.year;
            var nm = dt.month + 1;
            if nm > 12 { nm = 1; ny += 1; }
            t = time::utc_to_unix(time::UtcDateTime { year: ny, month: nm, day: 1, .. });
            continue;
        }
        if !day_matches(s, dt.day, dt.weekday) {
            t = time::utc_to_unix(time::UtcDateTime { year: dt.year, month: dt.month, day: dt.day, .. }) + 86400;
            continue;
        }
        if ((s.hr_mask >> dt.hour) & 1) == 0 {
            t = time::utc_to_unix(time::UtcDateTime { year: dt.year, month: dt.month, day: dt.day, hour: dt.hour, .. }) + 3600;
            continue;
        }
        if ((s.min_mask >> dt.minute) & 1) == 0 {
            t += 60;
            continue;
        }
        next_out = t;
        return true;
    }
    return false;
}
