// Collapsible AI working panel with live timer, brand source pills, and step-by-step trace.
// 1:1 source-level, layout, motion, and interaction pure-K port of KUI registry/src/components/thinking_state.rs.

namespace kui_thinking_state;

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

const MAX_STEPS: i64 = 16;
const MAX_SOURCES_PER_STEP: i64 = 10;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:thinking_state:slot0",  "demo:thinking_state:slot1",
    "demo:thinking_state:slot2",  "demo:thinking_state:slot3",
    "demo:thinking_state:slot4",  "demo:thinking_state:slot5",
    "demo:thinking_state:slot6",  "demo:thinking_state:slot7",
    "demo:thinking_state:slot8",  "demo:thinking_state:slot9",
    "demo:thinking_state:slot10", "demo:thinking_state:slot11",
    "demo:thinking_state:slot12", "demo:thinking_state:slot13",
    "demo:thinking_state:slot14", "demo:thinking_state:slot15",
];

// --- UTF-8 Safe Buffer & Key Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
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

fn buf192(src: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(src, 192);
    if n > 0 { out.append(src[0..n]); }
    out
}

// --- Public Domain Types (1:1 Rust Parity) ---

// Visual node type for a ThinkingStep in ThinkingState.
enum ThinkingStepKind {
    Search,
    Step,
}

// Branded source pill revealed inside a Search step.
struct ThinkingSourcePill {
    label: u8[..64] = [],
    brand: u8[..32] = [],
    has_href: bool = false,
    href: u8[..128] = [],
}

// Construct a ThinkingSourcePill with label and brand icon key.
fn source_pill_new(label: const u8[:], brand: const u8[:]) -> ThinkingSourcePill {
    ThinkingSourcePill {
        label: buf64(label),
        brand: buf32(brand),
        has_href: false,
        href: [],
    }
}

// Overloaded Rust-style constructor for ThinkingSourcePill.
fn new(label: const u8[:], brand: const u8[:]) -> ThinkingSourcePill {
    source_pill_new(label, brand)
}

// Attach a destination URL previewed on hover or focus.
fn with_href(pill: ThinkingSourcePill, href: const u8[:]) -> ThinkingSourcePill {
    var out = pill;
    out.has_href = true;
    out.href = buf128(href);
    out
}

// Ordered search or reasoning step revealed by ThinkingState.
struct ThinkingStep {
    kind: ThinkingStepKind = ThinkingStepKind.Step,
    label: u8[..128] = [],
    sources: ThinkingSourcePill[..10] = [],
    visible_source_limit: i64 = 4,
}

// Construct a plain reasoning ThinkingStep.
fn step(label: const u8[:]) -> ThinkingStep {
    ThinkingStep {
        kind: ThinkingStepKind.Step,
        label: buf128(label),
        sources: [],
        visible_source_limit: 4,
    }
}

// Construct a Search ThinkingStep with its own branded source pills.
fn search(label: const u8[:], sources: const ThinkingSourcePill[:]) -> ThinkingStep {
    var out = ThinkingStep {
        kind: ThinkingStepKind.Search,
        label: buf128(label),
        sources: [],
        visible_source_limit: 4,
    };
    let lim = min(sources.len, MAX_SOURCES_PER_STEP);
    var i: i64 = 0;
    while i < lim {
        out.sources.push(sources[i]);
        i += 1;
    }
    out
}

// Override how many source pills appear before the "+N more" disclosure pill.
fn with_visible_limit(st: ThinkingStep, limit: i64) -> ThinkingStep {
    var out = st;
    out.visible_source_limit = max(1, limit);
    out
}

// Typed events emitted by ThinkingState.
enum ThinkingStateEvent {
    ExpandedChanged { expanded: bool },
    Done { elapsed_seconds: i64 },
    Replayed,
    SourceOpened { source: ThinkingSourcePill },
    MoreSourcesExpanded { step_index: i64 },
}

// Format elapsed seconds as tabular m:ss (for example 8 -> "0:08").
fn format_thinking_timer(seconds: i64) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if seconds < 0 { 0 } else { seconds };
    let mins = clamped / 60;
    let secs = clamped % 60;
    if mins == 0 {
        out.push('0');
    } else {
        var tmp: u8[..12] = [];
        var m = mins;
        while m > 0 && tmp.len < 12 {
            tmp.push(('0' + (m % 10)) as u8);
            m = m / 10;
        }
        var idx = tmp.len;
        while idx > 0 {
            idx -= 1;
            out.push(tmp[idx]);
        }
    }
    out.push(':');
    out.push(('0' + (secs / 10)) as u8);
    out.push(('0' + (secs % 10)) as u8);
    out
}

// Default curated workspace search & reasoning sequence matching thinking_state.rs.
fn default_steps() -> ThinkingStep[..16] {
    var pills: ThinkingSourcePill[..10] = [];
    pills.push(
        source_pill_new("Notion · Q4 Launch Spec", "notion")
            .with_href("https://notion.so/kense/q4-launch-spec")
    );
    pills.push(
        source_pill_new("Slack · #release-readiness", "slack")
            .with_href("https://slack.com/archives/C08RELEASE")
    );
    pills.push(
        source_pill_new("GitHub · PR #418 benchmarks", "github")
            .with_href("https://github.com/kense-labs/kui/pull/418")
    );
    pills.push(
        source_pill_new("Linear · KUI-209 blockers", "linear")
            .with_href("https://linear.app/kense/issue/KUI-209")
    );
    pills.push(
        source_pill_new("Drive · Latency matrix.xlsx", "google drive")
            .with_href("https://drive.google.com/file/d/latency-matrix")
    );
    pills.push(
        source_pill_new("Stripe · Billing webhook logs", "stripe")
            .with_href("https://dashboard.stripe.com/webhooks")
    );
    pills.push(
        source_pill_new("Figma · Chat chrome v4", "figma")
            .with_href("https://figma.com/file/kui-chat-chrome")
    );

    var out: ThinkingStep[..16] = [];
    out.push(search("Searched workspace & web", pills).with_visible_limit(4));
    out.push(step("Reading 7 sources on Q4 launch readiness"));
    out.push(step("Cross-checking p95 latency budgets against open Linear blockers"));
    out.push(step("Synthesizing rollout checklist and cited recommendations"));
    out
}

// --- Element Identity Helpers ---

fn root_eid(id: const u8[:]) -> u64 {
    kui_ui::eid_hash(if id.len > 0 { id } else { "thinking-state" })
}

fn card_eid(base: u64) -> u64 {
    key(base, "think-card")
}

fn head_btn_eid(base: u64) -> u64 {
    key(base, "think-head-btn")
}

fn head_lead_eid(base: u64) -> u64 {
    key(base, "head-lead-icon")
}

fn finish_btn_id_str(pid: const u8[:]) -> u8[..96] {
    buf96(str(pid, ":btn-finish-think"))
}

fn replay_btn_id_str(pid: const u8[:]) -> u8[..96] {
    buf96(str(pid, ":btn-replay-think"))
}

fn start_empty_btn_id_str(pid: const u8[:]) -> u8[..96] {
    buf96(str(pid, ":start-thinking"))
}

fn finish_btn_eid(pid: const u8[:]) -> u64 {
    kui_ui::eid_hash(finish_btn_id_str(pid))
}

fn replay_btn_eid(pid: const u8[:]) -> u64 {
    kui_ui::eid_hash(replay_btn_id_str(pid))
}

fn start_empty_btn_eid(pid: const u8[:]) -> u64 {
    kui_ui::eid_hash(start_empty_btn_id_str(pid))
}

fn body_fold_eid(base: u64) -> u64 {
    key(base, "think-body-fold")
}

fn step_row_eid(base: u64, si: i64) -> u64 {
    key(base, str("step-row-", si))
}

fn step_node_eid(base: u64, si: i64) -> u64 {
    key(base, str("step-node-", si))
}

fn step_rail_eid(base: u64, si: i64) -> u64 {
    key(base, str("step-rail-", si))
}

fn src_pill_eid(base: u64, si: i64, pi: i64) -> u64 {
    key(base, str("src-pill-", si, "-", pi))
}

fn more_srcs_eid(base: u64, si: i64) -> u64 {
    key(base, str("more-srcs-", si))
}

fn src_tip_eid(base: u64, si: i64) -> u64 {
    key(base, str("src-tip-", si))
}

fn done_row_eid(base: u64) -> u64 {
    key(base, "step-done-row")
}

fn toast_eid(base: u64) -> u64 {
    key(base, "think-toast")
}

// --- Main ThinkingState Component Struct ---

struct ThinkingState {
    id_buf: u8[..64] = [],
    steps: ThinkingStep[..16] = [],
    done_label: u8[..96] = [],
    step_ms: i64 = 1600,
    loop_playback: bool = false,
    expanded: bool = true,
    started_at_secs: f64 = 0.0,
    base_offset_ms: i64 = 2400,
    has_completed: bool = false,
    completed_secs: i64 = 0,
    done_emitted: bool = false,
    has_done_settled: bool = false,
    done_settled_secs: f64 = 0.0,
    expanded_more_steps: bool[16] = [false; 16],
    hovered_step: i64 = -1,
    hovered_pill: i64 = -1,
    hovered_tip_url: u8[..128] = [],
    last_tip_step: i64 = -1,
    last_tip_url: u8[..128] = [],
    loading: bool = false,
    empty: bool = false,
    toast_active: bool = false,
    toast_msg: u8[..192] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: ThinkingStateEvent[..16] = [],
}

type State = ThinkingState;

fn id_str(s: const ThinkingState&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "thinking-state"
}

fn init_thinking_state(s: ThinkingState&, id: const u8[:]) {
    s.id_buf = buf64(id);
    s.steps = default_steps();
    s.done_label = buf96("Finished thinking");
    s.step_ms = 1600;
    s.loop_playback = false;
    s.expanded = true;
    s.started_at_secs = kui_ui::now_secs();
    // Start 2.4s into the run so frame 0 shows searched brand pills + active step immediately,
    // then ticks live up to 0:08 as the remaining steps arrive.
    s.base_offset_ms = 2400;
    s.has_completed = false;
    s.completed_secs = 0;
    s.done_emitted = false;
    s.has_done_settled = false;
    s.done_settled_secs = 0.0;
    var i: i64 = 0;
    while i < MAX_STEPS {
        s.expanded_more_steps[i] = false;
        i += 1;
    }
    s.hovered_step = -1;
    s.hovered_pill = -1;
    s.hovered_tip_url.resize(0);
    s.last_tip_step = -1;
    s.last_tip_url.resize(0);
    s.loading = false;
    s.empty = false;
    s.toast_active = false;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
}

// Create a ThinkingState panel preloaded with workspace search pills and 4 reasoning steps.
fn new(id: const u8[:] = "thinking-state") -> ThinkingState {
    var s = ThinkingState {};
    init_thinking_state(s, id);
    s
}

// --- Builders (1:1 Rust Parity) ---

// Supply custom ThinkingStep items.
fn with_steps(s: ThinkingState, steps: const ThinkingStep[:]) -> ThinkingState {
    var out = s;
    out.steps.resize(0);
    let lim = min(steps.len, MAX_STEPS);
    var i: i64 = 0;
    while i < lim {
        out.steps.push(steps[i]);
        i += 1;
    }
    var j: i64 = 0;
    while j < MAX_STEPS {
        out.expanded_more_steps[j] = false;
        j += 1;
    }
    out
}

// Override the final completion step label ("Finished thinking" by default).
fn with_done_label(s: ThinkingState, label: const u8[:]) -> ThinkingState {
    var out = s;
    out.done_label = buf96(label);
    out
}

// Set the interval in milliseconds between consecutive steps (1600 by default, clamped to 250..=8000).
fn with_step_ms(s: ThinkingState, step_ms: i64) -> ThinkingState {
    var out = s;
    out.step_ms = min(8000, max(250, step_ms));
    out
}

// Automatically restart 3.0s after finishing when true.
fn with_loop(s: ThinkingState, loop_playback: bool) -> ThinkingState {
    var out = s;
    out.loop_playback = loop_playback;
    out
}

// Set whether the collapsible step trail starts open (true by default).
fn with_expanded(s: ThinkingState, expanded: bool) -> ThinkingState {
    var out = s;
    out.expanded = expanded;
    out
}

// Start immediately in the finished state when true.
fn with_completed(s: ThinkingState, completed: bool) -> ThinkingState {
    var out = s;
    if completed {
        let total_secs = max(8, (out.steps.len * out.step_ms) / 1000);
        out.has_completed = true;
        out.completed_secs = total_secs;
        out.done_emitted = true;
        out.has_done_settled = false;
    } else {
        out.has_completed = false;
        out.completed_secs = 0;
        out.done_emitted = false;
        out.has_done_settled = false;
    }
    out
}

// Toggle loading skeleton placeholders.
fn with_loading(s: ThinkingState, loading: bool) -> ThinkingState {
    var out = s;
    out.loading = loading;
    out
}

// Toggle empty state presentation.
fn with_empty(s: ThinkingState, empty: bool) -> ThinkingState {
    var out = s;
    out.empty = empty;
    out
}

// --- Queries, Event Queue & Domain Mutators (1:1 Rust Parity) ---

fn emit(s: ThinkingState&, ev: ThinkingStateEvent) {
    if s.events.len >= MAX_EVENTS {
        var i: i64 = 1;
        while i < s.events.len {
            s.events[i - 1] = s.events[i];
            i += 1;
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const ThinkingState&) -> const ThinkingStateEvent[:] {
    s.events
}

fn clear_events(s: ThinkingState&) {
    s.events.resize(0);
}

// Return whether the step list is currently expanded.
fn is_expanded(s: const ThinkingState&) -> bool {
    s.expanded
}

// Return whether all thinking steps have finished.
fn is_done(s: const ThinkingState&) -> bool {
    s.has_completed
}

// Return whether step_idx has expanded its "+N more" source pills.
fn is_more_expanded(s: const ThinkingState&, step_idx: i64) -> bool {
    if step_idx < 0 || step_idx >= MAX_STEPS { return false; }
    s.expanded_more_steps[step_idx]
}

// Return the current or final elapsed seconds shown in the header timer.
fn elapsed_seconds(s: const ThinkingState&) -> i64 {
    if s.has_completed {
        return s.completed_secs;
    }
    let dt = max(0.0, kui_ui::now_secs() - s.started_at_secs);
    let raw_ms = s.base_offset_ms + ((dt * 1000.0) as i64);
    max(0, raw_ms / 1000)
}

// Expand or collapse the step list (pro_fold).
fn toggle_expanded(s: ThinkingState&) {
    s.expanded = !s.expanded;
    s.emit(ThinkingStateEvent.ExpandedChanged { expanded: s.expanded });
}

// Restart the live thinking sequence from 0:00 and step 1.
fn replay(s: ThinkingState&) {
    s.started_at_secs = kui_ui::now_secs();
    s.base_offset_ms = 0;
    s.has_completed = false;
    s.completed_secs = 0;
    s.done_emitted = false;
    s.has_done_settled = false;
    s.done_settled_secs = 0.0;
    s.expanded = true;
    s.emit(ThinkingStateEvent.Replayed);
}

// Jump immediately to the finished state (max(8, (steps.len + 1) * step_ms / 1000)).
fn complete_now(s: ThinkingState&) {
    let secs = max(8, ((s.steps.len + 1) * s.step_ms) / 1000);
    s.has_completed = true;
    s.completed_secs = secs;
    s.has_done_settled = true;
    s.done_settled_secs = kui_ui::now_secs();
    if !s.done_emitted {
        s.done_emitted = true;
        s.emit(ThinkingStateEvent.Done { elapsed_seconds: secs });
    }
}

// --- Localization Helpers ---

fn localized_step_label(ui: const kui_ui::Ui&, raw: const u8[:]) -> const u8[:] {
    if !ui.chinese { return raw; }
    if raw == "Searched workspace & web" { return "已检索工作区与网页来源"; }
    if raw == "Reading 7 sources on Q4 launch readiness" { return "正在研读 7 份 Q4 发布就绪度相关资料"; }
    if raw == "Cross-checking p95 latency budgets against open Linear blockers" { return "正在交叉核对 p95 延迟预算与 Linear 阻塞项"; }
    if raw == "Synthesizing rollout checklist and cited recommendations" { return "正在汇总上线核对清单与引用建议"; }
    raw
}

fn localized_done_label(ui: const kui_ui::Ui&, raw: const u8[:]) -> const u8[:] {
    if ui.chinese && raw == "Finished thinking" { return "思考完成"; }
    if raw.len > 0 { return raw; }
    kui::tr(ui, "Finished thinking", "思考完成")
}

// --- Interaction Scanner (Zero Aliasing, Zero 1-Frame Stale State, libtcc -O2 Safe) ---

fn scan_source_interactions(
    ui: const kui_ui::Ui&,
    base: u64,
    steps: const ThinkingStep[:],
) -> i64, i64, i64, i64, i64 {
    var more_step: i64 = -1;
    var click_step: i64 = -1;
    var click_pill: i64 = -1;
    var hov_step: i64 = -1;
    var hov_pill: i64 = -1;
    var si: i64 = 0;
    while si < steps.len {
        if more_step < 0 && ui.was_clicked(more_srcs_eid(base, si)) {
            more_step = si;
        }
        let n_src = steps[si].sources.len;
        var pi: i64 = 0;
        while pi < n_src {
            let peid = src_pill_eid(base, si, pi);
            if click_step < 0 && ui.was_clicked(peid) {
                click_step = si;
                click_pill = pi;
            }
            if hov_step < 0 && ui.is_hovered(peid) {
                hov_step = si;
                hov_pill = pi;
            }
            pi += 1;
        }
        si += 1;
    }
    return more_step, click_step, click_pill, hov_step, hov_pill;
}

// --- Visual & Motion Primitives (libtcc -O2 Safe Helpers) ---

// Tactile spring button/pill matching pro_chrome.rs `pro_tactile`.
fn tactile_wrap(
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
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, key(eid, "tact-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, key(eid, "tact-prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, key(eid, "tact-sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);

    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    if !p.dark && hov > 0.02 && down < 0.75 {
        let sh_a = 0.04 * hov * (1.0 - down);
        btn = btn.shadow(kui_ui::box_shadow(kgpui::black().opacity(sh_a), kui_ui::point(0.0, 1.5), 1.0));
    }

    btn.child(
        kui_ui::div(ui)
            .relative()
            .top(0.5 * down)
            .child(content)
    )
}

fn render_pixel_mark(
    ui: kui_ui::Ui&,
    color: kgpui::Hsla,
    working: bool,
    elapsed_ms: f32,
    reduced: bool,
) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("kense-think");
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().justify_center().gap(1.5);
    var r: i64 = 0;
    while r < 3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        var c: i64 = 0;
        while c < 3 {
            let idx = r * 3 + c;
            let on = cells[idx];
            let alpha: f32 = if working && !reduced {
                let phase = (((elapsed_ms + kui::AGENT_WAVE_MS[idx]) / 1200.0) as f64) * 6.283185307179586;
                let wave = (0.55 + 0.45 * cos(phase)) as f32;
                if on { wave } else { 0.15 * wave }
            } else if on {
                1.0
            } else {
                0.0
            };
            row = row.child(kui_ui::div(ui).size(3.2).rounded(0.8).bg(color.opacity(alpha)));
            c += 1;
        }
        grid = grid.child(row);
        r += 1;
    }
    grid
}

fn render_loading_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let phase_base: f32 = if rm { 0.0 } else { (kui_ui::now_secs() * 0.7) as f32 };
    if !rm { ui.request_animation_frame(); }
    let max_bar = max(80.0, ui.viewport_w - 68.0);
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "AI thinking state", "AI 思考工作面板"))
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "loading-card"))
                .w_full()
                .max_w(480.0)
                .p(16.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(150.0, max_bar), 20.0, 5.0, phase_base + 0.25))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(360.0, max_bar), 28.0, 6.0, phase_base + 0.50))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(280.0, max_bar), 16.0, 4.0, phase_base + 0.75))
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, pid: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let cta_id = start_empty_btn_id_str(pid);
    let cta_btn, _ = kui::pro_btn(
        ui,
        cta_id,
        kui::tr(ui, "Start thinking trace", "开始思考演示"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "AI thinking state", "AI 思考工作面板"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "empty-card"))
                .w_full()
                .max_w(480.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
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
                            kui_ui::text_el(ui, kui::tr(ui, "No active reasoning trace", "暂无运行中的思考步骤"))
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Start a reasoning run to stream searched sources and thinking milestones.",
                                    "启动推理任务后将按顺序流式呈现检索来源与思考节点。",
                                ),
                            )
                                .max_w(320.0)
                                .text_size(13.0)
                                .line_height(19.0)
                                .text_color(p.muted)
                                .text_center()
                        )
                        .child(kui_ui::div(ui).pt(4.0).child(cta_btn.flex_none()))
                )
        )
}

fn build_source_pills_row(
    ui: kui_ui::Ui&,
    base: u64,
    si: i64,
    sources: const ThinkingSourcePill[:],
    limit: i64,
    hidden_n: i64,
    hovered_step: i64,
    hovered_pill: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var pills_row = kui_ui::div(ui)
        .mt(7.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);

    var pi: i64 = 0;
    while pi < limit {
        let pill = sources[pi];
        let peid = src_pill_eid(base, si, pi);
        let is_tip_active = hovered_step == si && hovered_pill == pi;
        let pill_inner = kui_ui::div(ui)
            .h(26.0)
            .pl(6.0)
            .pr(8.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_app_tile(ui, pill.brand, 14.0))
            .child(
                kui_ui::text_el(ui, pill.label)
                    .text_size(12.0)
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
        pills_row = pills_row.child(
            tactile_wrap(
                ui,
                peid,
                pill.label,
                6.0,
                p.card,
                p.subtle,
                p.line,
                p.blue.opacity(0.45),
                is_tip_active,
                pill_inner,
                p,
            ).flex_none()
        );
        pi += 1;
    }

    if hidden_n > 0 {
        let more_word = kui::tr(ui, "more", "更多");
        let more_lbl = str("+", hidden_n, " ", more_word);
        let more_aria = str("+", hidden_n, " more");
        let more_inner = kui_ui::div(ui)
            .h(26.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, more_lbl)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.text)
                    .whitespace_nowrap()
            );
        pills_row = pills_row.child(
            tactile_wrap(
                ui,
                more_srcs_eid(base, si),
                more_aria,
                6.0,
                kgpui::transparent_black(),
                p.hover,
                p.line_strong,
                p.line_strong,
                false,
                more_inner,
                p,
            ).flex_none()
        );
    }

    pills_row
}

fn build_step_row(
    ui: kui_ui::Ui&,
    base: u64,
    si: i64,
    st_item: const ThinkingStep&,
    is_active: bool,
    has_next_rail: bool,
    is_done: bool,
    rm: bool,
    raw_elapsed_ms: i64,
    step_ms: i64,
    show_all_sources: bool,
    hovered_step: i64,
    hovered_pill: i64,
    hovered_tip_url: const u8[:],
    last_tip_step: i64,
    last_tip_url: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    // Smooth fade + 6px vertical arrival glide for newly arriving steps.
    var step_alpha: f32 = 1.0;
    var step_dy: f32 = 0.0;
    if !is_done && !rm {
        let step_birth_ms = si * step_ms;
        let age_ms = max(0, raw_elapsed_ms - step_birth_ms) as f32;
        let arrival_t = kui::pro_ease(kui_ui::clamp01(age_ms / 380.0));
        step_alpha = arrival_t;
        step_dy = 6.0 * (1.0 - arrival_t);
    }

    let node_icon = if st_item.kind == ThinkingStepKind.Search {
        kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)
    } else if is_active {
        let pulse: f32 = if rm {
            1.0
        } else {
            (0.45 + 0.55 * (sin(raw_elapsed_ms / 160.0) * 0.5 + 0.5)) as f32
        };
        kui_ui::div(ui).size(6.0).rounded(1.5).bg(p.blue.opacity(pulse))
    } else {
        kui_ui::div(ui).size(5.0).rounded_full().bg(p.blue.opacity(0.65))
    };

    let step_lbl = localized_step_label(ui, st_item.label);
    let label_el = if is_active && !rm {
        kui::pro_shimmer_text(ui, key(base, str("step-shim-", si)), step_lbl, p.muted, p.strong, 13.0, 20.0)
    } else {
        kui_ui::text_el(ui, step_lbl)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text)
    };

    var right_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(label_el);

    if st_item.sources.len > 0 {
        let vis_lim = max(1, st_item.visible_source_limit);
        let limit = if show_all_sources { st_item.sources.len } else { min(vis_lim, st_item.sources.len) };
        let hidden_n = max(0, st_item.sources.len - limit);
        let pills_row = build_source_pills_row(
            ui,
            base,
            si,
            st_item.sources,
            limit,
            hidden_n,
            hovered_step,
            hovered_pill,
            p,
        );

        var src_block = kui_ui::div(ui).flex_col().child(pills_row);

        // Bidirectional hover URL banner (`pro_popover_presence`: 0.20s open / 0.15s close + 5px settle).
        let tip_open = hovered_step == si;
        let tip_amt = kui::pro_phase(ui, key(base, str("src-tip-phase-", si)), tip_open, 0.20, 0.15);
        if tip_open || tip_amt > 0.003 {
            let shown_url: const u8[:] = if tip_open {
                hovered_tip_url
            } else if last_tip_step == si {
                last_tip_url
            } else {
                ""
            };
            let tip_banner = kui_ui::div(ui)
                .id_u64(src_tip_eid(base, si))
                .relative()
                .top(5.0 * (1.0 - tip_amt))
                .opacity(tip_amt)
                .child(
                    kui_ui::div(ui)
                        .mt(5.0)
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .rounded(6.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Link, 11.0, p.blue))
                        .child(
                            kui_ui::text_el(ui, shown_url)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(11.0)
                                .text_color(p.muted)
                        )
                );
            src_block = src_block.child(tip_banner);
        }

        right_col = right_col.child(src_block);
    }

    var row = kui_ui::div(ui)
        .id_u64(step_row_eid(base, si))
        .relative()
        .top(step_dy)
        .opacity(step_alpha)
        .pb(12.0)
        .flex_row()
        .items_start()
        .gap(10.0);

    // Continuous timeline rail spanning smoothly across the row's 12px bottom padding.
    if has_next_rail {
        row = row.child(
            kui_ui::div(ui)
                .id_u64(step_rail_eid(base, si))
                .absolute()
                .left(7.5)
                .top(21.0)
                .bottom(2.0)
                .w(1.0)
                .bg(p.line_strong)
        );
    }

    row
        .child(
            kui_ui::div(ui)
                .id_u64(step_node_eid(base, si))
                .w(16.0)
                .h(20.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(node_icon)
        )
        .child(right_col)
}

fn build_steps_list(
    ui: kui_ui::Ui&,
    base: u64,
    steps: const ThinkingStep[:],
    revealed_steps: i64,
    is_done: bool,
    rm: bool,
    raw_elapsed_ms: i64,
    step_ms: i64,
    expanded_more: const bool[:],
    hovered_step: i64,
    hovered_pill: i64,
    hovered_tip_url: const u8[:],
    last_tip_step: i64,
    last_tip_url: const u8[:],
    done_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_step_idx: i64 = if is_done || revealed_steps <= 0 { -1 } else { revealed_steps - 1 };
    let total_rows = revealed_steps + (if is_done { 1 } else { 0 });
    var list = kui_ui::div(ui).w_full().pt(8.0).flex_col();

    var si: i64 = 0;
    while si < revealed_steps {
        let is_active = active_step_idx == si;
        let has_next_rail = (si + 1) < total_rows;
        let show_all = si < expanded_more.len && expanded_more[si];
        list = list.child(build_step_row(
            ui,
            base,
            si,
            steps[si],
            is_active,
            has_next_rail,
            is_done,
            rm,
            raw_elapsed_ms,
            step_ms,
            show_all,
            hovered_step,
            hovered_pill,
            hovered_tip_url,
            last_tip_step,
            last_tip_url,
            p,
        ));
        si += 1;
    }

    // Always keep pro_check_draw mounted so flipping !is_done -> is_done progressively draws the checkmark.
    var done_row = kui_ui::div(ui)
        .id_u64(done_row_eid(base))
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w(16.0)
                .h(20.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_check_draw(ui, key(base, "step-done-chk"), is_done, 15.0, false, p.blue))
        )
        .child(
            kui_ui::text_el(ui, done_label)
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong)
        );
    if !is_done {
        done_row = done_row.h(0.0).overflow_hidden().opacity(0.0);
    }

    list.child(done_row)
}

// --- Render (1:1 Rust Parity, Zero Stale Frames) ---

fn render(s: ThinkingState&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let pid = s.id_str();
    let base = root_eid(pid);
    let now = kui_ui::now_secs();

    // 1. Handle empty-state CTA click BEFORE rendering so transition is immediate (zero 1-frame stale state).
    if s.empty && ui.was_clicked(start_empty_btn_eid(pid)) {
        s.empty = false;
        s.replay();
    }

    if s.loading {
        return render_loading_state(ui, base, p);
    }

    if s.empty {
        return render_empty_state(ui, base, pid, p);
    }

    // 2. Handle all interactive clicks and hovers BEFORE computing derived state or building UI.
    if ui.was_clicked(head_btn_eid(base)) {
        s.toggle_expanded();
    }
    if !s.has_completed && ui.was_clicked(finish_btn_eid(pid)) {
        s.complete_now();
    } else if s.has_completed && ui.was_clicked(replay_btn_eid(pid)) {
        s.replay();
    }

    let more_step, click_step, click_pill, hov_step, hov_pill = scan_source_interactions(ui, base, s.steps);
    if more_step >= 0 && more_step < MAX_STEPS && !s.expanded_more_steps[more_step] {
        s.expanded_more_steps[more_step] = true;
        s.emit(ThinkingStateEvent.MoreSourcesExpanded { step_index: more_step });
    }
    if click_step >= 0 && click_step < s.steps.len {
        let step_ref = s.steps[click_step];
        if click_pill >= 0 && click_pill < step_ref.sources.len {
            let pill = step_ref.sources[click_pill];
            let dest: const u8[:] = if pill.has_href { pill.href } else { "workspace" };
            s.toast_msg = buf192(str(pill.label, " · ", dest));
            s.toast_active = true;
            s.toast_timer = kui::ProToastTimer {
                started: now,
                paused: 0.0,
                hover_start: -1.0,
            };
            s.emit(ThinkingStateEvent.SourceOpened { source: pill });
        }
    }
    if hov_step >= 0 && hov_step < s.steps.len {
        let step_ref = s.steps[hov_step];
        if hov_pill >= 0 && hov_pill < step_ref.sources.len {
            let pill = step_ref.sources[hov_pill];
            let url: const u8[:] = if pill.has_href { pill.href } else { pill.label };
            s.hovered_step = hov_step;
            s.hovered_pill = hov_pill;
            s.hovered_tip_url = buf128(url);
            s.last_tip_step = hov_step;
            s.last_tip_url = buf128(url);
        } else {
            s.hovered_step = -1;
            s.hovered_pill = -1;
        }
    } else {
        s.hovered_step = -1;
        s.hovered_pill = -1;
    }

    // 3. Advance step progression & loop playback timer (NO 120s cap).
    let step_ms = max(250, s.step_ms);
    let total_run_ms: i64 = (s.steps.len + 1) * step_ms;
    let dt_secs = max(0.0, now - s.started_at_secs);
    var raw_elapsed_ms: i64 = s.base_offset_ms + ((dt_secs * 1000.0) as i64);
    if raw_elapsed_ms < 0 { raw_elapsed_ms = 0; }

    if !s.has_completed {
        if rm || raw_elapsed_ms >= total_run_ms {
            let final_secs = max(8, total_run_ms / 1000);
            s.has_completed = true;
            s.completed_secs = final_secs;
            s.has_done_settled = true;
            s.done_settled_secs = now;
            if !s.done_emitted {
                s.done_emitted = true;
                s.emit(ThinkingStateEvent.Done { elapsed_seconds: final_secs });
            }
        } else {
            ui.request_animation_frame();
        }
    } else if s.loop_playback && !rm && s.has_done_settled {
        if (now - s.done_settled_secs) >= 3.0 {
            s.replay();
            raw_elapsed_ms = 0;
            ui.request_animation_frame();
        } else {
            ui.request_animation_frame();
        }
    }

    let is_done = s.has_completed;
    var shown_secs: i64 = if is_done { s.completed_secs } else { raw_elapsed_ms / 1000 };
    if shown_secs < 0 { shown_secs = 0; }
    if shown_secs > 999 { shown_secs = 999; }
    let timer_str = format_thinking_timer(shown_secs);

    let revealed_steps: i64 = if s.steps.len <= 0 {
        0
    } else if is_done || rm {
        s.steps.len
    } else {
        min(s.steps.len, max(1, (raw_elapsed_ms / step_ms) + 1))
    };

    // 4. Header row: flush-aligned 16px leading mark (via ml(-10).mr(-10) wrapper + px(10) inner)
    //    + pro_shimmer_text / pro_swap_label + live timer + pro_btn_icon small Done/Replay.
    var head_chk_wrap = kui_ui::div(ui)
        .child(kui::pro_check_draw(ui, key(base, "head-done-chk"), is_done, 16.0, false, p.green));
    if !is_done {
        head_chk_wrap = head_chk_wrap.absolute().inset_0().opacity(0.0);
    }

    var head_lead_icon = kui_ui::div(ui)
        .id_u64(head_lead_eid(base))
        .relative()
        .size(16.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !is_done {
        head_lead_icon = head_lead_icon.child(render_pixel_mark(ui, p.blue, true, raw_elapsed_ms, rm));
    }
    head_lead_icon = head_lead_icon.child(head_chk_wrap);

    let status_lbl_key = key(base, "head-status-lbl");
    let head_status_el = if is_done {
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_swap_label(ui, status_lbl_key, kui::tr(ui, "Worked for", "思考耗时"), 13.0, p.ink, true))
            .child(kui_ui::text_el(ui, timer_str).text_size(13.0).text_color(p.muted).whitespace_nowrap())
    } else {
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(kui::pro_shimmer_text(ui, key(base, "head-shimmer"), kui::tr(ui, "Thinking", "正在思考"), p.muted, p.strong, 13.0, 18.2))
            .child(kui_ui::text_el(ui, timer_str).text_size(13.0).text_color(p.faint).whitespace_nowrap())
    };

    let head_btn_inner = kui_ui::div(ui)
        .h(36.0)
        .px_pad(10.0)
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(head_lead_icon)
        .child(head_status_el)
        .child(kui::pro_icon(
            ui,
            if s.expanded { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
            14.0,
            p.muted,
        ));

    let head_aria = if is_done {
        str(kui::tr(ui, "Worked for", "思考耗时"), " ", timer_str)
    } else {
        str(kui::tr(ui, "Thinking", "思考中"), " ", timer_str)
    };

    let head_btn = tactile_wrap(
        ui,
        head_btn_eid(base),
        head_aria,
        8.0,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        head_btn_inner,
        p,
    )
        .flex_none()
        .expanded(s.expanded);

    let action_btn = if is_done {
        let replay_el, _ = kui::pro_btn_icon(
            ui,
            replay_btn_id_str(pid),
            kui::ProIcon.Refresh,
            kui::tr(ui, "Replay", "重播"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        replay_el.flex_none()
    } else {
        let finish_el, _ = kui::pro_btn_icon(
            ui,
            finish_btn_id_str(pid),
            kui::ProIcon.Check,
            kui::tr(ui, "Done", "完成"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        finish_el.flex_none()
    };

    let header_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::div(ui).ml(-10.0).mr(-10.0).flex_none().child(head_btn))
        .child(action_btn);

    // 5. Collapsible step timeline (`pro_fold`, 0.24s spring, 230px height estimate).
    let body_amt = kui::pro_phase(ui, key(base, "think-body-fold-phase"), s.expanded, 0.24, 0.24);
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(480.0)
        .p(16.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .flex_col()
        .child(header_row);

    if s.expanded || body_amt > 0.002 {
        let done_lbl = localized_done_label(ui, s.done_label);
        let body_content = build_steps_list(
            ui,
            base,
            s.steps,
            revealed_steps,
            is_done,
            rm,
            raw_elapsed_ms,
            step_ms,
            s.expanded_more_steps,
            s.hovered_step,
            s.hovered_pill,
            s.hovered_tip_url,
            s.last_tip_step,
            s.last_tip_url,
            done_lbl,
            p,
        );
        card = card.child(kui::pro_fold(ui, body_fold_eid(base), body_amt, 230.0, body_content));
    }

    // 6. Outer container (p(20.0), relative) + floating pro_timed_toast (works in normal AND reduced-motion mode).
    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "AI thinking state", "AI 思考工作面板"))
        .relative()
        .w_full()
        .min_w_0()
        .p(20.0)
        .flex_col()
        .items_center()
        .child(card);

    if s.toast_active {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), s.toast_timer, s.toast_msg));
    }

    root
}

// --- Session-Isolated Preview Demo ---

var previews: ThinkingState[16] = [ThinkingState {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo(PREVIEW_DEMO_KEYS[slot]) {
        init_thinking_state(s, "thinking-state");
    }
    s.render(ui)
}
