// MeteringChart — Daily usage metering bars with blue-to-lilac vertical gradients,
// live Today bar with continuous growth drift & traveling sheen, Dock-like `Slide::snappy`
// proximity highlights, X-gliding breakdown tooltips, click/keyboard pinning, and rolling totals.
// 1:1 source-level, visual, animation, and interaction pure-K port of upstream KUI:
//   - registry/src/components/metering_chart.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_metering_chart;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.motion;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_DAYS: i64 = 40;
const MAX_PARTS: i64 = 8;
const MAX_TOTALS: i64 = 8;
const MAX_COLORS: i64 = 16;
const MAX_EVENTS: i64 = 16;

let GITHUB_MINI_SVG: const u8[:] = "<path d=\"M12 .3a12 12 0 0 0-3.8 23.4c.6.1.8-.3.8-.6v-2c-3.3.7-4-1.6-4-1.6-.6-1.4-1.4-1.8-1.4-1.8-1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1.1 1.8 2.8 1.3 3.5 1 .1-.8.4-1.3.8-1.6-2.7-.3-5.5-1.3-5.5-5.9 0-1.3.5-2.4 1.2-3.2-.1-.3-.5-1.5.1-3.2 0 0 1-.3 3.3 1.2a11.5 11.5 0 0 1 6 0c2.3-1.5 3.3-1.2 3.3-1.2.6 1.7.2 2.9.1 3.2.8.8 1.2 1.9 1.2 3.2 0 4.6-2.8 5.6-5.5 5.9.4.4.8 1.1.8 2.2v3.3c0 .3.2.7.8.6A12 12 0 0 0 12 .3Z\" fill=\"currentColor\"></path>";
let NOTION_MINI_SVG: const u8[:] = "<path d=\"M4.5 4.2c.7.6 1 .6 2.4.5l13.2-.8c.3 0 0-.3 0-.3L17.9 2c-.4-.3-1-.7-2.1-.6L3 2.3c-.5 0-.6.3-.4.5zm.8 3.1v13.9c0 .7.4 1 1.2 1l14.5-.8c.8 0 .9-.6.9-1.2V6.4c0-.6-.2-.9-.7-.9L6 6.4c-.6 0-.7.3-.7.9zm14.3.7c.1.4 0 .8-.4.9l-.7.1v10.3c-.6.3-1.2.5-1.6.5-.8 0-1-.2-1.6-1l-4.9-7.7v7.5l1.5.3s0 .8-1.2.8l-3.3.2c-.1-.2 0-.7.3-.8l.9-.2V9.4L7.4 9.3c-.1-.4.1-1 .8-1.1l3.6-.2 5.1 7.8V8.9l-1.3-.1c-.1-.5.3-.9.7-.9z\" fill=\"currentColor\"></path>";
let FIGMA_TINY_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 24\"><path d=\"M8 12a4 4 0 1 1 8 0 4 4 0 0 1-8 0Z\" fill=\"#1ABCFE\"></path><path d=\"M0 20a4 4 0 0 1 4-4h4v4a4 4 0 1 1-8 0Z\" fill=\"#0ACF83\"></path><path d=\"M8 0v8h4a4 4 0 1 0 0-8H8Z\" fill=\"#FF7262\"></path><path d=\"M0 4a4 4 0 0 0 4 4h4V0H4a4 4 0 0 0-4 4Z\" fill=\"#F24E1E\"></path><path d=\"M0 12a4 4 0 0 0 4 4h4V8H4a4 4 0 0 0-4 4Z\" fill=\"#A259FF\"></path></svg>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:metering_chart:slot0",  "demo:metering_chart:slot1",
    "demo:metering_chart:slot2",  "demo:metering_chart:slot3",
    "demo:metering_chart:slot4",  "demo:metering_chart:slot5",
    "demo:metering_chart:slot6",  "demo:metering_chart:slot7",
    "demo:metering_chart:slot8",  "demo:metering_chart:slot9",
    "demo:metering_chart:slot10", "demo:metering_chart:slot11",
    "demo:metering_chart:slot12", "demo:metering_chart:slot13",
    "demo:metering_chart:slot14", "demo:metering_chart:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { base }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn plot_eid(base: u64) -> u64 { eid_key(base, "plot") }
fn burst_btn_eid(base: u64) -> u64 { eid_key(base, "burst-btn") }
fn pin_chip_eid(base: u64) -> u64 { eid_key(base, "pin-chip") }
fn inspect_lbl_eid(base: u64) -> u64 { eid_key(base, "inspect-lbl") }
fn ceil_eid(base: u64) -> u64 { eid_key(base, "ceil") }
fn bar_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("bar-", idx)) }
fn tlbl_eid(base: u64, tot_id: const u8[:]) -> u64 { eid_key(base, str("tlbl-", tot_id)) }
fn tot_eid(base: u64, tot_id: const u8[:]) -> u64 { eid_key(base, str("tot-", tot_id)) }
fn tip_val_eid(base: u64) -> u64 { eid_key(base, "tip-val") }
fn tip_day_eid(base: u64) -> u64 { eid_key(base, "tip-day") }
fn tip_bar_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("tip-bar-", pi)) }
fn tip_pct_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("tip-pct-", pi)) }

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

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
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

fn trim_lower_24(src: const u8[:]) -> u8[..24] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    var out: u8[..24] = [];
    let span = hi - lo;
    let lim = min(span, 24);
    var idx: i64 = 0;
    while idx < lim {
        var b = src[lo + idx];
        if b >= 'A' && b <= 'Z' { b += 32; }
        out.push(b);
        idx += 1;
    }
    out
}

// --- Public Data Model (1:1 Rust Parity) ---

// Tool or model share entry inside a `MeteringDay` breakdown tooltip.
struct MeteringBreakdownPart {
    label: u8[..32] = [],
    value: f64 = 0.0,
    logo: u8[..24] = [],
    has_logo: bool = false,
}

fn breakdown_part_new(label: const u8[:], value: f64) -> MeteringBreakdownPart {
    MeteringBreakdownPart {
        label: buf32(label),
        value: value,
        logo: [],
        has_logo: false,
    }
}

fn with_logo(part: MeteringBreakdownPart, logo: const u8[:]) -> MeteringBreakdownPart {
    var out = part;
    out.logo = buf24(logo);
    out.has_logo = out.logo.len > 0;
    out
}

// Whole-percentage folded breakdown row returned by `compute_whole_percentages`.
struct MeteringPercentage {
    label: u8[..32] = [],
    logo: u8[..24] = [],
    has_logo: bool = false,
    pct: u32 = 0,
}

// One daily metering bar slot in `MeteringChart`.
struct MeteringDay {
    label: u8[..24] = [],
    value: f64 = 0.0,
    has_value: bool = false,
    breakdown: MeteringBreakdownPart[..8] = [],
}

fn day_new(label: const u8[:], value: f64) -> MeteringDay {
    let valid = is_finite(value);
    MeteringDay {
        label: buf24(label),
        value: if valid { max(0.0, value) } else { 0.0 },
        has_value: valid,
        breakdown: [],
    }
}

fn day_empty(label: const u8[:]) -> MeteringDay {
    MeteringDay {
        label: buf24(label),
        value: 0.0,
        has_value: false,
        breakdown: [],
    }
}

fn with_breakdown(day: MeteringDay, parts: const MeteringBreakdownPart[:]) -> MeteringDay {
    var out = day;
    out.breakdown.resize(0);
    let cnt = min(parts.len, MAX_PARTS);
    var idx: i64 = 0;
    while idx < cnt {
        out.breakdown.push(parts[idx]);
        idx += 1;
    }
    out
}

// Rolling summary figure displayed beneath the `MeteringChart` title.
struct MeteringTotal {
    id: u8[..24] = [],
    label: u8[..48] = [],
    value: f64 = 0.0,
    divisor: f64 = 1.0,
    decimals: i64 = 0,
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
}

fn total_new(id: const u8[:], label: const u8[:], value: f64) -> MeteringTotal {
    MeteringTotal {
        id: buf24(id),
        label: buf48(label),
        value: value,
        divisor: 1.0,
        decimals: 0,
        prefix: [],
        suffix: [],
    }
}

fn with_format(
    tot: MeteringTotal,
    divisor: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
) -> MeteringTotal {
    var out = tot;
    out.divisor = if is_finite(divisor) && abs(divisor) > 0.000000001 { divisor } else { 1.0 };
    out.decimals = max(0, min(6, decimals));
    out.prefix = buf16(prefix);
    out.suffix = buf16(suffix);
    out
}

// Typed events emitted by `MeteringChart`.
enum MeteringChartEvent {
    HoverDayChanged { has_day: bool, day: i64 },
    LiveIncremented { day_index: i64, value: f64 },
}

// --- Pure Math & Formatting Helpers (1:1 Rust Parity) ---

// Fold `parts` into at most `limit` largest entries plus `other_label`,
// returning whole percentages that always sum strictly to `100` (largest-remainder method).
fn compute_whole_percentages(
    parts: const MeteringBreakdownPart[:],
    limit: i64,
    other_label: const u8[:],
) -> MeteringPercentage[..16] {
    var out: MeteringPercentage[..16] = [];
    var valid: MeteringBreakdownPart[..16] = [];
    var idx: i64 = 0;
    while idx < parts.len && valid.len < 16 {
        let p = parts[idx];
        if is_finite(p.value) && p.value > 0.0 {
            valid.push(p);
        }
        idx += 1;
    }
    if valid.len == 0 { return out; }

    // Stable descending sort by `value`.
    var si: i64 = 1;
    while si < valid.len {
        let key = valid[si];
        var sj = si - 1;
        while sj >= 0 && valid[sj].value < key.value {
            valid[sj + 1] = valid[sj];
            sj -= 1;
        }
        valid[sj + 1] = key;
        si += 1;
    }

    let lim = max(1, min(15, limit));
    var folded: MeteringBreakdownPart[..16] = [];
    if valid.len > lim + 1 {
        var fi: i64 = 0;
        while fi < lim {
            folded.push(valid[fi]);
            fi += 1;
        }
        var rest_sum: f64 = 0.0;
        while fi < valid.len {
            rest_sum += valid[fi].value;
            fi += 1;
        }
        if rest_sum > 0.0 {
            folded.push(MeteringBreakdownPart {
                label: buf32(other_label),
                value: rest_sum,
                logo: [],
                has_logo: false,
            });
        }
    } else {
        var fi: i64 = 0;
        while fi < valid.len {
            folded.push(valid[fi]);
            fi += 1;
        }
    }

    var total: f64 = 0.0;
    var ti: i64 = 0;
    while ti < folded.len {
        total += folded[ti].value;
        ti += 1;
    }
    if total <= 0.000000001 { return out; }

    var floors: u32[16] = [0; 16];
    var rem_val: f64[16] = [0.0; 16];
    var rem_idx: i64[16] = [0; 16];
    var sum_floors: u32 = 0;
    var ri: i64 = 0;
    while ri < folded.len {
        let exact = (folded[ri].value / total) * 100.0;
        let fl = floor(exact) as u32;
        floors[ri] = fl;
        sum_floors += fl;
        rem_val[ri] = exact - fl;
        rem_idx[ri] = ri;
        ri += 1;
    }

    // Stable descending sort of remainder indices by fractional remainder.
    var rk: i64 = 1;
    while rk < folded.len {
        let rv = rem_val[rk];
        let rj_idx = rem_idx[rk];
        var rm_j = rk - 1;
        while rm_j >= 0 && rem_val[rm_j] < rv {
            rem_val[rm_j + 1] = rem_val[rm_j];
            rem_idx[rm_j + 1] = rem_idx[rm_j];
            rm_j -= 1;
        }
        rem_val[rm_j + 1] = rv;
        rem_idx[rm_j + 1] = rj_idx;
        rk += 1;
    }

    let deficit: i64 = if sum_floors < 100 { 100 - sum_floors } else { 0 };
    let take_n = min(deficit, folded.len);
    var di: i64 = 0;
    while di < take_n {
        let target_slot = rem_idx[di];
        floors[target_slot] += 1;
        di += 1;
    }

    var oi: i64 = 0;
    while oi < folded.len {
        let item = folded[oi];
        out.push(MeteringPercentage {
            label: item.label,
            logo: item.logo,
            has_logo: item.has_logo,
            pct: floors[oi],
        });
        oi += 1;
    }
    out
}

fn format_axis_short(val: f64) -> u8[..24] {
    if !is_finite(val) || val <= 0.0 { return buf24("0"); }
    if val >= 1000000.0 {
        let m = val / 1000000.0;
        let rounded = floor(m + 0.5);
        if abs(m - rounded) < 0.05 {
            return buf24(str(rounded as i64, "M"));
        }
        let tenths = floor(m * 10.0 + 0.5) as i64;
        return buf24(str(tenths / 10, ".", tenths % 10, "M"));
    }
    if val >= 1000.0 {
        let k = val / 1000.0;
        let rounded = floor(k + 0.5);
        if abs(k - rounded) < 0.05 {
            return buf24(str(rounded as i64, "k"));
        }
        let tenths = floor(k * 10.0 + 0.5) as i64;
        return buf24(str(tenths / 10, ".", tenths % 10, "k"));
    }
    buf24(str(floor(val + 0.5) as i64))
}

fn nice_metering_ceiling(max_val: f64) -> f64 {
    if !is_finite(max_val) || max_val <= 0.0 { return 4500.0; }
    // Choose a ceiling cleanly divisible by 3 for the 3-interval (4-tick) dashed grid.
    let exp = pow(10.0, floor(log10(max_val)));
    let norm = max_val / exp;
    let mult: f64 = if norm <= 1.5 {
        1.5
    } else if norm <= 3.0 {
        3.0
    } else if norm <= 4.5 {
        4.5
    } else if norm <= 6.0 {
        6.0
    } else if norm <= 9.0 {
        9.0
    } else {
        12.0
    };
    mult * exp
}

fn sample_color_ramp(stops: const kgpui::Hsla[:], t: f32) -> kgpui::Hsla {
    if stops.len == 0 { return kui_ui::rgb(0x8aa8ff); }
    if stops.len == 1 { return stops[0]; }
    let pos = kui_ui::clamp01(t) * (stops.len - 1);
    let i0 = min(stops.len - 1, floor(pos) as i64);
    let i1 = min(stops.len - 1, i0 + 1);
    kui::pro_mix_color(stops[i0], stops[i1], pos - i0)
}

// Proximity curve (`0.0..=1.0`) giving macOS Dock / audio-meter smooth brightness & lift across adjacent bars.
fn dock_proximity(distance_slots: f32) -> f32 {
    let ad = if distance_slots < 0.0 { -distance_slots } else { distance_slots };
    let t = kui_ui::clamp01(1.0 - ad / 2.65);
    t * t * (3.0 - 2.0 * t)
}

fn format_fixed_f64(value: f64, decimals: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe = if is_finite(value) { value } else { 0.0 };
    let neg = safe < -0.000000001;
    let mag = if safe < 0.0 { -safe } else { safe };
    let dec = max(0, min(6, decimals));
    var scale: i64 = 1;
    var di: i64 = 0;
    while di < dec {
        scale *= 10;
        di += 1;
    }
    let scaled = floor(mag * scale + 0.5) as i64;
    let whole = scaled / scale;
    let frac = scaled % scale;
    if neg && scaled > 0 { out.push('-'); }
    let whole_s = str(whole);
    out.append(whole_s);
    if dec > 0 {
        out.push('.');
        var fdigits: u8[8] = ['0'; 8];
        var tmp = frac;
        var fi: i64 = 0;
        while fi < dec {
            fdigits[fi] = ('0' + (tmp % 10)) as u8;
            tmp /= 10;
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

// --- MeteringChart Component Struct & Public API ---

struct MeteringChart {
    initialized: bool = false,
    id_str: u8[..48] = [],
    title: u8[..64] = [],
    data: MeteringDay[..40] = [],
    totals: MeteringTotal[..8] = [],
    period: u8[..48] = [],
    has_period: bool = true,
    live: bool = true,
    badge: u8[..48] = [],
    has_badge: bool = false,
    colors: kgpui::Hsla[..16] = [],
    accent: kgpui::Hsla = kgpui::Hsla { .. },
    height: f32 = 168.0,
    breakdown_limit: i64 = 4,
    other_label: u8[..32] = [],
    empty_text: u8[..96] = [],
    has_empty_text: bool = false,

    hovered_day: i64 = -1,
    pinned_day: i64 = -1,
    pointer_slot: f32 = 0.0,
    has_pointer_slot: bool = false,
    was_plot_hovered: bool = false,

    hover_slides: kui_ui::Slide[..40] = [],
    spotlight_mix: kui_ui::Slide = kui_ui::Slide {},
    tooltip_x: kui_ui::Slide = kui_ui::Slide {},
    tooltip_presence: kui_ui::Slide = kui_ui::Slide {},
    tooltip_ready: bool = false,

    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    started_init: bool = false,

    event_log: MeteringChartEvent[..16] = [],
}

fn push_event(c: MeteringChart&, ev: MeteringChartEvent) {
    if c.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < c.event_log.len {
            c.event_log[idx] = c.event_log[idx + 1];
            idx += 1;
        }
        c.event_log.resize(MAX_EVENTS - 1);
    }
    c.event_log.push(ev);
}

fn init_metering_chart(c: MeteringChart&, id: const u8[:] = "metering-chart") {
    c.initialized = true;
    c.id_str = buf48(if id.len > 0 { id } else { "metering-chart" });
    c.title = buf64("API calls");

    let daily_counts: f64[21] = [
        1870.0, 2290.0, 2860.0, 2410.0, 3120.0, 1640.0, 1490.0,
        2980.0, 3340.0, 3680.0, 3420.0, 3890.0, 2150.0, 1920.0,
        3510.0, 3960.0, 4180.0, 3740.0, 4090.0, 2680.0, 3240.0,
    ];
    c.data.resize(0);
    c.hover_slides.resize(0);
    var idx: i64 = 0;
    while idx < 21 {
        let val = daily_counts[idx];
        let di_f = idx as f64;
        let w0 = 0.32 + 0.06 * sin(di_f * 0.7);
        let w1 = 0.27 + 0.04 * cos(di_f * 1.1);
        let w2 = 0.15 + 0.03 * sin(di_f * 0.5);
        let w3: f64 = 0.10;
        let w4: f64 = 0.08;
        let w5 = max(0.05, 1.0 - (w0 + w1 + w2 + w3 + w4));

        var day = if idx + 1 == 21 {
            day_new("Today", val)
        } else {
            day_new(str("Sep ", idx + 1), val)
        };
        day.breakdown.push(breakdown_part_new("GitHub", val * w0).with_logo("github"));
        day.breakdown.push(breakdown_part_new("Slack", val * w1).with_logo("slack"));
        day.breakdown.push(breakdown_part_new("Notion", val * w2).with_logo("notion"));
        day.breakdown.push(breakdown_part_new("Figma", val * w3).with_logo("figma"));
        day.breakdown.push(breakdown_part_new("Stripe", val * w4).with_logo("stripe"));
        day.breakdown.push(breakdown_part_new("Drive", val * w5).with_logo("drive"));
        c.data.push(day);
        c.hover_slides.push(kui_ui::slide_snappy(0.0));
        idx += 1;
    }

    c.totals.resize(0);
    c.totals.push(total_new("vol", "Total volume", 52.05).with_format(1.0, 2, "$", "k"));
    c.totals.push(total_new("evt", "Total events", 62.46).with_format(1.0, 1, "", "k"));

    c.period = buf48("Sep 1 – Sep 21");
    c.has_period = true;
    c.live = true;
    c.badge = [];
    c.has_badge = false;

    c.colors.resize(0);
    c.colors.push(kui_ui::rgb(0x78b7ff));
    c.colors.push(kui_ui::rgb(0x9da8ff));
    c.colors.push(kui_ui::rgb(0xc19bff));
    c.colors.push(kui_ui::rgb(0xdc94ef));
    c.accent = kui_ui::rgb(0x5e5cff);

    c.height = 168.0;
    c.breakdown_limit = 4;
    c.other_label = buf32("Other");
    c.empty_text = [];
    c.has_empty_text = false;

    c.hovered_day = -1;
    c.pinned_day = -1;
    c.pointer_slot = 0.0;
    c.has_pointer_slot = false;
    c.was_plot_hovered = false;

    c.spotlight_mix = kui_ui::slide_snappy(0.0);
    c.tooltip_x = kui_ui::slide_snappy(0.0);
    c.tooltip_presence = kui_ui::slide_snappy(0.0);
    c.tooltip_ready = false;

    c.loading = false;
    c.empty = false;
    c.started_at = kui_ui::now_secs();
    c.started_init = true;
    c.event_log.resize(0);
}

// Create a `MeteringChart` preloaded with 21 days (`Sep 1 – Sep 21`) of live `"API calls"` metering data.
fn new(id: const u8[:] = "metering-chart") -> MeteringChart {
    var c = MeteringChart {};
    init_metering_chart(c, id);
    c
}

fn with_title(c: MeteringChart, title: const u8[:]) -> MeteringChart {
    var out = c;
    out.title = buf64(title);
    out
}

fn with_data(c: MeteringChart, data: const MeteringDay[:]) -> MeteringChart {
    var out = c;
    out.data.resize(0);
    out.hover_slides.resize(0);
    let cnt = min(data.len, MAX_DAYS);
    var idx: i64 = 0;
    while idx < cnt {
        out.data.push(data[idx]);
        out.hover_slides.push(kui_ui::slide_snappy(0.0));
        idx += 1;
    }
    out.hovered_day = -1;
    out.pinned_day = -1;
    out.pointer_slot = 0.0;
    out.has_pointer_slot = false;
    out.was_plot_hovered = false;
    out.tooltip_ready = false;
    out
}

fn with_totals(c: MeteringChart, totals: const MeteringTotal[:]) -> MeteringChart {
    var out = c;
    out.totals.resize(0);
    let cnt = min(totals.len, MAX_TOTALS);
    var idx: i64 = 0;
    while idx < cnt {
        out.totals.push(totals[idx]);
        idx += 1;
    }
    out
}

fn with_period(c: MeteringChart, period: const u8[:]) -> MeteringChart {
    var out = c;
    out.period = buf48(period);
    out.has_period = out.period.len > 0;
    out
}

fn with_live(c: MeteringChart, live: bool) -> MeteringChart {
    var out = c;
    out.live = live;
    out
}

fn with_badge(c: MeteringChart, badge: const u8[:]) -> MeteringChart {
    var out = c;
    out.badge = buf48(badge);
    out.has_badge = out.badge.len > 0;
    out
}

fn with_colors(c: MeteringChart, colors: const kgpui::Hsla[:]) -> MeteringChart {
    var out = c;
    if colors.len > 0 {
        out.colors.resize(0);
        let cnt = min(colors.len, MAX_COLORS);
        var idx: i64 = 0;
        while idx < cnt {
            out.colors.push(colors[idx]);
            idx += 1;
        }
    }
    out
}

fn with_accent(c: MeteringChart, accent: kgpui::Hsla) -> MeteringChart {
    var out = c;
    out.accent = accent;
    out
}

fn with_height(c: MeteringChart, height: f32) -> MeteringChart {
    var out = c;
    out.height = kui_ui::clampf(height, 96.0, 320.0);
    out
}

fn with_breakdown_limit(c: MeteringChart, limit: i64) -> MeteringChart {
    var out = c;
    out.breakdown_limit = max(1, limit);
    out
}

fn with_other_label(c: MeteringChart, label: const u8[:]) -> MeteringChart {
    var out = c;
    out.other_label = buf32(label);
    out
}

fn with_empty_text(c: MeteringChart, text: const u8[:]) -> MeteringChart {
    var out = c;
    out.empty_text = buf96(text);
    out.has_empty_text = true;
    out
}

fn with_loading(c: MeteringChart, loading: bool) -> MeteringChart {
    var out = c;
    out.loading = loading;
    out
}

fn with_empty(c: MeteringChart, empty: bool) -> MeteringChart {
    var out = c;
    out.empty = empty;
    out
}

// Return the currently inspected day index (hovered or pinned) and whether one is active.
fn active_day(c: const MeteringChart&) -> i64, bool {
    if c.hovered_day >= 0 && c.hovered_day < c.data.len {
        return c.hovered_day, true;
    }
    if c.pinned_day >= 0 && c.pinned_day < c.data.len {
        return c.pinned_day, true;
    }
    return -1, false;
}

fn toggle_pin_day(c: MeteringChart&, day_idx: i64) {
    if day_idx < 0 || day_idx >= c.data.len { return; }
    if c.pinned_day == day_idx {
        c.pinned_day = -1;
    } else {
        c.pinned_day = day_idx;
    }
    let ad, has_ad = c.active_day();
    push_event(c, MeteringChartEvent.HoverDayChanged { has_day: has_ad, day: ad });
}

// Increment Today's live bar, Today's GitHub breakdown part, and rolling totals smoothly.
fn record_live_burst(c: MeteringChart&, add_calls: f64) {
    if c.data.len == 0 { return; }
    let last_idx = c.data.len - 1;
    let add = if is_finite(add_calls) && add_calls > 0.0 { add_calls } else { 0.0 };
    let cur = if c.data[last_idx].has_value { c.data[last_idx].value } else { 0.0 };
    let next = min(999999.0, cur + add);
    c.data[last_idx].value = next;
    c.data[last_idx].has_value = true;
    if c.data[last_idx].breakdown.len > 0 {
        c.data[last_idx].breakdown[0].value += add;
    }
    if c.totals.len > 0 {
        c.totals[0].value += add * 0.00084;
    }
    if c.totals.len > 1 {
        c.totals[1].value += add / 1000.0;
    }
    push_event(c, MeteringChartEvent.LiveIncremented { day_index: last_idx, value: next });
}

fn events(c: const MeteringChart&) -> const MeteringChartEvent[:] {
    c.event_log
}

fn take_events(c: MeteringChart&) -> MeteringChartEvent[..16] {
    var out: MeteringChartEvent[..16] = [];
    var idx: i64 = 0;
    while idx < c.event_log.len {
        out.push(c.event_log[idx]);
        idx += 1;
    }
    c.event_log.resize(0);
    out
}

// --- Shared Visual, Motion & Logo Helpers ---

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

    let inner = kui_ui::div(ui).relative().top(dy).flex_row().items_center().child(content);
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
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
    btn
}

fn rolling_number(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    font_size: f32,
    weight: kui_ui::FontWeight,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe_val = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_val);
    let num_s = format_fixed_f64(shown, decimals);
    kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_none()
        .child(
            kui_ui::text_el(ui, str(prefix, num_s, suffix))
                .text_size(font_size)
                .font_weight(weight)
                .text_color(color)
                .whitespace_nowrap()
        )
}

fn render_part_logo(
    ui: kui_ui::Ui&,
    logo: const u8[:],
    has_logo: bool,
    fg: kgpui::Hsla,
) -> kui_ui::El {
    if has_logo && logo.len > 0 {
        let lower = trim_lower_24(logo);
        if bytes_eq(lower, "github") {
            return kui_ui::svg_el(ui, GITHUB_MINI_SVG, 12.0, 24.0, fg);
        }
        if bytes_eq(lower, "notion") {
            return kui_ui::svg_el(ui, NOTION_MINI_SVG, 12.0, 24.0, fg);
        }
        if bytes_eq(lower, "figma") {
            return kui_ui::svg_el(ui, FIGMA_TINY_SVG, 11.0, 24.0, fg);
        }
        let art = kui::pro_app_artwork(lower);
        if art.len > 0 {
            return kui_ui::svg_el(ui, art, 12.0, 24.0, fg);
        }
    }
    kui_ui::div(ui)
        .size(5.0)
        .flex_none()
        .rounded_full()
        .bg(fg.opacity(0.45))
}

// --- Pre-Render Pointer & Keyboard Interaction Updates ---

fn focus_in_chart(ui: const kui_ui::Ui&, base: u64) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return true; }
    fid == base || fid == plot_eid(base) || fid == burst_btn_eid(base) || fid == pin_chip_eid(base)
}

fn process_interactions(c: MeteringChart&, ui: kui_ui::Ui&, base: u64) {
    let burst_id = burst_btn_eid(base);
    let pin_id = pin_chip_eid(base);
    let plot_id = plot_eid(base);
    let n_days = c.data.len;

    if c.live && ui.was_clicked(burst_id) {
        c.record_live_burst(320.0);
        ui.request_animation_frame();
    }

    if c.pinned_day >= 0 && ui.was_clicked(pin_id) {
        c.pinned_day = -1;
        let ad, has_ad = c.active_day();
        push_event(c, MeteringChartEvent.HoverDayChanged { has_day: has_ad, day: ad });
        ui.request_animation_frame();
    }

    // Continuous pointer_slot hover, mouse leave, and bar click-to-pin over measured plot bounds.
    let pb_rect = ui.bounds_of(plot_id);
    let plot_hov = ui.is_hovered(plot_id);
    if plot_hov {
        if (ui.has_mouse_move() || !c.was_plot_hovered) && n_days > 0 && pb_rect.size.width > 1.0 {
            let bw = max(1.0, pb_rect.size.width);
            let rel_x = kui_ui::clampf(ui.mouse_pos.x - pb_rect.origin.x, 0.0, bw - 0.01);
            let slot_f = kui_ui::clampf((rel_x / bw) * n_days - 0.5, 0.0, n_days - 1);
            let raw_idx = floor((rel_x / bw) * n_days) as i64;
            let idx = min(n_days - 1, max(0, raw_idx));
            let slot_shifted = !c.has_pointer_slot || abs(c.pointer_slot - slot_f) > 0.03;
            c.pointer_slot = slot_f;
            c.has_pointer_slot = true;
            if c.hovered_day != idx {
                c.hovered_day = idx;
                push_event(c, MeteringChartEvent.HoverDayChanged { has_day: true, day: idx });
                ui.request_animation_frame();
            } else if slot_shifted {
                ui.request_animation_frame();
            }
        }
        c.was_plot_hovered = true;
    } else if c.was_plot_hovered {
        c.was_plot_hovered = false;
        if c.hovered_day >= 0 || c.has_pointer_slot {
            c.hovered_day = -1;
            c.has_pointer_slot = false;
            let ad, has_ad = c.active_day();
            push_event(c, MeteringChartEvent.HoverDayChanged { has_day: has_ad, day: ad });
            ui.request_animation_frame();
        }
    }

    if ui.was_clicked(plot_id) && n_days > 0 {
        var target_idx: i64 = -1;
        if pb_rect.size.width > 1.0 {
            let bw = max(1.0, pb_rect.size.width);
            let rel_x = kui_ui::clampf(ui.mouse_pos.x - pb_rect.origin.x, 0.0, bw - 0.01);
            let raw_idx = floor((rel_x / bw) * n_days) as i64;
            target_idx = min(n_days - 1, max(0, raw_idx));
        } else if c.hovered_day >= 0 {
            target_idx = c.hovered_day;
        }
        if target_idx >= 0 {
            c.toggle_pin_day(target_idx);
            ui.request_animation_frame();
        }
    }

    // Native & Web keyboard navigation (Left / Right / Home / End / Return / Space / Escape).
    if n_days > 0 && focus_in_chart(ui, base) {
        let fid = ui.focused_eid;
        let on_action_btn = fid == burst_id || fid == pin_id;
        let max_i = n_days - 1;
        var ev_i: i64 = 0;
        while ev_i < ui.events.len {
            let ev = ui.events[ev_i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let kname = ui.event_key_name(ev);
                if kname == "Left" {
                    let cur, has_cur = c.active_day();
                    let next = if has_cur { max(0, cur - 1) } else { max_i };
                    c.hovered_day = next;
                    c.pointer_slot = next;
                    c.has_pointer_slot = true;
                    push_event(c, MeteringChartEvent.HoverDayChanged { has_day: true, day: next });
                    ui.request_animation_frame();
                } else if kname == "Right" {
                    let cur, has_cur = c.active_day();
                    let next = if has_cur { min(max_i, cur + 1) } else { 0 };
                    c.hovered_day = next;
                    c.pointer_slot = next;
                    c.has_pointer_slot = true;
                    push_event(c, MeteringChartEvent.HoverDayChanged { has_day: true, day: next });
                    ui.request_animation_frame();
                } else if kname == "Home" {
                    c.hovered_day = 0;
                    c.pointer_slot = 0.0;
                    c.has_pointer_slot = true;
                    push_event(c, MeteringChartEvent.HoverDayChanged { has_day: true, day: 0 });
                    ui.request_animation_frame();
                } else if kname == "End" {
                    c.hovered_day = max_i;
                    c.pointer_slot = max_i;
                    c.has_pointer_slot = true;
                    push_event(c, MeteringChartEvent.HoverDayChanged { has_day: true, day: max_i });
                    ui.request_animation_frame();
                } else if !on_action_btn && (kname == "Return" || kname == "Enter" || kname == "Space" || kname == " ") {
                    let cur, has_cur = c.active_day();
                    if has_cur {
                        c.toggle_pin_day(cur);
                        ui.request_animation_frame();
                    }
                } else if kname == "Escape" {
                    if c.hovered_day >= 0 || c.pinned_day >= 0 || c.has_pointer_slot {
                        c.hovered_day = -1;
                        c.pinned_day = -1;
                        c.has_pointer_slot = false;
                        push_event(c, MeteringChartEvent.HoverDayChanged { has_day: false, day: -1 });
                        ui.request_animation_frame();
                    }
                }
            }
            ev_i += 1;
        }
    }
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    plot_h: f32,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    phase: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let pulse: f32 = if rm {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    let bar_bg = p.chip_hover.opacity(pulse);

    kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .busy(true)
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .p(16.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 18.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 14.0, 4.0, phase))
        )
        .child(kui_ui::div(ui).w_full().max_w(240.0).h(18.0).rounded(4.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().max_w(480.0).h(plot_h).rounded(6.0).bg(bar_bg))
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    title: const u8[:],
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(title)
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .child(
            kui_ui::div(ui)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Activity, 18.0, p.muted))
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No usage recorded", "暂无用量记录"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .max_w(320.0)
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Metered API events and daily breakdowns appear here once traffic starts.",
                                    "产生 API 请求流量后，此处将按日展示梯度柱状图与工具占比。",
                                ),
                            )
                                .text_size(13.0)
                                .line_height(19.0)
                                .text_color(p.muted)
                                .text_center()
                        )
                )
        )
}

fn build_totals_row(
    ui: kui_ui::Ui&,
    base: u64,
    totals: const MeteringTotal[:],
    live: bool,
    live_growth: f64,
    has_pinned: bool,
    pinned_ratio: f64,
    pinned_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = align_baseline(
        kui_ui::div(ui)
            .w_full()
            .mt(6.0)
            .flex_row()
            .flex_wrap()
            .gap_x(20.0)
            .gap_y(4.0)
    );
    var ti: i64 = 0;
    while ti < totals.len {
        let tot = totals[ti];
        let live_bump: f64 = if live {
            if ti == 0 { live_growth * 0.00084 } else { live_growth / 1000.0 }
        } else {
            0.0
        };
        let full_scaled = (tot.value + live_bump) / tot.divisor;
        let shown_val = if has_pinned { full_scaled * pinned_ratio } else { full_scaled };
        let shown_lbl = if has_pinned {
            buf64(str(tot.label, " · ", pinned_label))
        } else {
            buf64(tot.label)
        };
        row = row.child(
            align_baseline(kui_ui::div(ui).flex_row().gap(6.0))
                .child(kui::pro_swap_label(ui, tlbl_eid(base, tot.id), shown_lbl, 13.0, p.text, false))
                .child(rolling_number(
                    ui,
                    tot_eid(base, tot.id),
                    shown_val,
                    tot.decimals,
                    tot.prefix,
                    tot.suffix,
                    15.0,
                    kui_ui::FontWeight.Medium,
                    p.ink,
                ))
        );
        ti += 1;
    }
    row
}

fn build_grid_canvas(
    ui: kui_ui::Ui&,
    plot_w: f32,
    plot_h: f32,
    grid_c: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};
    if plot_w > 4.0 && plot_h > 4.0 {
        var step: i64 = 0;
        while step <= 3 {
            let y_raw = plot_h * (step / 3.0);
            let gy = kui_ui::clampf(y_raw, 0.5, max(0.5, plot_h - 0.5));
            var dx: f32 = 0.0;
            while dx < plot_w {
                let seg_end = min(plot_w, dx + 3.5);
                if seg_end > dx + 0.1 {
                    pb.reset();
                    pb.move_to(kui_ui::point(dx, gy));
                    pb.line_to(kui_ui::point(seg_end, gy));
                    pb.stroke_into(dl, 1.0, grid_c, false);
                }
                dx += 7.0;
            }
            step += 1;
        }
    }
    kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

fn append_plot_bars(
    box_in: kui_ui::El,
    ui: kui_ui::Ui&,
    plot_w: f32,
    plot_h: f32,
    bar_heights: const f32[:],
    bar_colors: const kgpui::Hsla[:],
    bar_hovs: const f32[:],
    has_values: bool,
    live: bool,
    dark: bool,
    spot_mix: f32,
    pinned_day: i64,
    sheen_pos: f32,
) -> kui_ui::El {
    var box_el = box_in;
    if !has_values || bar_heights.len == 0 || plot_w <= 4.0 || plot_h <= 4.0 {
        return box_el;
    }
    let n = bar_heights.len;
    let slot_w = plot_w / n;
    let base_bar_w = kui_ui::clampf(slot_w * 0.62, 2.5, 11.0);
    let fade_bottom: f32 = if dark { 0.30 } else { 0.42 };
    let dim_floor: f32 = if dark { 0.66 } else { 0.58 };
    let grad_angle = (PI as f32) * 0.5;

    var idx: i64 = 0;
    while idx < n {
        let ratio = bar_heights[idx];
        if ratio > 0.002 {
            let is_live = live && idx + 1 == n;
            let hov = bar_hovs[idx];
            let is_pin = pinned_day == idx;
            let boost: f32 = if is_pin { max(hov, 0.85) } else { hov };
            let alpha_mul = kui_ui::clampf(1.0 - spot_mix * dim_floor * (1.0 - boost), 0.30, 1.0);

            let bar_w = min(max(slot_w - 1.5, base_bar_w), base_bar_w * (1.0 + 0.14 * boost));
            let h_px = kui_ui::clampf(plot_h * ratio * (1.0 + 0.035 * boost), 3.0, plot_h);
            let cx_x = (idx + 0.5) * slot_w;
            let x0 = cx_x - bar_w * 0.5;
            let y0 = plot_h - h_px;
            let rf = min(3.5, min(bar_w * 0.5, h_px * 0.5));

            let bar_c = kui::pro_mix_color(
                bar_colors[idx],
                kui_ui::rgb(0xffffff),
                (if dark { 0.22 } else { 0.14 }) * boost,
            );
            let bot_alpha: f32 = if is_live {
                0.58 + 0.20 * boost
            } else {
                fade_bottom + 0.24 * boost
            };
            let top_col = bar_c.opacity(alpha_mul);
            let bot_col = bar_c.opacity(min(1.0, bot_alpha * alpha_mul));

            box_el = box_el.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(x0)
                    .top(y0)
                    .w(bar_w)
                    .h(h_px)
                    .rounded_tl(rf)
                    .rounded_tr(rf)
                    .bg_gradient(top_col, bot_col, grad_angle)
            );

            if is_pin {
                box_el = box_el.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(cx_x - 2.2)
                        .top(plot_h + 2.5)
                        .size(4.4)
                        .rounded_full()
                        .bg(bar_c)
                );
            }

            if is_live && sheen_pos >= 0.0 && h_px > 12.0 {
                let band_h = max(8.0, h_px * 0.38);
                let band_y = plot_h - sheen_pos * (h_px - band_h) - band_h;
                let sy = max(y0, band_y);
                let sh = min(band_h, plot_h - sy);
                if sh > 0.5 {
                    let sheen_a = 0.24 * alpha_mul * kui_ui::clamp01(1.0 - abs(sheen_pos - 0.5) * 1.6);
                    box_el = box_el.child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(x0)
                            .top(sy)
                            .w(bar_w)
                            .h(sh)
                            .rounded(rf)
                            .bg(kgpui::hsla(0.0, 0.0, 1.0, sheen_a))
                    );
                }
            }
        }
        idx += 1;
    }
    box_el
}

fn build_tooltip_part_rows(
    ui: kui_ui::Ui&,
    base: u64,
    parts: const MeteringPercentage[:],
    bar_tint: kgpui::Hsla,
    chip_fg: kgpui::Hsla,
    chip_line: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    var rows = kui_ui::div(ui)
        .w_full()
        .mt(6.0)
        .pt(6.0)
        .border_t_1()
        .border_color(chip_line)
        .flex_col()
        .gap(4.0);
    var pi: i64 = 0;
    while pi < parts.len {
        let part = parts[pi];
        let target_frac = kui_ui::clamp01(part.pct / 100.0);
        let anim_pct = kui_ui::clamp01(
            kui::pro_spring_f32(ui, tip_bar_eid(base, pi), target_frac, 0.22, rm)
        );
        rows = rows.child(
            kui_ui::div(ui)
                .w_full()
                .h(16.0)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .size(14.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_part_logo(ui, part.logo, part.has_logo, chip_fg))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .opacity(0.76)
                        .truncate()
                        .child(
                            kui_ui::text_el(ui, part.label)
                                .text_size(11.0)
                                .text_color(chip_fg)
                                .truncate()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w(36.0)
                        .h(4.0)
                        .flex_none()
                        .rounded(2.0)
                        .bg(chip_line)
                        .overflow_hidden()
                        .child(
                            kui_ui::div(ui)
                                .h_full()
                                .w_pct(anim_pct)
                                .rounded(2.0)
                                .bg(bar_tint)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w(28.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(rolling_number(
                            ui,
                            tip_pct_eid(base, pi),
                            part.pct as f64,
                            0,
                            "",
                            "%",
                            11.0,
                            kui_ui::FontWeight.Medium,
                            chip_fg,
                        ))
                )
        );
        pi += 1;
    }
    rows
}

fn build_x_ticks(
    ui: kui_ui::Ui&,
    data: const MeteringDay[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .mt(8.0)
        .h(16.0)
        .flex_row()
        .items_center()
        .justify_between();
    let n_days = data.len;
    if n_days >= 4 {
        let idxs: i64[4] = [n_days / 5, (n_days * 2) / 4, (n_days * 4) / 5, n_days - 1];
        var ti: i64 = 0;
        while ti < 4 {
            let ix = idxs[ti];
            if ix >= 0 && ix < n_days {
                row = row.child(
                    kui_ui::text_el(ui, data[ix].label)
                        .text_size(11.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                );
            }
            ti += 1;
        }
    } else {
        var ti: i64 = 0;
        while ti < n_days {
            row = row.child(
                kui_ui::text_el(ui, data[ti].label)
                    .text_size(11.0)
                    .line_height(16.0)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            );
            ti += 1;
        }
    }
    row
}

// --- Main Render ---

fn render(c: MeteringChart&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !c.initialized {
        init_metering_chart(c, if c.id_str.len > 0 { c.id_str } else { "metering-chart" });
    }
    if !c.started_init {
        c.started_at = kui_ui::now_secs();
        c.started_init = true;
    }

    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(if c.id_str.len > 0 { c.id_str } else { "metering-chart" });
    let elapsed: f32 = max(0.0, (kui_ui::now_secs() - c.started_at) as f32);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let grid_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.46, 0.25) };

    // 1. Loading skeleton state
    if c.loading {
        let phase: f32 = if rm {
            0.25
        } else {
            ui.request_animation_frame();
            let cyc = elapsed / 1.4;
            cyc - floor(cyc)
        };
        return build_loading_card(ui, base, c.height, card_bg, card_border, phase, p, rm);
    }

    // 2. Empty card state
    if c.empty {
        return build_empty_card(ui, base, c.title, card_bg, card_border, p);
    }

    // 3. Pre-render interaction & keyboard processing (same-frame updates)
    process_interactions(c, ui, base);

    if (c.live || elapsed < 0.95) && !rm {
        ui.request_animation_frame();
    }

    // 4. Live growth drift, pulsing badge wave, and traveling sheen on Today's bar
    let live_growth: f64 = if c.live && !rm {
        min(420.0, (elapsed as f64) * 22.0)
    } else {
        0.0
    };
    let pulse_wave: f32 = if c.live && !rm {
        0.5 + 0.5 * sin(elapsed * 2.6)
    } else {
        1.0
    };
    let sheen_pos: f32 = if c.live && !rm {
        let fr = (elapsed / 2.4) - floor(elapsed / 2.4);
        kui_ui::clamp01(fr * 1.6 - 0.3)
    } else {
        -1.0
    };

    // 5. Effective daily sums, max, dynamic ceiling spring
    let n_days = c.data.len;
    var all_days_sum: f64 = 0.0;
    var max_val: f64 = 0.0;
    var di: i64 = 0;
    while di < n_days {
        if c.data[di].has_value {
            let eff = if c.live && di + 1 == n_days {
                c.data[di].value + live_growth
            } else {
                c.data[di].value
            };
            all_days_sum += eff;
            if eff > max_val { max_val = eff; }
        }
        di += 1;
    }
    let has_values = n_days > 0 && max_val > 0.0;
    let ceiling = nice_metering_ceiling(max_val);
    let anim_ceil: f64 = max(1.0, kui::pro_spring_f32(ui, ceil_eid(base), ceiling as f32, 0.36, rm) as f64);

    // 6. Sync per-bar `Slide::snappy` proximity slides & spotlight_mix
    while c.hover_slides.len < n_days {
        c.hover_slides.push(kui_ui::slide_snappy(0.0));
    }
    if c.hover_slides.len > n_days {
        c.hover_slides.resize(n_days);
    }

    let hovered_idx, has_hovered = c.active_day();
    let has_focus_slot = c.has_pointer_slot || has_hovered;
    let focus_slot: f32 = if c.has_pointer_slot {
        c.pointer_slot
    } else if has_hovered {
        hovered_idx
    } else {
        0.0
    };
    c.spotlight_mix.set(if has_focus_slot { 1.0 } else { 0.0 }, rm);
    let sm_val, sm_act = c.spotlight_mix.value(rm);
    if sm_act { ui.request_animation_frame(); }
    let spot_mix = kui_ui::clamp01(sm_val);

    var bar_heights: f32[..40] = [];
    var bar_colors: kgpui::Hsla[..40] = [];
    var bar_hovs: f32[..40] = [];
    di = 0;
    while di < n_days {
        let is_live_bar = c.live && di + 1 == n_days;
        let eff_val: f64 = if c.data[di].has_value {
            if is_live_bar { c.data[di].value + live_growth } else { c.data[di].value }
        } else {
            0.0
        };
        let target_ratio: f32 = if c.data[di].has_value {
            kui_ui::clampf((eff_val / anim_ceil) as f32, 0.02, 1.0)
        } else {
            0.0
        };
        let spring_r = kui::pro_spring_f32(ui, bar_eid(base, di), target_ratio, 0.38, rm);
        let wave_reveal: f32 = if rm {
            1.0
        } else {
            let delay = ((di as f32) / max(1, n_days)) * 0.28;
            kui::pro_ease(kui_ui::clamp01((elapsed - delay) / 0.52))
        };
        bar_heights.push(spring_r * wave_reveal);

        let target_hov: f32 = if has_focus_slot {
            dock_proximity(di - focus_slot)
        } else {
            0.0
        };
        c.hover_slides[di].set(target_hov, rm);
        let hov_v, hov_act = c.hover_slides[di].value(rm);
        if hov_act { ui.request_animation_frame(); }
        bar_hovs.push(kui_ui::clamp01(hov_v));

        let bar_col = if is_live_bar {
            if dark { kui_ui::rgb(0x7472ff) } else { c.accent }
        } else {
            let ramp_t: f32 = if n_days <= 2 {
                0.0
            } else {
                (di as f32) / max(1, n_days - 2)
            };
            let base_c = sample_color_ramp(c.colors, ramp_t);
            if dark {
                kui::pro_mix_color(base_c, kui_ui::rgb(0x8c7aff), 0.24)
            } else {
                base_c
            }
        };
        bar_colors.push(bar_col);
        di += 1;
    }

    // 7. Header left: Title + static pink/magenta Real-time (or custom) badge
    var hdr_left = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(10.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, c.title)
                .text_size(15.0)
                .line_height(24.0)
                .font_medium()
                .text_color(p.strong)
                .truncate()
        );

    let show_badge = c.has_badge || c.live;
    if show_badge {
        let badge_txt = if c.has_badge {
            buf48(c.badge)
        } else {
            buf48(kui::tr(ui, "Real-time", "实时计量"))
        };
        let bbg = if dark {
            kgpui::hsla(327.0 / 360.0, 0.84, 0.60, 0.18)
        } else {
            kgpui::hsla(327.0 / 360.0, 0.84, 0.59, 0.10)
        };
        let bfg = if dark { kui_ui::rgb(0xf472b6) } else { kui_ui::rgb(0xe0338f) };
        hdr_left = hdr_left.child(
            kui_ui::div(ui)
                .flex_none()
                .h(20.0)
                .px_pad(7.0)
                .rounded(5.0)
                .bg(bbg)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .size(9.0)
                        .flex_none()
                        .rounded_full()
                        .bg(bfg.opacity(0.22))
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(
                            kui_ui::div(ui)
                                .size(4.5)
                                .rounded_full()
                                .bg(bfg.opacity(0.55 + 0.45 * pulse_wave))
                        )
                )
                .child(
                    kui_ui::text_el(ui, badge_txt)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(bfg)
                        .whitespace_nowrap()
                )
        );
    }

    // 8. Header right: Inspecting / clickable Pinned chip (`pro_swap_label`) + neutral `+320 calls` button
    var hdr_right = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    let is_pinned = c.pinned_day >= 0 && c.pinned_day < n_days;
    let is_hovered_only = !is_pinned && c.hovered_day >= 0 && c.hovered_day < n_days;
    let has_status = is_pinned || is_hovered_only || c.has_period;
    if has_status {
        let status_lbl = if is_pinned {
            buf64(str(kui::tr(ui, "Pinned", "已固定"), " · ", c.data[c.pinned_day].label))
        } else if is_hovered_only {
            buf64(str(kui::tr(ui, "Inspecting", "查看"), " · ", c.data[c.hovered_day].label))
        } else {
            buf64(c.period)
        };
        if is_pinned {
            let chip_content = kui_ui::div(ui)
                .h(22.0)
                .px_pad(7.0)
                .flex_row()
                .items_center()
                .child(kui::pro_swap_label(ui, inspect_lbl_eid(base), status_lbl, 11.5, p.blue, true));
            hdr_right = hdr_right.child(build_tactile_btn(
                ui,
                pin_chip_eid(base),
                kui::tr(ui, "Unpin day inspection", "取消固定日期"),
                5.0,
                p.accent_soft,
                p.accent_soft,
                p.blue.opacity(0.32),
                p.blue.opacity(0.55),
                true,
                chip_content,
                p,
                rm,
            ));
        } else {
            hdr_right = hdr_right.child(
                kui_ui::div(ui)
                    .h(22.0)
                    .flex_row()
                    .items_center()
                    .child(kui::pro_swap_label(ui, inspect_lbl_eid(base), status_lbl, 12.0, p.muted, false))
            );
        }
    }

    if c.live {
        let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.04) };
        let burst_content = kui_ui::div(ui)
            .h(22.0)
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "+320 calls", "+320 次调用"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.text)
                    .whitespace_nowrap()
            );
        hdr_right = hdr_right.child(build_tactile_btn(
            ui,
            burst_btn_eid(base),
            kui::tr(ui, "Simulate live API traffic", "模拟实时 API 流量"),
            5.0,
            kgpui::transparent_black(),
            wash,
            p.line,
            p.line_strong,
            false,
            burst_content,
            p,
            rm,
        ));
    }

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(hdr_left)
        .child(hdr_right);

    // 9. Dynamic rolling Totals row (scales to pinned day's share when pinned)
    var has_pinned_share = false;
    var pinned_ratio: f64 = 0.0;
    var pinned_day_lbl: u8[..24] = [];
    if is_pinned && c.data[c.pinned_day].has_value {
        let is_live_p = c.live && c.pinned_day + 1 == n_days;
        let dv = if is_live_p {
            c.data[c.pinned_day].value + live_growth
        } else {
            c.data[c.pinned_day].value
        };
        pinned_ratio = if all_days_sum > 0.000000001 {
            max(0.0, min(1.0, dv / all_days_sum))
        } else {
            0.0
        };
        pinned_day_lbl = c.data[c.pinned_day].label;
        has_pinned_share = true;
    }
    let totals_snap = c.totals;
    let totals_row = build_totals_row(
        ui,
        base,
        totals_snap,
        c.live,
        live_growth,
        has_pinned_share,
        pinned_ratio,
        pinned_day_lbl,
        p,
    );

    // 10. Plot geometry, gliding tooltip state, gridlines & vertical gradient bars
    let plot_id = plot_eid(base);
    let measured_w = ui.bounds_of(plot_id).size.width;
    let plot_w: f32 = if measured_w > 4.0 {
        measured_w
    } else {
        ui.request_animation_frame();
        kui_ui::clampf(ui.viewport_w - 104.0, 140.0, 448.0)
    };
    let plot_h = c.height;

    let show_tip = has_hovered && hovered_idx >= 0 && hovered_idx < n_days && c.data[hovered_idx].has_value;
    let tip_card_w: f32 = min(212.0, max(140.0, plot_w - 8.0));
    if show_tip {
        let parts_empty = c.data[hovered_idx].breakdown.len == 0;
        let slot_cx = ((hovered_idx + 0.5) / max(1, n_days)) * plot_w;
        let target_left: f32 = if parts_empty {
            let chip_w: f32 = 112.0;
            kui_ui::clampf(slot_cx - chip_w * 0.5, 0.0, max(0.0, plot_w - chip_w))
        } else {
            let flip_left = slot_cx > plot_w * 0.52;
            if flip_left {
                max(0.0, slot_cx - tip_card_w - 14.0)
            } else {
                min(max(0.0, plot_w - tip_card_w), slot_cx + 14.0)
            }
        };
        if !c.tooltip_ready {
            c.tooltip_x.reset(target_left);
            c.tooltip_ready = true;
        } else {
            c.tooltip_x.set(target_left, rm);
        }
        c.tooltip_presence.set(1.0, rm);
    } else {
        c.tooltip_presence.set(0.0, rm);
        let cur_tp, _ = c.tooltip_presence.value(rm);
        if cur_tp < 0.04 { c.tooltip_ready = false; }
    }
    let gliding_left_px, tx_act = c.tooltip_x.value(rm);
    let tp_val, tp_act = c.tooltip_presence.value(rm);
    if tx_act || tp_act { ui.request_animation_frame(); }
    let tip_alpha = kui_ui::clamp01(tp_val);

    var plot_box = kui_ui::div(ui)
        .id_u64(plot_id)
        .w_full()
        .flex_none()
        .h(plot_h)
        .relative()
        .cursor(if has_values { kgpui::CursorStyle.PointingHand } else { kgpui::CursorStyle.Arrow })
        .child(build_grid_canvas(ui, plot_w, plot_h, grid_c));

    plot_box = append_plot_bars(
        plot_box,
        ui,
        plot_w,
        plot_h,
        bar_heights,
        bar_colors,
        bar_hovs,
        has_values,
        c.live,
        dark,
        spot_mix,
        c.pinned_day,
        sheen_pos,
    );

    // "No usage yet" overlay when all daily slots are empty or zero
    if !has_values {
        let empty_msg = if c.has_empty_text {
            buf96(c.empty_text)
        } else {
            buf96(kui::tr(ui, "No usage yet", "暂无用量"))
        };
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::div(ui)
                        .px_pad(10.0)
                        .py_pad(2.0)
                        .rounded(4.0)
                        .bg(card_bg)
                        .child(
                            kui_ui::text_el(ui, empty_msg)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                )
        );
    }

    // Floating inverted-contrast tooltip (compact single-line chip or 212px breakdown card)
    if show_tip {
        let day = c.data[hovered_idx];
        let is_live_day = c.live && hovered_idx + 1 == n_days;
        let tip_val = if is_live_day { day.value + live_growth } else { day.value };
        let chip_bg = if dark {
            kgpui::hsla(0.0, 0.0, 1.0, 0.94)
        } else {
            kgpui::hsla(240.0 / 360.0, 0.06, 0.08, 0.93)
        };
        let chip_fg = if dark { kui_ui::rgb(0x111111) } else { kui_ui::rgb(0xfcfcfc) };
        let chip_line = if dark {
            kgpui::hsla(0.0, 0.0, 0.0, 0.10)
        } else {
            kgpui::hsla(0.0, 0.0, 1.0, 0.15)
        };
        let bar_tint = if hovered_idx < bar_colors.len { bar_colors[hovered_idx] } else { c.accent };
        let day_tag = if c.pinned_day == hovered_idx {
            buf48(str(kui::tr(ui, "Pinned", "已固定"), " · ", day.label))
        } else {
            buf48(day.label)
        };
        let parts = compute_whole_percentages(day.breakdown, c.breakdown_limit, c.other_label);

        if parts.len == 0 {
            plot_box = plot_box.child(
                align_baseline(
                    kui_ui::div(ui)
                        .absolute()
                        .top(6.0 + 3.0 * (1.0 - tip_alpha))
                        .left(gliding_left_px)
                        .opacity(tip_alpha)
                        .px_pad(8.0)
                        .py_pad(3.0)
                        .rounded(6.0)
                        .bg(chip_bg)
                        .shadow_md()
                        .flex_row()
                        .gap(6.0)
                )
                    .child(rolling_number(
                        ui,
                        tip_val_eid(base),
                        tip_val,
                        0,
                        "",
                        "",
                        11.5,
                        kui_ui::FontWeight.SemiBold,
                        chip_fg,
                    ))
                    .child(kui::pro_swap_label(
                        ui,
                        tip_day_eid(base),
                        day_tag,
                        11.5,
                        chip_fg.opacity(0.68),
                        false,
                    ))
            );
        } else {
            let part_rows = build_tooltip_part_rows(ui, base, parts, bar_tint, chip_fg, chip_line, rm);
            plot_box = plot_box.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(8.0 + 3.0 * (1.0 - tip_alpha))
                    .left(gliding_left_px)
                    .opacity(tip_alpha)
                    .w(tip_card_w)
                    .px_pad(10.0)
                    .py_pad(8.0)
                    .rounded(8.0)
                    .bg(chip_bg)
                    .shadow_lg()
                    .flex_col()
                    .child(
                        align_baseline(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .justify_between()
                                .gap(6.0)
                        )
                            .child(rolling_number(
                                ui,
                                tip_val_eid(base),
                                tip_val,
                                0,
                                "",
                                "",
                                11.5,
                                kui_ui::FontWeight.SemiBold,
                                chip_fg,
                            ))
                            .child(kui::pro_swap_label(
                                ui,
                                tip_day_eid(base),
                                day_tag,
                                11.5,
                                chip_fg.opacity(0.68),
                                false,
                            ))
                    )
                    .child(part_rows)
            );
        }
    }

    // 11. Y-axis (4 ticks) & X-axis (4 ticks: Sep 5, Sep 11, Sep 17, Today)
    let y3 = format_axis_short(ceiling);
    let y2 = format_axis_short(ceiling * (2.0 / 3.0));
    let y1 = format_axis_short(ceiling / 3.0);

    let y_axis = kui_ui::div(ui)
        .w(28.0)
        .h(plot_h)
        .flex_none()
        .flex_col()
        .justify_between()
        .items_end()
        .child(kui_ui::text_el(ui, y3).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, y2).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, y1).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "0").text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap());

    let data_snap = c.data;
    let x_ticks = build_x_ticks(ui, data_snap, p);

    let plot_section = kui_ui::div(ui)
        .w_full()
        .mt(22.0)
        .flex_row()
        .items_start()
        .gap(12.0)
        .child(y_axis)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(plot_box)
                .child(x_ticks)
        );

    kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(c.title)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .px_pad(16.0)
        .pt(14.0)
        .pb(12.0)
        .flex_col()
        .child(header)
        .child(totals_row)
        .child(plot_section)
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: MeteringChart[16] = [MeteringChart {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("metering-chart"); }
    buf48(str("metering-chart-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let chart .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_metering_chart(chart, sid);
    }
    chart.render(ui)
}
