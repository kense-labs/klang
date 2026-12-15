// Connected execution pipeline stepper paired with a docked step log console.
// Direct pure-K port of upstream KUI `registry/src/components/step_console.rs`
// and `apps/story/src/extra_story/observability.rs` ("step-console").

namespace kui_step_console;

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
import primitives.glyph;

const MAX_STAGES: i64 = 16;
const MAX_LOGS: i64 = 64;
const MAX_METRICS: i64 = 8;
const MAX_EVENTS: i64 = 16;

// --- UTF-8 Safe Fixed-Buffer Helpers ---

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf192(s: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(s, 192);
    if n > 0 { out.append(s[0..n]); }
    out
}

// --- Element Identity Helpers ---

fn stages_scroll_eid(root_eid: u64) -> u64 {
    kui_ui::eid_child(root_eid, "stages")
}

fn console_scroll_eid(root_eid: u64) -> u64 {
    kui_ui::eid_child(root_eid, "console")
}

fn follow_chip_eid(root_eid: u64) -> u64 {
    kui_ui::eid_child(root_eid, "follow")
}

fn scope_chip_eid(root_eid: u64) -> u64 {
    kui_ui::eid_child(root_eid, "scope")
}

fn errors_chip_eid(root_eid: u64) -> u64 {
    kui_ui::eid_child(root_eid, "errors")
}

fn stage_card_eid(root_eid: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(root_eid, "stage"), idx)
}

// --- Domain Types ---

enum StepStatus {
    Pending,
    Running,
    Succeeded,
    Warning,
    Failed,
    Skipped,
}

fn is_active(s: StepStatus) -> bool {
    s == StepStatus.Running
}

fn is_failed(s: StepStatus) -> bool {
    s == StepStatus.Failed
}

fn status_label(ui: const kui_ui::Ui&, s: StepStatus) -> const u8[:] {
    match s {
        Pending => kui::tr(ui, "Pending", "等待中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Succeeded => kui::tr(ui, "Succeeded", "已完成"),
        Warning => kui::tr(ui, "Warning", "警告"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Skipped => kui::tr(ui, "Skipped", "已跳过"),
    }
}

fn label(s: StepStatus, ui: const kui_ui::Ui&) -> const u8[:] {
    status_label(ui, s)
}

fn status_color(s: StepStatus) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match s {
        Succeeded => c.success,
        Running => c.accent,
        Warning => c.warning,
        Failed => c.danger,
        Pending => c.text_muted,
        Skipped => c.text_muted,
    }
}

enum StepLogLevel {
    Debug,
    Info,
    Warn,
    Error,
}

fn level_tag(lv: StepLogLevel) -> const u8[:] {
    match lv {
        Debug => "DEBUG",
        Info => "INFO",
        Warn => "WARN",
        Error => "ERROR",
    }
}

fn tag(lv: StepLogLevel) -> const u8[:] {
    level_tag(lv)
}

fn level_color(lv: StepLogLevel) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match lv {
        Error => c.danger,
        Warn => c.warning,
        Info => c.accent,
        Debug => c.text_muted,
    }
}

struct StepMetric {
    name: u8[..32] = [],
    value: u8[..48] = [],
}

fn metric(name: const u8[:], value: const u8[:]) -> StepMetric {
    StepMetric {
        name: buf32(name),
        value: buf48(value),
    }
}

struct StepStage {
    id: u8[..48] = [],
    label: u8[..96] = [],
    status: StepStatus = StepStatus.Pending,
    has_offset: bool = false,
    offset_ms: f64 = 0.0,
    has_duration: bool = false,
    duration_ms: f64 = 0.0,
    summary: u8[..192] = [],
    detail: u8[..192] = [],
    metrics: StepMetric[..8] = [],
}

fn stage_new(id: const u8[:], label: const u8[:], status: StepStatus) -> StepStage {
    StepStage {
        id: buf48(id),
        label: buf96(label),
        status: status,
        ..
    }
}

fn new(id: const u8[:], label: const u8[:], status: StepStatus) -> StepStage {
    stage_new(id, label, status)
}

fn with_offset_ms(st: StepStage, offset_ms: f64) -> StepStage {
    var out = st;
    if is_finite(offset_ms) {
        out.has_offset = true;
        out.offset_ms = if offset_ms > 0.0 { offset_ms } else { 0.0 };
    }
    out
}

fn with_duration_ms(st: StepStage, duration_ms: f64) -> StepStage {
    var out = st;
    if is_finite(duration_ms) {
        out.has_duration = true;
        out.duration_ms = if duration_ms > 0.0 { duration_ms } else { 0.0 };
    }
    out
}

fn with_summary(st: StepStage, summary: const u8[:]) -> StepStage {
    var out = st;
    out.summary = buf192(summary);
    out
}

fn with_detail(st: StepStage, detail: const u8[:]) -> StepStage {
    var out = st;
    out.detail = buf192(detail);
    out
}

fn with_metric(st: StepStage, name: const u8[:], value: const u8[:]) -> StepStage {
    var out = st;
    if out.metrics.len < MAX_METRICS {
        out.metrics.push(metric(name, value));
    }
    out
}

fn stage(
    id: const u8[:],
    label: const u8[:],
    status: StepStatus,
    offset_ms: f64,
    duration_ms: f64,
    summary: const u8[:],
    detail: const u8[:],
    metrics: const StepMetric[:],
) -> StepStage {
    var out = stage_new(id, label, status)
        .with_summary(summary)
        .with_detail(detail);
    if is_finite(offset_ms) && offset_ms >= 0.0 {
        out.has_offset = true;
        out.offset_ms = offset_ms;
    }
    if is_finite(duration_ms) && duration_ms >= 0.0 {
        out.has_duration = true;
        out.duration_ms = duration_ms;
    }
    var mi: i64 = 0;
    while mi < metrics.len && out.metrics.len < MAX_METRICS {
        out.metrics.push(metrics[mi]);
        mi += 1;
    }
    out
}

struct StepLogLine {
    id: u8[..32] = [],
    has_stage: bool = false,
    stage_id: u8[..48] = [],
    timestamp: u8[..24] = [],
    level: StepLogLevel = StepLogLevel.Info,
    source: u8[..48] = [],
    message: u8[..192] = [],
}

fn log_line_new(
    id: const u8[:],
    timestamp: const u8[:],
    level: StepLogLevel,
    source: const u8[:],
    message: const u8[:],
) -> StepLogLine {
    StepLogLine {
        id: buf32(id),
        has_stage: false,
        stage_id: [],
        timestamp: buf24(timestamp),
        level: level,
        source: buf48(source),
        message: buf192(message),
    }
}

fn new(
    id: const u8[:],
    timestamp: const u8[:],
    level: StepLogLevel,
    source: const u8[:],
    message: const u8[:],
) -> StepLogLine {
    log_line_new(id, timestamp, level, source, message)
}

fn with_stage(ln: StepLogLine, stage_id: const u8[:]) -> StepLogLine {
    var out = ln;
    out.has_stage = true;
    out.stage_id = buf48(stage_id);
    out
}

fn log_line(
    id: const u8[:],
    stage_id: const u8[:],
    timestamp: const u8[:],
    level: StepLogLevel,
    source: const u8[:],
    message: const u8[:],
) -> StepLogLine {
    var out = log_line_new(id, timestamp, level, source, message);
    if stage_id.len > 0 {
        out = out.with_stage(stage_id);
    }
    out
}

// Emitted when a pipeline stage is selected programmatically or via click.
struct StepSelected {
    stage_id: u8[..48] = [],
}

// --- Formatting & Follow Selection ---

fn fmt_ms(has: bool, ms: f64) -> u8[>..] {
    var out: u8[>..] = [];
    if !has || !is_finite(ms) {
        out.append("—");
        return out;
    }
    let val = if ms < 0.0 { 0.0 } else { ms };
    if val >= 1000.0 {
        if val >= 9.0e15 {
            out.append("—");
            return out;
        }
        let hundredths: i64 = floor(val / 10.0 + 0.5) as i64;
        let whole = hundredths / 100;
        let frac = hundredths % 100;
        if frac < 10 {
            format(out, whole, ".0", frac, "s");
        } else {
            format(out, whole, ".", frac, "s");
        }
    } else {
        format(out, floor(val + 0.5) as i64, "ms");
    }
    out
}

fn format_ms(has: bool, ms: f64) -> u8[>..] {
    fmt_ms(has, ms)
}

fn pick_follow_idx(stages: const StepStage[:]) -> i64 {
    if stages.len == 0 { return -1; }
    var i: i64 = 0;
    while i < stages.len {
        if is_failed(stages[i].status) { return i; }
        i += 1;
    }
    var r = stages.len - 1;
    while r >= 0 {
        if is_active(stages[r].status) { return r; }
        r -= 1;
    }
    r = stages.len - 1;
    while r >= 0 {
        if stages[r].status != StepStatus.Pending { return r; }
        r -= 1;
    }
    0
}

fn pick_follow_stage(stages: const StepStage[:]) -> u8[..48] {
    let idx = pick_follow_idx(stages);
    if idx < 0 {
        var empty: u8[..48] = [];
        return empty;
    }
    stages[idx].id
}

fn find_stage_idx(stages: const StepStage[:], stage_id: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < stages.len {
        if stages[i].id == stage_id { return i; }
        i += 1;
    }
    -1
}

// --- StepConsole State & Domain API ---

struct StepConsole {
    id: u8[..64] = [],
    title: u8[..96] = [],
    stages: StepStage[..16] = [],
    logs: StepLogLine[..64] = [],
    has_selected: bool = false,
    selected_stage: u8[..48] = [],
    auto_follow: bool = true,
    show_all_logs: bool = false,
    errors_only: bool = false,
    events: StepSelected[..16] = [],
}

fn apply_follow_stage(sc: StepConsole&) {
    let idx = pick_follow_idx(sc.stages);
    if idx >= 0 {
        sc.has_selected = true;
        sc.selected_stage = sc.stages[idx].id;
    } else {
        sc.has_selected = false;
        sc.selected_stage.clear();
    }
}

fn reconcile_selection(sc: StepConsole&) {
    if sc.auto_follow {
        sc.apply_follow_stage();
        return;
    }
    if !sc.has_selected || find_stage_idx(sc.stages, sc.selected_stage) < 0 {
        sc.apply_follow_stage();
    }
}

fn emit_selected(sc: StepConsole&, stage_id: const u8[:]) {
    let ev = StepSelected { stage_id: buf48(stage_id) };
    if sc.events.len < MAX_EVENTS {
        sc.events.push(ev);
    } else {
        var j: i64 = 0;
        while j + 1 < sc.events.len {
            sc.events[j] = sc.events[j + 1];
            j += 1;
        }
        sc.events[MAX_EVENTS - 1] = ev;
    }
}

fn new(
    id: const u8[:],
    title: const u8[:],
    stages: const StepStage[:],
    logs: const StepLogLine[:],
) -> StepConsole {
    var sc = StepConsole {
        id: buf64(id),
        title: buf96(title),
        auto_follow: true,
        show_all_logs: false,
        errors_only: false,
        ..
    };
    var si: i64 = 0;
    while si < stages.len && sc.stages.len < MAX_STAGES {
        sc.stages.push(stages[si]);
        si += 1;
    }
    var li: i64 = 0;
    while li < logs.len && sc.logs.len < MAX_LOGS {
        sc.logs.push(logs[li]);
        li += 1;
    }
    sc.apply_follow_stage();
    sc
}

fn new(id: const u8[:]) -> StepConsole {
    var empty_stages: StepStage[>..] = [];
    var empty_logs: StepLogLine[>..] = [];
    new(id, "Pipeline execution", empty_stages, empty_logs)
}

fn with_auto_follow(sc: StepConsole, enabled: bool) -> StepConsole {
    var out = sc;
    out.auto_follow = enabled;
    out
}

fn set_stages(sc: StepConsole&, stages: const StepStage[:]) {
    sc.stages.clear();
    var si: i64 = 0;
    while si < stages.len && sc.stages.len < MAX_STAGES {
        sc.stages.push(stages[si]);
        si += 1;
    }
    sc.reconcile_selection();
}

fn set_logs(sc: StepConsole&, logs: const StepLogLine[:]) {
    sc.logs.clear();
    var li: i64 = 0;
    while li < logs.len && sc.logs.len < MAX_LOGS {
        sc.logs.push(logs[li]);
        li += 1;
    }
}

fn push_log(sc: StepConsole&, entry: StepLogLine) {
    if sc.logs.len < MAX_LOGS {
        sc.logs.push(entry);
    } else {
        var i: i64 = 0;
        while i + 1 < sc.logs.len {
            sc.logs[i] = sc.logs[i + 1];
            i += 1;
        }
        sc.logs[MAX_LOGS - 1] = entry;
    }
}

fn select_stage(sc: StepConsole&, stage_id: const u8[:]) -> bool {
    let idx = find_stage_idx(sc.stages, stage_id);
    if idx < 0 { return false; }
    sc.has_selected = true;
    sc.selected_stage = sc.stages[idx].id;
    sc.auto_follow = false;
    sc.emit_selected(sc.selected_stage);
    true
}

fn has_selected_stage(sc: const StepConsole&) -> bool {
    sc.has_selected
}

fn selected_stage_id(sc: const StepConsole&) -> const u8[:] {
    if sc.has_selected { return sc.selected_stage; }
    ""
}

fn visible_log_indices(sc: const StepConsole&) -> i64[>..] {
    var idxs: i64[>..] = [];
    var li: i64 = 0;
    while li < sc.logs.len {
        let ln = sc.logs[li];
        let stage_ok = sc.show_all_logs
            || !sc.has_selected
            || (ln.has_stage && ln.stage_id == sc.selected_stage);
        let level_ok = !sc.errors_only || ln.level == StepLogLevel.Error;
        if stage_ok && level_ok {
            idxs.push(li);
        }
        li += 1;
    }
    idxs
}

fn visible_logs(sc: const StepConsole&) -> StepLogLine[>..] {
    var out: StepLogLine[>..] = [];
    let idxs = sc.visible_log_indices();
    var i: i64 = 0;
    while i < idxs.len {
        out.push(sc.logs[idxs[i]]);
        i += 1;
    }
    out
}

fn clear_events(sc: StepConsole&) {
    sc.events.clear();
}

// --- Interaction Update (Pre-Render, Zero Stale Frames) ---

fn handle_stage_clicks(sc: StepConsole&, ui: const kui_ui::Ui&, stage_base: u64) {
    var i: i64 = 0;
    while i < sc.stages.len {
        if ui.was_clicked(kui_ui::eid_index(stage_base, i)) {
            let sid = sc.stages[i].id;
            let _ = sc.select_stage(sid);
            return;
        }
        i += 1;
    }
}

fn update(sc: StepConsole&, ui: const kui_ui::Ui&, root_eid: u64) {
    sc.events.clear();

    if ui.was_clicked(follow_chip_eid(root_eid)) {
        sc.auto_follow = !sc.auto_follow;
        if sc.auto_follow {
            sc.apply_follow_stage();
        }
    }
    if ui.was_clicked(scope_chip_eid(root_eid)) {
        sc.show_all_logs = !sc.show_all_logs;
    }
    if ui.was_clicked(errors_chip_eid(root_eid)) {
        sc.errors_only = !sc.errors_only;
    }

    let stage_base = kui_ui::eid_child(root_eid, "stage");
    handle_stage_clicks(sc, ui, stage_base);
    sc.reconcile_selection();
}

// --- Pure Slice-Based UI Builders (libtcc -O2 safe) ---

fn max_stage_duration(stages: const StepStage[:]) -> f64 {
    var max_ms: f64 = 1.0;
    var i: i64 = 0;
    while i < stages.len {
        if stages[i].has_duration && is_finite(stages[i].duration_ms) && stages[i].duration_ms > max_ms {
            max_ms = stages[i].duration_ms;
        }
        i += 1;
    }
    max_ms
}

fn count_stage_logs(logs: const StepLogLine[:], stage_id: const u8[:]) -> i64, i64 {
    var total: i64 = 0;
    var errs: i64 = 0;
    var li: i64 = 0;
    while li < logs.len {
        if logs[li].has_stage && logs[li].stage_id == stage_id {
            total += 1;
            if logs[li].level == StepLogLevel.Error {
                errs += 1;
            }
        }
        li += 1;
    }
    return total, errs;
}

fn build_toggle_chip(
    ui: kui_ui::Ui&,
    chip_eid: u64,
    label: const u8[:],
    active: bool,
    r_surf: f32,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    kui_ui::div(ui)
        .id_u64(chip_eid)
        .flex_none()
        .cursor_pointer()
        .px_pad(10.0)
        .py_pad(4.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if active { c.accent } else { c.border })
        .bg(if active { c.accent } else { c.surface })
        .child(
            kui_ui::text_el(ui, label)
                .text_size(11.0)
                .font_medium()
                .text_color(if active { c.accent_foreground } else { c.text_secondary })
                .whitespace_nowrap()
        )
}

fn build_stage_card(
    ui: kui_ui::Ui&,
    seid: u64,
    stg: const StepStage&,
    is_sel: bool,
    max_ms: f64,
    stg_logs: i64,
    stg_errs: i64,
    r_surf: f32,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let dot_col = status_color(stg.status);
    let ratio: f32 = if stg.has_duration && is_finite(stg.duration_ms) {
        let clamped_dur = if stg.duration_ms > 0.0 { stg.duration_ms } else { 0.0 };
        kui_ui::clampf((clamped_dur / max_ms) as f32, 0.05, 1.0)
    } else {
        0.0
    };

    // Match Rust `.hover(|s| s.border_color(border_strong))` even when selected.
    let bdr_col = if ui.is_hovered(seid) {
        c.border_strong
    } else if is_sel {
        c.accent
    } else {
        c.border
    };
    let bg_col = if is_sel { c.accent_subtle } else { c.surface };

    var meta_s: u8[>..] = [];
    format(
        meta_s,
        "+", fmt_ms(stg.has_offset, stg.offset_ms),
        " · ", status_label(ui, stg.status),
        " · ", stg_logs, " ", kui::tr(ui, "logs", "日志"),
    );

    var sub_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(kui_ui::text_el(ui, meta_s).text_size(11.0).text_color(c.text_secondary));
    if stg_errs > 0 {
        var err_s: u8[>..] = [];
        format(err_s, stg_errs, " err");
        sub_row = sub_row.child(
            kui_ui::text_el(ui, err_s)
                .flex_none()
                .text_size(11.0)
                .font_medium()
                .text_color(c.danger)
                .whitespace_nowrap()
        );
    }

    var stg_card = kui_ui::div(ui)
        .id_u64(seid)
        .w_full()
        .cursor_pointer()
        .p(10.0)
        .rounded(r_surf)
        .border_1()
        .border_color(bdr_col)
        .bg(bg_col)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::div(ui).flex_none().size(8.0).rounded_full().bg(dot_col))
                        .child(
                            kui_ui::text_el(ui, stg.label)
                                .flex_1()
                                .min_w_0()
                                .text_size(13.0)
                                .font_medium()
                                .text_color(c.foreground)
                        )
                )
                .child(
                    kui_ui::text_el(ui, fmt_ms(stg.has_duration, stg.duration_ms))
                        .flex_none()
                        .text_size(12.0)
                        .font_medium()
                        .text_color(c.foreground)
                        .whitespace_nowrap()
                )
        )
        .child(sub_row);

    if ratio > 0.0 {
        stg_card = stg_card.child(
            kui_ui::div(ui)
                .w_full()
                .h(3.0)
                .rounded_full()
                .bg(c.border)
                .overflow_hidden()
                .child(kui_ui::div(ui).h_full().w_pct(ratio).rounded_full().bg(dot_col))
        );
    }
    stg_card
}

fn build_stepper_list(
    ui: kui_ui::Ui&,
    scroll_eid: u64,
    stage_base: u64,
    stages: const StepStage[:],
    logs: const StepLogLine[:],
    sel_idx: i64,
    max_ms: f64,
    r_surf: f32,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(scroll_eid)
        .w_full()
        .flex_col()
        .gap(6.0)
        .overflow_y_scroll()
        .max_h(360.0);

    var i: i64 = 0;
    while i < stages.len {
        let stg_logs, stg_errs = count_stage_logs(logs, stages[i].id);
        let seid = kui_ui::eid_index(stage_base, i);
        let card = build_stage_card(ui, seid, stages[i], i == sel_idx, max_ms, stg_logs, stg_errs, r_surf);
        list = list.child(card);
        i += 1;
    }
    list
}

fn build_metrics_row(ui: kui_ui::Ui&, metrics: const StepMetric[:], r_surf: f32) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    var row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    var mi: i64 = 0;
    while mi < metrics.len {
        let chip = kui_ui::div(ui)
            .flex_none()
            .px_pad(8.0)
            .py_pad(3.0)
            .rounded(r_surf)
            .bg(c.surface_muted)
            .border_1()
            .border_color(c.border)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, metrics[mi].name)
                    .text_size(11.0)
                    .text_color(c.text_secondary)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, metrics[mi].value)
                    .text_size(11.0)
                    .font_medium()
                    .text_color(c.accent)
                    .whitespace_nowrap()
            );
        row = row.child(chip);
        mi += 1;
    }
    row
}

fn build_summary_card(ui: kui_ui::Ui&, sel: const StepStage&, r_surf: f32) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    var card = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .rounded(r_surf)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, sel.label)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(c.foreground)
                )
                .child(
                    kui_ui::text_el(ui, status_label(ui, sel.status))
                        .flex_none()
                        .text_size(11.0)
                        .font_medium()
                        .text_color(status_color(sel.status))
                        .whitespace_nowrap()
                )
        );
    if sel.summary.len > 0 {
        card = card.child(
            kui_ui::text_el(ui, sel.summary)
                .text_size(12.0)
                .text_color(c.text_secondary)
        );
    }
    if sel.detail.len > 0 {
        card = card.child(
            kui_ui::text_el(ui, sel.detail)
                .text_size(11.0)
                .text_color(c.text_muted)
        );
    }
    card
}

fn build_log_row(ui: kui_ui::Ui&, ln: const StepLogLine&) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .gap(8.0)
        .py_pad(2.0)
        .child(
            kui_ui::text_el(ui, ln.timestamp)
                .flex_none()
                .w(72.0)
                .text_size(12.0)
                .text_color(c.text_muted)
        )
        .child(
            kui_ui::text_el(ui, level_tag(ln.level))
                .flex_none()
                .w(42.0)
                .text_size(12.0)
                .font_medium()
                .text_color(level_color(ln.level))
        )
        .child(
            kui_ui::text_el(ui, ln.source)
                .flex_none()
                .w(96.0)
                .truncate()
                .text_size(12.0)
                .text_color(c.text_secondary)
        )
        .child(
            kui_ui::text_el(ui, ln.message)
                .flex_1()
                .min_w_0()
                .text_size(12.0)
                .text_color(c.foreground)
        )
}

fn build_log_box(
    ui: kui_ui::Ui&,
    scroll_eid: u64,
    logs: const StepLogLine[:],
    visible_idxs: const i64[:],
    r_surf: f32,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    var box_el = kui_ui::div(ui)
        .id_u64(scroll_eid)
        .w_full()
        .flex_col()
        .gap(3.0)
        .p(10.0)
        .rounded(r_surf)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .overflow_y_scroll()
        .min_h(220.0)
        .max_h(320.0);

    if visible_idxs.len == 0 {
        box_el = box_el.child(
            kui_ui::div(ui)
                .p(16.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No logs match the current stage filter.", "当前步骤暂无匹配日志。"))
                        .text_size(12.0)
                        .text_color(c.text_muted)
                )
        );
        return box_el;
    }

    var vi: i64 = 0;
    while vi < visible_idxs.len {
        let li = visible_idxs[vi];
        if li >= 0 && li < logs.len {
            box_el = box_el.child(build_log_row(ui, logs[li]));
        }
        vi += 1;
    }
    box_el
}

// --- Main Render Entrypoint ---

fn render(sc: StepConsole&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let c = kui::theme_global().tokens.colors;
    let r_surf = kui::surface_radius();

    let root_eid = kui_ui::eid_hash(sc.id);
    let stage_base = kui_ui::eid_child(root_eid, "stage");

    // Process all interactions BEFORE computing derived display state (zero 1-frame lag).
    sc.update(ui, root_eid);

    var sel_idx: i64 = -1;
    if sc.stages.len > 0 {
        if sc.has_selected {
            sel_idx = find_stage_idx(sc.stages, sc.selected_stage);
        }
        if sel_idx < 0 {
            sel_idx = 0;
        }
    }

    let max_ms = max_stage_duration(sc.stages);
    let stepper_list = build_stepper_list(
        ui,
        stages_scroll_eid(root_eid),
        stage_base,
        sc.stages,
        sc.logs,
        sel_idx,
        max_ms,
        r_surf,
    );

    let vis_idxs = sc.visible_log_indices();
    let log_box = build_log_box(ui, console_scroll_eid(root_eid), sc.logs, vis_idxs, r_surf);

    // Responsive split: match Rust left w(280) + gap(12) + right flex_1().min_w(320) = 612px,
    // stacking cleanly when inner width < 612px so mobile (390px) never overflows horizontally.
    var vw_changed = false;
    {
        let st_box .= ui.state_of(root_eid);
        vw_changed = !st_box.initialized || abs(st_box.float_val - ui.viewport_w) > 0.5;
        st_box.initialized = true;
        st_box.float_val = ui.viewport_w;
    }
    let measured = ui.bounds_of(root_eid).size.width;
    let max_card = min(920.0, ui.viewport_w);
    let card_w = if !vw_changed && measured > 10.0 && measured <= max_card { measured } else { max_card };
    let inner_w = max(0.0, card_w - 34.0);
    let stacked = inner_w < 612.0;

    var right_col = if stacked {
        kui_ui::div(ui).w_full().min_w_0().flex_col().gap(8.0)
    } else {
        kui_ui::div(ui).flex_1().min_w(320.0).flex_col().gap(8.0)
    };

    if sel_idx >= 0 && sel_idx < sc.stages.len {
        right_col = right_col
            .child(build_summary_card(ui, sc.stages[sel_idx], r_surf))
            .child(build_metrics_row(ui, sc.stages[sel_idx].metrics, r_surf));
    }
    right_col = right_col.child(log_box);

    let left_wrap = if stacked {
        kui_ui::div(ui).w_full().child(stepper_list)
    } else {
        kui_ui::div(ui).w(280.0).flex_none().child(stepper_list)
    };

    let split = if stacked {
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(12.0)
            .child(left_wrap)
            .child(right_col)
    } else {
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .gap(12.0)
            .items_start()
            .child(left_wrap)
            .child(right_col)
    };

    let scope_lbl = if sc.show_all_logs {
        kui::tr(ui, "All logs", "全链路")
    } else {
        kui::tr(ui, "Current step", "当前步骤")
    };

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Rocket, 15.0, c.foreground))
                .child(
                    kui_ui::text_el(ui, sc.title)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(c.foreground)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(build_toggle_chip(
                    ui,
                    follow_chip_eid(root_eid),
                    kui::tr(ui, "Auto-follow", "自动跟随"),
                    sc.auto_follow,
                    r_surf,
                ))
                .child(build_toggle_chip(
                    ui,
                    scope_chip_eid(root_eid),
                    scope_lbl,
                    sc.show_all_logs,
                    r_surf,
                ))
                .child(build_toggle_chip(
                    ui,
                    errors_chip_eid(root_eid),
                    kui::tr(ui, "Errors", "仅错误"),
                    sc.errors_only,
                    r_surf,
                ))
        );

    kui_ui::div(ui)
        .id_u64(root_eid)
        .w_full()
        .max_w(920.0)
        .p(16.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(split)
}

// --- Session-Isolated Story Demo (`observability.rs` StepDemo) ---

fn demo_sample(ui: const kui_ui::Ui&) -> StepConsole {
    var stages: StepStage[>..] = [];
    stages.push(
        stage_new("preflight", kui::tr(ui, "Preflight checks", "环境检查"), StepStatus.Succeeded)
            .with_offset_ms(0.0)
            .with_duration_ms(180.0)
            .with_summary(kui::tr(
                ui,
                "Disk, socket paths and runtime image verified.",
                "磁盘、套接字路径与镜像校验完成。",
            ))
            .with_metric("image", "ok")
            .with_metric("disk", "14 GB")
    );
    stages.push(
        stage_new("boot", kui::tr(ui, "Runtime boot", "运行时启动"), StepStatus.Succeeded)
            .with_offset_ms(180.0)
            .with_duration_ms(1420.0)
            .with_summary(kui::tr(
                ui,
                "Worker process booted and published health endpoint.",
                "工作进程启动并发布健康端点。",
            ))
            .with_metric("pid", "4821")
            .with_metric("ready", "1.42s")
    );
    stages.push(
        stage_new("attach", kui::tr(ui, "Client attach", "客户端连接"), StepStatus.Running)
            .with_offset_ms(1600.0)
            .with_duration_ms(340.0)
            .with_summary(kui::tr(
                ui,
                "Handshake complete; streaming live diagnostics.",
                "握手完成，正在接收实时数据。",
            ))
            .with_detail(kui::tr(
                ui,
                "Active stage updates automatically when Auto-follow is enabled.",
                "开启自动跟随时会跟踪最新活动步骤。",
            ))
    );

    var logs: StepLogLine[>..] = [];
    logs.push(
        log_line_new("l1", "10:12:01.020", StepLogLevel.Info, "preflight", "image checksum verified")
            .with_stage("preflight")
    );
    logs.push(
        log_line_new("l2", "10:12:01.180", StepLogLevel.Info, "runtime", "worker process spawned pid=4821")
            .with_stage("boot")
    );
    logs.push(
        log_line_new("l3", "10:12:02.410", StepLogLevel.Warn, "runtime", "cold cache warmup took 620ms")
            .with_stage("boot")
    );
    logs.push(
        log_line_new("l4", "10:12:02.600", StepLogLevel.Info, "client", "session attached over local transport")
            .with_stage("attach")
    );
    logs.push(
        log_line_new("l5", "10:12:02.940", StepLogLevel.Info, "client", "subscribed to live event stream")
            .with_stage("attach")
    );

    new(
        "story-step-console",
        kui::tr(ui, "Pipeline execution", "流水线执行"),
        stages,
        logs,
    )
}

var previews: StepConsole[16] = [StepConsole {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let sc .= previews[slot];
    if kui_ui::begin_demo(ui, "demo:step-console:session", true) {
        sc = demo_sample(ui);
    }
    kui_ui::div(ui)
        .w_full()
        .p(24.0)
        .flex_row()
        .justify_center()
        .child(sc.render(ui))
}
