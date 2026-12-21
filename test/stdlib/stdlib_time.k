import std;
import os;
import time;

fn check_rfc3339(sec: i64, expected: const u8[:]) {
    var out: u8[>..] = [];
    assert(time::format_rfc3339(sec, out));
    if out[..] != expected {
        abort(str("format_rfc3339(", sec, ") = ", out[..], ", want ", expected));
    }
    var parsed: i64 = 0;
    assert(time::parse_rfc3339(out[..], parsed));
    if parsed != sec {
        abort(str("parse_rfc3339(", out[..], ") = ", parsed, ", want ", sec));
    }
    let dt = time::unix_to_utc(sec);
    let back = time::utc_to_unix(dt);
    if back != sec {
        abort(str("utc_to_unix(unix_to_utc(", sec, ")) = ", back));
    }
}

fn main() {
    // Leap year rules including 2000 (leap) and 2100 (non-leap century).
    assert(!time::is_leap_year(1970));
    assert(time::is_leap_year(1972));
    assert(time::is_leap_year(2000));
    assert(time::is_leap_year(2024));
    assert(!time::is_leap_year(2025));
    assert(time::is_leap_year(2096));
    assert(!time::is_leap_year(2100));
    assert(time::days_in_month(2000, 2) == 29);
    assert(time::days_in_month(2100, 2) == 28);
    assert(time::days_in_month(2024, 2) == 29);
    assert(time::days_in_month(2023, 2) == 28);
    assert(time::days_in_month(2024, 0) == 0);
    assert(time::days_in_month(2024, 13) == 0);
    assert(time::days_in_month(2024, 4) == 30);
    assert(time::days_in_month(2024, 1) == 31);

    // Epoch & weekday checks (1970-01-01 was Thursday = 4).
    let ep = time::unix_to_utc(0);
    assert(ep.year == 1970 && ep.month == 1 && ep.day == 1);
    assert(ep.hour == 0 && ep.minute == 0 && ep.second == 0 && ep.weekday == 4 && ep.nano == 0);

    // Pre-epoch negative timestamp: 1969-12-31T23:59:59Z (Wednesday = 3).
    let pre = time::unix_to_utc(-1);
    assert(pre.year == 1969 && pre.month == 12 && pre.day == 31);
    assert(pre.hour == 23 && pre.minute == 59 && pre.second == 59 && pre.weekday == 3);
    assert(time::utc_to_unix(pre) == -1);

    // Known timestamps from 1970 through 2100 including leap days and Y2038.
    check_rfc3339(0, "1970-01-01T00:00:00Z");
    check_rfc3339(68169600, "1972-02-29T00:00:00Z");
    check_rfc3339(951782400, "2000-02-29T00:00:00Z");
    check_rfc3339(951868799, "2000-02-29T23:59:59Z");
    check_rfc3339(1709164800, "2024-02-29T00:00:00Z");
    check_rfc3339(2147483647, "2038-01-19T03:14:07Z");
    check_rfc3339(2147483648, "2038-01-19T03:14:08Z");
    check_rfc3339(2524607999, "2049-12-31T23:59:59Z");
    check_rfc3339(2524608000, "2050-01-01T00:00:00Z");
    check_rfc3339(3981312000, "2096-02-29T00:00:00Z");
    check_rfc3339(4107456000, "2100-02-28T00:00:00Z");
    check_rfc3339(4107542400, "2100-03-01T00:00:00Z");
    check_rfc3339(4133980799, "2100-12-31T23:59:59Z");

    // Exhaustive daily roundtrip check for every year 1970..=2100 (Feb 28, Mar 1, Dec 31, Jan 1).
    var yr: i32 = 1970;
    while yr <= 2100 {
        let jan1 = time::UtcDateTime { year: yr, month: 1, day: 1, hour: 0, minute: 0, second: 0, weekday: 0, nano: 0 };
        let s1 = time::utc_to_unix(jan1);
        let d1 = time::unix_to_utc(s1);
        assert(d1.year == yr && d1.month == 1 && d1.day == 1);

        let feb_last = time::days_in_month(yr, 2);
        let febd = time::UtcDateTime { year: yr, month: 2, day: feb_last, hour: 12, minute: 30, second: 45, weekday: 0, nano: 0 };
        let s2 = time::utc_to_unix(febd);
        let d2 = time::unix_to_utc(s2);
        assert(d2.year == yr && d2.month == 2 && d2.day == feb_last && d2.hour == 12 && d2.minute == 30 && d2.second == 45);
        let d3 = time::unix_to_utc(s2 + 86400);
        assert(d3.year == yr && d3.month == 3 && d3.day == 1);
        yr++;
    }

    // RFC 3339 parsing with lowercase t/z, fractional seconds, and timezone offsets.
    var sec: i64 = 0;
    assert(time::parse_rfc3339("2026-04-05t12:34:56.789123456z", sec));
    var f: u8[>..] = [];
    assert(time::format_rfc3339(sec, f));
    assert(f[..] == "2026-04-05T12:34:56Z");

    var sec_tz: i64 = 0;
    assert(time::parse_rfc3339("2026-04-05T20:34:56+08:00", sec_tz));
    assert(sec_tz == sec);
    assert(time::parse_rfc3339("2026-04-05T07:04:56-05:30", sec_tz));
    assert(sec_tz == sec);

    // Invalid RFC 3339 inputs must fail cleanly.
    var bad: i64 = 12345;
    assert(!time::parse_rfc3339("", bad));
    assert(!time::parse_rfc3339("2023-02-29T00:00:00Z", bad));
    assert(!time::parse_rfc3339("2100-02-29T00:00:00Z", bad));
    assert(!time::parse_rfc3339("2024-13-01T00:00:00Z", bad));
    assert(!time::parse_rfc3339("2024-01-32T00:00:00Z", bad));
    assert(!time::parse_rfc3339("2024-01-01T24:00:00Z", bad));
    assert(!time::parse_rfc3339("2024-01-01T00:60:00Z", bad));
    assert(!time::parse_rfc3339("2024-01-01T00:00:60Z", bad));
    assert(!time::parse_rfc3339("2024-01-01T00:00:00", bad));
    assert(!time::parse_rfc3339("2024-01-01T00:00:00+24:00", bad));
    assert(!time::parse_rfc3339("2024-01-01T00:00:00.Z", bad));
    assert(bad == 12345);

    // ASN.1 UTCTime (1950..2049) and GeneralizedTime.
    var asn_u: u8[>..] = [];
    assert(time::format_asn1_utc(2524607999, asn_u));
    assert(asn_u[..] == "491231235959Z");
    asn_u.clear();
    assert(time::format_asn1_utc(0, asn_u));
    assert(asn_u[..] == "700101000000Z");
    asn_u.clear();
    assert(!time::format_asn1_utc(2524608000, asn_u)); // 2050 out of UTCTime range

    var asn_g: u8[>..] = [];
    assert(time::format_asn1_gen(2524608000, asn_g));
    assert(asn_g[..] == "20500101000000Z");
    asn_g.clear();
    assert(time::format_asn1_gen(4107542400, asn_g));
    assert(asn_g[..] == "21000301000000Z");
    // Out-of-range 64-bit timestamps must fail closed without i32 year wraparound.
    var oob: u8[>..] = [];
    assert(!time::format_rfc3339(1000000000000000, oob));
    assert(!time::format_rfc3339(-1000000000000000, oob));
    assert(!time::format_asn1_utc(-631152001, oob));
    assert(!time::format_asn1_gen(253402300800, oob));
    assert(oob.len == 0);

    // Current wall clock is plausible (> 2020-01-01).
    let now = time::now_unix();
    assert(now > 1577836800);

    // utc_datetime() matches now_unix() and has valid nanosecond fraction.
    let udt = time::utc_datetime();
    assert(udt.year >= 2020 && udt.month >= 1 && udt.month <= 12 && udt.day >= 1 && udt.day <= 31);
    assert(udt.hour <= 23 && udt.minute <= 59 && udt.second <= 59 && udt.weekday <= 6);
    assert(udt.nano >= 0 && udt.nano < 1000000000);
    let udt_sec = time::utc_to_unix(udt);
    assert(udt_sec >= now - 2 && udt_sec <= now + 2);

    // local_datetime() & local_date(): valid civil date on native OSes, explicit ok == false on WASI.
    var plat: u8[>..] = [];
    assert(host_os(plat));
    let ldt, ldt_ok = time::local_datetime();
    let ly, lm, ld, ld_ok = time::local_date();
    if plat[..] == "wasi" {
        assert(!ldt_ok && !ld_ok && ly == 0 && lm == 0 && ld == 0);
    } else {
        assert(ldt_ok && ld_ok);
        assert(ly == ldt.year && lm == ldt.month && ld == ldt.day);
        assert(ly >= 2020 && lm >= 1 && lm <= 12 && ld >= 1 && ld <= 31);
        assert(ldt.hour <= 23 && ldt.minute <= 59 && ldt.second <= 59 && ldt.weekday <= 6);
        assert(ldt.nano >= 0 && ldt.nano < 1000000000);
        let ldt_sec = time::utc_to_unix(ldt);
        assert(ldt_sec >= now - 86400 && ldt_sec <= now + 86400);
    }

    // INT64_MIN overflow-free unix_to_utc & RFC 3339 leap second (:60)
    let min_i64: i64 = -9223372036854775807 - 1;
    let dt_min = time::unix_to_utc(min_i64);
    assert(dt_min.hour <= 23 && dt_min.minute <= 59 && dt_min.second <= 59 && dt_min.weekday <= 6);
    var leap_s: i64 = 0;
    assert(time::parse_rfc3339("2016-12-31T23:59:60Z", leap_s));
    assert(leap_s == 1483228799);
    assert(!time::parse_rfc3339("2016-12-31T23:59:61Z", leap_s));

    print("ok");
}
