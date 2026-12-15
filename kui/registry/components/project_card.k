// ProjectCard — Two-line project summary card unfolding a segmented multi-arc progress ring,
// inline status picker, overlapping teammate filter avatars, and cross-linked subtask checklist.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/project_card.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_project_card;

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

const MAX_TASKS: i64 = 24;
const MAX_MEMBERS: i64 = 16;
const MAX_EVENTS: i64 = 8;

let ICON_HALF_CIRCLE: const u8[:] = "<circle cx=\"6\" cy=\"6\" r=\"4.25\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.25\"/><path d=\"M6 3.3 A2.7 2.7 0 0 1 6 8.7 Z\" fill=\"currentColor\"/>";
let ICON_ARROW_RIGHT_SM: const u8[:] = "<path d=\"M2.5 6 L9.5 6 M6.5 3 L9.5 6 L6.5 9\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:project_card:slot0",  "demo:project_card:slot1",
    "demo:project_card:slot2",  "demo:project_card:slot3",
    "demo:project_card:slot4",  "demo:project_card:slot5",
    "demo:project_card:slot6",  "demo:project_card:slot7",
    "demo:project_card:slot8",  "demo:project_card:slot9",
    "demo:project_card:slot10", "demo:project_card:slot11",
    "demo:project_card:slot12", "demo:project_card:slot13",
    "demo:project_card:slot14", "demo:project_card:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card-shell") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "loading-shell") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "empty-state") }
fn head_eid(base: u64) -> u64 { eid_key(base, "head-toggle") }
fn ring_eid(base: u64) -> u64 { eid_key(base, "seg-ring") }
fn done_num_eid(base: u64) -> u64 { eid_key(base, "done-num") }
fn status_pill_eid(base: u64) -> u64 { eid_key(base, "status-pill") }
fn status_pill_lbl_eid(base: u64) -> u64 { eid_key(base, "st-pill-lbl") }
fn member_btn_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("mem-btn-", idx)) }
fn member_alpha_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("mem-a-", idx)) }
fn status_strip_eid(base: u64) -> u64 { eid_key(base, "st-strip") }
fn status_opt_eid(base: u64, opt: ProjectStatus) -> u64 { eid_key(base, str("st-opt-", opt.key())) }
fn status_fold_phase_eid(base: u64) -> u64 { eid_key(base, "status-picker-fold-phase") }
fn status_fold_box_eid(base: u64) -> u64 { eid_key(base, "status-picker-fold") }
fn progress_bar_eid(base: u64) -> u64 { eid_key(base, "sub-prog-bar") }
fn subtask_row_eid(base: u64, task_id: const u8[:]) -> u64 { eid_key(base, str("subtask-row-", task_id)) }
fn subtask_chk_eid(base: u64, task_id: const u8[:]) -> u64 { eid_key(base, str("sub-chk-", task_id)) }
fn task_alpha_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("task-a-", idx)) }
fn task_avatar_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("task-av-", idx)) }
fn seg_done_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("seg-d-", idx)) }
fn seg_width_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("seg-w-", idx)) }
fn seg_alpha_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("seg-a-", idx)) }
fn tray_cap_eid(base: u64) -> u64 { eid_key(base, "tray-cap-vtx") }
fn open_action_eid(base: u64) -> u64 { eid_key(base, "open-action-btn") }
fn body_fold_phase_eid(base: u64) -> u64 { eid_key(base, "card-body-fold-phase") }
fn body_fold_box_eid(base: u64) -> u64 { eid_key(base, "card-body-fold") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "pc-toast") }

// --- UTF-8 Buffer & String Helpers ---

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

// --- Public Types & Helpers (1:1 Rust Parity) ---

// Unfold interaction mode for `ProjectCard`.
enum ProjectCardTrigger {
    Hover,
    Click,
}

// Canonical project health status shown in `ProjectCard`'s inline picker.
enum ProjectStatus {
    OnTrack,
    AtRisk,
    OffTrack,
    Completed,
}

let PROJECT_STATUS_ALL: ProjectStatus[4] = [
    ProjectStatus.OnTrack,
    ProjectStatus.AtRisk,
    ProjectStatus.OffTrack,
    ProjectStatus.Completed,
];

fn project_status_all() -> ProjectStatus[4] {
    PROJECT_STATUS_ALL
}

fn key(s: ProjectStatus) -> const u8[:] {
    match s {
        OnTrack => "on-track",
        AtRisk => "at-risk",
        OffTrack => "off-track",
        Completed => "completed",
    }
}

fn label(s: ProjectStatus, ui: const kui_ui::Ui&) -> const u8[:] {
    match s {
        OnTrack => kui::tr(ui, "On track", "进展正常"),
        AtRisk => kui::tr(ui, "At risk", "存在风险"),
        OffTrack => kui::tr(ui, "Off track", "进度滞后"),
        Completed => kui::tr(ui, "Completed", "已完成"),
    }
}

fn status_label(ui: const kui_ui::Ui&, s: ProjectStatus) -> const u8[:] {
    s.label(ui)
}

fn status_colors(s: ProjectStatus, p: kui::ProPalette) -> kgpui::Hsla, kgpui::Hsla {
    match s {
        OnTrack => { return p.green_ink, p.green_soft; },
        AtRisk => { return p.amber_ink, p.amber_soft; },
        OffTrack => { return p.red_ink, p.red_soft; },
        Completed => {
            let fg = if p.dark {
                kui_ui::rgb(0x4fb0fe)
            } else {
                kui_ui::rgb(0x0060e2).opacity(230.0 / 255.0)
            };
            return fg, p.accent_soft;
        },
    }
}

// Teammate rendered as an overlapping avatar filter chip in the header.
struct ProjectMember {
    name: u8[..48] = [],
}

fn member_new(name: const u8[:]) -> ProjectMember {
    ProjectMember { name: buf48(name) }
}

// Single subtask represented by one arc segment on `ProjectCard`'s progress ring.
struct ProjectSubtask {
    id: u8[..32] = [],
    label: u8[..96] = [],
    done: bool = false,
    has_assignee: bool = false,
    assignee: u8[..48] = [],
}

fn subtask_new(id: const u8[:], label_str: const u8[:]) -> ProjectSubtask {
    ProjectSubtask {
        id: buf32(id),
        label: buf96(label_str),
        done: false,
        has_assignee: false,
        assignee: [],
    }
}

fn with_done(task: ProjectSubtask, done: bool) -> ProjectSubtask {
    var out = task;
    out.done = done;
    out
}

fn with_assignee(task: ProjectSubtask, assignee: const u8[:]) -> ProjectSubtask {
    var out = task;
    out.has_assignee = assignee.len > 0;
    out.assignee = buf48(assignee);
    out
}

// Typed events emitted by `ProjectCard`.
enum ProjectCardEvent {
    OpenChanged { open: bool },
    TaskToggled { id: u8[..32], done: bool, tasks: ProjectSubtask[..24] },
    StatusChanged { status: ProjectStatus },
    AssigneeFilterChanged { has_member: bool, member: u8[..48] },
    ActionClicked,
}

// Default 5 subtasks (`3 of 5` completed) assigned across `Mara`, `Jonas`, and `Priya`.
fn default_project_subtasks(zh: bool = false) -> ProjectSubtask[..24] {
    var out: ProjectSubtask[..24] = [];
    if zh {
        out.push(subtask_new("welcome", "欢迎引导页与品牌主题适配").with_done(true).with_assignee("Mara"));
        out.push(subtask_new("workspace", "工作区初始化接口联调").with_done(true).with_assignee("Jonas"));
        out.push(subtask_new("oauth", "第三方 OAuth 权限范围校验").with_done(true).with_assignee("Priya"));
        out.push(subtask_new("invites", "成员邮件邀请模板走查").with_done(false).with_assignee("Mara"));
        out.push(subtask_new("rollout", "生产环境灰度发布核对单").with_done(false).with_assignee("Jonas"));
    } else {
        out.push(subtask_new("welcome", "Welcome screen & brand polish").with_done(true).with_assignee("Mara"));
        out.push(subtask_new("workspace", "Workspace provisioning API").with_done(true).with_assignee("Jonas"));
        out.push(subtask_new("oauth", "OAuth connector permissions").with_done(true).with_assignee("Priya"));
        out.push(subtask_new("invites", "Invite teammates email flow").with_done(false).with_assignee("Mara"));
        out.push(subtask_new("rollout", "Production rollout checklist").with_done(false).with_assignee("Jonas"));
    }
    out
}

fn default_project_members() -> ProjectMember[..16] {
    var out: ProjectMember[..16] = [];
    out.push(member_new("Mara"));
    out.push(member_new("Jonas"));
    out.push(member_new("Priya"));
    out
}

// Map a local point `(dx, dy)` relative to the ring center onto a subtask segment `0..count` (or `-1`).
// Matches Rust `hit_test_ring_segment` exact radius band `7.0..=17.5`.
fn hit_test_ring_segment(dx: f32, dy: f32, count: i64) -> i64 {
    if count <= 0 { return -1; }
    let dist = sqrt(dx * dx + dy * dy);
    if dist < 7.0 || dist > 17.5 { return -1; }
    let half_pi = (PI * 0.5) as f32;
    let tau_f = TAU as f32;
    var angle = atan2(dy, dx) + half_pi;
    if angle < 0.0 { angle += tau_f; }
    let frac = kui_ui::clampf(angle / tau_f, 0.0, 0.9999);
    min(count - 1, floor(frac * count) as i64)
}

// --- Main ProjectCard State Struct ---

struct ProjectCard {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    has_custom_due: bool = false,
    due_buf: u8[..48] = [],
    has_custom_action_label: bool = false,
    action_label_buf: u8[..48] = [],
    status_val: ProjectStatus = ProjectStatus.OnTrack,
    member_items: ProjectMember[..16] = [],
    task_items: ProjectSubtask[..24] = [],
    custom_tasks: bool = false,
    tasks_lang_zh: bool = false,
    trigger: ProjectCardTrigger = ProjectCardTrigger.Hover,
    pinned_open: bool = false,
    hovered_card: bool = false,
    hover_suppressed: bool = false,
    status_picker_open: bool = false,
    hovered_task_idx: i64 = -1,
    has_hovered_member: bool = false,
    hovered_member: u8[..48] = [],
    has_pinned_member: bool = false,
    pinned_member: u8[..48] = [],
    measured_width: f32 = 320.0,
    last_vp_w: f32 = 0.0,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: ProjectCardEvent[..8] = [],
}

fn id_str(pc: const ProjectCard&) -> const u8[:] {
    if pc.id_buf.len > 0 { return pc.id_buf; }
    "project-card"
}

fn push_event(pc: ProjectCard&, ev: ProjectCardEvent) {
    if pc.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < pc.event_log.len {
            pc.event_log[idx] = pc.event_log[idx + 1];
            idx += 1;
        }
        pc.event_log.resize(MAX_EVENTS - 1);
    }
    pc.event_log.push(ev);
}

fn show_toast(pc: ProjectCard&, msg: const u8[:]) {
    pc.toast_msg = buf96(msg);
    pc.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

// Construct a `ProjectCard` (`"Onboarding flow"`, 5 subtasks across 3 teammates, `On track`).
// Defaults to `pinned_open = false` and `trigger = ProjectCardTrigger.Hover` matching Rust `::new`.
fn new(id: const u8[:] = "project-card") -> ProjectCard {
    let clean_id = if id.len > 0 { id } else { "project-card" };
    let zh = kui::ui_language() == kui::UiLanguage.Chinese;
    ProjectCard {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        has_custom_due: false,
        due_buf: [],
        has_custom_action_label: false,
        action_label_buf: [],
        status_val: ProjectStatus.OnTrack,
        member_items: default_project_members(),
        task_items: default_project_subtasks(zh),
        custom_tasks: false,
        tasks_lang_zh: zh,
        trigger: ProjectCardTrigger.Hover,
        pinned_open: false,
        hovered_card: false,
        hover_suppressed: false,
        status_picker_open: false,
        hovered_task_idx: -1,
        has_hovered_member: false,
        hovered_member: [],
        has_pinned_member: false,
        pinned_member: [],
        measured_width: 320.0,
        last_vp_w: 0.0,
        started_at: kui_ui::now_secs(),
        loading: false,
        empty: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        event_log: [],
    }
}

fn with_title(pc: ProjectCard, title: const u8[:]) -> ProjectCard {
    var out = pc;
    out.has_custom_title = true;
    out.title_buf = buf96(title);
    out
}

fn with_due(pc: ProjectCard, due: const u8[:]) -> ProjectCard {
    var out = pc;
    out.has_custom_due = true;
    out.due_buf = buf48(due);
    out
}

fn with_status(pc: ProjectCard, st_val: ProjectStatus) -> ProjectCard {
    var out = pc;
    out.status_val = st_val;
    out
}

fn with_members(pc: ProjectCard, names: const u8[:][:]) -> ProjectCard {
    var out = pc;
    out.member_items.resize(0);
    let n = min(names.len, MAX_MEMBERS);
    var idx: i64 = 0;
    while idx < n {
        out.member_items.push(member_new(names[idx]));
        idx += 1;
    }
    out
}

fn with_members(pc: ProjectCard, items: const ProjectMember[:]) -> ProjectCard {
    var out = pc;
    out.member_items.resize(0);
    let n = min(items.len, MAX_MEMBERS);
    var idx: i64 = 0;
    while idx < n {
        out.member_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_tasks(pc: ProjectCard, items: const ProjectSubtask[:]) -> ProjectCard {
    var out = pc;
    out.task_items.resize(0);
    let n = min(items.len, MAX_TASKS);
    var idx: i64 = 0;
    while idx < n {
        out.task_items.push(items[idx]);
        idx += 1;
    }
    out.custom_tasks = true;
    out
}

fn with_action_label(pc: ProjectCard, action_lbl: const u8[:]) -> ProjectCard {
    var out = pc;
    out.has_custom_action_label = true;
    out.action_label_buf = buf48(action_lbl);
    out
}

fn with_trigger(pc: ProjectCard, trig: ProjectCardTrigger) -> ProjectCard {
    var out = pc;
    out.trigger = trig;
    out
}

fn with_default_open(pc: ProjectCard, open_flag: bool) -> ProjectCard {
    var out = pc;
    out.pinned_open = open_flag;
    out
}

fn with_loading(pc: ProjectCard, loading_flag: bool) -> ProjectCard {
    var out = pc;
    out.loading = loading_flag;
    out
}

fn with_empty(pc: ProjectCard, empty_flag: bool) -> ProjectCard {
    var out = pc;
    out.empty = empty_flag;
    out
}

// --- Public Getters & Domain Methods (1:1 Rust Parity) ---

fn is_open(pc: const ProjectCard&) -> bool {
    pc.pinned_open || (pc.trigger == ProjectCardTrigger.Hover && pc.hovered_card)
}

fn status(pc: const ProjectCard&) -> ProjectStatus {
    pc.status_val
}

fn tasks(pc: const ProjectCard&) -> const ProjectSubtask[:] {
    pc.task_items
}

fn members(pc: const ProjectCard&) -> const ProjectMember[:] {
    pc.member_items
}

fn progress_counts(pc: const ProjectCard&) -> i64, i64 {
    var done_n: i64 = 0;
    var idx: i64 = 0;
    while idx < pc.task_items.len {
        if pc.task_items[idx].done { done_n += 1; }
        idx += 1;
    }
    return done_n, pc.task_items.len;
}

fn active_member_filter(pc: const ProjectCard&) -> const u8[:], bool {
    if pc.has_hovered_member {
        return pc.hovered_member, true;
    }
    if pc.has_pinned_member {
        return pc.pinned_member, true;
    }
    return "", false;
}

fn events(pc: const ProjectCard&) -> const ProjectCardEvent[:] {
    pc.event_log
}

fn clear_events(pc: ProjectCard&) {
    pc.event_log.resize(0);
}

fn toggle_open(pc: ProjectCard&) {
    pc.pinned_open = !pc.pinned_open;
    if !pc.pinned_open {
        pc.status_picker_open = false;
    }
    push_event(pc, ProjectCardEvent.OpenChanged { open: pc.is_open() });
}

fn toggle_task(pc: ProjectCard&, idx: i64) {
    if idx < 0 || idx >= pc.task_items.len { return; }
    pc.task_items[idx].done = !pc.task_items[idx].done;
    let done_now = pc.task_items[idx].done;
    let tid = pc.task_items[idx].id;
    push_event(pc, ProjectCardEvent.TaskToggled {
        id: tid,
        done: done_now,
        tasks: pc.task_items,
    });
}

fn set_status(pc: ProjectCard&, next_status: ProjectStatus) {
    pc.status_val = next_status;
    pc.status_picker_open = false;
    push_event(pc, ProjectCardEvent.StatusChanged { status: next_status });
}

fn toggle_member_pin(pc: ProjectCard&, member: const u8[:]) {
    if pc.has_pinned_member && bytes_eq(pc.pinned_member, member) {
        pc.has_pinned_member = false;
        pc.pinned_member.resize(0);
    } else {
        pc.has_pinned_member = true;
        pc.pinned_member = buf48(member);
    }
    push_event(pc, ProjectCardEvent.AssigneeFilterChanged {
        has_member: pc.has_pinned_member,
        member: pc.pinned_member,
    });
}

// Synchronize default bilingual subtask labels while preserving completion ticks.
struct SavedTaskState {
    id: u8[..32] = [],
    done: bool = false,
}

fn sync_language_defaults(pc: ProjectCard&, ui: const kui_ui::Ui&) {
    if pc.custom_tasks { return; }
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if pc.tasks_lang_zh == zh { return; }
    var saved: SavedTaskState[..24] = [];
    var idx: i64 = 0;
    while idx < pc.task_items.len {
        saved.push(SavedTaskState {
            id: pc.task_items[idx].id,
            done: pc.task_items[idx].done,
        });
        idx += 1;
    }
    var next = default_project_subtasks(zh);
    var ni: i64 = 0;
    while ni < next.len {
        var si: i64 = 0;
        while si < saved.len {
            if bytes_eq(saved[si].id, next[ni].id) {
                next[ni].done = saved[si].done;
                break;
            }
            si += 1;
        }
        ni += 1;
    }
    pc.task_items = next;
    pc.tasks_lang_zh = zh;
}

// --- Shared Visual & Tactile Helpers ---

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

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    started_at: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let elapsed = max(0.0, (kui_ui::now_secs() - started_at) as f32);
    let raw_cycle = elapsed / 1.4;
    let phase: f32 = if rm { 0.3 } else { raw_cycle - floor(raw_cycle) };
    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(332.0)
        .p(12.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 32.0, 32.0, 16.0, phase).flex_none())
        .child(
            kui_ui::div(ui)
                .id_u64(loading_card_eid(base))
                .flex_1()
                .min_w_0()
                .overflow_hidden()
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 140.0, 13.0, 4.0, phase + 0.1))
                .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 12.0, 4.0, phase + 0.2)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 20.0, 10.0, phase + 0.28).flex_none());

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading project card", "正在加载项目卡片"))
        .busy(true)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let empty_title = kui::tr(ui, "No project milestones", "暂无项目子任务");
    let empty_desc = kui::tr(
        ui,
        "Add subtasks and teammates to track segmented progress inline.",
        "添加子任务与协作成员后即可查看分段圆环进度。",
    );

    let empty_inner = kui_ui::div(ui)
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
                .flex_none()
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ProjectFolder, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, empty_title)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::text_el(ui, empty_desc)
                .w_full()
                .max_w(284.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(332.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(empty_inner);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_segmented_ring(
    ui: kui_ui::Ui&,
    base: u64,
    task_slice: const ProjectSubtask[:],
    hovered_task_idx: i64,
    has_active_filter: bool,
    active_filter: const u8[:],
    ring_track: kgpui::Hsla,
    ring_hot_track: kgpui::Hsla,
    accent_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = task_slice.len;
    if n > 0 {
        let cx: f32 = 16.0;
        let cy: f32 = 16.0;
        let r: f32 = 12.5;
        let tau_f = TAU as f32;
        let half_pi = (PI * 0.5) as f32;
        let gap_rad: f32 = if n == 1 { 0.0 } else { min(0.24, tau_f / (n * 3.2)) };
        let slice_rad = tau_f / n;

        var idx: i64 = 0;
        while idx < n {
            let t = task_slice[idx];
            let is_hot = hovered_task_idx == idx;
            let is_dim = has_active_filter && (!t.has_assignee || !bytes_eq(t.assignee, active_filter));

            let done_t = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                seg_done_eid(base, idx),
                if t.done { 1.0 } else { 0.0 },
                0.26,
            ));
            let sw = kui::pro_spring_f32(
                ui,
                seg_width_eid(base, idx),
                if is_hot { 4.25 } else { 3.0 },
                0.22,
            );
            let alpha = kui_ui::clampf(
                kui::pro_spring_f32(
                    ui,
                    seg_alpha_eid(base, idx),
                    if is_dim { 0.28 } else { 1.0 },
                    0.22,
                ),
                0.15,
                1.0,
            );

            let a0 = -half_pi + idx * slice_rad + gap_rad * 0.5;
            let a1 = -half_pi + (idx + 1) * slice_rad - gap_rad * 0.5;
            if a1 > a0 {
                let base_track = if is_hot { ring_hot_track } else { ring_track };
                let col = kui::pro_mix_color(base_track, accent_col, done_t).opacity(alpha);
                pb.reset();
                pb.add_arc(cx, cy, r, a0, a1, 14);
                pb.stroke_into(dl, sw, col, false);
            }
            idx += 1;
        }
    }
    kui_ui::canvas_el(ui, 32.0, 32.0, dl.vertices)
}

fn build_people_row(
    ui: kui_ui::Ui&,
    base: u64,
    member_slice: const ProjectMember[:],
    has_pinned_member: bool,
    pinned_member: const u8[:],
    has_active_filter: bool,
    active_filter: const u8[:],
    has_hovered_assignee: bool,
    hovered_assignee: const u8[:],
    narrow: bool,
    card_bg: kgpui::Hsla,
    accent_col: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var row_el = kui_ui::div(ui).flex_none().flex_row().items_center();
    var m_idx: i64 = 0;
    while m_idx < member_slice.len {
        let m_name = member_slice[m_idx].name;
        let is_pinned = has_pinned_member && bytes_eq(pinned_member, m_name);
        let is_spotlight = (has_active_filter && bytes_eq(active_filter, m_name))
            || (has_hovered_assignee && bytes_eq(hovered_assignee, m_name));
        let is_dimmed = (has_active_filter || has_hovered_assignee) && !is_spotlight;

        let m_alpha = kui_ui::clampf(
            kui::pro_spring_f32(
                ui,
                member_alpha_eid(base, m_idx),
                if is_dimmed { 0.38 } else { 1.0 },
                0.20,
            ),
            0.2,
            1.0,
        );

        let meid = member_btn_eid(base, m_idx);
        let press_dy: f32 = if !rm && ui.control_pressed(meid) { 0.75 } else { 0.0 };

        var av_btn = kui_ui::div(ui)
            .id_u64(meid)
            .role(kgpui::Role.Button)
            .aria_label(str("Filter by ", m_name))
            .tab_index(0)
            .size(22.0)
            .flex_none()
            .rounded_full()
            .opacity(m_alpha)
            .bg(card_bg)
            .p(1.0)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui::pro_person_avatar(ui, m_name, 20.0, false, kui::ProPresence.Hidden));

        if m_idx > 0 {
            av_btn = av_btn.ml(if narrow { -7.0 } else { -5.0 });
        }
        if is_pinned {
            av_btn = av_btn.border_2().border_color(accent_col);
        }
        if press_dy > 0.0 {
            av_btn = av_btn.relative().top(press_dy);
        }
        row_el = row_el.child(av_btn);
        m_idx += 1;
    }
    row_el
}

fn build_status_strip(
    ui: kui_ui::Ui&,
    base: u64,
    cur_status: ProjectStatus,
    opts: const ProjectStatus[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let strip_id = status_strip_eid(base);
    var strip = kui_ui::div(ui)
        .id_u64(strip_id)
        .relative()
        .w_full()
        .px_pad(12.0)
        .pb(10.0)
        .pt(2.0)
        .flex_row()
        .flex_wrap()
        .gap(4.0)
        .child(kui::pro_pill_indicator(
            ui,
            strip_id,
            status_opt_eid(base, cur_status),
            6.0,
            p.select,
            p.line_strong,
            false,
        ));

    var idx: i64 = 0;
    while idx < opts.len {
        let opt = opts[idx];
        let opt_fg, _ = status_colors(opt, p);
        let selected = opt == cur_status;
        let opt_lbl = opt.label(ui);
        let oeid = status_opt_eid(base, opt);
        let opt_hov = !selected && ui.is_hovered(oeid);

        let opt_el = kui_ui::div(ui)
            .id_u64(oeid)
            .role(kgpui::Role.RadioButton)
            .aria_label(opt_lbl)
            .checked(selected)
            .tab_index(0)
            .relative()
            .h(24.0)
            .px_pad(7.0)
            .rounded(6.0)
            .bg(if opt_hov { p.hover } else { kgpui::transparent_black() })
            .border_1()
            .border_color(if selected { kgpui::transparent_black() } else { p.line })
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::div(ui).size(6.0).flex_none().rounded(1.5).bg(opt_fg))
            .child(
                kui_ui::text_el(ui, opt_lbl)
                    .text_size(12.0)
                    .font_medium()
                    .whitespace_nowrap()
                    .text_color(if selected || opt_hov { p.ink } else { p.text }),
            );

        strip = strip.child(opt_el);
        idx += 1;
    }

    kui_ui::div(ui).w_full().flex_col().child(strip)
}

fn build_tasks_col(
    ui: kui_ui::Ui&,
    base: u64,
    task_slice: const ProjectSubtask[:],
    bar_ratio: f32,
    hovered_task_idx: i64,
    has_active_filter: bool,
    active_filter: const u8[:],
    ring_track: kgpui::Hsla,
    accent_col: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var tasks_col = kui_ui::div(ui)
        .ml(12.0)
        .mr(12.0)
        .py_pad(6.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(1.0)
        .child(
            kui_ui::div(ui)
                .pb(5.0)
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    progress_bar_eid(base),
                    bar_ratio,
                    accent_col,
                    ring_track,
                    2.5,
                    1.25,
                )),
        );

    var t_idx: i64 = 0;
    while t_idx < task_slice.len {
        let task = task_slice[t_idx];
        let is_hot = hovered_task_idx == t_idx;
        let is_dim = has_active_filter && (!task.has_assignee || !bytes_eq(task.assignee, active_filter));

        let row_alpha = kui_ui::clampf(
            kui::pro_spring_f32(
                ui,
                task_alpha_eid(base, t_idx),
                if is_dim { 0.34 } else { 1.0 },
                0.20,
            ),
            0.2,
            1.0,
        );
        let avatar_reveal = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            task_avatar_eid(base, t_idx),
            if is_hot || has_active_filter { 1.0 } else { 0.0 },
            0.20,
        ));

        let tick_el = kui::pro_check_draw(
            ui,
            subtask_chk_eid(base, task.id),
            task.done,
            15.5,
            false,
            accent_col,
        );

        let teid = subtask_row_eid(base, task.id);
        let press_dy: f32 = if !rm && ui.control_pressed(teid) { 0.75 } else { 0.0 };

        var row_el = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.CheckBox)
            .aria_label(task.label)
            .checked(task.done)
            .tab_index(0)
            .ml(-6.0)
            .mr(-6.0)
            .px_pad(6.0)
            .h(32.0)
            .rounded(6.0)
            .opacity(row_alpha)
            .bg(if is_hot { p.hover } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(tick_el)
            .child(
                kui_ui::text_el(ui, task.label)
                    .flex_1()
                    .min_w_0()
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(if task.done { p.muted } else { p.ink })
                    .truncate(),
            );

        if press_dy > 0.0 {
            row_el = row_el.relative().top(press_dy);
        }

        // Keep trailing assignee avatar mounted at all times so hover reveal causes zero text width jump.
        if task.has_assignee {
            let av_wrap = kui_ui::div(ui)
                .flex_none()
                .opacity(avatar_reveal)
                .relative()
                .left(4.0 * (1.0 - avatar_reveal))
                .child(kui::pro_person_avatar(ui, task.assignee, 18.0, false, kui::ProPresence.Hidden));
            row_el = row_el.child(av_wrap);
        }

        tasks_col = tasks_col.child(row_el);
        t_idx += 1;
    }

    tasks_col
}

fn count_member_tasks(task_slice: const ProjectSubtask[:], who: const u8[:]) -> i64, i64 {
    var m_done: i64 = 0;
    var m_total: i64 = 0;
    var idx: i64 = 0;
    while idx < task_slice.len {
        if task_slice[idx].has_assignee && bytes_eq(task_slice[idx].assignee, who) {
            m_total += 1;
            if task_slice[idx].done { m_done += 1; }
        }
        idx += 1;
    }
    return m_done, m_total;
}

// --- Pre-Render Pointer & Keyboard Interaction Pass ---

fn handle_interactions(
    pc: ProjectCard&,
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    zh: bool,
) {
    let shell_id = card_eid(base);
    let head_id = head_eid(base);
    let ring_id = ring_eid(base);
    let st_pill_id = status_pill_eid(base);
    let open_cta_id = open_action_eid(base);

    // 1. Card-level hover detection (ancestor bounds so hovering inner controls keeps card hovered).
    let cb = ui.bounds_of(shell_id);
    let pointer_in_card = ui.is_hovered(shell_id)
        || (cb.size.width > 1.0 && cb.size.height > 1.0 && cb.contains(ui.mouse_pos));
    if !pointer_in_card {
        pc.hover_suppressed = false;
    }
    let prev_open = pc.is_open();
    let next_hovered_card = pointer_in_card && !pc.hover_suppressed;
    if pc.hovered_card != next_hovered_card {
        pc.hovered_card = next_hovered_card;
        if !next_hovered_card {
            pc.hovered_task_idx = -1;
            pc.has_hovered_member = false;
            pc.hovered_member.resize(0);
        }
        let now_open = pc.is_open();
        if prev_open != now_open {
            push_event(pc, ProjectCardEvent.OpenChanged { open: now_open });
        }
    }

    // 2. Click & keyboard Return/Space activation (inner targets before head-toggle).
    var inner_handled = false;

    if ui.was_clicked(ring_id) {
        inner_handled = true;
        if ui.key_press_eid != ring_id {
            let rb = ui.bounds_of(ring_id);
            if rb.size.width > 4.0 {
                let dx = ui.mouse_pos.x - (rb.origin.x + rb.size.width * 0.5);
                let dy = ui.mouse_pos.y - (rb.origin.y + rb.size.height * 0.5);
                let seg = hit_test_ring_segment(dx, dy, pc.task_items.len);
                if seg >= 0 {
                    pc.toggle_task(seg);
                } else {
                    pc.toggle_open();
                }
            } else {
                pc.toggle_open();
            }
        } else {
            pc.toggle_open();
        }
    }

    if ui.was_clicked(st_pill_id) {
        inner_handled = true;
        pc.pinned_open = true;
        pc.status_picker_open = !pc.status_picker_open;
    }

    var mi: i64 = 0;
    while mi < pc.member_items.len {
        let meid = member_btn_eid(base, mi);
        if ui.was_clicked(meid) {
            inner_handled = true;
            pc.pinned_open = true;
            let chosen = pc.member_items[mi].name;
            pc.toggle_member_pin(chosen);
        }
        mi += 1;
    }

    var oi: i64 = 0;
    while oi < 4 {
        let opt = PROJECT_STATUS_ALL[oi];
        let oeid = status_opt_eid(base, opt);
        if ui.was_clicked(oeid) {
            inner_handled = true;
            pc.set_status(opt);
        }
        oi += 1;
    }

    var ti: i64 = 0;
    while ti < pc.task_items.len {
        let teid = subtask_row_eid(base, pc.task_items[ti].id);
        if ui.was_clicked(teid) {
            inner_handled = true;
            pc.toggle_task(ti);
        }
        ti += 1;
    }

    if ui.was_clicked(open_cta_id) {
        inner_handled = true;
        push_event(pc, ProjectCardEvent.ActionClicked);
        if zh {
            show_toast(pc, str("已打开 ", title_str));
        } else {
            show_toast(pc, str("Opened ", title_str));
        }
    }

    if !inner_handled && ui.was_clicked(head_id) {
        pc.toggle_open();
    }

    // 3. Escape key cascade: close status picker -> clear pinned member -> fold card.
    if ui.key_pressed_named("Escape") {
        if pc.status_picker_open {
            pc.status_picker_open = false;
        } else if pc.has_pinned_member {
            pc.has_pinned_member = false;
            pc.pinned_member.resize(0);
            push_event(pc, ProjectCardEvent.AssigneeFilterChanged {
                has_member: false,
                member: [],
            });
        } else if pc.is_open() {
            pc.pinned_open = false;
            pc.hovered_card = false;
            if pointer_in_card {
                pc.hover_suppressed = true;
            }
            push_event(pc, ProjectCardEvent.OpenChanged { open: false });
        }
    }

    // 4. Inner hover cross-links (subtask rows <-> ring segments <-> teammate avatars).
    var h_task: i64 = -1;
    if pc.is_open() {
        var r_idx: i64 = 0;
        while r_idx < pc.task_items.len {
            let teid = subtask_row_eid(base, pc.task_items[r_idx].id);
            if ui.is_hovered(teid) {
                h_task = r_idx;
            }
            r_idx += 1;
        }
    }
    if h_task < 0 && ui.is_hovered(ring_id) {
        let rb = ui.bounds_of(ring_id);
        if rb.size.width > 4.0 {
            let dx = ui.mouse_pos.x - (rb.origin.x + rb.size.width * 0.5);
            let dy = ui.mouse_pos.y - (rb.origin.y + rb.size.height * 0.5);
            h_task = hit_test_ring_segment(dx, dy, pc.task_items.len);
        }
    }
    pc.hovered_task_idx = h_task;

    pc.has_hovered_member = false;
    pc.hovered_member.resize(0);
    var hm_idx: i64 = 0;
    while hm_idx < pc.member_items.len {
        let meid = member_btn_eid(base, hm_idx);
        if ui.is_hovered(meid) {
            pc.has_hovered_member = true;
            pc.hovered_member = pc.member_items[hm_idx].name;
        }
        hm_idx += 1;
    }
}

// --- Main Render Entry Point ---

fn render(pc: ProjectCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    sync_language_defaults(pc, ui);
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(pc.id_str());

    // Measure card width for responsive narrow breakpoint (`narrow < 290.0`).
    let card_bw = ui.bounds_of(card_eid(base)).size.width;
    let root_bw = ui.bounds_of(base).size.width;
    let vp_changed = pc.last_vp_w > 1.0 && abs(pc.last_vp_w - ui.viewport_w) > 1.0;
    pc.last_vp_w = ui.viewport_w;
    let measured: f32 = if card_bw > 10.0 && !vp_changed {
        card_bw
    } else if root_bw > 10.0 && !vp_changed {
        min(332.0, root_bw)
    } else if ui.viewport_w > 10.0 {
        min(332.0, ui.viewport_w)
    } else {
        pc.measured_width
    };
    pc.measured_width = measured;
    let narrow = measured < 290.0;

    if pc.loading {
        return build_loading_card(ui, base, pc.started_at, p, rm);
    }

    if pc.empty {
        return build_empty_card(ui, base, p);
    }

    let title_str: const u8[:] = if pc.has_custom_title {
        pc.title_buf
    } else {
        kui::tr(ui, "Onboarding flow", "新用户引导改版")
    };
    let due_raw: const u8[:] = if pc.has_custom_due {
        pc.due_buf
    } else {
        kui::tr(ui, "Oct 24", "10 月 24 日")
    };

    // Process pointer & keyboard interactions before painting so updates land on the same frame.
    handle_interactions(pc, ui, base, title_str, zh);

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.10)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.06)
    };
    let ring_track = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.11)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.09)
    };
    let ring_hot_track = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.28)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.22)
    };
    let accent_col = if pc.status_val == ProjectStatus.Completed {
        p.green
    } else if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgb(0x0060e2).opacity(216.0 / 255.0)
    };

    let due_display: u8[..64] = if narrow {
        buf64(due_raw)
    } else if zh {
        buf64(str("截止 ", due_raw))
    } else {
        buf64(str("Due ", due_raw))
    };

    let open = pc.is_open();
    let done_count, total_count = pc.progress_counts();
    let active_flt_slice, has_active_filter = pc.active_member_filter();
    let active_filter = buf48(active_flt_slice);

    var has_hovered_assignee = false;
    var hovered_assignee: u8[..48] = [];
    if pc.hovered_task_idx >= 0 && pc.hovered_task_idx < pc.task_items.len {
        if pc.task_items[pc.hovered_task_idx].has_assignee {
            has_hovered_assignee = true;
            hovered_assignee = pc.task_items[pc.hovered_task_idx].assignee;
        }
    }

    // Segmented progress ring + rolling completion counter
    let ring_canvas = build_segmented_ring(
        ui,
        base,
        pc.task_items,
        pc.hovered_task_idx,
        has_active_filter,
        active_filter,
        ring_track,
        ring_hot_track,
        accent_col,
    );
    let shown_done, done_dy = kui::pro_rolling_value(ui, done_num_eid(base), done_count);
    let shown_int: i64 = floor(shown_done + 0.5) as i64;
    let ring_widget = kui_ui::div(ui)
        .id_u64(ring_eid(base))
        .size(32.0)
        .flex_none()
        .relative()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::div(ui).absolute().inset_0().child(ring_canvas))
        .child(
            kui_ui::div(ui)
                .relative()
                .top(done_dy)
                .flex_none()
                .child(
                    kui_ui::text_el(ui, str(shown_int))
                        .text_size(12.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(p.strong),
                ),
        );

    // Status pill in header with pro_swap_label
    let st_fg, st_bg = status_colors(pc.status_val, p);
    let st_lbl = pc.status_val.label(ui);
    var status_pill = kui_ui::div(ui)
        .id_u64(status_pill_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(st_lbl)
        .expanded(pc.status_picker_open)
        .tab_index(0)
        .h(20.0)
        .pl(5.0)
        .pr(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(st_bg)
        .flex_row()
        .items_center()
        .gap(4.5)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::svg_el(ui, ICON_HALF_CIRCLE, 12.0, 12.0, st_fg))
        .child(kui::pro_swap_label(ui, status_pill_lbl_eid(base), st_lbl, 12.0, st_fg, true));
    if pc.status_picker_open {
        status_pill = status_pill.border_1().border_color(st_fg.opacity(0.38));
    }

    // Overlapping teammate avatars
    let people_row = build_people_row(
        ui,
        base,
        pc.member_items,
        pc.has_pinned_member,
        pc.pinned_member,
        has_active_filter,
        active_filter,
        has_hovered_assignee,
        hovered_assignee,
        narrow,
        card_bg,
        accent_col,
        p,
        rm,
    );

    // Two-line header
    let header_aria = str(
        title_str, ": ", done_count, " of ", total_count, " done, ", st_lbl, ", ", due_display
    );
    let head = kui_ui::div(ui)
        .id_u64(head_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(header_aria)
        .expanded(open)
        .tab_index(0)
        .p(if narrow { 10.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .gap(if narrow { 8.0 } else { 10.0 })
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(ring_widget)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(13.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(
                    kui_ui::div(ui)
                        .h(20.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .min_w_0()
                        .child(status_pill)
                        .child(
                            kui_ui::text_el(ui, due_display)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                                .truncate(),
                        ),
                ),
        )
        .child(people_row);

    // Card shell
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(332.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(head);

    // Unfolding body via measured-height `pro_fold`
    let body_amt = kui::pro_phase(ui, body_fold_phase_eid(base), open, 0.24, 0.24);
    let status_amt = kui::pro_phase(ui, status_fold_phase_eid(base), pc.status_picker_open, 0.24, 0.24);

    if open || body_amt > 0.002 {
        var body_content = kui_ui::div(ui).w_full().flex_col();

        // Inline status picker fold with gliding `pro_pill_indicator`
        if pc.status_picker_open || status_amt > 0.002 {
            let status_strip = build_status_strip(ui, base, pc.status_val, PROJECT_STATUS_ALL, p);
            let status_fold = kui::pro_fold(ui, status_fold_box_eid(base), status_amt, 38.0, status_strip);
            body_content = body_content.child(status_fold);
        }

        // Subtask checklist + keyed spring progress bar
        let bar_ratio: f32 = if total_count == 0 {
            0.0
        } else {
            (done_count as f32) / total_count
        };
        let tasks_col = build_tasks_col(
            ui,
            base,
            pc.task_items,
            bar_ratio,
            pc.hovered_task_idx,
            has_active_filter,
            active_filter,
            ring_track,
            accent_col,
            p,
            rm,
        );

        // Dynamic footer caption linked to hover / filter / remaining subtasks
        var footer_cap: u8[..96] = [];
        if pc.hovered_task_idx >= 0 && pc.hovered_task_idx < pc.task_items.len {
            let ht = pc.task_items[pc.hovered_task_idx];
            if ht.has_assignee {
                if zh {
                    footer_cap = buf96(str("负责人：", ht.assignee));
                } else {
                    footer_cap = buf96(str("Assigned to ", ht.assignee));
                }
            } else {
                footer_cap = ht.label;
            }
        } else if has_active_filter {
            let m_done, m_total = count_member_tasks(pc.task_items, active_filter);
            if zh {
                footer_cap = buf96(str(active_filter, " · 已完成 ", m_done, " / ", m_total));
            } else {
                footer_cap = buf96(str(active_filter, " · ", m_done, " of ", m_total, " done"));
            }
        } else {
            let remaining = max(0, total_count - done_count);
            if remaining == 0 {
                footer_cap = buf96(kui::tr(ui, "All done", "已全部完成"));
            } else if zh {
                footer_cap = buf96(str("剩余 ", remaining, " 项"));
            } else {
                footer_cap = buf96(str(remaining, " left"));
            }
        }

        let open_cta: const u8[:] = if pc.has_custom_action_label {
            pc.action_label_buf
        } else {
            kui::tr(ui, "Open", "打开")
        };
        let hover_primary = kui::pro_mix_color(p.primary, p.on_primary, 0.10);

        let open_btn = build_tactile_btn(
            ui,
            open_action_eid(base),
            open_cta,
            6.0,
            p.primary,
            hover_primary,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .h(28.0)
                .pl(10.0)
                .pr(7.0)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, open_cta)
                        .text_size(13.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(p.on_primary),
                )
                .child(kui_ui::svg_el(ui, ICON_ARROW_RIGHT_SM, 12.0, 12.0, p.on_primary)),
            p,
            rm,
        );

        let footer_tray = kui_ui::div(ui)
            .h(44.0)
            .pl(12.0)
            .pr(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .child(kui::pro_swap_label(ui, tray_cap_eid(base), footer_cap, 12.0, p.muted, false)),
            )
            .child(open_btn);

        body_content = body_content.child(tasks_col).child(footer_tray);

        let est_body_h = (pc.task_items.len as f32) * 33.0 + 66.0;
        let unfold_body = kui::pro_fold(ui, body_fold_box_eid(base), body_amt, est_body_h, body_content);
        card = card.child(unfold_body);
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card);

    if pc.toast_msg.len > 0 && pc.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), pc.toast_timer, pc.toast_msg).overlay());
    }

    root
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo + with_default_open(true)) ---

var previews: ProjectCard[16] = [ProjectCard {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("project-card"); }
    buf48(str("project-card-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let pc .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        pc = new(sid).with_default_open(true);
    }
    pc.render(ui)
}
