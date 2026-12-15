// BreakdownChart — Interactive stacked breakdown bar chart with Measure / Slice / Segment
// dropdown pickers, spring-animated stacked bars, pointer hover tooltip, linked cross-highlighting
// matrix table (By segment / By slice), and toggleable legend.
// 1:1 source-level, visual, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/breakdown_chart.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_breakdown_chart;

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

const MAX_RECORDS: i64 = 256;
const MAX_DIMS: i64 = 8;
const MAX_MEASURES: i64 = 8;
const MAX_SLICES: i64 = 12;
const MAX_SEGS: i64 = 12;
const MAX_CELLS: i64 = 144;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:breakdown_chart:slot0",  "demo:breakdown_chart:slot1",
    "demo:breakdown_chart:slot2",  "demo:breakdown_chart:slot3",
    "demo:breakdown_chart:slot4",  "demo:breakdown_chart:slot5",
    "demo:breakdown_chart:slot6",  "demo:breakdown_chart:slot7",
    "demo:breakdown_chart:slot8",  "demo:breakdown_chart:slot9",
    "demo:breakdown_chart:slot10", "demo:breakdown_chart:slot11",
    "demo:breakdown_chart:slot12", "demo:breakdown_chart:slot13",
    "demo:breakdown_chart:slot14", "demo:breakdown_chart:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "bc-card") }
fn empty_seed_eid(base: u64) -> u64 { eid_key(base, "empty-seed") }
fn grand_roll_eid(base: u64) -> u64 { eid_key(base, "grand-roll") }
fn grand_roll_el_eid(base: u64) -> u64 { eid_key(base, "grand-roll-el") }
fn grand_unit_eid(base: u64) -> u64 { eid_key(base, "grand-unit") }

fn pick_measure_eid(base: u64) -> u64 { eid_key(base, "pick-measure") }
fn pick_slice_eid(base: u64) -> u64 { eid_key(base, "pick-slice") }
fn pick_segment_eid(base: u64) -> u64 { eid_key(base, "pick-segment") }

fn pick_measure_menu_eid(base: u64) -> u64 { eid_key(base, "pick-measure-menu") }
fn pick_slice_menu_eid(base: u64) -> u64 { eid_key(base, "pick-slice-menu") }
fn pick_segment_menu_eid(base: u64) -> u64 { eid_key(base, "pick-segment-menu") }

fn pick_measure_pop_eid(base: u64) -> u64 { eid_key(base, "pick-measure-pop") }
fn pick_slice_pop_eid(base: u64) -> u64 { eid_key(base, "pick-slice-pop") }
fn pick_segment_pop_eid(base: u64) -> u64 { eid_key(base, "pick-segment-pop") }

fn m_opt_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("m-opt-", key)) }
fn m_chk_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("m-chk-", key)) }
fn sl_opt_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("sl-opt-", key)) }
fn sl_chk_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("sl-chk-", key)) }
fn sg_opt_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("sg-opt-", key)) }
fn sg_chk_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("sg-chk-", key)) }
fn sg_opt_none_eid(base: u64) -> u64 { eid_key(base, "sg-opt-none") }
fn sg_chk_none_eid(base: u64) -> u64 { eid_key(base, "sg-chk-none") }

fn slice_col_eid(base: u64, s_idx: i64) -> u64 { eid_key(base, str("slice-col-", s_idx)) }
fn tip_pres_eid(base: u64) -> u64 { eid_key(base, "tip-pres") }
fn tip_tot_eid(base: u64) -> u64 { eid_key(base, "tip-tot") }
fn tip_title_eid(base: u64) -> u64 { eid_key(base, "tip-title") }

fn tmode_surface_eid(base: u64) -> u64 { eid_key(base, "tmode-ind") }
fn tmode_seg_eid(base: u64) -> u64 { eid_key(base, "tmode-by-segment") }
fn tmode_slice_eid(base: u64) -> u64 { eid_key(base, "tmode-by-slice") }

fn tseg_row_eid(base: u64, g_idx: i64) -> u64 { eid_key(base, str("tseg-row-", g_idx)) }
fn tseg_tot_eid(base: u64, g_idx: i64) -> u64 { eid_key(base, str("tseg-tot-", g_idx)) }
fn mcell_eid(base: u64, g_idx: i64, s_idx: i64) -> u64 { eid_key(base, str("mcell-", g_idx, "-", s_idx)) }

fn tsl_row_eid(base: u64, s_idx: i64) -> u64 { eid_key(base, str("tsl-row-", s_idx)) }
fn tsl_tot_eid(base: u64, s_idx: i64) -> u64 { eid_key(base, str("tsl-tot-", s_idx)) }
fn scell_eid(base: u64, s_idx: i64, g_idx: i64) -> u64 { eid_key(base, str("scell-", s_idx, "-", g_idx)) }

fn leg_chip_eid(base: u64, g_idx: i64) -> u64 { eid_key(base, str("leg-chip-", g_idx)) }
fn leg_reset_eid(base: u64) -> u64 { eid_key(base, "leg-reset") }

// --- UTF-8 Buffer, Formatting & Key Helpers ---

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

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn upper_ascii_buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    var idx: i64 = 0;
    while idx < n {
        var b = src[idx];
        if b >= 'a' && b <= 'z' { b -= 32; }
        out.push(b);
        idx += 1;
    }
    out
}

fn format_int_f64(v: f64) -> u8[..32] {
    var val = v;
    if val != val { val = 0.0; }
    if val < 0.0 && val > -0.5 { val = 0.0; }
    let rounded: i64 = if val >= 0.0 {
        floor(val + 0.5) as i64
    } else {
        -(floor(-val + 0.5) as i64)
    };
    buf32(str(rounded))
}

fn key_is_escape(kn: const u8[:]) -> bool {
    kn == "Escape" || kn == "escape"
}

fn escape_pressed(ui: const kui_ui::Ui&) -> bool {
    var idx: i64 = 0;
    while idx < ui.events.len {
        let ev = ui.events[idx];
        if ev.kind == kui_ui::UiEventKind.KeyDown && key_is_escape(ui.event_key_name(ev)) {
            return true;
        }
        idx += 1;
    }
    false
}

fn bc_card_shadow(dark: bool) -> kgpui::BoxShadow {
    kgpui::BoxShadow {
        offset: kgpui::Point { x: 0.0, y: if dark { 2.0 } else { 4.0 } },
        blur_radius: if dark { 8.0 } else { 12.0 },
        spread_radius: if dark { -1.0 } else { -2.0 },
        ink: kgpui::gray(0),
        opacity: if dark { 0.38 } else { 0.045 },
        inset: false,
    }
}

fn nice_axis_ceiling(raw: f64) -> f64 {
    if raw <= 10.0 { return 10.0; }
    let exp_val = floor(log10(raw));
    let ten: f64 = 10.0;
    let mag = pow(ten, exp_val);
    let norm = raw / mag;
    let step: f64 = if norm <= 1.2 {
        1.2
    } else if norm <= 1.5 {
        1.5
    } else if norm <= 2.0 {
        2.0
    } else if norm <= 2.5 {
        2.5
    } else if norm <= 5.0 {
        5.0
    } else {
        10.0
    };
    ceil(step * mag)
}

// --- Public Data Types (1:1 Rust Parity) ---

struct BreakdownField {
    key: u8[..16] = [],
    value: u8[..24] = [],
}

struct BreakdownMetric {
    key: u8[..16] = [],
    value: f64 = 0.0,
}

// One flat record aggregated by BreakdownChart.
struct BreakdownRecord {
    fields: BreakdownField[..4] = [],
    metrics: BreakdownMetric[..4] = [],
}

fn record_new() -> BreakdownRecord {
    BreakdownRecord { fields: [], metrics: [] }
}

// 0-arg overload matching Rust BreakdownRecord::new().
fn new() -> BreakdownRecord {
    record_new()
}

// Set a categorical dimension value on a BreakdownRecord.
fn with_field(rec: BreakdownRecord, key: const u8[:], value: const u8[:]) -> BreakdownRecord {
    var out = rec;
    let kbuf = buf16(key);
    let vbuf = buf24(value);
    var idx: i64 = 0;
    while idx < out.fields.len {
        if bytes_eq(out.fields[idx].key, kbuf) {
            out.fields[idx].value = vbuf;
            return out;
        }
        idx += 1;
    }
    if out.fields.len < 4 {
        out.fields.push(BreakdownField { key: kbuf, value: vbuf });
    }
    out
}

// Set a numeric metric value on a BreakdownRecord.
fn with_metric(rec: BreakdownRecord, key: const u8[:], value: f64) -> BreakdownRecord {
    var out = rec;
    let kbuf = buf16(key);
    var idx: i64 = 0;
    while idx < out.metrics.len {
        if bytes_eq(out.metrics[idx].key, kbuf) {
            out.metrics[idx].value = value;
            return out;
        }
        idx += 1;
    }
    if out.metrics.len < 4 {
        out.metrics.push(BreakdownMetric { key: kbuf, value: value });
    }
    out
}

fn field_value(rec: const BreakdownRecord&, key: const u8[:]) -> const u8[:], bool {
    var idx: i64 = 0;
    while idx < rec.fields.len {
        if bytes_eq(rec.fields[idx].key, key) {
            return rec.fields[idx].value, true;
        }
        idx += 1;
    }
    return "", false;
}

fn metric_value(rec: const BreakdownRecord&, key: const u8[:]) -> f64, bool {
    var idx: i64 = 0;
    while idx < rec.metrics.len {
        if bytes_eq(rec.metrics[idx].key, key) {
            return rec.metrics[idx].value, true;
        }
        idx += 1;
    }
    return 0.0, false;
}

struct BreakdownColor {
    value: u8[..24] = [],
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

// Categorical dimension definition (Status, Priority, Team, etc.).
struct BreakdownDimension {
    key: u8[..16] = [],
    label: u8[..48] = [],
    label_zh: u8[..48] = [],
    values: u8[..24][..12] = [],
    colors: BreakdownColor[..12] = [],
}

fn dimension_new(
    key: const u8[:],
    label: const u8[:],
    values: const u8[:][:],
) -> BreakdownDimension {
    var out = BreakdownDimension {
        key: buf16(key),
        label: buf48(label),
        label_zh: buf48(label),
        values: [],
        colors: [],
    };
    var idx: i64 = 0;
    while idx < values.len && out.values.len < MAX_SLICES {
        out.values.push(buf24(values[idx]));
        idx += 1;
    }
    out
}

// 3-arg overload matching Rust BreakdownDimension::new(key, label, values).
fn new(
    key: const u8[:],
    label: const u8[:],
    values: const u8[:][:],
) -> BreakdownDimension {
    dimension_new(key, label, values)
}

fn with_label_zh(dim: BreakdownDimension, zh: const u8[:]) -> BreakdownDimension {
    var out = dim;
    out.label_zh = buf48(zh);
    out
}

fn with_color(dim: BreakdownDimension, value: const u8[:], color: kgpui::Hsla) -> BreakdownDimension {
    var out = dim;
    let vbuf = buf24(value);
    var idx: i64 = 0;
    while idx < out.colors.len {
        if bytes_eq(out.colors[idx].value, vbuf) {
            out.colors[idx].color = color;
            return out;
        }
        idx += 1;
    }
    if out.colors.len < MAX_SEGS {
        out.colors.push(BreakdownColor { value: vbuf, color: color });
    }
    out
}

// Numeric measure definition (Task count, Story points, Cycle hours, etc.).
struct BreakdownMeasure {
    key: u8[..16] = [],
    label: u8[..48] = [],
    label_zh: u8[..48] = [],
    unit: u8[..24] = [],
    unit_zh: u8[..24] = [],
    has_field: bool = false,
    field: u8[..16] = [],
}

// Create a record-counting BreakdownMeasure.
fn count(key: const u8[:], label: const u8[:], unit: const u8[:]) -> BreakdownMeasure {
    BreakdownMeasure {
        key: buf16(key),
        label: buf48(label),
        label_zh: buf48(label),
        unit: buf24(unit),
        unit_zh: buf24(unit),
        has_field: false,
        field: [],
    }
}

// Create a field-summing BreakdownMeasure.
fn sum(
    key: const u8[:],
    label: const u8[:],
    unit: const u8[:],
    field: const u8[:],
) -> BreakdownMeasure {
    BreakdownMeasure {
        key: buf16(key),
        label: buf48(label),
        label_zh: buf48(label),
        unit: buf24(unit),
        unit_zh: buf24(unit),
        has_field: true,
        field: buf16(field),
    }
}

// Set localized Chinese label and unit suffix on a BreakdownMeasure.
fn with_zh(m: BreakdownMeasure, label_zh: const u8[:], unit_zh: const u8[:]) -> BreakdownMeasure {
    var out = m;
    out.label_zh = buf48(label_zh);
    out.unit_zh = buf24(unit_zh);
    out
}

// Row orientation of the linked breakdown table below the chart.
enum BreakdownTableMode {
    BySegment,
    BySlice,
}

fn table_mode_key(mode: BreakdownTableMode) -> const u8[:] {
    match mode {
        BySegment => "by-segment",
        BySlice => "by-slice",
    }
}

enum ActivePicker {
    None,
    Measure,
    Slice,
    Segment,
}

// Typed events emitted by BreakdownChart.
enum BreakdownChartEvent {
    MeasureChanged { key: u8[..16] },
    SliceChanged { key: u8[..16] },
    SegmentChanged { key: u8[..16] },
    SegmentVisibilityToggled { segment: u8[..24], visible: bool },
    SliceFocused { slice: u8[..24] },
}

// Aggregated matrix result returned by compute_matrix().
struct BreakdownMatrix {
    slices: u8[..24][..12] = [],
    segments: u8[..24][..12] = [],
    cells: f64[144] = [0.0; 144],
    slice_totals: f64[12] = [0.0; 12],
    segment_totals: f64[12] = [0.0; 12],
    grand_total: f64 = 0.0,
}

fn cell_at(mat: const BreakdownMatrix&, s_idx: i64, g_idx: i64) -> f64 {
    if s_idx < 0 || s_idx >= MAX_SLICES || g_idx < 0 || g_idx >= MAX_SEGS {
        return 0.0;
    }
    mat.cells[s_idx * MAX_SEGS + g_idx]
}

// --- Default Sprint 24 Dataset (212 tasks, built ONCE on chart init) ---

fn default_measures() -> BreakdownMeasure[..8] {
    var out: BreakdownMeasure[..8] = [];
    out.push(count("count", "Task count", "tasks").with_zh("任务数量", "项"));
    out.push(sum("points", "Story points", "pts", "points").with_zh("故事点数", "点"));
    out.push(sum("hours", "Cycle hours", "hrs", "hours").with_zh("执行工时", "小时"));
    out
}

fn default_dimensions() -> BreakdownDimension[..8] {
    var out: BreakdownDimension[..8] = [];
    let status_vals: const u8[:][6] = ["Backlog", "Todo", "In progress", "In review", "Done", "Canceled"];
    out.push(dimension_new("status", "Status", status_vals).with_label_zh("状态"));

    let prio_vals: const u8[:][5] = ["Urgent", "High", "Medium", "Low", "None"];
    out.push(
        dimension_new("priority", "Priority", prio_vals)
            .with_label_zh("优先级")
            .with_color("Urgent", kui_ui::rgb(0xf04438))
            .with_color("High", kui_ui::rgb(0xe8b000))
            .with_color("Medium", kui_ui::rgb(0x0190fe))
            .with_color("Low", kui_ui::rgb(0x6cbcf8))
    );

    let team_vals: const u8[:][4] = ["Core UI", "Runtime", "Platform", "Growth"];
    out.push(dimension_new("team", "Team", team_vals).with_label_zh("团队"));
    out
}

fn populate_default_sprint_records(dst: BreakdownRecord[..256]&) {
    dst.resize(0);
    let statuses: const u8[:][6] = ["Backlog", "Todo", "In progress", "In review", "Done", "Canceled"];
    let counts: i64[30] = [
        3,  6,  6,  8,  3,   // Backlog     (26)
        1,  7, 12, 11,  5,   // Todo        (36)
        1,  9, 12,  7,  5,   // In progress (34)
        0,  1,  6,  4,  2,   // In review   (13)
        7, 14, 23, 25, 27,   // Done        (96)
        0,  1,  3,  1,  2,   // Canceled    (7)
    ];
    let priorities: const u8[:][5] = ["Urgent", "High", "Medium", "Low", "None"];
    let teams: const u8[:][4] = ["Core UI", "Runtime", "Platform", "Growth"];
    let pts_by_prio: f64[5] = [8.0, 5.0, 3.0, 2.0, 1.0];
    let hrs_by_prio: f64[5] = [14.0, 9.0, 6.0, 3.0, 2.0];

    var seq: i64 = 0;
    var s_i: i64 = 0;
    while s_i < 6 {
        var p_i: i64 = 0;
        while p_i < 5 {
            let cnt = counts[s_i * 5 + p_i];
            var k: i64 = 0;
            while k < cnt && dst.len < MAX_RECORDS {
                let team = teams[seq % 4];
                seq += 1;
                var rec = BreakdownRecord { fields: [], metrics: [] };
                rec.fields.push(BreakdownField { key: buf16("status"), value: buf24(statuses[s_i]) });
                rec.fields.push(BreakdownField { key: buf16("priority"), value: buf24(priorities[p_i]) });
                rec.fields.push(BreakdownField { key: buf16("team"), value: buf24(team) });
                rec.metrics.push(BreakdownMetric { key: buf16("points"), value: pts_by_prio[p_i] });
                rec.metrics.push(BreakdownMetric { key: buf16("hours"), value: hrs_by_prio[p_i] });
                dst.push(rec);
                k += 1;
            }
            p_i += 1;
        }
        s_i += 1;
    }
}

// --- BreakdownChart Component State & API ---

struct BreakdownChart {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    title: u8[..64] = [],
    title_zh: u8[..64] = [],
    records: BreakdownRecord[..256] = [],
    dimensions: BreakdownDimension[..8] = [],
    measures: BreakdownMeasure[..8] = [],
    measure_key_buf: u8[..16] = [],
    slice_key_buf: u8[..16] = [],
    segment_key_buf: u8[..16] = [],
    table_mode: BreakdownTableMode = BreakdownTableMode.BySegment,
    hidden_segments: u8[..24][..12] = [],
    hovered_slice: u8[..24] = [],
    hovered_segment: u8[..24] = [],
    hover_from_pointer: bool = false,
    last_tip_slice: u8[..24] = [],
    bar_slides: kui_ui::Slide[144] = [kui_ui::Slide { omega: 12.47 }; 144],
    bars_seeded: bool = false,
    y_max_slide: kui_ui::Slide = kui_ui::Slide { to: 100.0, omega: 12.47 },
    col_spotlights: kui_ui::Slide[12] = [kui_ui::Slide { to: 1.0, omega: 20.14 }; 12],
    seg_spotlights: kui_ui::Slide[12] = [kui_ui::Slide { to: 1.0, omega: 20.14 }; 12],
    picker: ActivePicker = ActivePicker.None,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 560.0,
    last_vp_w: f32 = 0.0,
    events: BreakdownChartEvent[..16] = [],
}

type State = BreakdownChart;

fn reset_slides(bc: BreakdownChart&) {
    bc.bars_seeded = false;
    bc.y_max_slide = kui_ui::slide_new(100.0);
    var idx: i64 = 0;
    while idx < MAX_CELLS {
        bc.bar_slides[idx] = kui_ui::slide_new(0.0);
        idx += 1;
    }
    var sp: i64 = 0;
    while sp < MAX_SLICES {
        bc.col_spotlights[sp] = kui_ui::slide_snappy(1.0);
        bc.seg_spotlights[sp] = kui_ui::slide_snappy(1.0);
        sp += 1;
    }
}

fn init_chart(bc: BreakdownChart&, id: const u8[:]) {
    bc.initialized = true;
    bc.id_buf = buf64(id);
    bc.title = buf64("Sprint 24");
    bc.title_zh = buf64("第 24 迭代工作量拆分");
    populate_default_sprint_records(bc.records);
    bc.dimensions = default_dimensions();
    bc.measures = default_measures();
    bc.measure_key_buf = buf16("count");
    bc.slice_key_buf = buf16("status");
    bc.segment_key_buf = buf16("priority");
    bc.table_mode = BreakdownTableMode.BySegment;
    bc.hidden_segments.resize(0);
    bc.hovered_slice.resize(0);
    bc.hovered_segment.resize(0);
    bc.hover_from_pointer = false;
    bc.last_tip_slice.resize(0);
    bc.reset_slides();
    bc.picker = ActivePicker.None;
    bc.loading = false;
    bc.empty = false;
    bc.measured_width = 560.0;
    bc.last_vp_w = 0.0;
    bc.events.resize(0);
}

// 1-arg constructor matching Rust BreakdownChart::new(id, cx).
fn new(id: const u8[:]) -> BreakdownChart {
    var bc = BreakdownChart {};
    init_chart(bc, id);
    bc
}

fn id_str(bc: const BreakdownChart&) -> const u8[:] {
    if bc.id_buf.len > 0 { return bc.id_buf; }
    "breakdown-chart"
}

fn emit_event(bc: BreakdownChart&, ev: BreakdownChartEvent) {
    if bc.events.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < bc.events.len {
            bc.events[idx - 1] = bc.events[idx];
            idx += 1;
        }
        bc.events.resize(MAX_EVENTS - 1);
    }
    bc.events.push(ev);
}

fn clear_events(bc: BreakdownChart&) {
    bc.events.resize(0);
}

// --- Builders (1:1 Rust Parity) ---

fn with_title(bc: BreakdownChart, title: const u8[:]) -> BreakdownChart {
    var out = bc;
    out.title = buf64(title);
    out.title_zh = buf64(title);
    out
}

fn with_title_zh(bc: BreakdownChart, title_zh: const u8[:]) -> BreakdownChart {
    var out = bc;
    out.title_zh = buf64(title_zh);
    out
}

fn with_records(bc: BreakdownChart, records: const BreakdownRecord[:]) -> BreakdownChart {
    var out = bc;
    out.records.resize(0);
    var idx: i64 = 0;
    while idx < records.len && out.records.len < MAX_RECORDS {
        out.records.push(records[idx]);
        idx += 1;
    }
    out.bars_seeded = false;
    out
}

fn with_dimensions(bc: BreakdownChart, dimensions: const BreakdownDimension[:]) -> BreakdownChart {
    var out = bc;
    out.dimensions.resize(0);
    var idx: i64 = 0;
    while idx < dimensions.len && out.dimensions.len < MAX_DIMS {
        out.dimensions.push(dimensions[idx]);
        idx += 1;
    }
    if out.dimensions.len >= 1 {
        out.slice_key_buf = out.dimensions[0].key;
    }
    if out.dimensions.len >= 2 {
        out.segment_key_buf = out.dimensions[1].key;
    }
    out.hidden_segments.resize(0);
    out.bars_seeded = false;
    out
}

fn with_measures(bc: BreakdownChart, measures: const BreakdownMeasure[:]) -> BreakdownChart {
    var out = bc;
    out.measures.resize(0);
    var idx: i64 = 0;
    while idx < measures.len && out.measures.len < MAX_MEASURES {
        out.measures.push(measures[idx]);
        idx += 1;
    }
    if out.measures.len >= 1 {
        out.measure_key_buf = out.measures[0].key;
    }
    out.bars_seeded = false;
    out
}

fn with_default_measure(bc: BreakdownChart, key: const u8[:]) -> BreakdownChart {
    var out = bc;
    out.measure_key_buf = buf16(key);
    out
}

fn with_default_slice(bc: BreakdownChart, key: const u8[:]) -> BreakdownChart {
    var out = bc;
    out.slice_key_buf = buf16(key);
    out
}

fn with_default_segment(bc: BreakdownChart, key: const u8[:]) -> BreakdownChart {
    var out = bc;
    out.segment_key_buf = buf16(key);
    out
}

fn with_table_mode(bc: BreakdownChart, mode: BreakdownTableMode) -> BreakdownChart {
    var out = bc;
    out.table_mode = mode;
    out
}

fn with_loading(bc: BreakdownChart, loading: bool) -> BreakdownChart {
    var out = bc;
    out.loading = loading;
    out
}

fn with_empty(bc: BreakdownChart, empty: bool) -> BreakdownChart {
    var out = bc;
    out.empty = empty;
    out
}

// --- Getters & Mutators (1:1 Rust Parity) ---

fn measure_key(bc: const BreakdownChart&) -> const u8[:] { bc.measure_key_buf }
fn slice_key(bc: const BreakdownChart&) -> const u8[:] { bc.slice_key_buf }
fn segment_key(bc: const BreakdownChart&) -> const u8[:] { bc.segment_key_buf }

fn is_segment_hidden(bc: const BreakdownChart&, seg: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < bc.hidden_segments.len {
        if bytes_eq(bc.hidden_segments[idx], seg) { return true; }
        idx += 1;
    }
    false
}

fn has_hidden_segments(bc: const BreakdownChart&) -> bool {
    bc.hidden_segments.len > 0
}

fn find_measure_idx(bc: const BreakdownChart&, key: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < bc.measures.len {
        if bytes_eq(bc.measures[idx].key, key) { return idx; }
        idx += 1;
    }
    -1
}

fn find_dim_idx(bc: const BreakdownChart&, key: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < bc.dimensions.len {
        if bytes_eq(bc.dimensions[idx].key, key) { return idx; }
        idx += 1;
    }
    -1
}

fn set_measure(bc: BreakdownChart&, key: const u8[:]) -> bool {
    let m_idx = bc.find_measure_idx(key);
    if m_idx < 0 { return false; }
    bc.measure_key_buf = bc.measures[m_idx].key;
    bc.picker = ActivePicker.None;
    bc.emit_event(BreakdownChartEvent.MeasureChanged { key: bc.measure_key_buf });
    true
}

fn set_slice(bc: BreakdownChart&, key: const u8[:]) -> bool {
    let d_idx = bc.find_dim_idx(key);
    if d_idx < 0 { return false; }
    bc.slice_key_buf = bc.dimensions[d_idx].key;
    if bytes_eq(bc.segment_key_buf, bc.slice_key_buf) {
        bc.segment_key_buf = buf16("none");
        bc.hidden_segments.resize(0);
    }
    bc.hovered_slice.resize(0);
    bc.picker = ActivePicker.None;
    bc.emit_event(BreakdownChartEvent.SliceChanged { key: bc.slice_key_buf });
    true
}

fn set_segment(bc: BreakdownChart&, key: const u8[:]) -> bool {
    let is_none = bytes_eq(key, "none");
    if !is_none && bc.find_dim_idx(key) < 0 {
        return false;
    }
    bc.segment_key_buf = buf16(key);
    bc.hidden_segments.resize(0);
    bc.hovered_segment.resize(0);
    bc.picker = ActivePicker.None;
    bc.emit_event(BreakdownChartEvent.SegmentChanged { key: bc.segment_key_buf });
    true
}

fn toggle_segment_visibility(bc: BreakdownChart&, segment: const u8[:]) {
    let key = buf24(segment);
    var found: i64 = -1;
    var idx: i64 = 0;
    while idx < bc.hidden_segments.len {
        if bytes_eq(bc.hidden_segments[idx], key) {
            found = idx;
            break;
        }
        idx += 1;
    }
    var visible = false;
    if found >= 0 {
        var j = found + 1;
        while j < bc.hidden_segments.len {
            bc.hidden_segments[j - 1] = bc.hidden_segments[j];
            j += 1;
        }
        bc.hidden_segments.resize(bc.hidden_segments.len - 1);
        visible = true;
    } else {
        if bc.hidden_segments.len < MAX_SEGS {
            bc.hidden_segments.push(key);
        }
        visible = false;
    }
    bc.emit_event(BreakdownChartEvent.SegmentVisibilityToggled { segment: key, visible: visible });
}

fn reset_hidden_segments(bc: BreakdownChart&) {
    bc.hidden_segments.resize(0);
}

fn set_hovered_slice(bc: BreakdownChart&, slice: const u8[:]) {
    bc.hovered_slice = buf24(slice);
    bc.hover_from_pointer = false;
}

fn set_hovered_segment(bc: BreakdownChart&, seg: const u8[:]) {
    bc.hovered_segment = buf24(seg);
    bc.hover_from_pointer = false;
}

fn bar_slide_value(bc: const BreakdownChart&, s_idx: i64, g_idx: i64, reduced_motion: bool = false) -> f32 {
    if s_idx < 0 || s_idx >= MAX_SLICES || g_idx < 0 || g_idx >= MAX_SEGS {
        return 0.0;
    }
    let sl = bc.bar_slides[s_idx * MAX_SEGS + g_idx];
    if reduced_motion { return sl.to; }
    let val, _, _ = sl.sample(kui_ui::now_secs());
    val
}

fn seg_spotlight_value(bc: const BreakdownChart&, g_idx: i64, reduced_motion: bool = false) -> f32 {
    if g_idx < 0 || g_idx >= MAX_SEGS { return 1.0; }
    let sl = bc.seg_spotlights[g_idx];
    if reduced_motion { return sl.to; }
    let val, _, _ = sl.sample(kui_ui::now_secs());
    val
}

fn col_spotlight_value(bc: const BreakdownChart&, s_idx: i64, reduced_motion: bool = false) -> f32 {
    if s_idx < 0 || s_idx >= MAX_SLICES { return 1.0; }
    let sl = bc.col_spotlights[s_idx];
    if reduced_motion { return sl.to; }
    let val, _, _ = sl.sample(kui_ui::now_secs());
    val
}

fn y_max_slide_value(bc: const BreakdownChart&, reduced_motion: bool = false) -> f32 {
    if reduced_motion { return bc.y_max_slide.to; }
    let val, _, _ = bc.y_max_slide.sample(kui_ui::now_secs());
    val
}

// Compute (slices, segments, cells[s_idx * MAX_SEGS + g_idx], slice_totals, segment_totals, grand_total).
fn compute_matrix(bc: const BreakdownChart&) -> BreakdownMatrix {
    var mat = BreakdownMatrix {};
    let sl_dim_i = bc.find_dim_idx(bc.slice_key_buf);
    if sl_dim_i >= 0 {
        var vi: i64 = 0;
        while vi < bc.dimensions[sl_dim_i].values.len && mat.slices.len < MAX_SLICES {
            mat.slices.push(bc.dimensions[sl_dim_i].values[vi]);
            vi += 1;
        }
    }

    let unstacked = bytes_eq(bc.segment_key_buf, "none");
    if unstacked {
        mat.segments.push(buf24("Total"));
    } else {
        let sg_dim_i = bc.find_dim_idx(bc.segment_key_buf);
        if sg_dim_i >= 0 {
            var gi: i64 = 0;
            while gi < bc.dimensions[sg_dim_i].values.len && mat.segments.len < MAX_SEGS {
                mat.segments.push(bc.dimensions[sg_dim_i].values[gi]);
                gi += 1;
            }
        }
        if mat.segments.len == 0 {
            mat.segments.push(buf24("Total"));
        }
    }

    let m_idx = bc.find_measure_idx(bc.measure_key_buf);
    let use_field = m_idx >= 0 && bc.measures[m_idx].has_field;
    var metric_key: u8[..16] = [];
    if use_field {
        metric_key = bc.measures[m_idx].field;
    }

    var ri: i64 = 0;
    while ri < bc.records.len {
        let rec = bc.records[ri];
        let sv, has_sv = rec.field_value(bc.slice_key_buf);
        if has_sv {
            var s_idx: i64 = -1;
            var si: i64 = 0;
            while si < mat.slices.len {
                if bytes_eq(mat.slices[si], sv) { s_idx = si; break; }
                si += 1;
            }
            if s_idx >= 0 {
                var g_idx: i64 = -1;
                if unstacked {
                    g_idx = 0;
                } else {
                    let gv, has_gv = rec.field_value(bc.segment_key_buf);
                    if has_gv {
                        var gi2: i64 = 0;
                        while gi2 < mat.segments.len {
                            if bytes_eq(mat.segments[gi2], gv) { g_idx = gi2; break; }
                            gi2 += 1;
                        }
                    }
                }
                if g_idx >= 0 {
                    var val: f64 = 1.0;
                    if use_field {
                        let mv, has_mv = rec.metric_value(metric_key);
                        if has_mv && mv == mv && abs(mv) < 1e300 && mv > 0.0 {
                            val = mv;
                        } else {
                            val = 0.0;
                        }
                    }
                    let slot = s_idx * MAX_SEGS + g_idx;
                    mat.cells[slot] = mat.cells[slot] + val;
                }
            }
        }
        ri += 1;
    }

    var s_i: i64 = 0;
    while s_i < mat.slices.len {
        var stot: f64 = 0.0;
        var g_i: i64 = 0;
        while g_i < mat.segments.len {
            let cv = mat.cells[s_i * MAX_SEGS + g_i];
            mat.segment_totals[g_i] = mat.segment_totals[g_i] + cv;
            if !bc.is_segment_hidden(mat.segments[g_i]) {
                stot = stot + cv;
                mat.grand_total = mat.grand_total + cv;
            }
            g_i += 1;
        }
        mat.slice_totals[s_i] = stot;
        s_i += 1;
    }
    mat
}

fn segment_color(bc: const BreakdownChart&, seg_name: const u8[:], seg_idx: i64, p: kui::ProPalette) -> kgpui::Hsla {
    if bytes_eq(bc.segment_key_buf, "none") {
        return p.blue;
    }
    let sg_dim_i = bc.find_dim_idx(bc.segment_key_buf);
    if sg_dim_i >= 0 {
        var ci: i64 = 0;
        while ci < bc.dimensions[sg_dim_i].colors.len {
            if bytes_eq(bc.dimensions[sg_dim_i].colors[ci].value, seg_name) {
                return bc.dimensions[sg_dim_i].colors[ci].color;
            }
            ci += 1;
        }
    }
    let fallback: kgpui::Hsla[7] = [
        kui_ui::rgb(0xf04438),
        kui_ui::rgb(0xe8b000),
        p.blue,
        kui_ui::rgb(0x6cbcf8),
        if p.dark { kui_ui::rgb(0x52525b) } else { kui_ui::rgb(0xd4d4d8) },
        p.purple,
        p.teal,
    ];
    fallback[seg_idx % 7]
}

fn find_label_idx(labels: const u8[..24][:], target: const u8[:]) -> i64 {
    if target.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < labels.len {
        if bytes_eq(labels[idx], target) { return idx; }
        idx += 1;
    }
    -1
}

// --- Loop-Bearing UI Builder Helpers (libtcc -O2 safe: dynamic slices + while, no `e` locals) ---

fn render_rolling_int(
    ui: kui_ui::Ui&,
    roll_id: u64,
    value: f64,
    font_sz: f32,
    color: kgpui::Hsla,
    medium: bool = true,
    el_eid: u64 = 0,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, roll_id, value);
    let txt = format_int_f64(shown);
    var label = kui_ui::text_el(ui, txt).text_size(font_sz).text_color(color).whitespace_nowrap();
    if medium { label = label.font_medium(); }
    var wrap = kui_ui::div(ui).relative().top(dy).child(label);
    if el_eid != 0 { wrap = wrap.id_u64(el_eid); }
    wrap
}

fn build_measure_menu(
    ui: kui_ui::Ui&,
    base: u64,
    measures: const BreakdownMeasure[:],
    active_key: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .id_u64(pick_measure_menu_eid(base))
        .role(kgpui::Role.Menu)
        .w(168.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < measures.len {
        let m = measures[idx];
        let sel = bytes_eq(m.key, active_key);
        let mlbl = kui::tr(ui, m.label, m.label_zh);
        let chk_id = m_chk_eid(base, m.key);
        let chk_t = kui::pro_phase(ui, chk_id, sel, 0.25, 0.25);
        var opt = kui_ui::div(ui)
            .id_u64(m_opt_eid(base, m.key))
            .role(kgpui::Role.MenuItem)
            .aria_label(mlbl)
            .selected(sel)
            .tab_index(0)
            .w_full()
            .h(28.0)
            .px_pad(8.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_between()
            .cursor_pointer()
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .child(kui_ui::text_el(ui, mlbl).text_size(12.5).text_color(p.ink).whitespace_nowrap());
        if sel || chk_t > 0.01 {
            opt = opt.child(kui::pro_check_draw(ui, chk_id, sel, 14.0, false, p.blue));
        }
        menu = menu.child(opt);
        idx += 1;
    }
    menu
}

fn build_slice_menu(
    ui: kui_ui::Ui&,
    base: u64,
    dims: const BreakdownDimension[:],
    active_key: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .id_u64(pick_slice_menu_eid(base))
        .role(kgpui::Role.Menu)
        .w(160.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < dims.len {
        let dim = dims[idx];
        let sel = bytes_eq(dim.key, active_key);
        let dlbl = kui::tr(ui, dim.label, dim.label_zh);
        let chk_id = sl_chk_eid(base, dim.key);
        let chk_t = kui::pro_phase(ui, chk_id, sel, 0.25, 0.25);
        var opt = kui_ui::div(ui)
            .id_u64(sl_opt_eid(base, dim.key))
            .role(kgpui::Role.MenuItem)
            .aria_label(dlbl)
            .selected(sel)
            .tab_index(0)
            .w_full()
            .h(28.0)
            .px_pad(8.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_between()
            .cursor_pointer()
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .child(kui_ui::text_el(ui, dlbl).text_size(12.5).text_color(p.ink).whitespace_nowrap());
        if sel || chk_t > 0.01 {
            opt = opt.child(kui::pro_check_draw(ui, chk_id, sel, 14.0, false, p.blue));
        }
        menu = menu.child(opt);
        idx += 1;
    }
    menu
}

fn build_segment_menu(
    ui: kui_ui::Ui&,
    base: u64,
    dims: const BreakdownDimension[:],
    cur_slice_key: const u8[:],
    active_key: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .id_u64(pick_segment_menu_eid(base))
        .role(kgpui::Role.Menu)
        .w(160.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(1.0);
    var idx: i64 = 0;
    while idx < dims.len {
        let dim = dims[idx];
        if !bytes_eq(dim.key, cur_slice_key) {
            let sel = bytes_eq(dim.key, active_key);
            let dlbl = kui::tr(ui, dim.label, dim.label_zh);
            let chk_id = sg_chk_eid(base, dim.key);
            let chk_t = kui::pro_phase(ui, chk_id, sel, 0.25, 0.25);
            var opt = kui_ui::div(ui)
                .id_u64(sg_opt_eid(base, dim.key))
                .role(kgpui::Role.MenuItem)
                .aria_label(dlbl)
                .selected(sel)
                .tab_index(0)
                .w_full()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, dlbl).text_size(12.5).text_color(p.ink).whitespace_nowrap());
            if sel || chk_t > 0.01 {
                opt = opt.child(kui::pro_check_draw(ui, chk_id, sel, 14.0, false, p.blue));
            }
            menu = menu.child(opt);
        }
        idx += 1;
    }

    let none_sel = bytes_eq(active_key, "none");
    let none_lbl = kui::tr(ui, "None", "不拆分");
    let none_chk_id = sg_chk_none_eid(base);
    let none_chk_t = kui::pro_phase(ui, none_chk_id, none_sel, 0.25, 0.25);
    var none_opt = kui_ui::div(ui)
        .id_u64(sg_opt_none_eid(base))
        .role(kgpui::Role.MenuItem)
        .aria_label(none_lbl)
        .selected(none_sel)
        .tab_index(0)
        .w_full()
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .justify_between()
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, none_lbl).text_size(12.5).text_color(p.ink).whitespace_nowrap());
    if none_sel || none_chk_t > 0.01 {
        none_opt = none_opt.child(kui::pro_check_draw(ui, none_chk_id, none_sel, 14.0, false, p.blue));
    }
    menu.child(none_opt)
}

fn build_picker_col(
    ui: kui_ui::Ui&,
    trig_eid: u64,
    lbl_eid: u64,
    pop_pres_eid: u64,
    label: const u8[:],
    val: const u8[:],
    open: bool,
    menu_el: kui_ui::El,
    show_menu: bool,
    pop_amt: f32,
    align_right: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let trig_hovered = ui.is_hovered(trig_eid);
    let trig_bg = if p.dark { kui_ui::rgb(0x232326) } else { p.card };
    let trig_bd = if open || trig_hovered { p.line_strong } else { p.line };
    let aria_txt = str(label, ": ", val);

    let trigger = kui_ui::div(ui)
        .id_u64(trig_eid)
        .role(kgpui::Role.Button)
        .aria_label(aria_txt)
        .expanded(open)
        .tab_index(0)
        .w_full()
        .h(28.0)
        .pl(9.0)
        .pr(6.0)
        .rounded(6.0)
        .bg(trig_bg)
        .border_1()
        .border_color(trig_bd)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(4.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .overflow_hidden()
                .child(kui::pro_swap_label(ui, lbl_eid, val, 12.5, p.strong, true))
        )
        .child(kui::pro_icon(
            ui,
            if open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
            14.0,
            p.muted,
        ));

    var col = kui_ui::div(ui)
        .flex_1()
        .min_w(if narrow { 130.0 } else { 0.0 })
        .relative()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .pl(2.0)
                .child(kui_ui::text_el(ui, label).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(trigger);

    if show_menu {
        let dy = 5.0 * (1.0 - pop_amt);
        var pop_wrap = kui_ui::div(ui)
            .overlay()
            .absolute()
            .z_index(30)
            .top(50.0 + dy)
            .opacity(pop_amt)
            .child(menu_el);
        if align_right {
            pop_wrap = pop_wrap.right(0.0);
        } else {
            pop_wrap = pop_wrap.left(0.0);
        }
        col = col.child(pop_wrap);
    }
    let _ = pop_pres_eid;
    col
}

fn build_grid_layer(ui: kui_ui::Ui&, y_max: f64, plot_h: f32, p: kui::ProPalette) -> kui_ui::El {
    var grid = kui_ui::div(ui).absolute().inset_0();
    var step: i64 = 0;
    while step <= 5 {
        let frac = (step as f32) / 5.0;
        let val = y_max * ((1.0 - frac) as f64);
        let y_px = frac * plot_h;
        let is_zero = step == 5;
        let tick_txt = format_int_f64(val);
        grid = grid
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(0.0)
                    .right(34.0)
                    .top(y_px)
                    .h(1.0)
                    .bg(if is_zero { p.line_strong } else { p.line })
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .right(0.0)
                    .top(y_px - 8.0)
                    .w(30.0)
                    .flex_row()
                    .justify_end()
                    .child(kui_ui::text_el(ui, tick_txt).text_size(10.5).text_color(p.muted).whitespace_nowrap())
            );
        step += 1;
    }
    grid
}

fn build_bar_stack(
    ui: kui_ui::Ui&,
    bar_w: f32,
    n_segs: i64,
    anim_hs: const f32[:],
    seg_cols: const kgpui::Hsla[:],
    seg_alphas: const f32[:],
) -> kui_ui::El {
    var stack_col = kui_ui::div(ui)
        .w(bar_w)
        .rounded_tl(3.5)
        .rounded_tr(3.5)
        .overflow_hidden()
        .flex_col()
        .gap(1.0);
    // Push in reverse segment order (top segment first, segment 0 at the bottom), matching Rust flex_col_reverse!
    var top_seen = false;
    var g_idx: i64 = n_segs - 1;
    while g_idx >= 0 {
        let ah = anim_hs[g_idx];
        if ah > 0.4 {
            let base_c = seg_cols[g_idx];
            let seg_c = base_c.opacity(base_c.a * seg_alphas[g_idx]);
            var seg_bar = kui_ui::div(ui).w_full().flex_none().h(ah).bg(seg_c);
            if !top_seen {
                seg_bar = seg_bar.rounded_tl(3.5).rounded_tr(3.5);
                top_seen = true;
            }
            stack_col = stack_col.child(seg_bar);
        }
        g_idx -= 1;
    }
    stack_col
}

fn build_bars_and_xaxis(
    ui: kui_ui::Ui&,
    base: u64,
    slices: const u8[..24][:],
    n_segs: i64,
    slice_totals: const f64[:],
    anim_heights: const f32[:],
    col_alphas: const f32[:],
    seg_alphas: const f32[:],
    seg_cols: const kgpui::Hsla[:],
    hovered_slice: const u8[:],
    unit_text: const u8[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El, kui_ui::El {
    let bar_w: f32 = if narrow { 14.0 } else { 18.0 };
    var bars_row = kui_ui::div(ui)
        .absolute()
        .top(0.0)
        .bottom(0.0)
        .left(0.0)
        .right(34.0)
        .flex_row()
        .items_end()
        .gap(6.0);
    var xaxis_row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .mt(8.0)
        .pr(34.0)
        .flex_row()
        .items_center()
        .gap(6.0);

    var s_idx: i64 = 0;
    while s_idx < slices.len {
        let s_name = slices[s_idx];
        let s_tot = slice_totals[s_idx];
        let slice_active = hovered_slice.len > 0 && bytes_eq(hovered_slice, s_name);
        let row_off = s_idx * MAX_SEGS;
        let stack_col = build_bar_stack(
            ui,
            bar_w,
            n_segs,
            anim_heights[row_off..(row_off + MAX_SEGS)],
            seg_cols,
            seg_alphas,
        );

        var bar_slot = kui_ui::div(ui)
            .w(bar_w)
            .h_full()
            .relative()
            .flex_col()
            .justify_end();
        if slice_active {
            bar_slot = bar_slot.child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .rounded_tl(3.5)
                    .rounded_tr(3.5)
                    .bg(p.hover)
            );
        }
        bar_slot = bar_slot.child(stack_col);

        let col_aria = str(s_name, ": ", format_int_f64(s_tot), " ", unit_text);
        let col_btn = kui_ui::div(ui)
            .id_u64(slice_col_eid(base, s_idx))
            .role(kgpui::Role.Button)
            .aria_label(col_aria)
            .tab_index(0)
            .flex_1()
            .min_w_0()
            .h_full()
            .relative()
            .rounded(6.0)
            .opacity(col_alphas[s_idx])
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_end()
            .justify_center()
            .child(bar_slot);
        bars_row = bars_row.child(col_btn);

        let x_child = if slice_active {
            kui_ui::div(ui)
                .px_pad(6.0)
                .h(20.0)
                .rounded(5.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, s_name)
                        .min_w_0()
                        .truncate()
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.ink)
                )
        } else {
            kui_ui::text_el(ui, s_name)
                .min_w_0()
                .truncate()
                .text_size(11.0)
                .text_color(p.muted)
        };
        xaxis_row = xaxis_row.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .h(22.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(x_child)
        );
        s_idx += 1;
    }

    return bars_row, xaxis_row;
}

fn build_tooltip_rows(
    ui: kui_ui::Ui&,
    segs: const u8[..24][:],
    hidden_flags: const bool[:],
    row_vals: const f64[:],
    seg_cols: const kgpui::Hsla[:],
    seg_alphas: const f32[:],
    hovered_segment: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var tip_rows = kui_ui::div(ui)
        .mt(5.0)
        .pt(5.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(2.0);
    var g_idx: i64 = 0;
    while g_idx < segs.len {
        if !hidden_flags[g_idx] {
            let g_name = segs[g_idx];
            let val = row_vals[g_idx];
            let sw = seg_cols[g_idx];
            let seg_hi = hovered_segment.len > 0 && bytes_eq(hovered_segment, g_name);
            var name_el = kui_ui::text_el(ui, g_name)
                .text_size(11.5)
                .text_color(if seg_hi { p.strong } else { p.text })
                .whitespace_nowrap();
            if seg_hi { name_el = name_el.font_medium(); }
            tip_rows = tip_rows.child(
                kui_ui::div(ui)
                    .opacity(max(seg_alphas[g_idx], 0.45))
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(sw))
                            .child(name_el)
                    )
                    .child(
                        kui_ui::text_el(ui, format_int_f64(val))
                            .text_size(11.5)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
            );
        }
        g_idx += 1;
    }
    tip_rows
}

fn build_by_segment_head(
    ui: kui_ui::Ui&,
    slices: const u8[..24][:],
    cur_seg_lbl: const u8[:],
    hovered_slice: const u8[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var head = kui_ui::div(ui)
        .w_full()
        .h(30.0)
        .px_pad(16.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w(96.0)
                .flex_none()
                .child(kui_ui::text_el(ui, upper_ascii_buf48(cur_seg_lbl)).truncate().text_size(10.0).font_medium().text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .w(54.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "TOTAL", "合计")).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );

    if !narrow {
        var s_idx: i64 = 0;
        while s_idx < slices.len {
            let s_name = slices[s_idx];
            let s_act = hovered_slice.len > 0 && bytes_eq(hovered_slice, s_name);
            head = head.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, upper_ascii_buf48(s_name))
                            .truncate()
                            .text_size(10.0)
                            .font_medium()
                            .text_color(if s_act { p.ink } else { p.muted })
                    )
            );
            s_idx += 1;
        }
    } else {
        head = head.child(
            kui_ui::div(ui)
                .flex_1()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "SHARE", "占比")).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }
    head
}

fn build_by_segment_row_cells(
    ui: kui_ui::Ui&,
    base: u64,
    g_idx: i64,
    slices: const u8[..24][:],
    cells: const f64[:],
    hovered_slice: const u8[:],
    row_active: bool,
    row_el: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    var out = row_el;
    var s_idx: i64 = 0;
    while s_idx < slices.len {
        let s_name = slices[s_idx];
        let v = cells[s_idx * MAX_SEGS + g_idx];
        let s_act = hovered_slice.len > 0 && bytes_eq(hovered_slice, s_name);
        let cell_hot = s_act && row_active;
        var val_txt = kui_ui::text_el(ui, format_int_f64(v))
            .text_size(12.5)
            .text_color(if cell_hot { p.strong } else if s_act || row_active { p.ink } else { p.text })
            .whitespace_nowrap();
        if s_act || row_active { val_txt = val_txt.font_medium(); }
        out = out.child(
            kui_ui::div(ui)
                .id_u64(mcell_eid(base, g_idx, s_idx))
                .flex_1()
                .min_w_0()
                .h(24.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(if cell_hot { p.select } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_end()
                .child(val_txt)
        );
        s_idx += 1;
    }
    out
}

fn build_by_segment_table(
    ui: kui_ui::Ui&,
    base: u64,
    slices: const u8[..24][:],
    segs: const u8[..24][:],
    cells: const f64[:],
    seg_totals: const f64[:],
    hidden_flags: const bool[:],
    seg_cols: const kgpui::Hsla[:],
    seg_alphas: const f32[:],
    grand_total: f64,
    cur_seg_lbl: const u8[:],
    hovered_slice: const u8[:],
    hovered_segment: const u8[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let head = build_by_segment_head(ui, slices, cur_seg_lbl, hovered_slice, narrow, p);
    var body = kui_ui::div(ui).w_full().flex_col();
    var g_idx: i64 = 0;
    while g_idx < segs.len {
        let g_name = segs[g_idx];
        let hidden = hidden_flags[g_idx];
        let row_sum = seg_totals[g_idx];
        let row_active = hovered_segment.len > 0 && bytes_eq(hovered_segment, g_name);
        let sw = seg_cols[g_idx];
        let row_alpha: f32 = if hidden { 0.40 } else { max(seg_alphas[g_idx], 0.55) };
        let row_aria = str(g_name, ": ", format_int_f64(row_sum));

        var tr_el = kui_ui::div(ui)
            .id_u64(tseg_row_eid(base, g_idx))
            .role(kgpui::Role.Button)
            .aria_label(row_aria)
            .tab_index(0)
            .w_full()
            .h(34.0)
            .px_pad(16.0)
            .border_t_1()
            .border_color(p.line)
            .bg(if row_active { p.hover } else { kgpui::transparent_black() })
            .opacity(row_alpha)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w(96.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(sw))
                    .child(
                        kui_ui::text_el(ui, g_name)
                            .min_w_0()
                            .truncate()
                            .text_size(12.5)
                            .font_medium()
                            .text_color(p.ink)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w(54.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(render_rolling_int(ui, tseg_tot_eid(base, g_idx), row_sum, 12.5, p.ink, true))
            );

        if !narrow {
            tr_el = build_by_segment_row_cells(ui, base, g_idx, slices, cells, hovered_slice, row_active, tr_el, p);
        } else {
            let share: f64 = if grand_total > 0.0 && !hidden {
                (row_sum / grand_total) * 100.0
            } else {
                0.0
            };
            tr_el = tr_el.child(
                kui_ui::div(ui)
                    .flex_1()
                    .flex_row()
                    .justify_end()
                    .child(kui_ui::text_el(ui, str(format_int_f64(share), "%")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        }
        body = body.child(tr_el);
        g_idx += 1;
    }
    kui_ui::div(ui).w_full().flex_col().child(head).child(body)
}

fn build_by_slice_head(
    ui: kui_ui::Ui&,
    segs: const u8[..24][:],
    seg_cols: const kgpui::Hsla[:],
    cur_slice_lbl: const u8[:],
    hovered_segment: const u8[:],
    stacked: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var head = kui_ui::div(ui)
        .w_full()
        .h(30.0)
        .px_pad(16.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w(108.0)
                .flex_none()
                .child(kui_ui::text_el(ui, upper_ascii_buf48(cur_slice_lbl)).truncate().text_size(10.0).font_medium().text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .w(64.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "TOTAL", "合计")).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );

    if !narrow && stacked {
        var g_idx: i64 = 0;
        while g_idx < segs.len {
            let g_name = segs[g_idx];
            let sw = seg_cols[g_idx];
            let g_act = hovered_segment.len > 0 && bytes_eq(hovered_segment, g_name);
            head = head.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(4.0)
                    .child(kui_ui::div(ui).size(6.0).flex_none().rounded(1.5).bg(sw))
                    .child(
                        kui_ui::text_el(ui, upper_ascii_buf48(g_name))
                            .min_w_0()
                            .truncate()
                            .text_size(10.0)
                            .font_medium()
                            .text_color(if g_act { p.ink } else { p.muted })
                    )
            );
            g_idx += 1;
        }
    }
    head
}

fn build_by_slice_row_cells(
    ui: kui_ui::Ui&,
    base: u64,
    s_idx: i64,
    segs: const u8[..24][:],
    hidden_flags: const bool[:],
    cells: const f64[:],
    hovered_segment: const u8[:],
    row_act: bool,
    row_el: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    var out = row_el;
    var g_idx: i64 = 0;
    while g_idx < segs.len {
        let g_name = segs[g_idx];
        let hidden = hidden_flags[g_idx];
        let v = cells[s_idx * MAX_SEGS + g_idx];
        let g_act = hovered_segment.len > 0 && bytes_eq(hovered_segment, g_name);
        let cell_hot = row_act && g_act;
        var val_txt = kui_ui::text_el(ui, format_int_f64(v))
            .text_size(12.5)
            .text_color(if cell_hot { p.strong } else { p.text })
            .whitespace_nowrap();
        if cell_hot { val_txt = val_txt.font_medium(); }
        out = out.child(
            kui_ui::div(ui)
                .id_u64(scell_eid(base, s_idx, g_idx))
                .flex_1()
                .min_w_0()
                .h(24.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(if cell_hot { p.select } else { kgpui::transparent_black() })
                .opacity(if hidden { 0.35 } else { 1.0 })
                .flex_row()
                .items_center()
                .justify_end()
                .child(val_txt)
        );
        g_idx += 1;
    }
    out
}

fn build_by_slice_table(
    ui: kui_ui::Ui&,
    base: u64,
    slices: const u8[..24][:],
    segs: const u8[..24][:],
    cells: const f64[:],
    slice_totals: const f64[:],
    hidden_flags: const bool[:],
    seg_cols: const kgpui::Hsla[:],
    col_alphas: const f32[:],
    cur_slice_lbl: const u8[:],
    hovered_slice: const u8[:],
    hovered_segment: const u8[:],
    stacked: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let head = build_by_slice_head(ui, segs, seg_cols, cur_slice_lbl, hovered_segment, stacked, narrow, p);
    var body = kui_ui::div(ui).w_full().flex_col();
    var s_idx: i64 = 0;
    while s_idx < slices.len {
        let s_name = slices[s_idx];
        let s_tot = slice_totals[s_idx];
        let row_act = hovered_slice.len > 0 && bytes_eq(hovered_slice, s_name);
        let row_aria = str(s_name, ": ", format_int_f64(s_tot));

        var tr_el = kui_ui::div(ui)
            .id_u64(tsl_row_eid(base, s_idx))
            .role(kgpui::Role.Button)
            .aria_label(row_aria)
            .tab_index(0)
            .w_full()
            .h(34.0)
            .px_pad(16.0)
            .border_t_1()
            .border_color(p.line)
            .bg(if row_act { p.hover } else { kgpui::transparent_black() })
            .opacity(max(col_alphas[s_idx], 0.55))
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w(108.0)
                    .flex_none()
                    .child(kui_ui::text_el(ui, s_name).truncate().text_size(12.5).font_medium().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .w(64.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(render_rolling_int(ui, tsl_tot_eid(base, s_idx), s_tot, 12.5, p.ink, true))
            );

        if !narrow && stacked {
            tr_el = build_by_slice_row_cells(ui, base, s_idx, segs, hidden_flags, cells, hovered_segment, row_act, tr_el, p);
        }
        body = body.child(tr_el);
        s_idx += 1;
    }
    kui_ui::div(ui).w_full().flex_col().child(head).child(body)
}

fn build_legend_footer(
    ui: kui_ui::Ui&,
    base: u64,
    segs: const u8[..24][:],
    hidden_flags: const bool[:],
    seg_cols: const kgpui::Hsla[:],
    seg_alphas: const f32[:],
    hovered_segment: const u8[:],
    has_hidden: bool,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var strip = kui_ui::div(ui).flex_1().min_w_0().flex_row().flex_wrap().items_center().gap(4.0);
    var g_idx: i64 = 0;
    while g_idx < segs.len {
        let g_name = segs[g_idx];
        let hidden = hidden_flags[g_idx];
        let sw = seg_cols[g_idx];
        let is_hov = hovered_segment.len > 0 && bytes_eq(hovered_segment, g_name);
        let chip_sel = is_hov && !hidden;
        let chip_id = leg_chip_eid(base, g_idx);

        let hov_t = kui::pro_snappy(ui, eid_key(chip_id, "hov"), ui.is_hovered(chip_id));
        let prs_t = kui::pro_snappy(ui, eid_key(chip_id, "prs"), ui.control_pressed(chip_id));
        let sel_t = kui::pro_phase(ui, eid_key(chip_id, "sel"), chip_sel, 0.20, 0.20);
        let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, max(hov_t, sel_t * 0.65));
        let bd_c = kui::pro_mix_color(kgpui::transparent_black(), sw.opacity(0.32), max(hov_t, sel_t));
        let dy: f32 = if rm { 0.0 } else { 0.5 * prs_t };
        let chip_alpha: f32 = if hidden {
            0.42
        } else {
            kui_ui::clampf(0.45 + 0.55 * seg_alphas[g_idx], 0.45, 1.0)
        };

        strip = strip.child(
            kui_ui::div(ui)
                .id_u64(chip_id)
                .role(kgpui::Role.Button)
                .aria_label(str("Toggle ", g_name))
                .selected(chip_sel)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(bg_c)
                .border_1()
                .border_color(bd_c)
                .opacity(chip_alpha)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(dy)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(sw))
                        .child(
                            kui_ui::text_el(ui, g_name)
                                .text_size(12.0)
                                .font_medium()
                                .text_color(if is_hov { p.ink } else { p.text })
                                .whitespace_nowrap()
                        )
                )
        );
        g_idx += 1;
    }

    var footer = kui_ui::div(ui)
        .w_full()
        .min_h(42.0)
        .px_pad(10.0)
        .py_pad(6.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(strip);

    if has_hidden {
        let rst_id = leg_reset_eid(base);
        let rst_hov = kui::pro_snappy(ui, eid_key(rst_id, "hov"), ui.is_hovered(rst_id));
        let rst_prs = kui::pro_snappy(ui, eid_key(rst_id, "prs"), ui.control_pressed(rst_id));
        let rst_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, rst_hov);
        let rst_bd = kui::pro_mix_color(kgpui::transparent_black(), p.blue.opacity(0.28), rst_hov);
        let rst_dy: f32 = if rm { 0.0 } else { 0.5 * rst_prs };
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(rst_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Show all segments", "恢复全部"))
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(rst_bg)
                .border_1()
                .border_color(rst_bd)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(rst_dy)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置"))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.blue)
                                .whitespace_nowrap()
                        )
                )
        );
    }
    footer
}

fn render_loading_state(ui: kui_ui::Ui&, base: u64, width: f32, rm: bool, p: kui::ProPalette) -> kui_ui::El {
    var phase: f32 = 0.3;
    if !rm {
        let cyc = (kui_ui::now_secs() % 1.6) / 1.6;
        phase = cyc as f32;
        ui.request_animation_frame();
    }
    let inner_w = min(520.0, max(160.0, min(580.0, width) - 32.0));
    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(580.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(16.0)
        .flex_col()
        .gap(14.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, min(200.0, inner_w), 18.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_w, 32.0, 6.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_w, 190.0, 8.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, inner_w, 120.0, 6.0, phase));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Breakdown chart loading", "拆分图表加载中"))
        .busy(true)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let seed_id = empty_seed_eid(base);
    let cta_lbl = kui::tr(ui, "Load Sprint 24 data", "加载示例数据");
    let cta_btn = kui_ui::div(ui)
        .id_u64(seed_id)
        .role(kgpui::Role.Button)
        .aria_label(cta_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.card)
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, cta_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    let empty_body = kui_ui::div(ui)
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
            kui_ui::text_el(ui, kui::tr(ui, "No records to break down", "暂无可拆分的记录数据"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Supply task, ticket, or order records to inspect stacked slices.",
                    "传入任务、工单或订单记录以查看多维堆叠拆分图。",
                ),
            )
            .max_w(320.0)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center()
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn));

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(580.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(bc_card_shadow(p.dark))
        .flex_col()
        .child(empty_body);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Breakdown chart empty", "拆分图表为空"))
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

// --- Pre-Render Interaction Dispatch (Zero 1-Frame Lag) ---

fn handle_picker_inputs(bc: BreakdownChart&, ui: kui_ui::Ui&, base: u64) -> bool {
    var option_clicked = false;

    // 1. Check dropdown menu option clicks first (so outside-click never swallows an option click).
    var mi: i64 = 0;
    while mi < bc.measures.len {
        if ui.was_clicked(m_opt_eid(base, bc.measures[mi].key)) {
            let mk = bc.measures[mi].key;
            let _ = bc.set_measure(mk);
            option_clicked = true;
            break;
        }
        mi += 1;
    }

    if !option_clicked {
        var di: i64 = 0;
        while di < bc.dimensions.len {
            if ui.was_clicked(sl_opt_eid(base, bc.dimensions[di].key)) {
                let dk = bc.dimensions[di].key;
                let _ = bc.set_slice(dk);
                option_clicked = true;
                break;
            }
            di += 1;
        }
    }

    if !option_clicked {
        var gi: i64 = 0;
        while gi < bc.dimensions.len {
            let dk = bc.dimensions[gi].key;
            if !bytes_eq(dk, bc.slice_key_buf) && ui.was_clicked(sg_opt_eid(base, dk)) {
                let _ = bc.set_segment(dk);
                option_clicked = true;
                break;
            }
            gi += 1;
        }
    }

    if !option_clicked && ui.was_clicked(sg_opt_none_eid(base)) {
        let _ = bc.set_segment("none");
        option_clicked = true;
    }

    if option_clicked { return true; }

    // 2. Escape closes open picker.
    if bc.picker != ActivePicker.None && escape_pressed(ui) {
        bc.picker = ActivePicker.None;
        return false;
    }

    // 3. Picker trigger toggle clicks.
    let m_trig = pick_measure_eid(base);
    let sl_trig = pick_slice_eid(base);
    let sg_trig = pick_segment_eid(base);

    if ui.was_clicked(m_trig) {
        bc.picker = if bc.picker == ActivePicker.Measure { ActivePicker.None } else { ActivePicker.Measure };
        return false;
    }
    if ui.was_clicked(sl_trig) {
        bc.picker = if bc.picker == ActivePicker.Slice { ActivePicker.None } else { ActivePicker.Slice };
        return false;
    }
    if ui.was_clicked(sg_trig) {
        bc.picker = if bc.picker == ActivePicker.Segment { ActivePicker.None } else { ActivePicker.Segment };
        return false;
    }

    // 4. Outside-click dismissal when a picker menu is open.
    if bc.picker != ActivePicker.None {
        let menu_eid = match bc.picker {
            Measure => pick_measure_menu_eid(base),
            Slice => pick_slice_menu_eid(base),
            Segment => pick_segment_menu_eid(base),
            None => 0 as u64,
        };
        let menu_b = ui.bounds_of(menu_eid);
        if menu_b.size.width > 1.0 {
            let bm = ui.bounds_of(m_trig);
            let bsl = ui.bounds_of(sl_trig);
            let bsg = ui.bounds_of(sg_trig);
            var ev_i: i64 = 0;
            while ev_i < ui.events.len {
                let ev = ui.events[ev_i];
                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                    let pt = kui_ui::point(ev.x, ev.y);
                    let in_menu = menu_b.contains(pt);
                    let in_trig = bm.contains(pt) || bsl.contains(pt) || bsg.contains(pt);
                    if !in_menu && !in_trig {
                        bc.picker = ActivePicker.None;
                        break;
                    }
                }
                ev_i += 1;
            }
        }
    }
    false
}

fn handle_plot_and_table_inputs(
    bc: BreakdownChart&,
    ui: kui_ui::Ui&,
    base: u64,
    slices: const u8[..24][:],
    segs: const u8[..24][:],
    stacked: bool,
) -> bool {
    var matrix_dirty = false;

    // Table mode pill strip clicks.
    if stacked && ui.was_clicked(tmode_seg_eid(base)) {
        bc.table_mode = BreakdownTableMode.BySegment;
    }
    if ui.was_clicked(tmode_slice_eid(base)) {
        bc.table_mode = BreakdownTableMode.BySlice;
    }

    // Legend reset button.
    if stacked && ui.was_clicked(leg_reset_eid(base)) {
        bc.reset_hidden_segments();
        matrix_dirty = true;
    }

    var ptr_slice: u8[..24] = [];
    var ptr_seg: u8[..24] = [];

    // Bar columns & BySlice rows.
    var s_idx: i64 = 0;
    while s_idx < slices.len {
        let col_id = slice_col_eid(base, s_idx);
        let srow_id = tsl_row_eid(base, s_idx);
        if ui.was_clicked(col_id) || ui.was_clicked(srow_id) {
            bc.emit_event(BreakdownChartEvent.SliceFocused { slice: slices[s_idx] });
        }
        if ui.is_hovered(col_id) || ui.is_hovered(srow_id) {
            ptr_slice = slices[s_idx];
        }
        s_idx += 1;
    }

    // Legend chips & BySegment rows.
    var g_idx: i64 = 0;
    while g_idx < segs.len {
        let leg_id = leg_chip_eid(base, g_idx);
        let grow_id = tseg_row_eid(base, g_idx);
        if stacked && (ui.was_clicked(leg_id) || ui.was_clicked(grow_id)) {
            bc.toggle_segment_visibility(segs[g_idx]);
            matrix_dirty = true;
        }
        if stacked && (ui.is_hovered(leg_id) || ui.is_hovered(grow_id)) {
            ptr_seg = segs[g_idx];
        }
        g_idx += 1;
    }

    // Matrix cells (both BySegment `mcell` and BySlice `scell`).
    g_idx = 0;
    while g_idx < segs.len {
        s_idx = 0;
        while s_idx < slices.len {
            let mc_id = mcell_eid(base, g_idx, s_idx);
            let sc_id = scell_eid(base, s_idx, g_idx);
            if ui.was_clicked(mc_id) && stacked {
                bc.toggle_segment_visibility(segs[g_idx]);
                matrix_dirty = true;
            }
            if ui.was_clicked(sc_id) {
                bc.emit_event(BreakdownChartEvent.SliceFocused { slice: slices[s_idx] });
            }
            if ui.is_hovered(mc_id) || ui.is_hovered(sc_id) {
                ptr_slice = slices[s_idx];
                if stacked { ptr_seg = segs[g_idx]; }
            }
            s_idx += 1;
        }
        g_idx += 1;
    }

    // Reconcile pointer hover without clobbering programmatic hover when pointer hasn't moved.
    if ptr_slice.len > 0 || ptr_seg.len > 0 {
        bc.hovered_slice = ptr_slice;
        bc.hovered_segment = ptr_seg;
        bc.hover_from_pointer = true;
    } else if bc.hover_from_pointer || ui.has_mouse_move() {
        bc.hovered_slice.resize(0);
        bc.hovered_segment.resize(0);
        bc.hover_from_pointer = false;
    }

    matrix_dirty
}

// --- Main Render Entry Point ---

fn render(bc: BreakdownChart&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !bc.initialized {
        init_chart(bc, id_str(bc));
    }
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(bc.id_str());

    // Measure actual container width (falls back to viewport width on frame 1 or resize).
    let measured = ui.bounds_of(base).size.width;
    let width: f32 = if measured > 10.0 {
        measured
    } else if bc.last_vp_w != ui.viewport_w && ui.viewport_w > 10.0 {
        ui.viewport_w
    } else {
        bc.measured_width
    };
    bc.measured_width = width;
    bc.last_vp_w = ui.viewport_w;
    let narrow = width < 460.0;

    // 1. Loading skeleton state.
    if bc.loading {
        return render_loading_state(ui, base, width, rm, p);
    }

    // 2. Empty state CTA pre-render check (zero 1-frame lag).
    if (bc.empty || bc.records.len == 0) && ui.was_clicked(empty_seed_eid(base)) {
        bc.empty = false;
        if bc.records.len == 0 {
            populate_default_sprint_records(bc.records);
        }
        bc.bars_seeded = false;
    }
    if bc.empty || bc.records.len == 0 {
        return render_empty_state(ui, base, p);
    }

    // 3. Pre-render picker & keyboard interactions.
    let _ = handle_picker_inputs(bc, ui, base);

    // 4. Compute matrix & process bar/table/legend interactions on the same frame.
    let stacked = !bytes_eq(bc.segment_key_buf, "none");
    var mat = bc.compute_matrix();
    let dirty = handle_plot_and_table_inputs(bc, ui, base, mat.slices, mat.segments, stacked);
    if dirty {
        mat = bc.compute_matrix();
    }

    let n_slices = mat.slices.len;
    let n_segs = mat.segments.len;
    let eff_table_mode = if !stacked { BreakdownTableMode.BySlice } else { bc.table_mode };

    // Resolve active measure and localized labels.
    let m_idx = bc.find_measure_idx(bc.measure_key_buf);
    let act_m = if m_idx >= 0 {
        bc.measures[m_idx]
    } else {
        count("count", "Count", "items")
    };
    let heading = kui::tr(ui, bc.title, bc.title_zh);
    let unit_text = kui::tr(ui, act_m.unit, act_m.unit_zh);
    let cur_measure_lbl = kui::tr(ui, act_m.label, act_m.label_zh);

    let sl_dim_i = bc.find_dim_idx(bc.slice_key_buf);
    let cur_slice_lbl: const u8[:] = if sl_dim_i >= 0 {
        kui::tr(ui, bc.dimensions[sl_dim_i].label, bc.dimensions[sl_dim_i].label_zh)
    } else {
        bc.slice_key_buf
    };
    let sg_dim_i = bc.find_dim_idx(bc.segment_key_buf);
    let cur_seg_lbl: const u8[:] = if !stacked {
        kui::tr(ui, "None", "不拆分")
    } else if sg_dim_i >= 0 {
        kui::tr(ui, bc.dimensions[sg_dim_i].label, bc.dimensions[sg_dim_i].label_zh)
    } else {
        bc.segment_key_buf
    };

    // 5. Dynamic rolling header total & unit context on hover.
    let hs_idx = find_label_idx(mat.slices, bc.hovered_slice);
    let hg_idx = find_label_idx(mat.segments, bc.hovered_segment);
    var shown_grand: f64 = mat.grand_total;
    var shown_unit: u8[..64] = buf64(unit_text);
    if hs_idx >= 0 && hg_idx >= 0 {
        let cell_v = if bc.is_segment_hidden(mat.segments[hg_idx]) {
            0.0
        } else {
            mat.cells[hs_idx * MAX_SEGS + hg_idx]
        };
        shown_grand = cell_v;
        shown_unit = buf64(str(mat.slices[hs_idx], " · ", mat.segments[hg_idx], " ", unit_text));
    } else if hs_idx >= 0 {
        shown_grand = mat.slice_totals[hs_idx];
        shown_unit = buf64(str(mat.slices[hs_idx], " · ", unit_text));
    } else if hg_idx >= 0 {
        shown_grand = if bc.is_segment_hidden(mat.segments[hg_idx]) {
            0.0
        } else {
            mat.segment_totals[hg_idx]
        };
        shown_unit = buf64(str(mat.segments[hg_idx], " · ", unit_text));
    }

    let header = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(16.0)
        .flex_row()
        .items_end()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::text_el(ui, heading)
                .min_w_0()
                .truncate()
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_end()
                .gap(5.0)
                .child(render_rolling_int(ui, grand_roll_eid(base), shown_grand, 15.0, p.ink, true, grand_roll_el_eid(base)))
                .child(
                    kui_ui::div(ui)
                        .pb(1.0)
                        .child(kui::pro_swap_label(ui, grand_unit_eid(base), shown_unit, 12.0, p.muted, false))
                )
        );

    // 6. Three labeled dropdown pickers (Measure | Slice | Segment) with animated popover presence.
    let m_open = bc.picker == ActivePicker.Measure;
    let m_amt = kui::pro_phase(ui, pick_measure_pop_eid(base), m_open, 0.20, 0.15);
    let m_show = m_open || m_amt > 0.003;
    let m_menu = if m_show { build_measure_menu(ui, base, bc.measures, bc.measure_key_buf, p) } else { kui_ui::div(ui) };

    let sl_open = bc.picker == ActivePicker.Slice;
    let sl_amt = kui::pro_phase(ui, pick_slice_pop_eid(base), sl_open, 0.20, 0.15);
    let sl_show = sl_open || sl_amt > 0.003;
    let sl_menu = if sl_show { build_slice_menu(ui, base, bc.dimensions, bc.slice_key_buf, p) } else { kui_ui::div(ui) };

    let sg_open = bc.picker == ActivePicker.Segment;
    let sg_amt = kui::pro_phase(ui, pick_segment_pop_eid(base), sg_open, 0.20, 0.15);
    let sg_show = sg_open || sg_amt > 0.003;
    let sg_menu = if sg_show { build_segment_menu(ui, base, bc.dimensions, bc.slice_key_buf, bc.segment_key_buf, p) } else { kui_ui::div(ui) };

    let m_col = build_picker_col(
        ui,
        pick_measure_eid(base),
        eid_key(base, "pick-measure-lbl"),
        pick_measure_pop_eid(base),
        kui::tr(ui, "Measure", "统计指标"),
        cur_measure_lbl,
        m_open,
        m_menu,
        m_show,
        m_amt,
        false,
        narrow,
        p,
    );
    let sl_col = build_picker_col(
        ui,
        pick_slice_eid(base),
        eid_key(base, "pick-slice-lbl"),
        pick_slice_pop_eid(base),
        kui::tr(ui, "Slice", "横轴分组"),
        cur_slice_lbl,
        sl_open,
        sl_menu,
        sl_show,
        sl_amt,
        false,
        narrow,
        p,
    );
    let sg_col = build_picker_col(
        ui,
        pick_segment_eid(base),
        eid_key(base, "pick-segment-lbl"),
        pick_segment_pop_eid(base),
        kui::tr(ui, "Segment", "堆叠拆分"),
        cur_seg_lbl,
        sg_open,
        sg_menu,
        sg_show,
        sg_amt,
        true,
        narrow,
        p,
    );

    var controls_row = kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .px_pad(16.0)
        .flex_row()
        .gap(8.0)
        .child(m_col)
        .child(sl_col)
        .child(sg_col);
    if narrow {
        controls_row = controls_row.flex_wrap();
    }

    // 7. Compute nice Y axis ceiling + spring-morph Y ceiling, positional bar segments, and spotlights.
    var raw_max: f64 = 1.0;
    var si: i64 = 0;
    while si < n_slices {
        if mat.slice_totals[si] > raw_max { raw_max = mat.slice_totals[si]; }
        si += 1;
    }
    let y_max = nice_axis_ceiling(raw_max);
    let plot_h: f32 = 188.0;

    if !bc.bars_seeded {
        bc.y_max_slide.reset(y_max as f32);
    } else {
        bc.y_max_slide.duration(y_max as f32, 0.34, rm);
    }
    let anim_y_f, y_moving = bc.y_max_slide.value(rm);
    if y_moving { ui.request_animation_frame(); }
    let anim_y_max: f64 = max(1.0, anim_y_f as f64);

    // Spotlight springs (`Slide::snappy`) for columns and segments.
    var col_alphas: f32[12] = [1.0; 12];
    si = 0;
    while si < n_slices {
        let dim_col = bc.hovered_slice.len > 0 && !bytes_eq(bc.hovered_slice, mat.slices[si]);
        bc.col_spotlights[si].set(if dim_col { 0.34 } else { 1.0 }, rm);
        let ca, ca_m = bc.col_spotlights[si].value(rm);
        if ca_m { ui.request_animation_frame(); }
        col_alphas[si] = kui_ui::clampf(ca, 0.20, 1.0);
        si += 1;
    }
    while si < MAX_SLICES {
        bc.col_spotlights[si].reset(1.0);
        si += 1;
    }

    var seg_alphas: f32[12] = [1.0; 12];
    var hidden_flags: bool[12] = [false; 12];
    var seg_cols: kgpui::Hsla[12] = [p.blue; 12];
    var gi: i64 = 0;
    while gi < n_segs {
        let g_name = mat.segments[gi];
        let dim_seg = bc.hovered_segment.len > 0 && !bytes_eq(bc.hovered_segment, g_name);
        bc.seg_spotlights[gi].set(if dim_seg { 0.22 } else { 1.0 }, rm);
        let sa, sa_m = bc.seg_spotlights[gi].value(rm);
        if sa_m { ui.request_animation_frame(); }
        seg_alphas[gi] = kui_ui::clampf(sa, 0.15, 1.0);
        hidden_flags[gi] = bc.is_segment_hidden(g_name);
        seg_cols[gi] = bc.segment_color(g_name, gi, p);
        gi += 1;
    }
    while gi < MAX_SEGS {
        bc.seg_spotlights[gi].reset(1.0);
        gi += 1;
    }

    // Per-segment positional bar_slides (0.34s active, 0.24s trailing shrink).
    var anim_heights: f32[144] = [0.0; 144];
    let first_seed = !bc.bars_seeded;
    si = 0;
    while si < n_slices {
        gi = 0;
        while gi < n_segs {
            let slot = si * MAX_SEGS + gi;
            let cell_val = if hidden_flags[gi] { 0.0 } else { mat.cells[slot] };
            let target_h = kui_ui::clampf(((cell_val / anim_y_max) as f32) * plot_h, 0.0, plot_h);
            if first_seed {
                bc.bar_slides[slot].reset(target_h);
            } else {
                bc.bar_slides[slot].duration(target_h, 0.34, rm);
            }
            let ah, ah_m = bc.bar_slides[slot].value(rm);
            if ah_m { ui.request_animation_frame(); }
            anim_heights[slot] = max(0.0, ah);
            gi += 1;
        }
        while gi < MAX_SEGS {
            let slot = si * MAX_SEGS + gi;
            if bc.bar_slides[slot].to != 0.0 || bc.bar_slides[slot].started {
                bc.bar_slides[slot].duration(0.0, 0.24, rm);
                let _, tm = bc.bar_slides[slot].value(rm);
                if tm { ui.request_animation_frame(); }
            }
            gi += 1;
        }
        si += 1;
    }
    while si < MAX_SLICES {
        gi = 0;
        while gi < MAX_SEGS {
            let slot = si * MAX_SEGS + gi;
            if bc.bar_slides[slot].to != 0.0 || bc.bar_slides[slot].started {
                bc.bar_slides[slot].duration(0.0, 0.24, rm);
                let _, tm = bc.bar_slides[slot].value(rm);
                if tm { ui.request_animation_frame(); }
            }
            gi += 1;
        }
        si += 1;
    }
    bc.bars_seeded = true;

    // 8. Build plot gridlines, bars, x-axis, and floating hover tooltip.
    let grid_layer = build_grid_layer(ui, y_max, plot_h, p);
    let bars_row, xaxis_row = build_bars_and_xaxis(
        ui,
        base,
        mat.slices,
        n_segs,
        mat.slice_totals,
        anim_heights,
        col_alphas,
        seg_alphas,
        seg_cols,
        bc.hovered_slice,
        unit_text,
        narrow,
        p,
    );

    let tip_open = hs_idx >= 0;
    if tip_open {
        bc.last_tip_slice = mat.slices[hs_idx];
    }
    let tip_amt = kui::pro_phase(ui, tip_pres_eid(base), tip_open, 0.20, 0.15);
    let tip_s_idx = if tip_open { hs_idx } else { find_label_idx(mat.slices, bc.last_tip_slice) };
    let show_tip = (tip_open || tip_amt > 0.003) && tip_s_idx >= 0 && tip_s_idx < n_slices;

    var plot_box = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .h(plot_h)
        .relative()
        .child(grid_layer)
        .child(bars_row);

    if show_tip {
        let tip_tot = mat.slice_totals[tip_s_idx];
        let place_left = tip_s_idx * 2 >= n_slices;
        let tip_off = tip_s_idx * MAX_SEGS;
        var tip_card = kui_ui::div(ui)
            .min_w(156.0)
            .py_pad(7.0)
            .px_pad(10.0)
            .rounded(9.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(14.0)
                    .child(kui::pro_swap_label(ui, tip_title_eid(base), mat.slices[tip_s_idx], 12.5, p.strong, true))
                    .child(render_rolling_int(ui, tip_tot_eid(base), tip_tot, 12.5, p.strong, true))
            );
        if stacked {
            tip_card = tip_card.child(build_tooltip_rows(
                ui,
                mat.segments,
                hidden_flags,
                mat.cells[tip_off..(tip_off + MAX_SEGS)],
                seg_cols,
                seg_alphas,
                bc.hovered_segment,
                p,
            ));
        }
        var tip_pos = kui_ui::div(ui)
            .overlay()
            .absolute()
            .z_index(25)
            .top(4.0 + 5.0 * (1.0 - tip_amt))
            .opacity(tip_amt)
            .child(tip_card);
        if place_left {
            tip_pos = tip_pos.left(8.0);
        } else {
            tip_pos = tip_pos.right(42.0);
        }
        plot_box = plot_box.child(tip_pos);
    }

    let chart_section = kui_ui::div(ui)
        .w_full()
        .pt(18.0)
        .px_pad(16.0)
        .pb(12.0)
        .flex_col()
        .child(plot_box)
        .child(xaxis_row);

    // 9. Table mode pill bar (`pro_pill_indicator` switching BySegment <-> BySlice).
    let tmode_surface = tmode_surface_eid(base);
    let tseg_btn_id = tmode_seg_eid(base);
    let tslc_btn_id = tmode_slice_eid(base);
    let active_tmode_eid = if eff_table_mode == BreakdownTableMode.BySegment { tseg_btn_id } else { tslc_btn_id };
    let tmode_pill_ready = ui.bounds_of(tmode_surface).size.width >= 1.0
        && ui.bounds_of(active_tmode_eid).size.height >= 1.0;

    let seg_mode_sel = eff_table_mode == BreakdownTableMode.BySegment;
    let seg_mode_lbl = kui::tr(ui, "By segment", "按拆分项");
    var tmode_seg_btn = kui_ui::div(ui)
        .id_u64(tseg_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(seg_mode_lbl)
        .selected(seg_mode_sel)
        .disabled(!stacked)
        .tab_index(if stacked { 0 } else { -1 })
        .h(22.0)
        .px_pad(8.0)
        .relative()
        .rounded(5.0)
        .flex_none()
        .flex_row()
        .items_center()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, seg_mode_lbl)
                .text_size(11.0)
                .font_medium()
                .text_color(if seg_mode_sel { p.ink } else { p.muted })
                .whitespace_nowrap()
        );
    if !stacked {
        tmode_seg_btn = tmode_seg_btn.opacity(0.42).cursor_not_allowed();
    } else {
        tmode_seg_btn = tmode_seg_btn.cursor_pointer();
        if seg_mode_sel && !tmode_pill_ready {
            tmode_seg_btn = tmode_seg_btn.bg(p.card).border_1().border_color(p.line);
        }
    }

    let slc_mode_sel = eff_table_mode == BreakdownTableMode.BySlice;
    let slc_mode_lbl = kui::tr(ui, "By slice", "按分组列");
    var tmode_slc_btn = kui_ui::div(ui)
        .id_u64(tslc_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(slc_mode_lbl)
        .selected(slc_mode_sel)
        .tab_index(0)
        .h(22.0)
        .px_pad(8.0)
        .relative()
        .rounded(5.0)
        .flex_none()
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, slc_mode_lbl)
                .text_size(11.0)
                .font_medium()
                .text_color(if slc_mode_sel { p.ink } else { p.muted })
                .whitespace_nowrap()
        );
    if slc_mode_sel && !tmode_pill_ready {
        tmode_slc_btn = tmode_slc_btn.bg(p.card).border_1().border_color(p.line);
    }

    let mode_pill_strip = kui_ui::div(ui)
        .id_u64(tmode_surface)
        .p(2.0)
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .relative()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, tmode_surface, active_tmode_eid, 5.0, p.card, p.line, !p.dark))
        .child(tmode_seg_btn)
        .child(tmode_slc_btn);

    var table_toolbar = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(7.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Hover any row or matrix cell to highlight across bars",
                    "悬停任一表格行或单元格即可联动高亮柱状图",
                ),
            )
            .text_size(11.0)
            .text_color(p.muted)
        )
        .child(mode_pill_strip);
    if narrow {
        table_toolbar = table_toolbar.flex_wrap();
    }

    // 10. Linked breakdown table (`BySegment` or `BySlice`).
    let linked_table = match eff_table_mode {
        BySegment => build_by_segment_table(
            ui,
            base,
            mat.slices,
            mat.segments,
            mat.cells,
            mat.segment_totals,
            hidden_flags,
            seg_cols,
            seg_alphas,
            mat.grand_total,
            cur_seg_lbl,
            bc.hovered_slice,
            bc.hovered_segment,
            narrow,
            p,
        ),
        BySlice => build_by_slice_table(
            ui,
            base,
            mat.slices,
            mat.segments,
            mat.cells,
            mat.slice_totals,
            hidden_flags,
            seg_cols,
            col_alphas,
            cur_slice_lbl,
            bc.hovered_slice,
            bc.hovered_segment,
            stacked,
            narrow,
            p,
        ),
    };

    // 11. Assemble card & optional segment legend footer.
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(580.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(bc_card_shadow(p.dark))
        .flex_col()
        .child(header)
        .child(controls_row)
        .child(chart_section)
        .child(table_toolbar)
        .child(linked_table);

    if stacked {
        card = card.child(build_legend_footer(
            ui,
            base,
            mat.segments,
            hidden_flags,
            seg_cols,
            seg_alphas,
            bc.hovered_segment,
            bc.has_hidden_segments(),
            rm,
            p,
        ));
    }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(heading)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

// --- Session-Isolated Preview Demo ---

var previews: BreakdownChart[16] = [BreakdownChart {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let bc .= previews[slot];
    if ui.begin_demo(PREVIEW_DEMO_KEYS[slot]) {
        init_chart(bc, "breakdown-chart");
    }
    bc.render(ui)
}
