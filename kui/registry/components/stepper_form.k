// StepperForm — Multi-step onboarding and setup wizard card with animated step checks,
// directional horizontal transitions (`pro_step_transition`), measured height morphing (`Slide`),
// inline validation (`pro_fold` + damped-sine error shake), real `kui::input_line` editors,
// multi-email invite chips, gliding plan cards (`pro_pill_indicator`), jump-back `Edit` review rows,
// and a celebratory completion screen with real clipboard copy + `Reset`.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/stepper_form.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_stepper_form;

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
import primitives.clipboard;
import primitives.editor;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_STEPS: i64 = 8;
const MAX_PLANS: i64 = 12;
const MAX_INVITES: i64 = 16;
const MAX_EVENTS: i64 = 16;

const SHAKE_NONE: i64 = -1;
const SHAKE_NAME: i64 = 0;
const SHAKE_SLUG: i64 = 1;
const SHAKE_INVITE: i64 = 2;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:stepper_form:slot0",  "demo:stepper_form:slot1",
    "demo:stepper_form:slot2",  "demo:stepper_form:slot3",
    "demo:stepper_form:slot4",  "demo:stepper_form:slot5",
    "demo:stepper_form:slot6",  "demo:stepper_form:slot7",
    "demo:stepper_form:slot8",  "demo:stepper_form:slot9",
    "demo:stepper_form:slot10", "demo:stepper_form:slot11",
    "demo:stepper_form:slot12", "demo:stepper_form:slot13",
    "demo:stepper_form:slot14", "demo:stepper_form:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card") }
fn narrow_header_eid(base: u64) -> u64 { eid_key(base, "narrow-hdr") }
fn step_strip_eid(base: u64) -> u64 { eid_key(base, "step-strip") }
fn step_chk_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("step-chk-", idx)) }
fn step_bar_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("sbar-fill-", idx)) }
fn step_jump_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("step-jump-", idx)) }
fn done_hero_chk_eid(base: u64) -> u64 { eid_key(base, "done-hero-chk") }
fn copy_url_eid(base: u64) -> u64 { eid_key(base, "copy-ws-url") }
fn copy_chk_eid(base: u64) -> u64 { eid_key(base, "copy-ws-chk") }
fn copy_lbl_eid(base: u64) -> u64 { eid_key(base, "copy-ws-lbl") }
fn reset_eid(base: u64) -> u64 { eid_key(base, "reset-wizard") }
fn empty_restore_eid(base: u64) -> u64 { eid_key(base, "empty-restore") }
fn name_box_eid(base: u64) -> u64 { eid_key(base, "name-box") }
fn slug_box_eid(base: u64) -> u64 { eid_key(base, "slug-box") }
fn invite_box_eid(base: u64) -> u64 { eid_key(base, "invite-box") }
fn name_ed_eid(base: u64) -> u64 { eid_key(base, "ws-name-ed") }
fn slug_ed_eid(base: u64) -> u64 { eid_key(base, "ws-slug-ed") }
fn invite_ed_eid(base: u64) -> u64 { eid_key(base, "ws-invite-ed") }
fn name_err_phase_eid(base: u64) -> u64 { eid_key(base, "name-err-phase") }
fn name_err_fold_eid(base: u64) -> u64 { eid_key(base, "name-err-fold") }
fn slug_err_phase_eid(base: u64) -> u64 { eid_key(base, "slug-err-phase") }
fn slug_err_fold_eid(base: u64) -> u64 { eid_key(base, "slug-err-fold") }
fn inv_err_phase_eid(base: u64) -> u64 { eid_key(base, "inv-err-phase") }
fn inv_err_fold_eid(base: u64) -> u64 { eid_key(base, "inv-err-fold") }
fn rm_inv_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("rm-inv-", idx)) }
fn plan_surface_eid(base: u64) -> u64 { eid_key(base, "plan-ring") }
fn plan_card_eid(base: u64, plan_id: const u8[:]) -> u64 { eid_key(base, str("plan-card-", plan_id)) }
fn rev_edit_eid(base: u64, row_idx: i64) -> u64 { eid_key(base, str("rev-edit-", row_idx)) }
fn pane_stx_eid(base: u64) -> u64 { eid_key(base, "pane-stx") }
fn pane_measure_eid(base: u64) -> u64 { eid_key(base, "pane-measure") }
fn viewport_eid(base: u64) -> u64 { eid_key(base, "pane-viewport") }
fn foot_back_eid(base: u64) -> u64 { eid_key(base, "foot-back") }
fn foot_next_eid(base: u64) -> u64 { eid_key(base, "foot-next") }
fn foot_next_lbl_eid(base: u64) -> u64 { eid_key(base, "foot-next-lbl") }
fn foot_fold_phase_eid(base: u64) -> u64 { eid_key(base, "foot-fold-phase") }
fn foot_fold_eid(base: u64) -> u64 { eid_key(base, "foot-fold") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "toast") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn is_trimmed_nonempty(src: const u8[:]) -> bool {
    trim_ws(src).len > 0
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

fn lower_trim_buf96(src: const u8[:]) -> u8[..96] {
    let trimmed = trim_ws(src);
    var out: u8[..96] = [];
    let n = utf8_clip(trimmed, 96);
    var idx: i64 = 0;
    while idx < n {
        var b = trimmed[idx];
        if b >= 'A' && b <= 'Z' { b += 32; }
        out.push(b);
        idx += 1;
    }
    out
}

// --- Public Data Models ---

// Selectable plan option displayed on the plan step of `StepperForm`.
struct StepperPlanOption {
    id: u8[..32] = [],
    title: u8[..48] = [],
    title_zh: u8[..48] = [],
    price: u8[..32] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
    has_badge: bool = false,
    badge: u8[..24] = [],
}

// Construct a new `StepperPlanOption` (matches `StepperPlanOption::new`).
fn plan_option_new(
    id: const u8[:],
    title: const u8[:],
    price: const u8[:],
    description: const u8[:],
) -> StepperPlanOption {
    StepperPlanOption {
        id: buf32(id),
        title: buf48(title),
        title_zh: buf48(title),
        price: buf32(price),
        description: buf128(description),
        description_zh: buf128(description),
        has_badge: false,
        badge: [],
    }
}

// 4-arg overload `new(id, title, price, description) -> StepperPlanOption`.
fn new(
    id: const u8[:],
    title: const u8[:],
    price: const u8[:],
    description: const u8[:],
) -> StepperPlanOption {
    plan_option_new(id, title, price, description)
}

// Attach localized Chinese title and description to a `StepperPlanOption`.
fn with_zh(
    opt: StepperPlanOption,
    title_zh: const u8[:],
    description_zh: const u8[:],
) -> StepperPlanOption {
    var out = opt;
    out.title_zh = buf48(title_zh);
    out.description_zh = buf128(description_zh);
    out
}

// Attach an accent badge (such as `"Popular"`) to a `StepperPlanOption`.
fn with_badge(opt: StepperPlanOption, badge: const u8[:]) -> StepperPlanOption {
    var out = opt;
    out.has_badge = badge.len > 0;
    out.badge = buf24(badge);
    out
}

// Shared values collected across all steps of `StepperForm`.
struct StepperValues {
    workspace_name: u8[..96] = [],
    workspace_slug: u8[..96] = [],
    invites: u8[..96][..16] = [],
    plan_id: u8[..32] = [],
}

fn default_values() -> StepperValues {
    var vals = StepperValues {
        workspace_name: buf96("Lumen Studio"),
        workspace_slug: buf96("lumen-studio"),
        invites: [],
        plan_id: buf32("pro"),
    };
    vals.invites.push(buf96("maya@kense.dev"));
    vals
}

fn values_new(
    workspace_name: const u8[:],
    workspace_slug: const u8[:],
    plan_id: const u8[:],
) -> StepperValues {
    StepperValues {
        workspace_name: buf96(workspace_name),
        workspace_slug: buf96(workspace_slug),
        invites: [],
        plan_id: buf32(plan_id),
    }
}

// Metadata for one step in the top progress bar of `StepperForm`.
struct StepperStepMeta {
    id: u8[..32] = [],
    title: u8[..32] = [],
    title_zh: u8[..32] = [],
    heading: u8[..64] = [],
    heading_zh: u8[..64] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
}

fn default_step_metas() -> StepperStepMeta[..8] {
    var out: StepperStepMeta[..8] = [];
    out.push(StepperStepMeta {
        id: buf32("workspace"),
        title: buf32("Workspace"),
        title_zh: buf32("工作区"),
        heading: buf64("Name your workspace"),
        heading_zh: buf64("命名你的工作区"),
        description: buf128("This is where your team's projects live."),
        description_zh: buf128("团队的所有项目与组件都将汇聚于此。"),
    });
    out.push(StepperStepMeta {
        id: buf32("team"),
        title: buf32("Team"),
        title_zh: buf32("团队"),
        heading: buf64("Invite teammates"),
        heading_zh: buf64("邀请团队成员"),
        description: buf128("Collaborate in real time — you can always invite more people later."),
        description_zh: buf128("输入邮箱添加协作成员，也可以稍后再邀请。"),
    });
    out.push(StepperStepMeta {
        id: buf32("plan"),
        title: buf32("Plan"),
        title_zh: buf32("方案"),
        heading: buf64("Select a plan"),
        heading_zh: buf64("选择订阅方案"),
        description: buf128("Start free or unlock unlimited workspaces and SSO."),
        description_zh: buf128("按需选择方案，随时可在计费设置中变更。"),
    });
    out.push(StepperStepMeta {
        id: buf32("review"),
        title: buf32("Review"),
        title_zh: buf32("确认"),
        heading: buf64("Review setup"),
        heading_zh: buf64("核对创建信息"),
        description: buf128("Confirm your workspace configuration before launching."),
        description_zh: buf128("确认无误后点击创建即可立即启用工作区。"),
    });
    out
}

fn default_plan_options() -> StepperPlanOption[..12] {
    var out: StepperPlanOption[..12] = [];
    out.push(
        plan_option_new(
            "starter",
            "Starter",
            "$0 / mo",
            "Up to 3 members and 5 active projects.",
        ).with_zh("基础版", "最多支持 3 位成员与 5 个活跃项目。")
    );
    out.push(
        plan_option_new(
            "pro",
            "Pro",
            "$29 / mo",
            "Unlimited projects, SSO, and priority builds.",
        ).with_zh("专业版", "无限项目、单点登录与高优构建队列。")
         .with_badge("Popular")
    );
    out.push(
        plan_option_new(
            "enterprise",
            "Scale",
            "$99 / mo",
            "Audit logs, dedicated region, and custom SLA.",
        ).with_zh("企业版", "完整审计日志、专属区域与定制 SLA。")
    );
    out
}

// --- Public Validation & Slugify Functions ---

// Convert a workspace name into a clean lowercase URL slug (`"Lumen Studio!" -> "lumen-studio"`).
fn slugify_workspace(input: const u8[:]) -> u8[..96] {
    let trimmed = trim_ws(input);
    var out: u8[..96] = [];
    var prev_dash = false;
    var idx: i64 = 0;
    while idx < trimmed.len {
        let ch = trimmed[idx];
        if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') {
            if out.len < 96 { out.push(ch); }
            prev_dash = false;
        } else if ch >= 'A' && ch <= 'Z' {
            if out.len < 96 { out.push(ch + 32); }
            prev_dash = false;
        } else if (is_ascii_ws(ch) || ch == '-' || ch == '_') && out.len > 0 && !prev_dash {
            if out.len < 96 { out.push('-'); }
            prev_dash = true;
        }
        idx += 1;
    }
    while out.len > 0 && out[out.len - 1] == '-' {
        out.resize(out.len - 1);
    }
    out
}

// Return whether `slug` is a valid lowercase workspace URL slug (min 2 chars, no leading/trailing/double hyphens).
fn is_valid_slug(slug: const u8[:]) -> bool {
    let trimmed = trim_ws(slug);
    if trimmed.len < 2 { return false; }
    if trimmed[0] == '-' || trimmed[trimmed.len - 1] == '-' { return false; }
    var prev_dash = false;
    var idx: i64 = 0;
    while idx < trimmed.len {
        let ch = trimmed[idx];
        if ch == '-' {
            if prev_dash { return false; }
            prev_dash = true;
        } else if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') {
            prev_dash = false;
        } else {
            return false;
        }
        idx += 1;
    }
    true
}

// Return whether `raw` is a valid email address (`local@domain.tld`, no inner spaces).
fn is_valid_email(raw: const u8[:]) -> bool {
    let trimmed = trim_ws(raw);
    var at_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < trimmed.len {
        let ch = trimmed[idx];
        if is_ascii_ws(ch) { return false; }
        if ch == '@' {
            if at_idx >= 0 { return false; }
            at_idx = idx;
        }
        idx += 1;
    }
    if at_idx <= 0 || at_idx + 1 >= trimmed.len { return false; }
    if trimmed[at_idx + 1] == '.' || trimmed[trimmed.len - 1] == '.' { return false; }
    var has_dot = false;
    var di = at_idx + 1;
    while di < trimmed.len {
        if trimmed[di] == '.' { has_dot = true; }
        di += 1;
    }
    has_dot
}

// --- Typed Events ---

enum StepperFormEvent {
    StepChanged { step: i64 },
    PlanSelected { plan_id: u8[..32] },
    InviteAdded { email: u8[..96] },
    InviteRemoved { email: u8[..96] },
    ValuesChanged { values: StepperValues },
    Submitted { values: StepperValues },
    Reset,
    Copied { url: u8[..128] },
}

// --- Main StepperForm State Struct ---

struct StepperForm {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    step_metas: StepperStepMeta[..8] = [],
    plan_items: StepperPlanOption[..12] = [],
    vals: StepperValues = StepperValues {},
    initial_vals: StepperValues = StepperValues {},
    cur_step: i64 = 0,
    completed_flag: bool = false,
    copied_url_at: f64 = -10.0,
    slug_manually_edited: bool = false,
    submit_label: u8[..48] = [],
    submit_label_zh: u8[..48] = [],
    name_error: u8[..96] = [],
    name_error_display: u8[..96] = [],
    slug_error: u8[..96] = [],
    slug_error_display: u8[..96] = [],
    invite_error: u8[..96] = [],
    invite_error_display: u8[..96] = [],
    shake_field: i64 = -1,
    shake_at: f64 = -10.0,
    name_editor: kui::Editor = kui::Editor { .. },
    slug_editor: kui::Editor = kui::Editor { .. },
    invite_editor: kui::Editor = kui::Editor { .. },
    pane_height: f32 = 236.0,
    height_slide: kui_ui::Slide = kui_ui::Slide {},
    last_height_target: f32 = 236.0,
    height_initialized: bool = false,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 480.0,
    last_vp_w: f32 = 0.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: StepperFormEvent[..16] = [],
}

// --- Internal Helpers ---

fn id_str(sf: const StepperForm&) -> const u8[:] {
    if sf.id_buf.len > 0 { return sf.id_buf; }
    "stepper-form"
}

fn emit(sf: StepperForm&, ev: StepperFormEvent) {
    if sf.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < sf.event_log.len {
            sf.event_log[idx - 1] = sf.event_log[idx];
            idx += 1;
        }
        sf.event_log.resize(sf.event_log.len - 1);
    }
    sf.event_log.push(ev);
}

fn events(sf: const StepperForm&) -> const StepperFormEvent[:] {
    sf.event_log
}

fn take_events(sf: StepperForm&) -> StepperFormEvent[..16] {
    let out = sf.event_log;
    sf.event_log.resize(0);
    out
}

fn clear_events(sf: StepperForm&) {
    sf.event_log.resize(0);
}

fn show_toast(sf: StepperForm&, msg: const u8[:]) {
    sf.toast_msg = buf96(msg);
    sf.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn sync_editor_ids(sf: StepperForm&) {
    let base = kui_ui::eid_hash(sf.id_str());
    let nid = name_ed_eid(base);
    let sid = slug_ed_eid(base);
    let iid = invite_ed_eid(base);
    if sf.name_editor.id != nid {
        sf.name_editor.id = nid;
        sf.name_editor.mode = kui::InputMode.Single;
        sf.name_editor.placeholder = "Lumen Studio";
    }
    if sf.slug_editor.id != sid {
        sf.slug_editor.id = sid;
        sf.slug_editor.mode = kui::InputMode.Single;
        sf.slug_editor.placeholder = "lumen-studio";
    }
    if sf.invite_editor.id != iid {
        sf.invite_editor.id = iid;
        sf.invite_editor.mode = kui::InputMode.Single;
        sf.invite_editor.placeholder = "teammate@kense.dev";
    }
}

fn find_plan_index(plans: const StepperPlanOption[:], plan_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < plans.len {
        if bytes_eq(plans[idx].id, plan_id) { return idx; }
        idx += 1;
    }
    -1
}

fn has_invite_email(invites: const u8[..96][:], email: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < invites.len {
        if bytes_eq(invites[idx], email) { return true; }
        idx += 1;
    }
    false
}

fn init_stepper_form(sf: StepperForm&, id: const u8[:]) {
    let defaults = default_values();
    let base = kui_ui::eid_hash(id);
    sf.initialized = true;
    sf.id_buf = buf64(id);
    sf.step_metas = default_step_metas();
    sf.plan_items = default_plan_options();
    sf.vals = defaults;
    sf.initial_vals = defaults;
    sf.cur_step = 0;
    sf.completed_flag = false;
    sf.copied_url_at = -10.0;
    sf.slug_manually_edited = false;
    sf.submit_label = buf48("Create workspace");
    sf.submit_label_zh = buf48("创建工作区");
    sf.name_error.resize(0);
    sf.name_error_display.resize(0);
    sf.slug_error.resize(0);
    sf.slug_error_display.resize(0);
    sf.invite_error.resize(0);
    sf.invite_error_display.resize(0);
    sf.shake_field = SHAKE_NONE;
    sf.shake_at = -10.0;
    sf.name_editor = kui::Editor {
        id: name_ed_eid(base),
        mode: kui::InputMode.Single,
        placeholder: "Lumen Studio",
        ..
    };
    sf.name_editor.set_text(sf.vals.workspace_name);
    sf.slug_editor = kui::Editor {
        id: slug_ed_eid(base),
        mode: kui::InputMode.Single,
        placeholder: "lumen-studio",
        ..
    };
    sf.slug_editor.set_text(sf.vals.workspace_slug);
    sf.invite_editor = kui::Editor {
        id: invite_ed_eid(base),
        mode: kui::InputMode.Single,
        placeholder: "teammate@kense.dev",
        ..
    };
    sf.invite_editor.set_text("");
    sf.pane_height = 236.0;
    sf.height_slide = kui_ui::slide_new(236.0);
    sf.last_height_target = 236.0;
    sf.height_initialized = false;
    sf.loading = false;
    sf.empty = false;
    sf.measured_width = 480.0;
    sf.last_vp_w = 0.0;
    sf.toast_msg.resize(0);
    sf.toast_timer = kui::ProToastTimer {};
    sf.event_log.resize(0);
}

// --- Constructors & Fluent Builders ---

// Construct a 4-step `StepperForm` (`Workspace`, `Team`, `Plan`, `Review`).
fn new(id: const u8[:]) -> StepperForm {
    var sf = StepperForm {};
    init_stepper_form(sf, id);
    sf
}

// Override initial `StepperValues` (saved as `initial_vals` snapshot for `reset()`).
fn with_values(sf: StepperForm, vals: StepperValues) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    out.initial_vals = vals;
    out.vals = vals;
    out.name_editor.set_text(out.vals.workspace_name);
    out.slug_editor.set_text(out.vals.workspace_slug);
    out.invite_editor.set_text("");
    out
}

// Set the starting step index (`0..=steps.len-1`).
fn with_initial_step(sf: StepperForm, step_idx: i64) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    let max_idx = max(0, out.step_metas.len - 1);
    out.cur_step = min(max(0, step_idx), max_idx);
    out
}

// Customize the final step submit button label (default `"Create workspace"`).
fn with_submit_label(sf: StepperForm, label: const u8[:]) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    out.submit_label = buf48(label);
    out.submit_label_zh = buf48(label);
    out
}

// Customize selectable plans on the `Plan` step.
fn with_plans(sf: StepperForm, plans: const StepperPlanOption[:]) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    out.plan_items.resize(0);
    let lim = min(plans.len, MAX_PLANS);
    var idx: i64 = 0;
    while idx < lim {
        out.plan_items.push(plans[idx]);
        idx += 1;
    }
    out
}

// Toggle skeleton loading preview state.
fn with_loading(sf: StepperForm, loading: bool) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    out.loading = loading;
    out
}

// Toggle forced empty state.
fn with_empty(sf: StepperForm, empty: bool) -> StepperForm {
    var out = sf;
    if !out.initialized { init_stepper_form(out, "stepper-form"); }
    out.empty = empty;
    out
}

// --- Public Getters & Domain Methods ---

// Return current zero-based step index.
fn step(sf: const StepperForm&) -> i64 {
    sf.cur_step
}

// Return whether the wizard has been completed.
fn is_completed(sf: const StepperForm&) -> bool {
    sf.completed_flag
}

// Return current `StepperValues`.
fn values(sf: const StepperForm&) -> const StepperValues& {
    sf.vals
}

// Return configured plans slice.
fn plans(sf: const StepperForm&) -> const StepperPlanOption[:] {
    sf.plan_items
}

// Return whether the current step passes validation without side effects.
fn is_current_step_valid(sf: const StepperForm&) -> bool {
    if sf.cur_step == 0 {
        return is_trimmed_nonempty(sf.vals.workspace_name) && is_valid_slug(sf.vals.workspace_slug);
    }
    if sf.cur_step == 2 {
        return find_plan_index(sf.plan_items, sf.vals.plan_id) >= 0;
    }
    true
}

// Programmatically update workspace name (and auto-slugify unless slug was manually edited).
fn set_workspace_name(sf: StepperForm&, name: const u8[:]) {
    let next_name = buf96(name);
    sf.vals.workspace_name = next_name;
    if is_trimmed_nonempty(next_name) {
        sf.name_error.resize(0);
    }
    if !sf.slug_manually_edited {
        let slug = slugify_workspace(next_name);
        if slug.len > 0 {
            sf.vals.workspace_slug = slug;
            sf.slug_error.resize(0);
            if !bytes_eq(sf.slug_editor.text_value(), slug) {
                sf.slug_editor.set_text(slug);
            }
        }
    }
    if !bytes_eq(sf.name_editor.text_value(), next_name) {
        sf.name_editor.set_text(next_name);
    }
    sf.emit(StepperFormEvent.ValuesChanged { values: sf.vals });
}

// Programmatically update workspace URL slug (marks slug as manually edited).
fn set_workspace_slug(sf: StepperForm&, slug: const u8[:]) {
    let next_slug = buf96(slug);
    sf.slug_manually_edited = true;
    sf.vals.workspace_slug = next_slug;
    if is_valid_slug(next_slug) {
        sf.slug_error.resize(0);
    }
    if !bytes_eq(sf.slug_editor.text_value(), next_slug) {
        sf.slug_editor.set_text(next_slug);
    }
    sf.emit(StepperFormEvent.ValuesChanged { values: sf.vals });
}

// Add one or more comma/semicolon/whitespace-separated email invites on the `Team` step.
fn add_invite(sf: StepperForm&, raw_input: const u8[:]) -> bool {
    var added_any = false;
    var pos: i64 = 0;
    while pos < raw_input.len {
        while pos < raw_input.len && (raw_input[pos] == ',' || raw_input[pos] == ';' || is_ascii_ws(raw_input[pos])) {
            pos += 1;
        }
        if pos >= raw_input.len { break; }
        let start = pos;
        while pos < raw_input.len && raw_input[pos] != ',' && raw_input[pos] != ';' && !is_ascii_ws(raw_input[pos]) {
            pos += 1;
        }
        let token = lower_trim_buf96(raw_input[start..pos]);
        if token.len == 0 { continue; }
        if !is_valid_email(token) {
            sf.invite_error = buf96("Enter a valid email like alex@company.com");
            sf.invite_error_display = sf.invite_error;
            sf.shake_field = SHAKE_INVITE;
            sf.shake_at = kui_ui::now_secs();
            return false;
        }
        if !has_invite_email(sf.vals.invites, token) && sf.vals.invites.len < MAX_INVITES {
            sf.vals.invites.push(token);
            sf.emit(StepperFormEvent.InviteAdded { email: token });
            added_any = true;
        }
    }
    if added_any {
        sf.invite_error.resize(0);
        sf.invite_editor.set_text("");
    }
    added_any
}

// Remove an invited email chip by index.
fn remove_invite(sf: StepperForm&, index: i64) -> bool {
    if index < 0 || index >= sf.vals.invites.len { return false; }
    let removed = sf.vals.invites[index];
    var idx = index;
    while idx + 1 < sf.vals.invites.len {
        sf.vals.invites[idx] = sf.vals.invites[idx + 1];
        idx += 1;
    }
    sf.vals.invites.resize(sf.vals.invites.len - 1);
    sf.emit(StepperFormEvent.InviteRemoved { email: removed });
    true
}

// Select a plan by id.
fn select_plan(sf: StepperForm&, plan_id: const u8[:]) -> bool {
    let found_idx = find_plan_index(sf.plan_items, plan_id);
    if found_idx < 0 { return false; }
    let chosen = sf.plan_items[found_idx].id;
    sf.vals.plan_id = chosen;
    sf.emit(StepperFormEvent.PlanSelected { plan_id: chosen });
    true
}

// Jump back to a previously completed step (`target <= cur_step`).
fn go_to_step(sf: StepperForm&, target: i64) -> bool {
    if sf.completed_flag || target < 0 || target >= sf.step_metas.len || target > sf.cur_step {
        return false;
    }
    if target == sf.cur_step { return true; }
    sf.cur_step = target;
    sf.emit(StepperFormEvent.StepChanged { step: sf.cur_step });
    true
}

// Retreat one step (`Back` button).
fn prev_step(sf: StepperForm&) -> bool {
    if sf.completed_flag || sf.cur_step <= 0 { return false; }
    sf.cur_step -= 1;
    sf.emit(StepperFormEvent.StepChanged { step: sf.cur_step });
    true
}

// Core validation + advance/complete returning `(advanced, fail_focus_target)`:
// `fail_focus_target`: `0 = none`, `1 = name_editor`, `2 = slug_editor`, `3 = invite_editor`.
fn next_or_submit_core(sf: StepperForm&) -> bool, i64 {
    if sf.completed_flag { return false, 0; }
    if sf.cur_step == 0 {
        let name_ok = is_trimmed_nonempty(sf.vals.workspace_name);
        let slug_ok = is_valid_slug(sf.vals.workspace_slug);
        if name_ok {
            sf.name_error.resize(0);
        } else {
            sf.name_error = buf96("Give your workspace a name");
            sf.name_error_display = sf.name_error;
        }
        if slug_ok {
            sf.slug_error.resize(0);
        } else {
            sf.slug_error = buf96("Use at least 2 lowercase letters, digits, or single hyphens");
            sf.slug_error_display = sf.slug_error;
        }
        if !name_ok {
            sf.shake_field = SHAKE_NAME;
            sf.shake_at = kui_ui::now_secs();
            return false, 1;
        }
        if !slug_ok {
            sf.shake_field = SHAKE_SLUG;
            sf.shake_at = kui_ui::now_secs();
            return false, 2;
        }
    } else if sf.cur_step == 1 {
        let pending = trim_ws(sf.invite_editor.text_value());
        if pending.len > 0 {
            if !sf.add_invite(pending) {
                if sf.invite_error.len > 0 {
                    return false, 3;
                }
                // All tokens were already present duplicates: clear pending editor and proceed.
                sf.invite_editor.set_text("");
            }
        }
        sf.invite_error.resize(0);
    } else if sf.cur_step == 2 {
        if find_plan_index(sf.plan_items, sf.vals.plan_id) < 0 {
            return false, 0;
        }
    }

    if sf.cur_step + 1 < sf.step_metas.len {
        sf.cur_step += 1;
        sf.emit(StepperFormEvent.StepChanged { step: sf.cur_step });
        return true, 0;
    }
    sf.completed_flag = true;
    sf.emit(StepperFormEvent.Submitted { values: sf.vals });
    return true, 0;
}

// Validate the active step and advance — or complete on the final step (headless API).
fn next_or_submit(sf: StepperForm&) -> bool {
    let ok, _ = next_or_submit_core(sf);
    ok
}

// Validate the active step with `Ui` so failing Step 0/1 validation focuses the failing editor.
fn next_or_submit(sf: StepperForm&, ui: kui_ui::Ui&) -> bool {
    let ok, fail_target = next_or_submit_core(sf);
    if !ok {
        if fail_target == 1 {
            ui.set_focus(sf.name_editor.id, false);
        } else if fail_target == 2 {
            ui.set_focus(sf.slug_editor.id, false);
        } else if fail_target == 3 {
            ui.set_focus(sf.invite_editor.id, false);
        }
    } else if ui.is_focused(sf.name_editor.id) || ui.is_focused(sf.slug_editor.id) || ui.is_focused(sf.invite_editor.id) {
        ui.set_focus(kui_ui::eid_hash(sf.id_str()), false);
    }
    ok
}

// Reset the wizard back to Step 0, restoring the configured `initial_values` snapshot.
fn reset(sf: StepperForm&) {
    sf.completed_flag = false;
    sf.cur_step = 0;
    sf.copied_url_at = -10.0;
    sf.slug_manually_edited = false;
    sf.vals = sf.initial_vals;
    sf.name_error.resize(0);
    sf.slug_error.resize(0);
    sf.invite_error.resize(0);
    sf.shake_field = SHAKE_NONE;
    sf.shake_at = -10.0;
    sf.name_editor.set_text(sf.vals.workspace_name);
    sf.slug_editor.set_text(sf.vals.workspace_slug);
    sf.invite_editor.set_text("");
    sf.emit(StepperFormEvent.Reset);
}

// --- Error Shake Math (Strictly Gated on Reduced Motion) ---

fn field_shake_dx(sf: const StepperForm&, field_id: i64, now: f64, rm: bool) -> f32 {
    if rm { return 0.0; }
    if sf.shake_field != field_id { return 0.0; }
    let age = (now - sf.shake_at) as f32;
    if age < 0.0 || age >= 0.38 { return 0.0; }
    let u = age / 0.38;
    (sin((u * 12.5663706) as f64) as f32) * 3.5 * (1.0 - u)
}

// --- Pre-Render Focus, Click, Editor & Keyboard Processing (Zero 1-Frame Stale Bugs) ---

fn focus_in_stepper(ui: const kui_ui::Ui&, base: u64, sf: const StepperForm&) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return true; }
    if fid == base || fid == card_eid(base) { return true; }
    if fid == foot_back_eid(base) || fid == foot_next_eid(base) { return true; }
    if fid == copy_url_eid(base) || fid == reset_eid(base) { return true; }
    if fid == sf.name_editor.id || fid == sf.slug_editor.id || fid == sf.invite_editor.id { return true; }
    var si: i64 = 0;
    while si < sf.step_metas.len {
        if fid == step_jump_eid(base, si) { return true; }
        si += 1;
    }
    var pi: i64 = 0;
    while pi < sf.plan_items.len {
        if fid == plan_card_eid(base, sf.plan_items[pi].id) { return true; }
        pi += 1;
    }
    var ri: i64 = 0;
    while ri < 3 {
        if fid == rev_edit_eid(base, ri) { return true; }
        ri += 1;
    }
    false
}

fn update_interactions(sf: StepperForm&, ui: kui_ui::Ui&, base: u64) {
    sf.sync_editor_ids();

    if sf.loading { return; }

    if sf.empty || sf.step_metas.len == 0 {
        if ui.was_clicked(empty_restore_eid(base)) {
            sf.empty = false;
            if sf.step_metas.len == 0 {
                sf.step_metas = default_step_metas();
            }
            if sf.plan_items.len == 0 {
                sf.plan_items = default_plan_options();
            }
        }
        return;
    }

    // 1. Completed-state actions (Copy URL & Reset).
    if sf.completed_flag {
        if ui.was_clicked(copy_url_eid(base)) {
            let url = buf128(str("https://kense.app/", sf.vals.workspace_slug));
            let _ = kui::clipboard_write(ui, url);
            sf.copied_url_at = kui_ui::now_secs();
            sf.show_toast(kui::tr(ui, "Workspace URL copied", "工作区链接已复制"));
            sf.emit(StepperFormEvent.Copied { url: url });
        } else if ui.was_clicked(reset_eid(base)) {
            sf.reset();
        }
        return;
    }

    // 2. Active-step inline editors & box-click focus.
    if sf.cur_step == 0 {
        if ui.was_clicked(name_box_eid(base)) || ui.was_clicked(sf.name_editor.id) {
            ui.set_focus(sf.name_editor.id, false);
        } else if ui.was_clicked(slug_box_eid(base)) || ui.was_clicked(sf.slug_editor.id) {
            ui.set_focus(sf.slug_editor.id, false);
        }

        let name_ev = kui::edit_input(sf.name_editor, ui);
        if name_ev == kui::EditEvent.Changed {
            sf.set_workspace_name(sf.name_editor.text_value());
        } else if name_ev == kui::EditEvent.Submitted {
            if !bytes_eq(sf.vals.workspace_name, sf.name_editor.text_value()) {
                sf.set_workspace_name(sf.name_editor.text_value());
            }
            let _ = sf.next_or_submit(ui);
        }

        if !sf.completed_flag && sf.cur_step == 0 {
            let slug_ev = kui::edit_input(sf.slug_editor, ui);
            if slug_ev == kui::EditEvent.Changed {
                sf.set_workspace_slug(sf.slug_editor.text_value());
            } else if slug_ev == kui::EditEvent.Submitted {
                if !bytes_eq(sf.vals.workspace_slug, sf.slug_editor.text_value()) {
                    sf.set_workspace_slug(sf.slug_editor.text_value());
                }
                let _ = sf.next_or_submit(ui);
            }
        }
    } else if sf.cur_step == 1 {
        var rm_idx: i64 = -1;
        var ii: i64 = 0;
        while ii < sf.vals.invites.len {
            if ui.was_clicked(rm_inv_eid(base, ii)) {
                rm_idx = ii;
                break;
            }
            ii += 1;
        }
        if rm_idx >= 0 {
            let _ = sf.remove_invite(rm_idx);
        } else if ui.was_clicked(invite_box_eid(base)) || ui.was_clicked(sf.invite_editor.id) {
            ui.set_focus(sf.invite_editor.id, false);
        }

        let inv_ev = kui::edit_input(sf.invite_editor, ui);
        if inv_ev == kui::EditEvent.Changed {
            sf.invite_error.resize(0);
            let cur = sf.invite_editor.text_value();
            if cur.len > 0 {
                let last_ch = cur[cur.len - 1];
                if last_ch == ',' || last_ch == ' ' || last_ch == ';' {
                    var end_pos = cur.len;
                    while end_pos > 0 && (cur[end_pos - 1] == ',' || cur[end_pos - 1] == ' ' || cur[end_pos - 1] == ';') {
                        end_pos -= 1;
                    }
                    if end_pos > 0 {
                        let _ = sf.add_invite(cur[0..end_pos]);
                    }
                }
            }
        } else if inv_ev == kui::EditEvent.Submitted {
            let cur = trim_ws(sf.invite_editor.text_value());
            if cur.len == 0 {
                let _ = sf.next_or_submit(ui);
            } else {
                let _ = sf.add_invite(cur);
            }
        }
    } else if sf.cur_step == 2 && sf.plan_items.len > 0 {
        var pi: i64 = 0;
        while pi < sf.plan_items.len {
            let pid = sf.plan_items[pi].id;
            if ui.was_clicked(plan_card_eid(base, pid)) {
                let _ = sf.select_plan(pid);
                break;
            }
            pi += 1;
        }
        if focus_in_stepper(ui, base, sf) {
            let cur_pi = find_plan_index(sf.plan_items, sf.vals.plan_id);
            let active_pi = if cur_pi >= 0 { cur_pi } else { 0 };
            let plan_count = sf.plan_items.len;
            if ui.key_pressed_named("Left") {
                let prev = (active_pi + plan_count - 1) % plan_count;
                let _ = sf.select_plan(sf.plan_items[prev].id);
            } else if ui.key_pressed_named("Right") {
                let nxt = (active_pi + 1) % plan_count;
                let _ = sf.select_plan(sf.plan_items[nxt].id);
            }
        }
    } else if sf.cur_step == 3 {
        var ri: i64 = 0;
        while ri < 3 {
            if ui.was_clicked(rev_edit_eid(base, ri)) {
                let _ = sf.go_to_step(ri);
                break;
            }
            ri += 1;
        }
    }

    // 3. Top step strip jump-back clicks (only previously completed steps `idx < cur_step`).
    if !sf.completed_flag {
        var si: i64 = 0;
        while si < sf.cur_step {
            if ui.was_clicked(step_jump_eid(base, si)) {
                let _ = sf.go_to_step(si);
                break;
            }
            si += 1;
        }
    }

    // 4. Footer Back & Continue / Create workspace clicks.
    if !sf.completed_flag {
        if sf.cur_step > 0 && ui.was_clicked(foot_back_eid(base)) {
            let _ = sf.prev_step();
        } else if ui.was_clicked(foot_next_eid(base)) {
            let _ = sf.next_or_submit(ui);
        }
    }
}

// --- Shared Pro Chrome Visual & Tactile Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    flex_grow_item: bool,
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

    var inner = kui_ui::div(ui).relative().top(dy).flex_row().items_center().child(content);
    if flex_grow_item {
        inner = inner.w_full().min_w_0();
    }

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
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
    if flex_grow_item {
        btn = btn.flex_1().min_w_0();
    } else {
        btn = btn.flex_none();
    }
    btn
}

fn build_pro_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let h_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let icon_sz: f32 = if small { 13.0 } else { 14.0 };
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
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bdr_c = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(bg_c, hov_c, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };
    let icon_live = icon_sz * (if rm { 1.0 } else { 1.0 - 0.05 * prs });

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, icon, icon_live, fg_c));
    }
    inner = inner.child(
        kui_ui::text_el(ui, label)
            .text_size(fs)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap()
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(h_px)
        .px_pad(pad_x)
        .flex_none()
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let base_icon = min(16.0, max(12.0, round(side * 0.56)));
    let icon_px = base_icon * (if rm { 1.0 } else { 1.0 - 0.10 * prs });

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, icon_px, fg_c))
}

// --- Extracted Loop-Bearing Slice UI Builders (libtcc -O2 safe) ---

fn build_step_strip(
    ui: kui_ui::Ui&,
    base: u64,
    steps: const StepperStepMeta[:],
    cur_step: i64,
    completed: bool,
    en: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var strip = kui_ui::div(ui)
        .id_u64(step_strip_eid(base))
        .w_full()
        .pt(16.0)
        .px_pad(20.0)
        .flex_row()
        .items_center()
        .gap(8.0);

    var idx: i64 = 0;
    while idx < steps.len {
        let is_done = completed || idx < cur_step;
        let is_current = !completed && idx == cur_step;
        let fill_target: f32 = if is_done || is_current { 1.0 } else { 0.0 };
        let raw_title: const u8[:] = if en { steps[idx].title } else { steps[idx].title_zh };
        let stitle = upper_ascii_buf48(raw_title);

        let mark_el = kui_ui::div(ui)
            .relative()
            .size(16.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_check_draw(
                ui,
                step_chk_eid(base, idx),
                is_done,
                15.0,
                false,
                p.blue,
            ))
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if is_done { 0.0 } else { 1.0 })
                    .child(
                        kui_ui::text_el(ui, str(idx + 1))
                            .text_size(10.0)
                            .font_semibold()
                            .text_color(if is_current { p.blue } else { p.muted })
                    )
            );

        let step_inner = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui::pro_spring_bar_keyed(
                ui,
                step_bar_eid(base, idx),
                fill_target,
                p.blue,
                p.line,
                2.5,
                1.25,
            ))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .min_w_0()
                    .child(mark_el)
                    .child(
                        kui_ui::text_el(ui, stitle)
                            .min_w_0()
                            .truncate()
                            .text_size(10.5)
                            .font_semibold()
                            .text_color(if is_current {
                                p.strong
                            } else if is_done {
                                p.text
                            } else {
                                p.muted
                            })
                            .whitespace_nowrap()
                    )
            );

        let clickable_back = !completed && idx < cur_step;
        if clickable_back {
            let cell = build_tactile(
                ui,
                step_jump_eid(base, idx),
                str("Jump back to ", stitle),
                6.0,
                kgpui::transparent_black(),
                p.hover,
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                false,
                true,
                kui_ui::div(ui).w_full().min_w_0().p(3.0).child(step_inner),
                p,
                rm,
            ).m(-3.0);
            strip = strip.child(cell);
        } else {
            strip = strip.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .child(step_inner)
            );
        }
        idx += 1;
    }
    strip
}

fn build_invite_chips_wrap(
    ui: kui_ui::Ui&,
    base: u64,
    invites: const u8[..96][:],
    invite_editor: const kui::Editor&,
    inv_invalid: bool,
    inv_dx: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var chips_wrap = kui_ui::div(ui)
        .id_u64(invite_box_eid(base))
        .w_full()
        .min_h(38.0)
        .p(5.0)
        .relative()
        .left(inv_dx)
        .rounded(8.0)
        .bg(if inv_invalid { p.red_soft } else { p.card })
        .border_1()
        .border_color(if inv_invalid { p.red.opacity(0.55) } else { p.line_strong })
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);

    var idx: i64 = 0;
    while idx < invites.len {
        let email = invites[idx];
        let rm_btn = build_tactile_icon_btn(
            ui,
            rm_inv_eid(base, idx),
            str("Remove ", email),
            kui::ProIcon.Close,
            18.0,
            p,
            rm,
        );
        chips_wrap = chips_wrap.child(
            kui_ui::div(ui)
                .h(24.0)
                .pl(8.0)
                .pr(4.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, email)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
                .child(rm_btn)
        );
        idx += 1;
    }

    let inv_ed = kui::input_line(
        ui,
        invite_editor,
        "teammate@kense.dev",
        12.5,
        24.0,
        p.ink,
        p.muted,
        p.accent_soft,
    );
    chips_wrap.child(
        kui_ui::div(ui)
            .flex_1()
            .min_w(150.0)
            .h(24.0)
            .px_pad(4.0)
            .flex_row()
            .items_center()
            .child(inv_ed)
    )
}

fn build_plan_choices(
    ui: kui_ui::Ui&,
    base: u64,
    plans: const StepperPlanOption[:],
    selected_plan_id: const u8[:],
    narrow: bool,
    en: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let surf_id = plan_surface_eid(base);
    var choices = kui_ui::div(ui)
        .id_u64(surf_id)
        .w_full()
        .relative()
        .gap(8.0);
    if narrow {
        choices = choices.flex_col();
    } else {
        choices = choices.flex_row();
    }

    let sel_idx = find_plan_index(plans, selected_plan_id);
    if sel_idx >= 0 {
        let sel_eid = plan_card_eid(base, plans[sel_idx].id);
        choices = choices.child(kui::pro_pill_indicator(
            ui,
            surf_id,
            sel_eid,
            8.0,
            p.accent_soft,
            p.blue.opacity(0.45),
            false,
        ));
    }

    var idx: i64 = 0;
    while idx < plans.len {
        let plan = plans[idx];
        let is_selected = bytes_eq(plan.id, selected_plan_id);
        let ptitle: const u8[:] = if en { plan.title } else { plan.title_zh };
        let pdesc: const u8[:] = if en { plan.description } else { plan.description_zh };

        var radio = kui_ui::div(ui)
            .size(14.0)
            .flex_none()
            .rounded_full()
            .border_1()
            .border_color(if is_selected { p.blue } else { p.line_strong })
            .flex_row()
            .items_center()
            .justify_center();
        if is_selected {
            radio = radio.child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.blue));
        }

        var head_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, ptitle)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap()
            );
        if plan.has_badge && plan.badge.len > 0 {
            head_row = head_row.child(
                kui_ui::div(ui)
                    .h(16.0)
                    .px_pad(5.0)
                    .flex_none()
                    .rounded(4.0)
                    .bg(p.accent_soft)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, plan.badge)
                            .text_size(10.0)
                            .font_medium()
                            .text_color(p.blue)
                            .whitespace_nowrap()
                    )
            );
        }
        head_row = head_row.child(kui_ui::div(ui).flex_1()).child(radio);

        var card_btn = kui_ui::div(ui)
            .id_u64(plan_card_eid(base, plan.id))
            .role(kgpui::Role.Button)
            .aria_label(str(ptitle, " ", plan.price))
            .selected(is_selected)
            .tab_index(0)
            .flex_1()
            .min_w_0()
            .p(12.0)
            .relative()
            .rounded(8.0)
            .border_1()
            .border_color(if is_selected { kgpui::transparent_black() } else { p.line })
            .flex_col()
            .gap(4.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(head_row)
            .child(
                kui_ui::text_el(ui, plan.price)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(
                kui_ui::text_el(ui, pdesc)
                    .text_size(11.5)
                    .line_height(16.0)
                    .text_color(p.text)
            );
        if !is_selected {
            card_btn = card_btn.hover_bg(p.hover);
        }
        choices = choices.child(card_btn);
        idx += 1;
    }
    choices
}

fn build_review_rows(
    ui: kui_ui::Ui&,
    base: u64,
    ws_val: const u8[:],
    team_sum: const u8[:],
    plan_sum: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let labels: (const u8[:])[3] = [
        kui::tr(ui, "Workspace", "工作区"),
        kui::tr(ui, "Team", "团队成员"),
        kui::tr(ui, "Plan", "订阅方案"),
    ];
    let vals: (const u8[:])[3] = [ws_val, team_sum, plan_sum];

    var rev_box = kui_ui::div(ui)
        .w_full()
        .rounded(8.0)
        .border_1()
        .border_color(p.line)
        .bg(p.subtle)
        .flex_col();

    var ri: i64 = 0;
    while ri < 3 {
        let edit_btn = build_tactile(
            ui,
            rev_edit_eid(base, ri),
            kui::tr(ui, "Edit step", "返回修改"),
            5.0,
            kgpui::transparent_black(),
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            false,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Edit", "修改"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.blue)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );

        var row = kui_ui::div(ui)
            .w_full()
            .py_pad(10.0)
            .pl(12.0)
            .pr(8.0)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::text_el(ui, labels[ri])
                    .w(84.0)
                    .flex_none()
                    .text_size(12.0)
                    .text_color(p.muted)
            )
            .child(
                kui_ui::text_el(ui, vals[ri])
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(edit_btn);
        if ri > 0 {
            row = row.border_t_1().border_color(p.line);
        }
        rev_box = rev_box.child(row);
        ri += 1;
    }
    rev_box
}

fn join_invites_summary(invites: const u8[..96][:], ui: const kui_ui::Ui&) -> u8[..128] {
    if invites.len == 0 {
        return buf128(kui::tr(ui, "Just you for now", "暂不邀请其他成员"));
    }
    var out: u8[..128] = [];
    var idx: i64 = 0;
    while idx < invites.len {
        if idx > 0 && out.len + 2 <= 128 {
            out.push(',');
            out.push(' ');
        }
        var ci: i64 = 0;
        while ci < invites[idx].len && out.len < 128 {
            out.push(invites[idx][ci]);
            ci += 1;
        }
        idx += 1;
    }
    out
}

// --- Step Pane Renderers ---

fn render_completed_pane(
    sf: const StepperForm&,
    ui: kui_ui::Ui&,
    base: u64,
    now: f64,
    en: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var plan_title = buf48("Pro");
    let pidx = find_plan_index(sf.plan_items, sf.vals.plan_id);
    if pidx >= 0 {
        plan_title = if en { sf.plan_items[pidx].title } else { sf.plan_items[pidx].title_zh };
    }

    let recently_copied = sf.copied_url_at >= 0.0 && (now - sf.copied_url_at) >= 0.0 && (now - sf.copied_url_at) < 1.8;
    let copy_url_lbl = if recently_copied {
        kui::tr(ui, "Copied URL", "已复制链接")
    } else {
        kui::tr(ui, "Copy URL", "复制链接")
    };

    let copy_url_icon = kui_ui::div(ui)
        .relative()
        .size(14.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .opacity(if recently_copied { 0.0 } else { 1.0 })
                .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.5, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(if recently_copied { 1.0 } else { 0.0 })
                .child(kui::pro_check_draw(
                    ui,
                    copy_chk_eid(base),
                    recently_copied,
                    14.0,
                    false,
                    p.green,
                ))
        );

    let copy_btn = build_tactile(
        ui,
        copy_url_eid(base),
        kui::tr(ui, "Copy workspace URL", "复制工作区链接"),
        6.0,
        if recently_copied { p.green_soft } else { p.card },
        p.hover,
        if recently_copied { p.green.opacity(0.38) } else { p.line },
        p.line_strong,
        recently_copied,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(copy_url_icon)
            .child(kui::pro_swap_label(
                ui,
                copy_lbl_eid(base),
                copy_url_lbl,
                12.5,
                if recently_copied { p.green_ink } else { p.strong },
                true,
            )),
        p,
        rm,
    );

    let reset_btn = build_pro_btn(
        ui,
        reset_eid(base),
        kui::tr(ui, "Reset", "重新开始"),
        true,
        kui::ProIcon.Refresh,
        kui::ProBtnStyle.Primary,
        true,
        p,
        rm,
    );

    kui_ui::div(ui)
        .w_full()
        .py_pad(26.0)
        .px_pad(20.0)
        .flex_col()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .mb(4.0)
                .rounded_full()
                .bg(p.green_soft)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_check_draw(
                    ui,
                    done_hero_chk_eid(base),
                    true,
                    22.0,
                    false,
                    p.green,
                ))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Workspace created", "工作区已创建就绪"))
                .text_size(15.5)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, str(sf.vals.workspace_name, " · ", plan_title, " · kense.app/", sf.vals.workspace_slug))
                .text_size(13.0)
                .text_color(p.text)
        )
        .child(
            kui_ui::div(ui)
                .mt(10.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_center()
                .gap(8.0)
                .child(copy_btn)
                .child(reset_btn)
        )
}

fn render_step_pane(
    sf: const StepperForm&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    now: f64,
    en: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if sf.completed_flag {
        return render_completed_pane(sf, ui, base, now, en, p, rm);
    }
    if sf.cur_step < 0 || sf.cur_step >= sf.step_metas.len {
        return kui_ui::div(ui);
    }

    let meta = sf.step_metas[sf.cur_step];
    let heading: const u8[:] = if en { meta.heading } else { meta.heading_zh };
    let desc: const u8[:] = if en { meta.description } else { meta.description_zh };

    var body = kui_ui::div(ui).w_full();
    if sf.cur_step == 0 {
        let name_invalid = sf.name_error.len > 0;
        let slug_invalid = sf.slug_error.len > 0;
        let name_dx = field_shake_dx(sf, SHAKE_NAME, now, rm);
        let slug_dx = field_shake_dx(sf, SHAKE_SLUG, now, rm);

        let name_ed = kui::input_line(
            ui,
            sf.name_editor,
            "Lumen Studio",
            13.0,
            22.0,
            p.ink,
            p.muted,
            p.accent_soft,
        );
        let slug_ed = kui::input_line(
            ui,
            sf.slug_editor,
            "lumen-studio",
            13.0,
            22.0,
            p.ink,
            p.muted,
            p.accent_soft,
        );

        let name_err_amt = kui::pro_phase(ui, name_err_phase_eid(base), name_invalid, 0.24, 0.24);
        var name_grp = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称"))
                    .mb(6.0)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.text)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(name_box_eid(base))
                    .w_full()
                    .h(38.0)
                    .px_pad(12.0)
                    .relative()
                    .left(name_dx)
                    .rounded(8.0)
                    .bg(if name_invalid { p.red_soft } else if p.dark { p.subtle } else { p.card })
                    .border_1()
                    .border_color(if name_invalid { p.red.opacity(0.55) } else { p.line_strong })
                    .flex_row()
                    .items_center()
                    .cursor_text()
                    .child(name_ed)
            );
        if name_invalid || name_err_amt > 0.002 {
            let err_txt: const u8[:] = if name_invalid { sf.name_error } else { sf.name_error_display };
            name_grp = name_grp.child(kui::pro_fold(
                ui,
                name_err_fold_eid(base),
                name_err_amt,
                20.0,
                kui_ui::text_el(ui, err_txt)
                    .pt(5.0)
                    .text_size(12.0)
                    .text_color(p.red_ink),
            ));
        }

        let slug_err_amt = kui::pro_phase(ui, slug_err_phase_eid(base), slug_invalid, 0.24, 0.24);
        var slug_grp = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区访问路径"))
                    .mb(6.0)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.text)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(slug_box_eid(base))
                    .w_full()
                    .h(38.0)
                    .px_pad(12.0)
                    .relative()
                    .left(slug_dx)
                    .rounded(8.0)
                    .bg(if slug_invalid { p.red_soft } else if p.dark { p.subtle } else { p.card })
                    .border_1()
                    .border_color(if slug_invalid { p.red.opacity(0.55) } else { p.line_strong })
                    .flex_row()
                    .items_center()
                    .gap(2.0)
                    .cursor_text()
                    .child(
                        kui_ui::text_el(ui, "kense.app/")
                            .flex_none()
                            .text_size(13.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
                    .child(slug_ed)
            );
        if slug_invalid {
            slug_grp = slug_grp.child(kui::pro_fold(
                ui,
                slug_err_fold_eid(base),
                slug_err_amt,
                20.0,
                kui_ui::text_el(ui, sf.slug_error)
                    .pt(5.0)
                    .text_size(12.0)
                    .text_color(p.red_ink),
            ));
        } else {
            slug_grp = slug_grp.child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Lowercase letters, numbers, and single hyphens.",
                        "支持小写字母、数字与单个连字符。",
                    ),
                )
                    .pt(5.0)
                    .text_size(12.0)
                    .text_color(p.muted)
            );
        }

        body = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(14.0)
            .child(name_grp)
            .child(slug_grp);
    } else if sf.cur_step == 1 {
        let inv_invalid = sf.invite_error.len > 0;
        let inv_dx = field_shake_dx(sf, SHAKE_INVITE, now, rm);
        let chips_wrap = build_invite_chips_wrap(
            ui,
            base,
            sf.vals.invites,
            sf.invite_editor,
            inv_invalid,
            inv_dx,
            p,
            rm,
        );
        let inv_err_amt = kui::pro_phase(ui, inv_err_phase_eid(base), inv_invalid, 0.24, 0.24);
        var team_grp = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .mb(6.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Email addresses", "成员邮箱地址"))
                            .text_size(12.0)
                            .font_medium()
                            .text_color(p.text)
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Optional", "选填"))
                            .text_size(11.5)
                            .text_color(p.muted)
                    )
            )
            .child(chips_wrap);
        if inv_invalid || inv_err_amt > 0.002 {
            let err_txt: const u8[:] = if inv_invalid { sf.invite_error } else { sf.invite_error_display };
            team_grp = team_grp.child(kui::pro_fold(
                ui,
                inv_err_fold_eid(base),
                inv_err_amt,
                20.0,
                kui_ui::text_el(ui, err_txt)
                    .pt(5.0)
                    .text_size(12.0)
                    .text_color(p.red_ink),
            ));
        }
        team_grp = team_grp.child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Type an email and press Enter or comma to add a chip.",
                    "输入邮箱后按 Enter 或逗号生成标签，留空可直接继续。",
                ),
            )
                .pt(6.0)
                .text_size(12.0)
                .text_color(p.muted)
        );
        body = team_grp;
    } else if sf.cur_step == 2 {
        body = build_plan_choices(ui, base, sf.plan_items, sf.vals.plan_id, narrow, en, p);
    } else {
        var plan_sum = buf96(sf.vals.plan_id);
        let pidx = find_plan_index(sf.plan_items, sf.vals.plan_id);
        if pidx >= 0 {
            let pt: const u8[:] = if en { sf.plan_items[pidx].title } else { sf.plan_items[pidx].title_zh };
            plan_sum = buf96(str(pt, " · ", sf.plan_items[pidx].price));
        }
        let team_sum = join_invites_summary(sf.vals.invites, ui);
        let ws_val = buf128(str(sf.vals.workspace_name, " (kense.app/", sf.vals.workspace_slug, ")"));
        body = build_review_rows(ui, base, ws_val, team_sum, plan_sum, p, rm);
    }

    kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, heading)
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, desc)
                .mt(2.0)
                .text_size(13.0)
                .text_color(p.text)
        )
        .child(kui_ui::div(ui).mt(16.0).w_full().child(body))
}

// --- Loading & Empty States ---

fn render_loading_state(
    ui: kui_ui::Ui&,
    base: u64,
    width: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let phase: f32 = if rm { 0.3 } else { 0.5 };
    let bar_max = max(80.0, width - 42.0);
    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(500.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(20.0)
        .flex_col()
        .gap(14.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, min(440.0, bar_max), 18.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(220.0, bar_max), 16.0, 4.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(440.0, bar_max), 36.0, 8.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, min(440.0, bar_max), 36.0, 8.0, phase));

    kui_ui::div(ui)
        .id_u64(base)
        .busy(true)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn render_empty_state(
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let restore_btn = build_pro_btn(
        ui,
        empty_restore_eid(base),
        kui::tr(ui, "Load 4-step wizard", "加载默认四步向导"),
        false,
        kui::ProIcon.Refresh,
        kui::ProBtnStyle.Primary,
        true,
        p,
        rm,
    );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(500.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(28.0)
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
                .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 20.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No wizard steps configured", "尚未配置向导步骤"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Provide onboarding steps to guide users through setup.",
                    "请添加步骤以引导用户完成初始化设置。",
                ),
            )
                .text_size(13.0)
                .text_color(p.muted)
                .text_center()
        )
        .child(kui_ui::div(ui).mt(4.0).child(restore_btn));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

// --- Main Render ---

fn render(sf: StepperForm&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !sf.initialized {
        init_stepper_form(sf, "stepper-form");
    }
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let en = !(ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);
    let base = kui_ui::eid_hash(sf.id_str());

    // 1. Handle ALL clicks, editors, and keyboard shortcuts BEFORE building UI (zero 1-frame stale bugs).
    update_interactions(sf, ui, base);

    // 2. Measure actual container width via ui.bounds_of with Rust narrow breakpoint (< 420.0).
    let measured_card = ui.bounds_of(card_eid(base)).size.width;
    let measured_root = ui.bounds_of(base).size.width;
    let measured = if measured_card > 10.0 { measured_card } else { measured_root };
    let vp_changed = abs(ui.viewport_w - sf.last_vp_w) > 0.5;
    sf.last_vp_w = ui.viewport_w;
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        min(500.0, ui.viewport_w)
    } else {
        sf.measured_width
    };
    sf.measured_width = width;
    let narrow = width < 420.0;

    if sf.loading {
        return render_loading_state(ui, base, width, p, rm);
    }
    if sf.empty || sf.step_metas.len == 0 {
        return render_empty_state(ui, base, p, rm);
    }

    let now = kui_ui::now_secs();
    let shake_active = sf.shake_field >= 0 && (now - sf.shake_at) >= 0.0 && (now - sf.shake_at) < 0.40;
    let copy_active = sf.copied_url_at >= 0.0 && (now - sf.copied_url_at) >= 0.0 && (now - sf.copied_url_at) < 1.8;
    if (shake_active || copy_active) && !rm {
        ui.request_animation_frame();
    }

    // 3. Pre-mounted hero check slot so completion stroke animates smoothly from 0 -> 1.
    let pre_hero_slot = if !sf.completed_flag {
        kui_ui::div(ui)
            .size(0.0)
            .overflow_hidden()
            .opacity(0.0)
            .child(kui::pro_check_draw(
                ui,
                done_hero_chk_eid(base),
                false,
                22.0,
                false,
                p.green,
            ))
    } else {
        kui_ui::div(ui)
    };

    // 4. Top step progress indicator (collapses to "STEP N OF 4 · TITLE" when narrow && !completed).
    let total_steps = sf.step_metas.len;
    let top_progress = if narrow && !sf.completed_flag {
        let cur_idx = min(max(0, sf.cur_step), total_steps - 1);
        let raw_title: const u8[:] = if en { sf.step_metas[cur_idx].title } else { sf.step_metas[cur_idx].title_zh };
        let cur_upper = upper_ascii_buf48(raw_title);
        let step_of = if en {
            buf48(str("STEP ", cur_idx + 1, " OF ", total_steps))
        } else {
            buf48(str("第 ", cur_idx + 1, " / ", total_steps, " 步"))
        };
        kui_ui::div(ui)
            .id_u64(narrow_header_eid(base))
            .w_full()
            .pt(16.0)
            .px_pad(20.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, step_of)
                    .text_size(10.5)
                    .font_medium()
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, "·")
                    .text_size(10.5)
                    .font_medium()
                    .text_color(p.faint)
            )
            .child(
                kui_ui::text_el(ui, cur_upper)
                    .text_size(10.5)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap()
            )
    } else {
        build_step_strip(ui, base, sf.step_metas, sf.cur_step, sf.completed_flag, en, p, rm)
    };

    // 5. Directional horizontal step transition (`pro_step_transition`) + measured height morphing (`Slide` 0.28s).
    let tx_index = if sf.completed_flag { total_steps } else { sf.cur_step };
    let pane_content = render_step_pane(sf, ui, base, narrow, now, en, p, rm);
    let transitioned_pane = kui::pro_step_transition(ui, pane_stx_eid(base), tx_index, pane_content);

    let measured_h = ui.bounds_of(pane_measure_eid(base)).size.height;
    if measured_h > 40.0 {
        if !sf.height_initialized {
            sf.height_initialized = true;
            sf.pane_height = measured_h;
            sf.last_height_target = measured_h;
            sf.height_slide.reset(measured_h);
        } else {
            sf.pane_height = measured_h;
            if abs(sf.last_height_target - measured_h) > 0.5 {
                sf.last_height_target = measured_h;
                sf.height_slide.duration(measured_h, 0.28, rm);
            }
        }
    }
    let anim_h, h_moving = sf.height_slide.value(rm);
    if h_moving && !rm {
        ui.request_animation_frame();
    }
    let height_animating = !rm && sf.height_initialized && abs(anim_h - sf.pane_height) > 1.0;

    var viewport = kui_ui::div(ui)
        .id_u64(viewport_eid(base))
        .w_full()
        .flex_col();
    if height_animating {
        viewport = viewport.h(max(80.0, anim_h)).overflow_hidden();
    }
    viewport = viewport.child(
        kui_ui::div(ui)
            .id_u64(pane_measure_eid(base))
            .w_full()
            .flex_none()
            .flex_col()
            .child(transitioned_pane)
    );

    // 6. Footer with Back & Continue / Submit (`pro_swap_label`) folded smoothly out on completion (`pro_fold` 52px).
    let is_last = sf.cur_step + 1 >= total_steps;
    let step_valid = sf.is_current_step_valid();
    let primary_label: const u8[:] = if is_last {
        if en { sf.submit_label } else { sf.submit_label_zh }
    } else {
        kui::tr(ui, "Continue", "下一步")
    };
    let can_go_back = sf.cur_step > 0;

    let back_btn = if can_go_back {
        build_pro_btn(
            ui,
            foot_back_eid(base),
            kui::tr(ui, "Back", "上一步"),
            true,
            kui::ProIcon.ChevronLeft,
            kui::ProBtnStyle.Secondary,
            true,
            p,
            rm,
        )
    } else {
        kui_ui::div(ui)
    };

    let primary_hover_bg = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.88)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.84)
    };
    let next_btn = kui_ui::div(ui)
        .opacity(if step_valid { 1.0 } else { 0.45 })
        .child(build_tactile(
            ui,
            foot_next_eid(base),
            primary_label,
            6.0,
            p.primary,
            primary_hover_bg,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            false,
            kui_ui::div(ui)
                .h(28.0)
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_swap_label(
                    ui,
                    foot_next_lbl_eid(base),
                    primary_label,
                    12.5,
                    p.on_primary,
                    true,
                )),
            p,
            rm,
        ));

    let foot_amt = kui::pro_phase(ui, foot_fold_phase_eid(base), !sf.completed_flag, 0.24, 0.24);
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(500.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(top_progress)
        .child(viewport);

    if !sf.completed_flag || foot_amt > 0.002 {
        let footer_row = kui_ui::div(ui)
            .w_full()
            .h(52.0)
            .px_pad(20.0)
            .border_t_1()
            .border_color(p.line_soft)
            .flex_row()
            .items_center()
            .justify_between()
            .child(back_btn)
            .child(next_btn);
        card = card.child(kui::pro_fold(ui, foot_fold_eid(base), foot_amt, 52.0, footer_row));
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Workspace onboarding wizard", "工作区创建向导"))
        .tab_index(0)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(pre_hero_slot)
        .child(card);

    if sf.toast_msg.len > 0 && sf.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), sf.toast_timer, sf.toast_msg).overlay());
    }
    root
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor IDs) ---

var previews: StepperForm[16] = [StepperForm {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("stepper-form"); }
    buf48(str("stepper-form-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let form .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_stepper_form(form, sid);
    }
    form.render(ui)
}
