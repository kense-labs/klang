// The K standard library: `time`: pure-K UTC civil calendar conversion,
// RFC 3339 formatting/parsing, and X.509 ASN.1 UTCTime / GeneralizedTime
// formatting (zero timezone-database dependencies, exact for leap years and 2038+).

namespace time;

import std;
import os;

// UTC date-time broken down into civil fields.
// `weekday`: 0 = Sunday, 1 = Monday, ..., 6 = Saturday.
struct UtcDateTime {
    year:    i32 = 1970,
    month:   u8  = 1,
    day:     u8  = 1,
    hour:    u8  = 0,
    minute:  u8  = 0,
    second:  u8  = 0,
    weekday: u8  = 4,
    nano:    i32 = 0,
}

fn is_leap_year(year: i32) -> bool
    ensures gregorian: result == (((year % 4 == 0) && (year % 100 != 0)) || (year % 400 == 0))
{
    let y: i64 = year;
    return (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0);
}

fn days_in_month(year: i32, month: u8) -> u8
    ensures valid_range: result == 0 || (28 <= result && result <= 31)
    ensures zero_iff_invalid: (result == 0) == (month < 1 || month > 12)
{
    if month < 1 { return 0; }
    if month > 12 { return 0; }
    if month == 2 { return if is_leap_year(year) { 29 } else { 28 }; }
    if month == 4 || month == 6 || month == 9 || month == 11 { return 30; }
    return 31;
}

// Current wall-clock Unix timestamp in whole seconds.
fn now_unix() -> i64 {
    let ns = time_ns();
    return div_euclid(ns, 1000000000);
}

// Monotonic high-resolution nanosecond clock (CLOCK_MONOTONIC / QPC) for intervals.
fn monotonic_ns() -> i64 { return clock_ns(); }

// Wall-clock Unix timestamp in nanoseconds.
fn wall_ns() -> i64 { return time_ns(); }

// Current wall-clock UTC date-time with nanosecond precision.
fn utc_datetime() -> UtcDateTime {
    let ns = time_ns();
    let sec = div_euclid(ns, 1000000000);
    var dt = unix_to_utc(sec);
    dt.nano = (ns - sec * 1000000000) as! i32;
    return dt;
}

extern fn local_datetime_raw(year: i32&, month: u8&, day: u8&, hour: u8&, minute: u8&,
                             second: u8&, weekday: u8&, nano: i32&) -> bool = "k_os_local_datetime";

// Current local civil date-time (POSIX localtime_r, Windows localtime_s; false on WASI).
fn local_datetime() -> UtcDateTime, bool {
    var year:    i32 = 0;
    var month:   u8  = 0;
    var day:     u8  = 0;
    var hour:    u8  = 0;
    var minute:  u8  = 0;
    var second:  u8  = 0;
    var weekday: u8  = 0;
    var nano:    i32 = 0;
    let ok = local_datetime_raw(year, month, day, hour, minute, second, weekday, nano);
    return UtcDateTime {
        year:    year,
        month:   month,
        day:     day,
        hour:    hour,
        minute:  minute,
        second:  second,
        weekday: weekday,
        nano:    nano,
    }, ok;
}

// Current local civil date as (year, month, day, ok); ok is false on WASI.
fn local_date() -> i32, i32, i32, bool {
    let dt, ok = local_datetime();
    return dt.year, dt.month, dt.day, ok;
}

// Convert Unix timestamp (seconds since 1970-01-01T00:00:00Z) to UTC civil fields
// using Howard Hinnant's exact O(1) civil-from-days algorithm.
fn unix_to_utc(sec: i64) -> UtcDateTime {
    let days = div_euclid(sec, 86400);
    let sod = sec % 86400; // 0..86399 (Euclidean modulo, overflow-free at INT64_MIN)
    let hour = (sod / 3600) as! u8;
    let rem_h = sod - (hour as i64) * 3600;
    let minute = (rem_h / 60) as! u8;
    let second = (rem_h - (minute as i64) * 60) as! u8;

    // 1970-01-01 was Thursday (4).
    let weekday = ((days + 4) % 7) as! u8;

    let z = days + 719468;
    let era = div_euclid(z, 146097);
    let doe = z - era * 146097; // [0, 146096]
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; // [0, 399]
    var y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = doy - (153 * mp + 2) / 5 + 1; // [1, 31]
    let m = mp + (if mp < 10 { 3 } else { -9 }); // [1, 12]
    if m <= 2 { y += 1; }

    return UtcDateTime {
        year:    y as! i32,
        month:   m as! u8,
        day:     d as! u8,
        hour:    hour,
        minute:  minute,
        second:  second,
        weekday: weekday,
        nano:    0,
    };
}

// Convert UTC civil fields to Unix timestamp (seconds since 1970-01-01T00:00:00Z).
fn utc_to_unix(dt: UtcDateTime) -> i64 {
    var y: i64 = dt.year;
    let m: i64 = dt.month;
    let d: i64 = dt.day;
    if m <= 2 { y -= 1; }
    let era = div_euclid(y, 400);
    let yoe = y - era * 400; // [0, 399]
    let doy = (153 * (m + (if m > 2 { -3 } else { 9 })) + 2) / 5 + d - 1; // [0, 365]
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy; // [0, 146096]
    let days = era * 146097 + doe - 719468;
    return days * 86400 + (dt.hour as i64) * 3600 + (dt.minute as i64) * 60 + dt.second;
}

const UNIX_MIN_0000: i64 = -62167219200; // 0000-01-01T00:00:00Z
const UNIX_MAX_9999: i64 = 253402300799; // 9999-12-31T23:59:59Z
const UNIX_MIN_1950: i64 = -631152000;   // 1950-01-01T00:00:00Z
const UNIX_MAX_2049: i64 = 2524607999;   // 2049-12-31T23:59:59Z

fn put_2d(buf: u8[:], off: i64, v: i64) {
    buf[off] = ('0' + (v / 10) % 10) as! u8;
    buf[off + 1] = ('0' + v % 10) as! u8;
}

fn put_4d(buf: u8[:], off: i64, v: i64) {
    buf[off] = ('0' + (v / 1000) % 10) as! u8;
    buf[off + 1] = ('0' + (v / 100) % 10) as! u8;
    buf[off + 2] = ('0' + (v / 10) % 10) as! u8;
    buf[off + 3] = ('0' + v % 10) as! u8;
}

// Append RFC 3339 UTC timestamp (`YYYY-MM-DDTHH:MM:SSZ`) to out.
// Returns false (without modifying out) if year is outside 0000..9999.
fn format_rfc3339(sec: i64, out: u8[>..]&) -> bool {
    if sec < UNIX_MIN_0000 || sec > UNIX_MAX_9999 { return false; }
    let dt = unix_to_utc(sec);
    var buf: u8[20] = [0; 20];
    put_4d(buf[..], 0, dt.year);
    buf[4] = '-';
    put_2d(buf[..], 5, dt.month);
    buf[7] = '-';
    put_2d(buf[..], 8, dt.day);
    buf[10] = 'T';
    put_2d(buf[..], 11, dt.hour);
    buf[13] = ':';
    put_2d(buf[..], 14, dt.minute);
    buf[16] = ':';
    put_2d(buf[..], 17, dt.second);
    buf[19] = 'Z';
    out.append(buf[..]);
    return true;
}

fn parse_digits(s: const u8[:], pos: i64, count: i64, val: i64&) -> bool {
    if pos < 0 || pos + count > s.len { return false; }
    var acc: i64 = 0;
    for i in count {
        let c = s[pos + i];
        if c < '0' || c > '9' { return false; }
        acc = acc * 10 + (c - '0');
    }
    val = acc;
    return true;
}

// Parse an RFC 3339 timestamp (`YYYY-MM-DDTHH:MM:SS[.frac](Z|+HH:MM|-HH:MM)`) into Unix seconds.
// Validates calendar bounds including leap years; rejects malformed inputs cleanly.
fn parse_rfc3339(s: const u8[:], sec_out: i64&) -> bool {
    if s.len < 20 { return false; }
    var year:   i64 = 0;
    var month:  i64 = 0;
    var day:    i64 = 0;
    var hour:   i64 = 0;
    var minute: i64 = 0;
    var second: i64 = 0;
    if !parse_digits(s, 0, 4, year) { return false; }
    if s[4] != '-' { return false; }
    if !parse_digits(s, 5, 2, month) { return false; }
    if s[7] != '-' { return false; }
    if !parse_digits(s, 8, 2, day) { return false; }
    if s[10] != 'T' && s[10] != 't' && s[10] != ' ' { return false; }
    if !parse_digits(s, 11, 2, hour) { return false; }
    if s[13] != ':' { return false; }
    if !parse_digits(s, 14, 2, minute) { return false; }
    if s[16] != ':' { return false; }
    if !parse_digits(s, 17, 2, second) { return false; }

    if month < 1 || month > 12 { return false; }
    let dim = days_in_month(year as! i32, month as! u8) as i64;
    if day < 1 || day > dim { return false; }
    if hour > 23 || minute > 59 || second > 60 { return false; }

    var pos: i64 = 19;
    // Optional fractional seconds `.digits` (at least one digit after `.`).
    if pos < s.len && s[pos] == '.' {
        pos++;
        let fstart = pos;
        while pos < s.len && s[pos] >= '0' && s[pos] <= '9' { pos++; }
        if pos == fstart { return false; }
    }
    if pos >= s.len { return false; }

    var tz_off: i64 = 0;
    let tz = s[pos];
    if tz == 'Z' || tz == 'z' {
        if pos + 1 != s.len { return false; }
    } else if tz == '+' || tz == '-' {
        if pos + 6 != s.len || s[pos + 3] != ':' { return false; }
        var th: i64 = 0;
        var tm: i64 = 0;
        if !parse_digits(s, pos + 1, 2, th) { return false; }
        if !parse_digits(s, pos + 4, 2, tm) { return false; }
        if th > 23 || tm > 59 { return false; }
        tz_off = th * 3600 + tm * 60;
        if tz == '-' { tz_off = -tz_off; }
    } else {
        return false;
    }

    if second == 60 {
        if (hour * 3600 + minute * 60 - tz_off) % 86400 != 86340 { return false; }
        second = 59;
    }

    let dt = UtcDateTime {
        year:   year as! i32,
        month:  month as! u8,
        day:    day as! u8,
        hour:   hour as! u8,
        minute: minute as! u8,
        second: second as! u8,
    };
    sec_out = utc_to_unix(dt) - tz_off;
    return true;
}

// Append ASN.1 UTCTime (`YYMMDDHHMMSSZ`, RFC 5280 valid for years 1950..2049) to out.
fn format_asn1_utc(sec: i64, out: u8[>..]&) -> bool {
    if sec < UNIX_MIN_1950 || sec > UNIX_MAX_2049 { return false; }
    let dt = unix_to_utc(sec);
    var buf: u8[13] = [0; 13];
    put_2d(buf[..], 0, dt.year % 100);
    put_2d(buf[..], 2, dt.month);
    put_2d(buf[..], 4, dt.day);
    put_2d(buf[..], 6, dt.hour);
    put_2d(buf[..], 8, dt.minute);
    put_2d(buf[..], 10, dt.second);
    buf[12] = 'Z';
    out.append(buf[..]);
    return true;
}

// Append ASN.1 GeneralizedTime (`YYYYMMDDHHMMSSZ`, valid for years 0000..9999) to out.
fn format_asn1_gen(sec: i64, out: u8[>..]&) -> bool {
    if sec < UNIX_MIN_0000 || sec > UNIX_MAX_9999 { return false; }
    let dt = unix_to_utc(sec);
    var buf: u8[15] = [0; 15];
    put_4d(buf[..], 0, dt.year);
    put_2d(buf[..], 4, dt.month);
    put_2d(buf[..], 6, dt.day);
    put_2d(buf[..], 8, dt.hour);
    put_2d(buf[..], 10, dt.minute);
    put_2d(buf[..], 12, dt.second);
    buf[14] = 'Z';
    out.append(buf[..]);
    return true;
}
