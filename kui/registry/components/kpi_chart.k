// KpiChart — Multi-series KPI metric card with rolling headline, directional delta badge,
// clamped Catmull-Rom smooth curves, dual-pass AA strokes, vertical gradient area fill,
// Line/Area morph, continuous pointer scrubbing with gliding crosshair/tooltip, legend solo/toggle,
// and native keyboard navigation.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/kpi_chart.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_kpi_chart;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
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

const MAX_SERIES: i64 = 16;
const MAX_POINTS: i64 = 64;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:kpi-chart:slot0",  "demo:kpi-chart:slot1",
    "demo:kpi-chart:slot2",  "demo:kpi-chart:slot3",
    "demo:kpi-chart:slot4",  "demo:kpi-chart:slot5",
    "demo:kpi-chart:slot6",  "demo:kpi-chart:slot7",
    "demo:kpi-chart:slot8",  "demo:kpi-chart:slot9",
    "demo:kpi-chart:slot10", "demo:kpi-chart:slot11",
    "demo:kpi-chart:slot12", "demo:kpi-chart:slot13",
    "demo:kpi-chart:slot14", "demo:kpi-chart:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "empty-card") }
fn y_ceil_eid(base: u64) -> u64 { eid_key(base, "y-ceil") }
fn style_toggle_eid(base: u64) -> u64 { eid_key(base, "style-toggle") }
fn style_lbl_eid(base: u64) -> u64 { eid_key(base, "style-lbl") }
fn headline_eid(base: u64) -> u64 { eid_key(base, "headline") }
fn delta_badge_eid(base: u64) -> u64 { eid_key(base, "delta-badge") }
fn ctx_cap_eid(base: u64) -> u64 { eid_key(base, "ctx-cap") }
fn plot_eid(base: u64) -> u64 { eid_key(base, "plot") }
fn empty_plot_eid(base: u64) -> u64 { eid_key(base, "empty-plot") }
fn tooltip_eid(base: u64) -> u64 { eid_key(base, "tooltip") }
fn tip_date_eid(base: u64) -> u64 { eid_key(base, "tip-date") }
fn footer_eid(base: u64) -> u64 { eid_key(base, "footer") }
fn legend_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("leg-", sid)) }

// --- UTF-8 Buffer & Byte Helpers ---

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

// --- Public Types (1:1 Rust Parity) ---

// Visual rendering mode for `KpiChart` series curves.
enum KpiChartStyle {
    Line,
    Area,
}

// One plotted channel or segment line inside `KpiChart`.
struct KpiSeries {
    id: u8[..48] = [],
    label: u8[..64] = [],
    color: kgpui::Hsla = kgpui::Hsla { .. },
    values: f64[..64] = [],
    visible: bool = true,
}

// Construct a visible series from `id`, `label`, `color`, and `values`.
fn series_new(
    id: const u8[:],
    label: const u8[:],
    color: kgpui::Hsla,
    values: const f64[:],
) -> KpiSeries {
    var out = KpiSeries {
        id: buf48(id),
        label: buf64(label),
        color: color,
        visible: true,
        ..
    };
    let n = min(values.len, MAX_POINTS);
    var idx: i64 = 0;
    while idx < n {
        out.values.push(values[idx]);
        idx += 1;
    }
    out
}

// Set initial legend visibility for this series.
fn with_visible(s: KpiSeries, visible: bool) -> KpiSeries {
    var out = s;
    out.visible = visible;
    out
}

// Sum all finite values in `values`.
fn sum(s: const KpiSeries&) -> f64 {
    var total: f64 = 0.0;
    var idx: i64 = 0;
    while idx < s.values.len {
        let v = s.values[idx];
        if is_finite(v) {
            total += v;
        }
        idx += 1;
    }
    total
}

// Typed interaction events emitted by `KpiChart`.
enum KpiChartEvent {
    HoverIndexChanged { has_index: bool, index: i64 },
    SeriesToggled { id: u8[..48], visible: bool },
    StyleChanged { style: KpiChartStyle },
}

// --- Compact KPI Number Formatting & Axis Ceiling (1:1 Rust Parity) ---

fn append_u64_dec(out: u8[..64]&, val_in: i64) {
    var v = if val_in < 0 { -val_in } else { val_in };
    var digits: u8[..24] = [];
    if v == 0 {
        digits.push('0');
    } else {
        while v > 0 {
            let d = (v % 10) as u8;
            digits.push('0' + d);
            v = v / 10;
        }
    }
    var idx = digits.len - 1;
    while idx >= 0 {
        if out.len < 64 { out.push(digits[idx]); }
        idx -= 1;
    }
}

fn append_fixed_nonneg(out: u8[..64]&, val_in: f64, decimals_in: i64) {
    let val = if is_finite(val_in) && val_in > 0.0 { val_in } else { 0.0 };
    let decimals = max(0, min(4, decimals_in));
    if decimals == 0 {
        let whole = floor(val + 0.5) as i64;
        append_u64_dec(out, whole);
        return;
    }
    var scale: i64 = 1;
    var d: i64 = 0;
    while d < decimals {
        scale = scale * 10;
        d += 1;
    }
    let scaled = floor(val * scale + 0.5) as i64;
    let whole = scaled / scale;
    let frac = scaled % scale;
    append_u64_dec(out, whole);
    if out.len < 64 { out.push('.'); }
    var div_v = scale / 10;
    while div_v > 0 {
        let dig = ((frac / div_v) % 10) as u8;
        if out.len < 64 { out.push('0' + dig); }
        div_v = div_v / 10;
    }
}

// Format an axis or tooltip number compactly (e.g. "$4.7k", "$6k", "−$2.4k", "$1.5M", "$850").
fn format_kpi_value(value: f64, prefix: const u8[:], suffix: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    if !is_finite(value) {
        let p_take = utf8_clip(prefix, 64 - out.len);
        if p_take > 0 { out.append(prefix[0..p_take]); }
        if out.len < 64 { out.push('0'); }
        let s_take = utf8_clip(suffix, 64 - out.len);
        if s_take > 0 { out.append(suffix[0..s_take]); }
        return out;
    }
    let neg = value < 0.0;
    let av = abs(value);
    if neg {
        // Real Unicode minus U+2212 (UTF-8: E2 88 92) matching Rust "\u{2212}".
        out.append("−");
    }
    let p_take = utf8_clip(prefix, 64 - out.len);
    if p_take > 0 { out.append(prefix[0..p_take]); }

    if av >= 1000000.0 {
        let m = av / 1000000.0;
        let fr = m - floor(m);
        if fr < 0.05 {
            append_fixed_nonneg(out, m, 0);
        } else {
            append_fixed_nonneg(out, m, 1);
        }
        if out.len < 64 { out.push('M'); }
    } else if av >= 1000.0 {
        let k = av / 1000.0;
        let fr = k - floor(k);
        if fr < 0.05 {
            append_fixed_nonneg(out, k, 0);
        } else {
            append_fixed_nonneg(out, k, 1);
        }
        if out.len < 64 { out.push('k'); }
    } else {
        let fr = av - floor(av);
        if fr < 0.05 {
            append_fixed_nonneg(out, av, 0);
        } else {
            append_fixed_nonneg(out, av, 1);
        }
    }

    let s_take = utf8_clip(suffix, 64 - out.len);
    if s_take > 0 { out.append(suffix[0..s_take]); }
    out
}

fn format_rolling_headline(
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    unit_suffix: const u8[:],
    suffix: const u8[:],
) -> u8[..64] {
    var out: u8[..64] = [];
    let safe_v = if is_finite(value) { value } else { 0.0 };
    let dec = max(0, min(4, decimals));
    var scale: f64 = 1.0;
    var d: i64 = 0;
    while d < dec {
        scale = scale * 10.0;
        d += 1;
    }
    let rounded_abs = floor(abs(safe_v) * scale + 0.5);
    let is_neg = safe_v < 0.0 && rounded_abs >= 1.0;
    if is_neg { out.append("−"); }
    let p_take = utf8_clip(prefix, 64 - out.len);
    if p_take > 0 { out.append(prefix[0..p_take]); }
    append_fixed_nonneg(out, abs(safe_v), dec);
    let u_take = utf8_clip(unit_suffix, 64 - out.len);
    if u_take > 0 { out.append(unit_suffix[0..u_take]); }
    let s_take = utf8_clip(suffix, 64 - out.len);
    if s_take > 0 { out.append(suffix[0..s_take]); }
    out
}

fn nice_axis_ceiling(max_val: f64) -> f64 {
    if !is_finite(max_val) || max_val <= 0.0 {
        return 100.0;
    }
    let ten: f64 = 10.0;
    let exp_v: f64 = floor(log10(max_val));
    let exp = pow(ten, exp_v);
    let norm = max_val / exp;
    let step: f64 = if norm <= 1.2 {
        1.2
    } else if norm <= 2.0 {
        2.0
    } else if norm <= 3.0 {
        3.0
    } else if norm <= 4.0 {
        4.0
    } else if norm <= 5.0 {
        5.0
    } else if norm <= 6.0 {
        6.0
    } else if norm <= 8.0 {
        8.0
    } else {
        10.0
    };
    step * exp
}

// --- Clamped Catmull-Rom Spline & Polyline Sampler (1:1 Rust Parity) ---

fn build_smooth_points(pts: const kgpui::Point[:], out: kgpui::Point[>..]&) {
    out.resize(0);
    let n = pts.len;
    if n <= 2 {
        var idx: i64 = 0;
        while idx < n {
            out.push(pts[idx]);
            idx += 1;
        }
        return;
    }
    let subs: i64 = 6;
    var idx: i64 = 0;
    while idx < n - 1 {
        let p0 = if idx == 0 { pts[0] } else { pts[idx - 1] };
        let p1 = pts[idx];
        let p2 = pts[idx + 1];
        let p3 = if idx + 2 < n { pts[idx + 2] } else { pts[n - 1] };
        let x0 = p0.x; let y0 = p0.y;
        let x1 = p1.x; let y1 = p1.y;
        let x2 = p2.x; let y2 = p2.y;
        let x3 = p3.x; let y3 = p3.y;

        let min_y = if y1 < y2 { y1 } else { y2 };
        let max_y = if y1 > y2 { y1 } else { y2 };

        var sub: i64 = 0;
        while sub < subs {
            let t = (sub as f32) / subs;
            let t2 = t * t;
            let t3 = t2 * t;
            let x = 0.5 * (
                (2.0 * x1)
                + (-x0 + x2) * t
                + (2.0 * x0 - 5.0 * x1 + 4.0 * x2 - x3) * t2
                + (-x0 + 3.0 * x1 - 3.0 * x2 + x3) * t3
            );
            let y_raw = 0.5 * (
                (2.0 * y1)
                + (-y0 + y2) * t
                + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t2
                + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t3
            );
            let yc = if y_raw < min_y { min_y } else if y_raw > max_y { max_y } else { y_raw };
            out.push(kgpui::Point { x: x, y: yc });
            sub += 1;
        }
        idx += 1;
    }
    out.push(pts[n - 1]);
}

fn sample_polyline_y(pts: const kgpui::Point[:], target_x: f32) -> f32, bool {
    if pts.len == 0 { return 0.0, false; }
    let first = pts[0];
    let last = pts[pts.len - 1];
    if target_x <= first.x { return first.y, true; }
    if target_x >= last.x { return last.y, true; }
    var idx: i64 = 0;
    while idx + 1 < pts.len {
        let x0 = pts[idx].x;
        let x1 = pts[idx + 1].x;
        if target_x >= x0 && target_x <= x1 {
            let span = max(0.0001, x1 - x0);
            let u = kui_ui::clamp01((target_x - x0) / span);
            let y0 = pts[idx].y;
            let y1 = pts[idx + 1].y;
            return y0 + (y1 - y0) * u, true;
        }
        idx += 1;
    }
    return last.y, true;
}

// --- KpiChart Component Struct ---

struct KpiChart {
    initialized: bool = false,
    id_str: u8[..64] = [],
    title: u8[..96] = [],
    has_headline_override: bool = false,
    headline_override: f64 = 0.0,
    has_delta: bool = false,
    delta: f64 = 0.0,
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    headline_divisor: f64 = 1000.0,
    headline_decimals: i64 = 1,
    headline_unit_suffix: u8[..16] = [],
    labels: u8[..32][..64] = [],
    tooltip_labels: u8[..48][..64] = [],
    series: KpiSeries[..16] = [],
    has_footer: bool = false,
    footer: u8[..96] = [],
    has_default_index: bool = false,
    default_index: i64 = 0,
    has_hovered_index: bool = false,
    hovered_index: i64 = 0,
    has_hovered_series: bool = false,
    hovered_series: u8[..48] = [],
    has_solo_series: bool = false,
    solo_series: u8[..48] = [],
    series_opacities: kui_ui::Slide[..16] = [],
    scrub_x: kui_ui::Slide = kui_ui::Slide {},
    scrub_presence: kui_ui::Slide = kui_ui::Slide {},
    scrub_ready: bool = false,
    area_mix: kui_ui::Slide = kui_ui::Slide {},
    style: KpiChartStyle = KpiChartStyle.Line,
    has_empty_text: bool = false,
    empty_text: u8[..128] = [],
    loading: bool = false,
    empty: bool = false,
    plot_bounds: kui_ui::Bounds = kui_ui::Bounds {},
    plot_was_hovered: bool = false,
    legend_was_hovered: bool = false,
    started_at: f64 = 0.0,
    event_log: KpiChartEvent[..16] = [],
}

fn push_event(chart: KpiChart&, ev: KpiChartEvent) {
    if chart.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < chart.event_log.len {
            chart.event_log[idx] = chart.event_log[idx + 1];
            idx += 1;
        }
        chart.event_log[chart.event_log.len - 1] = ev;
        return;
    }
    chart.event_log.push(ev);
}

fn take_events(chart: KpiChart&) -> KpiChartEvent[..16] {
    let out = chart.event_log;
    chart.event_log.resize(0);
    out
}

fn clear_events(chart: KpiChart&) {
    chart.event_log.resize(0);
}

fn init_kpi_chart(chart: KpiChart&, id: const u8[:]) {
    chart.initialized = true;
    chart.id_str = buf64(id);
    chart.title = buf96("Revenue");
    chart.has_headline_override = true;
    chart.headline_override = 96400.0;
    chart.has_delta = true;
    chart.delta = 7900.0;
    chart.prefix = buf16("$");
    chart.suffix = buf16("");
    chart.headline_divisor = 1000.0;
    chart.headline_decimals = 1;
    chart.headline_unit_suffix = buf16("k");

    chart.labels.resize(0);
    chart.labels.push(buf32("Mar 3"));
    chart.labels.push(buf32("Mar 4"));
    chart.labels.push(buf32("Mar 5"));
    chart.labels.push(buf32("Mar 6"));
    chart.labels.push(buf32("Mar 7"));
    chart.labels.push(buf32("Mar 8"));
    chart.labels.push(buf32("Mar 9"));

    chart.tooltip_labels.resize(0);
    chart.tooltip_labels.push(buf48("Mon, Mar 3"));
    chart.tooltip_labels.push(buf48("Tue, Mar 4"));
    chart.tooltip_labels.push(buf48("Wed, Mar 5"));
    chart.tooltip_labels.push(buf48("Thu, Mar 6"));
    chart.tooltip_labels.push(buf48("Fri, Mar 7"));
    chart.tooltip_labels.push(buf48("Sat, Mar 8"));
    chart.tooltip_labels.push(buf48("Sun, Mar 9"));

    let v0: f64[7] = [4200.0, 4700.0, 3900.0, 4600.0, 5400.0, 5100.0, 5900.0];
    let v1: f64[7] = [3600.0, 3300.0, 4400.0, 4800.0, 4000.0, 4500.0, 4200.0];
    let v2: f64[7] = [1800.0, 2300.0, 2000.0, 1500.0, 2400.0, 2200.0, 2700.0];
    let v3: f64[7] = [1200.0, 1100.0, 1700.0, 2100.0, 1600.0, 1300.0, 1500.0];
    let v4: f64[7] = [ 800.0, 1100.0, 1000.0, 1100.0, 1300.0, 1700.0, 1400.0];

    chart.series.resize(0);
    chart.series.push(series_new("organic", "Organic", kui_ui::rgb(0x4fb0fe), v0));
    chart.series.push(series_new("paid", "Paid ads", kui_ui::rgb(0xee3e9e), v1));
    chart.series.push(series_new("referral", "Referral", kui_ui::rgb(0xa651f0), v2));
    chart.series.push(series_new("direct", "Direct", kui_ui::rgb(0x13b3a0), v3));
    chart.series.push(series_new("partners", "Partners", kui_ui::rgb(0xa3a3a3), v4));

    chart.series_opacities.resize(0);
    var si: i64 = 0;
    while si < chart.series.len {
        chart.series_opacities.push(kui_ui::slide_snappy(if chart.series[si].visible { 1.0 } else { 0.0 }));
        si += 1;
    }

    chart.has_footer = true;
    chart.footer = buf96("Top 5 channels");
    chart.has_default_index = false;
    chart.default_index = 0;
    chart.has_hovered_index = false;
    chart.hovered_index = 0;
    chart.has_hovered_series = false;
    chart.hovered_series.resize(0);
    chart.has_solo_series = false;
    chart.solo_series.resize(0);
    chart.scrub_x = kui_ui::slide_snappy(0.0);
    chart.scrub_presence = kui_ui::slide_snappy(0.0);
    chart.scrub_ready = false;
    chart.area_mix = kui_ui::slide_new(0.0);
    chart.style = KpiChartStyle.Line;
    chart.has_empty_text = false;
    chart.empty_text.resize(0);
    chart.loading = false;
    chart.empty = false;
    chart.plot_bounds = kui_ui::Bounds {};
    chart.plot_was_hovered = false;
    chart.legend_was_hovered = false;
    chart.started_at = kui_ui::now_secs();
    chart.event_log.resize(0);
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

// Create a `KpiChart` preloaded with the 5-channel "Revenue" ($96.4k, + $7.9k) dataset.
fn new(id: const u8[:] = "kpi-chart") -> KpiChart {
    var chart = KpiChart {};
    init_kpi_chart(chart, id);
    chart
}

// Set the metric heading above the headline number.
fn with_title(chart: KpiChart, title: const u8[:]) -> KpiChart {
    var out = chart;
    out.title = buf96(title);
    out
}

// Set an explicit baseline total (when all series are visible); toggling series scales proportionally.
fn with_headline(chart: KpiChart, total: f64) -> KpiChart {
    var out = chart;
    out.has_headline_override = true;
    out.headline_override = total;
    out
}

// Set or clear the period-over-period change badge (`with_delta(7900.0)` -> "+ $7.9k", `with_delta(0.0, false)` -> hidden).
fn with_delta(chart: KpiChart, delta: f64, enabled: bool = true) -> KpiChart {
    var out = chart;
    out.has_delta = enabled;
    out.delta = if enabled { delta } else { 0.0 };
    out
}

// Configure value prefix/suffix and headline divisor (`1000.0`, `1`, `"k"` -> "$96.4k").
fn with_format(
    chart: KpiChart,
    prefix: const u8[:],
    suffix: const u8[:],
    headline_divisor: f64,
    headline_decimals: i64,
    headline_unit_suffix: const u8[:],
) -> KpiChart {
    var out = chart;
    out.prefix = buf16(prefix);
    out.suffix = buf16(suffix);
    out.headline_divisor = if abs(headline_divisor) > 0.000000001 { headline_divisor } else { 1.0 };
    out.headline_decimals = max(0, min(4, headline_decimals));
    out.headline_unit_suffix = buf16(headline_unit_suffix);
    out
}

// Set X-axis point labels (first, middle, and last render along the axis).
fn with_labels(chart: KpiChart, labels: const (const u8[:])[:]) -> KpiChart {
    var out = chart;
    out.labels.resize(0);
    let n = min(labels.len, MAX_POINTS);
    var idx: i64 = 0;
    while idx < n {
        out.labels.push(buf32(labels[idx]));
        idx += 1;
    }
    out
}

// Set longer date headings used inside the floating tooltip.
fn with_tooltip_labels(chart: KpiChart, labels: const (const u8[:])[:]) -> KpiChart {
    var out = chart;
    out.tooltip_labels.resize(0);
    let n = min(labels.len, MAX_POINTS);
    var idx: i64 = 0;
    while idx < n {
        out.tooltip_labels.push(buf48(labels[idx]));
        idx += 1;
    }
    out
}

// Replace the plotted `KpiSeries` collection.
fn with_series(chart: KpiChart, series: const KpiSeries[:]) -> KpiChart {
    var out = chart;
    out.has_headline_override = false;
    out.headline_override = 0.0;
    out.series.resize(0);
    out.series_opacities.resize(0);
    let n = min(series.len, MAX_SERIES);
    var idx: i64 = 0;
    while idx < n {
        out.series.push(series[idx]);
        out.series_opacities.push(kui_ui::slide_snappy(if series[idx].visible { 1.0 } else { 0.0 }));
        idx += 1;
    }
    out.has_hovered_series = false;
    out.hovered_series.resize(0);
    out.has_solo_series = false;
    out.solo_series.resize(0);
    out
}

// Set the caption text inside the card footer (empty clears footer).
fn with_footer(chart: KpiChart, footer: const u8[:]) -> KpiChart {
    var out = chart;
    if footer.len > 0 {
        out.has_footer = true;
        out.footer = buf96(footer);
    } else {
        out.has_footer = false;
        out.footer.resize(0);
    }
    out
}

// Keep a specific point index highlighted while idle (pass negative value to clear).
fn with_default_index(chart: KpiChart, index: i64) -> KpiChart {
    var out = chart;
    if index >= 0 {
        out.has_default_index = true;
        out.default_index = index;
    } else {
        out.has_default_index = false;
        out.default_index = 0;
    }
    out
}

// Choose `KpiChartStyle.Line` or `KpiChartStyle.Area`.
fn with_style(chart: KpiChart, style: KpiChartStyle) -> KpiChart {
    var out = chart;
    out.style = style;
    let init_mix: f32 = match style {
        Line => 0.0,
        Area => 1.0,
    };
    out.area_mix.reset(init_mix);
    out
}

// Customize the message displayed inside the plot when all values are empty or zero.
fn with_empty_text(chart: KpiChart, text: const u8[:]) -> KpiChart {
    var out = chart;
    out.has_empty_text = true;
    out.empty_text = buf128(text);
    out
}

// Render skeleton placeholders while data loads.
fn with_loading(chart: KpiChart, loading: bool) -> KpiChart {
    var out = chart;
    out.loading = loading;
    out
}

// Render the empty-card state.
fn with_empty(chart: KpiChart, empty: bool) -> KpiChart {
    var out = chart;
    out.empty = empty;
    out
}

// --- Domain Methods (1:1 Rust Parity) ---

fn point_count(chart: const KpiChart&) -> i64 {
    var from_series: i64 = 0;
    var idx: i64 = 0;
    while idx < chart.series.len {
        if chart.series[idx].values.len > from_series {
            from_series = chart.series[idx].values.len;
        }
        idx += 1;
    }
    if chart.labels.len == 0 {
        return from_series;
    }
    chart.labels.len
}

// Return the currently inspected point index (hovered or `default_index`), or -1 when idle.
fn active_index(chart: const KpiChart&) -> i64 {
    let count = chart.point_count();
    if count <= 0 { return -1; }
    if chart.has_hovered_index {
        return min(max(0, chart.hovered_index), count - 1);
    }
    if chart.has_default_index {
        return min(max(0, chart.default_index), count - 1);
    }
    -1
}

// Toggle visibility of a series by `id`, keeping at least one series visible.
fn toggle_series(chart: KpiChart&, id: const u8[:]) -> bool {
    var vis_count: i64 = 0;
    var idx: i64 = 0;
    while idx < chart.series.len {
        if chart.series[idx].visible { vis_count += 1; }
        idx += 1;
    }
    idx = 0;
    while idx < chart.series.len {
        if bytes_eq(chart.series[idx].id, id) {
            if chart.series[idx].visible && vis_count <= 1 {
                return false;
            }
            let next_vis = !chart.series[idx].visible;
            chart.series[idx].visible = next_vis;
            if !next_vis && chart.has_solo_series && bytes_eq(chart.solo_series, id) {
                chart.has_solo_series = false;
                chart.solo_series.resize(0);
            }
            push_event(chart, KpiChartEvent.SeriesToggled {
                id: chart.series[idx].id,
                visible: next_vis,
            });
            return true;
        }
        idx += 1;
    }
    false
}

fn toggle_solo_series(chart: KpiChart&, id: const u8[:]) {
    var idx: i64 = 0;
    while idx < chart.series.len {
        if bytes_eq(chart.series[idx].id, id) {
            if !chart.series[idx].visible {
                let _ = chart.toggle_series(id);
            }
            break;
        }
        idx += 1;
    }
    if chart.has_solo_series && bytes_eq(chart.solo_series, id) {
        chart.has_solo_series = false;
        chart.solo_series.resize(0);
    } else {
        chart.has_solo_series = true;
        chart.solo_series = buf48(id);
    }
}

fn spotlight_series_index(chart: const KpiChart&) -> i64 {
    if chart.has_hovered_series {
        var idx: i64 = 0;
        while idx < chart.series.len {
            if chart.series[idx].visible && bytes_eq(chart.series[idx].id, chart.hovered_series) {
                return idx;
            }
            idx += 1;
        }
    }
    if chart.has_solo_series {
        var idx: i64 = 0;
        while idx < chart.series.len {
            if chart.series[idx].visible && bytes_eq(chart.series[idx].id, chart.solo_series) {
                return idx;
            }
            idx += 1;
        }
    }
    -1
}

// Sum finite values across all currently visible series (scaling baseline headline_override proportionally).
fn visible_total(chart: const KpiChart&) -> f64 {
    var raw_all: f64 = 0.0;
    var raw_vis: f64 = 0.0;
    var all_vis = true;
    var idx: i64 = 0;
    while idx < chart.series.len {
        let s_sum = chart.series[idx].sum();
        raw_all += s_sum;
        if chart.series[idx].visible {
            raw_vis += s_sum;
        } else {
            all_vis = false;
        }
        idx += 1;
    }
    if chart.has_headline_override && raw_all > 0.000000001 {
        if all_vis {
            return chart.headline_override;
        }
        return chart.headline_override * (raw_vis / raw_all);
    }
    raw_vis
}

fn bucket_or_period_total(chart: const KpiChart&, active_idx: i64) -> f64 {
    let spot = chart.spotlight_series_index();
    if active_idx >= 0 {
        var total: f64 = 0.0;
        var idx: i64 = 0;
        while idx < chart.series.len {
            if chart.series[idx].visible && (spot < 0 || spot == idx) {
                if active_idx < chart.series[idx].values.len {
                    let v = chart.series[idx].values[active_idx];
                    if is_finite(v) {
                        total += v;
                    }
                }
            }
            idx += 1;
        }
        return total;
    }
    if spot >= 0 && spot < chart.series.len {
        var raw_all: f64 = 0.0;
        var idx: i64 = 0;
        while idx < chart.series.len {
            raw_all += chart.series[idx].sum();
            idx += 1;
        }
        let s_sum = chart.series[spot].sum();
        if chart.has_headline_override && raw_all > 0.000000001 {
            return chart.headline_override * (s_sum / raw_all);
        }
        return s_sum;
    }
    chart.visible_total()
}

fn visible_delta(chart: const KpiChart&) -> f64, bool {
    if !chart.has_delta {
        return 0.0, false;
    }
    let spot = chart.spotlight_series_index();
    var raw_all: f64 = 0.0;
    var raw_vis: f64 = 0.0;
    var all_vis = true;
    var idx: i64 = 0;
    while idx < chart.series.len {
        let s_sum = chart.series[idx].sum();
        raw_all += s_sum;
        if !chart.series[idx].visible {
            all_vis = false;
        } else if spot < 0 || spot == idx {
            raw_vis += s_sum;
        }
        idx += 1;
    }
    if raw_all > 0.000000001 && (!all_vis || spot >= 0) {
        return chart.delta * (raw_vis / raw_all), true;
    }
    return chart.delta, true
}

fn set_scrub_index(chart: KpiChart&, next_idx: i64, rm: bool = false) {
    let next_has = next_idx >= 0;
    if chart.has_hovered_index == next_has && (!next_has || chart.hovered_index == next_idx) {
        return;
    }
    let n = chart.point_count();
    if next_has && n > 0 {
        let clamped = min(max(0, next_idx), n - 1);
        let denom = max(1, n - 1) as f32;
        let frac = clamped / denom;
        if !chart.scrub_ready || rm {
            chart.scrub_x.reset(frac);
            chart.scrub_ready = true;
        } else {
            chart.scrub_x.set(frac, rm);
        }
        chart.scrub_presence.set(1.0, rm);
    } else {
        chart.scrub_presence.set(0.0, rm);
        let cur_p, _ = chart.scrub_presence.value(rm);
        if cur_p < 0.04 {
            chart.scrub_ready = false;
        }
    }
    chart.has_hovered_index = next_has;
    chart.hovered_index = if next_has { next_idx } else { 0 };
    push_event(chart, KpiChartEvent.HoverIndexChanged {
        has_index: next_has,
        index: chart.hovered_index,
    });
}

fn set_style(chart: KpiChart&, next_style: KpiChartStyle) {
    if chart.style == next_style { return; }
    chart.style = next_style;
    push_event(chart, KpiChartEvent.StyleChanged { style: next_style });
}

fn toggle_style(chart: KpiChart&) {
    let next = match chart.style {
        Line => KpiChartStyle.Area,
        Area => KpiChartStyle.Line,
    };
    chart.set_style(next);
}

// --- Shared Visual Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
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

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);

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

fn build_delta_badge(
    ui: kui_ui::Ui&,
    base: u64,
    diff: f64,
    prefix: const u8[:],
    suffix: const u8[:],
    dark: bool,
) -> kui_ui::El {
    let up = diff >= 0.0;
    let dbg = if up {
        if dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.14) }
        else { kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.10) }
    } else {
        if dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.14) }
        else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.09) }
    };
    let dfg = if up {
        if dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) }
    } else {
        if dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) }
    };
    let sign: const u8[:] = if up { "+ " } else { "− " };
    let val_str = format_kpi_value(abs(diff), prefix, suffix);
    let formatted = str(sign, val_str);
    kui_ui::div(ui)
        .id_u64(delta_badge_eid(base))
        .h(20.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(dbg)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(12.0)
                .font_medium()
                .text_color(dfg)
                .whitespace_nowrap()
        )
}

// --- Loop-Bearing Extracted Helpers (`const T[:]` + `while` for libtcc -O2 safety) ---

fn emit_vertical_gradient_area(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    vis_len: i64,
    bh: f32,
    color: kgpui::Hsla,
    top_alpha: f32,
) {
    if vis_len < 2 || top_alpha <= 0.001 { return; }
    var min_y = pts[0].y;
    var k: i64 = 1;
    while k < vis_len {
        if pts[k].y < min_y { min_y = pts[k].y; }
        k += 1;
    }
    let span_y = max(1.0, bh - min_y);
    let rg = kgpui::color_channels(color);
    let start_v = dl.begin_tris();
    k = 0;
    while k + 1 < vis_len {
        let p0 = pts[k];
        let p1 = pts[k + 1];
        let a0 = top_alpha * kui_ui::clamp01((bh - p0.y) / span_y);
        let a1 = top_alpha * kui_ui::clamp01((bh - p1.y) / span_y);
        // Two Gouraud triangles reproduce the exact linear vertical gradient (top_alpha -> 0.0).
        dl.vertices.push(kui_ui::PathVertex { x: p0.x, y: p0.y, r: rg.r, g: rg.g, b: rg.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: p1.x, y: p1.y, r: rg.r, g: rg.g, b: rg.b, a: a1 });
        dl.vertices.push(kui_ui::PathVertex { x: p1.x, y: bh,   r: rg.r, g: rg.g, b: rg.b, a: 0.0 });

        dl.vertices.push(kui_ui::PathVertex { x: p0.x, y: p0.y, r: rg.r, g: rg.g, b: rg.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: p1.x, y: bh,   r: rg.r, g: rg.g, b: rg.b, a: 0.0 });
        dl.vertices.push(kui_ui::PathVertex { x: p0.x, y: bh,   r: rg.r, g: rg.g, b: rg.b, a: 0.0 });
        k += 1;
    }
    dl.end_tris(start_v);
}

fn build_plot_canvas(
    ui: kui_ui::Ui&,
    series: const KpiSeries[:],
    alphas: const f32[:],
    bw: f32,
    bh: f32,
    plot_has_data: bool,
    animated_ceil: f64,
    draw_reveal: f32,
    area_alpha_mix: f32,
    spot_idx: i64,
    scrub_alpha: f32,
    guide_frac: f32,
    line: kgpui::Hsla,
    guide_c: kgpui::Hsla,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if bw > 4.0 && bh > 4.0 {
        // Exact 3 horizontal gridlines aligned with Y-axis ticks (top, middle, bottom).
        let grid_ys: f32[3] = [0.0, bh * 0.5, bh - 1.0];
        var gi: i64 = 0;
        while gi < 3 {
            pb.reset();
            pb.add_rect(0.0, grid_ys[gi], bw, 1.0);
            pb.fill_into(dl, line);
            gi += 1;
        }

        if plot_has_data {
            // Flat pool of smoothed curves for curve-riding crosshair dots.
            var curve_pool: kgpui::Point[>..] = [];
            var curve_start: i64[>..] = [];
            var curve_len: i64[>..] = [];

            var raw_pts: kgpui::Point[>..] = [];
            var smooth: kgpui::Point[>..] = [];

            var si: i64 = 0;
            while si < series.len {
                let s = series[si];
                let alpha = if si < alphas.len { alphas[si] } else { 0.0 };
                if alpha <= 0.005 || s.values.len < 2 {
                    curve_start.push(0);
                    curve_len.push(0);
                    si += 1;
                    continue;
                }

                raw_pts.resize(0);
                let vc = s.values.len;
                let denom = max(1, vc - 1) as f32;
                var vi: i64 = 0;
                while vi < vc {
                    let v = s.values[vi];
                    let fv = if is_finite(v) { v } else { 0.0 };
                    let tx = vi / denom;
                    let ratio = kui_ui::clamp01((fv / animated_ceil) as f32);
                    let ty = 1.0 - ratio;
                    raw_pts.push(kgpui::Point {
                        x: tx * bw,
                        y: 2.0 + ty * (bh - 4.0),
                    });
                    vi += 1;
                }

                build_smooth_points(raw_pts, smooth);
                let s_len = smooth.len;
                let vis_raw = (ceil((s_len - 1) * draw_reveal) as i64) + 1;
                let vis_len = min(s_len, max(2, vis_raw));

                // Soft vertical gradient area wash (0.18 * alpha * area_alpha_mix -> 0.0).
                if area_alpha_mix > 0.005 {
                    emit_vertical_gradient_area(
                        dl,
                        smooth,
                        vis_len,
                        bh,
                        s.color,
                        0.18 * alpha * area_alpha_mix,
                    );
                }

                // Dual-pass AA stroke: outer soft halo (stroke_w + 1.5 @ 0.22) + crisp core (1.65 / 2.15).
                let is_spot = spot_idx == si;
                let stroke_w: f32 = if is_spot { 2.15 } else { 1.65 };
                pb.reset();
                var pi: i64 = 0;
                while pi < vis_len {
                    if pi == 0 {
                        pb.move_to(smooth[pi]);
                    } else {
                        pb.line_to(smooth[pi]);
                    }
                    pi += 1;
                }
                pb.stroke_into(dl, stroke_w + 1.5, s.color.opacity(alpha * 0.22), true);
                pb.stroke_into(dl, stroke_w, s.color.opacity(alpha), true);

                let c_st = curve_pool.len;
                pi = 0;
                while pi < s_len {
                    curve_pool.push(smooth[pi]);
                    pi += 1;
                }
                curve_start.push(c_st);
                curve_len.push(s_len);
                si += 1;
            }

            // Gliding vertical crosshair & curve-riding ringed dots.
            if scrub_alpha > 0.01 {
                let gx = kui_ui::clamp01(guide_frac) * bw;
                pb.reset();
                pb.add_rect(gx, -4.0, 1.0, bh + 4.0);
                pb.fill_into(dl, guide_c.opacity(scrub_alpha));

                si = 0;
                while si < series.len {
                    let s_alpha = (if si < alphas.len { alphas[si] } else { 0.0 }) * scrub_alpha;
                    if s_alpha <= 0.05 || curve_len[si] < 2 {
                        si += 1;
                        continue;
                    }
                    let c_lo = curve_start[si];
                    let c_hi = c_lo + curve_len[si];
                    let gy, ok = sample_polyline_y(curve_pool[c_lo..c_hi], gx);
                    if !ok {
                        si += 1;
                        continue;
                    }
                    let is_spot = spot_idx == si;
                    let halo_r: f32 = if is_spot { 6.2 } else { 5.5 };
                    let inner_r: f32 = if is_spot { 4.25 } else { 3.75 };
                    pb.reset();
                    pb.add_circle(gx, gy, halo_r, 18);
                    pb.fill_into(dl, card_bg.opacity(scrub_alpha));
                    pb.reset();
                    pb.add_circle(gx, gy, inner_r, 16);
                    pb.fill_into(dl, series[si].color.opacity(s_alpha));
                    si += 1;
                }
            }
        }
    }

    kui_ui::canvas_el(ui, max(1.0, bw), max(1.0, bh), dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

fn build_tooltip_overlay(
    ui: kui_ui::Ui&,
    base: u64,
    series: const KpiSeries[:],
    alphas: const f32[:],
    active_idx: i64,
    head_lbl: const u8[:],
    prefix: const u8[:],
    suffix: const u8[:],
    bw: f32,
    guide_frac: f32,
    scrub_alpha: f32,
    pop_bg: kgpui::Hsla,
    line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var rows = kui_ui::div(ui)
        .w_full()
        .mt(4.0)
        .pt(4.0)
        .border_t_1()
        .border_color(line)
        .flex_col()
        .gap(1.0);

    var si: i64 = 0;
    while si < series.len {
        let s = series[si];
        if !s.visible {
            si += 1;
            continue;
        }
        let val: f64 = if active_idx >= 0 && active_idx < s.values.len {
            s.values[active_idx]
        } else {
            0.0
        };
        let raw_a = if si < alphas.len { alphas[si] } else { 1.0 };
        let row_alpha = kui_ui::clampf(raw_a, 0.32, 1.0);
        let val_str = format_kpi_value(val, prefix, suffix);

        let row = kui_ui::div(ui)
            .w_full()
            .h(20.0)
            .opacity(row_alpha)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(s.color))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .child(
                        kui_ui::text_el(ui, s.label)
                            .text_size(12.0)
                            .text_color(p.text)
                            .truncate()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .pl(12.0)
                    .flex_none()
                    .child(
                        kui_ui::text_el(ui, val_str)
                            .text_size(12.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
            );
        rows = rows.child(row);
        si += 1;
    }

    let tip_w: f32 = 166.0;
    let tip = kui_ui::div(ui)
        .w(tip_w)
        .px_pad(10.0)
        .py_pad(7.0)
        .rounded(10.0)
        .bg(pop_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .child(kui::pro_swap_label(ui, tip_date_eid(base), head_lbl, 13.0, p.strong, true))
        .child(rows);

    let flip_left = guide_frac > 0.5;
    let x_px = guide_frac * bw;
    let tip_left = if flip_left {
        max(0.0, x_px - tip_w - 12.0)
    } else {
        min(max(0.0, bw - tip_w), x_px + 12.0)
    };

    kui_ui::div(ui)
        .id_u64(tooltip_eid(base))
        .absolute()
        .overlay()
        .top(-8.0 + 3.0 * (1.0 - scrub_alpha))
        .left(tip_left)
        .opacity(scrub_alpha)
        .child(tip)
}

fn build_legend_wrap(
    ui: kui_ui::Ui&,
    base: u64,
    series: const KpiSeries[:],
    alphas: const f32[:],
    has_solo: bool,
    solo_id: const u8[:],
    spot_idx: i64,
    wash: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var wrap = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(5.0);
    var si: i64 = 0;
    while si < series.len {
        let s = series[si];
        let vis = s.visible;
        let sw_c = s.color;
        let is_solo = has_solo && bytes_eq(solo_id, s.id);
        let is_spot = spot_idx == si;
        let sa = if si < alphas.len { alphas[si] } else { if vis { 1.0 } else { 0.0 } };
        let pill_alpha: f32 = if !vis {
            0.38
        } else {
            kui_ui::clampf(0.45 + 0.55 * sa, 0.45, 1.0)
        };
        let rest_bg = if is_solo {
            kui::pro_mix_color(kgpui::transparent_black(), sw_c, if p.dark { 0.18 } else { 0.11 })
        } else {
            kgpui::transparent_black()
        };
        let hov_bg = kui::pro_mix_color(wash, sw_c, if p.dark { 0.22 } else { 0.14 });
        let rest_bdr = if is_solo {
            sw_c.opacity(0.42)
        } else {
            kgpui::transparent_black()
        };
        let hov_bdr = sw_c.opacity(0.32);

        let lbl_color = if is_spot { p.strong } else if vis { p.text } else { p.muted };
        let lbl_wt = if is_spot { kui_ui::FontWeight.SemiBold } else { kui_ui::FontWeight.Medium };
        let pill_content = kui_ui::div(ui)
            .h_full()
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(sw_c))
            .child(
                kui_ui::text_el(ui, s.label)
                    .text_size(11.5)
                    .font_weight(lbl_wt)
                    .text_color(lbl_color)
                    .whitespace_nowrap()
            );

        let pill = build_tactile_btn(
            ui,
            legend_eid(base, s.id),
            s.label,
            6.0,
            rest_bg,
            hov_bg,
            rest_bdr,
            hov_bdr,
            is_solo,
            pill_content,
            p,
            rm,
        ).h(23.0).opacity(pill_alpha);

        wrap = wrap.child(pill);
        si += 1;
    }
    wrap
}

fn is_chart_focused(chart: const KpiChart&, ui: const kui_ui::Ui&, base: u64) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    if f == base || f == style_toggle_eid(base) || f == plot_eid(base) {
        return true;
    }
    var idx: i64 = 0;
    while idx < chart.series.len {
        if f == legend_eid(base, chart.series[idx].id) {
            return true;
        }
        idx += 1;
    }
    false
}

fn build_loading_card(
    chart: const KpiChart&,
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    var phase: f32 = 0.25;
    if !rm {
        ui.request_animation_frame();
        let cyc = max(0.0, ((kui_ui::now_secs() - chart.started_at) as f32) / 1.4);
        phase = cyc - floor(cyc);
    }
    kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 15.0, 4.0, phase))
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 108.0, 28.0, 6.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 20.0, 5.0, phase))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 420.0, 128.0, 6.0, phase).w_full().max_w(420.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 180.0, 14.0, 4.0, phase))
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let title = kui::tr(ui, "No KPI series", "暂无指标序列");
    let caption = kui::tr(
        ui,
        "Provide at least one metric series to plot daily performance.",
        "请传入至少一条时间序列以绘制趋势曲线。",
    );
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .child(
            kui_ui::div(ui)
                .id_u64(empty_card_eid(base))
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
                        .flex_none()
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
                    kui_ui::text_el(ui, title)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::div(ui)
                        .max_w(320.0)
                        .child(
                            kui_ui::text_el(ui, caption)
                                .text_size(13.0)
                                .line_height(19.0)
                                .text_color(p.muted)
                                .text_center()
                        )
                )
        )
}

// --- Main Render Pipeline ---

fn render(chart: KpiChart&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !chart.initialized {
        init_kpi_chart(chart, "kpi-chart");
    }
    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(chart.id_str);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let pop_bg = if dark { kui_ui::rgb(0x252527) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let guide_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.04) };

    if chart.loading {
        return build_loading_card(chart, ui, base, card_bg, card_border, rm);
    }

    if chart.empty {
        return build_empty_card(ui, base, card_bg, card_border, p);
    }

    // Phase 1: Pre-render same-frame interactions (style toggle, legend solo/toggle/hover,
    // continuous mouse scrubbing across plot bounds, and native keyboard navigation).
    if ui.was_clicked(style_toggle_eid(base)) {
        chart.toggle_style();
    }

    var hov_leg_idx: i64 = -1;
    var li: i64 = 0;
    while li < chart.series.len {
        let lid = legend_eid(base, chart.series[li].id);
        if ui.was_clicked(lid) {
            let clicked_id = chart.series[li].id;
            chart.toggle_solo_series(clicked_id);
        } else if ui.was_right_clicked(lid) {
            let rclicked_id = chart.series[li].id;
            let _ = chart.toggle_series(rclicked_id);
        }
        if ui.is_hovered(lid) {
            hov_leg_idx = li;
        }
        li += 1;
    }
    if hov_leg_idx >= 0 {
        chart.has_hovered_series = true;
        chart.hovered_series = chart.series[hov_leg_idx].id;
        chart.legend_was_hovered = true;
    } else if chart.legend_was_hovered {
        chart.legend_was_hovered = false;
        chart.has_hovered_series = false;
        chart.hovered_series.resize(0);
    }

    // Continuous mouse-move scrubbing across measured plot bounds.
    let plot_b = ui.bounds_of(plot_eid(base));
    if plot_b.size.width > 4.0 && plot_b.size.height > 4.0 {
        chart.plot_bounds = plot_b;
    }
    let pe = plot_eid(base);
    let te = tooltip_eid(base);
    let plot_hover_ok = ui.hovered_eid == pe || ui.hovered_eid == te || ui.hovered_eid == base || ui.hovered_eid == 0;
    let inside_plot = plot_b.size.width > 4.0
        && plot_b.size.height > 4.0
        && plot_b.contains(ui.mouse_pos)
        && plot_hover_ok;
    if inside_plot {
        if !chart.plot_was_hovered || ui.has_mouse_move() {
            let n = chart.point_count();
            if n >= 2 {
                let bw_m = max(1.0, plot_b.size.width);
                let rel_x = kui_ui::clampf(ui.mouse_pos.x - plot_b.origin.x, 0.0, bw_m);
                let raw_i = floor((rel_x / bw_m) * (n - 1) + 0.5) as i64;
                let idx = min(n - 1, max(0, raw_i));
                chart.set_scrub_index(idx, rm);
            }
        }
        chart.plot_was_hovered = true;
    } else if chart.plot_was_hovered {
        chart.plot_was_hovered = false;
        if chart.has_hovered_index {
            chart.set_scrub_index(-1, rm);
        }
    }

    // Native keyboard scrubbing (Left / Right / Escape).
    if is_chart_focused(chart, ui, base) {
        let n = chart.point_count();
        if n > 0 {
            if ui.key_pressed_named("Left") {
                let cur = chart.active_index();
                let next = if cur >= 0 { max(0, cur - 1) } else { n - 1 };
                chart.set_scrub_index(next, rm);
            } else if ui.key_pressed_named("Right") {
                let cur = chart.active_index();
                let next = if cur >= 0 { min(n - 1, cur + 1) } else { 0 };
                chart.set_scrub_index(next, rm);
            } else if ui.key_pressed_named("Escape") {
                if chart.has_hovered_index || chart.has_solo_series {
                    chart.has_solo_series = false;
                    chart.solo_series.resize(0);
                    chart.set_scrub_index(-1, rm);
                }
            }
        }
    }

    // Phase 2: Compute mount curve reveal, Y-ceiling spring, per-series opacities,
    // Line <-> Area morph, and gliding scrub crosshair/presence springs.
    let draw_reveal: f32 = if rm {
        1.0
    } else {
        let age = max(0.0, (kui_ui::now_secs() - chart.started_at) as f32);
        if age < 0.72 {
            ui.request_animation_frame();
            kui::pro_ease(kui_ui::clamp01(age / 0.72))
        } else {
            1.0
        }
    };

    let n_pts = chart.point_count();
    var raw_max: f64 = 0.0;
    var si: i64 = 0;
    while si < chart.series.len {
        if chart.series[si].visible {
            var vi: i64 = 0;
            while vi < chart.series[si].values.len {
                let v = chart.series[si].values[vi];
                if is_finite(v) && v > raw_max {
                    raw_max = v;
                }
                vi += 1;
            }
        }
        si += 1;
    }
    let plot_has_data = n_pts >= 2 && raw_max > 0.0;
    let target_ceil = nice_axis_ceiling(raw_max);
    let anim_ceil_f = kui::pro_spring_f32(ui, y_ceil_eid(base), target_ceil as f32, 0.34, rm);
    let animated_ceil: f64 = max(1.0, anim_ceil_f as f64);

    // Sync per-series Slide::snappy opacity springs (1.0 normal/spot vs 0.22 dimmed vs 0.0 hidden).
    while chart.series_opacities.len < chart.series.len {
        let next_i = chart.series_opacities.len;
        chart.series_opacities.push(kui_ui::slide_snappy(if chart.series[next_i].visible { 1.0 } else { 0.0 }));
    }
    if chart.series_opacities.len > chart.series.len {
        chart.series_opacities.resize(chart.series.len);
    }

    let spot_idx = chart.spotlight_series_index();
    var series_alphas: f32[..16] = [];
    si = 0;
    while si < chart.series.len {
        let target_a: f32 = if !chart.series[si].visible {
            0.0
        } else if spot_idx >= 0 {
            if spot_idx == si { 1.0 } else { 0.22 }
        } else {
            1.0
        };
        chart.series_opacities[si].set(target_a, rm);
        let a_val, a_moving = chart.series_opacities[si].value(rm);
        if a_moving { ui.request_animation_frame(); }
        series_alphas.push(kui_ui::clamp01(a_val));
        si += 1;
    }

    let area_target: f32 = match chart.style {
        Line => 0.0,
        Area => 1.0,
    };
    chart.area_mix.duration(area_target, 0.26, rm);
    let area_val, area_moving = chart.area_mix.value(rm);
    if area_moving { ui.request_animation_frame(); }
    let area_alpha_mix = kui_ui::clamp01(area_val);

    let active_idx = chart.active_index();
    if active_idx >= 0 && n_pts > 0 {
        let target_frac = (active_idx as f32) / max(1, n_pts - 1);
        if !chart.scrub_ready || rm {
            chart.scrub_x.reset(target_frac);
            chart.scrub_ready = true;
        } else {
            chart.scrub_x.set(target_frac, rm);
        }
        chart.scrub_presence.set(1.0, rm);
    } else {
        chart.scrub_presence.set(0.0, rm);
    }

    let gx_val, gx_moving = chart.scrub_x.value(rm);
    let sp_val, sp_moving = chart.scrub_presence.value(rm);
    if gx_moving || sp_moving { ui.request_animation_frame(); }
    let guide_frac = kui_ui::clamp01(gx_val);
    let scrub_alpha = kui_ui::clamp01(sp_val);
    if active_idx < 0 && scrub_alpha < 0.04 {
        chart.scrub_ready = false;
    }

    // Phase 3: Dynamic rolling headline, directional delta badge (omitted on idx == 0!), and inline context caption.
    let eff_idx: i64 = if plot_has_data { active_idx } else { -1 };
    let shown_total = chart.bucket_or_period_total(eff_idx);
    let headline_scaled = shown_total / chart.headline_divisor;
    let rolled_val, roll_dy = kui::pro_rolling_value(ui, headline_eid(base), headline_scaled);
    let headline_txt = format_rolling_headline(
        rolled_val,
        chart.headline_decimals,
        chart.prefix,
        chart.headline_unit_suffix,
        chart.suffix,
    );

    var show_delta = false;
    var delta_val: f64 = 0.0;
    if eff_idx >= 0 {
        if eff_idx > 0 {
            let prev_tot = chart.bucket_or_period_total(eff_idx - 1);
            delta_val = shown_total - prev_tot;
            show_delta = true;
        }
        // Explicitly omitted when eff_idx == 0 (matches kpi_chart.rs L886-888).
    } else {
        let vd, has_vd = chart.visible_delta();
        show_delta = has_vd;
        delta_val = vd;
    }

    var ctx_cap: u8[..64] = [];
    if eff_idx >= 0 {
        if eff_idx < chart.tooltip_labels.len && chart.tooltip_labels[eff_idx].len > 0 {
            ctx_cap = buf64(chart.tooltip_labels[eff_idx]);
        } else if eff_idx < chart.labels.len && chart.labels[eff_idx].len > 0 {
            ctx_cap = buf64(chart.labels[eff_idx]);
        }
    } else if spot_idx >= 0 && spot_idx < chart.series.len {
        ctx_cap = chart.series[spot_idx].label;
    }

    // Single compact Line / Area tactile style toggle button (h=24, matches kpi_chart.rs L944-980).
    let style_lbl = match chart.style {
        Line => kui::tr(ui, "Line", "折线"),
        Area => kui::tr(ui, "Area", "面积"),
    };
    let style_toggle = build_tactile_btn(
        ui,
        style_toggle_eid(base),
        kui::tr(ui, "Toggle line or area fill", "切换折线或面积填充"),
        6.0,
        kgpui::transparent_black(),
        wash,
        line,
        p.line_strong,
        chart.style == KpiChartStyle.Area,
        kui_ui::div(ui)
            .h_full()
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_swap_label(ui, style_lbl_eid(base), style_lbl, 11.5, p.text, true)),
        p,
        rm,
    ).h(24.0);

    // Phase 4: Plot area (measured width, 3 aligned gridlines & Y ticks, Catmull-Rom dual-pass AA curves,
    // gradient area wash, crosshair/dots, "No data yet" overlay, and floating tooltip).
    let plot_h: f32 = 128.0;
    var plot_w: f32 = 384.0;
    if plot_b.size.width > 4.0 {
        plot_w = plot_b.size.width;
    } else {
        let est_card = min(460.0, max(180.0, ui.viewport_w - 32.0));
        plot_w = max(120.0, est_card - 76.0);
        // Request one convergence frame when first mounted before bounds are known.
        ui.request_animation_frame();
    }

    let top_tick = format_kpi_value(target_ceil, chart.prefix, chart.suffix);
    let mid_tick = format_kpi_value(target_ceil * 0.5, chart.prefix, chart.suffix);
    let bot_tick = str(chart.prefix, "0", chart.suffix);

    let series_snap = chart.series;
    let plot_canvas = build_plot_canvas(
        ui,
        series_snap,
        series_alphas,
        plot_w,
        plot_h,
        plot_has_data,
        animated_ceil,
        draw_reveal,
        area_alpha_mix,
        spot_idx,
        scrub_alpha,
        guide_frac,
        line,
        guide_c,
        card_bg,
    );

    var plot_box = kui_ui::div(ui)
        .id_u64(pe)
        .w_full()
        .flex_none()
        .h(plot_h)
        .relative()
        .cursor(if plot_has_data { kgpui::CursorStyle.Crosshair } else { kgpui::CursorStyle.Arrow })
        .child(plot_canvas);

    if !plot_has_data {
        let empty_msg: const u8[:] = if chart.has_empty_text {
            chart.empty_text
        } else {
            kui::tr(ui, "No data yet", "暂无数据")
        };
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .id_u64(empty_plot_eid(base))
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
    } else if eff_idx >= 0 {
        var head_lbl: u8[..64] = [];
        if eff_idx < chart.tooltip_labels.len && chart.tooltip_labels[eff_idx].len > 0 {
            head_lbl = buf64(chart.tooltip_labels[eff_idx]);
        } else if eff_idx < chart.labels.len && chart.labels[eff_idx].len > 0 {
            head_lbl = buf64(chart.labels[eff_idx]);
        } else {
            head_lbl = buf64(str("Day ", eff_idx + 1));
        }
        plot_box = plot_box.child(
            build_tooltip_overlay(
                ui,
                base,
                series_snap,
                series_alphas,
                eff_idx,
                head_lbl,
                chart.prefix,
                chart.suffix,
                plot_w,
                guide_frac,
                scrub_alpha,
                pop_bg,
                line,
                p,
            )
        );
    }

    // X-axis row (first, middle if >= 3, last if >= 2).
    var x_axis = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .h(16.0)
        .flex_row()
        .items_center()
        .justify_between();
    if chart.labels.len > 0 {
        x_axis = x_axis.child(
            kui_ui::text_el(ui, chart.labels[0])
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    if chart.labels.len >= 3 {
        let mid_i = chart.labels.len / 2;
        x_axis = x_axis.child(
            kui_ui::text_el(ui, chart.labels[mid_i])
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    if chart.labels.len >= 2 {
        x_axis = x_axis.child(
            kui_ui::text_el(ui, chart.labels[chart.labels.len - 1])
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }

    // Phase 5: Assemble upper body + footer/legend band.
    var headline_row = kui_ui::div(ui)
        .mt(6.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .relative()
                .top(if rm { 0.0 } else { roll_dy })
                .child(
                    kui_ui::text_el(ui, headline_txt)
                        .text_size(24.0)
                        .line_height(28.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                )
        );
    if show_delta {
        headline_row = headline_row.child(build_delta_badge(ui, base, delta_val, chart.prefix, chart.suffix, dark));
    }
    if ctx_cap.len > 0 {
        headline_row = headline_row.child(kui::pro_swap_label(ui, ctx_cap_eid(base), ctx_cap, 12.0, p.muted, true));
    }

    let y_axis = kui_ui::div(ui)
        .w(32.0)
        .h(plot_h)
        .flex_none()
        .flex_col()
        .justify_between()
        .items_end()
        .child(kui_ui::text_el(ui, top_tick).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, mid_tick).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, bot_tick).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap());

    let plot_band = kui_ui::div(ui)
        .w_full()
        .mt(18.0)
        .flex_row()
        .items_start()
        .gap(10.0)
        .child(y_axis)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(8.0)
                .child(plot_box)
                .child(x_axis)
        );

    let header_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(
                    kui_ui::text_el(ui, chart.title)
                        .text_size(15.0)
                        .line_height(24.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate()
                )
        )
        .child(style_toggle);

    let upper = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(14.0)
        .pb(12.0)
        .flex_col()
        .child(header_row)
        .child(headline_row)
        .child(plot_band);

    let legend_wrap = build_legend_wrap(
        ui,
        base,
        series_snap,
        series_alphas,
        chart.has_solo_series,
        chart.solo_series,
        spot_idx,
        wash,
        p,
        rm,
    );

    var footer_band = kui_ui::div(ui)
        .id_u64(footer_eid(base))
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0);
    if chart.has_footer && chart.footer.len > 0 {
        footer_band = footer_band.child(
            kui_ui::text_el(ui, chart.footer)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    footer_band = footer_band.child(legend_wrap);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(chart.title)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .flex_col()
        .child(upper)
        .child(footer_band)
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: KpiChart[16] = [KpiChart {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("kpi-chart"); }
    buf48(str("kpi-chart-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let chart .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_kpi_chart(chart, sid);
    }
    chart.render(ui)
}
