// CompactBreakdown — Compact ranked breakdown card with period pill switcher,
// rolling total, spring-morphing proportion bar, and position-trading tactile rows.
// 1:1 source-level, visual, animation, and interaction pure-K port of upstream KUI:
//   - registry/src/components/compact_breakdown.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_compact_breakdown;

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
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const ROW_HEIGHT: f32 = 32.0;
const MAX_PERIODS: i64 = 8;
const MAX_PARTS: i64 = 16;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:compact_breakdown:slot0",  "demo:compact_breakdown:slot1",
    "demo:compact_breakdown:slot2",  "demo:compact_breakdown:slot3",
    "demo:compact_breakdown:slot4",  "demo:compact_breakdown:slot5",
    "demo:compact_breakdown:slot6",  "demo:compact_breakdown:slot7",
    "demo:compact_breakdown:slot8",  "demo:compact_breakdown:slot9",
    "demo:compact_breakdown:slot10", "demo:compact_breakdown:slot11",
    "demo:compact_breakdown:slot12", "demo:compact_breakdown:slot13",
    "demo:compact_breakdown:slot14", "demo:compact_breakdown:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "cb-card") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "cb-loading") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "cb-empty") }
fn empty_cta_eid(base: u64) -> u64 { eid_key(base, "empty-seed") }
fn period_strip_eid(base: u64) -> u64 { eid_key(base, "period-strip") }
fn period_opt_eid(base: u64, period_id: const u8[:]) -> u64 { eid_key(base, str("p-opt-", period_id)) }
fn big_total_eid(base: u64) -> u64 { eid_key(base, "big-total") }
fn delta_badge_eid(base: u64) -> u64 { eid_key(base, "delta-badge") }
fn delta_roll_eid(base: u64) -> u64 { eid_key(base, "delta-roll") }
fn cap_swap_eid(base: u64) -> u64 { eid_key(base, "cap-swap") }
fn prop_bar_eid(base: u64) -> u64 { eid_key(base, "prop-bar") }
fn bar_seg_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("bseg-", part_id)) }
fn seg_w_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("seg-w-", part_id)) }
fn rows_stage_eid(base: u64) -> u64 { eid_key(base, "rows-stage") }
fn rank_row_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("rank-row-", part_id)) }
fn row_y_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("row-y-", part_id)) }
fn row_val_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("rval-", part_id)) }
fn row_share_eid(base: u64, part_id: const u8[:]) -> u64 { eid_key(base, str("rshr-", part_id)) }
fn footer_eid(base: u64) -> u64 { eid_key(base, "cb-footer") }
fn foot_leader_tx_eid(base: u64) -> u64 { eid_key(base, "foot-leader-tx") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

// --- Full Multi-Comma Number Formatter (handles >= 1M, Unicode minus `−`, prefix/suffix/decimals) ---

struct CompactNumberFormat {
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    decimals: i64 = 0,
}

fn number_format_new(
    prefix: const u8[:] = "$",
    suffix: const u8[:] = "",
    decimals: i64 = 0,
) -> CompactNumberFormat {
    let clamped_dec = if decimals < 0 { 0 } else if decimals > 6 { 6 } else { decimals };
    CompactNumberFormat {
        prefix: buf16(prefix),
        suffix: buf16(suffix),
        decimals: clamped_dec,
    }
}

fn pow10_i64(exp_in: i64) -> i64 {
    var res: i64 = 1;
    var k: i64 = 0;
    while k < exp_in {
        res *= 10;
        k += 1;
    }
    res
}

// Format a non-negative finite magnitude with arbitrary multi-comma grouping & fixed decimals.
fn format_abs_grouped(abs_val: f64, decimals_in: i64) -> u8[..64], bool {
    let dec = if decimals_in < 0 { 0 } else if decimals_in > 6 { 6 } else { decimals_in };
    let safe_abs = if is_finite(abs_val) && abs_val > 0.0 { abs_val } else { 0.0 };

    var int_part: i64 = 0;
    var frac_part: i64 = 0;
    if dec == 0 {
        let rounded = floor(safe_abs + 0.5 + 0.000000001);
        int_part = if rounded > 9000000000000000.0 { 9000000000000000 } else { rounded as i64 };
    } else {
        let scale_i = pow10_i64(dec);
        let scale_f = scale_i as f64;
        let whole = floor(safe_abs);
        let rem = safe_abs - whole;
        var frac = floor(rem * scale_f + 0.5 + 0.000000001) as i64;
        var wi = if whole > 9000000000000000.0 { 9000000000000000 } else { whole as i64 };
        if frac >= scale_i {
            frac -= scale_i;
            wi += 1;
        }
        int_part = wi;
        frac_part = frac;
    }

    let is_nonzero = int_part > 0 || frac_part > 0;

    // Extract digits in reverse order, inserting ',' every 3 digits.
    var rev: u8[..48] = [];
    if int_part == 0 {
        rev.push('0');
    } else {
        var n = int_part;
        var digit_idx: i64 = 0;
        while n > 0 && rev.len < 46 {
            if digit_idx > 0 && (digit_idx % 3) == 0 {
                rev.push(',');
            }
            let d = (n % 10) as u8;
            rev.push('0' + d);
            n /= 10;
            digit_idx += 1;
        }
    }

    var out: u8[..64] = [];
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }

    if dec > 0 {
        out.push('.');
        var div = pow10_i64(dec - 1);
        var f = frac_part;
        var dk: i64 = 0;
        while dk < dec {
            let dig = ((f / div) % 10) as u8;
            out.push('0' + dig);
            f = f % div;
            if div >= 10 { div /= 10; }
            dk += 1;
        }
    }

    return out, is_nonzero;
}

// Format a floating-point value with multi-comma grouping, fixed decimals, and Unicode minus `−`.
fn format_comma_f64(value: f64, decimals: i64 = 0) -> u8[..64] {
    let v = if is_finite(value) { value } else { 0.0 };
    let neg = v < -0.000000001;
    let grouped, nonzero = format_abs_grouped(abs(v), decimals);
    if neg && nonzero {
        return buf64(str("−", grouped));
    }
    grouped
}

// Format a value according to `CompactNumberFormat` (`−` before prefix for negatives, multi-comma, prefix/suffix/decimals).
fn format_number(fmt: CompactNumberFormat, value: f64) -> u8[..96] {
    let v = if is_finite(value) { value } else { 0.0 };
    let neg = v < -0.000000001;
    let grouped, nonzero = format_abs_grouped(abs(v), fmt.decimals);
    if neg && nonzero {
        return buf96(str("−", fmt.prefix, grouped, fmt.suffix));
    }
    buf96(str(fmt.prefix, grouped, fmt.suffix))
}

fn format_value(fmt: CompactNumberFormat, value: f64) -> u8[..96] {
    format_number(fmt, value)
}

// --- Public Data Model (1:1 Rust Parity) ---

// Selectable time period option in `CompactBreakdown`.
struct CompactPeriodOption {
    id: u8[..32] = [],
    label: u8[..32] = [],
}

fn period_option_new(id: const u8[:], label: const u8[:]) -> CompactPeriodOption {
    CompactPeriodOption {
        id: buf32(id),
        label: buf32(label),
    }
}

// One constituent part of a period's total in `CompactBreakdown`.
struct CompactPart {
    id: u8[..32] = [],
    label: u8[..64] = [],
    label_zh: u8[..64] = [],
    value: f64 = 0.0,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    has_color: bool = false,
}

fn part_new(id: const u8[:], label: const u8[:], value: f64) -> CompactPart {
    let clean_v: f64 = if is_finite(value) && value > 0.0 { value } else { 0.0 };
    CompactPart {
        id: buf32(id),
        label: buf64(label),
        label_zh: buf64(label),
        value: clean_v,
        color: kgpui::Hsla { .. },
        has_color: false,
    }
}

fn with_label_zh(part: CompactPart, zh: const u8[:]) -> CompactPart {
    var out = part;
    out.label_zh = buf64(zh);
    out
}

fn with_color(part: CompactPart, color: kgpui::Hsla) -> CompactPart {
    var out = part;
    out.color = color;
    out.has_color = true;
    out
}

// Dataset for one selectable period inside `CompactBreakdown`.
struct CompactPeriodData {
    items: CompactPart[..16] = [],
    delta_pct: f64 = 0.0,
    has_delta: bool = false,
}

fn period_data_new(
    items: const CompactPart[:],
    delta_pct: f64 = 0.0,
    has_delta: bool = false,
) -> CompactPeriodData {
    var out = CompactPeriodData {
        items: [],
        delta_pct: delta_pct,
        has_delta: has_delta && is_finite(delta_pct),
    };
    var idx: i64 = 0;
    while idx < items.len && out.items.len < MAX_PARTS {
        out.items.push(items[idx]);
        idx += 1;
    }
    out
}

fn period_data_with_delta(items: const CompactPart[:], delta_pct: f64) -> CompactPeriodData {
    period_data_new(items, delta_pct, true)
}

// Sum of finite positive item values.
fn total(ds: const CompactPeriodData&) -> f64 {
    var sum: f64 = 0.0;
    var idx: i64 = 0;
    while idx < ds.items.len {
        let v = ds.items[idx].value;
        if is_finite(v) && v > 0.0 {
            sum += v;
        }
        idx += 1;
    }
    sum
}

// Period-id keyed dataset entry (K equivalent of HashMap<SharedString, CompactPeriodData>).
struct CompactDatasetEntry {
    period_id: u8[..32] = [],
    data: CompactPeriodData = CompactPeriodData {},
}

fn dataset_entry(period_id: const u8[:], data: CompactPeriodData) -> CompactDatasetEntry {
    CompactDatasetEntry {
        period_id: buf32(period_id),
        data: data,
    }
}

// Typed events emitted by `CompactBreakdown`.
enum CompactBreakdownEvent {
    PeriodChanged { period: u8[..32] },
    PartSelected { period: u8[..32], part_id: u8[..32] },
}

// Per-part snappy spotlight spring pair `(alpha_slide, height_slide)` matching Rust `part_spotlights`.
struct PartSpotlight {
    part_id: u8[..32] = [],
    alpha_slide: kui_ui::Slide = kui_ui::Slide {},
    height_slide: kui_ui::Slide = kui_ui::Slide {},
    sampled_alpha: f32 = 1.0,
    sampled_height: f32 = 6.0,
}

// Compact part-of-whole breakdown card with gliding bar and position-trading ranked rows.
struct CompactBreakdown {
    initialized: bool = false,
    id_str: u8[..48] = [],
    title: u8[..96] = [],
    title_zh: u8[..96] = [],
    total_label: u8[..96] = [],
    total_label_zh: u8[..96] = [],
    number_format: CompactNumberFormat = CompactNumberFormat {},
    show_footer: bool = true,
    periods: CompactPeriodOption[..8] = [],
    active_period_id: u8[..32] = [],
    datasets: CompactDatasetEntry[..8] = [],
    canonical_order: (u8[..32])[..16] = [],
    hovered_part_id: u8[..32] = [],
    selected_part_id: u8[..32] = [],
    part_spotlights: PartSpotlight[..16] = [],
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 360.0,
    event_log: CompactBreakdownEvent[..16] = [],
}

// --- Default Channel Revenue Datasets (exact parity with compact_breakdown.rs) ---

fn seed_default_datasets(cb: CompactBreakdown&) {
    cb.periods.resize(0);
    cb.periods.push(period_option_new("7d", "7d"));
    cb.periods.push(period_option_new("30d", "30d"));
    cb.periods.push(period_option_new("90d", "90d"));

    cb.datasets.resize(0);

    // 7d: #1 Organic ($21,400), #2 Direct ($16,900), #3 Social ($8,900), #4 Referrals ($6,400), #5 Email ($4,000) = $57,600 (+8.1%)
    let items_7d: CompactPart[5] = [
        part_new("organic", "Organic search", 21400.0).with_label_zh("自然搜索"),
        part_new("direct", "Direct", 16900.0).with_label_zh("直接访问"),
        part_new("social", "Social", 8900.0).with_label_zh("社媒引流"),
        part_new("referrals", "Referrals", 6400.0).with_label_zh("外部引荐"),
        part_new("email", "Email", 4000.0).with_label_zh("邮件触达"),
    ];
    cb.datasets.push(dataset_entry("7d", period_data_with_delta(items_7d, 8.1)));

    // 30d: #1 Direct ($74,200), #2 Organic ($61,800), #3 Referrals ($31,500), #4 Social ($22,400), #5 Email ($14,900) = $204,800 (+12.4%)
    let items_30d: CompactPart[5] = [
        part_new("direct", "Direct", 74200.0).with_label_zh("直接访问"),
        part_new("organic", "Organic search", 61800.0).with_label_zh("自然搜索"),
        part_new("referrals", "Referrals", 31500.0).with_label_zh("外部引荐"),
        part_new("social", "Social", 22400.0).with_label_zh("社媒引流"),
        part_new("email", "Email", 14900.0).with_label_zh("邮件触达"),
    ];
    cb.datasets.push(dataset_entry("30d", period_data_with_delta(items_30d, 12.4)));

    // 90d: #1 Organic ($198,000), #2 Referrals ($142,500), #3 Direct ($136,000), #4 Email ($58,200), #5 Social ($44,300) = $579,000 (-2.6%)
    let items_90d: CompactPart[5] = [
        part_new("organic", "Organic search", 198000.0).with_label_zh("自然搜索"),
        part_new("referrals", "Referrals", 142500.0).with_label_zh("外部引荐"),
        part_new("direct", "Direct", 136000.0).with_label_zh("直接访问"),
        part_new("email", "Email", 58200.0).with_label_zh("邮件触达"),
        part_new("social", "Social", 44300.0).with_label_zh("社媒引流"),
    ];
    cb.datasets.push(dataset_entry("90d", period_data_with_delta(items_90d, -2.6)));

    cb.canonical_order.resize(0);
    cb.canonical_order.push(buf32("direct"));
    cb.canonical_order.push(buf32("organic"));
    cb.canonical_order.push(buf32("referrals"));
    cb.canonical_order.push(buf32("social"));
    cb.canonical_order.push(buf32("email"));

    cb.active_period_id = buf32("7d");
}

fn init_compact_breakdown(cb: CompactBreakdown&, id: const u8[:]) {
    cb.initialized = true;
    cb.id_str = buf48(id);
    cb.title = buf96("Revenue by channel");
    cb.title_zh = buf96("各渠道收入构成");
    cb.total_label = buf96("Total revenue");
    cb.total_label_zh = buf96("总计收入");
    cb.number_format = number_format_new("$", "", 0);
    cb.show_footer = true;
    cb.hovered_part_id.resize(0);
    cb.selected_part_id.resize(0);
    cb.part_spotlights.resize(0);
    cb.loading = false;
    cb.empty = false;
    cb.measured_width = 360.0;
    cb.event_log.resize(0);
    seed_default_datasets(cb);
}

// --- Internal Lookup & State Helpers ---

fn push_event(cb: CompactBreakdown&, ev: CompactBreakdownEvent) {
    if cb.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < cb.event_log.len {
            cb.event_log[idx - 1] = cb.event_log[idx];
            idx += 1;
        }
        cb.event_log.resize(MAX_EVENTS - 1);
    }
    cb.event_log.push(ev);
}

fn find_period_idx(cb: const CompactBreakdown&, period_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < cb.periods.len {
        if bytes_eq(cb.periods[idx].id, period_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_dataset_idx(cb: const CompactBreakdown&, period_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < cb.datasets.len {
        if bytes_eq(cb.datasets[idx].period_id, period_id) { return idx; }
        idx += 1;
    }
    -1
}

fn canonical_slot(cb: const CompactBreakdown&, part_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < cb.canonical_order.len {
        if bytes_eq(cb.canonical_order[idx], part_id) { return idx; }
        idx += 1;
    }
    cb.canonical_order.len + 100
}

fn find_spotlight_idx(cb: const CompactBreakdown&, part_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < cb.part_spotlights.len {
        if bytes_eq(cb.part_spotlights[idx].part_id, part_id) { return idx; }
        idx += 1;
    }
    -1
}

fn ensure_spotlight_idx(cb: CompactBreakdown&, part_id: const u8[:]) -> i64 {
    let existing = find_spotlight_idx(cb, part_id);
    if existing >= 0 { return existing; }
    if cb.part_spotlights.len >= MAX_PARTS { return -1; }
    let idx = cb.part_spotlights.len;
    cb.part_spotlights.push(PartSpotlight {
        part_id: buf32(part_id),
        alpha_slide: kui_ui::slide_snappy(1.0),
        height_slide: kui_ui::slide_snappy(6.0),
        sampled_alpha: 1.0,
        sampled_height: 6.0,
    });
    idx
}

fn contains_id(list: const (u8[..32])[:], needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < list.len {
        if bytes_eq(list[idx], needle) { return true; }
        idx += 1;
    }
    false
}

fn find_part_in(parts: const CompactPart[:], part_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < parts.len {
        if bytes_eq(parts[idx].id, part_id) { return idx; }
        idx += 1;
    }
    -1
}

fn part_color(cb: const CompactBreakdown&, part: CompactPart, p: kui::ProPalette) -> kgpui::Hsla {
    if part.has_color {
        return part.color;
    }
    var slot: i64 = 0;
    var idx: i64 = 0;
    while idx < cb.canonical_order.len {
        if bytes_eq(cb.canonical_order[idx], part.id) {
            slot = idx;
            break;
        }
        idx += 1;
    }
    let bucket = slot % 5;
    if p.dark {
        if bucket == 0 { return p.blue; }
        if bucket == 1 { return p.blue.opacity(0.68); }
        if bucket == 2 { return p.blue.opacity(0.45); }
        if bucket == 3 { return p.blue.opacity(0.26); }
        return kgpui::hsla(0.0, 0.0, 1.0, 0.18);
    }
    if bucket == 0 { return kui_ui::rgb(0x0068dc); }
    if bucket == 1 { return kui_ui::rgba(0x0060e29e); }
    if bucket == 2 { return kui_ui::rgba(0x0060e266); }
    if bucket == 3 { return kui_ui::rgba(0x0060e236); }
    kgpui::hsla(0.0, 0.0, 0.0, 0.16)
}

// --- Public Constructor, Builders & Domain Methods (1:1 Rust Parity) ---

// Create a `CompactBreakdown` seeded with `7d`, `30d`, and `90d` channel revenue datasets.
fn new(id: const u8[:] = "compact-breakdown") -> CompactBreakdown {
    var cb = CompactBreakdown {};
    init_compact_breakdown(cb, id);
    cb
}

// Customize card title.
fn with_title(cb: CompactBreakdown, title: const u8[:]) -> CompactBreakdown {
    var out = cb;
    out.title = buf96(title);
    out.title_zh = buf96(title);
    out
}

// Customize localized Chinese title.
fn with_title_zh(cb: CompactBreakdown, title_zh: const u8[:]) -> CompactBreakdown {
    var out = cb;
    out.title_zh = buf96(title_zh);
    out
}

// Customize the caption under the big total readout.
fn with_total_label(cb: CompactBreakdown, label: const u8[:]) -> CompactBreakdown {
    var out = cb;
    out.total_label = buf96(label);
    out.total_label_zh = buf96(label);
    out
}

// Configure numeric prefix, suffix, and decimal places (`"$", "", 0` by default).
fn with_number_format(
    cb: CompactBreakdown,
    prefix: const u8[:],
    suffix: const u8[:],
    decimals: i64,
) -> CompactBreakdown {
    var out = cb;
    out.number_format = number_format_new(prefix, suffix, decimals);
    out
}

// Configure number formatting via a `CompactNumberFormat` struct.
fn with_number_format(cb: CompactBreakdown, fmt: CompactNumberFormat) -> CompactBreakdown {
    var out = cb;
    out.number_format = number_format_new(fmt.prefix, fmt.suffix, fmt.decimals);
    out
}

// Set initial active period id (`"7d"`, `"30d"`, `"90d"`).
fn with_default_period(cb: CompactBreakdown, period_id: const u8[:]) -> CompactBreakdown {
    var out = cb;
    if find_period_idx(out, period_id) >= 0 {
        out.active_period_id = buf32(period_id);
    }
    out
}

// Supply custom period options and datasets.
fn with_datasets(
    cb: CompactBreakdown,
    periods: const CompactPeriodOption[:],
    datasets: const CompactDatasetEntry[:],
) -> CompactBreakdown {
    var out = cb;
    out.periods.resize(0);
    var pi: i64 = 0;
    while pi < periods.len && out.periods.len < MAX_PERIODS {
        out.periods.push(periods[pi]);
        pi += 1;
    }

    out.datasets.resize(0);
    var di: i64 = 0;
    while di < datasets.len && out.datasets.len < MAX_PERIODS {
        out.datasets.push(datasets[di]);
        di += 1;
    }

    var order: (u8[..32])[..16] = [];
    pi = 0;
    while pi < out.periods.len {
        let d_idx = find_dataset_idx(out, out.periods[pi].id);
        if d_idx >= 0 {
            let items = out.datasets[d_idx].data.items;
            var ii: i64 = 0;
            while ii < items.len && order.len < MAX_PARTS {
                if !contains_id(order, items[ii].id) {
                    order.push(items[ii].id);
                }
                ii += 1;
            }
        }
        pi += 1;
    }

    if out.periods.len > 0 {
        out.active_period_id = out.periods[0].id;
    }
    out.selected_part_id.resize(0);
    out.hovered_part_id.resize(0);
    out.part_spotlights.resize(0);
    if order.len > 0 {
        out.canonical_order = order;
    }
    out
}

// Show or hide the `"Largest: <part>"` footer tray.
fn with_footer(cb: CompactBreakdown, show: bool) -> CompactBreakdown {
    var out = cb;
    out.show_footer = show;
    out
}

// Toggle skeleton loading preview state.
fn with_loading(cb: CompactBreakdown, loading: bool) -> CompactBreakdown {
    var out = cb;
    out.loading = loading;
    out
}

// Toggle forced empty state.
fn with_empty(cb: CompactBreakdown, empty: bool) -> CompactBreakdown {
    var out = cb;
    out.empty = empty;
    out
}

// Return current active period id.
fn active_period(cb: const CompactBreakdown&) -> u8[..32] {
    cb.active_period_id
}

// Return current selected part id (empty when none selected).
fn selected_part(cb: const CompactBreakdown&) -> u8[..32] {
    cb.selected_part_id
}

// Return current hovered part id (empty when none hovered).
fn hovered_part(cb: const CompactBreakdown&) -> u8[..32] {
    cb.hovered_part_id
}

// Drain pending typed `CompactBreakdownEvent`s.
fn take_events(cb: CompactBreakdown&) -> CompactBreakdownEvent[..16] {
    let out = cb.event_log;
    cb.event_log.resize(0);
    out
}

// Switch active period by id. Returns true if period exists.
fn set_period(cb: CompactBreakdown&, period_id: const u8[:]) -> bool {
    let idx = find_period_idx(cb, period_id);
    if idx < 0 { return false; }
    let found_id = cb.periods[idx].id;
    if bytes_eq(cb.active_period_id, found_id) {
        return true;
    }
    cb.active_period_id = found_id;
    push_event(cb, CompactBreakdownEvent.PeriodChanged { period: found_id });
    true
}

// Toggle selection on a part id and emit `PartSelected`.
fn toggle_select_part(cb: CompactBreakdown&, part_id: const u8[:]) {
    let pid = buf32(part_id);
    if bytes_eq(cb.selected_part_id, pid) {
        cb.selected_part_id.resize(0);
    } else {
        cb.selected_part_id = pid;
    }
    push_event(cb, CompactBreakdownEvent.PartSelected {
        period: cb.active_period_id,
        part_id: pid,
    });
}

// Clear active part selection if set.
fn clear_selection(cb: CompactBreakdown&) -> bool {
    if cb.selected_part_id.len == 0 { return false; }
    cb.selected_part_id.resize(0);
    true
}

// Return items for the active period sorted descending by `value` (tie-broken by canonical order).
fn ranked_items(cb: const CompactBreakdown&) -> CompactPart[..16] {
    var out: CompactPart[..16] = [];
    let d_idx = find_dataset_idx(cb, cb.active_period_id);
    if d_idx < 0 { return out; }

    let src = cb.datasets[d_idx].data.items;
    var idx: i64 = 0;
    while idx < src.len && out.len < MAX_PARTS {
        out.push(src[idx]);
        idx += 1;
    }

    // Insertion sort descending by value, tie-breaking ascending by canonical_order slot.
    var i: i64 = 1;
    while i < out.len {
        let key_item = out[i];
        let key_slot = canonical_slot(cb, key_item.id);
        var j = i - 1;
        while j >= 0 {
            let cur_item = out[j];
            let cur_slot = canonical_slot(cb, cur_item.id);
            let comes_before = (key_item.value > cur_item.value)
                || (key_item.value == cur_item.value && key_slot < cur_slot);
            if !comes_before { break; }
            out[j + 1] = cur_item;
            j -= 1;
        }
        out[j + 1] = key_item;
        i += 1;
    }
    out
}

// Return total for the active period.
fn current_total(cb: const CompactBreakdown&) -> f64 {
    let d_idx = find_dataset_idx(cb, cb.active_period_id);
    if d_idx < 0 { return 0.0; }
    cb.datasets[d_idx].data.total()
}

// Sample live snappy spotlight `(alpha, height)` for a part id.
fn spotlight_values(cb: CompactBreakdown&, part_id: const u8[:], rm: bool = false) -> f32, f32 {
    let idx = find_spotlight_idx(cb, part_id);
    if idx < 0 { return 1.0, 6.0; }
    let a_v, _ = cb.part_spotlights[idx].alpha_slide.value(rm);
    let h_v, _ = cb.part_spotlights[idx].height_slide.value(rm);
    return kui_ui::clampf(a_v, 0.20, 1.0), kui_ui::clampf(h_v, 5.0, 11.0);
}

fn build_bar_parts(cb: const CompactBreakdown&, ranked: const CompactPart[:]) -> CompactPart[..16] {
    var ordered: CompactPart[..16] = [];
    var ci: i64 = 0;
    while ci < cb.canonical_order.len && ordered.len < MAX_PARTS {
        let found = find_part_in(ranked, cb.canonical_order[ci]);
        if found >= 0 {
            ordered.push(ranked[found]);
        }
        ci += 1;
    }
    if ordered.len == 0 {
        var ri: i64 = 0;
        while ri < ranked.len && ordered.len < MAX_PARTS {
            ordered.push(ranked[ri]);
            ri += 1;
        }
    }
    ordered
}

// --- Visual, Rolling, Tactile & Extracted Loop-Safe UI Builders (libtcc -O2 safe) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn comma_rolling_el(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    fmt: CompactNumberFormat,
    font_size: f32,
    weight: kui_ui::FontWeight,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe_v = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_v);
    let formatted = format_number(fmt, shown);
    kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_none()
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(font_size)
                .font_weight(weight)
                .text_color(color)
                .whitespace_nowrap()
        )
}

fn rolling_pct_el(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    font_size: f32,
    weight: kui_ui::FontWeight,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe_v = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_v);
    let fmt = number_format_new("", "%", decimals);
    let formatted = format_number(fmt, shown);
    kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_none()
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(font_size)
                .font_weight(weight)
                .text_color(color)
                .whitespace_nowrap()
        )
}

fn is_card_focused(
    cb: const CompactBreakdown&,
    ui: const kui_ui::Ui&,
    base: u64,
    bar_parts: const CompactPart[:],
) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    if f == base || f == card_eid(base) || f == period_strip_eid(base)
        || f == prop_bar_eid(base) || f == rows_stage_eid(base)
        || f == footer_eid(base) || f == empty_cta_eid(base) {
        return true;
    }
    var pi: i64 = 0;
    while pi < cb.periods.len {
        if f == period_opt_eid(base, cb.periods[pi].id) { return true; }
        pi += 1;
    }
    var bi: i64 = 0;
    while bi < bar_parts.len {
        let pid = bar_parts[bi].id;
        if f == rank_row_eid(base, pid) || f == bar_seg_eid(base, pid) { return true; }
        bi += 1;
    }
    false
}

fn process_interactions(
    cb: CompactBreakdown&,
    ui: kui_ui::Ui&,
    base: u64,
    bar_parts: const CompactPart[:],
) {
    // 1. Empty state CTA click
    if cb.empty || bar_parts.len == 0 {
        if ui.was_clicked(empty_cta_eid(base)) {
            cb.empty = false;
            if cb.datasets.len == 0 || cb.periods.len == 0 || find_dataset_idx(cb, cb.active_period_id) < 0 {
                seed_default_datasets(cb);
            }
        }
        return;
    }

    if cb.loading { return; }

    // 2. Period option clicks (`7d`, `30d`, `90d` or custom periods)
    var pi: i64 = 0;
    while pi < cb.periods.len {
        let opt_id = cb.periods[pi].id;
        if ui.was_clicked(period_opt_eid(base, opt_id)) {
            let _ = cb.set_period(opt_id);
        }
        pi += 1;
    }

    // 3. Bar segment and ranked row clicks + hover tracking
    var hov_found: u8[..32] = [];
    var bi: i64 = 0;
    while bi < bar_parts.len {
        let pid = bar_parts[bi].id;
        let r_id = rank_row_eid(base, pid);
        let s_id = bar_seg_eid(base, pid);
        if ui.was_clicked(r_id) || ui.was_clicked(s_id) {
            cb.toggle_select_part(pid);
        }
        if ui.is_hovered(r_id) || ui.is_hovered(s_id) {
            hov_found = pid;
        }
        bi += 1;
    }
    if hov_found.len > 0 {
        cb.hovered_part_id = hov_found;
    } else if ui.has_mouse_move() || ui.mouse_pos.x > -500.0 || ui.hovered_eid != 0 {
        cb.hovered_part_id.resize(0);
    }

    // 4. Native keyboard handling when focused (`Escape`, `Left`, `Right`, `Home`, `End`)
    if is_card_focused(cb, ui, base, bar_parts) {
        if ui.key_pressed_named("Escape") && cb.selected_part_id.len > 0 {
            cb.selected_part_id.resize(0);
            return;
        }
        let n = cb.periods.len;
        if n > 0 {
            let cur = find_period_idx(cb, cb.active_period_id);
            if cur >= 0 {
                var next_idx: i64 = -1;
                if ui.key_pressed_named("Left") {
                    next_idx = (cur + n - 1) % n;
                } else if ui.key_pressed_named("Right") {
                    next_idx = (cur + 1) % n;
                } else if ui.key_pressed_named("Home") {
                    next_idx = 0;
                } else if ui.key_pressed_named("End") {
                    next_idx = n - 1;
                }
                if next_idx >= 0 && next_idx < n {
                    let next_pid = cb.periods[next_idx].id;
                    let _ = cb.set_period(next_pid);
                }
            }
        }
    }
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    measured_w: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let phase: f32 = if rm {
        0.3
    } else {
        ui.request_animation_frame();
        let cycle = kui_ui::now_secs() * 0.55;
        (cycle - floor(cycle)) as f32
    };
    let inner_max = max(60.0, min(320.0, measured_w - 32.0));
    let w1 = min(180.0, inner_max);
    let w2 = min(130.0, inner_max);

    let card = kui_ui::div(ui)
        .id_u64(loading_card_eid(base))
        .w_full()
        .max_w(380.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, w1, 16.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, w2, 26.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_max, 6.0, 3.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_max, 28.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_max, 28.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_max, 28.0, 5.0, phase));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading breakdown", "正在加载构成拆分"))
        .busy(true)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let cta_id = empty_cta_eid(base);
    let cta_lbl = kui::tr(ui, "Load channel data", "加载示例数据");
    let hov = kui::pro_snappy(ui, eid_key(cta_id, "hov"), ui.is_hovered(cta_id));
    let prs = kui::pro_snappy(ui, eid_key(cta_id, "prs"), ui.control_pressed(cta_id));
    let cta_bg = kui::pro_mix_color(p.card, p.chip_hover, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let cta_btn = kui_ui::div(ui)
        .id_u64(cta_id)
        .role(kgpui::Role.Button)
        .aria_label(cta_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(7.0)
        .bg(cta_bg)
        .border_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .child(
                    kui_ui::text_el(ui, cta_lbl)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );

    let empty_box = kui_ui::div(ui)
        .id_u64(empty_state_eid(base))
        .w_full()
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
                .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No breakdown data", "暂无构成拆分数据"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::div(ui)
                .max_w(320.0)
                .flex_col()
                .items_center()
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Provide channel or category parts to compare shares.",
                            "传入各分项数值以查看占比条与排名。",
                        ),
                    )
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(p.muted)
                        .text_center()
                )
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn));

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(380.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(empty_box);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "No breakdown data", "暂无构成拆分数据"))
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_period_strip(
    ui: kui_ui::Ui&,
    base: u64,
    periods: const CompactPeriodOption[:],
    active_pid: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    if periods.len == 0 {
        return kui_ui::div(ui);
    }

    let strip_id = period_strip_eid(base);
    let active_opt_id = period_opt_eid(base, active_pid);
    let pill_fill = if p.dark { kui_ui::rgb(0x28282c) } else { p.card };
    let parent_b = ui.bounds_of(strip_id);
    let sel_b = ui.bounds_of(active_opt_id);
    let pill_measured = parent_b.size.width >= 1.0 && sel_b.size.height >= 1.0;

    var strip = kui_ui::div(ui)
        .id_u64(strip_id)
        .flex_none()
        .p(2.0)
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .relative()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            strip_id,
            active_opt_id,
            5.0,
            pill_fill,
            p.line,
            !p.dark,
        ));

    var idx: i64 = 0;
    while idx < periods.len {
        let opt = periods[idx];
        let is_sel = bytes_eq(opt.id, active_pid);
        let opt_eid = period_opt_eid(base, opt.id);
        let is_hov = ui.is_hovered(opt_eid);
        let lbl_col = if is_sel || is_hov { p.ink } else { p.text };

        var btn = kui_ui::div(ui)
            .id_u64(opt_eid)
            .role(kgpui::Role.Button)
            .aria_label(opt.label)
            .selected(is_sel)
            .tab_index(0)
            .h(24.0)
            .px_pad(8.0)
            .relative()
            .rounded(5.0)
            .flex_none()
            .flex_row()
            .items_center()
            .cursor_pointer()
            .focus_ring(p.focus);

        if is_sel && !pill_measured {
            btn = btn.bg(pill_fill).border_1().border_color(p.line);
            if !p.dark { btn = btn.shadow_sm(); }
        } else if !is_sel {
            btn = btn.hover_bg(p.hover);
        }

        btn = btn.child(
            kui_ui::text_el(ui, opt.label)
                .text_size(12.0)
                .font_medium()
                .text_color(lbl_col)
                .whitespace_nowrap()
        );
        strip = strip.child(btn);
        idx += 1;
    }
    strip
}

fn build_prop_bar(
    ui: kui_ui::Ui&,
    cb: const CompactBreakdown&,
    base: u64,
    bar_parts: const CompactPart[:],
    alphas: const f32[:],
    heights: const f32[:],
    total_v: f64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var bar = kui_ui::div(ui)
        .id_u64(prop_bar_eid(base))
        .mt(15.0)
        .w_full()
        .flex_none()
        .h(10.0)
        .flex_row()
        .items_center()
        .gap(2.0);

    var idx: i64 = 0;
    while idx < bar_parts.len {
        let part = bar_parts[idx];
        let target_share: f32 = if total_v > 0.0 { (part.value / total_v) as f32 } else { 0.0 };
        let anim_share = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            seg_w_eid(base, part.id),
            kui_ui::clamp01(target_share),
            0.32,
        ));
        if anim_share > 0.004 {
            let seg_alpha = if idx < alphas.len { alphas[idx] } else { 1.0 };
            let seg_h = if idx < heights.len { heights[idx] } else { 6.0 };
            let seg_color = part_color(cb, part, p);
            let is_sel = bytes_eq(cb.selected_part_id, part.id);
            let plbl = kui::tr(ui, part.label, part.label_zh);

            bar = bar.child(
                kui_ui::div(ui)
                    .id_u64(bar_seg_eid(base, part.id))
                    .role(kgpui::Role.Button)
                    .aria_label(plbl)
                    .selected(is_sel)
                    .tab_index(0)
                    .w_pct(anim_share)
                    .h(seg_h)
                    .rounded(2.5)
                    .bg(seg_color)
                    .opacity(seg_alpha)
                    .cursor_pointer()
                    .focus_ring(p.focus)
            );
        }
        idx += 1;
    }
    bar
}

fn build_rows_stage(
    ui: kui_ui::Ui&,
    cb: const CompactBreakdown&,
    base: u64,
    bar_parts: const CompactPart[:],
    ranked: const CompactPart[:],
    alphas: const f32[:],
    active_part_id: const u8[:],
    total_v: f64,
    very_narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let list_h = ranked.len * ROW_HEIGHT;
    var stage = kui_ui::div(ui)
        .id_u64(rows_stage_eid(base))
        .mt(10.0)
        .w_full()
        .flex_none()
        .h(list_h)
        .relative();

    // Iterate in stable canonical order so element identity never swaps when ranks trade places.
    var idx: i64 = 0;
    while idx < bar_parts.len {
        let part = bar_parts[idx];
        let rank_idx = find_part_in(ranked, part.id);
        if rank_idx >= 0 {
            let target_y = rank_idx * ROW_HEIGHT;
            let anim_y = kui::pro_spring_f32(ui, row_y_eid(base, part.id), target_y, 0.36);

            let is_sel = bytes_eq(cb.selected_part_id, part.id);
            let is_spot = active_part_id.len > 0 && bytes_eq(active_part_id, part.id);
            let seg_alpha = if idx < alphas.len { alphas[idx] } else { 1.0 };
            let row_alpha = kui_ui::clampf(0.42 + 0.58 * seg_alpha, 0.42, 1.0);
            let swatch_c = part_color(cb, part, p);
            let share_pct: f64 = if total_v > 0.0 { (part.value / total_v) * 100.0 } else { 0.0 };
            let plabel = kui::tr(ui, part.label, part.label_zh);

            // Exact Rust pro_tactile color mixing using swatch_c (NOT always p.blue).
            let rest_bg = if is_sel {
                kui::pro_mix_color(kgpui::transparent_black(), swatch_c, if p.dark { 0.16 } else { 0.08 })
            } else {
                kgpui::transparent_black()
            };
            let hover_bg = if is_sel {
                kui::pro_mix_color(p.hover, swatch_c, if p.dark { 0.20 } else { 0.11 })
            } else {
                p.hover
            };
            let rest_border = if is_sel {
                swatch_c.opacity(0.36)
            } else {
                kgpui::transparent_black()
            };
            let hover_border = swatch_c.opacity(0.28);

            let r_id = rank_row_eid(base, part.id);
            let hov_t = kui::pro_snappy(ui, eid_key(r_id, "tact-hov"), ui.is_hovered(r_id));
            let prs_t = kui::pro_snappy(ui, eid_key(r_id, "tact-prs"), ui.control_pressed(r_id));
            let sel_t = kui::pro_phase(ui, eid_key(r_id, "tact-sel"), is_sel, 0.20, 0.20);

            let face_bg = kui::pro_mix_color(rest_bg, hover_bg, max(hov_t, sel_t * 0.65));
            let face_border = kui::pro_mix_color(rest_border, hover_border, max(hov_t, sel_t));
            let press_dy: f32 = if rm { 0.0 } else { 0.5 * prs_t };
            let inset_x: f32 = if rm { 0.0 } else { min(1.8, 1.6 * prs_t) };
            let inset_y: f32 = if rm { 0.0 } else { min(1.3, 0.8 * prs_t) };

            var face_el = kui_ui::div(ui)
                .absolute()
                .left(inset_x)
                .right(inset_x)
                .top(inset_y)
                .bottom(inset_y)
                .rounded(6.0)
                .bg(face_bg);
            if face_border.a > 0.001 {
                face_el = face_el.border_1().border_color(face_border);
            }

            let val_formatted = format_number(cb.number_format, part.value);
            let pct_whole = floor(share_pct + 0.5) as i64;
            let aria_txt = str(plabel, ": ", val_formatted, " (", pct_whole, "%)");

            var row_inner = kui_ui::div(ui)
                .relative()
                .top(press_dy)
                .w_full()
                .h(ROW_HEIGHT)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(9.0)
                .child(
                    kui_ui::div(ui)
                        .size(8.0)
                        .flex_none()
                        .rounded(2.0)
                        .bg(swatch_c)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(
                            kui_ui::text_el(ui, plabel)
                                .truncate()
                                .text_size(13.0)
                                .font_weight(if is_spot { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if is_spot { p.strong } else { p.ink })
                        )
                )
                .child(comma_rolling_el(
                    ui,
                    row_val_eid(base, part.id),
                    part.value,
                    cb.number_format,
                    13.0,
                    kui_ui::FontWeight.Medium,
                    p.ink,
                ));

            if !very_narrow {
                row_inner = row_inner.child(
                    kui_ui::div(ui)
                        .w(36.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(rolling_pct_el(
                            ui,
                            row_share_eid(base, part.id),
                            share_pct,
                            0,
                            12.0,
                            kui_ui::FontWeight.Regular,
                            p.muted,
                        ))
                );
            }

            let row_el = kui_ui::div(ui)
                .id_u64(r_id)
                .role(kgpui::Role.Button)
                .aria_label(aria_txt)
                .selected(is_sel)
                .tab_index(0)
                .absolute()
                .left(-8.0)
                .right(-8.0)
                .top(anim_y)
                .h(ROW_HEIGHT)
                .rounded(6.0)
                .opacity(row_alpha)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .child(face_el)
                .child(row_inner);

            stage = stage.child(row_el);
        }
        idx += 1;
    }
    stage
}

fn sample_part_spotlights(
    cb: CompactBreakdown&,
    ui: kui_ui::Ui&,
    bar_parts: const CompactPart[:],
    active_part_id: const u8[:],
    has_spot: bool,
    rm: bool,
    sampled_alphas: f32[..16]&,
    sampled_heights: f32[..16]&,
) {
    var bi: i64 = 0;
    while bi < bar_parts.len {
        let pid = bar_parts[bi].id;
        let is_spot = has_spot && bytes_eq(active_part_id, pid);
        let dimmed = has_spot && !is_spot;
        let tgt_alpha: f32 = if dimmed { 0.26 } else { 1.0 };
        let tgt_h: f32 = if is_spot { 10.0 } else { 6.0 };

        let sp_idx = ensure_spotlight_idx(cb, pid);
        var a_out: f32 = tgt_alpha;
        var h_out: f32 = tgt_h;
        if sp_idx >= 0 {
            cb.part_spotlights[sp_idx].alpha_slide.set(tgt_alpha, rm);
            cb.part_spotlights[sp_idx].height_slide.set(tgt_h, rm);
            let a_v, a_act = cb.part_spotlights[sp_idx].alpha_slide.value(rm);
            let h_v, h_act = cb.part_spotlights[sp_idx].height_slide.value(rm);
            if a_act || h_act { ui.request_animation_frame(); }
            a_out = kui_ui::clampf(a_v, 0.20, 1.0);
            h_out = kui_ui::clampf(h_v, 5.0, 11.0);
            cb.part_spotlights[sp_idx].sampled_alpha = a_out;
            cb.part_spotlights[sp_idx].sampled_height = h_out;
        }
        sampled_alphas.push(a_out);
        sampled_heights.push(h_out);
        bi += 1;
    }
}

// --- Render Entry Point ---

fn render(cb: CompactBreakdown&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !cb.initialized {
        let sid = if cb.id_str.len > 0 { cb.id_str } else { buf48("compact-breakdown") };
        init_compact_breakdown(cb, sid);
    }

    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(cb.id_str);

    // Measure actual card/container width for the `< 260px` very_narrow breakpoint.
    let measured_card_w = ui.bounds_of(card_eid(base)).size.width;
    let measured_load_w = ui.bounds_of(loading_card_eid(base)).size.width;
    let measured_root_w = ui.bounds_of(base).size.width;
    if measured_card_w > 10.0 {
        cb.measured_width = measured_card_w;
    } else if measured_load_w > 10.0 {
        cb.measured_width = measured_load_w;
    } else if measured_root_w > 10.0 {
        cb.measured_width = min(380.0, measured_root_w);
    } else if ui.viewport_w > 10.0 && ui.viewport_w < 380.0 {
        cb.measured_width = ui.viewport_w;
    }
    let very_narrow = cb.measured_width < 260.0;

    // Pre-render interaction pass so state updates reflect on the same frame.
    let pre_ranked = cb.ranked_items();
    let pre_bar_parts = build_bar_parts(cb, pre_ranked);
    process_interactions(cb, ui, base, pre_bar_parts);

    if cb.loading {
        return build_loading_view(ui, base, cb.measured_width, p, rm);
    }

    let ranked = cb.ranked_items();
    if cb.empty || ranked.len == 0 {
        return build_empty_view(ui, base, p, rm);
    }

    let total_v = cb.current_total();
    let d_idx = find_dataset_idx(cb, cb.active_period_id);
    let has_delta = d_idx >= 0 && cb.datasets[d_idx].data.has_delta && is_finite(cb.datasets[d_idx].data.delta_pct);
    let delta_pct = if has_delta { cb.datasets[d_idx].data.delta_pct } else { 0.0 };

    let heading = kui::tr(ui, cb.title, cb.title_zh);
    let period_switch = build_period_strip(ui, base, cb.periods, cb.active_period_id, p);

    let head_row = kui_ui::div(ui)
        .w_full()
        .min_h(28.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(
                    kui_ui::text_el(ui, heading)
                        .truncate()
                        .text_size(15.0)
                        .font_medium()
                        .text_color(p.strong)
                )
        )
        .child(period_switch);

    // Determine spotlight part (`hovered` takes precedence over `selected`).
    let active_part_id = if cb.hovered_part_id.len > 0 { cb.hovered_part_id } else { cb.selected_part_id };
    let spot_rank_idx = if active_part_id.len > 0 { find_part_in(ranked, active_part_id) } else { -1 };
    let has_spot = spot_rank_idx >= 0;

    let shown_big_value: f64 = if has_spot { ranked[spot_rank_idx].value } else { total_v };

    var caption_text: u8[..128] = [];
    if has_spot {
        let hi = ranked[spot_rank_idx];
        let pct: f64 = if total_v > 0.0 { (hi.value / total_v) * 100.0 } else { 0.0 };
        let pct_str = format_comma_f64(pct, 1);
        let plbl = kui::tr(ui, hi.label, hi.label_zh);
        if bytes_eq(cb.selected_part_id, hi.id) && cb.hovered_part_id.len == 0 {
            let cap_s = str(kui::tr(ui, "Selected", "已选"), " · ", plbl, " · ", pct_str, "%");
            let cap_n = utf8_clip(cap_s, 128);
            if cap_n > 0 { caption_text.append(cap_s[0..cap_n]); }
        } else {
            let cap_s = str(plbl, " · ", pct_str, "%");
            let cap_n = utf8_clip(cap_s, 128);
            if cap_n > 0 { caption_text.append(cap_s[0..cap_n]); }
        }
    } else {
        let cap_s = kui::tr(ui, cb.total_label, cb.total_label_zh);
        let cap_n = utf8_clip(cap_s, 128);
        if cap_n > 0 { caption_text.append(cap_s[0..cap_n]); }
    }

    var fig_top = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(comma_rolling_el(
            ui,
            big_total_eid(base),
            shown_big_value,
            cb.number_format,
            24.0,
            kui_ui::FontWeight.Medium,
            p.strong,
        ));

    if !has_spot && has_delta {
        let is_up = delta_pct >= 0.0;
        let d_bg = if is_up { p.green_soft } else { p.red_soft };
        let d_fg = if is_up { p.green_ink } else { p.red_ink };
        let d_icon = if is_up { kui::ProIcon.ArrowUp } else { kui::ProIcon.ChevronDown };

        fig_top = fig_top.child(
            kui_ui::div(ui)
                .id_u64(delta_badge_eid(base))
                .h(20.0)
                .pl(5.0)
                .pr(6.0)
                .flex_none()
                .rounded(5.0)
                .bg(d_bg)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(kui::pro_icon(ui, d_icon, 11.0, d_fg))
                .child(rolling_pct_el(
                    ui,
                    delta_roll_eid(base),
                    abs(delta_pct),
                    1,
                    11.5,
                    kui_ui::FontWeight.Medium,
                    d_fg,
                ))
        );
    }

    let figure_block = kui_ui::div(ui)
        .mt(14.0)
        .w_full()
        .flex_col()
        .gap(2.0)
        .child(fig_top)
        .child(kui::pro_swap_label(
            ui,
            cap_swap_eid(base),
            caption_text,
            12.0,
            p.muted,
            false,
        ));

    // Pre-sample snappy `(alpha_slide, height_slide)` per part id into `cb.part_spotlights`.
    let bar_parts = build_bar_parts(cb, ranked);
    var sampled_alphas: f32[..16] = [];
    var sampled_heights: f32[..16] = [];
    sample_part_spotlights(cb, ui, bar_parts, active_part_id, has_spot, rm, sampled_alphas, sampled_heights);

    let prop_bar = build_prop_bar(ui, cb, base, bar_parts, sampled_alphas, sampled_heights, total_v, p);
    let rows_stage = build_rows_stage(
        ui,
        cb,
        base,
        bar_parts,
        ranked,
        sampled_alphas,
        active_part_id,
        total_v,
        very_narrow,
        p,
        rm,
    );

    let body = kui_ui::div(ui)
        .w_full()
        .pt(16.0)
        .px_pad(16.0)
        .pb(10.0)
        .flex_col()
        .child(head_row)
        .child(figure_block)
        .child(prop_bar)
        .child(rows_stage);

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(380.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(body);

    if cb.show_footer && ranked.len > 0 {
        let leader = ranked[0];
        let leader_name = kui::tr(ui, leader.label, leader.label_zh);
        let tx_key = kui_ui::eid_hash(str(cb.active_period_id, "-", leader.id)) as i64;

        let foot_content = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Largest:", "最大占比:"))
                    .text_size(12.0)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, leader_name)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );

        let footer = kui_ui::div(ui)
            .id_u64(footer_eid(base))
            .w_full()
            .min_h(40.0)
            .px_pad(16.0)
            .border_t_1()
            .border_color(p.line)
            .bg(p.subtle)
            .flex_row()
            .items_center()
            .child(kui::pro_view_transition(
                ui,
                foot_leader_tx_eid(base),
                tx_key,
                foot_content,
            ));

        card = card.child(footer);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(heading)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: CompactBreakdown[16] = [CompactBreakdown {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("compact-breakdown"); }
    buf48(str("compact-breakdown-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let cb .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_compact_breakdown(cb, sid);
    }
    cb.render(ui)
}
