// ExperimentCard — Compact two-line A/B experiment disclosure card unfolding on hover or click,
// with cross-linked miniature PathBuilder head chart, tactile variant rows, liquid metric switcher,
// rolling tabular numbers, lower-is-better delta semantics, and animated winner confirmation.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/experiment_card.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_experiment_card;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.motion;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_METRICS: i64 = 12;
const MAX_VARIANTS: i64 = 12;
const MAX_EVENTS: i64 = 16;

// Exact inline vector SVGs from upstream KUI registry/src/components/experiment_card.rs.
let LIVE_DOT_SVG: const u8[:] = "<circle cx=\"5\" cy=\"5\" r=\"4.5\" fill=\"currentColor\" opacity=\"0.22\"></circle><circle cx=\"5\" cy=\"5\" r=\"2.25\" fill=\"currentColor\"></circle>";
let TREND_LEAD_SVG: const u8[:] = "<path d=\"M1.5 8.5 4.5 5.5l2 2 4-4M8 3.5h2.5V6\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TREND_DROP_SVG: const u8[:] = "<path d=\"M1.5 3.5 4.5 6.5l2-2 4 4M8 8.5h2.5V6\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let ARROW_SHIP_SVG: const u8[:] = "<path d=\"M2.5 6h7M6.5 3l3 3-3 3\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:experiment_card:slot0",  "demo:experiment_card:slot1",
    "demo:experiment_card:slot2",  "demo:experiment_card:slot3",
    "demo:experiment_card:slot4",  "demo:experiment_card:slot5",
    "demo:experiment_card:slot6",  "demo:experiment_card:slot7",
    "demo:experiment_card:slot8",  "demo:experiment_card:slot9",
    "demo:experiment_card:slot10", "demo:experiment_card:slot11",
    "demo:experiment_card:slot12", "demo:experiment_card:slot13",
    "demo:experiment_card:slot14", "demo:experiment_card:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { base }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn head_btn_eid(base: u64) -> u64 { eid_key(base, "head-btn") }
fn status_lbl_eid(base: u64) -> u64 { eid_key(base, "status-lbl") }
fn head_win_chk_eid(base: u64) -> u64 { eid_key(base, "head-win-chk") }
fn head_win_lbl_eid(base: u64) -> u64 { eid_key(base, "head-win-lbl") }
fn lead_num_eid(base: u64) -> u64 { eid_key(base, "lead-num") }
fn fold_phase_eid(base: u64) -> u64 { eid_key(base, "fold-phase") }
fn fold_box_eid(base: u64) -> u64 { eid_key(base, "fold") }
fn msw_eid(base: u64) -> u64 { eid_key(base, "msw") }
fn metric_btn_eid(base: u64, metric_id: const u8[:]) -> u64 { eid_key(base, str("m-", metric_id)) }
fn vrow_eid(base: u64, variant_id: const u8[:]) -> u64 { eid_key(base, str("vrow-", variant_id)) }
fn vchk_eid(base: u64, variant_id: const u8[:]) -> u64 { eid_key(base, str("vchk-", variant_id)) }
fn vnum_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("vnum-", idx)) }
fn lift_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("lift-", idx)) }
fn hcol_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("hcol-", idx)) }
fn rbar_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("rbar-", idx)) }
fn foot_cap_eid(base: u64) -> u64 { eid_key(base, "foot-cap") }
fn confirm_pres_eid(base: u64) -> u64 { eid_key(base, "confirm-pres") }
fn confirm_btn_eid(base: u64) -> u64 { eid_key(base, "confirm-winner") }
fn confirm_lbl_eid(base: u64) -> u64 { eid_key(base, "confirm-lbl") }
fn confirm_chk_eid(base: u64) -> u64 { eid_key(base, "confirm-chk") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "toast") }

// --- UTF-8 Buffer, Byte & Formatting Helpers ---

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

fn clamp_f32(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

// Group decimal digits with commas (matches Rust `format_visitors`).
fn format_visitors(n: u64) -> u8[..32] {
    var out: u8[..32] = [];
    var rev: u8[..32] = [];
    if n == 0 {
        out.push('0');
        return out;
    }
    var tmp: u64 = n;
    var grp: i64 = 0;
    while tmp > 0 {
        if grp > 0 && (grp % 3) == 0 { rev.push(','); }
        rev.push('0' + ((tmp % 10) as u8));
        tmp /= 10;
        grp += 1;
    }
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }
    out
}

// Fixed-decimal formatting without thousands commas (matches Rust `format!("{:.* }", decimals, val)`).
fn format_fixed_f64(value: f64, decimals: i64) -> u8[..32] {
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

// --- Public Semantic & Configuration Types (1:1 Rust Parity) ---

// Semantic status tone for `ExperimentStatus` and lift badges.
enum ExperimentTone {
    Red,
    Amber,
    Green,
    Blue,
    Violet,
    Gray,
}

fn tone_colors(tone: ExperimentTone, dark: bool) -> kgpui::Hsla, kgpui::Hsla {
    match tone {
        Red => {
            if dark {
                return kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.14), kui_ui::rgb(0xff6b5f);
            }
            return kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.09), kui_ui::rgb(0xf04438);
        },
        Amber => {
            if dark {
                return kgpui::hsla(46.0 / 360.0, 0.75, 0.60, 0.14), kui_ui::rgb(0xe6c24d);
            }
            return kgpui::hsla(45.0 / 360.0, 1.0, 0.45, 0.11), kui_ui::rgb(0x8f6c00);
        },
        Green => {
            if dark {
                return kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.14), kui_ui::rgb(0x5fc88a);
            }
            return kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.10), kui_ui::rgb(0x1e8a4f);
        },
        Blue => {
            if dark {
                return kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14), kui_ui::rgb(0x90cdfe);
            }
            return kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.07), kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.92);
        },
        Violet => {
            if dark {
                return kgpui::hsla(268.0 / 360.0, 0.78, 0.74, 0.18), kui_ui::rgb(0xb98af0);
            }
            return kgpui::hsla(272.0 / 360.0, 0.85, 0.63, 0.09), kui_ui::rgb(0xa651f0);
        },
        Gray => {
            if dark {
                return kgpui::hsla(0.0, 0.0, 1.0, 0.08), kgpui::hsla(0.0, 0.0, 1.0, 0.62);
            }
            return kgpui::hsla(0.0, 0.0, 0.0, 0.05), kgpui::hsla(0.0, 0.0, 0.0, 0.61);
        },
    }
}

fn colors(tone: ExperimentTone, dark: bool) -> kgpui::Hsla, kgpui::Hsla {
    tone_colors(tone, dark)
}

// Gesture mode that unfolds `ExperimentCard`.
enum ExperimentTrigger {
    Hover,
    Click,
}

// Status badge configuration under the title of `ExperimentCard`.
struct ExperimentStatus {
    label: u8[..48] = [],
    tone: ExperimentTone = ExperimentTone.Green,
}

fn status_new(label: const u8[:], tone: ExperimentTone) -> ExperimentStatus {
    ExperimentStatus {
        label: buf48(label),
        tone: tone,
    }
}

// Measured metric tab inside `ExperimentCard`.
struct ExperimentMetric {
    id: u8[..32] = [],
    label: u8[..48] = [],
    prefix: u8[..16] = [],
    suffix: u8[..16] = [],
    decimals: i64 = 1,
    lower_is_better: bool = false,
}

fn metric_new(id: const u8[:], label: const u8[:]) -> ExperimentMetric {
    ExperimentMetric {
        id: buf32(id),
        label: buf48(label),
        prefix: buf16(""),
        suffix: buf16(""),
        decimals: 1,
        lower_is_better: false,
    }
}

fn with_format(m: ExperimentMetric, prefix: const u8[:], decimals: i64, suffix: const u8[:]) -> ExperimentMetric {
    var out = m;
    out.prefix = buf16(prefix);
    out.decimals = max(0, min(6, decimals));
    out.suffix = buf16(suffix);
    out
}

fn with_lower_is_better(m: ExperimentMetric, lower_is_better: bool) -> ExperimentMetric {
    var out = m;
    out.lower_is_better = lower_is_better;
    out
}

struct VariantValueEntry {
    metric_id: u8[..32] = [],
    value: f64 = 0.0,
}

struct VariantConfidenceEntry {
    metric_id: u8[..32] = [],
    pct: u8 = 0,
}

// Individual A/B/n variant measured in `ExperimentCard`.
struct ExperimentVariant {
    id: u8[..32] = [],
    key: u8[..16] = [],
    name: u8[..64] = [],
    control: bool = false,
    has_visitors: bool = false,
    visitors: u64 = 0,
    values: VariantValueEntry[..12] = [],
    confidence: VariantConfidenceEntry[..12] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

fn variant_new(id: const u8[:], key: const u8[:], name: const u8[:]) -> ExperimentVariant {
    ExperimentVariant {
        id: buf32(id),
        key: buf16(key),
        name: buf64(name),
        control: false,
        has_visitors: false,
        visitors: 0,
        values: [],
        confidence: [],
        has_color: false,
        color: kgpui::Hsla { .. },
    }
}

fn with_control(v: ExperimentVariant, control: bool) -> ExperimentVariant {
    var out = v;
    out.control = control;
    out
}

fn with_visitors(v: ExperimentVariant, visitors: u64) -> ExperimentVariant {
    var out = v;
    out.has_visitors = true;
    out.visitors = visitors;
    out
}

fn with_value(v: ExperimentVariant, metric_id: const u8[:], value: f64) -> ExperimentVariant {
    var out = v;
    var idx: i64 = 0;
    while idx < out.values.len {
        if bytes_eq(out.values[idx].metric_id, metric_id) {
            out.values[idx].value = value;
            return out;
        }
        idx += 1;
    }
    if out.values.len < MAX_METRICS {
        out.values.push(VariantValueEntry { metric_id: buf32(metric_id), value: value });
    }
    out
}

fn with_confidence(v: ExperimentVariant, metric_id: const u8[:], pct: u8) -> ExperimentVariant {
    var out = v;
    let clamped: u8 = if pct > 100 { 100 } else { pct };
    var idx: i64 = 0;
    while idx < out.confidence.len {
        if bytes_eq(out.confidence[idx].metric_id, metric_id) {
            out.confidence[idx].pct = clamped;
            return out;
        }
        idx += 1;
    }
    if out.confidence.len < MAX_METRICS {
        out.confidence.push(VariantConfidenceEntry { metric_id: buf32(metric_id), pct: clamped });
    }
    out
}

fn with_color(v: ExperimentVariant, color: kgpui::Hsla) -> ExperimentVariant {
    var out = v;
    out.has_color = true;
    out.color = color;
    out
}

fn metric_value(v: const ExperimentVariant&, metric_id: const u8[:]) -> f64 {
    var idx: i64 = 0;
    while idx < v.values.len {
        if bytes_eq(v.values[idx].metric_id, metric_id) {
            let val = v.values[idx].value;
            if is_finite(val) { return val; }
            return 0.0;
        }
        idx += 1;
    }
    0.0
}

fn metric_confidence(v: const ExperimentVariant&, metric_id: const u8[:]) -> u8, bool {
    var idx: i64 = 0;
    while idx < v.confidence.len {
        if bytes_eq(v.confidence[idx].metric_id, metric_id) {
            return v.confidence[idx].pct, true;
        }
        idx += 1;
    }
    return 0, false;
}

// Typed events emitted by `ExperimentCard`.
enum ExperimentCardEvent {
    OpenChanged { open: bool },
    MetricChanged { metric_id: u8[..32] },
    WinnerChanged { has_winner: bool, winner_id: u8[..32] },
    WinnerConfirmed { winner_id: u8[..32] },
}

fn default_variant_color(index: i64, dark: bool) -> kgpui::Hsla {
    let slot = ((index % 5) + 5) % 5;
    if slot == 0 {
        if dark { return kgpui::hsla(0.0, 0.0, 1.0, 0.32); }
        return kgpui::hsla(0.0, 0.0, 0.0, 0.24);
    }
    if slot == 1 {
        if dark { return kui_ui::rgb(0x4fb0fe); }
        return kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.80);
    }
    if slot == 2 {
        if dark { return kui_ui::rgb(0xb98af0); }
        return kui_ui::rgb(0xa651f0);
    }
    if slot == 3 {
        if dark { return kui_ui::rgb(0xe6c24d); }
        return kui_ui::rgb(0xe8b000);
    }
    if dark { return kui_ui::rgb(0x5fc88a); }
    kui_ui::rgb(0x1e8a4f)
}

struct VariantSpotlight {
    dim: kui_ui::Slide = kui_ui::Slide {},
    hot: kui_ui::Slide = kui_ui::Slide {},
}

fn spotlight_new() -> VariantSpotlight {
    VariantSpotlight {
        dim: kui_ui::slide_snappy(1.0),
        hot: kui_ui::slide_snappy(0.0),
    }
}

struct DeltaInfo {
    pct: f64 = 0.0,
    good: bool = false,
    valid: bool = false,
}

// Compact A/B test disclosure card (`experiment-card`).
struct ExperimentCard {
    initialized: bool = false,
    id_str: u8[..64] = [],
    title: u8[..96] = [],
    status: ExperimentStatus = ExperimentStatus {},
    has_note: bool = false,
    note: u8[..64] = [],
    metrics: ExperimentMetric[..12] = [],
    active_metric: u8[..32] = [],
    variants: ExperimentVariant[..12] = [],
    has_winner: bool = false,
    winner_id: u8[..32] = [],
    has_confirmed_winner: bool = false,
    confirmed_winner_id: u8[..32] = [],
    action_prefix: u8[..48] = [],
    has_hint: bool = false,
    hint: u8[..96] = [],
    trigger: ExperimentTrigger = ExperimentTrigger.Hover,
    hovered_card: bool = false,
    prev_pointer_inside: bool = false,
    pinned_open: bool = false,
    has_hovered_variant: bool = false,
    hovered_variant_id: u8[..32] = [],
    variant_spotlights: VariantSpotlight[..12] = [],
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = 0.0,
    last_winner_key: u8[..16] = [],
    last_winner_confirmed: bool = false,
    event_log: ExperimentCardEvent[..16] = [],
}

fn push_event(card: ExperimentCard&, ev: ExperimentCardEvent) {
    if card.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < card.event_log.len {
            card.event_log[idx] = card.event_log[idx + 1];
            idx += 1;
        }
        card.event_log.resize(MAX_EVENTS - 1);
    }
    card.event_log.push(ev);
}

fn take_events(card: ExperimentCard&) -> ExperimentCardEvent[..16] {
    let out = card.event_log;
    card.event_log.resize(0);
    out
}

fn sync_spotlights(card: ExperimentCard&) {
    let target = card.variants.len;
    while card.variant_spotlights.len < target {
        card.variant_spotlights.push(spotlight_new());
    }
    if card.variant_spotlights.len > target {
        card.variant_spotlights.resize(target);
    }
}

// Construct an `ExperimentCard` preloaded with the "Signup button copy" 3-variant experiment.
// Matches Rust `ExperimentCard::new`: defaults `pinned_open = false`, `active_metric = "conversion"`.
fn new(id: const u8[:] = "experiment-card") -> ExperimentCard {
    var metrics: ExperimentMetric[..12] = [];
    metrics.push(metric_new("conversion", "Conversion").with_format("", 1, "%"));
    metrics.push(metric_new("revenue", "Revenue").with_format("$", 2, ""));
    metrics.push(metric_new("retention", "Retention").with_format("", 1, "%"));

    var variants: ExperimentVariant[..12] = [];
    variants.push(
        variant_new("a", "A", "Start free trial")
            .with_control(true)
            .with_visitors(4790)
            .with_value("conversion", 4.2)
            .with_value("revenue", 18.40)
            .with_value("retention", 61.4),
    );
    variants.push(
        variant_new("b", "B", "Try it free")
            .with_visitors(4812)
            .with_value("conversion", 4.7)
            .with_value("revenue", 19.10)
            .with_value("retention", 64.8)
            .with_confidence("conversion", 96)
            .with_confidence("revenue", 81)
            .with_confidence("retention", 89),
    );
    variants.push(
        variant_new("c", "C", "Get started – $0")
            .with_visitors(4804)
            .with_value("conversion", 5.1)
            .with_value("revenue", 21.60)
            .with_value("retention", 68.2)
            .with_confidence("conversion", 98)
            .with_confidence("revenue", 94)
            .with_confidence("retention", 96),
    );

    var spots: VariantSpotlight[..12] = [];
    var si: i64 = 0;
    while si < variants.len {
        spots.push(spotlight_new());
        si += 1;
    }

    ExperimentCard {
        initialized: true,
        id_str: buf64(if id.len > 0 { id } else { "experiment-card" }),
        title: buf96("Signup button copy"),
        status: status_new("Running", ExperimentTone.Green),
        has_note: true,
        note: buf64("Day 9 of 14"),
        metrics: metrics,
        active_metric: buf32("conversion"),
        variants: variants,
        has_winner: false,
        winner_id: buf32(""),
        has_confirmed_winner: false,
        confirmed_winner_id: buf32(""),
        action_prefix: buf48("Pick winner"),
        has_hint: false,
        hint: buf96(""),
        trigger: ExperimentTrigger.Hover,
        hovered_card: false,
        prev_pointer_inside: false,
        pinned_open: false,
        has_hovered_variant: false,
        hovered_variant_id: buf32(""),
        variant_spotlights: spots,
        loading: false,
        empty: false,
        toast_msg: buf96(""),
        toast_timer: kui::ProToastTimer {},
        started_at: kui_ui::now_secs(),
        last_winner_key: buf16(""),
        last_winner_confirmed: false,
        event_log: [],
    }
}

// --- Public Builder API (1:1 Rust Parity) ---

fn with_title(card: ExperimentCard, title: const u8[:]) -> ExperimentCard {
    var out = card;
    out.title = buf96(title);
    out
}

fn with_status(card: ExperimentCard, label: const u8[:], tone: ExperimentTone) -> ExperimentCard {
    var out = card;
    out.status = status_new(label, tone);
    out
}

fn with_note(card: ExperimentCard, note: const u8[:]) -> ExperimentCard {
    var out = card;
    if note.len == 0 {
        out.has_note = false;
        out.note = buf64("");
    } else {
        out.has_note = true;
        out.note = buf64(note);
    }
    out
}

fn with_metrics(card: ExperimentCard, metrics: const ExperimentMetric[:]) -> ExperimentCard {
    var out = card;
    out.metrics.resize(0);
    var idx: i64 = 0;
    var has_active = false;
    while idx < metrics.len && out.metrics.len < MAX_METRICS {
        out.metrics.push(metrics[idx]);
        if bytes_eq(metrics[idx].id, out.active_metric) {
            has_active = true;
        }
        idx += 1;
    }
    if out.metrics.len > 0 && !has_active {
        out.active_metric = out.metrics[0].id;
    }
    out
}

fn with_default_metric(card: ExperimentCard, metric_id: const u8[:]) -> ExperimentCard {
    var out = card;
    out.active_metric = buf32(metric_id);
    out
}

fn with_variants(card: ExperimentCard, variants: const ExperimentVariant[:]) -> ExperimentCard {
    var out = card;
    out.variants.resize(0);
    out.variant_spotlights.resize(0);
    var idx: i64 = 0;
    while idx < variants.len && out.variants.len < MAX_VARIANTS {
        out.variants.push(variants[idx]);
        out.variant_spotlights.push(spotlight_new());
        idx += 1;
    }
    out
}

fn with_default_winner(card: ExperimentCard, winner_id: const u8[:]) -> ExperimentCard {
    var out = card;
    if winner_id.len == 0 {
        out.has_winner = false;
        out.winner_id = buf32("");
    } else {
        out.has_winner = true;
        out.winner_id = buf32(winner_id);
    }
    out
}

fn with_action_prefix(card: ExperimentCard, prefix: const u8[:]) -> ExperimentCard {
    var out = card;
    out.action_prefix = buf48(prefix);
    out
}

fn with_hint(card: ExperimentCard, hint: const u8[:]) -> ExperimentCard {
    var out = card;
    out.has_hint = true;
    out.hint = buf96(hint);
    out
}

fn with_trigger(card: ExperimentCard, trigger: ExperimentTrigger) -> ExperimentCard {
    var out = card;
    out.trigger = trigger;
    out
}

fn with_default_open(card: ExperimentCard, open: bool) -> ExperimentCard {
    var out = card;
    out.pinned_open = open;
    out
}

fn with_loading(card: ExperimentCard, loading: bool) -> ExperimentCard {
    var out = card;
    out.loading = loading;
    out
}

fn with_empty(card: ExperimentCard, empty: bool) -> ExperimentCard {
    var out = card;
    out.empty = empty;
    out
}

// --- Public State Queries & Mutations ---

fn is_open(card: const ExperimentCard&) -> bool {
    card.pinned_open || (card.trigger == ExperimentTrigger.Hover && card.hovered_card)
}

fn active_metric(card: const ExperimentCard&) -> const u8[:] {
    card.active_metric
}

fn winner(card: const ExperimentCard&) -> const u8[:], bool {
    if card.has_winner {
        return card.winner_id, true;
    }
    return "", false;
}

fn confirmed_winner(card: const ExperimentCard&) -> const u8[:], bool {
    if card.has_confirmed_winner {
        return card.confirmed_winner_id, true;
    }
    return "", false;
}

fn current_metric_index(card: const ExperimentCard&) -> i64 {
    if card.metrics.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < card.metrics.len {
        if bytes_eq(card.metrics[idx].id, card.active_metric) {
            return idx;
        }
        idx += 1;
    }
    0
}

fn control_index(card: const ExperimentCard&) -> i64 {
    var idx: i64 = 0;
    while idx < card.variants.len {
        if card.variants[idx].control { return idx; }
        idx += 1;
    }
    0
}

fn find_variant_index(card: const ExperimentCard&, variant_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < card.variants.len {
        if bytes_eq(card.variants[idx].id, variant_id) {
            return idx;
        }
        idx += 1;
    }
    -1
}

// Compute `(pct_delta, is_improvement, ok)` for `variant_idx` against the baseline control.
// Safely guards against `ctrl_v == 0.0` (division by zero).
fn variant_delta(card: const ExperimentCard&, variant_idx: i64) -> f64, bool, bool {
    let m_idx = current_metric_index(card);
    if m_idx < 0 || m_idx >= card.metrics.len {
        return 0.0, false, false;
    }
    let ctrl_idx = control_index(card);
    if variant_idx < 0 || variant_idx >= card.variants.len || variant_idx == ctrl_idx {
        return 0.0, false, false;
    }
    if ctrl_idx < 0 || ctrl_idx >= card.variants.len {
        return 0.0, false, false;
    }
    let mid = card.metrics[m_idx].id;
    let base = card.variants[ctrl_idx].metric_value(mid);
    if abs(base) <= 0.000000001 {
        return 0.0, false, false;
    }
    let val = card.variants[variant_idx].metric_value(mid);
    let pct = ((val - base) / abs(base)) * 100.0;
    let good = if card.metrics[m_idx].lower_is_better {
        pct <= 0.0
    } else {
        pct >= 0.0
    };
    return pct, good, true;
}

// Return `(variant_idx, pct_delta, is_improvement, ok)` for the leading non-control variant.
fn leading_variant(card: const ExperimentCard&) -> i64, f64, bool, bool {
    let m_idx = current_metric_index(card);
    if m_idx < 0 || m_idx >= card.metrics.len {
        return -1, 0.0, false, false;
    }
    let lower_better = card.metrics[m_idx].lower_is_better;
    let ctrl_idx = control_index(card);
    var has_best = false;
    var best_idx: i64 = -1;
    var best_score: f64 = 0.0;
    var best_pct: f64 = 0.0;
    var idx: i64 = 0;
    while idx < card.variants.len {
        if idx != ctrl_idx {
            let pct, _, ok = variant_delta(card, idx);
            if ok {
                let score = if lower_better { -pct } else { pct };
                if !has_best || score > best_score {
                    has_best = true;
                    best_idx = idx;
                    best_score = score;
                    best_pct = pct;
                }
            }
        }
        idx += 1;
    }
    if !has_best {
        return -1, 0.0, false, false;
    }
    return best_idx, best_pct, best_score >= 0.0, true;
}

fn set_metric(card: ExperimentCard&, metric_id: const u8[:]) {
    if !bytes_eq(card.active_metric, metric_id) {
        card.active_metric = buf32(metric_id);
        push_event(card, ExperimentCardEvent.MetricChanged { metric_id: card.active_metric });
    }
}

fn step_metric(card: ExperimentCard&, delta: i64) {
    if card.metrics.len < 2 { return; }
    var cur = current_metric_index(card);
    if cur < 0 { cur = 0; }
    let n = card.metrics.len;
    let next = ((cur + delta) % n + n) % n;
    let next_id = card.metrics[next].id;
    card.set_metric(next_id);
}

fn toggle_pick_winner(card: ExperimentCard&, variant_id: const u8[:]) {
    if card.has_winner && bytes_eq(card.winner_id, variant_id) {
        card.has_winner = false;
        card.winner_id = buf32("");
        card.has_confirmed_winner = false;
        card.confirmed_winner_id = buf32("");
    } else {
        card.has_winner = true;
        card.winner_id = buf32(variant_id);
        card.has_confirmed_winner = false;
        card.confirmed_winner_id = buf32("");
    }
    push_event(
        card,
        ExperimentCardEvent.WinnerChanged {
            has_winner: card.has_winner,
            winner_id: card.winner_id,
        },
    );
}

fn confirm_winner(card: ExperimentCard&, chinese: bool = false) {
    if !card.has_winner { return; }
    let wid = card.winner_id;
    let v_idx = find_variant_index(card, wid);
    let key: u8[..16] = if v_idx >= 0 { card.variants[v_idx].key } else { buf16(wid) };
    card.has_confirmed_winner = true;
    card.confirmed_winner_id = wid;
    let st_lbl: u8[>..] = if chinese { str("已选胜出 ", key) } else { str("Winner ", key) };
    let toast_str: u8[>..] = if chinese { str("已确认胜出方案 ", key) } else { str("Picked winner ", key) };
    card.status = status_new(st_lbl, ExperimentTone.Blue);
    card.toast_msg = buf96(toast_str);
    card.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
    push_event(card, ExperimentCardEvent.WinnerConfirmed { winner_id: wid });
}

fn toggle_open(card: ExperimentCard&) {
    let next = !card.pinned_open;
    card.pinned_open = next;
    if !next {
        card.hovered_card = false;
        card.has_hovered_variant = false;
        card.hovered_variant_id = buf32("");
    }
    push_event(card, ExperimentCardEvent.OpenChanged { open: card.is_open() });
}

// --- Shared Visual, Shadow, Hover & Tactile Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn pro_chrome_hover_primary(p: kui::ProPalette) -> kgpui::Hsla {
    kui::pro_mix_color(p.primary, p.on_primary, 0.12)
}

fn is_area_hovered(ui: kui_ui::Ui&, eid: u64) -> bool {
    if ui.is_hovered(eid) { return true; }
    let b = ui.bounds_of(eid);
    b.size.width > 1.0 && b.size.height > 1.0 && b.contains(ui.mouse_pos)
}

fn card_has_focus(card: const ExperimentCard&, ui: const kui_ui::Ui&, base: u64) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return false; }
    if fid == base || fid == head_btn_eid(base) || fid == confirm_btn_eid(base) {
        return true;
    }
    var mi: i64 = 0;
    while mi < card.metrics.len {
        if fid == metric_btn_eid(base, card.metrics[mi].id) { return true; }
        mi += 1;
    }
    var vi: i64 = 0;
    while vi < card.variants.len {
        if fid == vrow_eid(base, card.variants[vi].id) { return true; }
        vi += 1;
    }
    false
}

fn build_rolling_number(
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
    let safe_val: f64 = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, id, safe_val);
    let num_str = format_fixed_f64(shown, decimals);
    let formatted = str(prefix, num_str, suffix);
    kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_none()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(font_size)
                .font_weight(weight)
                .text_color(color)
                .whitespace_nowrap()
        )
}

fn build_tactile_surface(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    full_width: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov_on = is_area_hovered(ui, eid);
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), hov_on);
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_col()
        .child(content);
    if full_width {
        inner = inner.w_full();
    }

    var surface = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .child(inner);
    if full_width {
        surface = surface.w_full();
    } else {
        surface = surface.flex_none();
    }
    if bdr_c.a > 0.001 {
        surface = surface.border_1().border_color(bdr_c);
    }
    surface
}

// --- Extracted Loop-Safe UI Builders (libtcc -O2 safe) ---

fn add_top_rounded_bar(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    rad: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    let r = min(rad, min(w * 0.5, h * 0.5));
    pb.reset();
    pb.move_to(kui_ui::point(x0, y1));
    pb.line_to(kui_ui::point(x0, y0 + r));
    pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + r, y0));
    pb.line_to(kui_ui::point(x1 - r, y0));
    pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + r));
    pb.line_to(kui_ui::point(x1, y1));
    pb.close();
    pb.fill_into(dl, col);
}

fn build_mini_chart(
    ui: kui_ui::Ui&,
    ratios: const f32[:],
    colors: const kgpui::Hsla[:],
    alphas: const f32[:],
    hot_t: const f32[:],
    wash: kgpui::Hsla,
    line: kgpui::Hsla,
) -> kui_ui::El {
    let bw: f32 = 22.0;
    let bh: f32 = 22.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = ratios.len;
    if n > 0 {
        let gap: f32 = if n > 3 { 2.0 } else { 3.0 };
        let nf = n as f32;
        let col_w = clamp_f32((bw - gap * (n - 1)) / nf, 2.5, 6.0);
        let total_w = col_w * nf + gap * (n - 1);
        let start_x = (bw - total_w) * 0.5;
        let bot_y = bh;
        var idx: i64 = 0;
        while idx < n {
            let h_px = max(3.0, bh * ratios[idx]);
            let w_eff = col_w * (1.0 + 0.24 * hot_t[idx]);
            let cx_x = start_x + idx * (col_w + gap) + col_w * 0.5;
            let x0 = cx_x - w_eff * 0.5;
            let x1 = cx_x + w_eff * 0.5;
            let y0 = bot_y - h_px;
            add_top_rounded_bar(pb, dl, x0, y0, x1, bot_y, 1.5, colors[idx].opacity(alphas[idx]));
            idx += 1;
        }
    }
    kui_ui::div(ui)
        .size(36.0)
        .flex_none()
        .rounded(8.0)
        .bg(wash)
        .border_1()
        .border_color(line)
        .p(6.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::canvas_el(ui, bw, bh, dl.vertices))
}

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    started_at: f64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    let phase: f32 = if rm {
        0.25
    } else {
        ui.request_animation_frame();
        let elapsed = max(0.0, kui_ui::now_secs() - started_at) / 1.4;
        (elapsed - floor(elapsed)) as f32
    };
    kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading experiment card", "正在加载实验卡片"))
        .busy(true)
        .w_full()
        .max_w(340.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .p(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 36.0, 36.0, 8.0, phase))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 132.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 94.0, 16.0, 5.0, phase))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 24.0, 6.0, phase))
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "No active variants", "暂无实验分组"))
        .w_full()
        .max_w(340.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .flex_col()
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
                    kui_ui::text_el(ui, kui::tr(ui, "No active variants", "暂无实验分组"))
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
                                    "Add at least two variants to compare conversion and confidence.",
                                    "添加至少两个实验变体以对比转化率与置信度。",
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

fn build_metric_switch(
    ui: kui_ui::Ui&,
    base: u64,
    metrics: const ExperimentMetric[:],
    active_id: const u8[:],
    dark: bool,
    line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let pill_track_bg = if dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.045)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.035)
    };
    let pill_fill = if dark { kui_ui::rgb(0x28282c) } else { kui_ui::rgb(0xffffff) };
    let pill_border = if dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.11)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.08)
    };
    let surface = msw_eid(base);
    let selected_eid = metric_btn_eid(base, active_id);

    var strip = kui_ui::div(ui)
        .id_u64(surface)
        .role(kgpui::Role.RadioGroup)
        .w_full()
        .p(2.0)
        .rounded(7.0)
        .bg(pill_track_bg)
        .border_1()
        .border_color(line)
        .relative()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surface, selected_eid, 5.5, pill_fill, pill_border, !dark));

    var idx: i64 = 0;
    while idx < metrics.len {
        let m = metrics[idx];
        let mid_eid = metric_btn_eid(base, m.id);
        let sel = bytes_eq(m.id, active_id);
        let hov = ui.is_hovered(mid_eid);
        let txt_col = if sel || hov { p.ink } else { p.text };
        strip = strip.child(
            kui_ui::div(ui)
                .id_u64(mid_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label(m.label)
                .checked(sel)
                .selected(sel)
                .tab_index(0)
                .focus_ring(p.focus)
                .flex_1()
                .min_w_0()
                .h(26.0)
                .px_pad(8.0)
                .relative()
                .rounded(5.5)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, m.label)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(txt_col)
                        .whitespace_nowrap()
                        .truncate()
                )
        );
        idx += 1;
    }
    strip
}

fn build_capsule_bar(
    ui: kui_ui::Ui&,
    bar_ratio: f32,
    track_c: kgpui::Hsla,
    fill_col: kgpui::Hsla,
) -> kui_ui::El {
    let clamped = clamp_f32(bar_ratio, 0.0, 1.0);
    var track = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .h(3.5)
        .rounded_full()
        .bg(track_c)
        .overflow_hidden()
        .flex_row()
        .items_center();
    if clamped > 0.005 {
        track = track.child(
            kui_ui::div(ui)
                .w_pct(clamped)
                .min_w(3.5)
                .h_full()
                .rounded_full()
                .bg(fill_col)
        );
    }
    track
}

fn build_variant_rows(
    ui: kui_ui::Ui&,
    base: u64,
    variants: const ExperimentVariant[:],
    metric: ExperimentMetric,
    ctrl_idx: i64,
    deltas: const DeltaInfo[:],
    row_bar_ratios: const f32[:],
    head_alphas: const f32[:],
    has_winner: bool,
    winner_id: const u8[:],
    has_metric_switch: bool,
    dark: bool,
    line: kgpui::Hsla,
    wash: kgpui::Hsla,
    track_c: kgpui::Hsla,
    pick_bg: kgpui::Hsla,
    pick_border: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var rows_col = kui_ui::div(ui)
        .w_full()
        .mt(if has_metric_switch { 8.0 } else { 0.0 })
        .flex_col()
        .gap(3.0);

    var idx: i64 = 0;
    while idx < variants.len {
        let v = variants[idx];
        let col_c = if v.has_color { v.color } else { default_variant_color(idx, dark) };
        let picked = has_winner && bytes_eq(winner_id, v.id);
        let row_alpha: f32 = if picked {
            1.0
        } else {
            clamp_f32(0.45 + 0.55 * head_alphas[idx], 0.45, 1.0)
        };
        let val = v.metric_value(metric.id);
        let bar_ratio = row_bar_ratios[idx];
        let badge_bg = col_c.opacity(if dark { 0.18 } else { 0.14 });
        let badge_fg = if idx == 0 { p.ink } else { col_c };

        let lift_pill = if idx == ctrl_idx {
            let gbg, gfg = tone_colors(ExperimentTone.Gray, dark);
            kui_ui::div(ui)
                .min_w(52.0)
                .h(20.0)
                .px_pad(6.0)
                .flex_none()
                .rounded(5.0)
                .bg(gbg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, "Base")
                        .text_size(11.0)
                        .font_medium()
                        .text_color(gfg)
                        .whitespace_nowrap()
                )
        } else if deltas[idx].valid {
            let d = deltas[idx];
            let tone = if d.good { ExperimentTone.Green } else { ExperimentTone.Red };
            let lbg, lfg = tone_colors(tone, dark);
            let sign: const u8[:] = if d.pct >= 0.0 { "+" } else { "−" };
            kui_ui::div(ui)
                .min_w(52.0)
                .h(20.0)
                .px_pad(6.0)
                .flex_none()
                .rounded(5.0)
                .bg(lbg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    build_rolling_number(
                        ui,
                        lift_eid(base, idx),
                        abs(d.pct),
                        1,
                        sign,
                        "%",
                        11.0,
                        kui_ui::FontWeight.Medium,
                        lfg,
                    )
                )
        } else {
            kui_ui::div(ui).min_w(52.0).flex_none()
        };

        let lead_mark = if picked {
            kui::pro_check_draw(
                ui,
                vchk_eid(base, v.id),
                true,
                20.0,
                true,
                if idx == 0 { p.blue } else { col_c },
            )
        } else {
            kui_ui::div(ui)
                .min_w(20.0)
                .h(20.0)
                .px_pad(4.0)
                .flex_none()
                .rounded(5.0)
                .bg(badge_bg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, v.key)
                        .text_size(11.0)
                        .font_semibold()
                        .text_color(badge_fg)
                        .whitespace_nowrap()
                )
        };

        let row_content = kui_ui::div(ui)
            .w_full()
            .px_pad(6.0)
            .py_pad(7.0)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(lead_mark)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, v.name)
                                    .text_size(13.0)
                                    .font_weight(if picked {
                                        kui_ui::FontWeight.Medium
                                    } else {
                                        kui_ui::FontWeight.Regular
                                    })
                                    .text_color(if picked { p.strong } else { p.ink })
                                    .truncate()
                            )
                    )
                    .child(
                        build_rolling_number(
                            ui,
                            vnum_eid(base, idx),
                            val,
                            metric.decimals,
                            metric.prefix,
                            metric.suffix,
                            13.0,
                            kui_ui::FontWeight.Medium,
                            p.strong,
                        )
                    )
                    .child(lift_pill)
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(28.0)
                    .child(build_capsule_bar(ui, bar_ratio, track_c, col_c))
            );

        let rest_bg = if picked { pick_bg } else { kgpui::transparent_black() };
        let hover_bg = if picked { pick_bg } else { wash };
        let rest_border = if picked { pick_border } else { kgpui::transparent_black() };
        let hover_border = if picked { pick_border } else { line };

        let tactile_row = build_tactile_surface(
            ui,
            vrow_eid(base, v.id),
            v.name,
            6.0,
            rest_bg,
            hover_bg,
            rest_border,
            hover_border,
            picked,
            true,
            row_content,
            p,
            rm,
        ).opacity(row_alpha);

        rows_col = rows_col.child(tactile_row);
        idx += 1;
    }

    rows_col
}

fn build_footer_caption(
    card: const ExperimentCard&,
    ui: const kui_ui::Ui&,
    metric: const ExperimentMetric&,
) -> u8[..96] {
    if card.has_hovered_variant {
        let h_idx = find_variant_index(card, card.hovered_variant_id);
        if h_idx >= 0 {
            let hv = card.variants[h_idx];
            var vis_part: u8[..48] = [];
            if hv.has_visitors {
                vis_part = buf48(str(format_visitors(hv.visitors), " ", kui::tr(ui, "visitors", "访客")));
            }
            if hv.control {
                if vis_part.len == 0 {
                    return buf96(kui::tr(ui, "Control baseline", "对照组基准"));
                }
                return buf96(str(vis_part, " · ", kui::tr(ui, "Control", "对照组")));
            }
            let conf, has_conf = hv.metric_confidence(metric.id);
            if has_conf {
                if vis_part.len == 0 {
                    return buf96(str(conf as i64, "% ", kui::tr(ui, "confidence", "置信度")));
                }
                return buf96(str(conf as i64, "% ", kui::tr(ui, "confidence", "置信度"), " · ", vis_part));
            }
            if vis_part.len > 0 {
                return buf96(vis_part);
            }
            return buf96(kui::tr(ui, "Click to pick winner", "点击选择胜出方案"));
        }
    }
    if card.has_winner {
        let w_idx = find_variant_index(card, card.winner_id);
        if w_idx >= 0 {
            let wv = card.variants[w_idx];
            let conf, has_conf = wv.metric_confidence(metric.id);
            if has_conf {
                return buf96(str(
                    kui::tr(ui, "Selected", "已选"),
                    " ",
                    wv.key,
                    " · ",
                    conf as i64,
                    "% ",
                    kui::tr(ui, "confidence", "置信度"),
                ));
            }
            return buf96(str(kui::tr(ui, "Selected variant", "已选方案"), " ", wv.key));
        }
    }
    if card.has_hint {
        return card.hint;
    }
    buf96(kui::tr(ui, "Pick a winner", "点击方案选择胜出者"))
}

// --- Pre-Render Interaction Dispatch ---

fn process_interactions(card: ExperimentCard&, ui: kui_ui::Ui&, base: u64) {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let head_id = head_btn_eid(base);
    let conf_id = confirm_btn_eid(base);

    // 1. Card hover-to-unfold transition (`ExperimentTrigger.Hover`) — runs before clicks/keys
    // matching real pointer move -> click/key event ordering.
    let pointer_inside = is_area_hovered(ui, card_eid(base));
    if card.trigger == ExperimentTrigger.Hover {
        if pointer_inside != card.prev_pointer_inside {
            card.prev_pointer_inside = pointer_inside;
            if card.hovered_card != pointer_inside {
                let prev_open = card.is_open();
                card.hovered_card = pointer_inside;
                if !pointer_inside {
                    card.has_hovered_variant = false;
                    card.hovered_variant_id = buf32("");
                }
                let next_open = card.is_open();
                if prev_open != next_open {
                    push_event(card, ExperimentCardEvent.OpenChanged { open: next_open });
                }
            }
        }
    } else {
        card.prev_pointer_inside = pointer_inside;
        card.hovered_card = false;
    }

    // 2. Header click / keyboard activation
    var handled_toggle_key = false;
    if ui.was_clicked(head_id) {
        if ui.key_press_eid == head_id {
            let was_open = card.is_open();
            card.pinned_open = !was_open;
            if !card.pinned_open {
                card.hovered_card = false;
                card.has_hovered_variant = false;
                card.hovered_variant_id = buf32("");
            }
            push_event(card, ExperimentCardEvent.OpenChanged { open: card.is_open() });
            handled_toggle_key = true;
        } else {
            card.toggle_open();
        }
    }

    // 3. Metric tab clicks
    var mi: i64 = 0;
    while mi < card.metrics.len {
        let mid_eid = metric_btn_eid(base, card.metrics[mi].id);
        if ui.was_clicked(mid_eid) {
            let mid = card.metrics[mi].id;
            card.set_metric(mid);
            handled_toggle_key = true;
        }
        mi += 1;
    }

    // 4. Variant row clicks
    var vi: i64 = 0;
    while vi < card.variants.len {
        let vid_eid = vrow_eid(base, card.variants[vi].id);
        if ui.was_clicked(vid_eid) {
            let vid = card.variants[vi].id;
            card.toggle_pick_winner(vid);
            handled_toggle_key = true;
        }
        vi += 1;
    }

    // 5. Confirm winner button click
    if ui.was_clicked(conf_id) && card.has_winner {
        card.confirm_winner(zh);
        handled_toggle_key = true;
    }

    // 6. Keyboard navigation when card or any descendant has focus
    if card_has_focus(card, ui, base) {
        let pressed_enter = ui.key_pressed_named("Return") || ui.key_pressed_named("Enter");
        let pressed_space = ui.key_pressed_named("Space") || ui.key_pressed_named(" ");
        if (pressed_enter || pressed_space) && !handled_toggle_key && ui.is_focused(base) {
            let was_open = card.is_open();
            card.pinned_open = !was_open;
            if !card.pinned_open {
                card.hovered_card = false;
                card.has_hovered_variant = false;
                card.hovered_variant_id = buf32("");
            }
            push_event(card, ExperimentCardEvent.OpenChanged { open: card.is_open() });
        } else if ui.key_pressed_named("Escape") && card.is_open() {
            card.pinned_open = false;
            card.hovered_card = false;
            card.has_hovered_variant = false;
            card.hovered_variant_id = buf32("");
            push_event(card, ExperimentCardEvent.OpenChanged { open: false });
        } else if ui.key_pressed_named("Left") && card.is_open() {
            card.step_metric(-1);
        } else if ui.key_pressed_named("Right") && card.is_open() {
            card.step_metric(1);
        }
    }

    // 7. Track hovered variant row while card is open
    if card.is_open() {
        var found_hov = false;
        var hov_id: u8[..32] = [];
        var hvi: i64 = 0;
        while hvi < card.variants.len {
            if is_area_hovered(ui, vrow_eid(base, card.variants[hvi].id)) {
                found_hov = true;
                hov_id = card.variants[hvi].id;
                break;
            }
            hvi += 1;
        }
        card.has_hovered_variant = found_hov;
        card.hovered_variant_id = hov_id;
    } else {
        card.has_hovered_variant = false;
        card.hovered_variant_id = buf32("");
    }
}

// --- Main Render ---

fn render(card: ExperimentCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !card.initialized {
        card = new("experiment-card");
    }
    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(if card.id_str.len > 0 { card.id_str } else { "experiment-card" });

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };
    let track_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let pick_bg = if dark {
        kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14)
    } else {
        kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.065)
    };
    let pick_border = if dark {
        kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.42)
    } else {
        kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.36)
    };

    if card.loading {
        return build_loading_card(ui, base, card.started_at, card_bg, card_border, rm);
    }
    if card.empty || card.variants.len == 0 {
        return build_empty_card(ui, base, card_bg, card_border, p);
    }

    // Pre-render interaction handling for same-frame state & motion response.
    process_interactions(card, ui, base);
    sync_spotlights(card);

    let open = card.is_open();
    let m_idx = current_metric_index(card);
    let metric = if m_idx >= 0 && m_idx < card.metrics.len {
        card.metrics[m_idx]
    } else {
        metric_new("value", "Value")
    };

    // Active metric max across all variants (guarded >= 1e-6).
    var max_val: f64 = 0.000001;
    var vi: i64 = 0;
    while vi < card.variants.len {
        let av = abs(card.variants[vi].metric_value(metric.id));
        if av > max_val { max_val = av; }
        vi += 1;
    }

    // Sample head chart springs (`pro_spring_f32` 0.38s) and variant spotlights (`Slide::snappy`).
    var head_ratios: f32[..12] = [];
    var head_colors: kgpui::Hsla[..12] = [];
    var head_alphas: f32[..12] = [];
    var head_hot_t: f32[..12] = [];
    var row_bar_ratios: f32[..12] = [];
    var deltas: DeltaInfo[..12] = [];

    vi = 0;
    while vi < card.variants.len {
        let v = card.variants[vi];
        let raw_ratio = (abs(v.metric_value(metric.id)) / max_val) as f32;
        let visual_target = clamp_f32(0.28 + 0.72 * raw_ratio, 0.22, 1.0);
        let spring_h = kui::pro_spring_f32(ui, hcol_eid(base, vi), visual_target, 0.38);
        let col_c = if v.has_color { v.color } else { default_variant_color(vi, dark) };

        let is_hot = card.has_hovered_variant && bytes_eq(card.hovered_variant_id, v.id);
        let any_hover = card.has_hovered_variant;
        let passed_winner = card.has_winner && !bytes_eq(card.winner_id, v.id) && !is_hot;
        let dim_target: f32 = if (any_hover && !is_hot) || passed_winner { 0.32 } else { 1.0 };
        let hot_target: f32 = if is_hot { 1.0 } else { 0.0 };

        card.variant_spotlights[vi].dim.set(dim_target, rm);
        card.variant_spotlights[vi].hot.set(hot_target, rm);
        let dim_v, dim_act = card.variant_spotlights[vi].dim.value(rm);
        let hot_v, hot_act = card.variant_spotlights[vi].hot.value(rm);
        if dim_act || hot_act {
            ui.request_animation_frame();
        }

        head_ratios.push(spring_h);
        head_colors.push(col_c);
        head_alphas.push(clamp_f32(dim_v, 0.25, 1.0));
        head_hot_t.push(clamp_f32(hot_v, 0.0, 1.0));

        let bar_target = clamp_f32(raw_ratio, 0.06, 1.0);
        let bar_sp = kui::pro_spring_f32(ui, rbar_eid(base, vi), bar_target, 0.36);
        row_bar_ratios.push(bar_sp);

        let dpct, dgood, dok = variant_delta(card, vi);
        deltas.push(DeltaInfo { pct: dpct, good: dgood, valid: dok });
        vi += 1;
    }

    // 1. Header: miniature 36x36 chart + title/status/note + lead/winner badge (no fold chevron!).
    let mini_chart = build_mini_chart(ui, head_ratios, head_colors, head_alphas, head_hot_t, wash, line);

    let st_bg, st_fg = tone_colors(card.status.tone, dark);
    let status_pill = kui_ui::div(ui)
        .h(20.0)
        .pl(5.0)
        .pr(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(st_bg)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_svg(ui, LIVE_DOT_SVG, 10.0, 10.0, st_fg))
        .child(kui::pro_swap_label(ui, status_lbl_eid(base), card.status.label, 12.0, st_fg, true));

    var sub_row = kui_ui::div(ui)
        .h(20.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .min_w_0()
        .child(status_pill);
    if card.has_note {
        sub_row = sub_row.child(
            kui_ui::text_el(ui, card.note)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
                .truncate()
        );
    }

    var has_lead_badge = false;
    var lead_badge = kui_ui::div(ui);
    let win_idx = if card.has_winner { find_variant_index(card, card.winner_id) } else { -1 };
    if win_idx >= 0 {
        has_lead_badge = true;
        let wv = card.variants[win_idx];
        let lbg, lfg = tone_colors(ExperimentTone.Blue, dark);
        let d = deltas[win_idx];
        let delta_txt: u8[..48] = if d.valid {
            let sign: const u8[:] = if d.pct >= 0.0 { "+" } else { "−" };
            buf48(str(wv.key, " ", sign, format_fixed_f64(abs(d.pct), 1), "%"))
        } else {
            buf48(str(wv.key, " ", kui::tr(ui, "Picked", "已选")))
        };
        lead_badge = kui_ui::div(ui)
            .h(24.0)
            .px_pad(7.0)
            .flex_none()
            .rounded(6.0)
            .bg(lbg)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_check_draw(ui, head_win_chk_eid(base), true, 13.0, false, lfg))
            .child(kui::pro_swap_label(ui, head_win_lbl_eid(base), delta_txt, 12.0, lfg, true));
    } else {
        let lead_idx, lead_pct, lead_good, has_lead = leading_variant(card);
        if has_lead && lead_idx >= 0 && lead_idx < card.variants.len {
            has_lead_badge = true;
            let lv = card.variants[lead_idx];
            let tone = if lead_good { ExperimentTone.Green } else { ExperimentTone.Red };
            let lbg, lfg = tone_colors(tone, dark);
            let arrow_svg = if lead_pct >= 0.0 { TREND_LEAD_SVG } else { TREND_DROP_SVG };
            let sign: const u8[:] = if lead_pct >= 0.0 { "+" } else { "−" };
            lead_badge = kui_ui::div(ui)
                .h(24.0)
                .px_pad(7.0)
                .flex_none()
                .rounded(6.0)
                .bg(lbg)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, lv.key)
                        .text_size(12.0)
                        .font_semibold()
                        .text_color(lfg)
                        .whitespace_nowrap()
                )
                .child(kui::pro_svg(ui, arrow_svg, 11.0, 12.0, lfg))
                .child(
                    build_rolling_number(
                        ui,
                        lead_num_eid(base),
                        abs(lead_pct),
                        1,
                        sign,
                        "%",
                        12.0,
                        kui_ui::FontWeight.Medium,
                        lfg,
                    )
                );
        }
    }

    var head_row = kui_ui::div(ui)
        .id_u64(head_btn_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(card.title)
        .expanded(open)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .p(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .child(mini_chart)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, card.title)
                        .text_size(13.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate()
                )
                .child(sub_row)
        );
    if has_lead_badge {
        head_row = head_row.child(lead_badge);
    }

    // 2. Track winner snapshot for smooth confirm-button exit animation.
    let valid_winner = win_idx >= 0;
    if valid_winner {
        card.last_winner_key = card.variants[win_idx].key;
        card.last_winner_confirmed = card.has_confirmed_winner && bytes_eq(card.confirmed_winner_id, card.winner_id);
    }

    // 3. Smooth height-unfolding body (`pro_fold`, 0.24s enter/leave).
    let fold_amt = kui::pro_phase(ui, fold_phase_eid(base), open, 0.24, 0.24);
    let pres_amt = kui::pro_phase(ui, confirm_pres_eid(base), valid_winner, 0.20, 0.15);

    var card_el = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(card.title)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(340.0)
        .relative()
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .flex_col()
        .child(head_row);

    if open || fold_amt > 0.003 {
        let has_msw = card.metrics.len > 1;
        let ctrl_idx = control_index(card);
        let rows_col = build_variant_rows(
            ui,
            base,
            card.variants,
            metric,
            ctrl_idx,
            deltas,
            row_bar_ratios,
            head_alphas,
            card.has_winner,
            card.winner_id,
            has_msw,
            dark,
            line,
            wash,
            track_c,
            pick_bg,
            pick_border,
            p,
            rm,
        );

        var body_inner = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .pb(10.0)
            .flex_col();
        if has_msw {
            body_inner = body_inner.child(
                build_metric_switch(ui, base, card.metrics, metric.id, dark, line, p)
            );
        }
        body_inner = body_inner.child(rows_col);

        let caption_str = build_footer_caption(card, ui, metric);
        var footer = kui_ui::div(ui)
            .w_full()
            .h(44.0)
            .pl(12.0)
            .pr(8.0)
            .border_t_1()
            .border_color(line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .overflow_hidden()
                    .child(kui::pro_swap_label(ui, foot_cap_eid(base), caption_str, 12.0, p.muted, false))
            );

        if (valid_winner || pres_amt > 0.003) && card.last_winner_key.len > 0 {
            let is_conf = card.last_winner_confirmed;
            let btn_lbl: u8[..64] = if is_conf {
                buf64(str(kui::tr(ui, "Confirmed", "已上线"), " ", card.last_winner_key))
            } else {
                buf64(str(card.action_prefix, " ", card.last_winner_key))
            };
            let trailing_icon = if is_conf {
                kui::pro_check_draw(ui, confirm_chk_eid(base), true, 14.0, false, p.green)
            } else {
                kui::pro_svg(ui, ARROW_SHIP_SVG, 11.0, 12.0, p.on_primary)
            };
            let btn_inner = kui_ui::div(ui)
                .h(28.0)
                .pl(10.0)
                .pr(8.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .whitespace_nowrap()
                .child(kui::pro_swap_label(ui, confirm_lbl_eid(base), btn_lbl, 12.5, p.on_primary, true))
                .child(trailing_icon);
            let confirm_btn = build_tactile_surface(
                ui,
                confirm_btn_eid(base),
                btn_lbl,
                6.0,
                p.primary,
                pro_chrome_hover_primary(p),
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                is_conf,
                false,
                btn_inner,
                p,
                rm,
            );
            let dy_pres: f32 = if rm { 0.0 } else { 5.0 * (1.0 - pres_amt) };
            let action_presence = kui_ui::div(ui)
                .relative()
                .top(dy_pres)
                .opacity(pres_amt)
                .flex_none()
                .child(confirm_btn);
            footer = footer.child(action_presence);
        }

        let unfolded_body = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(body_inner)
            .child(footer);

        card_el = card_el.child(
            kui::pro_fold(ui, fold_box_eid(base), fold_amt, 236.0, unfolded_body)
        );
    }

    if card.toast_msg.len > 0 && card.toast_timer.started >= 0.0 {
        card_el = card_el.child(
            kui::pro_timed_toast(ui, toast_eid(base), card.toast_timer, card.toast_msg).overlay()
        );
    }

    card_el
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---
// Matches upstream KUI `apps/story/src/extra_story/affect_pro.rs`:
// `ExperimentCard::new("experiment-card", cx).with_default_open(true).with_default_metric("revenue")`.

var previews: ExperimentCard[16] = [ExperimentCard {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("experiment-card"); }
    buf48(str("experiment-card-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let card .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        card = new(sid)
            .with_default_open(true)
            .with_default_metric("revenue");
    }
    card.render(ui)
}
