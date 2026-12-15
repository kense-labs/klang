// StatCard — KPI stat card with rolling figure, directional delta badge (`lower_is_better`),
// interactive Area / Line / Bars sparkline with vertical gradient fill and pointer scrubbing,
// 0.32s resampled spark morph, standalone single-card (Stacked / Inline) & link/tab modes,
// and synchronized 4-card "Usage" (7D / 30D) responsive showcase.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/stat_card.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_stat_card;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_SPARK_PTS: i64 = 32;
const MAX_EVENTS: i64 = 16;

let DELTA_TRI_UP_SVG: const u8[:] = "<path d=\"M4 1.2 L7.2 6.4 L0.8 6.4 Z\" fill=\"currentColor\"/>";
let DELTA_TRI_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8 L0.8 1.6 L7.2 1.6 Z\" fill=\"currentColor\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:stat_card:slot0",  "demo:stat_card:slot1",
    "demo:stat_card:slot2",  "demo:stat_card:slot3",
    "demo:stat_card:slot4",  "demo:stat_card:slot5",
    "demo:stat_card:slot6",  "demo:stat_card:slot7",
    "demo:stat_card:slot8",  "demo:stat_card:slot9",
    "demo:stat_card:slot10", "demo:stat_card:slot11",
    "demo:stat_card:slot12", "demo:stat_card:slot13",
    "demo:stat_card:slot14", "demo:stat_card:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn rng_seg_eid(base: u64) -> u64 { eid_key(base, "rng-seg") }
fn rng_btn_eid(base: u64, rid: const u8[:]) -> u64 { eid_key(base, str("rng-", rid)) }
fn tile_card_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("tile-", item_id)) }
fn tile_dim_eid(tile_id: u64) -> u64 { eid_key(tile_id, "dim") }
fn tile_hov_eid(tile_id: u64) -> u64 { eid_key(tile_id, "hov") }
fn tile_prs_eid(tile_id: u64) -> u64 { eid_key(tile_id, "prs") }
fn tile_val_eid(tile_id: u64) -> u64 { eid_key(tile_id, "val") }
fn tile_chg_eid(tile_id: u64) -> u64 { eid_key(tile_id, "chg") }
fn tile_vs_eid(tile_id: u64) -> u64 { eid_key(tile_id, "chg-vs-lbl") }
fn tile_spark_eid(tile_id: u64) -> u64 { eid_key(tile_id, "spark-hit") }
fn tile_tag_pres_eid(tile_id: u64) -> u64 { eid_key(tile_id, "spark-tag-pres") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "sc-toast") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "sc-empty") }

// --- UTF-8 Bounded Buffer Helpers ---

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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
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

// --- Public API Types (1:1 Rust Parity with stat_card.rs) ---

// Arrangement of the embedded mini chart relative to the headline figure in `StatCard`.
enum StatCardLayout {
    // Stack the sparkline or bar strip beneath the figure and delta row.
    Stacked,
    // Place the sparkline or bar strip to the right of the figure (`44%` column aligned to bottom).
    Inline,
}

// Built-in mini chart style for `StatSparkSpec`.
enum StatSparkKind {
    // Smooth stroke with vertical gradient fill.
    Area,
    // Crisp stroke without area fill.
    Line,
    // Rounded daily vertical bars.
    Bars,
}

// Embedded sparkline or mini-bar dataset inside a `StatCardItem`.
struct StatSparkSpec {
    kind: StatSparkKind = StatSparkKind.Area,
    labels: u8[..24][..32] = [],
    values: f64[..32] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    divisor: f64 = 1.0,
    decimals: i64 = 0,
}

// Create a mini chart specification from `kind`, `labels`, and `values`.
fn spark_spec_new(
    kind: StatSparkKind,
    labels: const u8[:][:],
    values: const f64[:],
) -> StatSparkSpec {
    var out = StatSparkSpec {
        kind: kind,
        has_color: false,
        divisor: 1.0,
        decimals: 0,
        ..
    };
    var li: i64 = 0;
    while li < labels.len && out.labels.len < MAX_SPARK_PTS {
        out.labels.push(buf24(labels[li]));
        li += 1;
    }
    var vi: i64 = 0;
    while vi < values.len && out.values.len < MAX_SPARK_PTS {
        out.values.push(values[vi]);
        vi += 1;
    }
    out
}

// Configure point value formatting in the hover tag.
fn with_format(
    spec: StatSparkSpec,
    divisor: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
) -> StatSparkSpec {
    var out = spec;
    out.divisor = if is_finite(divisor) && abs(divisor) > 1e-9 { divisor } else { 1.0 };
    out.decimals = max(0, min(6, decimals));
    out.prefix = buf16(prefix);
    out.suffix = buf16(suffix);
    out
}

// Override the sparkline stroke or bar fill color.
fn with_color(spec: StatSparkSpec, color: kgpui::Hsla) -> StatSparkSpec {
    var out = spec;
    out.has_color = true;
    out.color = color;
    out
}

// Complete specification for one KPI tile in `StatCard`.
struct StatCardItem {
    id: u8[..32] = [],
    label: u8[..64] = [],
    value: f64 = 0.0,
    has_text_override: bool = false,
    text_override: u8[..64] = [],
    divisor: f64 = 1.0,
    decimals: i64 = 0,
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    has_change: bool = false,
    change: f64 = 0.0,
    has_change_label: bool = false,
    change_label: u8[..64] = [],
    lower_is_better: bool = false,
    has_icon: bool = false,
    icon: kui::ProIcon = kui::ProIcon.UsageChart,
    has_spark: bool = false,
    spark: StatSparkSpec = StatSparkSpec {},
    layout: StatCardLayout = StatCardLayout.Stacked,
    has_footer: bool = false,
    footer: u8[..96] = [],
    has_href: bool = false,
    href: u8[..96] = [],
    interactive: bool = true,
}

// Construct a KPI stat card item with `id`, `label`, and `value`.
fn item_new(id: const u8[:], label: const u8[:], value: f64) -> StatCardItem {
    StatCardItem {
        id: buf32(id),
        label: buf64(label),
        value: value,
        divisor: 1.0,
        decimals: 0,
        lower_is_better: false,
        layout: StatCardLayout.Stacked,
        interactive: true,
        ..
    }
}

// Format the rolling headline figure (`divisor`, `decimals`, `prefix`, `suffix`).
fn with_format(
    it: StatCardItem,
    divisor: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
) -> StatCardItem {
    var out = it;
    out.divisor = if is_finite(divisor) && abs(divisor) > 1e-9 { divisor } else { 1.0 };
    out.decimals = max(0, min(6, decimals));
    out.prefix = buf16(prefix);
    out.suffix = buf16(suffix);
    out
}

// Configure the percentage delta badge and comparison phrase.
fn with_change(it: StatCardItem, pct: f64, vs_label: const u8[:]) -> StatCardItem {
    var out = it;
    out.has_change = true;
    out.change = pct;
    if vs_label.len > 0 {
        out.has_change_label = true;
        out.change_label = buf64(vs_label);
    } else {
        out.has_change_label = false;
        out.change_label = buf64("");
    }
    out
}

// Treat decreases as green improvements and increases as red regressions (for latency, churn, or error rate).
fn with_lower_is_better(it: StatCardItem, lower_is_better: bool) -> StatCardItem {
    var out = it;
    out.lower_is_better = lower_is_better;
    out
}

// Attach a leading icon before the metric label.
fn with_icon(it: StatCardItem, icon: kui::ProIcon) -> StatCardItem {
    var out = it;
    out.has_icon = true;
    out.icon = icon;
    out
}

// Attach a mini sparkline or bar chart to the card.
fn with_spark(it: StatCardItem, spark: StatSparkSpec) -> StatCardItem {
    var out = it;
    out.has_spark = true;
    out.spark = spark;
    out
}

// Choose `Stacked` (below) or `Inline` (right-hand) chart placement.
fn with_layout(it: StatCardItem, layout: StatCardLayout) -> StatCardItem {
    var out = it;
    out.layout = layout;
    out
}

// Add a bottom footer caption row.
fn with_footer(it: StatCardItem, footer: const u8[:]) -> StatCardItem {
    var out = it;
    if footer.len > 0 {
        out.has_footer = true;
        out.footer = buf96(footer);
    } else {
        out.has_footer = false;
        out.footer = buf96("");
    }
    out
}

// Make the card an interactive link to `href`.
fn with_href(it: StatCardItem, href: const u8[:]) -> StatCardItem {
    var out = it;
    out.has_href = true;
    out.href = buf96(href);
    out.interactive = true;
    out
}

// Control card interactivity on an item.
fn with_interactive(it: StatCardItem, interactive: bool) -> StatCardItem {
    var out = it;
    out.interactive = interactive;
    out
}

// Determine whether `change` represents a positive outcome:
// returns `(is_good, has_sentiment)`:
//   `(true,  true)`  = Some(true)  (green)
//   `(false, true)`  = Some(false) (red)
//   `(false, false)` = None        (neutral `0.0%` or absent/non-finite)
fn is_change_good(it: const StatCardItem&) -> bool, bool {
    if !it.has_change { return false, false; }
    let chg = it.change;
    if !is_finite(chg) || abs(chg) < 1e-6 {
        return false, false;
    }
    let good = if it.lower_is_better { chg < 0.0 } else { chg > 0.0 };
    return good, true;
}

// Typed interaction events emitted by `StatCard`.
enum StatCardEvent {
    Activated { id: u8[..32], has_href: bool, href: u8[..96] },
    RangeChanged { range: u8[..16] },
    SparkHoverChanged { card_id: u8[..32], has_index: bool, index: i64 },
}

// Per-card sparkline morph state (0.32s resampled interpolation across 7D <-> 30D).
struct SparkMorphSlot {
    initialized: bool = false,
    from_vals: f32[..32] = [],
    to_vals: f32[..32] = [],
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

// KPI stat card and synchronized 4-card KPI grid (`stat-card`).
struct StatCard {
    initialized: bool = false,
    id_str: u8[..64] = [],
    showcase_mode: bool = true,
    showcase_title: u8[..64] = [],
    has_custom_title: bool = false,
    active_range: u8[..16] = [],
    single_item: StatCardItem = StatCardItem {},
    selected_single: i64 = -1, // -1 = None, 0 = Some(false) (dimmed), 1 = Some(true)
    has_selected_showcase: bool = false,
    selected_showcase_id: u8[..32] = [],
    has_hovered_tile: bool = false,
    hovered_tile_id: u8[..32] = [],
    has_pressed_tile: bool = false,
    pressed_tile_id: u8[..32] = [],
    has_hovered_spark: bool = false,
    hovered_spark_id: u8[..32] = [],
    hovered_spark_idx: i64 = -1,
    has_last_hovered_spark: bool = false,
    last_hovered_spark_id: u8[..32] = [],
    last_hovered_spark_idx: i64 = -1,
    morph_slots: SparkMorphSlot[4] = [SparkMorphSlot {}; 4],
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = 0.0,
    event_log: StatCardEvent[..16] = [],
}

// --- Number Formatting & Resampling Helpers ---

fn format_num(val: f64, decimals_in: i64, prefix: const u8[:], suffix: const u8[:]) -> u8[..64] {
    var out: u8[>..] = [];
    let safe_v = if is_finite(val) { val } else { 0.0 };
    let decimals = max(0, min(6, decimals_in));
    var scale: f64 = 1.0;
    var pow10: i64 = 1;
    var di: i64 = 0;
    while di < decimals {
        scale *= 10.0;
        pow10 *= 10;
        di += 1;
    }
    let scaled = floor(abs(safe_v) * scale + 0.5) as i64;
    out.append(prefix);
    if safe_v < 0.0 && scaled > 0 {
        out.push('-');
    }
    let whole = scaled / pow10;
    let frac = scaled % pow10;
    format(out, whole);
    if decimals > 0 {
        out.push('.');
        var fbuf: u8[>..] = [];
        format(fbuf, frac);
        var zpad = decimals - fbuf.len;
        while zpad > 0 {
            out.push('0');
            zpad -= 1;
        }
        out.append(fbuf);
    }
    out.append(suffix);
    buf64(out)
}

fn resample_f32(src: const f32[:], target_len: i64) -> f32[..32] {
    var out: f32[..32] = [];
    let len = min(MAX_SPARK_PTS, max(0, target_len));
    if len == 0 { return out; }
    if src.len == 0 {
        var z: i64 = 0;
        while z < len { out.push(0.0); z += 1; }
        return out;
    }
    if src.len == len {
        var c: i64 = 0;
        while c < len { out.push(src[c]); c += 1; }
        return out;
    }
    if src.len == 1 || len == 1 {
        var r: i64 = 0;
        while r < len { out.push(src[0]); r += 1; }
        return out;
    }
    var idx: i64 = 0;
    while idx < len {
        let pos = ((idx as f32) / (len - 1)) * (src.len - 1);
        let i0 = min(src.len - 1, max(0, floor(pos) as i64));
        let i1 = min(src.len - 1, i0 + 1);
        let frac = pos - i0;
        out.push(src[i0] + (src[i1] - src[i0]) * frac);
        idx += 1;
    }
    out
}

fn f32_slices_eq(lhs: const f32[:], rhs: const f32[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if abs(lhs[idx] - rhs[idx]) > 1e-6 { return false; }
        idx += 1;
    }
    true
}

fn step_spark_morph(
    slot: SparkMorphSlot&,
    ui: kui_ui::Ui&,
    raw_values: const f64[:],
    rm: bool,
) -> f32[..32] {
    var target: f32[..32] = [];
    var vi: i64 = 0;
    while vi < raw_values.len && target.len < MAX_SPARK_PTS {
        let v = raw_values[vi];
        target.push(if is_finite(v) { v as f32 } else { 0.0 });
        vi += 1;
    }
    if !slot.initialized || rm {
        slot.initialized = true;
        slot.from_vals = target;
        slot.to_vals = target;
        slot.clock.stop();
        return target;
    }
    let age_prev, _ = slot.clock.time(0.32, rm);
    let cur_t = kui::pro_ease(kui_ui::clamp01(age_prev / 0.32));
    if !f32_slices_eq(slot.to_vals, target) {
        let tlen = target.len;
        let pa = resample_f32(slot.from_vals, tlen);
        let pb = resample_f32(slot.to_vals, tlen);
        var blended: f32[..32] = [];
        var k: i64 = 0;
        while k < tlen {
            blended.push(pa[k] + (pb[k] - pa[k]) * cur_t);
            k += 1;
        }
        slot.from_vals = blended;
        slot.to_vals = target;
        slot.clock.restart(rm);
    }
    let age2, active = slot.clock.time(0.32, rm);
    if active { ui.request_animation_frame(); }
    let t = kui::pro_ease(kui_ui::clamp01(age2 / 0.32));
    if t >= 0.999 || slot.from_vals.len != slot.to_vals.len {
        return slot.to_vals;
    }
    var out: f32[..32] = [];
    var j: i64 = 0;
    while j < slot.to_vals.len {
        out.push(slot.from_vals[j] + (slot.to_vals[j] - slot.from_vals[j]) * t);
        j += 1;
    }
    out
}

// --- Canonical Showcase Dataset (Exact 1:1 Match with stat_card.rs) ---

fn build_showcase_card(range_30d: bool, idx: i64, zh: bool) -> StatCardItem {
    let vs_lbl: const u8[:] = if range_30d {
        if zh { "较上月" } else { "vs last month" }
    } else {
        if zh { "较上周" } else { "vs last week" }
    };
    let days_7d: (const u8[:])[7] = ["Mar 3", "Mar 4", "Mar 5", "Mar 6", "Mar 7", "Mar 8", "Mar 9"];
    let days_30d: (const u8[:])[14] = [
        "Feb 2", "Feb 4", "Feb 6", "Feb 8", "Feb 10", "Feb 12", "Feb 14",
        "Feb 16", "Feb 18", "Feb 20", "Feb 22", "Feb 24", "Feb 26", "Feb 28",
    ];

    if range_30d {
        if idx == 0 {
            let vals: f64[14] = [320.0, 345.0, 310.0, 380.0, 410.0, 395.0, 430.0, 405.0, 450.0, 472.0, 440.0, 488.0, 512.0, 540.0];
            return item_new("spend", if zh { "费用" } else { "Spend" }, 11420.0)
                .with_format(1000.0, 1, "$", "k")
                .with_change(21.8, vs_lbl)
                .with_spark(spark_spec_new(StatSparkKind.Area, days_30d, vals).with_format(1.0, 0, "$", ""));
        }
        if idx == 1 {
            let vals: f64[14] = [28.0, 32.0, 35.0, 30.0, 38.0, 41.0, 36.0, 44.0, 40.0, 46.0, 49.0, 45.0, 52.0, 55.0];
            return item_new("tokens", if zh { "Token 用量" } else { "Tokens" }, 1.08)
                .with_format(1.0, 2, "", "B")
                .with_change(14.4, vs_lbl)
                .with_spark(spark_spec_new(StatSparkKind.Bars, days_30d, vals).with_format(1.0, 1, "", "M"));
        }
        if idx == 2 {
            let vals: f64[14] = [1.36, 1.34, 1.31, 1.33, 1.29, 1.28, 1.30, 1.26, 1.25, 1.27, 1.23, 1.22, 1.21, 1.19];
            return item_new("latency", if zh { "平均延迟" } else { "Avg. latency" }, 1.24)
                .with_format(1.0, 2, "", "s")
                .with_change(-4.2, vs_lbl)
                .with_lower_is_better(true)
                .with_spark(spark_spec_new(StatSparkKind.Area, days_30d, vals).with_format(1.0, 2, "", "s"));
        }
        let vals: f64[14] = [0.38, 0.36, 0.35, 0.39, 0.34, 0.33, 0.31, 0.32, 0.29, 0.30, 0.28, 0.27, 0.26, 0.25];
        return item_new("errors", if zh { "错误率" } else { "Error rate" }, 0.29)
            .with_format(1.0, 2, "", "%")
            .with_change(-8.6, vs_lbl)
            .with_lower_is_better(true)
            .with_spark(spark_spec_new(StatSparkKind.Area, days_30d, vals).with_format(1.0, 2, "", "%"));
    }

    if idx == 0 {
        let vals: f64[7] = [435.0, 412.0, 365.0, 402.0, 335.0, 318.0, 474.0];
        return item_new("spend", if zh { "费用" } else { "Spend" }, 2741.0)
            .with_format(1000.0, 1, "$", "k")
            .with_change(16.5, vs_lbl)
            .with_spark(spark_spec_new(StatSparkKind.Area, days_7d, vals).with_format(1.0, 0, "$", ""));
    }
    if idx == 1 {
        let vals: f64[7] = [34.2, 38.5, 31.8, 36.4, 40.1, 35.6, 41.1];
        return item_new("tokens", if zh { "Token 用量" } else { "Tokens" }, 257.7)
            .with_format(1.0, 1, "", "M")
            .with_change(8.2, vs_lbl)
            .with_spark(spark_spec_new(StatSparkKind.Bars, days_7d, vals).with_format(1.0, 1, "", "M"));
    }
    if idx == 2 {
        let vals: f64[7] = [1.28, 1.24, 1.16, 1.18, 1.22, 1.19, 1.14];
        return item_new("latency", if zh { "平均延迟" } else { "Avg. latency" }, 1.18)
            .with_format(1.0, 2, "", "s")
            .with_change(-6.1, vs_lbl)
            .with_lower_is_better(true)
            .with_spark(spark_spec_new(StatSparkKind.Area, days_7d, vals).with_format(1.0, 2, "", "s"));
    }
    let vals: f64[7] = [0.31, 0.28, 0.30, 0.35, 0.33, 0.37, 0.41];
    item_new("errors", if zh { "错误率" } else { "Error rate" }, 0.35)
        .with_format(1.0, 2, "", "%")
        .with_change(12.3, vs_lbl)
        .with_lower_is_better(true)
        .with_spark(spark_spec_new(StatSparkKind.Area, days_7d, vals).with_format(1.0, 2, "", "%"))
}

// --- Constructors, Builders & Accessors (1:1 Rust Parity) ---

fn init_stat_card(sc: StatCard&, id: const u8[:]) {
    sc = StatCard {
        initialized: true,
        id_str: buf64(id),
        showcase_mode: true,
        showcase_title: buf64("Usage"),
        has_custom_title: false,
        active_range: buf16("7d"),
        single_item: build_showcase_card(false, 0, false),
        selected_single: -1,
        has_selected_showcase: false,
        has_hovered_tile: false,
        has_pressed_tile: false,
        has_hovered_spark: false,
        hovered_spark_idx: -1,
        has_last_hovered_spark: false,
        last_hovered_spark_idx: -1,
        loading: false,
        empty: false,
        started_at: kui_ui::now_secs(),
        ..
    };
}

// Create a `StatCard` displaying the canonical 4-card `"Usage"` (`7D` / `30D`) KPI showcase;
// calling `.with_label(...)`, `.with_value(...)`, or `single(...)` configures standalone single-card mode.
fn new(id: const u8[:] = "stat-card") -> StatCard {
    var sc = StatCard {};
    init_stat_card(sc, id);
    sc
}

// Create a standalone single `StatCard` with `label` and `value`.
fn single(id: const u8[:], label: const u8[:], value: f64) -> StatCard {
    var sc = new(id);
    sc.showcase_mode = false;
    sc.single_item = item_new("single", label, value);
    sc
}

// Switch into standalone single-card mode and set the metric label.
fn with_label(sc: StatCard, label: const u8[:]) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item.label = buf64(label);
    out
}

// Switch into standalone single-card mode and set the numeric rolling value.
fn with_value(sc: StatCard, value: f64) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item.value = value;
    out.single_item.has_text_override = false;
    out
}

// Switch into standalone single-card mode and display a literal string value without numeric rolling.
fn with_text_value(sc: StatCard, value: const u8[:]) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item.has_text_override = true;
    out.single_item.text_override = buf64(value);
    out
}

// Configure numeric formatting for the standalone card.
fn with_format(
    sc: StatCard,
    divisor: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_format(divisor, decimals, prefix, suffix);
    out
}

// Configure percentage delta and comparison phrase on the standalone card.
fn with_change(sc: StatCard, pct: f64, vs_label: const u8[:]) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_change(pct, vs_label);
    out
}

// Mark negative deltas as green improvements (latency, churn, error rate).
fn with_lower_is_better(sc: StatCard, lower_is_better: bool) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item.lower_is_better = lower_is_better;
    out
}

// Set a leading `15px` icon before the label on the standalone card.
fn with_icon(sc: StatCard, icon: kui::ProIcon) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_icon(icon);
    out
}

// Attach a mini sparkline or bar strip to the standalone card.
fn with_spark(sc: StatCard, spark: StatSparkSpec) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_spark(spark);
    out
}

// Arrange the mini chart `Stacked` below or `Inline` beside the figure.
fn with_layout(sc: StatCard, layout: StatCardLayout) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_layout(layout);
    out
}

// Set a footer caption on the standalone card.
fn with_footer(sc: StatCard, footer: const u8[:]) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_footer(footer);
    out
}

// Turn the standalone card into an interactive link target.
fn with_href(sc: StatCard, href: const u8[:]) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item = out.single_item.with_href(href);
    out
}

// Enable or disable whole-card click/button interactivity on the standalone card.
fn with_interactive(sc: StatCard, interactive: bool) -> StatCard {
    var out = sc;
    out.showcase_mode = false;
    out.single_item.interactive = interactive;
    out
}

// Control selected/dimmed state when multiple standalone `StatCard`s act as tabs.
// `with_selected(false)` dims to `0.46`; `with_selected(false, false)` clears selection (`None`).
fn with_selected(sc: StatCard, selected: bool, is_some: bool = true) -> StatCard {
    var out = sc;
    out.selected_single = if !is_some { -1 } else if selected { 1 } else { 0 };
    out
}

// Render skeleton placeholders while keeping the card's exact footprint.
fn with_loading(sc: StatCard, loading: bool) -> StatCard {
    var out = sc;
    out.loading = loading;
    out
}

// Render the empty state (`ProIcon.UsageChart`).
fn with_empty(sc: StatCard, empty: bool) -> StatCard {
    var out = sc;
    out.empty = empty;
    out
}

// Return the standalone item specification.
fn item(sc: const StatCard&) -> StatCardItem {
    sc.single_item
}

fn push_event(sc: StatCard&, ev: StatCardEvent) {
    if sc.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < sc.event_log.len {
            sc.event_log[idx] = sc.event_log[idx + 1];
            idx += 1;
        }
        sc.event_log.resize(MAX_EVENTS - 1);
    }
    sc.event_log.push(ev);
}

fn take_events(sc: StatCard&) -> StatCardEvent[..16] {
    let snap = sc.event_log;
    sc.event_log.resize(0);
    snap
}

fn clear_events(sc: StatCard&) {
    sc.event_log.resize(0);
}

fn set_range(sc: StatCard&, rid: const u8[:]) -> bool {
    let normalized: const u8[:] = if bytes_eq(rid, "30d") || bytes_eq(rid, "30D") { "30d" } else { "7d" };
    if bytes_eq(sc.active_range, normalized) { return false; }
    sc.active_range = buf16(normalized);
    sc.has_hovered_spark = false;
    sc.hovered_spark_idx = -1;
    sc.has_last_hovered_spark = false;
    sc.last_hovered_spark_idx = -1;
    sc.push_event(StatCardEvent.RangeChanged { range: buf16(normalized) });
    true
}

// --- Visual Shadow & Vector Sparkline Renderer ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn emit_grad_tri(
    dl: kui_ui::DrawList&,
    x0: f32, y0: f32, a0: f32,
    x1: f32, y1: f32, a1: f32,
    x2: f32, y2: f32, a2: f32,
    r: f32, g: f32, b: f32,
) {
    dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: r, g: g, b: b, a: a0 });
    dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: r, g: g, b: b, a: a1 });
    dl.vertices.push(kui_ui::PathVertex { x: x2, y: y2, r: r, g: g, b: b, a: a2 });
}

// Loop-bearing vector sparkline builder extracted cleanly with dynamic `const f32[:]` slice & `while`.
fn render_spark_canvas(
    ui: kui_ui::Ui&,
    values: const f32[:],
    kind: StatSparkKind,
    w_px: f32,
    h_px: f32,
    hovered_idx: i64,
    color: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = values.len;
    if w_px <= 4.0 || h_px <= 4.0 || n == 0 {
        return kui_ui::canvas_el(ui, max(1.0, w_px), max(1.0, h_px), dl.vertices);
    }

    if kind == StatSparkKind.Bars {
        var max_v: f32 = 0.001;
        var mi: i64 = 0;
        while mi < n {
            if values[mi] > max_v { max_v = values[mi]; }
            mi += 1;
        }
        let col_w = w_px / max(1, n);
        let bar_w = kui_ui::clampf(col_w * 0.34, 4.0, 12.0);
        let step = if n > 1 { (w_px - bar_w) / (n - 1) } else { 0.0 };
        var bi: i64 = 0;
        while bi < n {
            let bh = max(2.0, (max(0.0, values[bi]) / max_v) * (h_px - 6.0));
            let bx = bi * step;
            let by = h_px - bh;
            let dimmed = hovered_idx >= 0 && hovered_idx != bi;
            let alpha: f32 = if dimmed { 0.36 } else { 0.94 };
            let rad = min(2.5, min(bar_w * 0.5, bh * 0.5));
            pb.reset();
            pb.add_rounded_rect(bx, by, bar_w, bh, rad, rad);
            pb.fill_into(dl, color.opacity(alpha));
            bi += 1;
        }
        return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
    }

    if n < 2 {
        return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
    }

    var lo: f32 = values[0];
    var hi: f32 = values[0];
    var si: i64 = 1;
    while si < n {
        if values[si] < lo { lo = values[si]; }
        if values[si] > hi { hi = values[si]; }
        si += 1;
    }
    let span = max(0.001, hi - lo);
    let pad_y: f32 = 4.0;
    var pts: kgpui::Point[>..] = [];
    var min_y: f32 = h_px;
    var pi: i64 = 0;
    while pi < n {
        let tx = (pi as f32) / (n - 1);
        let ty = 1.0 - kui_ui::clamp01((values[pi] - lo) / span);
        let py = pad_y + ty * (h_px - pad_y * 2.0);
        if py < min_y { min_y = py; }
        pts.push(kgpui::Point { x: tx * w_px, y: py });
        pi += 1;
    }

    // Vertical linear gradient area fill (0.22 dark / 0.16 light at top -> 0.0 at bottom)
    if kind == StatSparkKind.Area {
        let rg = kui_ui::to_rgba(color);
        let top_a = rg.a * (if dark { 0.22 } else { 0.16 });
        let grad_span = max(1.0, h_px - min_y);
        var gi: i64 = 0;
        while gi + 1 < n {
            let p0 = pts[gi];
            let p1 = pts[gi + 1];
            let a0 = top_a * kui_ui::clamp01((h_px - p0.y) / grad_span);
            let a1 = top_a * kui_ui::clamp01((h_px - p1.y) / grad_span);
            emit_grad_tri(dl, p0.x, p0.y, a0, p1.x, p1.y, a1, p1.x, h_px, 0.0, rg.r, rg.g, rg.b);
            emit_grad_tri(dl, p0.x, p0.y, a0, p1.x, h_px, 0.0, p0.x, h_px, 0.0, rg.r, rg.g, rg.b);
            gi += 1;
        }
    }

    // Crisp 1.6px polyline stroke (Area & Line)
    pb.reset();
    pb.move_to(pts[0]);
    var li: i64 = 1;
    while li < n {
        pb.line_to(pts[li]);
        li += 1;
    }
    pb.stroke_into(dl, 1.6, color, true);

    // Hovered point ring & dot
    if hovered_idx >= 0 && hovered_idx < n {
        let pt = pts[hovered_idx];
        pb.reset();
        pb.add_circle(pt.x, pt.y, 4.5, 16);
        pb.fill_into(dl, card_bg);
        pb.reset();
        pb.add_circle(pt.x, pt.y, 3.0, 14);
        pb.fill_into(dl, color);
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

// --- Pre-Render Interaction Sync (Same-Frame Updates) ---

fn process_tile_interactions(
    sc: StatCard&,
    ui: kui_ui::Ui&,
    base: u64,
    items: const StatCardItem[:],
) {
    var found_hov_tile = false;
    var next_hov_tile: u8[..32] = [];
    var found_prs_tile = false;
    var next_prs_tile: u8[..32] = [];
    var found_spark = false;
    var next_spark_id: u8[..32] = [];
    var next_spark_idx: i64 = -1;

    var idx: i64 = 0;
    while idx < items.len {
        let it = items[idx];
        let tile_id = tile_card_eid(base, it.id);
        let spark_id = tile_spark_eid(tile_id);
        let interactive = it.interactive || it.has_href;

        // Treat hover/press/click on tile OR spark_wrap uniformly so clicking the
        // lower sparkline half ALWAYS activates/selects the card!
        let over_spark = it.has_spark && ui.is_hovered(spark_id);
        let tile_hov = ui.is_hovered(tile_id) || over_spark;
        let prs_spark = it.has_spark && ui.is_pressed(spark_id);
        let tile_prs = ((ui.is_pressed(tile_id) || prs_spark) && tile_hov)
            || (ui.key_press_eid == tile_id && ui.is_focused(tile_id));
        let tile_clicked = ui.was_clicked(tile_id) || (it.has_spark && ui.was_clicked(spark_id));

        if interactive && tile_hov {
            found_hov_tile = true;
            next_hov_tile = it.id;
        }
        if interactive && tile_prs {
            found_prs_tile = true;
            next_prs_tile = it.id;
        }

        if interactive && tile_clicked {
            found_prs_tile = false;
            if sc.showcase_mode {
                if sc.has_selected_showcase && bytes_eq(sc.selected_showcase_id, it.id) {
                    sc.has_selected_showcase = false;
                    sc.selected_showcase_id = buf32("");
                } else {
                    sc.has_selected_showcase = true;
                    sc.selected_showcase_id = it.id;
                }
            } else if it.has_href {
                let opened = kui::tr(ui, "Opened", "已打开");
                sc.toast_msg = buf128(str(opened, " ", it.href));
                sc.toast_timer = kui::ProToastTimer {
                    started: kui_ui::now_secs(),
                    paused: 0.0,
                    hover_start: -1.0,
                };
            }
            sc.push_event(StatCardEvent.Activated {
                id: it.id,
                has_href: it.has_href,
                href: it.href,
            });
        }

        if it.has_spark && it.spark.values.len > 0 {
            let sb = ui.bounds_of(spark_id);
            if sb.size.width > 4.0 && sb.size.height > 4.0 && sb.contains(ui.mouse_pos) {
                let val_count = it.spark.values.len;
                let rx = kui_ui::clamp01((ui.mouse_pos.x - sb.origin.x) / sb.size.width);
                let hi = if val_count <= 1 {
                    0
                } else {
                    min(val_count - 1, max(0, round(rx * (val_count - 1)) as i64))
                };
                found_spark = true;
                next_spark_id = it.id;
                next_spark_idx = hi;
            }
        }
        idx += 1;
    }

    sc.has_hovered_tile = found_hov_tile;
    sc.hovered_tile_id = next_hov_tile;
    sc.has_pressed_tile = found_prs_tile;
    sc.pressed_tile_id = next_prs_tile;

    if found_spark {
        let changed = !sc.has_hovered_spark
            || !bytes_eq(sc.hovered_spark_id, next_spark_id)
            || sc.hovered_spark_idx != next_spark_idx;
        if changed {
            sc.has_hovered_spark = true;
            sc.hovered_spark_id = next_spark_id;
            sc.hovered_spark_idx = next_spark_idx;
            sc.has_last_hovered_spark = true;
            sc.last_hovered_spark_id = next_spark_id;
            sc.last_hovered_spark_idx = next_spark_idx;
            sc.push_event(StatCardEvent.SparkHoverChanged {
                card_id: next_spark_id,
                has_index: true,
                index: next_spark_idx,
            });
        }
    } else if sc.has_hovered_spark {
        let prev_id = sc.hovered_spark_id;
        sc.has_hovered_spark = false;
        sc.hovered_spark_idx = -1;
        sc.push_event(StatCardEvent.SparkHoverChanged {
            card_id: prev_id,
            has_index: false,
            index: -1,
        });
    }
}

// --- Tile & Controls Rendering ---

fn render_one_tile(
    sc: StatCard&,
    ui: kui_ui::Ui&,
    base: u64,
    slot_idx: i64,
    it: const StatCardItem&,
    dimmed: bool,
    phase: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let dark = p.dark;
    let card_bg = kui_ui::rgb(if dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let card_hover_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.18) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.13) };
    let footer_line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    let tile_id = tile_card_eid(base, it.id);
    let dim_alpha = kui_ui::clamp01(kui::pro_spring_f32(ui, tile_dim_eid(tile_id), if dimmed { 0.46 } else { 1.0 }, 0.24));

    var label_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .min_w_0();
    if it.has_icon {
        label_row = label_row.child(kui::pro_icon(ui, it.icon, 15.0, p.muted));
    }
    label_row = label_row.child(
        kui_ui::text_el(ui, it.label)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text)
            .truncate()
    );

    if sc.loading {
        var skel = kui_ui::div(ui)
            .id_u64(tile_id)
            .busy(true)
            .w_full()
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .px_pad(16.0)
            .pt(14.0)
            .pb(16.0)
            .flex_col()
            .gap(10.0)
            .child(label_row)
            .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 28.0, 5.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 18.0, 5.0, phase));
        if it.has_spark {
            skel = skel.child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(240.0)
                    .overflow_hidden()
                    .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 40.0, 5.0, phase))
            );
        }
        return skel;
    }

    // Headline figure (literal override OR pro_rolling_value)
    let figure_el = if it.has_text_override {
        kui_ui::div(ui)
            .mt(2.0)
            .child(
                kui_ui::text_el(ui, it.text_override)
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .text_color(p.strong)
            )
    } else {
        let safe_div = if is_finite(it.divisor) && abs(it.divisor) > 1e-9 { it.divisor } else { 1.0 };
        let safe_val = if is_finite(it.value) { it.value / safe_div } else { 0.0 };
        let shown, roll_dy = kui::pro_rolling_value(ui, tile_val_eid(tile_id), safe_val);
        let fig_str = format_num(shown, it.decimals, it.prefix, it.suffix);
        kui_ui::div(ui)
            .mt(2.0)
            .child(
                kui_ui::text_el(ui, fig_str)
                    .relative()
                    .top(roll_dy)
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .whitespace_nowrap()
                    .text_color(p.strong)
            )
    };

    var text_block = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(label_row)
        .child(figure_el);

    // Optional directional / neutral delta badge + pro_swap_label comparison phrase
    if it.has_change {
        let good, has_sentiment = it.is_change_good();
        let cbg = if has_sentiment {
            if good {
                if dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.13) } else { kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.10) }
            } else {
                if dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.13) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10) }
            }
        } else {
            if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) }
        };
        let cfg = if has_sentiment {
            if good {
                kui_ui::rgb(if dark { 0x5fc88a } else { 0x1e8a4f })
            } else {
                kui_ui::rgb(if dark { 0xff8a7a } else { 0xc4320a })
            }
        } else {
            p.text
        };

        let safe_chg = if is_finite(it.change) { it.change } else { 0.0 };
        let chg_shown, chg_dy = kui::pro_rolling_value(ui, tile_chg_eid(tile_id), abs(safe_chg));
        let chg_str = format_num(chg_shown, 1, "", "%");

        var badge = kui_ui::div(ui)
            .h(20.0)
            .px_pad(6.0)
            .flex_none()
            .rounded(5.0)
            .bg(cbg)
            .flex_row()
            .items_center()
            .gap(4.0);
        if abs(safe_chg) >= 1e-6 {
            let tri_svg = if safe_chg > 0.0 { DELTA_TRI_UP_SVG } else { DELTA_TRI_DOWN_SVG };
            badge = badge.child(kui_ui::svg_el(ui, tri_svg, 7.0, 8.0, cfg));
        }
        badge = badge.child(
            kui_ui::text_el(ui, chg_str)
                .relative()
                .top(chg_dy)
                .text_size(12.0)
                .font_medium()
                .whitespace_nowrap()
                .text_color(cfg)
        );

        var meta_row = kui_ui::div(ui)
            .mt(4.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .min_w_0()
            .child(badge);
        if it.has_change_label && it.change_label.len > 0 {
            meta_row = meta_row.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .overflow_hidden()
                    .child(kui::pro_swap_label(ui, tile_vs_eid(tile_id), it.change_label, 12.0, p.muted, false))
            );
        }
        text_block = text_block.child(meta_row);
    }

    // Optional interactive sparkline / bar strip with 0.32s resampled morph + animated hover tag
    var has_spark_el = false;
    var spark_wrap = kui_ui::div(ui);
    if it.has_spark {
        has_spark_el = true;
        let spark_id = tile_spark_eid(tile_id);
        let safe_slot = max(0, min(3, slot_idx));
        let morph_vals = step_spark_morph(sc.morph_slots[safe_slot], ui, it.spark.values, rm);

        let sb = ui.bounds_of(spark_id);
        let spark_w: f32 = if sb.size.width > 4.0 {
            sb.size.width
        } else {
            let avail_w = if sc.showcase_mode {
                min(640.0, max(240.0, ui.viewport_w - 32.0))
            } else {
                min(340.0, max(200.0, ui.viewport_w - 32.0))
            };
            let est_tile = if sc.showcase_mode && avail_w >= 492.0 { (avail_w - 12.0) * 0.5 } else { avail_w };
            if it.layout == StatCardLayout.Inline {
                max(96.0, (est_tile - 32.0) * 0.44)
            } else {
                max(80.0, est_tile - 32.0)
            }
        };

        let is_this_hovered = sc.has_hovered_spark && bytes_eq(sc.hovered_spark_id, it.id);
        let hovered_pt: i64 = if is_this_hovered { sc.hovered_spark_idx } else { -1 };
        let last_pt: i64 = if sc.has_last_hovered_spark && bytes_eq(sc.last_hovered_spark_id, it.id) {
            sc.last_hovered_spark_idx
        } else {
            -1
        };
        let display_pt: i64 = if hovered_pt >= 0 { hovered_pt } else { last_pt };
        let tag_amt = kui::pro_phase(ui, tile_tag_pres_eid(tile_id), is_this_hovered, 0.20, 0.15);

        let spark_color = if it.spark.has_color { it.spark.color } else { p.blue };
        let canvas = render_spark_canvas(
            ui,
            morph_vals,
            it.spark.kind,
            spark_w,
            40.0,
            hovered_pt,
            spark_color,
            card_bg,
            dark,
        )
        .absolute()
        .left(0.0)
        .top(0.0);

        spark_wrap = kui_ui::div(ui)
            .id_u64(spark_id)
            .w_full()
            .h(40.0)
            .relative()
            .cursor(kgpui::CursorStyle.Crosshair)
            .child(canvas);

        if tag_amt > 0.01 && display_pt >= 0 && display_pt < it.spark.values.len {
            let raw_v = it.spark.values[display_pt];
            let s_div = if is_finite(it.spark.divisor) && abs(it.spark.divisor) > 1e-9 { it.spark.divisor } else { 1.0 };
            let pt_txt = format_num(raw_v / s_div, it.spark.decimals, it.spark.prefix, it.spark.suffix);
            let day_lbl: const u8[:] = if display_pt < it.spark.labels.len {
                it.spark.labels[display_pt]
            } else {
                ""
            };
            let chip_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.93) } else { kgpui::hsla(240.0 / 360.0, 0.06, 0.09, 0.90) };
            let chip_fg = kui_ui::rgb(if dark { 0x111111 } else { 0xfcfcfc });
            let denom = max(1.0, (it.spark.values.len - 1) as f32);
            let frac = display_pt / denom;
            let tag_w: f32 = 88.0;
            let left_px = kui_ui::clampf(frac * spark_w - tag_w * 0.5, 0.0, max(0.0, spark_w - tag_w));
            let settle_dy = 5.0 * (1.0 - tag_amt);

            var tag = kui_ui::div(ui)
                .absolute()
                .top(-22.0 + settle_dy)
                .left(left_px)
                .px_pad(6.0)
                .py_pad(2.0)
                .rounded(5.0)
                .bg(chip_bg)
                .shadow_sm()
                .opacity(tag_amt)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::text_el(ui, pt_txt)
                        .text_size(11.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(chip_fg)
                );
            if day_lbl.len > 0 {
                tag = tag.child(
                    kui_ui::text_el(ui, day_lbl)
                        .text_size(11.0)
                        .whitespace_nowrap()
                        .text_color(chip_fg.opacity(0.68))
                );
            }
            spark_wrap = spark_wrap.child(tag);
        }
    }

    // Body layout: Inline (44% right column aligned to bottom) vs Stacked
    let body_el = if it.layout == StatCardLayout.Inline && has_spark_el {
        kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pt(14.0)
            .pb(16.0)
            .opacity(dim_alpha)
            .flex_row()
            .items_end()
            .gap(16.0)
            .child(text_block)
            .child(kui_ui::div(ui).w_pct(0.44).min_w(96.0).child(spark_wrap))
    } else {
        var col = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pt(14.0)
            .pb(16.0)
            .opacity(dim_alpha)
            .flex_col()
            .gap(12.0)
            .child(text_block);
        if has_spark_el {
            col = col.child(spark_wrap);
        }
        col
    };

    // Tactile hover / press springs & border blend
    let interactive = it.interactive || it.has_href;
    let is_tile_hovered = sc.has_hovered_tile && bytes_eq(sc.hovered_tile_id, it.id);
    let is_tile_pressed = sc.has_pressed_tile && bytes_eq(sc.pressed_tile_id, it.id);
    let is_tile_selected = sc.showcase_mode && sc.has_selected_showcase && bytes_eq(sc.selected_showcase_id, it.id);

    let hov_amt = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        tile_hov_eid(tile_id),
        if interactive && is_tile_hovered { 1.0 } else { 0.0 },
        0.18,
    ));
    let press_amt = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        tile_prs_eid(tile_id),
        if interactive && is_tile_pressed { 1.0 } else { 0.0 },
        0.11,
    ));
    let dy = -2.0 * hov_amt + 1.6 * press_amt;
    let resolved_border = if is_tile_selected {
        p.blue.opacity(0.48)
    } else {
        kui::pro_mix_color(card_border, card_hover_border, hov_amt)
    };

    var card = kui_ui::div(ui)
        .id_u64(tile_id)
        .w_full()
        .relative()
        .top(dy)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(resolved_border)
        .flex_col();

    if hov_amt > 0.25 && press_amt < 0.5 {
        card = card.shadow_sm();
    } else {
        card = card.shadow(pro_card_shadow_token(dark));
    }

    if interactive {
        let card_role = if it.has_href { kgpui::Role.Link } else { kgpui::Role.Button };
        card = card
            .role(card_role)
            .aria_label(it.label)
            .selected(is_tile_selected)
            .tab_index(0)
            .cursor_pointer()
            .focus_ring(p.focus);
    }

    card = card.child(body_el);

    if it.has_footer && it.footer.len > 0 {
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(footer_line)
                .opacity(dim_alpha)
                .child(
                    kui_ui::text_el(ui, it.footer)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                )
        );
    }

    card
}

fn render_range_segment(
    sc: const StatCard&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dark = p.dark;
    let seg_id = rng_seg_eid(base);
    let r7_id = rng_btn_eid(base, "7d");
    let r30_id = rng_btn_eid(base, "30d");
    let is_30d = bytes_eq(sc.active_range, "30d");
    let active_id = if is_30d { r30_id } else { r7_id };

    let seg_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };
    let pill_fill = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.12) } else { kui_ui::rgb(0xffffff) };
    let pill_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let pill_ready = ui.bounds_of(seg_id).size.width >= 1.0 && ui.bounds_of(active_id).size.height >= 1.0;

    let hov_7 = ui.is_hovered(r7_id);
    let hov_30 = ui.is_hovered(r30_id);
    let prs_7 = ui.control_pressed(r7_id);
    let prs_30 = ui.control_pressed(r30_id);

    var b7 = kui_ui::div(ui)
        .id_u64(r7_id)
        .role(kgpui::Role.RadioButton)
        .aria_label("7D")
        .checked(!is_30d)
        .tab_index(0)
        .h(22.0)
        .px_pad(8.0)
        .relative()
        .top(if prs_7 { 0.75 } else { 0.0 })
        .rounded(5.5)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, "7D")
                .text_size(12.0)
                .font_medium()
                .whitespace_nowrap()
                .text_color(if !is_30d || hov_7 { p.ink } else { p.text })
        );
    if !pill_ready && !is_30d {
        b7 = b7.bg(pill_fill).border_1().border_color(pill_border);
        if !dark { b7 = b7.shadow_sm(); }
    }

    var b30 = kui_ui::div(ui)
        .id_u64(r30_id)
        .role(kgpui::Role.RadioButton)
        .aria_label("30D")
        .checked(is_30d)
        .tab_index(0)
        .h(22.0)
        .px_pad(8.0)
        .relative()
        .top(if prs_30 { 0.75 } else { 0.0 })
        .rounded(5.5)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, "30D")
                .text_size(12.0)
                .font_medium()
                .whitespace_nowrap()
                .text_color(if is_30d || hov_30 { p.ink } else { p.text })
        );
    if !pill_ready && is_30d {
        b30 = b30.bg(pill_fill).border_1().border_color(pill_border);
        if !dark { b30 = b30.shadow_sm(); }
    }

    kui_ui::div(ui)
        .id_u64(seg_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Reporting range", "统计周期"))
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(seg_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, seg_id, active_id, 5.5, pill_fill, pill_border, !dark))
        .child(b7)
        .child(b30)
}

fn render_empty_card(
    sc: const StatCard&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dark = p.dark;
    let card_bg = kui_ui::rgb(if dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let title = kui::tr(ui, "No metric available", "暂无指标数据");
    let desc = kui::tr(
        ui,
        "Connect a metric feed to display headline figures and period deltas.",
        "接入指标数据源后将在此展示核心数值与环比涨跌。",
    );

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(if sc.showcase_mode { 640.0 } else { 320.0 })
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .child(
            kui_ui::div(ui)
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
                        .bg(p.subtle)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 20.0, p.muted))
                )
                .child(
                    kui_ui::text_el(ui, title)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, desc)
                        .text_size(13.0)
                        .text_color(p.muted)
                        .text_center()
                )
        )
}

fn render(sc: StatCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !sc.initialized {
        init_stat_card(sc, if sc.id_str.len > 0 { sc.id_str } else { "stat-card" });
    }
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(if sc.id_str.len > 0 { sc.id_str } else { "stat-card" });

    // Loading shimmer phase
    let phase: f32 = if sc.loading {
        if rm {
            0.25
        } else {
            ui.request_animation_frame();
            let cyc = max(0.0, (kui_ui::now_secs() - sc.started_at) / 1.4);
            (cyc - floor(cyc)) as f32
        }
    } else {
        0.0
    };

    // Empty state
    if sc.empty {
        return render_empty_card(sc, ui, base, p);
    }

    // Keyboard Escape clears showcase selection and spark hover
    if ui.key_pressed_named("Escape") {
        sc.has_selected_showcase = false;
        sc.selected_showcase_id = buf32("");
        if sc.has_hovered_spark {
            let prev_id = sc.hovered_spark_id;
            sc.has_hovered_spark = false;
            sc.hovered_spark_idx = -1;
            sc.push_event(StatCardEvent.SparkHoverChanged {
                card_id: prev_id,
                has_index: false,
                index: -1,
            });
        }
    }

    // Standalone single-card mode
    if !sc.showcase_mode {
        if !sc.loading {
            let single_arr: StatCardItem[1] = [sc.single_item];
            process_tile_interactions(sc, ui, base, single_arr);
        }
        let it_snap = sc.single_item;
        let dimmed = sc.selected_single == 0;
        let tile_el = render_one_tile(sc, ui, base, 0, it_snap, dimmed, phase, p, rm);
        var wrap = kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .max_w(340.0)
            .relative()
            .child(tile_el);
        if sc.toast_msg.len > 0 && sc.toast_timer.started >= 0.0 {
            wrap = wrap.child(kui::pro_timed_toast(ui, toast_eid(base), sc.toast_timer, sc.toast_msg).overlay());
        }
        return wrap;
    }

    // Showcase mode: process 7D / 30D range switch first so same-frame data reflects new range
    if !sc.loading {
        let r7_id = rng_btn_eid(base, "7d");
        let r30_id = rng_btn_eid(base, "30d");
        if ui.was_clicked(r7_id) {
            let _ = sc.set_range("7d");
        }
        if ui.was_clicked(r30_id) {
            let _ = sc.set_range("30d");
        }
    }

    let range_30d = bytes_eq(sc.active_range, "30d");
    let cards: StatCardItem[4] = [
        build_showcase_card(range_30d, 0, zh),
        build_showcase_card(range_30d, 1, zh),
        build_showcase_card(range_30d, 2, zh),
        build_showcase_card(range_30d, 3, zh),
    ];

    if !sc.loading {
        process_tile_interactions(sc, ui, base, cards);
    }

    let d0 = sc.has_selected_showcase && !bytes_eq(sc.selected_showcase_id, cards[0].id);
    let d1 = sc.has_selected_showcase && !bytes_eq(sc.selected_showcase_id, cards[1].id);
    let d2 = sc.has_selected_showcase && !bytes_eq(sc.selected_showcase_id, cards[2].id);
    let d3 = sc.has_selected_showcase && !bytes_eq(sc.selected_showcase_id, cards[3].id);

    let t0 = render_one_tile(sc, ui, base, 0, cards[0], d0, phase, p, rm);
    let t1 = render_one_tile(sc, ui, base, 1, cards[1], d1, phase, p, rm);
    let t2 = render_one_tile(sc, ui, base, 2, cards[2], d2, phase, p, rm);
    let t3 = render_one_tile(sc, ui, base, 3, cards[3], d3, phase, p, rm);

    let title_str: const u8[:] = if sc.has_custom_title {
        sc.showcase_title
    } else {
        kui::tr(ui, "Usage", "用量")
    };

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(640.0)
        .relative()
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(render_range_segment(sc, ui, base, p))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .gap(12.0)
                .child(kui_ui::div(ui).flex_1().min_w(240.0).child(t0))
                .child(kui_ui::div(ui).flex_1().min_w(240.0).child(t1))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .gap(12.0)
                .child(kui_ui::div(ui).flex_1().min_w(240.0).child(t2))
                .child(kui_ui::div(ui).flex_1().min_w(240.0).child(t3))
        );

    if sc.toast_msg.len > 0 && sc.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), sc.toast_timer, sc.toast_msg).overlay());
    }
    root
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: StatCard[16] = [StatCard {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("stat-card"); }
    buf48(str("stat-card-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let sc .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_stat_card(sc, sid);
    }
    sc.render(ui)
}
