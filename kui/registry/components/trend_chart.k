// TrendChart — Versatile time-series trend chart (`Line`, `Area`, `Bar`, `Sparkline`)
// with period-over-period overlays, resampled morphing, and synchronized multi-chart scrubbing.
// 1:1 source-level, visual, animation, and interaction pure-K port of upstream KUI:
//   - registry/src/components/trend_chart.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_trend_chart;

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
import primitives.presentation;
import primitives.plot;
import components.pro_chrome;

const MAX_POINTS: i64 = 64;
const MAX_SERIES: i64 = 8;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:trend-chart:slot0",  "demo:trend-chart:slot1",
    "demo:trend-chart:slot2",  "demo:trend-chart:slot3",
    "demo:trend-chart:slot4",  "demo:trend-chart:slot5",
    "demo:trend-chart:slot6",  "demo:trend-chart:slot7",
    "demo:trend-chart:slot8",  "demo:trend-chart:slot9",
    "demo:trend-chart:slot10", "demo:trend-chart:slot11",
    "demo:trend-chart:slot12", "demo:trend-chart:slot13",
    "demo:trend-chart:slot14", "demo:trend-chart:slot15",
];

// --- Public Enums & Data Types (1:1 Rust Parity) ---

// Visual geometry drawn from the same `TrendSeries` data in `TrendChart`.
enum TrendVariant {
    Line,
    Area,
    Bar,
    Sparkline,
}

fn variant_key(v: TrendVariant) -> const u8[:] {
    match v {
        Line => "line",
        Area => "area",
        Bar => "bar",
        Sparkline => "sparkline",
    }
}

// Axis visibility configuration for `TrendChart`.
enum TrendAxisMode {
    Both,
    XOnly,
    None,
}

// Optional finite f64 value (`present == false` leaves a clean line/area gap).
struct TrendValue {
    value: f64 = 0.0,
    present: bool = false,
}

fn trend_some(v: f64) -> TrendValue {
    if is_finite(v) {
        return TrendValue { value: v, present: true };
    }
    TrendValue { value: 0.0, present: false }
}

fn trend_none() -> TrendValue {
    TrendValue { value: 0.0, present: false }
}

// Optional f32 sample used for resampled morphing and curve-riding scrub markers.
struct OptF32 {
    val: f32 = 0.0,
    some: bool = false,
}

fn opt_f32_some(v: f32) -> OptF32 {
    if is_finite(v) {
        return OptF32 { val: v, some: true };
    }
    OptF32 { val: 0.0, some: false }
}

fn opt_f32_none() -> OptF32 {
    OptF32 { val: 0.0, some: false }
}

// Single current-period or previous-period series plotted by `TrendChart`.
struct TrendSeries {
    id: u8[..32] = [],
    label: u8[..48] = [],
    values: TrendValue[..64] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    previous: bool = false,
}

// Typed interaction events emitted by `TrendChart`.
enum TrendChartEvent {
    IndexChanged { has_index: bool, index: i64 },
    VariantChanged { variant: TrendVariant },
    RangeChanged { range: u8[..16] },
}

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

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn vseg_eid(base: u64) -> u64 { eid_key(base, "vseg") }
fn rseg_eid(base: u64) -> u64 { eid_key(base, "rseg") }
fn vbtn_eid(base: u64, v: TrendVariant) -> u64 { eid_key(base, str("vbtn-", variant_key(v))) }
fn rbtn_eid(base: u64, rid: const u8[:]) -> u64 { eid_key(base, str("rbtn-", rid)) }
fn plot_spec_eid(base: u64, slot_key: const u8[:]) -> u64 { eid_key(base, slot_key) }
fn plot_root_eid(base: u64, slot_key: const u8[:]) -> u64 { eid_key(plot_spec_eid(base, slot_key), "plot") }
fn tip_head_eid(base: u64, slot_key: const u8[:]) -> u64 { eid_key(plot_spec_eid(base, slot_key), "tip-head") }
fn spark_card_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("scard-", sid)) }
fn main_card_eid(base: u64) -> u64 { eid_key(base, "main-card") }

// --- TrendSeries Constructors & Builders (1:1 Rust Parity) ---

// Construct a current-period series from finite f64 values.
fn series_new(id: const u8[:], label: const u8[:], values: const f64[:]) -> TrendSeries {
    var out = TrendSeries {
        id: buf32(id),
        label: buf48(label),
        values: [],
        has_color: false,
        color: kgpui::Hsla { .. },
        previous: false,
    };
    var idx: i64 = 0;
    while idx < values.len && out.values.len < MAX_POINTS {
        out.values.push(trend_some(values[idx]));
        idx += 1;
    }
    out
}

// Construct a series with explicit `TrendValue` gaps.
fn series_with_gaps(id: const u8[:], label: const u8[:], values: const TrendValue[:]) -> TrendSeries {
    var out = TrendSeries {
        id: buf32(id),
        label: buf48(label),
        values: [],
        has_color: false,
        color: kgpui::Hsla { .. },
        previous: false,
    };
    var idx: i64 = 0;
    while idx < values.len && out.values.len < MAX_POINTS {
        let item = values[idx];
        if item.present && is_finite(item.value) {
            out.values.push(TrendValue { value: item.value, present: true });
        } else {
            out.values.push(trend_none());
        }
        idx += 1;
    }
    out
}

// Alias matching Rust `TrendSeries::with_gaps`.
fn with_gaps(id: const u8[:], label: const u8[:], values: const TrendValue[:]) -> TrendSeries {
    series_with_gaps(id, label, values)
}

// Override the series stroke or bar color.
fn with_color(s: TrendSeries, color: kgpui::Hsla) -> TrendSeries {
    var out = s;
    out.has_color = true;
    out.color = color;
    out
}

// Mark this series as the prior-period baseline (dashed stroke / faint bar).
fn with_previous(s: TrendSeries, previous: bool) -> TrendSeries {
    var out = s;
    out.previous = previous;
    out
}

// --- Number Formatting & Axis Domain Math (1:1 Rust Parity) ---

fn format_fixed_nonneg(av: f64, decimals_in: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe_v = if is_finite(av) && av > 0.0 { av } else { 0.0 };
    let dec = max(0, min(6, decimals_in));
    var scale: i64 = 1;
    var di: i64 = 0;
    while di < dec {
        scale *= 10;
        di += 1;
    }
    let scaled: i64 = floor(safe_v * scale + 0.5) as i64;
    let whole: i64 = scaled / scale;
    let frac: i64 = scaled % scale;
    var rev: u8[..24] = [];
    if whole == 0 {
        rev.push('0');
    } else {
        var tmp = whole;
        while tmp > 0 {
            rev.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
        }
    }
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }
    if dec > 0 {
        out.push('.');
        var fdigs: u8[..8] = [];
        var ftmp = frac;
        var fi: i64 = 0;
        while fi < dec {
            fdigs.push(('0' + (ftmp % 10)) as u8);
            ftmp /= 10;
            fi += 1;
        }
        var fj = dec - 1;
        while fj >= 0 {
            out.push(fdigs[fj]);
            fj -= 1;
        }
    }
    out
}

// Format a trend point or axis value compactly with prefix/suffix (matches `trend_chart.rs`).
fn format_trend_number(val: f64, prefix: const u8[:], suffix: const u8[:], decimals: i64) -> u8[..48] {
    if !is_finite(val) {
        return buf48(str(prefix, "0", suffix));
    }
    let neg = val < 0.0;
    let av = if neg { -val } else { val };
    let sign: const u8[:] = if neg { "−" } else { "" };
    if suffix.len == 0 && av >= 1000000.0 {
        let m = av / 1000000.0;
        let m_str = if m >= 100.0 { format_fixed_nonneg(m, 0) } else { format_fixed_nonneg(m, 1) };
        return buf48(str(sign, prefix, m_str, "M"));
    }
    if suffix.len == 0 && av >= 1000.0 && decimals == 0 {
        let k = av / 1000.0;
        let k_fract = k - floor(k);
        let k_str = if abs(k_fract) < 0.05 { format_fixed_nonneg(k, 0) } else { format_fixed_nonneg(k, 1) };
        return buf48(str(sign, prefix, k_str, "k"));
    }
    let num = format_fixed_nonneg(av, decimals);
    buf48(str(sign, prefix, num, suffix))
}

fn pow10_floor_pos(v: f64) -> f64 {
    let base = max(abs(v), 1.0);
    var exp: f64 = 1.0;
    while exp < 1.0e300 && exp * 10.0 <= base {
        exp *= 10.0;
    }
    exp
}

// Exact axis domain calculation supporting zero-anchor and zoomed rates (matches `trend_chart.rs`).
fn compute_axis_domain(series: const TrendSeries[:], zero_anchor: bool) -> f64, f64, bool {
    var min_v: f64 = 1.0e308;
    var max_v: f64 = -1.0e308;
    var found = false;
    var si: i64 = 0;
    while si < series.len {
        let cur_s = series[si];
        var vi: i64 = 0;
        while vi < cur_s.values.len {
            let tv = cur_s.values[vi];
            if tv.present && is_finite(tv.value) {
                if !found {
                    min_v = tv.value;
                    max_v = tv.value;
                    found = true;
                } else {
                    if tv.value < min_v { min_v = tv.value; }
                    if tv.value > max_v { max_v = tv.value; }
                }
            }
            vi += 1;
        }
        si += 1;
    }
    if !found || (abs(min_v) < 1.0e-9 && abs(max_v) < 1.0e-9) {
        return 0.0, 100.0, false;
    }
    if zero_anchor {
        let lo = min(min_v, 0.0);
        let hi_raw = max(max_v, 0.0);
        let exp = pow10_floor_pos(hi_raw);
        let norm = hi_raw / exp;
        let step: f64 = if norm <= 1.2 {
            1.2
        } else if norm <= 2.0 {
            2.0
        } else if norm <= 2.5 {
            2.5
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
        let hi = max(step * exp, lo + 1.0e-3);
        return lo, hi, true;
    }
    let span = max(max(max_v - min_v, abs(max_v) * 0.08), 1.0e-3);
    let pad_v = span * 0.14;
    return min_v - pad_v, max_v + pad_v, true;
}

// Linearly resample an optional series to `target_len` points for smooth 7D <-> 30D morphing.
fn resample_opt_series(src: const OptF32[:], target_len: i64) -> OptF32[..64] {
    var out: OptF32[..64] = [];
    let len = min(MAX_POINTS, max(0, target_len));
    if len == 0 { return out; }
    if src.len == 0 {
        var idx: i64 = 0;
        while idx < len {
            out.push(opt_f32_none());
            idx += 1;
        }
        return out;
    }
    if src.len == len {
        var idx: i64 = 0;
        while idx < len {
            out.push(src[idx]);
            idx += 1;
        }
        return out;
    }
    if src.len == 1 || len == 1 {
        var idx: i64 = 0;
        while idx < len {
            out.push(src[0]);
            idx += 1;
        }
        return out;
    }
    let denom_out = (len - 1) as f32;
    let max_src = (src.len - 1) as f32;
    var idx: i64 = 0;
    while idx < len {
        let pos = (idx / denom_out) * max_src;
        let i0 = min(src.len - 1, max(0, floor(pos) as i64));
        let i1 = min(src.len - 1, i0 + 1);
        let frac = pos - i0;
        let a = src[i0];
        let b = src[i1];
        if a.some && b.some {
            out.push(opt_f32_some(a.val + (b.val - a.val) * frac));
        } else if a.some && !b.some && frac < 0.5 {
            out.push(a);
        } else if !a.some && b.some && frac >= 0.5 {
            out.push(b);
        } else {
            out.push(opt_f32_none());
        }
        idx += 1;
    }
    out
}

// Sample an optional series at normalized fraction `frac` in [0, 1] for curve-riding dots.
fn sample_opt_series_at(vals: const OptF32[:], frac: f32) -> OptF32 {
    if vals.len == 0 { return opt_f32_none(); }
    if vals.len == 1 { return vals[0]; }
    let pos = kui_ui::clamp01(frac) * (vals.len - 1);
    let i0 = min(vals.len - 1, max(0, floor(pos) as i64));
    let i1 = min(vals.len - 1, i0 + 1);
    let u = pos - i0;
    let a = vals[i0];
    let b = vals[i1];
    if a.some && b.some {
        return opt_f32_some(a.val + (b.val - a.val) * u);
    }
    if a.some && !b.some && u < 0.5 { return a; }
    if !a.some && b.some && u >= 0.5 { return b; }
    opt_f32_none()
}

// --- Internal Morph State Structs ---

struct OptF32Series {
    pts: OptF32[..64] = [],
}

struct MainMorphState {
    initialized: bool = false,
    from_series: OptF32Series[..8] = [],
    to_series: OptF32Series[..8] = [],
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

struct SparkMorphState {
    initialized: bool = false,
    from_pts: OptF32[..64] = [],
    to_pts: OptF32[..64] = [],
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn opt_pts_eq(lhs: const OptF32[:], rhs: const OptF32[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        let a = lhs[idx];
        let b = rhs[idx];
        if a.some != b.some { return false; }
        if a.some && abs(a.val - b.val) > 0.0001 { return false; }
        idx += 1;
    }
    true
}

fn opt_series_list_eq(lhs: const OptF32Series[:], rhs: const OptF32Series[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var si: i64 = 0;
    while si < lhs.len {
        if !opt_pts_eq(lhs[si].pts, rhs[si].pts) { return false; }
        si += 1;
    }
    true
}

fn series_to_opt_f32(series: const TrendSeries[:]) -> OptF32Series[..8] {
    var out: OptF32Series[..8] = [];
    var si: i64 = 0;
    while si < series.len && out.len < MAX_SERIES {
        var row = OptF32Series { pts: [] };
        let src = series[si];
        var vi: i64 = 0;
        while vi < src.values.len && row.pts.len < MAX_POINTS {
            let tv = src.values[vi];
            if tv.present && is_finite(tv.value) {
                row.pts.push(opt_f32_some(tv.value as f32));
            } else {
                row.pts.push(opt_f32_none());
            }
            vi += 1;
        }
        out.push(row);
        si += 1;
    }
    out
}

fn blend_opt_pts(fa: const OptF32[:], fb: const OptF32[:], t: f32) -> OptF32[..64] {
    var out: OptF32[..64] = [];
    let len = min(fa.len, fb.len);
    var idx: i64 = 0;
    while idx < len {
        let a = fa[idx];
        let b = fb[idx];
        if a.some && b.some {
            out.push(opt_f32_some(a.val + (b.val - a.val) * t));
        } else {
            out.push(b);
        }
        idx += 1;
    }
    out
}

fn advance_main_morph(
    ms: MainMorphState&,
    target: const OptF32Series[:],
    ui: kui_ui::Ui&,
    rm: bool,
) -> OptF32Series[..8], f32 {
    if !ms.initialized {
        ms.from_series.resize(0);
        ms.to_series.resize(0);
        var si: i64 = 0;
        while si < target.len && si < MAX_SERIES {
            ms.from_series.push(target[si]);
            ms.to_series.push(target[si]);
            si += 1;
        }
        ms.clock.stop();
        ms.initialized = true;
    } else if !opt_series_list_eq(ms.to_series, target) {
        let cur_age = ms.clock.age(rm);
        let cur_t = if rm { 1.0 } else { kui::pro_ease(kui_ui::clamp01(cur_age / 0.32)) };
        var next_from: OptF32Series[..8] = [];
        var si: i64 = 0;
        while si < target.len && si < MAX_SERIES {
            let tlen = target[si].pts.len;
            let fa = if si < ms.from_series.len {
                resample_opt_series(ms.from_series[si].pts, tlen)
            } else {
                target[si].pts
            };
            let fb = if si < ms.to_series.len {
                resample_opt_series(ms.to_series[si].pts, tlen)
            } else {
                target[si].pts
            };
            next_from.push(OptF32Series { pts: blend_opt_pts(fa, fb, cur_t) });
            si += 1;
        }
        ms.from_series = next_from;
        ms.to_series.resize(0);
        si = 0;
        while si < target.len && si < MAX_SERIES {
            ms.to_series.push(target[si]);
            si += 1;
        }
        ms.clock.restart(rm);
    }

    let age2, active = ms.clock.time(0.32, rm);
    if active { ui.request_animation_frame(); }
    let t = if rm { 1.0 } else { kui::pro_ease(kui_ui::clamp01(age2 / 0.32)) };

    if t >= 0.999 || ms.from_series.len != ms.to_series.len {
        return ms.to_series, t;
    }
    var morphed: OptF32Series[..8] = [];
    var si: i64 = 0;
    while si < ms.to_series.len {
        morphed.push(OptF32Series { pts: blend_opt_pts(ms.from_series[si].pts, ms.to_series[si].pts, t) });
        si += 1;
    }
    return morphed, t;
}

fn advance_spark_morph(
    sm: SparkMorphState&,
    target: const OptF32[:],
    ui: kui_ui::Ui&,
    rm: bool,
) -> OptF32[..64], f32 {
    if !sm.initialized {
        sm.from_pts.resize(0);
        sm.to_pts.resize(0);
        var idx: i64 = 0;
        while idx < target.len && idx < MAX_POINTS {
            sm.from_pts.push(target[idx]);
            sm.to_pts.push(target[idx]);
            idx += 1;
        }
        sm.clock.stop();
        sm.initialized = true;
    } else if !opt_pts_eq(sm.to_pts, target) {
        let cur_age = sm.clock.age(rm);
        let cur_t = if rm { 1.0 } else { kui::pro_ease(kui_ui::clamp01(cur_age / 0.32)) };
        let fa = resample_opt_series(sm.from_pts, target.len);
        let fb = resample_opt_series(sm.to_pts, target.len);
        sm.from_pts = blend_opt_pts(fa, fb, cur_t);
        sm.to_pts.resize(0);
        var idx: i64 = 0;
        while idx < target.len && idx < MAX_POINTS {
            sm.to_pts.push(target[idx]);
            idx += 1;
        }
        sm.clock.restart(rm);
    }

    let age2, active = sm.clock.time(0.32, rm);
    if active { ui.request_animation_frame(); }
    let t = if rm { 1.0 } else { kui::pro_ease(kui_ui::clamp01(age2 / 0.32)) };
    if t >= 0.999 || sm.from_pts.len != sm.to_pts.len {
        return sm.to_pts, t;
    }
    return blend_opt_pts(sm.from_pts, sm.to_pts, t), t;
}

// --- Showcase Dataset (Exact Match to `trend_chart.rs` L1449-1509) ---

struct ShowcaseData {
    labels: u8[..32][..64] = [],
    tip_labels: u8[..48][..64] = [],
    spend_cur: f64[..64] = [],
    spend_prev: f64[..64] = [],
    tokens: f64[..64] = [],
    reqs: f64[..64] = [],
    cpr: f64[..64] = [],
}

fn showcase_dataset(range: const u8[:]) -> ShowcaseData {
    var out = ShowcaseData {};
    if bytes_eq(range, "30d") {
        let sc: f64[14] = [690.0, 740.0, 680.0, 810.0, 845.0, 790.0, 880.0, 835.0, 910.0, 940.0, 895.0, 975.0, 1020.0, 1060.0];
        let sp: f64[14] = [580.0, 610.0, 595.0, 640.0, 675.0, 660.0, 705.0, 690.0, 735.0, 760.0, 745.0, 790.0, 815.0, 840.0];
        let tk: f64[14] = [64.0, 70.0, 66.0, 74.0, 78.0, 72.0, 81.0, 77.0, 84.0, 88.0, 82.0, 91.0, 95.0, 99.0];
        let rq: f64[14] = [36.0, 39.0, 37.0, 42.0, 44.0, 41.0, 46.0, 43.0, 48.0, 50.0, 47.0, 52.0, 54.0, 56.0];
        let cp: f64[14] = [19.1, 18.9, 18.4, 19.3, 19.2, 19.0, 18.8, 19.4, 18.7, 18.6, 18.9, 18.5, 18.4, 18.3];
        var idx: i64 = 0;
        while idx < 14 {
            let day = (idx + 1) * 2;
            out.labels.push(buf32(str("Feb ", day)));
            out.tip_labels.push(buf48(str("Feb ", day, ", 2026")));
            out.spend_cur.push(sc[idx]);
            out.spend_prev.push(sp[idx]);
            out.tokens.push(tk[idx]);
            out.reqs.push(rq[idx]);
            out.cpr.push(cp[idx]);
            idx += 1;
        }
        return out;
    }
    let lbls: (const u8[:])[7] = ["Mar 3", "Mar 4", "Mar 5", "Mar 6", "Mar 7", "Mar 8", "Mar 9"];
    let tips: (const u8[:])[7] = [
        "Tue, Mar 3", "Wed, Mar 4", "Thu, Mar 5", "Fri, Mar 6", "Sat, Mar 7", "Sun, Mar 8", "Mon, Mar 9",
    ];
    let sc: f64[7] = [435.0, 412.0, 365.0, 428.0, 392.0, 354.0, 475.0];
    let sp: f64[7] = [378.0, 356.0, 342.0, 368.0, 349.0, 331.0, 394.0];
    let tk: f64[7] = [40.3, 38.1, 33.9, 39.4, 36.2, 32.8, 44.0];
    let rq: f64[7] = [20.2, 21.4, 18.6, 22.1, 19.8, 18.9, 23.6];
    let cp: f64[7] = [21.58, 19.25, 19.62, 19.36, 19.79, 18.73, 20.12];
    var idx: i64 = 0;
    while idx < 7 {
        out.labels.push(buf32(lbls[idx]));
        out.tip_labels.push(buf48(tips[idx]));
        out.spend_cur.push(sc[idx]);
        out.spend_prev.push(sp[idx]);
        out.tokens.push(tk[idx]);
        out.reqs.push(rq[idx]);
        out.cpr.push(cp[idx]);
        idx += 1;
    }
    out
}

// --- Primary `TrendChart` State Struct ---

struct TrendChart {
    initialized: bool = false,
    id_str: u8[..64] = [],
    showcase_mode: bool = true,
    showcase_range: u8[..16] = [],
    variant: TrendVariant = TrendVariant.Area,
    has_axis: bool = false,
    axis: TrendAxisMode = TrendAxisMode.Both,
    zero: bool = true,
    tooltip: bool = true,
    has_height: bool = false,
    height: f32 = 152.0,
    aria_label: u8[..64] = [],
    labels: u8[..32][..64] = [],
    tooltip_labels: u8[..48][..64] = [],
    series: TrendSeries[..8] = [],
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    decimals: i64 = 0,
    has_controlled: bool = false,
    controlled_index: i64 = -1,
    default_index: i64 = -1,
    hovered_index: i64 = -1,
    pointer_scrubbing: bool = false,
    has_empty_text: bool = false,
    empty_text: u8[..64] = [],
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    plot_bounds: kui_ui::Bounds[4] = [kui_ui::Bounds {}; 4],
    main_morph: MainMorphState = MainMorphState {},
    spark_morph: SparkMorphState[3] = [SparkMorphState {}; 3],
    // Diagnostic snapshots updated each render for motion/layout verification.
    last_mount_reveal: f32 = 0.0,
    last_morph_t: f32[4] = [1.0, 1.0, 1.0, 1.0],
    last_area_t: f32 = 1.0,
    last_bar_t: f32 = 0.0,
    last_guide_frac: f32 = 0.0,
    last_scrub_alpha: f32 = 0.0,
    last_bar_spot: f32 = 0.0,
    last_tip_x: f32[4] = [0.0, 0.0, 0.0, 0.0],
    last_tip_alpha: f32[4] = [0.0, 0.0, 0.0, 0.0],
    last_anim_min: f32[4] = [0.0, 0.0, 0.0, 0.0],
    last_anim_max: f32[4] = [100.0, 100.0, 100.0, 100.0],
    event_log: TrendChartEvent[..16] = [],
}

// --- Event & Initialization Helpers ---

fn push_event(chart: TrendChart&, ev: TrendChartEvent) {
    if chart.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < chart.event_log.len {
            chart.event_log[idx] = chart.event_log[idx + 1];
            idx += 1;
        }
        chart.event_log.resize(MAX_EVENTS - 1);
    }
    chart.event_log.push(ev);
}

fn clear_events(chart: TrendChart&) {
    chart.event_log.resize(0);
}

fn init_trend_chart(chart: TrendChart&, id: const u8[:]) {
    let ds = showcase_dataset("7d");
    chart.initialized = true;
    chart.id_str = buf64(id);
    chart.showcase_mode = true;
    chart.showcase_range = buf16("7d");
    chart.variant = TrendVariant.Area;
    chart.has_axis = false;
    chart.axis = TrendAxisMode.Both;
    chart.zero = true;
    chart.tooltip = true;
    chart.has_height = false;
    chart.height = 152.0;
    chart.aria_label = buf64("Trend chart");
    chart.labels = ds.labels;
    chart.tooltip_labels = ds.tip_labels;
    chart.series.resize(0);
    chart.series.push(series_new("cur", "This period", ds.spend_cur));
    chart.series.push(series_new("prev", "Last period", ds.spend_prev).with_previous(true));
    chart.prefix = buf16("$");
    chart.suffix = buf16("");
    chart.decimals = 0;
    chart.has_controlled = false;
    chart.controlled_index = -1;
    chart.default_index = -1;
    chart.hovered_index = -1;
    chart.pointer_scrubbing = false;
    chart.has_empty_text = false;
    chart.empty_text = buf64("");
    chart.loading = false;
    chart.empty = false;
    chart.started_at = kui_ui::now_secs();
    var bi: i64 = 0;
    while bi < 4 {
        chart.plot_bounds[bi] = kui_ui::Bounds {};
        chart.last_morph_t[bi] = 1.0;
        chart.last_tip_x[bi] = 0.0;
        chart.last_tip_alpha[bi] = 0.0;
        chart.last_anim_min[bi] = 0.0;
        chart.last_anim_max[bi] = 100.0;
        bi += 1;
    }
    chart.main_morph = MainMorphState {};
    chart.spark_morph[0] = SparkMorphState {};
    chart.spark_morph[1] = SparkMorphState {};
    chart.spark_morph[2] = SparkMorphState {};
    chart.last_mount_reveal = 0.0;
    chart.last_area_t = 1.0;
    chart.last_bar_t = 0.0;
    chart.last_guide_frac = 0.0;
    chart.last_scrub_alpha = 0.0;
    chart.last_bar_spot = 0.0;
    chart.event_log.resize(0);
}

// --- Public Constructors, Builders & Methods (1:1 Rust Parity) ---

// Create a `TrendChart` displaying the synchronized "AI spend" 4-chart showcase.
fn new(id: const u8[:] = "trend-chart") -> TrendChart {
    var chart = TrendChart {};
    init_trend_chart(chart, id);
    chart
}

// Create a borderless standalone `TrendChart` ready to embed inside any custom card or layout.
fn standalone(id: const u8[:]) -> TrendChart {
    var chart = new(id);
    chart.showcase_mode = false;
    chart.variant = TrendVariant.Line;
    chart
}

// Switch into standalone chart mode and select `Line`, `Area`, `Bar`, or `Sparkline`.
fn with_variant(chart: TrendChart, variant: TrendVariant) -> TrendChart {
    var out = chart;
    out.showcase_mode = false;
    out.variant = variant;
    out
}

// Keep showcase mode active while setting the initial primary chart variant.
fn with_showcase_variant(chart: TrendChart, variant: TrendVariant) -> TrendChart {
    var out = chart;
    out.variant = variant;
    out
}

// Switch into standalone chart mode and supply X-axis point labels.
fn with_labels(chart: TrendChart, labels: const u8[:][:]) -> TrendChart {
    var out = chart;
    out.showcase_mode = false;
    out.labels.resize(0);
    var idx: i64 = 0;
    while idx < labels.len && out.labels.len < MAX_POINTS {
        out.labels.push(buf32(labels[idx]));
        idx += 1;
    }
    out
}

// Supply longer tooltip header labels (falling back to `labels`).
fn with_tooltip_labels(chart: TrendChart, labels: const u8[:][:]) -> TrendChart {
    var out = chart;
    out.tooltip_labels.resize(0);
    var idx: i64 = 0;
    while idx < labels.len && out.tooltip_labels.len < MAX_POINTS {
        out.tooltip_labels.push(buf48(labels[idx]));
        idx += 1;
    }
    out
}

// Switch into standalone chart mode and replace the plotted `TrendSeries`.
fn with_series(chart: TrendChart, series: const TrendSeries[:]) -> TrendChart {
    var out = chart;
    out.showcase_mode = false;
    out.series.resize(0);
    var idx: i64 = 0;
    while idx < series.len && out.series.len < MAX_SERIES {
        out.series.push(series[idx]);
        idx += 1;
    }
    out
}

// Configure value prefix, suffix, and decimal precision (`"$", "", 0` -> `"$435"`).
fn with_format(chart: TrendChart, prefix: const u8[:], suffix: const u8[:], decimals: i64) -> TrendChart {
    var out = chart;
    out.prefix = buf16(prefix);
    out.suffix = buf16(suffix);
    out.decimals = max(0, min(6, decimals));
    out
}

// Override the plot height in pixels (`152px` default, `40px` for `Sparkline`).
fn with_height(chart: TrendChart, height: f32) -> TrendChart {
    var out = chart;
    out.has_height = true;
    out.height = kui_ui::clampf(height, 28.0, 420.0);
    out
}

// Configure axis visibility (`Both`, `XOnly`, or `None`).
fn with_axis(chart: TrendChart, axis: TrendAxisMode) -> TrendChart {
    var out = chart;
    out.has_axis = true;
    out.axis = axis;
    out
}

// Enable or disable floating tooltips/tags while keeping hover dot markers active.
fn with_tooltip(chart: TrendChart, tooltip: bool) -> TrendChart {
    var out = chart;
    out.tooltip = tooltip;
    out
}

// Anchor the Y-axis at zero (`true`) or zoom into `[min..max]` (`false`; `Bar` always anchors at zero).
fn with_zero(chart: TrendChart, zero: bool) -> TrendChart {
    var out = chart;
    out.zero = zero;
    out
}

// Control the highlighted point index externally (`index < 0` means controlled `None`).
fn with_controlled_index(chart: TrendChart, index: i64) -> TrendChart {
    var out = chart;
    out.has_controlled = true;
    out.controlled_index = if index >= 0 { index } else { -1 };
    out
}

// Update the externally controlled point index on a live `TrendChart` (`index < 0` means `None`).
fn set_controlled_index(chart: TrendChart&, index: i64) {
    chart.has_controlled = true;
    chart.controlled_index = if index >= 0 { index } else { -1 };
}

// Keep a resting point index highlighted when nobody hovers (`index < 0` means `None`).
fn with_default_index(chart: TrendChart, index: i64) -> TrendChart {
    var out = chart;
    out.default_index = if index >= 0 { index } else { -1 };
    out
}

// Set the screen-reader chart label.
fn with_label(chart: TrendChart, label: const u8[:]) -> TrendChart {
    var out = chart;
    out.aria_label = buf64(label);
    out
}

// Customize the empty-plot caption.
fn with_empty_text(chart: TrendChart, text: const u8[:]) -> TrendChart {
    var out = chart;
    out.has_empty_text = true;
    out.empty_text = buf64(text);
    out
}

// Render skeleton placeholders while data loads.
fn with_loading(chart: TrendChart, loading: bool) -> TrendChart {
    var out = chart;
    out.loading = loading;
    out
}

// Render the empty state card.
fn with_empty(chart: TrendChart, empty: bool) -> TrendChart {
    var out = chart;
    out.empty = empty;
    out
}

fn point_count(chart: const TrendChart&) -> i64 {
    if chart.showcase_mode {
        if bytes_eq(chart.showcase_range, "30d") { return 14; }
        return 7;
    }
    var mx: i64 = 0;
    var si: i64 = 0;
    while si < chart.series.len {
        if chart.series[si].values.len > mx {
            mx = chart.series[si].values.len;
        }
        si += 1;
    }
    if mx > 0 { return mx; }
    chart.labels.len
}

// Return the active point index currently highlighted across the chart(s) (`-1` means `None`).
fn active_index(chart: const TrendChart&) -> i64 {
    let len = chart.point_count();
    if len <= 0 { return -1; }
    let raw: i64 = if chart.has_controlled {
        chart.controlled_index
    } else if chart.hovered_index >= 0 {
        chart.hovered_index
    } else {
        chart.default_index
    };
    if raw < 0 { return -1; }
    min(raw, len - 1)
}

fn set_hover_idx(chart: TrendChart&, next_in: i64) {
    let next = if next_in >= 0 { next_in } else { -1 };
    if chart.hovered_index != next {
        chart.hovered_index = next;
        push_event(chart, TrendChartEvent.IndexChanged {
            has_index: next >= 0,
            index: if next >= 0 { next } else { 0 },
        });
    }
}

fn set_variant(chart: TrendChart&, variant: TrendVariant) {
    if chart.variant != variant {
        chart.variant = variant;
        push_event(chart, TrendChartEvent.VariantChanged { variant: variant });
    }
}

fn set_showcase_range(chart: TrendChart&, range: const u8[:]) {
    let norm: const u8[:] = if bytes_eq(range, "30d") { "30d" } else { "7d" };
    if !bytes_eq(chart.showcase_range, norm) {
        chart.showcase_range = buf16(norm);
        chart.hovered_index = -1;
        chart.pointer_scrubbing = false;
        push_event(chart, TrendChartEvent.RangeChanged { range: buf16(norm) });
    }
}

// --- Shared Visual & Vector Drawing Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn render_rolling_number(
    ui: kui_ui::Ui&,
    id: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    font_size: f32,
    weight: kui_ui::FontWeight,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, id, value);
    let neg = shown < 0.0;
    let av = if neg { -shown } else { shown };
    let num = format_fixed_nonneg(av, decimals);
    let sgn: const u8[:] = if neg { "−" } else { "" };
    let formatted = buf64(str(prefix, sgn, num, suffix));
    kui_ui::div(ui)
        .relative()
        .top(dy)
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(font_size)
                .font_weight(weight)
                .text_color(color)
                .whitespace_nowrap()
        )
}

// Paint dashed polyline matching `paint_dashed_polyline` in `trend_chart.rs` (dash=3.2, gap=3.2, stroke=1.3).
fn paint_dashed_polyline(
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    stroke_w: f32,
    dash_px: f32,
    gap_px: f32,
    color: kgpui::Hsla,
) {
    if xs.len < 2 || ys.len < 2 { return; }
    let count = min(xs.len, ys.len);
    var pb = kui_ui::PathBuilder { .. };
    var has_any = false;
    var drawing = true;
    var rem = dash_px;

    var seg_i: i64 = 0;
    while seg_i + 1 < count {
        var x0 = xs[seg_i];
        var y0 = ys[seg_i];
        let x1 = xs[seg_i + 1];
        let y1 = ys[seg_i + 1];
        let dx = x1 - x0;
        let dy = y1 - y0;
        var dist = sqrt(dx * dx + dy * dy);
        if dist > 0.05 {
            let ux = dx / dist;
            let uy = dy / dist;
            while dist > 0.05 {
                let step = min(dist, rem);
                let nx = x0 + ux * step;
                let ny = y0 + uy * step;
                if drawing {
                    pb.move_to(kui_ui::point(x0, y0));
                    pb.line_to(kui_ui::point(nx, ny));
                    has_any = true;
                }
                x0 = nx;
                y0 = ny;
                dist -= step;
                rem -= step;
                if rem <= 0.05 {
                    drawing = !drawing;
                    rem = if drawing { dash_px } else { gap_px };
                }
            }
        }
        seg_i += 1;
    }
    if has_any {
        pb.stroke_into(dl, stroke_w, color, false);
    }
}

// Paint true vertical linear gradient (`top_a` at curve top -> `0.0` at plot bottom) using Gouraud triangles.
fn paint_area_gradient(
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    bot_y: f32,
    color: kgpui::Hsla,
    top_a: f32,
) {
    if xs.len < 2 || ys.len < 2 || top_a <= 0.001 { return; }
    let count = min(xs.len, ys.len);
    var min_y = ys[0];
    var idx: i64 = 1;
    while idx < count {
        if ys[idx] < min_y { min_y = ys[idx]; }
        idx += 1;
    }
    let y_span = max(1.0, bot_y - min_y);
    let ch = kgpui::color_channels(color);
    let start_v = dl.begin_tris();
    var seg: i64 = 0;
    while seg + 1 < count {
        let x0 = xs[seg];
        let y0 = ys[seg];
        let x1 = xs[seg + 1];
        let y1 = ys[seg + 1];
        let a0 = top_a * (1.0 - kui_ui::clamp01((y0 - min_y) / y_span));
        let a1 = top_a * (1.0 - kui_ui::clamp01((y1 - min_y) / y_span));

        // Triangle 1: (x0, y0) -> (x1, y1) -> (x1, bot_y)
        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: ch.r, g: ch.g, b: ch.b, a: a1 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });

        // Triangle 2: (x0, y0) -> (x1, bot_y) -> (x0, bot_y)
        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        dl.vertices.push(kui_ui::PathVertex { x: x0, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        seg += 1;
    }
    dl.end_tris(start_v);
}

fn map_plot_y(v: f32, anim_min: f32, span: f32, pad_y: f32, bh: f32) -> f32 {
    let ty = 1.0 - kui_ui::clamp01((v - anim_min) / span);
    pad_y + ty * (bh - 2.0 * pad_y)
}

fn map_plot_x(idx: i64, len: i64, bw: f32, bar_t: f32) -> f32 {
    let line_tx: f32 = if len <= 1 { 0.0 } else { (idx as f32) / (len - 1) };
    let bar_tx: f32 = (idx + 0.5) / max(1, len);
    let tx = line_tx + (bar_tx - line_tx) * bar_t;
    tx * bw
}

fn paint_plot_gridlines(dl: kui_ui::DrawList&, bw: f32, bh: f32, grid_c: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    let fracs: f32[3] = [0.0, 0.5, 1.0];
    var gi: i64 = 0;
    while gi < 3 {
        let raw_y = bh * fracs[gi];
        let y = if gi == 2 { max(0.0, bh - 1.0) } else { raw_y };
        pb.reset();
        pb.add_rect(0.0, y, bw, 1.0);
        pb.fill_into(dl, grid_c);
        gi += 1;
    }
}

fn paint_plot_bars(
    dl: kui_ui::DrawList&,
    morphed: const OptF32Series[:],
    series_meta: const TrendSeries[:],
    bar_hovs: const f32[:],
    n_pts: i64,
    bw: f32,
    bh: f32,
    pad_y: f32,
    anim_min: f32,
    anim_max: f32,
    span: f32,
    mount_reveal: f32,
    bar_t: f32,
    bar_spot: f32,
    blue: kgpui::Hsla,
) {
    if bar_t <= 0.004 || n_pts <= 0 || morphed.len == 0 { return; }
    var pb = kui_ui::PathBuilder { .. };
    let slot_w = bw / n_pts;
    let group_w = kui_ui::clampf(slot_w * 0.68, 3.0, 28.0);
    let s_cnt = max(1, morphed.len);
    let inner_gap: f32 = if s_cnt > 1 { 2.0 } else { 0.0 };
    let bar_w = max(1.5, (group_w - inner_gap * (s_cnt - 1)) / s_cnt);
    let zero_y = map_plot_y(kui_ui::clampf(0.0, anim_min, anim_max), anim_min, span, pad_y, bh);

    var si: i64 = 0;
    while si < morphed.len && si < series_meta.len {
        let meta = series_meta[si];
        let base_c = if meta.has_color { meta.color } else { blue };
        let pts = morphed[si].pts;
        var di: i64 = 0;
        while di < pts.len {
            let opt_v = pts[di];
            if opt_v.some {
                let v = opt_v.val;
                let y_val = map_plot_y(v, anim_min, span, pad_y, bh);
                let raw_h = abs(zero_y - y_val) * mount_reveal * bar_t;
                if raw_h > 0.6 {
                    let hov_boost: f32 = if di < bar_hovs.len { bar_hovs[di] } else { 0.0 };
                    let h_px = max(1.5, raw_h * (1.0 + 0.025 * hov_boost));
                    let y0 = if v >= 0.0 { zero_y - h_px } else { zero_y };
                    let slot_cx = (di + 0.5) * slot_w;
                    let x0 = slot_cx - group_w * 0.5 + si * (bar_w + inner_gap);

                    let rest_a: f32 = if meta.previous { 0.32 } else { 0.92 };
                    let dim_a: f32 = if meta.previous { 0.14 } else { 0.36 };
                    let eff_a = kui_ui::clamp01((rest_a - bar_spot * (rest_a - dim_a) * (1.0 - hov_boost)) * bar_t);
                    let r = min(3.0, min(bar_w * 0.5, h_px * 0.5));
                    pb.reset();
                    pb.add_rounded_rect(x0, y0, bar_w, h_px, r, r);
                    pb.fill_into(dl, base_c.opacity(eff_a));
                }
            }
            di += 1;
        }
        si += 1;
    }
}

fn flush_curve_run(
    dl: kui_ui::DrawList&,
    run_x: const f32[:],
    run_y: const f32[:],
    bh: f32,
    is_prev: bool,
    color: kgpui::Hsla,
    area_t: f32,
    line_t: f32,
    dark: bool,
) {
    if run_x.len < 2 || run_y.len < 2 { return; }
    if area_t > 0.005 && !is_prev {
        let top_a = (if dark { 0.22 } else { 0.16 }) * area_t * line_t;
        paint_area_gradient(dl, run_x, run_y, bh, color, top_a);
    }
    if is_prev {
        paint_dashed_polyline(dl, run_x, run_y, 1.3, 3.2, 3.2, color.opacity(color.a * line_t));
    } else {
        var pb = kui_ui::PathBuilder { .. };
        var pi: i64 = 0;
        while pi < run_x.len {
            if pi == 0 {
                pb.move_to(kui_ui::point(run_x[pi], run_y[pi]));
            } else {
                pb.line_to(kui_ui::point(run_x[pi], run_y[pi]));
            }
            pi += 1;
        }
        pb.stroke_into(dl, 1.65, color.opacity(color.a * line_t), true);
    }
}

fn paint_plot_lines_and_areas(
    dl: kui_ui::DrawList&,
    morphed: const OptF32Series[:],
    series_meta: const TrendSeries[:],
    bw: f32,
    bh: f32,
    pad_y: f32,
    anim_min: f32,
    span: f32,
    mount_reveal: f32,
    area_t: f32,
    bar_t: f32,
    line_t: f32,
    dark: bool,
    blue: kgpui::Hsla,
    prev_fallback: kgpui::Hsla,
) {
    if line_t <= 0.004 || morphed.len == 0 { return; }
    // Draw previous-period series first (pass 0), then current-period series on top (pass 1).
    var pass: i64 = 0;
    while pass < 2 {
        let want_prev = pass == 0;
        var si: i64 = 0;
        while si < morphed.len && si < series_meta.len {
            let meta = series_meta[si];
            if meta.previous == want_prev {
                let color = if meta.has_color {
                    meta.color
                } else if meta.previous {
                    prev_fallback
                } else {
                    blue
                };
                let pts = morphed[si].pts;
                if pts.len > 0 {
                    let max_idx = pts.len - 1;
                    let max_vis = min(max_idx, ceil(max_idx * mount_reveal) as i64);
                    var run_x: f32[..64] = [];
                    var run_y: f32[..64] = [];
                    var pi: i64 = 0;
                    while pi <= max_vis {
                        let opt_v = pts[pi];
                        if opt_v.some {
                            run_x.push(map_plot_x(pi, pts.len, bw, bar_t));
                            run_y.push(map_plot_y(opt_v.val, anim_min, span, pad_y, bh));
                        } else {
                            flush_curve_run(dl, run_x, run_y, bh, meta.previous, color, area_t, line_t, dark);
                            run_x.resize(0);
                            run_y.resize(0);
                        }
                        pi += 1;
                    }
                    flush_curve_run(dl, run_x, run_y, bh, meta.previous, color, area_t, line_t, dark);
                }
            }
            si += 1;
        }
        pass += 1;
    }
}

fn paint_plot_scrub_markers(
    dl: kui_ui::DrawList&,
    morphed: const OptF32Series[:],
    series_meta: const TrendSeries[:],
    variant: TrendVariant,
    bw: f32,
    bh: f32,
    pad_y: f32,
    anim_min: f32,
    span: f32,
    guide_frac: f32,
    scrub_alpha: f32,
    line_t: f32,
    card_bg: kgpui::Hsla,
    guide_c: kgpui::Hsla,
    blue: kgpui::Hsla,
    prev_fallback: kgpui::Hsla,
) {
    if scrub_alpha <= 0.01 || line_t <= 0.05 { return; }
    var pb = kui_ui::PathBuilder { .. };
    let eff_sc = scrub_alpha * line_t;
    let gx = kui_ui::clamp01(guide_frac) * bw;

    if variant != TrendVariant.Sparkline {
        pb.reset();
        pb.add_rect(gx, -4.0, 1.0, bh + 4.0);
        pb.fill_into(dl, guide_c.opacity(guide_c.a * eff_sc));
    }

    var si: i64 = 0;
    while si < morphed.len && si < series_meta.len {
        let sampled = sample_opt_series_at(morphed[si].pts, guide_frac);
        if sampled.some {
            let meta = series_meta[si];
            let color = if meta.has_color {
                meta.color
            } else if meta.previous {
                prev_fallback
            } else {
                blue
            };
            let py = map_plot_y(sampled.val, anim_min, span, pad_y, bh);
            let is_small = variant == TrendVariant.Sparkline || meta.previous;
            let halo_r: f32 = if is_small { 4.5 } else { 5.5 };
            let dot_r: f32 = if is_small { 3.0 } else { 3.8 };
            pb.reset();
            pb.add_circle(gx, py, halo_r, 16);
            pb.fill_into(dl, card_bg.opacity(eff_sc));
            pb.reset();
            pb.add_circle(gx, py, dot_r, 14);
            pb.fill_into(dl, color.opacity(color.a * eff_sc));
        }
        si += 1;
    }
}

// --- Loop-Bearing UI Builder Helpers (libtcc -O2 safe: dynamic slices + while) ---

fn build_tooltip_rows(
    ui: kui_ui::Ui&,
    series: const TrendSeries[:],
    idx: i64,
    variant: TrendVariant,
    pre: const u8[:],
    suf: const u8[:],
    dec: i64,
    prev_fallback: kgpui::Hsla,
    line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var rows = kui_ui::div(ui)
        .mt(4.0)
        .pt(4.0)
        .border_t_1()
        .border_color(line)
        .flex_col()
        .gap(1.0);

    var si: i64 = 0;
    while si < series.len {
        let cur_s = series[si];
        if idx >= 0 && idx < cur_s.values.len {
            let tv = cur_s.values[idx];
            if tv.present && is_finite(tv.value) {
                let sw_c = if cur_s.has_color {
                    cur_s.color
                } else if cur_s.previous {
                    prev_fallback
                } else {
                    p.blue
                };
                let swatch = if cur_s.previous && variant != TrendVariant.Bar {
                    kui_ui::div(ui)
                        .w(8.0)
                        .h(2.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::div(ui).w(3.0).h(1.5).bg(sw_c))
                        .child(kui_ui::div(ui).w(3.0).h(1.5).bg(sw_c))
                } else {
                    kui_ui::div(ui)
                        .size(8.0)
                        .flex_none()
                        .rounded(2.0)
                        .bg(sw_c.opacity(if cur_s.previous { 0.45 } else { 1.0 }))
                };
                let val_str = format_trend_number(tv.value, pre, suf, dec);
                rows = rows.child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(20.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(swatch)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .child(
                                    kui_ui::text_el(ui, cur_s.label)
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
                        )
                );
            }
        }
        si += 1;
    }
    rows
}

struct VariantOpt {
    variant: TrendVariant,
    en: const u8[:],
    zh: const u8[:],
}

fn build_variant_segment(
    ui: kui_ui::Ui&,
    base: u64,
    opts: const VariantOpt[:],
    cur_var: TrendVariant,
    pill_fill: kgpui::Hsla,
    pill_border: kgpui::Hsla,
    track_bg: kgpui::Hsla,
    seg_hover: kgpui::Hsla,
    p: kui::ProPalette,
    dark: bool,
) -> kui_ui::El {
    let surf_id = vseg_eid(base);
    let sel_id = vbtn_eid(base, cur_var);
    let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

    var seg = kui_ui::div(ui)
        .id_u64(surf_id)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(track_bg)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_id, sel_id, 5.5, pill_fill, pill_border, !dark));

    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let bid = vbtn_eid(base, opt.variant);
        let selected = cur_var == opt.variant;
        let lbl = kui::tr(ui, opt.en, opt.zh);
        let hovered = ui.is_hovered(bid);
        var btn = kui_ui::div(ui)
            .id_u64(bid)
            .role(kgpui::Role.RadioButton)
            .aria_label(lbl)
            .checked(selected)
            .tab_index(0)
            .focus_ring(p.focus)
            .h(22.0)
            .px_pad(8.0)
            .relative()
            .flex_none()
            .rounded(5.5)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer();
        if selected && !pill_ready {
            btn = btn.bg(pill_fill).border_1().border_color(pill_border);
            if !dark { btn = btn.shadow_sm(); }
        } else if !selected {
            btn = btn.hover_bg(seg_hover);
        }
        let fg = if selected || hovered { p.ink } else { p.text };
        btn = btn.child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        );
        seg = seg.child(btn);
        idx += 1;
    }
    seg
}

struct RangeOpt {
    key: const u8[:],
    label: const u8[:],
}

fn build_range_segment(
    ui: kui_ui::Ui&,
    base: u64,
    opts: const RangeOpt[:],
    cur_range: const u8[:],
    pill_fill: kgpui::Hsla,
    pill_border: kgpui::Hsla,
    track_bg: kgpui::Hsla,
    seg_hover: kgpui::Hsla,
    p: kui::ProPalette,
    dark: bool,
) -> kui_ui::El {
    let surf_id = rseg_eid(base);
    let active_key: const u8[:] = if bytes_eq(cur_range, "30d") { "30d" } else { "7d" };
    let sel_id = rbtn_eid(base, active_key);
    let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

    var seg = kui_ui::div(ui)
        .id_u64(surf_id)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(track_bg)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_id, sel_id, 5.5, pill_fill, pill_border, !dark));

    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let bid = rbtn_eid(base, opt.key);
        let selected = bytes_eq(active_key, opt.key);
        let hovered = ui.is_hovered(bid);
        var btn = kui_ui::div(ui)
            .id_u64(bid)
            .role(kgpui::Role.RadioButton)
            .aria_label(opt.label)
            .checked(selected)
            .tab_index(0)
            .focus_ring(p.focus)
            .h(22.0)
            .px_pad(8.0)
            .relative()
            .flex_none()
            .rounded(5.5)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer();
        if selected && !pill_ready {
            btn = btn.bg(pill_fill).border_1().border_color(pill_border);
            if !dark { btn = btn.shadow_sm(); }
        } else if !selected {
            btn = btn.hover_bg(seg_hover);
        }
        let fg = if selected || hovered { p.ink } else { p.text };
        btn = btn.child(
            kui_ui::text_el(ui, opt.label)
                .text_size(12.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        );
        seg = seg.child(btn);
        idx += 1;
    }
    seg
}

// --- Pre-Render Interaction & Keyboard Processing ---

fn is_chart_focused(ui: const kui_ui::Ui&, base: u64, showcase_mode: bool) -> bool {
    if ui.is_focused(base) { return true; }
    if showcase_mode {
        if ui.is_focused(plot_root_eid(base, "main")) { return true; }
        if ui.is_focused(plot_root_eid(base, "tok")) { return true; }
        if ui.is_focused(plot_root_eid(base, "req")) { return true; }
        if ui.is_focused(plot_root_eid(base, "cpr")) { return true; }
        if ui.is_focused(vbtn_eid(base, TrendVariant.Line)) { return true; }
        if ui.is_focused(vbtn_eid(base, TrendVariant.Area)) { return true; }
        if ui.is_focused(vbtn_eid(base, TrendVariant.Bar)) { return true; }
        if ui.is_focused(rbtn_eid(base, "7d")) { return true; }
        if ui.is_focused(rbtn_eid(base, "30d")) { return true; }
        return false;
    }
    ui.is_focused(plot_root_eid(base, "single"))
}

fn process_plot_scrubbing(
    chart: TrendChart&,
    ui: kui_ui::Ui&,
    base: u64,
    slot_keys: const u8[:][:],
) {
    let n_pts = chart.point_count();
    let eff_var = if chart.showcase_mode && chart.variant == TrendVariant.Sparkline {
        TrendVariant.Area
    } else {
        chart.variant
    };
    let moved = ui.has_mouse_move();

    var inside_slot: i64 = -1;
    var hit_bounds = kui_ui::Bounds {};
    var clicked_plot = false;

    var si: i64 = 0;
    while si < slot_keys.len && si < 4 {
        let pid = plot_root_eid(base, slot_keys[si]);
        let b = ui.bounds_of(pid);
        if b.size.width > 1.0 && b.size.height > 1.0 {
            chart.plot_bounds[si] = b;
            if b.contains(ui.mouse_pos) {
                inside_slot = si;
                hit_bounds = b;
            }
        }
        if ui.was_clicked(pid) {
            clicked_plot = true;
            ui.set_focus(base, false);
        }
        si += 1;
    }

    if inside_slot >= 0 && n_pts > 0 {
        if moved || clicked_plot || !chart.pointer_scrubbing {
            let bw = max(1.0, hit_bounds.size.width);
            let rx = kui_ui::clampf(ui.mouse_pos.x - hit_bounds.origin.x, 0.0, bw - 0.01);
            let is_bar = inside_slot == 0 && eff_var == TrendVariant.Bar;
            let raw_idx: i64 = if is_bar {
                floor((rx / bw) * n_pts) as i64
            } else if n_pts <= 1 {
                0
            } else {
                round((rx / bw) * (n_pts - 1)) as i64
            };
            let clamped = min(n_pts - 1, max(0, raw_idx));
            chart.pointer_scrubbing = true;
            chart.set_hover_idx(clamped);
        }
    } else if chart.pointer_scrubbing {
        chart.pointer_scrubbing = false;
        if chart.hovered_index >= 0 {
            chart.set_hover_idx(-1);
        }
    }
}

fn process_interactions(chart: TrendChart&, ui: kui_ui::Ui&, base: u64) {
    if chart.loading || chart.empty { return; }

    // 1. Showcase toolbar buttons (`Line | Area | Bar` and `7D | 30D`).
    if chart.showcase_mode {
        if ui.was_clicked(vbtn_eid(base, TrendVariant.Line)) {
            chart.set_variant(TrendVariant.Line);
        } else if ui.was_clicked(vbtn_eid(base, TrendVariant.Area)) {
            chart.set_variant(TrendVariant.Area);
        } else if ui.was_clicked(vbtn_eid(base, TrendVariant.Bar)) {
            chart.set_variant(TrendVariant.Bar);
        }
        if ui.was_clicked(rbtn_eid(base, "7d")) {
            chart.set_showcase_range("7d");
        } else if ui.was_clicked(rbtn_eid(base, "30d")) {
            chart.set_showcase_range("30d");
        }
    }

    // 2. Continuous pointer scrubbing across main plot + all 3 sparklines (or standalone plot).
    if chart.showcase_mode {
        let slots: (const u8[:])[4] = ["main", "tok", "req", "cpr"];
        process_plot_scrubbing(chart, ui, base, slots);
    } else {
        let slots: (const u8[:])[1] = ["single"];
        process_plot_scrubbing(chart, ui, base, slots);
    }

    // 3. Keyboard navigation (`Left` / `Right` / `Home` / `End` / `Escape`) when focused.
    let n_pts = chart.point_count();
    if n_pts > 0 && is_chart_focused(ui, base, chart.showcase_mode) {
        let max_i = n_pts - 1;
        if ui.key_pressed_named("Left") {
            let cur = chart.active_index();
            let next = if cur >= 0 { max(0, cur - 1) } else { max_i };
            chart.set_hover_idx(next);
        } else if ui.key_pressed_named("Right") {
            let cur = chart.active_index();
            let next = if cur >= 0 { min(max_i, cur + 1) } else { 0 };
            chart.set_hover_idx(next);
        } else if ui.key_pressed_named("Home") {
            chart.set_hover_idx(0);
        } else if ui.key_pressed_named("End") {
            chart.set_hover_idx(max_i);
        } else if ui.key_pressed_named("Escape") {
            chart.pointer_scrubbing = false;
            chart.set_hover_idx(-1);
        }
    }
}

// --- Core Plot Widget Renderer (`TrendPlotCanvas` + Tooltip + Axes) ---

fn render_plot_widget(
    chart: TrendChart&,
    ui: kui_ui::Ui&,
    base: u64,
    slot_i: i64,
    slot_key: const u8[:],
    aria_lbl: const u8[:],
    variant: TrendVariant,
    axis_mode: TrendAxisMode,
    zero_flag: bool,
    show_tooltip: bool,
    plot_h: f32,
    labels: const u8[..32][:],
    tooltip_labels: const u8[..48][:],
    series: const TrendSeries[:],
    pre: const u8[:],
    suf: const u8[:],
    dec: i64,
    active_idx: i64,
    empty_str: const u8[:],
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let dark = p.dark;
    let spec_id = plot_spec_eid(base, slot_key);
    let plot_id = plot_root_eid(base, slot_key);

    let pop_bg = if dark { kui_ui::rgb(0x252527) } else { kui_ui::rgb(0xffffff) };
    let line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let grid_c = line;
    let guide_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let prev_fallback = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.36) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.30) };

    // 1. Mount reveal (0.70s `pro_ease`).
    let elapsed = max(0.0, (kui_ui::now_secs() - chart.started_at) as f32);
    let mount_reveal: f32 = if rm {
        1.0
    } else if elapsed < 0.70 {
        ui.request_animation_frame();
        kui::pro_ease(kui_ui::clamp01(elapsed / 0.70))
    } else {
        1.0
    };
    if slot_i == 0 { chart.last_mount_reveal = mount_reveal; }

    // 2. Resampled series morph (`0.32s`).
    let target_vecs = series_to_opt_f32(series);
    var n_pts: i64 = 0;
    var ti: i64 = 0;
    while ti < target_vecs.len {
        if target_vecs[ti].pts.len > n_pts { n_pts = target_vecs[ti].pts.len; }
        ti += 1;
    }

    var morphed: OptF32Series[..8] = [];
    var morph_t: f32 = 1.0;
    if slot_i == 0 {
        let m_out, mt = advance_main_morph(chart.main_morph, target_vecs, ui, rm);
        morphed = m_out;
        morph_t = mt;
    } else if slot_i >= 1 && slot_i <= 3 && target_vecs.len > 0 {
        let s_out, mt = advance_spark_morph(chart.spark_morph[slot_i - 1], target_vecs[0].pts, ui, rm);
        morphed.push(OptF32Series { pts: s_out });
        morph_t = mt;
    }
    if slot_i >= 0 && slot_i < 4 { chart.last_morph_t[slot_i] = morph_t; }

    // 3. `area_mix` (`0.28s`) & `bar_mix` (`0.32s`) springs.
    let target_area: f32 = if variant == TrendVariant.Area { 1.0 } else { 0.0 };
    let target_bar: f32 = if variant == TrendVariant.Bar { 1.0 } else { 0.0 };
    var area_t: f32 = target_area;
    var bar_t: f32 = target_bar;
    {
        let mix_st .= ui.state_of(eid_key(spec_id, "trc-mix"));
        if !mix_st.initialized {
            mix_st.initialized = true;
            mix_st.primary_slide = kui_ui::slide_new(target_area);
            mix_st.secondary_slide = kui_ui::slide_new(target_bar);
        }
        mix_st.primary_slide.duration(target_area, 0.28, rm);
        mix_st.secondary_slide.duration(target_bar, 0.32, rm);
        let av, am = mix_st.primary_slide.value(rm);
        let bv, bm = mix_st.secondary_slide.value(rm);
        area_t = kui_ui::clamp01(av);
        bar_t = kui_ui::clamp01(bv);
        if am || bm { ui.request_animation_frame(); }
    }
    if slot_i == 0 {
        chart.last_area_t = area_t;
        chart.last_bar_t = bar_t;
    }

    // 4. Gliding `scrub_x` & `scrub_presence` (`slide_snappy`).
    var guide_frac: f32 = 0.0;
    var scrub_alpha: f32 = 0.0;
    {
        let sc_st .= ui.state_of(eid_key(spec_id, "trc-scrub"));
        if !sc_st.initialized {
            sc_st.initialized = true;
            sc_st.primary_slide = kui_ui::slide_snappy(0.0);
            sc_st.secondary_slide = kui_ui::slide_snappy(0.0);
            sc_st.bool_val = false;
        }
        if active_idx >= 0 && n_pts > 0 {
            let target_gx: f32 = if variant == TrendVariant.Bar {
                (active_idx + 0.5) / max(1, n_pts)
            } else if n_pts <= 1 {
                0.0
            } else {
                (active_idx as f32) / (n_pts - 1)
            };
            if !sc_st.bool_val {
                sc_st.primary_slide.reset(target_gx);
                sc_st.bool_val = true;
            } else {
                sc_st.primary_slide.set(target_gx, rm);
            }
            sc_st.secondary_slide.set(1.0, rm);
        } else {
            sc_st.secondary_slide.set(0.0, rm);
            let cur_p, _ = sc_st.secondary_slide.value(rm);
            if cur_p < 0.04 { sc_st.bool_val = false; }
        }
        let gx_v, gx_m = sc_st.primary_slide.value(rm);
        let pa_v, pa_m = sc_st.secondary_slide.value(rm);
        guide_frac = kui_ui::clamp01(gx_v);
        scrub_alpha = kui_ui::clamp01(pa_v);
        if gx_m || pa_m { ui.request_animation_frame(); }
    }
    if slot_i == 0 {
        chart.last_guide_frac = guide_frac;
        chart.last_scrub_alpha = scrub_alpha;
    }

    // 5. `bar_spot_mix` & per-bar `bar_hover_slides` (with 0.35 neighbor boost).
    var bar_spot: f32 = 0.0;
    var bar_hovs: f32[..64] = [];
    if bar_t > 0.004 || variant == TrendVariant.Bar {
        {
            let sp_st .= ui.state_of(eid_key(spec_id, "trc-bspot"));
            if !sp_st.initialized {
                sp_st.initialized = true;
                sp_st.primary_slide = kui_ui::slide_snappy(0.0);
            }
            sp_st.primary_slide.set(if active_idx >= 0 { 1.0 } else { 0.0 }, rm);
            let sv, sm = sp_st.primary_slide.value(rm);
            bar_spot = kui_ui::clamp01(sv);
            if sm { ui.request_animation_frame(); }
        }
        let bh_base = eid_key(spec_id, "trc-bhov");
        var di: i64 = 0;
        while di < n_pts && di < MAX_POINTS {
            let th: f32 = if active_idx >= 0 && active_idx == di {
                1.0
            } else if active_idx >= 0 && abs(active_idx - di) == 1 {
                0.35
            } else {
                0.0
            };
            let bst .= ui.state_of(kui_ui::eid_index(bh_base, di));
            if !bst.initialized {
                bst.initialized = true;
                bst.primary_slide = kui_ui::slide_snappy(0.0);
            }
            bst.primary_slide.set(th, rm);
            let hv, hm = bst.primary_slide.value(rm);
            bar_hovs.push(kui_ui::clamp01(hv));
            if hm { ui.request_animation_frame(); }
            di += 1;
        }
    }
    if slot_i == 0 { chart.last_bar_spot = bar_spot; }

    // 6. Axis domain & `0.32s` `anim_min`/`anim_max` springs.
    let zero_anchor_canvas = zero_flag || variant == TrendVariant.Bar || bar_t > 0.02;
    let dom_min_c, dom_max_c, has_data = compute_axis_domain(series, zero_anchor_canvas);
    let anim_min = kui::pro_spring_f32(ui, eid_key(spec_id, "dmin"), dom_min_c as f32, 0.32);
    let anim_max = kui::pro_spring_f32(ui, eid_key(spec_id, "dmax"), dom_max_c as f32, 0.32);
    if slot_i >= 0 && slot_i < 4 {
        chart.last_anim_min[slot_i] = anim_min;
        chart.last_anim_max[slot_i] = anim_max;
    }

    // Y-axis tick domain uses non-morphed zero anchor (matches Rust L1090-1091).
    let zero_anchor_axis = zero_flag || variant == TrendVariant.Bar;
    let axis_min, axis_max, _ = compute_axis_domain(series, zero_anchor_axis);

    // 7. Measure plot bounds dynamically without forcing container overflow.
    let compact_tag_mode = variant == TrendVariant.Sparkline || axis_mode == TrendAxisMode.None;
    let measured = ui.bounds_of(plot_id);
    var bw: f32 = if measured.size.width > 4.0 {
        measured.size.width
    } else if compact_tag_mode {
        156.0
    } else {
        let est_card = min(580.0, max(240.0, ui.viewport_w));
        let y_sub: f32 = if axis_mode == TrendAxisMode.Both { 44.0 } else { 0.0 };
        max(120.0, est_card - 32.0 - y_sub)
    };
    if measured.size.width <= 4.0 {
        ui.request_animation_frame();
    } else if slot_i >= 0 && slot_i < 4 {
        chart.plot_bounds[slot_i] = measured;
    }

    // 8. Gliding tooltip state (`tip-glide`) on ALL 4 charts.
    var gliding_gx: f32 = 0.0;
    var tip_alpha: f32 = 0.0;
    let tip_active = active_idx >= 0 && show_tooltip && has_data && n_pts > 0;
    {
        let gs .= ui.state_of(eid_key(spec_id, "tip-glide"));
        if !gs.initialized {
            gs.initialized = true;
            gs.primary_slide = kui_ui::slide_snappy(0.0);
            gs.secondary_slide = kui_ui::slide_snappy(0.0);
            gs.bool_val = false;
        }
        if tip_active {
            let frac: f32 = if variant == TrendVariant.Bar {
                (active_idx + 0.5) / max(1, n_pts)
            } else if n_pts <= 1 {
                0.0
            } else {
                (active_idx as f32) / (n_pts - 1)
            };
            let target_px = frac * bw;
            if !gs.bool_val {
                gs.primary_slide.reset(target_px);
                gs.bool_val = true;
            } else {
                gs.primary_slide.set(target_px, rm);
            }
            gs.secondary_slide.set(1.0, rm);
        } else {
            gs.secondary_slide.set(0.0, rm);
            let cur_a, _ = gs.secondary_slide.value(rm);
            if cur_a < 0.04 { gs.bool_val = false; }
        }
        let gx_v, gx_m = gs.primary_slide.value(rm);
        let ta_v, ta_m = gs.secondary_slide.value(rm);
        gliding_gx = kui_ui::clampf(gx_v, 0.0, max(1.0, bw));
        tip_alpha = kui_ui::clamp01(ta_v);
        if gx_m || ta_m { ui.request_animation_frame(); }
    }
    if slot_i >= 0 && slot_i < 4 {
        chart.last_tip_x[slot_i] = gliding_gx;
        chart.last_tip_alpha[slot_i] = tip_alpha;
    }

    // 9. Paint canvas vector geometry into DrawList.
    var dl = kui_ui::DrawList { .. };
    let show_grid = axis_mode != TrendAxisMode.None && variant != TrendVariant.Sparkline;
    if bw > 4.0 && plot_h > 4.0 {
        if show_grid {
            paint_plot_gridlines(dl, bw, plot_h, grid_c);
        }
        if has_data && morphed.len > 0 && n_pts > 0 {
            let span = max(0.001, anim_max - anim_min);
            let pad_y: f32 = if variant == TrendVariant.Sparkline { 3.5 } else { 2.5 };
            paint_plot_bars(
                dl, morphed, series, bar_hovs, n_pts, bw, plot_h, pad_y,
                anim_min, anim_max, span, mount_reveal, bar_t, bar_spot, p.blue,
            );
            let line_t = kui_ui::clamp01(1.0 - bar_t);
            paint_plot_lines_and_areas(
                dl, morphed, series, bw, plot_h, pad_y, anim_min, span,
                mount_reveal, area_t, bar_t, line_t, dark, p.blue, prev_fallback,
            );
            paint_plot_scrub_markers(
                dl, morphed, series, variant, bw, plot_h, pad_y, anim_min, span,
                guide_frac, scrub_alpha, line_t, card_bg, guide_c, p.blue, prev_fallback,
            );
        }
    }

    // 10. Assemble interactive plot container.
    var interactive_plot = kui_ui::div(ui)
        .id_u64(plot_id)
        .role(kgpui::Role.Group)
        .aria_label(aria_lbl)
        .w_full()
        .flex_none()
        .h(plot_h)
        .relative()
        .cursor(if has_data { kgpui::CursorStyle.Crosshair } else { kgpui::CursorStyle.Arrow })
        .child(kui_ui::canvas_el(ui, bw, plot_h, dl.vertices).absolute().top(0.0).left(0.0));

    // Empty-plot caption overlay (`!has_data`).
    if !has_data {
        interactive_plot = interactive_plot.child(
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
                            kui_ui::text_el(ui, empty_str)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                )
        );
    }

    // Floating tooltip or sparkline inverted mini-tag.
    if tip_active {
        if compact_tag_mode {
            if series.len > 0 && active_idx < series[0].values.len {
                let tv = series[0].values[active_idx];
                if tv.present && is_finite(tv.value) {
                    let date_lbl: const u8[:] = if active_idx < labels.len { labels[active_idx] } else { "" };
                    let chip_bg = if dark {
                        kgpui::hsla(0.0, 0.0, 1.0, 0.93)
                    } else {
                        kgpui::hsla(240.0 / 360.0, 0.06, 0.09, 0.90)
                    };
                    let chip_fg = if dark { kui_ui::rgb(0x111111) } else { kui_ui::rgb(0xfcfcfc) };
                    let tag_w: f32 = 88.0;
                    let left_px = kui_ui::clampf(gliding_gx - tag_w * 0.5, 0.0, max(0.0, bw - tag_w));
                    let val_str = format_trend_number(tv.value, pre, suf, dec);
                    interactive_plot = interactive_plot.child(
                        kui_ui::div(ui)
                            .absolute()
                            .overlay()
                            .top(-20.0 + 2.0 * (1.0 - tip_alpha))
                            .left(left_px)
                            .opacity(tip_alpha)
                            .px_pad(6.0)
                            .py_pad(2.0)
                            .rounded(5.0)
                            .bg(chip_bg)
                            .shadow_sm()
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(
                                kui_ui::text_el(ui, val_str)
                                    .text_size(11.0)
                                    .font_medium()
                                    .text_color(chip_fg)
                                    .whitespace_nowrap()
                            )
                            .child(
                                kui_ui::text_el(ui, date_lbl)
                                    .text_size(11.0)
                                    .text_color(chip_fg.opacity(0.68))
                                    .whitespace_nowrap()
                            )
                    );
                }
            }
        } else {
            let head_date: const u8[:] = if active_idx < tooltip_labels.len {
                tooltip_labels[active_idx]
            } else if active_idx < labels.len {
                labels[active_idx]
            } else {
                ""
            };
            let rows = build_tooltip_rows(ui, series, active_idx, variant, pre, suf, dec, prev_fallback, line, p);
            let tip_w: f32 = 162.0;
            let flip_left = gliding_gx > bw * 0.5;
            let left_px = if flip_left {
                max(0.0, gliding_gx - tip_w - 14.0)
            } else {
                min(max(0.0, bw - tip_w), gliding_gx + 14.0)
            };
            interactive_plot = interactive_plot.child(
                kui_ui::div(ui)
                    .absolute()
                    .overlay()
                    .top(-8.0 + 3.0 * (1.0 - tip_alpha))
                    .left(left_px)
                    .opacity(tip_alpha)
                    .w(tip_w)
                    .px_pad(10.0)
                    .py_pad(7.0)
                    .rounded(10.0)
                    .bg(pop_bg)
                    .border_1()
                    .border_color(p.line_strong)
                    .shadow_lg()
                    .flex_col()
                    .child(kui::pro_swap_label(ui, tip_head_eid(base, slot_key), head_date, 13.0, p.strong, true))
                    .child(rows)
            );
        }
    }

    if axis_mode == TrendAxisMode.None {
        return interactive_plot;
    }

    // 11. X-axis date ticks (first, mid, last).
    let first_x: const u8[:] = if labels.len >= 1 { labels[0] } else { "" };
    var x_axis = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .h(16.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::text_el(ui, first_x)
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    if labels.len >= 3 {
        x_axis = x_axis.child(
            kui_ui::text_el(ui, labels[labels.len / 2])
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    if labels.len >= 2 {
        x_axis = x_axis.child(
            kui_ui::text_el(ui, labels[labels.len - 1])
                .text_size(11.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }

    if axis_mode == TrendAxisMode.XOnly {
        return kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(8.0)
            .child(interactive_plot)
            .child(x_axis);
    }

    // 12. Full `Both` axis mode (34px left Y-axis ticks + plot + X-axis).
    let y_top = format_trend_number(axis_max, pre, suf, dec);
    let y_mid = format_trend_number((axis_min + axis_max) * 0.5, pre, suf, dec);
    let y_bot = format_trend_number(axis_min, pre, suf, dec);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w(34.0)
                .h(plot_h)
                .flex_none()
                .flex_col()
                .justify_between()
                .items_end()
                .child(kui_ui::text_el(ui, y_top).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, y_mid).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, y_bot).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(8.0)
                .child(interactive_plot)
                .child(x_axis)
        )
}

// --- Showcase Sparkline Card Helper ---

fn render_sparkline_card(
    chart: TrendChart&,
    ui: kui_ui::Ui&,
    base: u64,
    slot_i: i64,
    sid: const u8[:],
    s_title: const u8[:],
    h_val: f64,
    h_dec: i64,
    h_pre: const u8[:],
    h_suf: const u8[:],
    vals: const f64[:],
    t_pre: const u8[:],
    t_suf: const u8[:],
    t_dec: i64,
    zero_flag: bool,
    labels: const u8[..32][:],
    tip_labels: const u8[..48][:],
    active_idx: i64,
    empty_str: const u8[:],
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    card_shadow: kgpui::BoxShadow,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var sub_series: TrendSeries[..8] = [];
    sub_series.push(series_new(sid, s_title, vals));

    let sub_plot = render_plot_widget(
        chart, ui, base, slot_i, sid, s_title,
        TrendVariant.Sparkline, TrendAxisMode.None, zero_flag, true, 40.0,
        labels, tip_labels, sub_series, t_pre, t_suf, t_dec,
        active_idx, empty_str, card_bg, p, rm,
    );

    kui_ui::div(ui)
        .id_u64(spark_card_eid(base, sid))
        .flex_1()
        .min_w(164.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(card_shadow)
        .px_pad(14.0)
        .pt(12.0)
        .pb(10.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, s_title)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.text)
                .truncate()
        )
        .child(
            kui_ui::div(ui)
                .mt(2.0)
                .mb(12.0)
                .child(render_rolling_number(
                    ui, eid_key(base, str("mh-", sid)), h_val, h_dec, h_pre, h_suf,
                    15.0, kui_ui::FontWeight.Medium, p.strong,
                ))
        )
        .child(sub_plot)
}

// --- Main `TrendChart::render` ---

fn render(chart: TrendChart&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !chart.initialized {
        init_trend_chart(chart, if chart.id_str.len > 0 { chart.id_str } else { "trend-chart" });
    }
    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(chart.id_str);

    // Pre-render interaction handling (buttons, continuous scrubbing across all charts, keyboard).
    process_interactions(chart, ui, base);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let card_shadow = pro_card_shadow_token(dark);

    // 1. Loading skeleton state (matches `trend_chart.rs` L1526-1546).
    if chart.loading {
        let phase: f32 = if rm {
            0.25
        } else {
            ui.request_animation_frame();
            let cyc = max(0.0, (kui_ui::now_secs() - chart.started_at) as f32) / 1.4;
            cyc - floor(cyc)
        };
        let skel_h = if chart.has_height {
            chart.height
        } else if chart.variant == TrendVariant.Sparkline {
            40.0
        } else {
            152.0
        };
        return kui_ui::div(ui)
            .id_u64(loading_eid(base))
            .w_full()
            .max_w(if chart.showcase_mode { 580.0 } else { 9999.0 })
            .child(kui::pro_skeleton_bar_shimmer(ui, 540.0, skel_h, 8.0, phase).w_full().max_w(540.0));
    }

    // 2. Empty state card (matches `trend_chart.rs` L1548-1569).
    if chart.empty {
        let empty_title = kui::tr(ui, "No series data", "暂无趋势序列");
        let empty_desc = kui::tr(
            ui,
            "Pass at least one TrendSeries to plot lines, areas, bars, or sparklines.",
            "请传入至少一条 TrendSeries 以绘制折线、面积、柱条或迷你图。",
        );
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .max_w(580.0)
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
                            .bg(p.subtle)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 20.0, p.muted))
                    )
                    .child(kui_ui::text_el(ui, empty_title).text_size(14.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, empty_desc).text_size(13.0).text_color(p.muted).text_center())
            );
    }

    let active_idx = chart.active_index();
    let empty_str: u8[..64] = if chart.has_empty_text {
        chart.empty_text
    } else {
        buf64(kui::tr(ui, "No data yet", "暂无数据"))
    };

    // 3. Standalone borderless chart mode (matches `trend_chart.rs` L1577-1617).
    if !chart.showcase_mode {
        let eff_h: f32 = if chart.has_height {
            chart.height
        } else if chart.variant == TrendVariant.Sparkline {
            40.0
        } else {
            152.0
        };
        let eff_axis = if chart.has_axis {
            chart.axis
        } else if chart.variant == TrendVariant.Sparkline {
            TrendAxisMode.None
        } else {
            TrendAxisMode.Both
        };
        let labels_copy = chart.labels;
        let tip_labels_copy = chart.tooltip_labels;
        let series_copy = chart.series;
        let aria_copy = chart.aria_label;
        let pre_copy = chart.prefix;
        let suf_copy = chart.suffix;
        let plot_el = render_plot_widget(
            chart, ui, base, 0, "single", aria_copy,
            chart.variant, eff_axis, chart.zero, chart.tooltip, eff_h,
            labels_copy, tip_labels_copy, series_copy,
            pre_copy, suf_copy, chart.decimals,
            active_idx, empty_str, card_bg, p, rm,
        );
        return kui_ui::div(ui)
            .id_u64(base)
            .tab_index(0)
            .focus_ring(p.focus)
            .w_full()
            .child(plot_el);
    }

    // 4. Synchronized 4-chart "AI spend" showcase mode (matches `trend_chart.rs` L1619-2058).
    let range_copy = chart.showcase_range;
    let is_30d = bytes_eq(range_copy, "30d");
    let ds = showcase_dataset(range_copy);

    var spend_headline: f64 = if is_30d { 11.4 } else { 2.7 };
    var spend_dec: i64 = 1;
    var spend_delta: f64 = if is_30d { 21.8 } else { 16.5 };
    var spend_caption: u8[..64] = buf64(kui::tr(ui, "AI spend", "AI 支出"));
    if active_idx >= 0 && active_idx < ds.spend_cur.len && active_idx < ds.spend_prev.len {
        let sc = ds.spend_cur[active_idx];
        let sp = ds.spend_prev[active_idx];
        spend_headline = sc / 1000.0;
        spend_dec = 2;
        spend_delta = if sp > 1.0e-9 { ((sc - sp) / sp) * 100.0 } else { 0.0 };
        let date_str: const u8[:] = if active_idx < ds.tip_labels.len {
            ds.tip_labels[active_idx]
        } else if active_idx < ds.labels.len {
            ds.labels[active_idx]
        } else {
            ""
        };
        spend_caption = buf64(str(kui::tr(ui, "AI spend", "AI 支出"), " · ", date_str));
    }

    var tok_headline: f64 = if is_30d { 1.08 } else { 257.7 };
    var tok_dec: i64 = if is_30d { 2 } else { 1 };
    var tok_suffix: const u8[:] = if is_30d { "B" } else { "M" };
    if active_idx >= 0 && active_idx < ds.tokens.len {
        tok_headline = ds.tokens[active_idx];
        tok_dec = 1;
        tok_suffix = "M";
    }
    let req_headline: f64 = if active_idx >= 0 && active_idx < ds.reqs.len {
        ds.reqs[active_idx]
    } else if is_30d {
        612.4
    } else {
        144.6
    };
    let cpr_headline: f64 = if active_idx >= 0 && active_idx < ds.cpr.len {
        ds.cpr[active_idx]
    } else if is_30d {
        18.65
    } else {
        18.60
    };

    let pill_fill = if dark { kui_ui::rgb(0x28282c) } else { kui_ui::rgb(0xffffff) };
    let pill_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let track_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.04) };
    let seg_hover = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.025) };

    let cur_var = if chart.variant == TrendVariant.Sparkline { TrendVariant.Area } else { chart.variant };
    let v_opts: VariantOpt[3] = [
        VariantOpt { variant: TrendVariant.Line, en: "Line", zh: "折线" },
        VariantOpt { variant: TrendVariant.Area, en: "Area", zh: "面积" },
        VariantOpt { variant: TrendVariant.Bar,  en: "Bar",  zh: "柱状" },
    ];
    let var_seg = build_variant_segment(ui, base, v_opts, cur_var, pill_fill, pill_border, track_bg, seg_hover, p, dark);

    let r_opts: RangeOpt[2] = [
        RangeOpt { key: "7d",  label: "7D" },
        RangeOpt { key: "30d", label: "30D" },
    ];
    let rng_seg = build_range_segment(ui, base, r_opts, range_copy, pill_fill, pill_border, track_bg, seg_hover, p, dark);

    var main_series: TrendSeries[..8] = [];
    main_series.push(series_new("this", kui::tr(ui, "This period", "本周期"), ds.spend_cur));
    main_series.push(series_new("last", kui::tr(ui, "Last period", "上周期"), ds.spend_prev).with_previous(true));

    let main_plot = render_plot_widget(
        chart, ui, base, 0, "main", kui::tr(ui, "AI spend per day", "每日 AI 花费"),
        cur_var, TrendAxisMode.Both, true, true, 152.0,
        ds.labels, ds.tip_labels, main_series,
        "$", "", 0, active_idx, empty_str, card_bg, p, rm,
    );

    let delta_up = spend_delta >= 0.0;
    let dbg = if delta_up {
        if dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.14) } else { kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.10) }
    } else {
        if dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.14) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.09) }
    };
    let dfg = if delta_up {
        if dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) }
    } else {
        if dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) }
    };
    let delta_sign: const u8[:] = if delta_up { "+ " } else { "− " };

    let main_card = kui_ui::div(ui)
        .id_u64(main_card_eid(base))
        .w_full()
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(card_shadow)
        .px_pad(16.0)
        .pt(14.0)
        .pb(12.0)
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_start()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui::pro_swap_label(ui, eid_key(base, "sp-cap"), spend_caption, 13.0, p.text, true))
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(render_rolling_number(
                                    ui, eid_key(base, "sp-tot"), spend_headline, spend_dec,
                                    "$", "k", 24.0, kui_ui::FontWeight.Medium, p.strong,
                                ))
                                .child(
                                    kui_ui::div(ui)
                                        .h(20.0)
                                        .px_pad(6.0)
                                        .rounded(5.0)
                                        .bg(dbg)
                                        .flex_none()
                                        .flex_row()
                                        .items_center()
                                        .child(render_rolling_number(
                                            ui, eid_key(base, "sp-dlt"), abs(spend_delta), 1,
                                            delta_sign, "%", 12.0, kui_ui::FontWeight.Medium, dfg,
                                        ))
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(8.0)
                        .child(var_seg)
                        .child(rng_seg)
                )
        )
        .child(main_plot);

    let tok_card = render_sparkline_card(
        chart, ui, base, 1, "tok", kui::tr(ui, "Tokens", "Token 量"),
        tok_headline, tok_dec, "", tok_suffix, ds.tokens, "", "M", 1, true,
        ds.labels, ds.tip_labels, active_idx, empty_str, card_bg, card_border, card_shadow, p, rm,
    );
    let req_card = render_sparkline_card(
        chart, ui, base, 2, "req", kui::tr(ui, "Requests", "请求量"),
        req_headline, 1, "", "k", ds.reqs, "", "k", 1, true,
        ds.labels, ds.tip_labels, active_idx, empty_str, card_bg, card_border, card_shadow, p, rm,
    );
    let cpr_card = render_sparkline_card(
        chart, ui, base, 3, "cpr", kui::tr(ui, "Cost per 1k requests", "每千次请求成本"),
        cpr_headline, 2, "$", "", ds.cpr, "$", "", 2, false,
        ds.labels, ds.tip_labels, active_idx, empty_str, card_bg, card_border, card_shadow, p, rm,
    );

    let mini_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(12.0)
        .child(tok_card)
        .child(req_card)
        .child(cpr_card);

    kui_ui::div(ui)
        .id_u64(base)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(580.0)
        .flex_col()
        .gap(12.0)
        .child(main_card)
        .child(mini_row)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: TrendChart[16] = [TrendChart {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("trend-chart"); }
    buf48(str("trend-chart-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let chart .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_trend_chart(chart, sid);
    }
    chart.render(ui)
}
