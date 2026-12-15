// AgentSteering — Live mid-run agent steering card with ticking plan steps,
// next-step guidance queue, real single-line Editor composer, instant interrupt,
// Chat/Act segmented pill, and floating Policy popover.
// 1:1 source-level, visual, layout, motion, responsive, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_steering.rs
//   - apps/story/src/extra_story/affect_pro.rs (L948-958)

namespace kui_agent_steering;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.clipboard;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_STEPS: i64 = 12;
const MAX_STEP_NOTES: i64 = 16;
const MAX_QUEUE: i64 = 24;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork Constants (1:1 with agent_steering.rs) ---

const SPARK_FOUR_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";
const PENDING_DASH_SVG: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.2\" stroke-dasharray=\"2 2.2\"></circle>";
const BOLT_MINI_SVG: const u8[:] = "<path d=\"M6.9 1 2.6 6.6h3l-.5 4.4 4.3-5.6h-3L6.9 1Z\" fill=\"currentColor\"></path>";
const CORNER_NOTE_SVG: const u8[:] = "<path d=\"M3.5 2.5v4.2c0 1.4 1.1 2.5 2.5 2.5h4.5m-2-2.2 2.3 2.2-2.3 2.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_steering:slot0",  "demo:agent_steering:slot1",
    "demo:agent_steering:slot2",  "demo:agent_steering:slot3",
    "demo:agent_steering:slot4",  "demo:agent_steering:slot5",
    "demo:agent_steering:slot6",  "demo:agent_steering:slot7",
    "demo:agent_steering:slot8",  "demo:agent_steering:slot9",
    "demo:agent_steering:slot10", "demo:agent_steering:slot11",
    "demo:agent_steering:slot12", "demo:agent_steering:slot13",
    "demo:agent_steering:slot14", "demo:agent_steering:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_steering.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "steer-card") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "steer-loading") }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "steer-empty") }
fn step_cnt_eid(base: u64) -> u64 { eid_key(base, "steer-step-cnt") }
fn pause_resume_eid(base: u64) -> u64 { eid_key(base, "pause-resume-btn") }
fn step_row_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("step-row-", step_id)) }
fn step_chk_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("step-chk-", step_id)) }
fn step_shim_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("step-shim-", idx)) }
fn step_note_eid(base: u64, step_id: const u8[:], note_id: const u8[:]) -> u64 {
    eid_key(base, str("step-note-", step_id, "-", note_id))
}
fn queue_fold_phase_eid(base: u64) -> u64 { eid_key(base, "queue-fold-phase") }
fn queue_fold_eid(base: u64) -> u64 { eid_key(base, "queue-fold") }
fn q_cnt_eid(base: u64) -> u64 { eid_key(base, "steer-q-cnt") }
fn adv_step_eid(base: u64) -> u64 { eid_key(base, "adv-step-btn") }
fn q_chip_eid(base: u64, q_id: const u8[:]) -> u64 { eid_key(base, str("q-chip-", q_id)) }
fn q_slide_eid(base: u64, q_id: const u8[:]) -> u64 { eid_key(base, str("q-slide-", q_id)) }
fn q_now_eid(base: u64, q_id: const u8[:]) -> u64 { eid_key(base, str("q-now-", q_id)) }
fn q_rm_eid(base: u64, q_id: const u8[:]) -> u64 { eid_key(base, str("q-rm-", q_id)) }
fn compose_fold_phase_eid(base: u64) -> u64 { eid_key(base, "compose-fold-phase") }
fn compose_fold_eid(base: u64) -> u64 { eid_key(base, "compose-fold") }
fn editor_eid(base: u64) -> u64 { eid_key(base, "steer-editor") }
fn editor_hit_eid(base: u64) -> u64 { eid_key(base, "steer-editor-hit") }
fn compose_now_eid(base: u64) -> u64 { eid_key(base, "compose-now-btn") }
fn compose_send_eid(base: u64) -> u64 { eid_key(base, "compose-send-btn") }
fn mode_track_eid(base: u64) -> u64 { eid_key(base, "steer-mode-pill") }
fn mode_chat_eid(base: u64) -> u64 { eid_key(base, "steer-mode-chat") }
fn mode_act_eid(base: u64) -> u64 { eid_key(base, "steer-mode-act") }
fn policy_btn_eid(base: u64) -> u64 { eid_key(base, "steer-policy-btn") }
fn policy_lbl_eid(base: u64) -> u64 { eid_key(base, "steer-pol-lbl") }
fn policy_pop_phase_eid(base: u64) -> u64 { eid_key(base, "steer-policy-pop-phase") }
fn policy_pop_eid(base: u64) -> u64 { eid_key(base, "steer-policy-pop") }
fn policy_menu_eid(base: u64) -> u64 { eid_key(base, "steer-policy-menu") }
fn policy_opt_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("steer-pol-opt-", pi)) }
fn policy_chk_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("steer-pol-chk-", pi)) }
fn toast_eid(base: u64) -> u64 { eid_key(base, "steer-toast") }

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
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

fn point_in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    if b.size.width <= 0.0 || b.size.height <= 0.0 { return false; }
    x >= b.origin.x
        && x <= b.origin.x + b.size.width
        && y >= b.origin.y
        && y <= b.origin.y + b.size.height
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Overall run status of `AgentSteering`.
enum SteerRunStatus {
    Running,
    Paused,
    Done,
}

// Execution state of an individual `SteerStep`.
enum SteerStepStatus {
    Done,
    Active,
    Pending,
}

// How a `SteerStepNote` entered a plan step.
enum SteerPickedMode {
    NextStep,
    InterruptNow,
}

// Steering instruction attached to a `SteerStep` after pickup or interrupt.
struct SteerStepNote {
    id: u8[..32] = [],
    text: u8[..256] = [],
    picked: SteerPickedMode = SteerPickedMode.NextStep,
    has_landed_at: bool = false,
    landed_at: f64 = 0.0,
}

fn step_note_new(
    id: const u8[:],
    text: const u8[:],
    picked: SteerPickedMode,
) -> SteerStepNote {
    SteerStepNote {
        id: buf32(id),
        text: buf256(text),
        picked: picked,
        has_landed_at: false,
        landed_at: 0.0,
    }
}

fn new(
    id: const u8[:],
    text: const u8[:],
    picked: SteerPickedMode,
) -> SteerStepNote {
    step_note_new(id, text, picked)
}

fn with_landed_at(note: SteerStepNote, landed_at_secs: f64) -> SteerStepNote {
    var out = note;
    out.has_landed_at = true;
    out.landed_at = landed_at_secs;
    out
}

fn text(note: const SteerStepNote&) -> const u8[:] {
    note.text
}

fn pickup(note: const SteerStepNote&) -> SteerPickedMode {
    note.picked
}

fn picked(note: const SteerStepNote&) -> SteerPickedMode {
    note.picked
}

fn landed_at(note: const SteerStepNote&) -> f64, bool {
    return note.landed_at, note.has_landed_at;
}

// Single step in the `AgentSteering` execution plan.
struct SteerStep {
    id: u8[..32] = [],
    title: u8[..128] = [],
    status: SteerStepStatus = SteerStepStatus.Pending,
    duration_secs: f32 = 0.0,
    notes: SteerStepNote[..16] = [],
    done_at: f64 = -1.0,
}

fn step_new(
    id: const u8[:],
    title: const u8[:],
    status: SteerStepStatus,
) -> SteerStep {
    SteerStep {
        id: buf32(id),
        title: buf128(title),
        status: status,
        duration_secs: 0.0,
        notes: [],
        done_at: -1.0,
    }
}

fn new(
    id: const u8[:],
    title: const u8[:],
    status: SteerStepStatus,
) -> SteerStep {
    step_new(id, title, status)
}

fn with_duration_secs(step: SteerStep, secs: f32) -> SteerStep {
    var out = step;
    out.duration_secs = if secs < 0.0 { 0.0 } else { secs };
    out
}

fn with_notes(step: SteerStep, items: const SteerStepNote[:]) -> SteerStep {
    var out = step;
    out.notes.resize(0);
    var idx: i64 = 0;
    while idx < items.len && out.notes.len < MAX_STEP_NOTES {
        out.notes.push(items[idx]);
        idx += 1;
    }
    out
}

// Steering note waiting in the "Queued for the next step" tray.
struct SteerQueuedNote {
    id: u8[..32] = [],
    text: u8[..256] = [],
    queued_at: f64 = -1.0,
}

fn queued_note_new(id: const u8[:], text: const u8[:]) -> SteerQueuedNote {
    SteerQueuedNote {
        id: buf32(id),
        text: buf256(text),
        queued_at: -1.0,
    }
}

fn new(id: const u8[:], text: const u8[:]) -> SteerQueuedNote {
    queued_note_new(id, text)
}

// Typed events emitted by `AgentSteering` (exact Rust variant names & payloads).
enum AgentSteeringEvent {
    Queued {
        id: u8[..32],
        text: u8[..256],
    },
    Interrupted {
        id: u8[..32],
        text: u8[..256],
        from_queue: bool,
    },
    Removed {
        id: u8[..32],
    },
    StatusChanged {
        status: SteerRunStatus,
    },
    StepAdvanced {
        step_index: i64,
        picked_count: i64,
    },
}

// --- Formatters & Default Data (1:1 with agent_steering.rs) ---

fn format_elapsed_clock(total_secs: f32) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if total_secs < 0.0 { 0.0 } else { total_secs };
    let total_i: i64 = floor(clamped as f64) as i64;
    let mins = total_i / 60;
    let rem = total_i % 60;
    if mins > 0 {
        if rem < 10 {
            out.append(str(mins, "m 0", rem, "s"));
        } else {
            out.append(str(mins, "m ", rem, "s"));
        }
    } else {
        out.append(str(rem, "s"));
    }
    out
}

fn format_step_duration(secs: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if secs < 0.0 { 0.0 } else { secs };
    let tenths: i64 = floor((clamped as f64) * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    out.append(str(whole, ".", frac, "s"));
    out
}

fn default_steer_steps() -> SteerStep[..12] {
    var out: SteerStep[..12] = [];
    out.push(
        step_new("s1", "Read schema and 14 migrations", SteerStepStatus.Done)
            .with_duration_secs(1.4),
    );
    out.push(
        step_new("s2", "Plan the split into accounts and profiles", SteerStepStatus.Active)
            .with_duration_secs(2.4),
    );
    out.push(step_new("s3", "Write migration 0042_split_users", SteerStepStatus.Pending));
    out.push(step_new("s4", "Dry run on staging", SteerStepStatus.Pending));
    out.push(step_new("s5", "Open a pull request for review", SteerStepStatus.Pending));
    out
}

fn default_steer_queue() -> SteerQueuedNote[..24] {
    var out: SteerQueuedNote[..24] = [];
    out.push(queued_note_new("q1", "Use Postgres 16 syntax – prod isn't on 17 yet"));
    out
}

// --- Primary Component State ---

struct AgentSteering {
    id_buf: u8[..48] = [],
    title: u8[..128] = [],
    agent: u8[..64] = [],
    steps: SteerStep[..12] = [],
    queue: SteerQueuedNote[..24] = [],
    last_queue: SteerQueuedNote[..24] = [],
    status: SteerRunStatus = SteerRunStatus.Running,
    act_mode: bool = true,
    policy_idx: i64 = 0,
    policy_open: bool = false,
    base_run_secs: f32 = 128.0,
    step_budget_secs: f32 = 7.5,
    auto_tick: bool = true,
    has_last_frame: bool = false,
    last_frame: f64 = 0.0,
    active_step_accum: f32 = 0.0,
    run_accum: f32 = 0.0,
    next_seq: i64 = 2,
    has_placeholder: bool = false,
    placeholder_buf: u8[..128] = [],
    editor: kui::Editor = kui::Editor { id: 0, .. },
    editor_focused: bool = false,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 520.0,
    has_toast: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: AgentSteeringEvent[..16] = [],
}

fn new(id: const u8[:] = "agent-steering") -> AgentSteering {
    let base = kui_ui::eid_hash(id);
    let q = default_steer_queue();
    var ed = kui::editor_new("agent-steering-editor", kui::InputMode.Single, "Steer the agent…");
    ed.id = editor_eid(base);
    AgentSteering {
        id_buf: buf48(id),
        title: buf128("Migrate users table"),
        agent: buf64("Opus 5.5"),
        steps: default_steer_steps(),
        queue: q,
        last_queue: q,
        status: SteerRunStatus.Running,
        act_mode: true,
        policy_idx: 0,
        policy_open: false,
        base_run_secs: 128.0,
        step_budget_secs: 7.5,
        auto_tick: true,
        has_last_frame: false,
        last_frame: 0.0,
        active_step_accum: 0.0,
        run_accum: 0.0,
        next_seq: 2,
        has_placeholder: false,
        placeholder_buf: [],
        editor: ed,
        editor_focused: false,
        loading: false,
        empty: false,
        measured_width: 520.0,
        has_toast: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        event_log: [],
    }
}

// --- Builders (1:1 with agent_steering.rs & api-index.tsv) ---

fn with_title(st: AgentSteering, title: const u8[:]) -> AgentSteering {
    var out = st;
    out.title = buf128(title);
    out
}

fn with_agent(st: AgentSteering, agent: const u8[:]) -> AgentSteering {
    var out = st;
    out.agent = buf64(agent);
    out
}

fn with_steps(st: AgentSteering, items: const SteerStep[:]) -> AgentSteering {
    var out = st;
    out.steps.resize(0);
    var idx: i64 = 0;
    while idx < items.len && out.steps.len < MAX_STEPS {
        out.steps.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_queue(st: AgentSteering, items: const SteerQueuedNote[:]) -> AgentSteering {
    var out = st;
    out.queue.resize(0);
    var idx: i64 = 0;
    while idx < items.len && out.queue.len < MAX_QUEUE {
        out.queue.push(items[idx]);
        idx += 1;
    }
    if out.queue.len > 0 {
        out.last_queue = out.queue;
    }
    out
}

fn with_status(st: AgentSteering, next_status: SteerRunStatus) -> AgentSteering {
    var out = st;
    out.status = next_status;
    out
}

fn with_auto_tick(st: AgentSteering, enabled: bool) -> AgentSteering {
    var out = st;
    out.auto_tick = enabled;
    out
}

fn with_step_budget_secs(st: AgentSteering, secs: f32) -> AgentSteering {
    var out = st;
    out.step_budget_secs = max(0.1, secs);
    out
}

fn with_placeholder(st: AgentSteering, ph: const u8[:]) -> AgentSteering {
    var out = st;
    out.has_placeholder = true;
    out.placeholder_buf = buf128(ph);
    out
}

fn with_loading(st: AgentSteering, loading: bool) -> AgentSteering {
    var out = st;
    out.loading = loading;
    out
}

fn with_empty(st: AgentSteering, empty: bool) -> AgentSteering {
    var out = st;
    out.empty = empty;
    out
}

// --- Getters & Mutators ---

fn id(st: const AgentSteering&) -> const u8[:] {
    st.id_buf
}

fn status(st: const AgentSteering&) -> SteerRunStatus {
    st.status
}

fn queue(st: const AgentSteering&) -> const SteerQueuedNote[:] {
    st.queue
}

fn steps(st: const AgentSteering&) -> const SteerStep[:] {
    st.steps
}

fn events(st: const AgentSteering&) -> const AgentSteeringEvent[:] {
    st.event_log
}

fn clear_events(st: AgentSteering&) {
    st.event_log.resize(0);
}

fn auto_tick(st: const AgentSteering&) -> bool {
    st.auto_tick
}

fn step_budget_secs(st: const AgentSteering&) -> f32 {
    st.step_budget_secs
}

fn placeholder(st: const AgentSteering&) -> const u8[:], bool {
    return st.placeholder_buf, st.has_placeholder;
}

fn set_loading(st: AgentSteering&, loading: bool) {
    st.loading = loading;
}

fn set_empty(st: AgentSteering&, empty: bool) {
    st.empty = empty;
}

fn set_auto_tick(st: AgentSteering&, enabled: bool) {
    st.auto_tick = enabled;
}

fn set_step_budget_secs(st: AgentSteering&, secs: f32) {
    st.step_budget_secs = max(0.1, secs);
}

fn set_placeholder(st: AgentSteering&, ph: const u8[:]) {
    st.has_placeholder = ph.len > 0;
    st.placeholder_buf = buf128(ph);
}

fn elapsed_run_secs(st: const AgentSteering&) -> f32 {
    st.base_run_secs + st.run_accum
}

fn emit_event(st: AgentSteering&, ev: AgentSteeringEvent) {
    if st.event_log.len < MAX_EVENTS {
        st.event_log.push(ev);
    } else {
        var idx: i64 = 1;
        while idx < st.event_log.len {
            st.event_log[idx - 1] = st.event_log[idx];
            idx += 1;
        }
        st.event_log[st.event_log.len - 1] = ev;
    }
}

fn trigger_toast(st: AgentSteering&, msg: const u8[:]) {
    st.has_toast = true;
    st.toast_msg = buf128(msg);
    st.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn queue_note(st: AgentSteering&, raw: const u8[:]) {
    let trimmed = trim_ws(raw);
    if trimmed.len == 0 || st.status == SteerRunStatus.Done {
        return;
    }
    let note_id = buf32(str("steer-", st.next_seq));
    st.next_seq += 1;
    let note_text = buf256(trimmed);
    if st.queue.len < MAX_QUEUE {
        st.queue.push(SteerQueuedNote {
            id: note_id,
            text: note_text,
            queued_at: kui_ui::now_secs(),
        });
    }
    if st.queue.len > 0 {
        st.last_queue = st.queue;
    }
    st.emit_event(AgentSteeringEvent.Queued {
        id: note_id,
        text: note_text,
    });
}

fn find_step_with_status(items: const SteerStep[:], target: SteerStepStatus) -> i64 {
    var idx: i64 = 0;
    while idx < items.len {
        if items[idx].status == target {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn apply_interrupt_note(
    st: AgentSteering&,
    note_id: u8[..32],
    note_text: u8[..256],
    from_queue: bool,
    zh: bool,
) {
    var target_idx = find_step_with_status(st.steps, SteerStepStatus.Active);
    if target_idx < 0 {
        target_idx = find_step_with_status(st.steps, SteerStepStatus.Pending);
    }
    let now = kui_ui::now_secs();
    if target_idx >= 0 {
        st.steps[target_idx].status = SteerStepStatus.Active;
        if st.steps[target_idx].notes.len < MAX_STEP_NOTES {
            st.steps[target_idx].notes.push(SteerStepNote {
                id: note_id,
                text: note_text,
                picked: SteerPickedMode.InterruptNow,
                has_landed_at: true,
                landed_at: now,
            });
        }
        st.active_step_accum = min(1.5, st.active_step_accum * 0.35);
    }
    if st.status == SteerRunStatus.Paused {
        st.status = SteerRunStatus.Running;
        st.has_last_frame = true;
        st.last_frame = now;
    }
    let toast_s: const u8[:] = if zh {
        "已中断当前步骤并立即注入新指令"
    } else {
        "Interrupted current step and applied instruction"
    };
    st.trigger_toast(toast_s);
    st.emit_event(AgentSteeringEvent.Interrupted {
        id: note_id,
        text: note_text,
        from_queue: from_queue,
    });
}

fn interrupt_with_text_lang(st: AgentSteering&, raw: const u8[:], zh: bool) {
    let trimmed = trim_ws(raw);
    if trimmed.len == 0 || st.status == SteerRunStatus.Done {
        return;
    }
    let note_id = buf32(str("steer-", st.next_seq));
    st.next_seq += 1;
    let note_text = buf256(trimmed);
    apply_interrupt_note(st, note_id, note_text, false, zh);
}

fn interrupt_with_text(st: AgentSteering&, raw: const u8[:]) {
    let zh = kui::ui_language() == kui::UiLanguage.Chinese;
    interrupt_with_text_lang(st, raw, zh);
}

fn interrupt_from_queue_lang(st: AgentSteering&, queued_id: const u8[:], zh: bool) {
    var pos: i64 = -1;
    var idx: i64 = 0;
    while idx < st.queue.len {
        if bytes_eq(st.queue[idx].id, queued_id) {
            pos = idx;
            break;
        }
        idx += 1;
    }
    if pos < 0 { return; }
    st.last_queue = st.queue;
    let removed = st.queue[pos];
    var shift = pos;
    while shift + 1 < st.queue.len {
        st.queue[shift] = st.queue[shift + 1];
        shift += 1;
    }
    st.queue.resize(st.queue.len - 1);
    apply_interrupt_note(st, removed.id, removed.text, true, zh);
}

fn interrupt_from_queue(st: AgentSteering&, queued_id: const u8[:]) {
    let zh = kui::ui_language() == kui::UiLanguage.Chinese;
    interrupt_from_queue_lang(st, queued_id, zh);
}

fn remove_queued(st: AgentSteering&, queued_id: const u8[:]) {
    var found = false;
    var idx: i64 = 0;
    while idx < st.queue.len {
        if bytes_eq(st.queue[idx].id, queued_id) {
            found = true;
            break;
        }
        idx += 1;
    }
    if !found { return; }
    st.last_queue = st.queue;
    var kept: SteerQueuedNote[..24] = [];
    var ki: i64 = 0;
    while ki < st.queue.len {
        if !bytes_eq(st.queue[ki].id, queued_id) {
            kept.push(st.queue[ki]);
        }
        ki += 1;
    }
    st.queue = kept;
    st.emit_event(AgentSteeringEvent.Removed {
        id: buf32(queued_id),
    });
}

fn advance_step(st: AgentSteering&) {
    let cur_idx = find_step_with_status(st.steps, SteerStepStatus.Active);
    if cur_idx < 0 { return; }

    let now = kui_ui::now_secs();
    let total_step_secs = st.steps[cur_idx].duration_secs + st.active_step_accum;
    st.steps[cur_idx].duration_secs = max(1.2, total_step_secs);
    st.steps[cur_idx].status = SteerStepStatus.Done;
    st.steps[cur_idx].done_at = now;
    st.active_step_accum = 0.0;

    let next_idx = find_step_with_status(st.steps, SteerStepStatus.Pending);
    if next_idx >= 0 {
        if st.queue.len > 0 {
            st.last_queue = st.queue;
        }
        let picked_count = st.queue.len;
        var qi: i64 = 0;
        while qi < st.queue.len {
            if st.steps[next_idx].notes.len < MAX_STEP_NOTES {
                st.steps[next_idx].notes.push(SteerStepNote {
                    id: st.queue[qi].id,
                    text: st.queue[qi].text,
                    picked: SteerPickedMode.NextStep,
                    has_landed_at: true,
                    landed_at: now,
                });
            }
            qi += 1;
        }
        st.queue.resize(0);
        st.steps[next_idx].status = SteerStepStatus.Active;
        st.steps[next_idx].duration_secs = 0.1;
        st.emit_event(AgentSteeringEvent.StepAdvanced {
            step_index: next_idx,
            picked_count: picked_count,
        });
    } else {
        st.status = SteerRunStatus.Done;
        st.has_last_frame = false;
        st.policy_open = false;
        st.emit_event(AgentSteeringEvent.StatusChanged {
            status: SteerRunStatus.Done,
        });
    }
}

fn toggle_pause_or_replay(st: AgentSteering&) {
    match st.status {
        Running => {
            st.status = SteerRunStatus.Paused;
            st.has_last_frame = false;
            st.emit_event(AgentSteeringEvent.StatusChanged {
                status: SteerRunStatus.Paused,
            });
        },
        Paused => {
            st.status = SteerRunStatus.Running;
            st.has_last_frame = true;
            st.last_frame = kui_ui::now_secs();
            st.emit_event(AgentSteeringEvent.StatusChanged {
                status: SteerRunStatus.Running,
            });
        },
        Done => {
            st.steps = default_steer_steps();
            st.queue = default_steer_queue();
            st.last_queue = st.queue;
            st.active_step_accum = 0.0;
            st.run_accum = 0.0;
            st.status = SteerRunStatus.Running;
            st.has_last_frame = true;
            st.last_frame = kui_ui::now_secs();
            st.policy_open = false;
            st.emit_event(AgentSteeringEvent.StatusChanged {
                status: SteerRunStatus.Running,
            });
        },
    }
}

// --- Canvas & Chrome Helpers ---

fn policy_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => kui::tr(ui, "Auto-edit", "自动编辑"),
        2 => kui::tr(ui, "Full auto", "全自动"),
        _ => kui::tr(ui, "Ask on risk", "风险询问"),
    }
}

fn policy_icon(idx: i64) -> kui::ProIcon {
    match idx {
        1 => kui::ProIcon.Sparkles,
        2 => kui::ProIcon.Bolt,
        _ => kui::ProIcon.Shield,
    }
}

fn draw_pending_dash_circle(ui: kui_ui::Ui&, size: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let sc = size / 16.0;
    let cx = 8.0 * sc;
    let cy = 8.0 * sc;
    let r = 5.8 * sc;
    let sw = 1.2 * sc;
    let tau_f: f32 = 6.2831853;
    let dash_count: i64 = 9;
    let step_a = tau_f / dash_count;
    let dash_a = step_a * (2.0 / 4.2);
    var di: i64 = 0;
    while di < dash_count {
        let a0 = di * step_a;
        var seg = kui_ui::PathBuilder { .. };
        var si: i64 = 0;
        while si <= 4 {
            let a = a0 + (si / 4.0) * dash_a;
            let pt = kui_ui::point(cx + cos(a) * r, cy + sin(a) * r);
            if si == 0 {
                seg.move_to(pt);
            } else {
                seg.line_to(pt);
            }
            si += 1;
        }
        seg.stroke_into(dl, sw, col, false);
        di += 1;
    }
    kui_ui::canvas_el(ui, size, size, dl.vertices)
}

fn draw_active_spinner(
    ui: kui_ui::Ui&,
    size: f32,
    ring_col: kgpui::Hsla,
    spin_angle: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = size * 0.5;
    let cy = size * 0.5;
    let r: f32 = 5.6;
    let tau_f: f32 = 6.2831853;
    let track_col = ring_col.opacity(0.22);

    var ring = kui_ui::PathBuilder { .. };
    var ri: i64 = 0;
    while ri <= 24 {
        let a = (ri / 24.0) * tau_f;
        let pt = kui_ui::point(cx + cos(a) * r, cy + sin(a) * r);
        if ri == 0 {
            ring.move_to(pt);
        } else {
            ring.line_to(pt);
        }
        ri += 1;
    }
    ring.stroke_into(dl, 1.6, track_col, true);

    var arc = kui_ui::PathBuilder { .. };
    var ai: i64 = 0;
    while ai <= 10 {
        let a = spin_angle + (ai / 10.0) * 1.85;
        let pt = kui_ui::point(cx + cos(a) * r, cy + sin(a) * r);
        if ai == 0 {
            arc.move_to(pt);
        } else {
            arc.line_to(pt);
        }
        ai += 1;
    }
    arc.stroke_into(dl, 1.6, ring_col, false);
    kui_ui::canvas_el(ui, size, size, dl.vertices)
}

fn render_kbd(ui: kui_ui::Ui&, key_text: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .min_w(16.0)
        .h(16.0)
        .px_pad(4.0)
        .rounded(4.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, key_text)
                .text_size(10.0)
                .text_color(p.text)
                .whitespace_nowrap(),
        )
}

fn render_pro_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let h = if small { 28.0 } else { 32.0 };
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
    let base_icon_sz = if small { 13.0 } else { 14.0 };
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));

    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_base = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let fg_c = if style_kind == kui::ProBtnStyle.Ghost {
        kui::pro_mix_color(fg_base, p.ink, hov * 0.85)
    } else {
        fg_base
    };
    let bdr_c = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let face_bg = kui::pro_mix_color(bg_c, hov_c, hov);
    let inset: f32 = 1.0 * down;
    let icon_sz: f32 = base_icon_sz * (1.0 - 0.05 * down);

    var inner = kui_ui::div(ui)
        .relative()
        .top(0.5 * down)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, icon, icon_sz, fg_c));
    }
    inner = inner.child(
        kui_ui::text_el(ui, label)
            .text_size(fs)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    );

    var face = kui_ui::div(ui)
        .absolute()
        .top(inset)
        .left(inset)
        .right(inset)
        .bottom(inset)
        .rounded(max(4.0, 7.0 - inset * 0.5))
        .bg(face_bg);
    if bdr_c.a > 0.001 {
        face = face.border_1().border_color(bdr_c);
    }

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .relative()
        .h(h)
        .px_pad(pad_x)
        .flex_none()
        .rounded(7.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(face)
        .child(inner)
}

fn render_pro_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let act = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        eid_key(eid, "act"),
        if active { 1.0 } else { 0.0 },
        0.18,
    ));
    let base_bg = kui::pro_mix_color(kgpui::transparent_black(), p.chip, act);
    let face_bg = kui::pro_mix_color(base_bg, p.hover, hov * (1.0 - 0.35 * act));
    let fg = kui::pro_mix_color(kui::pro_mix_color(p.muted, p.ink, act), p.ink, hov * 0.75);
    let icon_px = min(16.0, max(12.0, round(side * 0.56))) * (1.0 - 0.10 * down);
    let inset: f32 = 1.3 * down;

    var wrap = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .relative()
        .size(side)
        .flex_none()
        .rounded(7.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if face_bg.a > 0.001 {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .top(inset)
                .left(inset)
                .right(inset)
                .bottom(inset)
                .rounded(max(3.5, 7.0 - inset * 0.5))
                .bg(face_bg),
        );
    }
    wrap.child(kui_ui::div(ui).relative().child(kui::pro_icon(ui, icon, icon_px, fg)))
}

fn render_tactile_row(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(rest_bg, hover_bg, hov);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.MenuItem)
        .aria_label(aria)
        .checked(selected)
        .tab_index(0)
        .relative()
        .w_full()
        .rounded(radius)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::div(ui).relative().top(0.4 * down).w_full().child(content))
}

// --- Pre-Render Interaction & Clock Update ---

fn is_policy_eid(base: u64, target: u64) -> bool {
    if target == 0 { return false; }
    if target == policy_btn_eid(base)
        || target == policy_pop_eid(base)
        || target == policy_menu_eid(base)
        || target == policy_opt_eid(base, 0)
        || target == policy_opt_eid(base, 1)
        || target == policy_opt_eid(base, 2)
    {
        return true;
    }
    false
}

fn is_steering_focus(ui: const kui_ui::Ui&, base: u64) -> bool {
    let foc = ui.focused_eid;
    if foc == 0 { return true; }
    if foc == base
        || foc == card_eid(base)
        || foc == editor_eid(base)
        || foc == editor_hit_eid(base)
        || foc == pause_resume_eid(base)
        || foc == adv_step_eid(base)
        || foc == compose_now_eid(base)
        || foc == compose_send_eid(base)
        || foc == mode_chat_eid(base)
        || foc == mode_act_eid(base)
        || foc == policy_btn_eid(base)
    {
        return true;
    }
    false
}

fn update_interactions(st: AgentSteering&, ui: kui_ui::Ui&, base: u64, zh: bool) {
    // Sync persistent Editor identity & disabled state with current card ID/status.
    let ed_id = editor_eid(base);
    if st.editor.id != ed_id {
        st.editor.id = ed_id;
    }
    st.editor.mode = kui::InputMode.Single;
    st.editor.disabled = st.status == SteerRunStatus.Done;

    // Outside-click dismiss for floating Policy popover (`on_mouse_down_out` parity).
    if st.policy_open {
        let btn_b = ui.bounds_of(policy_btn_eid(base));
        let pop_b = ui.bounds_of(policy_pop_eid(base));
        if pop_b.size.width > 1.0 && pop_b.size.height > 1.0 {
            var ev_i: i64 = 0;
            while ev_i < ui.events.len {
                let ev = ui.events[ev_i];
                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                    let in_btn = point_in_bounds(btn_b, ev.x, ev.y);
                    let in_pop = point_in_bounds(pop_b, ev.x, ev.y);
                    if !in_btn && !in_pop {
                        st.policy_open = false;
                        break;
                    }
                }
                ev_i += 1;
            }
        }
    }

    // Clicking the composer box focuses the embedded single-line Editor.
    let hit_id = editor_hit_eid(base);
    if st.status != SteerRunStatus.Done && (ui.was_clicked(hit_id) || ui.is_pressed(hit_id)) {
        ui.set_focus(st.editor.id, false);
        st.policy_open = false;
    }

    let ed_focused = st.status != SteerRunStatus.Done && ui.is_focused(st.editor.id);
    st.editor_focused = ed_focused;

    // Scan keyboard events for Escape, Cmd/Ctrl+Return (interrupt now), and plain Return (queue next step).
    var has_escape = false;
    var has_cmd_return = false;
    var has_plain_return = false;
    var ki: i64 = 0;
    while ki < ui.events.len {
        let ev = ui.events[ki];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let kname = ui.event_key_name(ev);
            if kname == "Escape" {
                has_escape = true;
            } else if kname == "Return" || kname == "Enter" {
                if ev.ctrl || ev.meta {
                    has_cmd_return = true;
                } else {
                    has_plain_return = true;
                }
            }
        }
        ki += 1;
    }

    var consumed_key = false;
    if ed_focused {
        let ed_ev = kui::edit_input(st.editor, ui, false, false);
        if has_escape || ed_ev == kui::EditEvent.Cancelled {
            if st.policy_open {
                st.policy_open = false;
            } else if st.editor.value.len > 0 {
                kui::set_text(st.editor, "");
            } else {
                ui.set_focus(base, false);
                st.editor_focused = false;
            }
            consumed_key = true;
        } else if has_cmd_return {
            let draft = trim_ws(kui::text_value(st.editor));
            if draft.len > 0 {
                let copy = buf256(draft);
                interrupt_with_text_lang(st, copy, zh);
                kui::set_text(st.editor, "");
            } else if st.queue.len > 0 {
                let first_id = st.queue[0].id;
                interrupt_from_queue_lang(st, first_id, zh);
            }
            consumed_key = true;
        } else if ed_ev == kui::EditEvent.Submitted || has_plain_return {
            let draft = trim_ws(kui::text_value(st.editor));
            if draft.len > 0 {
                let copy = buf256(draft);
                st.queue_note(copy);
                kui::set_text(st.editor, "");
            }
            consumed_key = true;
        }
    } else {
        if has_escape && st.policy_open {
            st.policy_open = false;
            consumed_key = true;
        } else if has_cmd_return && st.status != SteerRunStatus.Done && is_steering_focus(ui, base) {
            let draft = trim_ws(kui::text_value(st.editor));
            if draft.len > 0 {
                let copy = buf256(draft);
                interrupt_with_text_lang(st, copy, zh);
                kui::set_text(st.editor, "");
            } else if st.queue.len > 0 {
                let first_id = st.queue[0].id;
                interrupt_from_queue_lang(st, first_id, zh);
            }
            consumed_key = true;
        }
    }

    if !consumed_key {
        // Header pause / resume / replay button.
        if ui.was_clicked(pause_resume_eid(base)) {
            st.toggle_pause_or_replay();
        }

        // Actions active only while not Done.
        if st.status != SteerRunStatus.Done {
            if ui.was_clicked(adv_step_eid(base)) {
                st.advance_step();
            }

            // Queued chip actions ("Now" & remove).
            var qi: i64 = 0;
            while qi < st.queue.len {
                let qid = st.queue[qi].id;
                if ui.was_clicked(q_now_eid(base, qid)) {
                    interrupt_from_queue_lang(st, qid, zh);
                    break;
                }
                if ui.was_clicked(q_rm_eid(base, qid)) {
                    st.remove_queued(qid);
                    break;
                }
                qi += 1;
            }

            // Composer inline "Interrupt now" / "Now" button.
            if ui.was_clicked(compose_now_eid(base)) {
                let draft = trim_ws(kui::text_value(st.editor));
                if draft.len > 0 {
                    let copy = buf256(draft);
                    interrupt_with_text_lang(st, copy, zh);
                    kui::set_text(st.editor, "");
                }
            }

            // Composer queue-submit ArrowUp button.
            if ui.was_clicked(compose_send_eid(base)) {
                let draft = trim_ws(kui::text_value(st.editor));
                if draft.len > 0 {
                    let copy = buf256(draft);
                    st.queue_note(copy);
                    kui::set_text(st.editor, "");
                }
            }

            // Chat / Act mode segmented toggle (switching to Chat auto-closes & disables Policy menu).
            if ui.was_clicked(mode_chat_eid(base)) {
                st.act_mode = false;
                st.policy_open = false;
            }
            if ui.was_clicked(mode_act_eid(base)) {
                st.act_mode = true;
            }

            // Policy trigger & options (disabled when Chat mode).
            if st.act_mode {
                if ui.was_clicked(policy_btn_eid(base)) {
                    st.policy_open = !st.policy_open;
                } else if st.policy_open {
                    var pi: i64 = 0;
                    var picked_opt = false;
                    while pi < 3 {
                        if ui.was_clicked(policy_opt_eid(base, pi)) {
                            st.policy_idx = pi;
                            st.policy_open = false;
                            picked_opt = true;
                            break;
                        }
                        pi += 1;
                    }
                    if !picked_opt && ui.clicked_eid != 0 && !is_policy_eid(base, ui.clicked_eid) {
                        st.policy_open = false;
                    }
                }
            } else {
                st.policy_open = false;
            }
        }
    }
}

// --- Extracted Container Builders (`libtcc -O2` safe: dynamic slices + `while` loops) ---

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    measured_width: f32,
    now: f64,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if !rm {
        ui.request_animation_frame();
    }
    let avail = max(120.0, min(460.0, measured_width) - 28.0);
    let sweep = if rm { 0.0 } else { ((now * 0.45) as f32) };
    let card = kui_ui::div(ui)
        .id_u64(loading_card_eid(base))
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .p(14.0)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, min(210.0, avail), 16.0, 5.0, sweep + 0.15))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(360.0, avail), 120.0, 7.0, sweep + 0.35))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(380.0, avail), 38.0, 7.0, sweep + 0.60));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .busy(true)
        .w_full()
        .min_w_0()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_inner = kui_ui::div(ui)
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
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No active plan to steer", "当前无正在运行的计划"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Start an agent run to watch its steps and send mid-run steering notes.",
                    "启动智能体任务后即可实时查看步骤并发送中途引导指令。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(empty_card_eid(base))
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .child(empty_inner);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .min_w_0()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    st: const AgentSteering&,
    current_step_num: i64,
    total_steps: i64,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let clock_str = format_elapsed_clock(st.base_run_secs + st.run_accum);
    let spark_col = match st.status {
        Running => p.blue,
        Paused => p.amber,
        Done => p.green_ink,
    };
    let pulse_col = match st.status {
        Running => p.blue,
        Paused => p.amber,
        Done => p.green,
    };
    let status_word: const u8[:] = match st.status {
        Running => kui::tr(ui, "Running", "运行中"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Done => kui::tr(ui, "Done", "已完成"),
    };
    var state_label: u8[..48] = [];
    state_label.append(str(status_word, " · ", clock_str));

    let pulse_halo: f32 = if st.status == SteerRunStatus.Running && !rm {
        let ratio = st.run_accum / 1.6;
        let cyc = kui_ui::clamp01((ratio - (floor(ratio as f64) as f32)));
        0.36 * (1.0 - cyc)
    } else {
        0.0
    };

    let ctrl_icon = match st.status {
        Running => kui::ProIcon.Pause,
        Paused => kui::ProIcon.Play,
        Done => kui::ProIcon.Refresh,
    };
    let ctrl_aria: const u8[:] = match st.status {
        Running => kui::tr(ui, "Pause the run", "暂停运行"),
        Paused => kui::tr(ui, "Resume the run", "继续运行"),
        Done => kui::tr(ui, "Replay run", "重新演示运行"),
    };

    var step_cnt_buf: u8[..48] = [];
    step_cnt_buf.append(str(
        kui::tr(ui, "Step", "第"),
        " ",
        current_step_num,
        " ",
        kui::tr(ui, "of", "/"),
        " ",
        total_steps,
    ));

    var dot_wrap = kui_ui::div(ui)
        .relative()
        .size(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if pulse_halo > 0.01 {
        dot_wrap = dot_wrap.child(
            kui_ui::div(ui)
                .absolute()
                .size(12.0)
                .rounded_full()
                .bg(pulse_col.opacity(pulse_halo)),
        );
    }
    dot_wrap = dot_wrap.child(kui_ui::div(ui).size(6.0).rounded_full().bg(pulse_col));

    kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(12.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0)
        .child(kui::pro_svg(ui, SPARK_FOUR_SVG, 15.0, 14.0, spark_col))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(130.0)
                .flex_col()
                .child(
                    kui_ui::text_el(ui, st.title)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, st.agent)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::text_el(ui, "·")
                                .text_size(12.0)
                                .text_color(p.faint),
                        )
                        .child(kui::pro_swap_label(
                            ui,
                            step_cnt_eid(base),
                            step_cnt_buf,
                            12.0,
                            p.muted,
                            false,
                        )),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(dot_wrap)
                .child(
                    kui_ui::text_el(ui, state_label)
                        .text_size(12.0)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                ),
        )
        .child(render_pro_icon_btn(
            ui,
            pause_resume_eid(base),
            ctrl_aria,
            ctrl_icon,
            28.0,
            st.status == SteerRunStatus.Paused,
            p,
        ))
}

fn build_step_notes_stack(
    ui: kui_ui::Ui&,
    base: u64,
    step_id: const u8[:],
    items: const SteerStepNote[:],
    now: f64,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var stack = kui_ui::div(ui).pl(26.0).flex_col().gap(4.0);
    var ni: i64 = 0;
    while ni < items.len {
        let note = items[ni];
        var glide_dy: f32 = 0.0;
        var glow_t: f32 = 0.0;
        var alpha: f32 = 1.0;
        if note.has_landed_at && !rm {
            let el = max(0.0, (now - note.landed_at) as f32);
            let gt = kui::pro_ease(kui_ui::clamp01(el / 0.62));
            let rem = 1.0 - kui_ui::clamp01(el / 1.40);
            glide_dy = 38.0 * (1.0 - gt);
            glow_t = rem * rem;
            alpha = 0.35 + 0.65 * gt;
        }
        let bg_col = if glow_t > 0.02 {
            p.accent_soft.opacity(kui_ui::clamp01(0.25 + 0.75 * glow_t))
        } else {
            p.subtle
        };
        let bdr_col = if glow_t > 0.02 {
            p.blue.opacity(0.45 * glow_t + 0.12)
        } else {
            p.line
        };
        let tag_text: const u8[:] = match note.picked {
            NextStep => kui::tr(ui, "Picked up", "已采纳"),
            InterruptNow => kui::tr(ui, "Applied now", "已立即执行"),
        };
        let note_icon = if note.picked == SteerPickedMode.InterruptNow {
            kui::pro_svg(ui, BOLT_MINI_SVG, 12.0, 12.0, p.blue)
        } else {
            kui::pro_svg(ui, CORNER_NOTE_SVG, 12.0, 14.0, p.muted)
        };

        let row = kui_ui::div(ui)
            .id_u64(step_note_eid(base, step_id, note.id))
            .relative()
            .top(glide_dy)
            .opacity(alpha)
            .mt(4.0)
            .px_pad(8.0)
            .py_pad(5.0)
            .rounded(6.0)
            .bg(bg_col)
            .border_1()
            .border_color(bdr_col)
            .flex_row()
            .items_start()
            .gap(6.0)
            .child(kui_ui::div(ui).mt(2.0).flex_none().child(note_icon))
            .child(
                kui_ui::text_el(ui, note.text)
                    .flex_1()
                    .min_w_0()
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(p.ink),
            )
            .child(
                kui_ui::text_el(ui, tag_text)
                    .flex_none()
                    .text_size(11.0)
                    .font_medium()
                    .text_color(p.blue)
                    .whitespace_nowrap(),
            );
        stack = stack.child(row);
        ni += 1;
    }
    stack
}

fn build_plan_col(
    ui: kui_ui::Ui&,
    base: u64,
    items: const SteerStep[:],
    run_status: SteerRunStatus,
    active_step_accum: f32,
    spin_angle: f32,
    now: f64,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var plan_col = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col();

    var idx: i64 = 0;
    while idx < items.len {
        let step .= items[idx];
        let is_last = idx + 1 == items.len;

        let step_icon = match step.status {
            Done => {
                let chk_id = step_chk_eid(base, step.id);
                var chk_on = true;
                if step.done_at >= 0.0 && !rm {
                    let age = max(0.0, (now - step.done_at) as f32);
                    if age <= 0.012 {
                        let rst .= ui.state_of(chk_id);
                        rst.initialized = true;
                        rst.primary_slide.reset(0.0);
                        chk_on = false;
                        ui.request_animation_frame();
                    }
                }
                kui::pro_check_draw(ui, chk_id, chk_on, 15.0, false, p.blue)
            },
            Pending => draw_pending_dash_circle(ui, 15.0, p.faint),
            Active => {
                let ring_col = if run_status == SteerRunStatus.Paused { p.amber } else { p.blue };
                draw_active_spinner(ui, 16.0, ring_col, spin_angle)
            },
        };

        let title_el = if step.status == SteerStepStatus.Active && run_status == SteerRunStatus.Running {
            kui::pro_shimmer_text(
                ui,
                step_shim_eid(base, idx),
                step.title,
                p.ink,
                p.faint,
                13.0,
                18.2,
            )
        } else {
            let fg = match step.status {
                Done => p.text,
                Active => p.ink,
                Pending => p.muted,
            };
            var t_el = kui_ui::text_el(ui, step.title)
                .text_size(13.0)
                .text_color(fg)
                .truncate();
            if step.status == SteerStepStatus.Active {
                t_el = t_el.font_medium();
            }
            t_el
        };

        var top_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(10.0)
            .min_w_0()
            .child(
                kui_ui::div(ui)
                    .size(16.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(step_icon),
            )
            .child(kui_ui::div(ui).flex_1().min_w_0().child(title_el));

        if step.status == SteerStepStatus.Done && step.duration_secs > 0.0 {
            let tl = format_step_duration(step.duration_secs);
            top_row = top_row.child(
                kui_ui::text_el(ui, tl)
                    .flex_none()
                    .text_size(12.0)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            );
        } else if step.status == SteerStepStatus.Active {
            let tl = format_step_duration(step.duration_secs + active_step_accum);
            top_row = top_row.child(
                kui_ui::text_el(ui, tl)
                    .flex_none()
                    .text_size(12.0)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            );
        }

        var row = kui_ui::div(ui)
            .id_u64(step_row_eid(base, step.id))
            .relative()
            .py_pad(5.0)
            .flex_col();
        if !is_last {
            row = row.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(7.5)
                    .top(24.0)
                    .bottom(-4.0)
                    .w(1.0)
                    .bg(p.line_strong),
            );
        }
        row = row.child(top_row);
        if step.notes.len > 0 {
            row = row.child(build_step_notes_stack(ui, base, step.id, step.notes, now, rm, p));
        }

        plan_col = plan_col.child(row);
        idx += 1;
    }
    plan_col
}

fn build_queue_chips(
    ui: kui_ui::Ui&,
    base: u64,
    items: const SteerQueuedNote[:],
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    let now_lbl = kui::tr(ui, "Now", "立即");
    let rm_aria = kui::tr(ui, "Remove queued note", "移除排队指令");
    var qi: i64 = 0;
    while qi < items.len {
        let qn = items[qi];
        var dy: f32 = 0.0;
        if !rm && qn.queued_at >= 0.0 {
            let sl_id = q_slide_eid(base, qn.id);
            let sl_st .= ui.state_of(sl_id);
            if !sl_st.initialized {
                sl_st.initialized = true;
                sl_st.primary_slide = kui_ui::slide_new(10.0);
                sl_st.primary_slide.duration(0.0, 0.24, rm);
            }
            let pos, moving = sl_st.primary_slide.value(rm);
            if moving {
                ui.request_animation_frame();
            }
            dy = pos;
        }
        let chip = kui_ui::div(ui)
            .id_u64(q_chip_eid(base, qn.id))
            .relative()
            .top(dy)
            .w_full()
            .min_h(34.0)
            .pl(12.0)
            .pr(4.0)
            .py_pad(4.0)
            .rounded(8.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(0.0)
                    .top(7.0)
                    .bottom(7.0)
                    .w(2.5)
                    .rounded(2.0)
                    .bg(p.blue),
            )
            .child(
                kui_ui::text_el(ui, qn.text)
                    .flex_1()
                    .min_w_0()
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(p.ink),
            )
            .child(render_pro_btn(
                ui,
                q_now_eid(base, qn.id),
                now_lbl,
                true,
                kui::ProIcon.Bolt,
                kui::ProBtnStyle.Ghost,
                true,
                p,
            ))
            .child(render_pro_icon_btn(
                ui,
                q_rm_eid(base, qn.id),
                rm_aria,
                kui::ProIcon.Close,
                24.0,
                false,
                p,
            ));
        col = col.child(chip);
        qi += 1;
    }
    col
}

fn build_queue_section(
    ui: kui_ui::Ui&,
    base: u64,
    st: const AgentSteering&,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let queue_open = st.queue.len > 0 && st.status != SteerRunStatus.Done;
    let q_amt = kui::pro_phase(ui, queue_fold_phase_eid(base), queue_open, 0.24, 0.24);
    if !queue_open && q_amt <= 0.002 {
        return kui_ui::div(ui), false;
    }

    let shown_val, roll_dy = kui::pro_rolling_value(ui, q_cnt_eid(base), st.queue.len);
    let shown_i: i64 = max(0, floor(shown_val + 0.5) as i64);
    var cnt_buf: u8[..16] = [];
    cnt_buf.append(str(shown_i));

    let q_count_badge = kui_ui::div(ui)
        .min_w(16.0)
        .h(16.0)
        .px_pad(4.0)
        .rounded(4.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, cnt_buf)
                .relative()
                .top(roll_dy)
                .text_size(10.0)
                .font_medium()
                .text_color(p.text)
                .whitespace_nowrap(),
        );

    var hdr_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "QUEUED FOR THE NEXT STEP", "等待下一步采纳"))
                .text_size(10.0)
                .font_medium()
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(q_count_badge);

    if st.status != SteerRunStatus.Done {
        hdr_row = hdr_row
            .child(kui_ui::div(ui).flex_1())
            .child(render_pro_btn(
                ui,
                adv_step_eid(base),
                kui::tr(ui, "Finish step", "完成当前步"),
                true,
                kui::ProIcon.ChevronRight,
                kui::ProBtnStyle.Ghost,
                true,
                p,
            ));
    }

    let chips_el = if queue_open {
        build_queue_chips(ui, base, st.queue, rm, p)
    } else {
        build_queue_chips(ui, base, st.last_queue, rm, p)
    };

    let tray_inner = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .pt(10.0)
        .pb(4.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0)
        .child(hdr_row)
        .child(chips_el);

    return kui::pro_fold(ui, queue_fold_eid(base), q_amt, 76.0, tray_inner), true;
}

fn build_policy_menu(
    ui: kui_ui::Ui&,
    base: u64,
    pol_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var menu = kui_ui::div(ui)
        .id_u64(policy_menu_eid(base))
        .role(kgpui::Role.Menu)
        .aria_label(kui::tr(ui, "Steering policy", "执行策略"))
        .w(168.0)
        .p(4.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(2.0);

    var pi: i64 = 0;
    while pi < 3 {
        let sel = pi == pol_idx;
        let plbl = policy_name(ui, pi);
        let pic = policy_icon(pi);
        var lbl_el = kui_ui::text_el(ui, plbl)
            .flex_1()
            .min_w_0()
            .text_size(11.5)
            .text_color(if sel { p.strong } else { p.text })
            .truncate();
        if sel {
            lbl_el = lbl_el.font_medium();
        }
        let row_in = kui_ui::div(ui)
            .w_full()
            .h(26.0)
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_icon(ui, pic, 12.5, if sel { p.ink } else { p.muted }))
            .child(lbl_el)
            .child(kui::pro_check_draw(
                ui,
                policy_chk_eid(base, pi),
                sel,
                13.5,
                false,
                p.primary,
            ));

        menu = menu.child(render_tactile_row(
            ui,
            policy_opt_eid(base, pi),
            plbl,
            5.5,
            kgpui::transparent_black(),
            p.hover,
            sel,
            row_in,
            p,
        ));
        pi += 1;
    }
    menu
}

fn build_composer_section(
    ui: kui_ui::Ui&,
    base: u64,
    st: const AgentSteering&,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let composer_open = st.status != SteerRunStatus.Done;
    let c_amt = kui::pro_phase(ui, compose_fold_phase_eid(base), composer_open, 0.24, 0.24);
    if !composer_open && c_amt <= 0.002 {
        return kui_ui::div(ui), false;
    }

    let draft_trimmed = trim_ws(kui::text_value(st.editor));
    let has_draft = draft_trimmed.len > 0;
    let ph: const u8[:] = if st.has_placeholder {
        st.placeholder_buf
    } else {
        kui::tr(ui, "Steer the agent…", "输入引导指令干预智能体…")
    };

    // Row 1: Single-line Editor box + optional inline "Interrupt now" button + ArrowUp queue send button.
    var input_row = kui_ui::div(ui)
        .id_u64(editor_hit_eid(base))
        .w_full()
        .min_h(38.0)
        .pl(10.0)
        .pr(5.0)
        .py_pad(4.0)
        .rounded(8.0)
        .bg(if st.editor_focused { p.card } else { p.subtle })
        .border_1()
        .border_color(if st.editor_focused { p.line_strong } else { p.line })
        .cursor_text()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::input_line(
            ui,
            st.editor,
            ph,
            13.0,
            22.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));

    if has_draft {
        let now_btn_lbl: const u8[:] = if narrow {
            kui::tr(ui, "Now", "立即")
        } else {
            kui::tr(ui, "Interrupt now", "立即中断")
        };
        input_row = input_row.child(render_pro_btn(
            ui,
            compose_now_eid(base),
            now_btn_lbl,
            true,
            kui::ProIcon.Bolt,
            kui::ProBtnStyle.Secondary,
            true,
            p,
        ));
    }

    let send_btn = kui_ui::div(ui)
        .flex_none()
        .opacity(if has_draft { 1.0 } else { 0.35 })
        .child(render_pro_icon_btn(
            ui,
            compose_send_eid(base),
            kui::tr(ui, "Queue for the next step", "加入下一步队列"),
            kui::ProIcon.ArrowUp,
            28.0,
            has_draft,
            p,
        ));
    input_row = input_row.child(send_btn);

    // Row 2 Left: Boxed keycaps (`↵ next step` and `⌘↵ interrupt now`).
    let kbd_hints = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(12.0)
        .gap_y(4.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(render_kbd(ui, "↵", p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "next step", "下一步采纳"))
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(render_kbd(ui, "⌘", p))
                .child(render_kbd(ui, "↵", p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "interrupt now", "立即中断执行"))
                        .ml(1.0)
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );

    // Row 2 Right (a): Chat / Act segmented control with sliding `pro_pill_indicator`.
    let track_id = mode_track_eid(base);
    let chat_id = mode_chat_eid(base);
    let act_id = mode_act_eid(base);
    let sel_mode_id = if st.act_mode { act_id } else { chat_id };
    let pill_ready = ui.bounds_of(track_id).size.width >= 1.0
        && ui.bounds_of(sel_mode_id).size.height >= 1.0;

    let chat_lbl = kui::tr(ui, "Chat", "对话");
    let act_lbl = kui::tr(ui, "Act", "执行");

    let chat_sel = !st.act_mode;
    let act_sel = st.act_mode;

    var chat_btn = kui_ui::div(ui)
        .id_u64(chat_id)
        .role(kgpui::Role.RadioButton)
        .aria_label(chat_lbl)
        .checked(chat_sel)
        .tab_index(if chat_sel { 0 } else { -1 })
        .relative()
        .h(20.0)
        .px_pad(7.0)
        .rounded(4.5)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, chat_lbl)
                .text_size(11.0)
                .font_medium()
                .text_color(if chat_sel || ui.is_hovered(chat_id) { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );
    if chat_sel && !pill_ready {
        chat_btn = chat_btn.bg(p.card).border_1().border_color(p.line).shadow_sm();
    }

    var act_btn = kui_ui::div(ui)
        .id_u64(act_id)
        .role(kgpui::Role.RadioButton)
        .aria_label(act_lbl)
        .checked(act_sel)
        .tab_index(if act_sel { 0 } else { -1 })
        .relative()
        .h(20.0)
        .px_pad(7.0)
        .rounded(4.5)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, act_lbl)
                .text_size(11.0)
                .font_medium()
                .text_color(if act_sel || ui.is_hovered(act_id) { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );
    if act_sel && !pill_ready {
        act_btn = act_btn.bg(p.card).border_1().border_color(p.line).shadow_sm();
    }

    let mode_toggle = kui_ui::div(ui)
        .id_u64(track_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Steering mode", "干预模式"))
        .relative()
        .p(2.0)
        .rounded(6.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .child(kui::pro_pill_indicator(ui, track_id, sel_mode_id, 4.5, p.card, p.line, true))
        .child(chat_btn)
        .child(act_btn);

    // Row 2 Right (b): Policy menu trigger (dimmed 0.42 & disabled in Chat mode) + floating popover ABOVE.
    let pol_idx = min(2, max(0, st.policy_idx));
    let pol_lbl = policy_name(ui, pol_idx);
    let pol_icon = policy_icon(pol_idx);
    let pol_open = st.policy_open && st.act_mode;
    let pol_btn_id = policy_btn_eid(base);
    let pol_hov = st.act_mode && ui.is_hovered(pol_btn_id);
    let pol_fg = if pol_hov { p.ink } else { p.muted };

    var pol_trigger = kui_ui::div(ui)
        .id_u64(pol_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(pol_lbl)
        .expanded(pol_open)
        .disabled(!st.act_mode)
        .tab_index(if st.act_mode { 0 } else { -1 })
        .h(24.0)
        .px_pad(6.0)
        .rounded(5.5)
        .opacity(if st.act_mode { 1.0 } else { 0.42 })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_icon(ui, pol_icon, 12.5, pol_fg));
    if st.act_mode {
        pol_trigger = pol_trigger
            .cursor_pointer()
            .hover_bg(p.hover)
            .focus_ring(p.focus);
    }
    if !narrow {
        pol_trigger = pol_trigger.child(kui::pro_swap_label(
            ui,
            policy_lbl_eid(base),
            pol_lbl,
            11.5,
            pol_fg,
            false,
        ));
    }
    pol_trigger = pol_trigger.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.5, pol_fg));

    let pop_amt = kui::pro_phase(ui, policy_pop_phase_eid(base), pol_open, 0.20, 0.15);
    var policy_ctl = kui_ui::div(ui)
        .relative()
        .flex_none()
        .child(pol_trigger);

    if pol_open || pop_amt > 0.003 {
        let dy = 5.0 * (1.0 - pop_amt);
        let trig_b = ui.bounds_of(pol_btn_id);
        let align_left = narrow
            && (trig_b.size.width <= 0.0 || trig_b.origin.x + trig_b.size.width < 176.0);
        var pop_anchor = kui_ui::div(ui)
            .id_u64(policy_pop_eid(base))
            .overlay()
            .absolute()
            .bottom(28.0);
        if align_left {
            pop_anchor = pop_anchor.left(0.0);
        } else {
            pop_anchor = pop_anchor.right(0.0);
        }
        pop_anchor = pop_anchor.child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .opacity(pop_amt)
                .child(build_policy_menu(ui, base, pol_idx, p)),
        );
        policy_ctl = policy_ctl.child(pop_anchor);
    }

    let bottom_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap_x(10.0)
        .gap_y(4.0)
        .child(kbd_hints)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(mode_toggle)
                .child(policy_ctl),
        );

    let composer_inner = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(input_row)
        .child(bottom_row);

    return kui::pro_fold(ui, compose_fold_eid(base), c_amt, 88.0, composer_inner), true;
}

fn any_step_note_animating(items: const SteerStep[:], now: f64) -> bool {
    var si: i64 = 0;
    while si < items.len {
        let step .= items[si];
        var ni: i64 = 0;
        while ni < step.notes.len {
            if step.notes[ni].has_landed_at {
                let el = (now - step.notes[ni].landed_at) as f32;
                if el >= 0.0 && el < 1.45 {
                    return true;
                }
            }
            ni += 1;
        }
        si += 1;
    }
    false
}

// --- Main Render Entry Point ---

fn render(st: AgentSteering&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(if st.id_buf.len > 0 { st.id_buf } else { "agent-steering" });

    // Responsive width tracking (matches Rust `measured_width < 400.0`).
    let prev_w = ui.bounds_of(base).size.width;
    if prev_w > 10.0 {
        st.measured_width = prev_w;
    } else if ui.viewport_w > 10.0 {
        st.measured_width = min(ui.viewport_w, 520.0);
    }
    let narrow = st.measured_width < 400.0;

    if st.loading {
        return build_loading_view(ui, base, st.title, st.measured_width, now, rm, p);
    }
    if st.empty {
        return build_empty_view(ui, base, st.title, p);
    }

    // 1. Pre-render interactions (Editor typing/Return/Cmd+Return/Escape + button clicks + outside-click).
    update_interactions(st, ui, base, zh);

    // 2. Advance live elapsed clock & auto_tick while Running; hold elapsed clock cleanly when Paused/Done.
    if st.status == SteerRunStatus.Running {
        if st.has_last_frame {
            let raw_dt = max(0.0, (now - st.last_frame) as f32);
            let dt = if kui_ui::test_clock_enabled { raw_dt } else { min(0.12, raw_dt) };
            st.run_accum += dt;
            if st.auto_tick {
                st.active_step_accum += dt;
            }
        }
        st.has_last_frame = true;
        st.last_frame = now;
        if !rm || st.auto_tick {
            ui.request_animation_frame();
        }
        if st.auto_tick && st.active_step_accum >= st.step_budget_secs {
            st.advance_step();
        }
    } else {
        st.has_last_frame = false;
    }

    // Keep requesting animation frames while any note is gliding/glowing (< 1.45s).
    if !rm && any_step_note_animating(st.steps, now) {
        ui.request_animation_frame();
    }

    if st.queue.len > 0 {
        st.last_queue = st.queue;
    }

    let total_steps = max(1, st.steps.len);
    let act_idx = find_step_with_status(st.steps, SteerStepStatus.Active);
    let current_step_num = if act_idx >= 0 { act_idx + 1 } else { total_steps };

    let tau_f: f32 = 6.2831853;
    let spin_angle: f32 = if st.status == SteerRunStatus.Running && !rm {
        let raw_ang = st.run_accum * 4.2;
        raw_ang - (floor((raw_ang / tau_f) as f64) as f32) * tau_f
    } else {
        -1.5707963
    };

    let header = build_header(ui, base, st, current_step_num, total_steps, rm, p);
    let plan_col = build_plan_col(
        ui,
        base,
        st.steps,
        st.status,
        st.active_step_accum,
        spin_angle,
        now,
        rm,
        p,
    );
    let queue_el, has_queue_fold = build_queue_section(ui, base, st, rm, p);
    let composer_el, has_composer_fold = build_composer_section(ui, base, st, narrow, p);

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(460.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .child(header)
        .child(plan_col);
    if has_queue_fold {
        card = card.child(queue_el);
    }
    if has_composer_fold {
        card = card.child(composer_el);
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(st.title)
        .tab_index(-1)
        .relative()
        .w_full()
        .min_w_0()
        .flex_row()
        .justify_center()
        .child(card);

    // Auto-dismissing floating toast (`pro_timed_toast`, hover-pauses, zero layout shift).
    if st.has_toast && st.toast_msg.len > 0 && st.toast_timer.started >= 0.0 {
        let t_eid = toast_eid(base);
        let toast_el = kui::pro_timed_toast(ui, t_eid, st.toast_timer, st.toast_msg);
        let eff_age = ((if ui.is_hovered(t_eid) && st.toast_timer.hover_start >= 0.0 {
            st.toast_timer.hover_start
        } else {
            now
        }) - st.toast_timer.started - st.toast_timer.paused) as f32;
        if eff_age >= 2.60 && !ui.is_hovered(t_eid) {
            st.has_toast = false;
        }
        root = root.child(toast_el);
    }

    root
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentSteering[16] = [AgentSteering {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-steering"); }
    buf48(str("agent-steering-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let st .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        st = new(sid);
    }
    st.render(ui)
}
