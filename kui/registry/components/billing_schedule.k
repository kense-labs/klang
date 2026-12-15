// Interactive SaaS billing phase builder with cadence, timing, discounts, and rolling totals.
// 1:1 source-level, layout, motion, and interaction pure-K port of KUI registry/src/components/billing_schedule.rs.

namespace kui_billing_schedule;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_CATALOG: i64 = 16;
const MAX_LINES: i64 = 16;
const MAX_EXITING: i64 = 16;
const MAX_EVENTS: i64 = 8;

let SVG_REPEAT: const u8[:] = "<path d=\"M17 3.5 19.5 6 17 8.5M19.5 6H9a5 5 0 0 0-5 5M7 20.5 4.5 18 7 15.5M4.5 18H15a5 5 0 0 0 5-5\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SVG_DISCOUNT: const u8[:] = "<path d=\"M9 15 15 9M9.5 9.5h.01M14.5 14.5h.01M12 3l2.1 1.6 2.6-.2.9 2.5 2.3 1.2-.4 2.6L21 12.6l-1.5 2.1.4 2.6-2.3 1.2-.9 2.5-2.6-.2L12 21.4l-2.1-1.6-2.6.2-.9-2.5L4.1 16.3l.4-2.6L3 12l1.5-2.1-.4-2.6 2.3-1.2.9-2.5 2.6.2Z\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SVG_MINIMUM: const u8[:] = "<path d=\"M5 19.5h14M7 15.5h10M9 11.5h6M10 7.5h4M12 4v1\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:billing_schedule:slot0",  "demo:billing_schedule:slot1",
    "demo:billing_schedule:slot2",  "demo:billing_schedule:slot3",
    "demo:billing_schedule:slot4",  "demo:billing_schedule:slot5",
    "demo:billing_schedule:slot6",  "demo:billing_schedule:slot7",
    "demo:billing_schedule:slot8",  "demo:billing_schedule:slot9",
    "demo:billing_schedule:slot10", "demo:billing_schedule:slot11",
    "demo:billing_schedule:slot12", "demo:billing_schedule:slot13",
    "demo:billing_schedule:slot14", "demo:billing_schedule:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card") }
fn start_btn_eid(base: u64) -> u64 { eid_key(base, "start-btn") }
fn dur_btn_eid(base: u64) -> u64 { eid_key(base, "dur-btn") }
fn cal_pop_eid(base: u64) -> u64 { eid_key(base, "cal-pop") }
fn cal_prev_eid(base: u64) -> u64 { eid_key(base, "cal-prev") }
fn cal_next_eid(base: u64) -> u64 { eid_key(base, "cal-next") }
fn cal_day_eid(base: u64, cell_idx: i64) -> u64 { eid_key(base, str("cal-d-", cell_idx)) }
fn dur_pop_eid(base: u64) -> u64 { eid_key(base, "dur-pop") }
fn dur_opt_eid(base: u64, opt: PhaseDuration) -> u64 { eid_key(base, str("dur-opt-", opt.key())) }
fn add_prod_btn_eid(base: u64) -> u64 { eid_key(base, "add-prod-btn") }
fn add_disc_btn_eid(base: u64) -> u64 { eid_key(base, "add-disc-btn") }
fn add_min_btn_eid(base: u64) -> u64 { eid_key(base, "add-min-btn") }
fn cat_pop_eid(base: u64) -> u64 { eid_key(base, "cat-pop") }
fn cat_item_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("cat-item-", idx)) }
fn empty_add_eid(base: u64) -> u64 { eid_key(base, "empty-add") }
fn row_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("row-", lid)) }
fn rm_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("rm-", lid)) }
fn rep_btn_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("rep-btn-", lid)) }
fn rep_pop_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("rep-pop-panel-", lid)) }
fn rep_opt_eid(base: u64, lid: const u8[:], opt: RepeatCadence) -> u64 { eid_key(base, str("rep-opt-", lid, "-", opt.key())) }
fn tim_btn_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("tim-btn-", lid)) }
fn tim_pop_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("tim-pop-panel-", lid)) }
fn tim_opt_eid(base: u64, lid: const u8[:], opt: BillingTiming) -> u64 { eid_key(base, str("tim-opt-", lid, "-", opt.key())) }
fn fold_phase_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("line-fold-phase-", lid)) }
fn fold_box_eid(base: u64, lid: const u8[:]) -> u64 { eid_key(base, str("line-fold-", lid)) }
fn toast_eid(base: u64) -> u64 { eid_key(base, "toast") }
fn table_head_eid(base: u64) -> u64 { eid_key(base, "table-head") }
fn table_price_hdr_eid(base: u64) -> u64 { eid_key(base, "table-price-hdr") }
fn rows_col_eid(base: u64) -> u64 { eid_key(base, "rows-col") }
fn totals_bar_eid(base: u64) -> u64 { eid_key(base, "totals-bar") }

// --- UTF-8 Buffer, String & Number Formatting Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf8(src: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    let n = utf8_clip(src, 8);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(src, 16);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn trim_upper_32(src: const u8[:]) -> u8[..32] {
    let trimmed = trim_ws(src);
    var out: u8[..32] = [];
    let n = utf8_clip(trimmed, 32);
    var idx: i64 = 0;
    while idx < n {
        var b = trimmed[idx];
        if b >= 'a' && b <= 'z' { b -= 32; }
        out.push(b);
        idx += 1;
    }
    out
}

// Format a floating-point number with thousands separators and fixed decimals (handles negatives).
fn format_comma_f64(value: f64, decimals: i64 = 2) -> u8[..32] {
    var out: u8[..32] = [];
    let v: f64 = if is_finite(value) { value } else { 0.0 };
    let neg = v < -0.000000001;
    let av = if v < 0.0 { -v } else { v };
    let dec = max(0, min(6, decimals));
    var scale: i64 = 1;
    var di: i64 = 0;
    while di < dec {
        scale *= 10;
        di += 1;
    }
    let scaled: i64 = floor(av * scale + 0.5) as i64;
    let whole: i64 = scaled / scale;
    let frac: i64 = scaled % scale;
    if neg && scaled > 0 {
        out.push('-');
    }
    var rev: u8[..24] = [];
    if whole == 0 {
        rev.push('0');
    } else {
        var tmp = whole;
        var grp: i64 = 0;
        while tmp > 0 {
            if grp > 0 && (grp % 3) == 0 { rev.push(','); }
            rev.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
            grp += 1;
        }
    }
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }
    if dec > 0 {
        out.push('.');
        var fdigits: u8[..8] = [];
        var ftmp = frac;
        var fi: i64 = 0;
        while fi < dec {
            fdigits.push(('0' + (ftmp % 10)) as u8);
            ftmp /= 10;
            fi += 1;
        }
        var fj = dec - 1;
        while fj >= 0 {
            out.push(fdigits[fj]);
            fj -= 1;
        }
    }
    out
}

// Non-negative grouped number formatting matching Rust `format_number(4_999.0, 2) == "4,999.00"`.
fn format_number(value: f64, decimals: i64 = 2) -> u8[..32] {
    let safe: f64 = if is_finite(value) && value > 0.0 { value } else { 0.0 };
    format_comma_f64(safe, decimals)
}

// Clean percentage string ("15" for integers, "12.5" for fractional).
fn format_clean_pct(pct: f64) -> u8[..16] {
    let safe: f64 = if is_finite(pct) { max(0.0, min(100.0, pct)) } else { 0.0 };
    let fl = floor(safe);
    let fract = abs(safe - fl);
    if fract < 0.005 || fract > 0.995 {
        let iv: i64 = floor(safe + 0.5) as i64;
        return buf16(str(iv));
    }
    let tenths: i64 = floor(safe * 10.0 + 0.5) as i64;
    let w = tenths / 10;
    let f = tenths % 10;
    buf16(str(w, ".", f))
}

fn parse_amount(raw: const u8[:]) -> f64, bool {
    var int_p: f64 = 0.0;
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    var in_frac = false;
    var digits: i64 = 0;
    var seen_sign = false;
    var neg = false;
    var idx: i64 = 0;
    while idx < raw.len {
        let ch = raw[idx];
        if ch == ',' || ch == '$' || ch == '%' || is_ascii_ws(ch) {
            idx += 1;
            continue;
        }
        if (ch == '-' || ch == '+') && digits == 0 && !in_frac && !seen_sign {
            seen_sign = true;
            neg = ch == '-';
            idx += 1;
            continue;
        }
        if ch == '.' && !in_frac {
            in_frac = true;
            idx += 1;
            continue;
        }
        if ch >= '0' && ch <= '9' {
            if in_frac {
                frac_p = frac_p * 10.0 + (ch - '0');
                frac_d *= 10.0;
            } else {
                int_p = int_p * 10.0 + (ch - '0');
            }
            digits += 1;
            idx += 1;
            continue;
        }
        return 0.0, false;
    }
    if digits == 0 { return 0.0, false; }
    let mag = int_p + frac_p / frac_d;
    if !is_finite(mag) { return 0.0, false; }
    return (if neg { -mag } else { mag }), true;
}

// --- Public Date Type & Calendar Math (1:1 Rust Parity) ---

// Simple `YYYY-MM-DD` calendar date used by `BillingSchedule`.
struct BillingDate {
    year: i64 = 2026,
    month: i64 = 1,
    day: i64 = 1,
}

fn is_leap_year(year: i64) -> bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

fn days_in_month(year: i64, month: i64) -> i64 {
    if month == 1 || month == 3 || month == 5 || month == 7 || month == 8 || month == 10 || month == 12 {
        return 31;
    }
    if month == 4 || month == 6 || month == 9 || month == 11 {
        return 30;
    }
    if month == 2 {
        return if is_leap_year(year) { 29 } else { 28 };
    }
    30
}

// Weekday offset (`0 = Monday .. 6 = Sunday`) via Sakamoto's algorithm.
fn weekday_monday_zero(year: i64, month: i64, day: i64) -> i64 {
    let t: i64[12] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    var y = year;
    if month < 3 { y -= 1; }
    let mi = max(0, min(11, month - 1));
    var sun = (y + y / 4 - y / 100 + y / 400 + t[mi] + day) % 7;
    if sun < 0 { sun += 7; }
    (sun + 6) % 7
}

fn billing_date_default() -> BillingDate {
    BillingDate { year: 2026, month: 1, day: 1 }
}

// Construct a clamped `BillingDate`.
fn billing_date_new(year: i64, month: i64, day: i64) -> BillingDate {
    let m = max(1, min(12, month));
    let max_d = days_in_month(year, m);
    BillingDate { year: year, month: m, day: max(1, min(max_d, day)) }
}

fn date_eq(lhs: BillingDate, rhs: BillingDate) -> bool {
    lhs.year == rhs.year && lhs.month == rhs.month && lhs.day == rhs.day
}

fn parse_uint_seg(seg: const u8[:]) -> i64, bool {
    if seg.len == 0 || seg.len > 6 { return 0, false; }
    var acc: i64 = 0;
    var idx: i64 = 0;
    while idx < seg.len {
        let ch = seg[idx];
        if ch < '0' || ch > '9' { return 0, false; }
        acc = acc * 10 + (ch - '0');
        idx += 1;
    }
    return acc, true;
}

// Parse `"YYYY-MM-DD"`, returning `(default, false)` if malformed or out-of-range.
fn parse_iso(raw: const u8[:]) -> BillingDate, bool {
    let s = trim_ws(raw);
    var dash1: i64 = -1;
    var dash2: i64 = -1;
    var idx: i64 = 0;
    while idx < s.len {
        if s[idx] == '-' {
            if dash1 < 0 { dash1 = idx; }
            else if dash2 < 0 { dash2 = idx; }
            else { return billing_date_default(), false; }
        }
        idx += 1;
    }
    if dash1 <= 0 || dash2 <= dash1 + 1 || dash2 + 1 >= s.len {
        return billing_date_default(), false;
    }
    let y, ok_y = parse_uint_seg(s[0..dash1]);
    let m, ok_m = parse_uint_seg(s[(dash1 + 1)..dash2]);
    let d, ok_d = parse_uint_seg(s[(dash2 + 1)..s.len]);
    if !ok_y || !ok_m || !ok_d { return billing_date_default(), false; }
    if m < 1 || m > 12 || d <= 0 || d > days_in_month(y, m) {
        return billing_date_default(), false;
    }
    return billing_date_new(y, m, d), true;
}

// Format as zero-padded `"YYYY-MM-DD"`.
fn to_iso(d: BillingDate) -> u8[..16] {
    var out: u8[..16] = [];
    let y = max(0, min(9999, d.year));
    let m = max(1, min(12, d.month));
    let day = max(1, min(31, d.day));
    out.push(('0' + (y / 1000) % 10) as u8);
    out.push(('0' + (y / 100) % 10) as u8);
    out.push(('0' + (y / 10) % 10) as u8);
    out.push(('0' + (y % 10)) as u8);
    out.push('-');
    out.push(('0' + (m / 10) % 10) as u8);
    out.push(('0' + (m % 10)) as u8);
    out.push('-');
    out.push(('0' + (day / 10) % 10) as u8);
    out.push(('0' + (day % 10)) as u8);
    out
}

// Add `months` calendar months, clamping day-of-month cleanly (including leap years).
fn add_months(d: BillingDate, months: i64) -> BillingDate {
    let total = d.year * 12 + (d.month - 1) + months;
    var y = total / 12;
    var rem = total % 12;
    if rem < 0 {
        rem += 12;
        y -= 1;
    }
    let m = rem + 1;
    let clamped_day = min(d.day, days_in_month(y, m));
    BillingDate { year: y, month: m, day: clamped_day }
}

fn en_month_short(m: i64) -> const u8[:] {
    match m {
        1 => "Jan",
        2 => "Feb",
        3 => "Mar",
        4 => "Apr",
        5 => "May",
        6 => "Jun",
        7 => "Jul",
        8 => "Aug",
        9 => "Sep",
        10 => "Oct",
        11 => "Nov",
        _ => "Dec",
    }
}

fn en_month_full(m: i64) -> const u8[:] {
    match m {
        1 => "January",
        2 => "February",
        3 => "March",
        4 => "April",
        5 => "May",
        6 => "June",
        7 => "July",
        8 => "August",
        9 => "September",
        10 => "October",
        11 => "November",
        _ => "December",
    }
}

// Format for human display (`"1 Jan 2026"` in EN, `"2026年1月1日"` in ZH).
fn display(d: BillingDate, ui: const kui_ui::Ui&) -> u8[..48] {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if zh {
        return buf48(str(d.year, "年", d.month, "月", d.day, "日"));
    }
    buf48(str(d.day, " ", en_month_short(d.month), " ", d.year))
}

// --- Public Enums: PhaseDuration, RepeatCadence, BillingTiming ---

enum PhaseDuration {
    Milestone,
    OneMonth,
    ThreeMonths,
    SixMonths,
    TwelveMonths,
    TwentyFourMonths,
}

let PHASE_DURATION_ALL: PhaseDuration[6] = [
    PhaseDuration.Milestone,
    PhaseDuration.OneMonth,
    PhaseDuration.ThreeMonths,
    PhaseDuration.SixMonths,
    PhaseDuration.TwelveMonths,
    PhaseDuration.TwentyFourMonths,
];

fn phase_duration_all() -> PhaseDuration[6] {
    PHASE_DURATION_ALL
}

// Number of calendar months (`(0, false)` for `Milestone`, `(m, true)` otherwise).
fn months(d: PhaseDuration) -> i64, bool {
    match d {
        Milestone => { return 0, false; },
        OneMonth => { return 1, true; },
        ThreeMonths => { return 3, true; },
        SixMonths => { return 6, true; },
        TwelveMonths => { return 12, true; },
        TwentyFourMonths => { return 24, true; },
    }
}

fn key(d: PhaseDuration) -> const u8[:] {
    match d {
        Milestone => "milestone",
        OneMonth => "1m",
        ThreeMonths => "3m",
        SixMonths => "6m",
        TwelveMonths => "12m",
        TwentyFourMonths => "24m",
    }
}

fn label(d: PhaseDuration, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        Milestone => kui::tr(ui, "Milestone", "里程碑结算"),
        OneMonth => kui::tr(ui, "1 month", "1 个月"),
        ThreeMonths => kui::tr(ui, "3 months", "3 个月"),
        SixMonths => kui::tr(ui, "6 months", "6 个月"),
        TwelveMonths => kui::tr(ui, "12 months", "12 个月"),
        TwentyFourMonths => kui::tr(ui, "24 months", "24 个月"),
    }
}

fn hint(d: PhaseDuration, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        Milestone => kui::tr(ui, "Single phase", "单次阶段交付"),
        OneMonth => kui::tr(ui, "1 cycle", "1 个月度周期"),
        ThreeMonths => kui::tr(ui, "1 quarter", "1 个季度周期"),
        SixMonths => kui::tr(ui, "2 quarters", "半年期合同"),
        TwelveMonths => kui::tr(ui, "Annual term", "年度标准合同"),
        TwentyFourMonths => kui::tr(ui, "2-year term", "两年期合同"),
    }
}

enum RepeatCadence {
    Once,
    Monthly,
    Quarterly,
    Yearly,
}

let REPEAT_CADENCE_ALL: RepeatCadence[4] = [
    RepeatCadence.Once,
    RepeatCadence.Monthly,
    RepeatCadence.Quarterly,
    RepeatCadence.Yearly,
];

fn repeat_cadence_all() -> RepeatCadence[4] {
    REPEAT_CADENCE_ALL
}

fn occurrences(c: RepeatCadence, duration: PhaseDuration) -> i64 {
    let raw_m, has_m = duration.months();
    let m = if has_m { max(1, raw_m) } else { 1 };
    match c {
        Once => 1,
        Monthly => m,
        Quarterly => max(1, (m + 2) / 3),
        Yearly => max(1, (m + 11) / 12),
    }
}

fn key(c: RepeatCadence) -> const u8[:] {
    match c {
        Once => "once",
        Monthly => "monthly",
        Quarterly => "quarterly",
        Yearly => "yearly",
    }
}

fn short_label(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => kui::tr(ui, "Once", "一次性"),
        Monthly => kui::tr(ui, "Monthly", "按月"),
        Quarterly => kui::tr(ui, "Quarterly", "按季"),
        Yearly => kui::tr(ui, "Yearly", "按年"),
    }
}

fn menu_label(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => kui::tr(ui, "Once", "一次性计费"),
        Monthly => kui::tr(ui, "Every month", "每月重复"),
        Quarterly => kui::tr(ui, "Every quarter", "每季度重复"),
        Yearly => kui::tr(ui, "Every year", "每年重复"),
    }
}

fn unit_suffix(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => "",
        Monthly => kui::tr(ui, "/ mo", "/ 月"),
        Quarterly => kui::tr(ui, "/ qtr", "/ 季"),
        Yearly => kui::tr(ui, "/ yr", "/ 年"),
    }
}

enum BillingTiming {
    InAdvance,
    InArrears,
}

let BILLING_TIMING_ALL: BillingTiming[2] = [
    BillingTiming.InAdvance,
    BillingTiming.InArrears,
];

fn billing_timing_all() -> BillingTiming[2] {
    BILLING_TIMING_ALL
}

fn key(t: BillingTiming) -> const u8[:] {
    match t {
        InAdvance => "in-advance",
        InArrears => "in-arrears",
    }
}

fn inline_label(t: BillingTiming, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        InAdvance => kui::tr(ui, "billed in advance", "预付计费 (In advance)"),
        InArrears => kui::tr(ui, "billed in arrears", "后付计费 (In arrears)"),
    }
}

fn menu_label(t: BillingTiming, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        InAdvance => kui::tr(ui, "In advance", "期初预付 (In advance)"),
        InArrears => kui::tr(ui, "In arrears", "期末后付 (In arrears)"),
    }
}

// --- Catalog Item, Schedule Line, Totals, Snapshot & Typed Events ---

struct BillingCatalogItem {
    id: u8[..32] = [],
    name: u8[..64] = [],
    name_zh: u8[..64] = [],
    repeat: RepeatCadence = RepeatCadence.Monthly,
    price: f64 = 0.0,
}

fn catalog_item_new(
    id: const u8[:],
    name: const u8[:],
    repeat: RepeatCadence,
    price: f64,
) -> BillingCatalogItem {
    let safe_price: f64 = if is_finite(price) { max(0.0, price) } else { 0.0 };
    BillingCatalogItem {
        id: buf32(id),
        name: buf64(name),
        name_zh: buf64(name),
        repeat: repeat,
        price: safe_price,
    }
}

fn with_name_zh(item: BillingCatalogItem, zh: const u8[:]) -> BillingCatalogItem {
    var out = item;
    out.name_zh = buf64(zh);
    out
}

fn default_catalog() -> BillingCatalogItem[..16] {
    var out: BillingCatalogItem[..16] = [];
    out.push(catalog_item_new("platform", "Platform license", RepeatCadence.Monthly, 1200.0).with_name_zh("平台基础订阅许可"));
    out.push(catalog_item_new("seats", "Enterprise seats (25)", RepeatCadence.Monthly, 750.0).with_name_zh("企业版席位包 (25 席)"));
    out.push(catalog_item_new("support", "Dedicated support", RepeatCadence.Quarterly, 2400.0).with_name_zh("专属技术支持"));
    out.push(catalog_item_new("setup-kit", "Set-up & onboarding", RepeatCadence.Once, 4999.0).with_name_zh("实施与导入服务"));
    out.push(catalog_item_new("soc2", "Compliance & SSO", RepeatCadence.Yearly, 3600.0).with_name_zh("合规审计与单点登录"));
    out
}

enum ScheduleLineKind {
    Product,
    Discount,
    Minimum,
}

struct ScheduleLine {
    id: u8[..32] = [],
    kind: ScheduleLineKind = ScheduleLineKind.Product,
    name: u8[..64] = [],
    name_zh: u8[..64] = [],
    repeat: RepeatCadence = RepeatCadence.Once,
    timing: BillingTiming = BillingTiming.InAdvance,
    price: f64 = 0.0,
    code: u8[..32] = [],
    percent: f64 = 0.0,
    amount: f64 = 0.0,
}

fn product(
    id: const u8[:],
    name: const u8[:],
    repeat: RepeatCadence,
    timing: BillingTiming,
    price: f64,
) -> ScheduleLine {
    let safe_p: f64 = if is_finite(price) { max(0.0, price) } else { 0.0 };
    ScheduleLine {
        id: buf32(id),
        kind: ScheduleLineKind.Product,
        name: buf64(name),
        name_zh: buf64(name),
        repeat: repeat,
        timing: timing,
        price: safe_p,
        code: [],
        percent: 0.0,
        amount: 0.0,
    }
}

fn with_name_zh(line: ScheduleLine, zh: const u8[:]) -> ScheduleLine {
    var out = line;
    if out.kind == ScheduleLineKind.Product {
        out.name_zh = buf64(zh);
    }
    out
}

fn discount(id: const u8[:], code: const u8[:], percent: f64) -> ScheduleLine {
    let safe_pct: f64 = if is_finite(percent) { max(0.0, min(100.0, percent)) } else { 0.0 };
    ScheduleLine {
        id: buf32(id),
        kind: ScheduleLineKind.Discount,
        name: [],
        name_zh: [],
        repeat: RepeatCadence.Once,
        timing: BillingTiming.InAdvance,
        price: 0.0,
        code: buf32(code),
        percent: safe_pct,
        amount: 0.0,
    }
}

fn minimum(id: const u8[:], amount: f64) -> ScheduleLine {
    let safe_amt: f64 = if is_finite(amount) { max(0.0, amount) } else { 0.0 };
    ScheduleLine {
        id: buf32(id),
        kind: ScheduleLineKind.Minimum,
        name: [],
        name_zh: [],
        repeat: RepeatCadence.Once,
        timing: BillingTiming.InAdvance,
        price: 0.0,
        code: [],
        percent: 0.0,
        amount: safe_amt,
    }
}

fn line_formatted_value(line: const ScheduleLine&) -> u8[..32] {
    match line.kind {
        Product => format_number(line.price, 2),
        Discount => buf32(format_clean_pct(line.percent)),
        Minimum => format_number(line.amount, 2),
    }
}

fn default_schedule_lines() -> ScheduleLine[..16] {
    var out: ScheduleLine[..16] = [];
    out.push(
        product("setup", "Set-up fee", RepeatCadence.Once, BillingTiming.InAdvance, 4999.0)
            .with_name_zh("实施部署费")
    );
    out
}

struct BillingTotals {
    first_subtotal: f64 = 0.0,
    first_discount: f64 = 0.0,
    first_invoice: f64 = 0.0,
    phase_subtotal: f64 = 0.0,
    phase_discount: f64 = 0.0,
    phase_total: f64 = 0.0,
    minimum_applied: bool = false,
}

struct BillingScheduleSnapshot {
    phase: u8[..64] = [],
    start: u8[..16] = [],
    duration: PhaseDuration = PhaseDuration.Milestone,
    lines: ScheduleLine[..16] = [],
    totals: BillingTotals = BillingTotals {},
}

enum BillingScheduleEvent {
    Changed { snapshot: BillingScheduleSnapshot },
    LineAdded { line: ScheduleLine },
    LineRemoved { id: u8[..32] },
}

enum ActivePopover {
    None,
    Calendar,
    Duration,
    Catalog,
    LineRepeat,
    LineTiming,
}

struct LineEditorSlot {
    line_id: u8[..32] = [],
    value_editor: kui::Editor = kui::Editor { .. },
    has_code: bool = false,
    code_editor: kui::Editor = kui::Editor { .. },
    has_val_backup: bool = false,
    val_backup: f64 = 0.0,
    has_code_backup: bool = false,
    code_backup: u8[..32] = [],
}

struct EnteringLine {
    id: u8[..32] = [],
    ready: bool = false,
}

struct ExitingLine {
    line: ScheduleLine = ScheduleLine {},
    started_at: f64 = -10.0,
}

// --- Main BillingSchedule State Struct ---

struct BillingSchedule {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    title_buf: u8[..64] = [],
    title_zh_buf: u8[..64] = [],
    phase_buf: u8[..64] = [],
    currency_buf: u8[..8] = [],
    start: BillingDate = BillingDate { year: 2026, month: 1, day: 1 },
    duration_val: PhaseDuration = PhaseDuration.Milestone,
    catalog_items: BillingCatalogItem[..16] = [],
    line_items: ScheduleLine[..16] = [],
    entering_ids: EnteringLine[..16] = [],
    exiting_lines: ExitingLine[..16] = [],
    next_seq: i64 = 10,
    popover: ActivePopover = ActivePopover.None,
    popover_line_id: u8[..32] = [],
    cal_year: i64 = 2026,
    cal_month: i64 = 1,
    phase_editor: kui::Editor = kui::Editor { .. },
    has_phase_backup: bool = false,
    phase_backup: u8[..64] = [],
    line_editors: LineEditorSlot[..16] = [],
    last_focused_ed: u64 = 0,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 560.0,
    last_vp_w: f32 = 0.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: BillingScheduleEvent[..8] = [],
}

// --- Internal Editor Sync & Event Helpers ---

fn id_str(s: const BillingSchedule&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "billing-schedule"
}

fn find_line_idx(s: const BillingSchedule&, line_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < s.line_items.len {
        if bytes_eq(s.line_items[idx].id, line_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_editor_slot(s: const BillingSchedule&, line_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < s.line_editors.len {
        if bytes_eq(s.line_editors[idx].line_id, line_id) { return idx; }
        idx += 1;
    }
    -1
}

fn remove_editor_slot(s: BillingSchedule&, line_id: const u8[:]) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < s.line_editors.len {
        if !bytes_eq(s.line_editors[src].line_id, line_id) {
            if dst != src {
                s.line_editors[dst] = s.line_editors[src];
            }
            dst += 1;
        }
        src += 1;
    }
    s.line_editors.resize(dst);
}

fn ensure_line_editor(s: BillingSchedule&, line: const ScheduleLine&) {
    if find_editor_slot(s, line.id) >= 0 { return; }
    if s.line_editors.len >= MAX_LINES { return; }
    let sid = s.id_str();
    var slot = LineEditorSlot {
        line_id: line.id,
        value_editor: kui::editor_new(str(sid, "-val-", line.id), kui::InputMode.InlineSingle, "Amount"),
        has_code: false,
        code_editor: kui::Editor { .. },
        has_val_backup: false,
        val_backup: 0.0,
        has_code_backup: false,
        code_backup: [],
    };
    slot.value_editor.set_text(line_formatted_value(line));
    if line.kind == ScheduleLineKind.Discount {
        slot.has_code = true;
        slot.code_editor = kui::editor_new(str(sid, "-code-", line.id), kui::InputMode.InlineSingle, "COUPON");
        slot.code_editor.set_text(line.code);
    }
    s.line_editors.push(slot);
}

fn sync_editors(s: BillingSchedule&) {
    // Compact orphaned editor slots whose line was removed (zero leaks).
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < s.line_editors.len {
        if find_line_idx(s, s.line_editors[src].line_id) >= 0 {
            if dst != src {
                s.line_editors[dst] = s.line_editors[src];
            }
            dst += 1;
        }
        src += 1;
    }
    s.line_editors.resize(dst);

    // Ensure every active line has a stable-ID editor slot.
    var li: i64 = 0;
    while li < s.line_items.len {
        ensure_line_editor(s, s.line_items[li]);
        li += 1;
    }
}

fn push_event(s: BillingSchedule&, ev: BillingScheduleEvent) {
    if s.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < s.event_log.len {
            s.event_log[idx] = s.event_log[idx + 1];
            idx += 1;
        }
        s.event_log.resize(MAX_EVENTS - 1);
    }
    s.event_log.push(ev);
}

fn emit_changed(s: BillingSchedule&) {
    push_event(s, BillingScheduleEvent.Changed { snapshot: s.snapshot() });
}

fn init_schedule(s: BillingSchedule&, id: const u8[:]) {
    let clean_id = if id.len > 0 { id } else { "billing-schedule" };
    s.initialized = true;
    s.id_buf = buf64(clean_id);
    s.title_buf = buf64("Create a billing schedule");
    s.title_zh_buf = buf64("创建计费排期阶段");
    s.phase_buf = buf64("Build-out phase");
    s.currency_buf = buf8("$");
    s.start = billing_date_default();
    s.duration_val = PhaseDuration.Milestone;
    s.catalog_items = default_catalog();
    s.line_items = default_schedule_lines();
    s.entering_ids.resize(0);
    s.exiting_lines.resize(0);
    s.next_seq = 10;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    s.cal_year = 2026;
    s.cal_month = 1;
    s.phase_editor = kui::editor_new(str(clean_id, "-phase-ed"), kui::InputMode.InlineSingle, "Phase name");
    s.phase_editor.set_text(s.phase_buf);
    s.has_phase_backup = false;
    s.phase_backup.resize(0);
    s.line_editors.resize(0);
    s.last_focused_ed = 0;
    s.loading = false;
    s.empty = false;
    s.measured_width = 560.0;
    s.last_vp_w = 0.0;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.event_log.resize(0);
    sync_editors(s);
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

fn new(id: const u8[:]) -> BillingSchedule {
    var s = BillingSchedule {};
    init_schedule(s, id);
    s
}

fn with_title(s: BillingSchedule, title: const u8[:]) -> BillingSchedule {
    var out = s;
    out.title_buf = buf64(title);
    out.title_zh_buf = buf64(title);
    out
}

fn with_phase(s: BillingSchedule, phase: const u8[:]) -> BillingSchedule {
    var out = s;
    out.phase_buf = buf64(phase);
    out.phase_editor.set_text(out.phase_buf);
    out
}

fn with_currency(s: BillingSchedule, currency: const u8[:]) -> BillingSchedule {
    var out = s;
    out.currency_buf = buf8(currency);
    out
}

fn with_default_start(s: BillingSchedule, iso_date: const u8[:]) -> BillingSchedule {
    var out = s;
    let parsed, ok = parse_iso(iso_date);
    if ok {
        out.start = parsed;
        out.cal_year = parsed.year;
        out.cal_month = parsed.month;
    }
    out
}

fn with_duration(s: BillingSchedule, duration: PhaseDuration) -> BillingSchedule {
    var out = s;
    out.duration_val = duration;
    out
}

fn with_catalog(s: BillingSchedule, items: const BillingCatalogItem[:]) -> BillingSchedule {
    var out = s;
    out.catalog_items.resize(0);
    let n = min(items.len, MAX_CATALOG);
    var idx: i64 = 0;
    while idx < n {
        out.catalog_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_lines(s: BillingSchedule, items: const ScheduleLine[:]) -> BillingSchedule {
    var out = s;
    out.line_items.resize(0);
    out.line_editors.resize(0);
    let n = min(items.len, MAX_LINES);
    var idx: i64 = 0;
    while idx < n {
        out.line_items.push(items[idx]);
        idx += 1;
    }
    sync_editors(out);
    out
}

fn with_loading(s: BillingSchedule, loading: bool) -> BillingSchedule {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: BillingSchedule, empty: bool) -> BillingSchedule {
    var out = s;
    out.empty = empty;
    out
}

// --- Public Getters & Domain Methods (1:1 Rust Parity) ---

fn phase(s: const BillingSchedule&) -> const u8[:] {
    s.phase_buf
}

fn start_date(s: const BillingSchedule&) -> BillingDate {
    s.start
}

fn duration(s: const BillingSchedule&) -> PhaseDuration {
    s.duration_val
}

fn lines(s: const BillingSchedule&) -> const ScheduleLine[:] {
    s.line_items
}

fn catalog(s: const BillingSchedule&) -> const BillingCatalogItem[:] {
    s.catalog_items
}

fn events(s: const BillingSchedule&) -> const BillingScheduleEvent[:] {
    s.event_log
}

fn take_events(s: BillingSchedule&) -> BillingScheduleEvent[..8] {
    var out: BillingScheduleEvent[..8] = [];
    var idx: i64 = 0;
    while idx < s.event_log.len {
        out.push(s.event_log[idx]);
        idx += 1;
    }
    s.event_log.resize(0);
    out
}

fn clear_events(s: BillingSchedule&) {
    s.event_log.resize(0);
}

fn has_discount(s: const BillingSchedule&) -> bool {
    var idx: i64 = 0;
    while idx < s.line_items.len {
        if s.line_items[idx].kind == ScheduleLineKind.Discount { return true; }
        idx += 1;
    }
    false
}

fn has_minimum(s: const BillingSchedule&) -> bool {
    var idx: i64 = 0;
    while idx < s.line_items.len {
        if s.line_items[idx].kind == ScheduleLineKind.Minimum { return true; }
        idx += 1;
    }
    false
}

fn totals(s: const BillingSchedule&) -> BillingTotals {
    var first_subtotal: f64 = 0.0;
    var phase_subtotal: f64 = 0.0;
    var discount_pct: f64 = 0.0;
    var min_floor: f64 = 0.0;

    var idx: i64 = 0;
    while idx < s.line_items.len {
        let ln = s.line_items[idx];
        match ln.kind {
            Product => {
                let unit: f64 = if is_finite(ln.price) { max(0.0, ln.price) } else { 0.0 };
                let count: f64 = ln.repeat.occurrences(s.duration_val);
                phase_subtotal += unit * count;
                if ln.timing == BillingTiming.InAdvance {
                    first_subtotal += unit;
                }
            },
            Discount => {
                if is_finite(ln.percent) {
                    let clamped = max(0.0, min(100.0, ln.percent));
                    discount_pct = max(0.0, min(100.0, discount_pct + clamped));
                }
            },
            Minimum => {
                if is_finite(ln.amount) {
                    min_floor = max(min_floor, max(0.0, ln.amount));
                }
            },
        }
        idx += 1;
    }

    let rate = discount_pct / 100.0;
    let first_discount = first_subtotal * rate;
    let first_invoice = max(0.0, first_subtotal - first_discount);

    let phase_discount = phase_subtotal * rate;
    let discounted_phase = max(0.0, phase_subtotal - phase_discount);
    let minimum_applied = min_floor > discounted_phase + 0.004;
    let phase_total = max(discounted_phase, min_floor);

    BillingTotals {
        first_subtotal: first_subtotal,
        first_discount: first_discount,
        first_invoice: first_invoice,
        phase_subtotal: phase_subtotal,
        phase_discount: phase_discount,
        phase_total: phase_total,
        minimum_applied: minimum_applied,
    }
}

fn snapshot(s: const BillingSchedule&) -> BillingScheduleSnapshot {
    var snap_lines: ScheduleLine[..16] = [];
    var idx: i64 = 0;
    while idx < s.line_items.len {
        snap_lines.push(s.line_items[idx]);
        idx += 1;
    }
    BillingScheduleSnapshot {
        phase: s.phase_buf,
        start: s.start.to_iso(),
        duration: s.duration_val,
        lines: snap_lines,
        totals: s.totals(),
    }
}

fn set_start_date(s: BillingSchedule&, date: BillingDate) {
    s.start = date;
    s.cal_year = date.year;
    s.cal_month = date.month;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    emit_changed(s);
}

fn set_duration(s: BillingSchedule&, duration: PhaseDuration) {
    s.duration_val = duration;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    emit_changed(s);
}

fn push_entering_id(s: BillingSchedule&, lid: const u8[:]) {
    var idx: i64 = 0;
    while idx < s.entering_ids.len {
        if bytes_eq(s.entering_ids[idx].id, lid) {
            s.entering_ids[idx].ready = false;
            return;
        }
        idx += 1;
    }
    if s.entering_ids.len < MAX_LINES {
        s.entering_ids.push(EnteringLine { id: buf32(lid), ready: false });
    }
}

fn add_catalog_product(s: BillingSchedule&, index: i64) -> bool {
    if index < 0 || index >= s.catalog_items.len || s.line_items.len >= MAX_LINES {
        return false;
    }
    let item = s.catalog_items[index];
    s.next_seq += 1;
    let lid = buf32(str("prod-", s.next_seq));
    let line = product(lid, item.name, item.repeat, BillingTiming.InAdvance, item.price)
        .with_name_zh(item.name_zh);
    s.empty = false;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    push_entering_id(s, line.id);
    s.line_items.push(line);
    ensure_line_editor(s, line);
    push_event(s, BillingScheduleEvent.LineAdded { line: line });
    emit_changed(s);
    true
}

fn add_product_line(s: BillingSchedule&, index: i64) -> bool {
    s.add_catalog_product(index)
}

fn add_product_line(
    s: BillingSchedule&,
    name: const u8[:],
    repeat: RepeatCadence,
    timing: BillingTiming,
    price: f64,
) -> bool {
    if s.line_items.len >= MAX_LINES { return false; }
    s.next_seq += 1;
    let lid = buf32(str("prod-", s.next_seq));
    let line = product(lid, name, repeat, timing, price);
    s.empty = false;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    push_entering_id(s, line.id);
    s.line_items.push(line);
    ensure_line_editor(s, line);
    push_event(s, BillingScheduleEvent.LineAdded { line: line });
    emit_changed(s);
    true
}

fn add_discount_line(s: BillingSchedule&) -> bool {
    if s.has_discount() || s.line_items.len >= MAX_LINES {
        return false;
    }
    s.next_seq += 1;
    let line = discount(str("disc-", s.next_seq), "ANNUAL15", 15.0);
    s.empty = false;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    push_entering_id(s, line.id);
    s.line_items.push(line);
    ensure_line_editor(s, line);
    push_event(s, BillingScheduleEvent.LineAdded { line: line });
    emit_changed(s);
    true
}

fn add_minimum_line(s: BillingSchedule&) -> bool {
    if s.has_minimum() || s.line_items.len >= MAX_LINES {
        return false;
    }
    s.next_seq += 1;
    let line = minimum(str("min-", s.next_seq), 10000.0);
    s.empty = false;
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    push_entering_id(s, line.id);
    s.line_items.push(line);
    ensure_line_editor(s, line);
    push_event(s, BillingScheduleEvent.LineAdded { line: line });
    emit_changed(s);
    true
}

fn remove_line(s: BillingSchedule&, line_id: const u8[:]) -> bool {
    let pos = find_line_idx(s, line_id);
    if pos < 0 { return false; }
    let removed = s.line_items[pos];

    // Compact lines
    var idx = pos;
    while idx + 1 < s.line_items.len {
        s.line_items[idx] = s.line_items[idx + 1];
        idx += 1;
    }
    s.line_items.resize(s.line_items.len - 1);

    // Retain entering_ids != line_id
    var edst: i64 = 0;
    var esrc: i64 = 0;
    while esrc < s.entering_ids.len {
        if !bytes_eq(s.entering_ids[esrc].id, line_id) {
            if edst != esrc { s.entering_ids[edst] = s.entering_ids[esrc]; }
            edst += 1;
        }
        esrc += 1;
    }
    s.entering_ids.resize(edst);

    // Retain exiting_lines != line_id, then push exiting entry
    var xdst: i64 = 0;
    var xsrc: i64 = 0;
    while xsrc < s.exiting_lines.len {
        if !bytes_eq(s.exiting_lines[xsrc].line.id, line_id) {
            if xdst != xsrc { s.exiting_lines[xdst] = s.exiting_lines[xsrc]; }
            xdst += 1;
        }
        xsrc += 1;
    }
    s.exiting_lines.resize(xdst);
    if s.exiting_lines.len < MAX_EXITING {
        s.exiting_lines.push(ExitingLine { line: removed, started_at: kui_ui::now_secs() });
    }

    // Remove and compact editor slot (zero leaks)
    remove_editor_slot(s, line_id);

    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    push_event(s, BillingScheduleEvent.LineRemoved { id: buf32(line_id) });
    emit_changed(s);
    true
}

fn set_line_repeat(s: BillingSchedule&, line_id: const u8[:], repeat: RepeatCadence) -> bool {
    let pos = find_line_idx(s, line_id);
    var updated = false;
    if pos >= 0 && s.line_items[pos].kind == ScheduleLineKind.Product {
        s.line_items[pos].repeat = repeat;
        updated = true;
    }
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    if updated {
        emit_changed(s);
    }
    updated
}

fn set_line_timing(s: BillingSchedule&, line_id: const u8[:], timing: BillingTiming) -> bool {
    let pos = find_line_idx(s, line_id);
    var updated = false;
    if pos >= 0 && s.line_items[pos].kind == ScheduleLineKind.Product {
        s.line_items[pos].timing = timing;
        updated = true;
    }
    s.popover = ActivePopover.None;
    s.popover_line_id.resize(0);
    if updated {
        emit_changed(s);
    }
    updated
}

fn set_line_amount(s: BillingSchedule&, line_id: const u8[:], raw_value: f64) -> bool {
    if !is_finite(raw_value) { return false; }
    let pos = find_line_idx(s, line_id);
    if pos < 0 { return false; }

    var formatted: u8[..32] = [];
    match s.line_items[pos].kind {
        Product => {
            s.line_items[pos].price = max(0.0, min(9999999.0, raw_value));
            formatted = format_number(s.line_items[pos].price, 2);
        },
        Discount => {
            s.line_items[pos].percent = max(0.0, min(100.0, raw_value));
            formatted = buf32(format_clean_pct(s.line_items[pos].percent));
        },
        Minimum => {
            s.line_items[pos].amount = max(0.0, min(9999999.0, raw_value));
            formatted = format_number(s.line_items[pos].amount, 2);
        },
    }

    let slot_i = find_editor_slot(s, line_id);
    if slot_i >= 0 {
        s.line_editors[slot_i].value_editor.set_text(formatted);
        s.line_editors[slot_i].has_val_backup = false;
    }
    emit_changed(s);
    true
}

fn set_toast(s: BillingSchedule&, msg: const u8[:]) {
    s.toast_msg = buf96(msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

// --- Pre-Render Interaction & Input Processing (Zero 1-Frame Stale Bugs) ---

fn line_numeric_value(ln: const ScheduleLine&) -> f64 {
    match ln.kind {
        Product => ln.price,
        Discount => ln.percent,
        Minimum => ln.amount,
    }
}

fn restore_line_numeric_value(s: BillingSchedule&, pos: i64, val: f64) {
    match s.line_items[pos].kind {
        Product => { s.line_items[pos].price = max(0.0, min(9999999.0, val)); },
        Discount => { s.line_items[pos].percent = max(0.0, min(100.0, val)); },
        Minimum => { s.line_items[pos].amount = max(0.0, min(9999999.0, val)); },
    }
}

fn commit_phase_editor(s: BillingSchedule&) {
    let trimmed = trim_ws(s.phase_editor.text_value());
    if trimmed.len == 0 {
        s.phase_editor.set_text(s.phase_buf);
    } else {
        let next_phase = buf64(trimmed);
        s.phase_buf = next_phase;
        s.phase_editor.set_text(s.phase_buf);
        emit_changed(s);
    }
    s.has_phase_backup = false;
}

fn commit_value_editor(s: BillingSchedule&, slot_i: i64) {
    if slot_i < 0 || slot_i >= s.line_editors.len { return; }
    let lid = s.line_editors[slot_i].line_id;
    let parsed, ok = parse_amount(s.line_editors[slot_i].value_editor.text_value());
    if ok {
        let _ = s.set_line_amount(lid, parsed);
    } else {
        let pos = find_line_idx(s, lid);
        if pos >= 0 {
            let restore = line_formatted_value(s.line_items[pos]);
            s.line_editors[slot_i].value_editor.set_text(restore);
        }
        s.line_editors[slot_i].has_val_backup = false;
    }
}

fn commit_code_editor(s: BillingSchedule&, slot_i: i64) {
    if slot_i < 0 || slot_i >= s.line_editors.len { return; }
    let lid = s.line_editors[slot_i].line_id;
    let upper = trim_upper_32(s.line_editors[slot_i].code_editor.text_value());
    let pos = find_line_idx(s, lid);
    if pos >= 0 && s.line_items[pos].kind == ScheduleLineKind.Discount {
        s.line_items[pos].code = upper;
        s.line_editors[slot_i].code_editor.set_text(upper);
        emit_changed(s);
    }
    s.line_editors[slot_i].has_code_backup = false;
}

fn active_popover_bounds_ids(
    pop: ActivePopover,
    pop_lid: const u8[:],
    base: u64,
) -> u64, u64 {
    match pop {
        Calendar => { return cal_pop_eid(base), start_btn_eid(base); },
        Duration => { return dur_pop_eid(base), dur_btn_eid(base); },
        Catalog => { return cat_pop_eid(base), add_prod_btn_eid(base); },
        LineRepeat => { return rep_pop_eid(base, pop_lid), rep_btn_eid(base, pop_lid); },
        LineTiming => { return tim_pop_eid(base, pop_lid), tim_btn_eid(base, pop_lid); },
        None => { return 0, 0; },
    }
}

fn calendar_cell_date(cal_year: i64, cal_month: i64, cell_idx: i64) -> BillingDate, bool {
    let start_off = weekday_monday_zero(cal_year, cal_month, 1);
    let cur_days = days_in_month(cal_year, cal_month);
    let prev_m = billing_date_new(cal_year, cal_month, 1).add_months(-1);
    let prev_days = days_in_month(prev_m.year, prev_m.month);
    let next_m = billing_date_new(cal_year, cal_month, 1).add_months(1);
    if cell_idx < start_off {
        let d = prev_days - (start_off - 1 - cell_idx);
        return billing_date_new(prev_m.year, prev_m.month, d), false;
    }
    if cell_idx - start_off < cur_days {
        let d = cell_idx - start_off + 1;
        return billing_date_new(cal_year, cal_month, d), true;
    }
    let d = cell_idx - start_off - cur_days + 1;
    return billing_date_new(next_m.year, next_m.month, d), false;
}

fn update_editors(s: BillingSchedule&, ui: kui_ui::Ui&, base: u64) -> bool {
    var handled_escape = false;

    // 1. Handle blur on any previously focused editor BEFORE processing new input.
    let blurred = if s.last_focused_ed != 0 && ui.focused_eid != s.last_focused_ed {
        s.last_focused_ed
    } else {
        0
    };
    if blurred != 0 {
        if blurred == s.phase_editor.id {
            commit_phase_editor(s);
        } else {
            var si: i64 = 0;
            while si < s.line_editors.len {
                if blurred == s.line_editors[si].value_editor.id {
                    commit_value_editor(s, si);
                    break;
                }
                if s.line_editors[si].has_code && blurred == s.line_editors[si].code_editor.id {
                    commit_code_editor(s, si);
                    break;
                }
                si += 1;
            }
        }
    }

    // 2. Process live input on Phase editor.
    if ui.is_focused(s.phase_editor.id) {
        if !s.has_phase_backup {
            s.has_phase_backup = true;
            s.phase_backup = s.phase_buf;
        }
        let pev = kui::edit_input(s.phase_editor, ui);
        if pev == kui::EditEvent.Changed {
            let trimmed = trim_ws(s.phase_editor.text_value());
            if trimmed.len > 0 {
                s.phase_buf = buf64(trimmed);
                emit_changed(s);
            }
        } else if pev == kui::EditEvent.Submitted {
            commit_phase_editor(s);
            ui.set_focus(base);
        } else if pev == kui::EditEvent.Cancelled {
            let changed_back = !bytes_eq(s.phase_buf, s.phase_backup);
            s.phase_buf = s.phase_backup;
            s.phase_editor.set_text(s.phase_buf);
            s.has_phase_backup = false;
            if changed_back { emit_changed(s); }
            ui.set_focus(base);
            handled_escape = true;
        }
    }

    // 3. Process live input on active line value & coupon code editors.
    var si: i64 = 0;
    while si < s.line_editors.len {
        let lid = s.line_editors[si].line_id;
        let pos = find_line_idx(s, lid);
        if pos >= 0 {
            if ui.is_focused(s.line_editors[si].value_editor.id) {
                if !s.line_editors[si].has_val_backup {
                    s.line_editors[si].has_val_backup = true;
                    s.line_editors[si].val_backup = line_numeric_value(s.line_items[pos]);
                }
                let vev = kui::edit_input(s.line_editors[si].value_editor, ui);
                if vev == kui::EditEvent.Changed {
                    let parsed, ok = parse_amount(s.line_editors[si].value_editor.text_value());
                    if ok {
                        restore_line_numeric_value(s, pos, parsed);
                    }
                } else if vev == kui::EditEvent.Submitted {
                    commit_value_editor(s, si);
                    ui.set_focus(base);
                } else if vev == kui::EditEvent.Cancelled {
                    restore_line_numeric_value(s, pos, s.line_editors[si].val_backup);
                    let restore = line_formatted_value(s.line_items[pos]);
                    s.line_editors[si].value_editor.set_text(restore);
                    s.line_editors[si].has_val_backup = false;
                    ui.set_focus(base);
                    handled_escape = true;
                }
            }
            if s.line_editors[si].has_code && ui.is_focused(s.line_editors[si].code_editor.id) {
                if !s.line_editors[si].has_code_backup {
                    s.line_editors[si].has_code_backup = true;
                    s.line_editors[si].code_backup = s.line_items[pos].code;
                }
                let cev = kui::edit_input(s.line_editors[si].code_editor, ui);
                if cev == kui::EditEvent.Changed {
                    if s.line_items[pos].kind == ScheduleLineKind.Discount {
                        s.line_items[pos].code = trim_upper_32(s.line_editors[si].code_editor.text_value());
                    }
                } else if cev == kui::EditEvent.Submitted {
                    commit_code_editor(s, si);
                    ui.set_focus(base);
                } else if cev == kui::EditEvent.Cancelled {
                    if s.line_items[pos].kind == ScheduleLineKind.Discount {
                        s.line_items[pos].code = s.line_editors[si].code_backup;
                    }
                    s.line_editors[si].code_editor.set_text(s.line_editors[si].code_backup);
                    s.line_editors[si].has_code_backup = false;
                    ui.set_focus(base);
                    handled_escape = true;
                }
            }
        }
        si += 1;
    }

    handled_escape
}

fn update_interactions(s: BillingSchedule&, ui: kui_ui::Ui&, base: u64) {
    let handled_escape = update_editors(s, ui, base);

    let was_pop = s.popover;
    let was_pop_lid = s.popover_line_id;

    // Escape closes active popover.
    if !handled_escape && was_pop != ActivePopover.None && ui.key_pressed_named("Escape") {
        s.popover = ActivePopover.None;
        s.popover_line_id.resize(0);
    }

    // Click-outside closes active popover cleanly.
    if s.popover != ActivePopover.None {
        let pop_id, trig_id = active_popover_bounds_ids(was_pop, was_pop_lid, base);
        let pop_b = ui.bounds_of(pop_id);
        let trig_b = ui.bounds_of(trig_id);
        if pop_b.size.width > 1.0 && pop_b.size.height > 1.0 {
            var ev_i: i64 = 0;
            while ev_i < ui.events.len {
                let ev = ui.events[ev_i];
                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                    let pt = kui_ui::point(ev.x, ev.y);
                    if !pop_b.contains(pt) && !trig_b.contains(pt) {
                        s.popover = ActivePopover.None;
                        s.popover_line_id.resize(0);
                        break;
                    }
                }
                ev_i += 1;
            }
        }
    }

    // Popover item clicks (evaluated against the popover that was open on this frame).
    if was_pop == ActivePopover.Calendar {
        if ui.was_clicked(cal_prev_eid(base)) {
            let prev_m = billing_date_new(s.cal_year, s.cal_month, 1).add_months(-1);
            s.cal_year = prev_m.year;
            s.cal_month = prev_m.month;
            s.popover = ActivePopover.Calendar;
        } else if ui.was_clicked(cal_next_eid(base)) {
            let next_m = billing_date_new(s.cal_year, s.cal_month, 1).add_months(1);
            s.cal_year = next_m.year;
            s.cal_month = next_m.month;
            s.popover = ActivePopover.Calendar;
        } else {
            var ci: i64 = 0;
            while ci < 42 {
                if ui.was_clicked(cal_day_eid(base, ci)) {
                    let picked_date, _ = calendar_cell_date(s.cal_year, s.cal_month, ci);
                    s.set_start_date(picked_date);
                    break;
                }
                ci += 1;
            }
        }
    } else if was_pop == ActivePopover.Duration {
        let durs = PHASE_DURATION_ALL;
        var di: i64 = 0;
        while di < 6 {
            if ui.was_clicked(dur_opt_eid(base, durs[di])) {
                s.set_duration(durs[di]);
                break;
            }
            di += 1;
        }
    } else if was_pop == ActivePopover.Catalog {
        var ci: i64 = 0;
        while ci < s.catalog_items.len {
            if ui.was_clicked(cat_item_eid(base, ci)) {
                let _ = s.add_catalog_product(ci);
                break;
            }
            ci += 1;
        }
    } else if was_pop == ActivePopover.LineRepeat {
        let reps = REPEAT_CADENCE_ALL;
        var ri: i64 = 0;
        while ri < 4 {
            if ui.was_clicked(rep_opt_eid(base, was_pop_lid, reps[ri])) {
                let _ = s.set_line_repeat(was_pop_lid, reps[ri]);
                break;
            }
            ri += 1;
        }
    } else if was_pop == ActivePopover.LineTiming {
        let tims = BILLING_TIMING_ALL;
        var ti: i64 = 0;
        while ti < 2 {
            if ui.was_clicked(tim_opt_eid(base, was_pop_lid, tims[ti])) {
                let _ = s.set_line_timing(was_pop_lid, tims[ti]);
                break;
            }
            ti += 1;
        }
    }

    // Header / field / actions trigger clicks.
    if ui.was_clicked(start_btn_eid(base)) {
        if was_pop == ActivePopover.Calendar {
            s.popover = ActivePopover.None;
            s.popover_line_id.resize(0);
        } else {
            s.popover = ActivePopover.Calendar;
            s.popover_line_id.resize(0);
            s.cal_year = s.start.year;
            s.cal_month = s.start.month;
        }
    }
    if ui.was_clicked(dur_btn_eid(base)) {
        if was_pop == ActivePopover.Duration {
            s.popover = ActivePopover.None;
            s.popover_line_id.resize(0);
        } else {
            s.popover = ActivePopover.Duration;
            s.popover_line_id.resize(0);
        }
    }
    if ui.was_clicked(add_prod_btn_eid(base)) {
        if was_pop == ActivePopover.Catalog {
            s.popover = ActivePopover.None;
            s.popover_line_id.resize(0);
        } else {
            s.popover = ActivePopover.Catalog;
            s.popover_line_id.resize(0);
        }
    }
    if !s.has_discount() && ui.was_clicked(add_disc_btn_eid(base)) {
        let _ = s.add_discount_line();
    }
    if !s.has_minimum() && ui.was_clicked(add_min_btn_eid(base)) {
        let _ = s.add_minimum_line();
    }
    if (s.empty || (s.line_items.len == 0 && s.exiting_lines.len == 0)) && ui.was_clicked(empty_add_eid(base)) {
        let _ = s.add_catalog_product(0);
    }

    // Per-line trigger & remove clicks keyed by stable line.id.
    var rm_target: u8[..32] = [];
    var li: i64 = 0;
    while li < s.line_items.len {
        let lid = s.line_items[li].id;
        if ui.was_clicked(rm_eid(base, lid)) {
            rm_target = lid;
        }
        if s.line_items[li].kind == ScheduleLineKind.Product {
            if ui.was_clicked(rep_btn_eid(base, lid)) {
                if was_pop == ActivePopover.LineRepeat && bytes_eq(was_pop_lid, lid) {
                    s.popover = ActivePopover.None;
                    s.popover_line_id.resize(0);
                } else {
                    s.popover = ActivePopover.LineRepeat;
                    s.popover_line_id = lid;
                }
            }
            if ui.was_clicked(tim_btn_eid(base, lid)) {
                if was_pop == ActivePopover.LineTiming && bytes_eq(was_pop_lid, lid) {
                    s.popover = ActivePopover.None;
                    s.popover_line_id.resize(0);
                } else {
                    s.popover = ActivePopover.LineTiming;
                    s.popover_line_id = lid;
                }
            }
        }
        li += 1;
    }
    if rm_target.len > 0 {
        let _ = s.remove_line(rm_target);
    }

    // Track focused editor ID for next-frame blur detection.
    var cur_ed: u64 = 0;
    if ui.focused_eid != 0 {
        if ui.focused_eid == s.phase_editor.id {
            cur_ed = s.phase_editor.id;
        } else {
            var si: i64 = 0;
            while si < s.line_editors.len {
                if ui.focused_eid == s.line_editors[si].value_editor.id {
                    cur_ed = s.line_editors[si].value_editor.id;
                    break;
                }
                if s.line_editors[si].has_code && ui.focused_eid == s.line_editors[si].code_editor.id {
                    cur_ed = s.line_editors[si].code_editor.id;
                    break;
                }
                si += 1;
            }
        }
    }
    s.last_focused_ed = cur_ed;
}

// --- Shared Visual & Motion Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn align_baseline(el: kui_ui::El) -> kui_ui::El {
    el.ui.nodes[el.idx].style.align_items = kui_ui::Align.Baseline;
    el
}

fn row_is_hovered(ui: kui_ui::Ui&, rid: u64) -> bool {
    if ui.is_hovered(rid) { return true; }
    let b = ui.bounds_of(rid);
    b.size.width > 1.0 && b.size.height > 1.0 && b.contains(ui.mouse_pos)
}

fn build_tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    expanded_flag: bool,
    full_w: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui).relative().top(dy).flex_row().items_center().child(content);
    if full_w { inner = inner.w_full(); }

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .expanded(expanded_flag)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    if full_w {
        btn = btn.w_full();
    } else {
        btn = btn.flex_none();
    }
    btn
}

fn comma_rolling_number(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    font_size: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe_val: f64 = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_val);
    let formatted = format_comma_f64(shown, decimals);
    var txt = kui_ui::text_el(ui, str(prefix, formatted, suffix))
        .text_size(font_size)
        .text_color(color)
        .whitespace_nowrap();
    if medium { txt = txt.font_medium(); }
    kui_ui::div(ui)
        .id_u64(eid_key(eid, "el"))
        .relative()
        .top(dy)
        .flex_none()
        .child(txt)
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_loading_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let phase: f32 = if rm { 0.3 } else { 0.5 };
    let pulse: f32 = if rm {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    let bar_bg = p.chip_hover.opacity(pulse);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .p(14.0)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 190.0, 16.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 12.0, 4.0, phase))
        .child(
            kui_ui::div(ui)
                .id_u64(eid_key(base, "skel-fields"))
                .w_full()
                .flex_row()
                .gap(10.0)
                .child(kui_ui::div(ui).flex_1().max_w(240.0).h(32.0).rounded(8.0).bg(bar_bg))
                .child(kui_ui::div(ui).flex_1().max_w(240.0).h(32.0).rounded(8.0).bg(bar_bg))
        )
        .child(kui_ui::div(ui).w_full().max_w(520.0).h(56.0).rounded(6.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().max_w(520.0).h(38.0).rounded(6.0).bg(bar_bg));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading billing schedule", "正在加载计费排期"))
        .busy(true)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_table(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let cta_lbl = kui::tr(ui, "Add product", "添加产品");
    let cta_btn = build_tactile_btn(
        ui,
        empty_add_eid(base),
        cta_lbl,
        7.0,
        p.card,
        p.chip_hover,
        p.line_strong,
        p.line_strong,
        false,
        false,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, cta_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
        p,
        rm,
    );

    kui_ui::div(ui)
        .id_u64(eid_key(base, "empty-state"))
        .w_full()
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Coins, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No billing lines yet", "暂无计费明细行"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Add a product, discount, or minimum commitment to build this billing phase.",
                    "点击下方按钮添加订阅产品、优惠折扣或最低消费承诺。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn))
}

fn build_calendar_dow_row(ui: kui_ui::Ui&, dows: const (const u8[:])[:], p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().flex_row().items_center();
    var di: i64 = 0;
    while di < dows.len {
        row = row.child(
            kui_ui::div(ui)
                .flex_1()
                .h(24.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, dows[di]).text_size(11.0).text_color(p.muted))
        );
        di += 1;
    }
    row
}

fn build_calendar_week_row(
    ui: kui_ui::Ui&,
    base: u64,
    week: i64,
    cal_year: i64,
    cal_month: i64,
    start: BillingDate,
    p: kui::ProPalette,
) -> kui_ui::El {
    var wrow = kui_ui::div(ui).w_full().flex_row().items_center().gap(2.0);
    var col: i64 = 0;
    while col < 7 {
        let cell_idx = week * 7 + col;
        let cell_date, in_month = calendar_cell_date(cal_year, cal_month, cell_idx);
        let picked = date_eq(cell_date, start);
        let iso_lbl = cell_date.to_iso();
        var dtxt = kui_ui::text_el(ui, str(cell_date.day))
            .text_size(12.5)
            .text_color(if picked { p.on_primary } else if in_month { p.ink } else { p.faint });
        if picked { dtxt = dtxt.font_semibold(); }
        var day_btn = kui_ui::div(ui)
            .id_u64(cal_day_eid(base, cell_idx))
            .role(kgpui::Role.Button)
            .aria_label(iso_lbl)
            .selected(picked)
            .tab_index(0)
            .flex_1()
            .h(30.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .bg(if picked { p.primary } else { kgpui::transparent_black() })
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(dtxt);
        if !picked {
            day_btn = day_btn.hover_bg(p.hover);
        }
        wrow = wrow.child(day_btn);
        col += 1;
    }
    wrow
}

fn build_calendar_popover(
    ui: kui_ui::Ui&,
    base: u64,
    cal_year: i64,
    cal_month: i64,
    start: BillingDate,
    p: kui::ProPalette,
) -> kui_ui::El {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let month_heading = if zh {
        buf48(str(cal_year, "年 ", cal_month, "月"))
    } else {
        buf48(str(en_month_full(cal_month), " ", cal_year))
    };

    let prev_btn = kui_ui::div(ui)
        .id_u64(cal_prev_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Previous month", "上个月"))
        .tab_index(0)
        .size(28.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 15.0, p.muted));

    let next_btn = kui_ui::div(ui)
        .id_u64(cal_next_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Next month", "下个月"))
        .tab_index(0)
        .size(28.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 15.0, p.muted));

    let dows_en: (const u8[:])[7] = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];
    let dows_zh: (const u8[:])[7] = ["一", "二", "三", "四", "五", "六", "日"];
    let dow_row = if zh {
        build_calendar_dow_row(ui, dows_zh, p)
    } else {
        build_calendar_dow_row(ui, dows_en, p)
    };

    var grid = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    var wk: i64 = 0;
    while wk < 6 {
        grid = grid.child(build_calendar_week_row(ui, base, wk, cal_year, cal_month, start, p));
        wk += 1;
    }

    kui_ui::div(ui)
        .w(252.0)
        .p(8.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .pl(6.0)
                .pb(2.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, month_heading).text_size(13.0).font_medium().text_color(p.ink))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(prev_btn)
                        .child(next_btn)
                )
        )
        .child(dow_row)
        .child(grid)
}

fn build_duration_menu(
    ui: kui_ui::Ui&,
    base: u64,
    opts: const PhaseDuration[:],
    current: PhaseDuration,
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .w(236.0)
        .p(4.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let sel = opt == current;
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(dur_opt_eid(base, opt))
                .role(kgpui::Role.Button)
                .aria_label(opt.label(ui))
                .selected(sel)
                .tab_index(0)
                .min_h(30.0)
                .px_pad(8.0)
                .py_pad(4.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(kui_ui::text_el(ui, opt.label(ui)).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, opt.hint(ui)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(kui::pro_check_draw(
                    ui,
                    eid_key(base, str("dur-chk-", opt.key())),
                    sel,
                    13.5,
                    false,
                    p.blue,
                ))
        );
        idx += 1;
    }
    menu
}

fn build_repeat_menu(
    ui: kui_ui::Ui&,
    base: u64,
    lid: const u8[:],
    opts: const RepeatCadence[:],
    current: RepeatCadence,
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .w(180.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let active = opt == current;
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(rep_opt_eid(base, lid, opt))
                .role(kgpui::Role.Button)
                .aria_label(opt.menu_label(ui))
                .selected(active)
                .tab_index(0)
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, opt.menu_label(ui)).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_check_draw(
                    ui,
                    eid_key(base, str("rep-chk-", lid, "-", opt.key())),
                    active,
                    13.0,
                    false,
                    p.blue,
                ))
        );
        idx += 1;
    }
    menu
}

fn build_timing_menu(
    ui: kui_ui::Ui&,
    base: u64,
    lid: const u8[:],
    opts: const BillingTiming[:],
    current: BillingTiming,
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .w(176.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let active = opt == current;
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(tim_opt_eid(base, lid, opt))
                .role(kgpui::Role.Button)
                .aria_label(opt.menu_label(ui))
                .selected(active)
                .tab_index(0)
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, opt.menu_label(ui)).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_check_draw(
                    ui,
                    eid_key(base, str("tim-chk-", lid, "-", opt.key())),
                    active,
                    13.0,
                    false,
                    p.blue,
                ))
        );
        idx += 1;
    }
    menu
}

fn build_catalog_menu(
    ui: kui_ui::Ui&,
    base: u64,
    items: const BillingCatalogItem[:],
    currency: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .w(264.0)
        .p(4.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < items.len {
        let item = items[idx];
        let cname = kui::tr(ui, item.name, item.name_zh);
        let price_tag = str(currency, format_number(item.price, 2), " ", item.repeat.short_label(ui));
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(cat_item_eid(base, idx))
                .role(kgpui::Role.Button)
                .aria_label(cname)
                .tab_index(0)
                .min_h(32.0)
                .px_pad(8.0)
                .py_pad(4.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, cname)
                        .min_w_0()
                        .truncate()
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, price_tag)
                        .flex_none()
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
        idx += 1;
    }
    menu
}

fn build_remove_btn(
    ui: kui_ui::Ui&,
    base: u64,
    lid: const u8[:],
    is_hovered: bool,
    narrow: bool,
    is_exiting: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let btn_eid = if is_exiting { eid_key(base, str("exit-rm-", lid)) } else { rm_eid(base, lid) };
    let rm_hov = ui.is_hovered(btn_eid);
    let op: f32 = if is_hovered || narrow || rm_hov { 1.0 } else { 0.48 };
    let aria = str(kui::tr(ui, "Remove", "移除"), " ", lid);
    kui_ui::div(ui)
        .flex_none()
        .opacity(op)
        .child(
            kui_ui::div(ui)
                .id_u64(btn_eid)
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(if is_exiting { -1 } else { 0 })
                .size(26.0)
                .flex_none()
                .rounded(7.0)
                .bg(kgpui::transparent_black())
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.5, p.muted))
        )
}

fn build_line_row(
    ui: kui_ui::Ui&,
    s: const BillingSchedule&,
    base: u64,
    line: const ScheduleLine&,
    narrow: bool,
    is_exiting: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let lid = line.id;
    let rid = if is_exiting { eid_key(base, str("exit-row-", lid)) } else { row_eid(base, lid) };
    let is_hovered = !is_exiting && row_is_hovered(ui, rid);
    let slot_i = if is_exiting { -1 } else { find_editor_slot(s, lid) };
    let remove_btn = build_remove_btn(ui, base, lid, is_hovered, narrow, is_exiting, p);

    var name_cell = kui_ui::div(ui);
    var repeat_cell = kui_ui::div(ui);
    var price_cell = kui_ui::div(ui);

    if line.kind == ScheduleLineKind.Product {
        let display_name = kui::tr(ui, line.name, line.name_zh);
        let repeat_open = !is_exiting && s.popover == ActivePopover.LineRepeat && bytes_eq(s.popover_line_id, lid);
        let timing_open = !is_exiting && s.popover == ActivePopover.LineTiming && bytes_eq(s.popover_line_id, lid);
        let occ = line.repeat.occurrences(s.duration_val);
        let safe_unit: f64 = if is_finite(line.price) { max(0.0, line.price) } else { 0.0 };
        let line_subtotal = safe_unit * occ;

        var name_col = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::text_el(ui, display_name)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
            );
        if !narrow { name_col = name_col.flex_1(); } else { name_col = name_col.w_full(); }
        if occ > 1 {
            name_col = name_col.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, str(occ, "× ·")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    .child(comma_rolling_number(
                        ui,
                        eid_key(base, str("roll-line-", lid)),
                        line_subtotal,
                        2,
                        s.currency_buf,
                        "",
                        11.0,
                        true,
                        p.text,
                    ))
            );
        }
        name_cell = name_col;

        if !narrow {
            let rep_btn_id = if is_exiting { eid_key(base, str("exit-rep-btn-", lid)) } else { rep_btn_eid(base, lid) };
            let rep_btn = build_tactile_btn(
                ui,
                rep_btn_id,
                str(kui::tr(ui, "Repeats:", "计费频率:"), " ", line.repeat.short_label(ui)),
                6.0,
                if repeat_open { p.chip } else { kgpui::transparent_black() },
                p.chip,
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                repeat_open,
                repeat_open,
                false,
                kui_ui::div(ui)
                    .h(24.0)
                    .px_pad(6.0)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui_ui::svg_el(ui, SVG_REPEAT, 13.5, 24.0, p.muted))
                    .child(kui::pro_swap_label(
                        ui,
                        eid_key(base, str("rep-lbl-", lid)),
                        line.repeat.short_label(ui),
                        12.5,
                        if repeat_open { p.ink } else { p.text },
                        false,
                    ))
                    .child(kui::pro_icon(
                        ui,
                        if repeat_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                        12.0,
                        p.muted,
                    )),
                p,
                rm,
            );

            var rep_wrap = kui_ui::div(ui)
                .w(132.0)
                .flex_none()
                .relative()
                .flex_row()
                .items_center()
                .child(rep_btn);
            if !is_exiting {
                let rep_amt = kui::pro_phase(ui, eid_key(base, str("rep-pop-", lid)), repeat_open, 0.20, 0.15);
                if repeat_open || rep_amt > 0.003 {
                    let reps = REPEAT_CADENCE_ALL;
                    rep_wrap = rep_wrap.child(
                        kui_ui::div(ui)
                            .id_u64(rep_pop_eid(base, lid))
                            .overlay()
                            .absolute()
                            .top(28.0 + 5.0 * (1.0 - rep_amt))
                            .left(0.0)
                            .opacity(rep_amt)
                            .child(build_repeat_menu(ui, base, lid, reps, line.repeat, p))
                    );
                }
            }
            repeat_cell = rep_wrap;
        }

        var val_box = kui_ui::div(ui)
            .w(74.0)
            .h(24.0)
            .px_pad(5.0)
            .rounded(5.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if slot_i >= 0 && ui.is_focused(s.line_editors[slot_i].value_editor.id) { p.focus } else { p.line })
            .cursor_text()
            .flex_row()
            .items_center();
        if slot_i >= 0 {
            val_box = val_box.child(kui::input_line(
                ui,
                s.line_editors[slot_i].value_editor,
                "Amount",
                13.0,
                22.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        } else {
            val_box = val_box.child(kui_ui::text_el(ui, line_formatted_value(line)).text_size(13.0).text_color(p.ink).whitespace_nowrap());
        }

        let unit_sfx = line.repeat.unit_suffix(ui);
        var price_top = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui_ui::text_el(ui, s.currency_buf).text_size(13.0).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(val_box);
        if unit_sfx.len > 0 {
            price_top = price_top.child(kui_ui::text_el(ui, unit_sfx).text_size(12.0).text_color(p.muted).whitespace_nowrap());
        }
        price_top = price_top.child(remove_btn);

        let tim_btn_id = if is_exiting { eid_key(base, str("exit-tim-btn-", lid)) } else { tim_btn_eid(base, lid) };
        let timing_btn = build_tactile_btn(
            ui,
            tim_btn_id,
            line.timing.inline_label(ui),
            5.0,
            if timing_open { p.chip } else { kgpui::transparent_black() },
            p.chip,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            timing_open,
            timing_open,
            false,
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(5.0)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(kui::pro_swap_label(
                    ui,
                    eid_key(base, str("tim-lbl-", lid)),
                    line.timing.inline_label(ui),
                    11.5,
                    if timing_open { p.ink } else { p.muted },
                    false,
                ))
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.0, p.muted)),
            p,
            rm,
        );

        var tim_wrap = kui_ui::div(ui).pr(30.0).relative().child(timing_btn);
        if !is_exiting {
            let tim_amt = kui::pro_phase(ui, eid_key(base, str("tim-pop-", lid)), timing_open, 0.20, 0.15);
            if timing_open || tim_amt > 0.003 {
                let tims = BILLING_TIMING_ALL;
                tim_wrap = tim_wrap.child(
                    kui_ui::div(ui)
                        .id_u64(tim_pop_eid(base, lid))
                        .overlay()
                        .absolute()
                        .top(24.0 + 5.0 * (1.0 - tim_amt))
                        .right(0.0)
                        .opacity(tim_amt)
                        .child(build_timing_menu(ui, base, lid, tims, line.timing, p))
                );
            }
        }

        price_cell = kui_ui::div(ui)
            .w(if narrow { 220.0 } else { 214.0 })
            .flex_none()
            .flex_col()
            .items_end()
            .gap(2.0)
            .child(price_top)
            .child(tim_wrap);
    } else if line.kind == ScheduleLineKind.Discount {
        var code_chip = kui_ui::div(ui)
            .w(78.0)
            .h(21.0)
            .px_pad(5.0)
            .rounded(5.0)
            .bg(p.accent_soft)
            .border_1()
            .border_color(if slot_i >= 0 && s.line_editors[slot_i].has_code && ui.is_focused(s.line_editors[slot_i].code_editor.id) {
                p.focus
            } else {
                p.blue.opacity(0.32)
            })
            .cursor_text()
            .flex_row()
            .items_center();
        if slot_i >= 0 && s.line_editors[slot_i].has_code {
            code_chip = code_chip.child(kui::input_line(
                ui,
                s.line_editors[slot_i].code_editor,
                "COUPON",
                11.5,
                19.0,
                p.blue,
                p.muted,
                p.blue.opacity(0.22),
            ));
        } else {
            code_chip = code_chip.child(kui_ui::text_el(ui, line.code).text_size(11.5).text_color(p.blue).whitespace_nowrap());
        }

        var dname = kui_ui::div(ui)
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(
                kui_ui::div(ui)
                    .size(20.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, SVG_DISCOUNT, 13.5, 24.0, p.blue))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "Discount", "优惠折扣")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(code_chip);
        if !narrow { dname = dname.flex_1(); } else { dname = dname.w_full(); }
        name_cell = dname;

        if !narrow {
            repeat_cell = kui_ui::div(ui)
                .w(132.0)
                .flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Entire phase", "整个阶段")).text_size(12.0).text_color(p.muted).whitespace_nowrap());
        }

        var val_box = kui_ui::div(ui)
            .w(48.0)
            .h(24.0)
            .px_pad(5.0)
            .rounded(5.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if slot_i >= 0 && ui.is_focused(s.line_editors[slot_i].value_editor.id) { p.focus } else { p.line })
            .cursor_text()
            .flex_row()
            .items_center();
        if slot_i >= 0 {
            val_box = val_box.child(kui::input_line(
                ui,
                s.line_editors[slot_i].value_editor,
                "Amount",
                13.0,
                22.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        } else {
            val_box = val_box.child(kui_ui::text_el(ui, line_formatted_value(line)).text_size(13.0).text_color(p.ink).whitespace_nowrap());
        }

        price_cell = kui_ui::div(ui)
            .w(if narrow { 190.0 } else { 214.0 })
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(4.0)
            .child(val_box)
            .child(kui_ui::text_el(ui, kui::tr(ui, "% off", "% 折扣")).text_size(12.5).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(remove_btn);
    } else {
        // Minimum spend line
        var mname = kui_ui::div(ui)
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .size(20.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, SVG_MINIMUM, 13.5, 24.0, p.muted))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "Minimum spend", "最低消费承诺")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if !narrow { mname = mname.flex_1(); } else { mname = mname.w_full(); }
        name_cell = mname;

        if !narrow {
            repeat_cell = kui_ui::div(ui)
                .w(132.0)
                .flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Phase floor", "阶段保底")).text_size(12.0).text_color(p.muted).whitespace_nowrap());
        }

        var val_box = kui_ui::div(ui)
            .w(78.0)
            .h(24.0)
            .px_pad(5.0)
            .rounded(5.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if slot_i >= 0 && ui.is_focused(s.line_editors[slot_i].value_editor.id) { p.focus } else { p.line })
            .cursor_text()
            .flex_row()
            .items_center();
        if slot_i >= 0 {
            val_box = val_box.child(kui::input_line(
                ui,
                s.line_editors[slot_i].value_editor,
                "Amount",
                13.0,
                22.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        } else {
            val_box = val_box.child(kui_ui::text_el(ui, line_formatted_value(line)).text_size(13.0).text_color(p.ink).whitespace_nowrap());
        }

        price_cell = kui_ui::div(ui)
            .w(if narrow { 190.0 } else { 214.0 })
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(4.0)
            .child(kui_ui::text_el(ui, s.currency_buf).text_size(13.0).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(val_box)
            .child(remove_btn);
    }

    var row = kui_ui::div(ui)
        .id_u64(rid)
        .w_full()
        .min_h(52.0)
        .pl(14.0)
        .pr(10.0)
        .py_pad(7.0)
        .border_b_1()
        .border_color(p.line)
        .bg(if is_hovered { p.hover } else { kgpui::transparent_black() });

    if narrow {
        row = row.flex_col().items_stretch().gap(6.0).child(name_cell).child(price_cell);
    } else {
        row = row.flex_row().items_center().gap(10.0).child(name_cell).child(repeat_cell).child(price_cell);
    }
    row
}

fn build_rows_column(
    ui: kui_ui::Ui&,
    s: BillingSchedule&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var rows_col = kui_ui::div(ui).id_u64(rows_col_eid(base)).w_full().flex_col();

    var idx: i64 = 0;
    while idx < s.line_items.len {
        let ln = s.line_items[idx];
        var fold_open = true;
        var ei: i64 = 0;
        while ei < s.entering_ids.len {
            if bytes_eq(s.entering_ids[ei].id, ln.id) {
                if s.entering_ids[ei].ready {
                    fold_open = true;
                } else {
                    s.entering_ids[ei].ready = true;
                    fold_open = false;
                }
                break;
            }
            ei += 1;
        }
        let fold_amt = kui::pro_phase(ui, fold_phase_eid(base, ln.id), fold_open, 0.24, 0.24);
        let row_el = build_line_row(ui, s, base, ln, narrow, false, p, rm);
        let fold_wrap = kui_ui::div(ui).w_full().flex_col().child(row_el);
        rows_col = rows_col.child(kui::pro_fold(ui, fold_box_eid(base, ln.id), fold_amt, 56.0, fold_wrap));
        idx += 1;
    }

    // Clear entering entries whose mount frame has been rendered.
    var edst: i64 = 0;
    var esrc: i64 = 0;
    while esrc < s.entering_ids.len {
        if !s.entering_ids[esrc].ready {
            if edst != esrc { s.entering_ids[edst] = s.entering_ids[esrc]; }
            edst += 1;
        }
        esrc += 1;
    }
    s.entering_ids.resize(edst);

    // Render exiting lines folding cleanly to 0.
    var xi: i64 = 0;
    while xi < s.exiting_lines.len {
        let ex_ln = s.exiting_lines[xi].line;
        let fold_amt = kui::pro_phase(ui, fold_phase_eid(base, ex_ln.id), false, 0.24, 0.24);
        let row_el = build_line_row(ui, s, base, ex_ln, narrow, true, p, rm);
        let fold_wrap = kui_ui::div(ui).w_full().flex_col().child(row_el);
        rows_col = rows_col.child(kui::pro_fold(ui, fold_box_eid(base, ex_ln.id), fold_amt, 56.0, fold_wrap));
        xi += 1;
    }

    rows_col
}

fn build_totals_bar(
    ui: kui_ui::Ui&,
    base: u64,
    totals: BillingTotals,
    currency: const u8[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let show_disc_pill = totals.phase_discount > 0.005;
    let show_min_pill = totals.minimum_applied;
    let show_subtotal = show_disc_pill || show_min_pill;

    var bar = kui_ui::div(ui)
        .id_u64(totals_bar_eid(base))
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line);
    if narrow {
        bar = bar.flex_col().items_stretch().gap(6.0);
    } else {
        bar = bar.flex_row().flex_wrap().items_center().justify_between().gap(12.0);
    }

    bar = bar.child(
        align_baseline(
            kui_ui::div(ui)
                .flex_row()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "First invoice", "首期账单")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(comma_rolling_number(
                    ui,
                    eid_key(base, "roll-first"),
                    totals.first_invoice,
                    2,
                    currency,
                    "",
                    15.0,
                    true,
                    p.strong,
                ))
        )
    );

    if show_subtotal {
        var pills = kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.chip)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Subtotal", "阶段小计")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    .child(comma_rolling_number(
                        ui,
                        eid_key(base, "roll-sub"),
                        totals.phase_subtotal,
                        2,
                        currency,
                        "",
                        11.0,
                        true,
                        p.text,
                    ))
            );
        if show_disc_pill {
            pills = pills.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.accent_soft)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Saved", "已减免")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
                    .child(comma_rolling_number(
                        ui,
                        eid_key(base, "roll-disc"),
                        totals.phase_discount,
                        2,
                        currency,
                        "",
                        11.0,
                        true,
                        p.blue,
                    ))
            );
        }
        if show_min_pill {
            pills = pills.child(
                kui_ui::div(ui)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.accent_soft)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Min floor active", "已触发保底额")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }
        bar = bar.child(pills);
    }

    bar = bar.child(
        align_baseline(
            kui_ui::div(ui)
                .flex_row()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Phase total", "阶段总计")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(comma_rolling_number(
                    ui,
                    eid_key(base, "roll-phase"),
                    totals.phase_total,
                    2,
                    currency,
                    "",
                    15.0,
                    true,
                    p.strong,
                ))
        )
    );

    bar
}

// --- Main Render ---

fn render(s: BillingSchedule&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !s.initialized {
        init_schedule(s, "billing-schedule");
    }
    sync_editors(s);

    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let sid = s.id_str();
    let base = kui_ui::eid_hash(sid);

    // 1. Process ALL editor, popover, and button interactions BEFORE rendering UI (zero 1-frame stale bugs).
    update_interactions(s, ui, base);
    sync_editors(s);

    // 2. Measure container width via ui.bounds_of(base) with Rust breakpoint (< 500.0).
    let measured = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 1.0 && !rm {
        ui.request_animation_frame();
    }
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        ui.viewport_w
    } else {
        s.measured_width
    };
    s.measured_width = width;
    let narrow = width < 500.0;

    if s.loading {
        return build_loading_card(ui, base, p, rm);
    }

    // 3. Tick row enter / exit lifecycle (respects reduced motion).
    let now_s = kui_ui::now_secs();
    if rm {
        s.entering_ids.resize(0);
        s.exiting_lines.resize(0);
    } else {
        var xdst: i64 = 0;
        var xsrc: i64 = 0;
        while xsrc < s.exiting_lines.len {
            if (now_s - s.exiting_lines[xsrc].started_at) < 0.28 {
                if xdst != xsrc { s.exiting_lines[xdst] = s.exiting_lines[xsrc]; }
                xdst += 1;
            }
            xsrc += 1;
        }
        s.exiting_lines.resize(xdst);

        var has_unready = false;
        var ei: i64 = 0;
        while ei < s.entering_ids.len {
            if !s.entering_ids[ei].ready {
                has_unready = true;
                break;
            }
            ei += 1;
        }
        if s.exiting_lines.len > 0 || has_unready {
            ui.request_animation_frame();
        }
    }

    // 4. Header: Title + editable phase name + start -> end summary (with pro_view_transition).
    let heading = kui::tr(ui, s.title_buf, s.title_zh_buf);
    let start_display = s.start.display(ui);
    let dur_m, has_m = s.duration_val.months();
    let end_summary = if has_m {
        s.start.add_months(dur_m).display(ui)
    } else {
        buf48(s.duration_val.label(ui))
    };
    let end_key_hash = kui_ui::eid_hash(str(s.start.to_iso(), "-", s.duration_val.key())) as i64;

    let phase_box = kui_ui::div(ui)
        .w(132.0)
        .h(22.0)
        .px_pad(5.0)
        .ml(-4.0)
        .rounded(5.0)
        .hover_bg(p.hover)
        .cursor_text()
        .flex_row()
        .items_center()
        .font_medium()
        .text_color(p.ink)
        .child(kui::input_line(
            ui,
            s.phase_editor,
            kui::tr(ui, "Phase name", "阶段名称"),
            13.0,
            22.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));

    let header = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(14.0)
        .pb(12.0)
        .flex_col()
        .gap(3.0)
        .child(kui_ui::text_el(ui, heading).text_size(15.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(phase_box)
                .child(kui_ui::text_el(ui, "·").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, start_display).text_size(13.0).text_color(p.text).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, p.faint))
                .child(
                    kui_ui::div(ui)
                        .w(110.0)
                        .child(kui::pro_view_transition(
                            ui,
                            eid_key(base, "end-tx"),
                            end_key_hash,
                            kui_ui::text_el(ui, end_summary).text_size(13.0).text_color(p.text).whitespace_nowrap(),
                        ))
                )
        );

    // 5. Start date & Duration fields with floating anchored popovers (zero layout shift).
    let cal_open = s.popover == ActivePopover.Calendar;
    let cal_amt = kui::pro_phase(ui, eid_key(base, "cal-pres"), cal_open, 0.20, 0.15);
    let start_btn = build_tactile_btn(
        ui,
        start_btn_eid(base),
        str(kui::tr(ui, "Start date", "开始日期"), ": ", start_display),
        8.0,
        p.card,
        p.card,
        if cal_open { p.line_strong } else { p.line },
        p.line_strong,
        cal_open,
        cal_open,
        true,
        kui_ui::div(ui)
            .w_full()
            .h(32.0)
            .pl(10.0)
            .pr(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui::pro_swap_label(ui, eid_key(base, "start-lbl"), start_display, 13.0, p.ink, false))
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 15.5, p.muted)),
        p,
        rm,
    );

    var start_field = kui_ui::div(ui)
        .relative()
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Start date", "开始日期")).text_size(12.0).text_color(p.text))
        .child(start_btn);
    if narrow { start_field = start_field.w_full(); } else { start_field = start_field.flex_1().min_w_0(); }
    if cal_open || cal_amt > 0.003 {
        start_field = start_field.child(
            kui_ui::div(ui)
                .id_u64(cal_pop_eid(base))
                .overlay()
                .absolute()
                .top(58.0 + 5.0 * (1.0 - cal_amt))
                .left(0.0)
                .opacity(cal_amt)
                .child(build_calendar_popover(ui, base, s.cal_year, s.cal_month, s.start, p))
        );
    }

    let dur_open = s.popover == ActivePopover.Duration;
    let dur_amt = kui::pro_phase(ui, eid_key(base, "dur-pres"), dur_open, 0.20, 0.15);
    let dur_label = s.duration_val.label(ui);
    let dur_is_term = s.duration_val != PhaseDuration.Milestone;
    let dur_rest_bg = if dur_is_term { p.accent_soft } else { p.card };
    let dur_rest_bdr = if dur_open {
        p.line_strong
    } else if dur_is_term {
        p.blue.opacity(0.38)
    } else {
        p.line
    };
    let dur_btn = build_tactile_btn(
        ui,
        dur_btn_eid(base),
        str(kui::tr(ui, "Duration", "持续周期"), ": ", dur_label),
        8.0,
        dur_rest_bg,
        dur_rest_bg,
        dur_rest_bdr,
        p.line_strong,
        dur_open,
        dur_open,
        true,
        kui_ui::div(ui)
            .w_full()
            .h(32.0)
            .pl(10.0)
            .pr(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui::pro_swap_label(ui, eid_key(base, "dur-lbl"), dur_label, 13.0, p.ink, false))
            .child(kui::pro_icon(
                ui,
                if dur_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                15.0,
                p.muted,
            )),
        p,
        rm,
    );

    var dur_field = kui_ui::div(ui)
        .relative()
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Duration", "持续周期")).text_size(12.0).text_color(p.text))
        .child(dur_btn);
    if narrow { dur_field = dur_field.w_full(); } else { dur_field = dur_field.flex_1().min_w_0(); }
    if dur_open || dur_amt > 0.003 {
        let durs = PHASE_DURATION_ALL;
        dur_field = dur_field.child(
            kui_ui::div(ui)
                .id_u64(dur_pop_eid(base))
                .overlay()
                .absolute()
                .top(58.0 + 5.0 * (1.0 - dur_amt))
                .right(0.0)
                .opacity(dur_amt)
                .child(build_duration_menu(ui, base, durs, s.duration_val, p))
        );
    }

    var fields_row = kui_ui::div(ui).w_full().px_pad(14.0).pb(14.0).gap(10.0);
    if narrow {
        fields_row = fields_row.flex_col().child(start_field).child(dur_field);
    } else {
        fields_row = fields_row.flex_row().child(start_field).child(dur_field);
    }

    // 6. Table Section (Empty state or Header + Animated Line Rows).
    var table_section = kui_ui::div(ui).w_full().flex_col();
    if s.empty || (s.line_items.len == 0 && s.exiting_lines.len == 0) {
        table_section = build_empty_table(ui, base, p, rm);
    } else {
        if !narrow {
            let head = kui_ui::div(ui)
                .id_u64(table_head_eid(base))
                .w_full()
                .h(32.0)
                .pl(14.0)
                .pr(40.0)
                .border_t_1()
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "NAME", "计费项目")).text_size(10.5).font_medium().text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .w(132.0)
                        .flex_none()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "REPEATS", "周期")).text_size(10.5).font_medium().text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(table_price_hdr_eid(base))
                        .w(184.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "PRICE", "单价")).text_size(10.5).font_medium().text_color(p.muted))
                );
            table_section = table_section.child(head);
        } else {
            table_section = table_section.border_t_1().border_color(p.line);
        }
        table_section = table_section.child(build_rows_column(ui, s, base, narrow, p, rm));
    }

    // 7. Actions Row (+ Add product with floating popover ABOVE at bottom(34), Add discount, Add minimum).
    let cat_open = s.popover == ActivePopover.Catalog;
    let cat_amt = kui::pro_phase(ui, eid_key(base, "cat-pres"), cat_open, 0.20, 0.15);
    let add_prod_btn = build_tactile_btn(
        ui,
        add_prod_btn_eid(base),
        kui::tr(ui, "Add product", "添加产品"),
        6.0,
        p.card,
        p.hover,
        if cat_open { p.line_strong } else { p.line },
        p.line_strong,
        cat_open,
        cat_open,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add product", "添加产品")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap()),
        p,
        rm,
    );

    var add_product_wrap = kui_ui::div(ui).relative().flex_none().child(add_prod_btn);
    if cat_open || cat_amt > 0.003 {
        add_product_wrap = add_product_wrap.child(
            kui_ui::div(ui)
                .id_u64(cat_pop_eid(base))
                .overlay()
                .absolute()
                .bottom(34.0 - 5.0 * (1.0 - cat_amt))
                .left(0.0)
                .opacity(cat_amt)
                .child(build_catalog_menu(ui, base, s.catalog_items, s.currency_buf, p))
        );
    }

    let disc_disabled = s.has_discount();
    let add_disc_btn = if disc_disabled {
        kui_ui::div(ui)
            .id_u64(add_disc_btn_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Add discount", "添加折扣"))
            .tab_index(-1)
            .disabled(true)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .opacity(0.42)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::svg_el(ui, SVG_DISCOUNT, 14.0, 24.0, p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add discount", "添加折扣")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
    } else {
        build_tactile_btn(
            ui,
            add_disc_btn_eid(base),
            kui::tr(ui, "Add discount", "添加折扣"),
            6.0,
            p.card,
            p.hover,
            p.line,
            p.line_strong,
            false,
            false,
            false,
            kui_ui::div(ui)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::svg_el(ui, SVG_DISCOUNT, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add discount", "添加折扣")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap()),
            p,
            rm,
        )
    };

    let min_disabled = s.has_minimum();
    let add_min_btn = if min_disabled {
        kui_ui::div(ui)
            .id_u64(add_min_btn_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Add minimum", "添加保底"))
            .tab_index(-1)
            .disabled(true)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .flex_none()
            .rounded(6.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .opacity(0.42)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::svg_el(ui, SVG_MINIMUM, 14.0, 24.0, p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add minimum", "添加保底")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
    } else {
        build_tactile_btn(
            ui,
            add_min_btn_eid(base),
            kui::tr(ui, "Add minimum", "添加保底"),
            6.0,
            p.card,
            p.hover,
            p.line,
            p.line_strong,
            false,
            false,
            false,
            kui_ui::div(ui)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::svg_el(ui, SVG_MINIMUM, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add minimum", "添加保底")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap()),
            p,
            rm,
        )
    };

    var actions_row = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(add_product_wrap);
    if !narrow {
        actions_row = actions_row.child(kui_ui::div(ui).flex_1());
    }
    actions_row = actions_row.child(add_disc_btn).child(add_min_btn);

    // 8. Live Totals Bar with CommaRollingNumber.
    let totals_bar = build_totals_bar(ui, base, s.totals(), s.currency_buf, narrow, p);

    // 9. Centered 560px Card Shell + Floating Toast.
    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(header)
        .child(fields_row)
        .child(table_section)
        .child(actions_row)
        .child(totals_bar);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Billing schedule", "计费排期"))
        .tab_index(0)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card);

    if s.toast_msg.len > 0 && s.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), s.toast_timer, s.toast_msg).overlay());
    }
    root
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor IDs) ---

var previews: BillingSchedule[16] = [BillingSchedule {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("billing-schedule"); }
    buf48(str("billing-schedule-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let sched .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_schedule(sched, sid);
    }
    sched.render(ui)
}
