// AiWorkflow — Interactive AI workflow builder & runner with Gmail/Claude/Slack/Linear marks,
// animated rail connector, branching paths, step outputs/retries, searchable step catalog, and 4 scenarios.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/ai_workflow.rs
// and apps/story/src/extra_story/ai_workflow.rs.

namespace kui_ai_workflow;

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
import primitives.editor;
import primitives.brand_mark;
import components.pro_chrome;

enum WorkflowKind {
    Trigger,
    Ai,
    Branch,
    Action,
}

enum WorkflowStatus {
    Idle,
    Running,
    Done,
    Failed,
    Skipped,
}

struct WorkflowStep {
    id: u8[..24] = [],
    base_key: u8[..24] = [],
    title_en: u8[..64] = [],
    title_zh: u8[..64] = [],
    app_en: u8[..32] = [],
    app_zh: u8[..32] = [],
    detail_en: u8[..80] = [],
    detail_zh: u8[..80] = [],
    kind: WorkflowKind = WorkflowKind.Action,
    path_idx: i64 = -1, // -1 = top-level, 0 = urgent, 1 = other
    status: WorkflowStatus = WorkflowStatus.Idle,
    has_output: bool = false,
    output_l1_en: u8[..96] = [],
    output_l1_zh: u8[..96] = [],
    output_l2_en: u8[..128] = [],
    output_l2_zh: u8[..128] = [],
    has_error: bool = false,
    has_duration: bool = false,
    duration_ms: i64 = 0,
}

struct WorkflowPath {
    id: u8[..24] = [],
    label_en: u8[..32] = [],
    label_zh: u8[..32] = [],
}

struct WorkflowResult {
    duration_ms: i64 = 0,
    path_idx: i64 = -1,
}

enum WorkflowEvent {
    None,
    RunStep,
    Cancel,
    Changed,
    Completed,
}

root struct AiWorkflow {
    initialized: bool = false,
    steps: WorkflowStep[>..] = [],
    catalog: WorkflowStep[>..] = [],
    path_count: i64 = 2,
    paths: WorkflowPath[2] = [WorkflowPath { .. }; 2],
    selected_path: i64 = 0,
    scenario: i64 = 0, // 0=Passes, 1=Fails, 2=Loading, 3=Empty
    failed_once: bool = false,
    running: bool = false,
    pending_idx: i64 = -1,
    pending_started_at: f64 = 0.0,
    pending_dur_ms: i64 = 350,
    serial: u64 = 0,
    menu_open: bool = false,
    simulated: bool = true,
    completed: bool = false,
    loading: bool = false,
    query_editor: kui::Editor = kui::Editor { .. },
    last_event: WorkflowEvent = WorkflowEvent.None,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 64) { dst.push(s[i]); }
}
fn set_u8_80(dst: u8[..80]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 80) { dst.push(s[i]); }
}
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 96) { dst.push(s[i]); }
}
fn set_u8_128(dst: u8[..128]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 128) { dst.push(s[i]); }
}

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len { if a[i] != b[i] { return false; } }
    true
}

fn make_step(
    id: const u8[:],
    ten: const u8[:], tzh: const u8[:],
    aen: const u8[:], azh: const u8[:],
    den: const u8[:], dzh: const u8[:],
    kind: WorkflowKind,
    path_idx: i64,
) -> WorkflowStep {
    var s = WorkflowStep { kind: kind, path_idx: path_idx, .. };
    set_u8_24(s.id, id);
    set_u8_24(s.base_key, id);
    set_u8_64(s.title_en, ten);
    set_u8_64(s.title_zh, tzh);
    set_u8_32(s.app_en, aen);
    set_u8_32(s.app_zh, azh);
    set_u8_80(s.detail_en, den);
    set_u8_80(s.detail_zh, dzh);
    s
}

fn seed_default_steps(out: WorkflowStep[>..]&) {
    out.resize(0);
    out.push(make_step("incoming", "Receive request", "收到请求", "Gmail", "Gmail", "Watch the support inbox", "监听支持收件箱", WorkflowKind.Trigger, -1));
    out.push(make_step("classify", "Classify request", "分类请求", "Claude Sonnet 5.5", "Claude Sonnet 5.5", "Identify urgency and topic", "识别紧急程度和主题", WorkflowKind.Ai, -1));
    out.push(make_step("route", "Route request", "分流请求", "Condition", "条件", "Choose a path from the classification", "根据分类选择分支", WorkflowKind.Branch, -1));
    out.push(make_step("notify", "Notify the team", "通知团队", "Slack", "Slack", "Send to #support-urgent", "发送到紧急支持频道", WorkflowKind.Action, 0));
    out.push(make_step("task", "Create a task", "创建任务", "Linear", "Linear", "Create in Support", "在支持项目中创建", WorkflowKind.Action, 0));
    out.push(make_step("archive", "Save for review", "保存待审核", "Inbox", "收件箱", "", "", WorkflowKind.Action, 1));
}

fn seed_catalog(out: WorkflowStep[>..]&) {
    out.resize(0);
    out.push(make_step("incoming", "Receive request", "收到请求", "Gmail", "Gmail", "Watch the support inbox", "监听支持收件箱", WorkflowKind.Trigger, -1));
    out.push(make_step("schedule", "On a schedule", "定时触发", "KUI", "KUI", "", "", WorkflowKind.Trigger, -1));
    out.push(make_step("webhook", "Receive a webhook", "接收 Webhook", "HTTP", "HTTP", "", "", WorkflowKind.Trigger, -1));
    out.push(make_step("note", "Add a note", "添加备注", "Notion", "Notion", "", "", WorkflowKind.Action, -1));
    out.push(make_step("update", "Update a task", "更新任务", "Linear", "Linear", "", "", WorkflowKind.Action, -1));
    out.push(make_step("reply", "Draft a reply", "拟定回复", "Kense", "Kense", "", "", WorkflowKind.Ai, -1));
}

fn step_is_active(st: const AiWorkflow&, s: WorkflowStep) -> bool {
    s.path_idx < 0 || s.path_idx == st.selected_path
}

fn step_dur_ms(key: const u8[:]) -> i64 {
    if eq_bytes(key, "incoming") { return 386; }
    if eq_bytes(key, "classify") { return 1126; }
    if eq_bytes(key, "route") { return 280; }
    if eq_bytes(key, "notify") { return 571; }
    if eq_bytes(key, "task") { return 746; }
    395
}

fn fill_step_output(s: WorkflowStep&) {
    let k: const u8[:] = s.base_key;
    if eq_bytes(k, "incoming") {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "Login blocked after team migration");
        set_u8_96(s.output_l1_zh, "团队迁移后无法登录");
        set_u8_128(s.output_l2_en, "Nora Chen · support@example.test · Our teammates cannot sign in since we moved to the new workspace.");
        set_u8_128(s.output_l2_zh, "Nora Chen · support@example.test · 迁入新工作区后，团队成员无法登录。");
    } else if eq_bytes(k, "classify") {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "Urgent · Account access · 96% confidence");
        set_u8_96(s.output_l1_zh, "紧急 · 账户访问 · 置信度 96%");
        set_u8_128(s.output_l2_en, "Multiple teammates are blocked from entering the workspace.");
        set_u8_128(s.output_l2_zh, "多名团队成员无法进入工作区。");
    } else if eq_bytes(k, "route") {
        s.has_output = false;
    } else if eq_bytes(k, "notify") {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "#support-urgent");
        set_u8_96(s.output_l1_zh, "#support-urgent");
        set_u8_128(s.output_l2_en, "Login is blocked for several teammates. Please check the migration.");
        set_u8_128(s.output_l2_zh, "多名成员无法登录，请检查工作区迁移。");
    } else if eq_bytes(k, "task") {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "SUP-241 · Investigate sign-in after migration");
        set_u8_96(s.output_l1_zh, "SUP-241 · 调查迁移后的登录问题");
        set_u8_128(s.output_l2_en, "Priority: Urgent · Support");
        set_u8_128(s.output_l2_zh, "优先级：紧急 · 支持");
    } else if eq_bytes(k, "archive") {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "Saved for the next support review");
        set_u8_96(s.output_l1_zh, "已保存至下一次支持审核");
        s.output_l2_en.resize(0);
        s.output_l2_zh.resize(0);
    } else {
        s.has_output = true;
        set_u8_96(s.output_l1_en, "Sample action completed");
        set_u8_96(s.output_l1_zh, "样例操作已完成");
        s.output_l2_en.resize(0);
        s.output_l2_zh.resize(0);
    }
}

fn wf_advance(st: AiWorkflow&, now: f64) {
    if !st.running || st.pending_idx >= 0 { return; }
    var next: i64 = -1;
    for i in 0..st.steps.len {
        if step_is_active(st, st.steps[i]) && st.steps[i].status == WorkflowStatus.Idle {
            next = i;
            break;
        }
    }
    if next < 0 {
        st.running = false;
        for i in 0..st.steps.len {
            if st.steps[i].status == WorkflowStatus.Idle {
                st.steps[i].status = WorkflowStatus.Skipped;
            }
        }
        st.completed = true;
        st.last_event = WorkflowEvent.Completed;
        return;
    }
    st.serial += 1;
    st.pending_idx = next;
    st.pending_started_at = now;
    st.pending_dur_ms = step_dur_ms(st.steps[next].base_key);
    st.steps[next].status = WorkflowStatus.Running;
    st.last_event = WorkflowEvent.RunStep;
}

fn wf_resolve_current(st: AiWorkflow&, now: f64) {
    let idx = st.pending_idx;
    if idx < 0 || idx >= st.steps.len { return; }
    st.pending_idx = -1;
    let is_fail = st.scenario == 1 && eq_bytes(st.steps[idx].base_key, "task") && !st.failed_once;
    if is_fail {
        st.failed_once = true;
        st.running = false;
        st.steps[idx].status = WorkflowStatus.Failed;
        st.steps[idx].has_error = true;
        st.last_event = WorkflowEvent.Completed;
        return;
    }
    if st.steps[idx].kind == WorkflowKind.Branch {
        st.selected_path = 0; // "urgent"
    }
    st.steps[idx].status = WorkflowStatus.Done;
    st.steps[idx].has_error = false;
    st.steps[idx].has_duration = true;
    st.steps[idx].duration_ms = st.pending_dur_ms;
    fill_step_output(st.steps[idx]);
    wf_advance(st, now);
}

fn wf_start(st: AiWorkflow&, now: f64) {
    if st.running || st.steps.len == 0 || st.loading { return; }
    st.menu_open = false;
    for i in 0..st.steps.len {
        st.steps[i].status = WorkflowStatus.Idle;
        st.steps[i].has_output = false;
        st.steps[i].has_error = false;
        st.steps[i].has_duration = false;
    }
    st.running = true;
    st.completed = false;
    st.pending_idx = -1;
    wf_advance(st, now);
}

fn wf_stop(st: AiWorkflow&) {
    st.running = false;
    if st.pending_idx >= 0 && st.pending_idx < st.steps.len {
        st.steps[st.pending_idx].status = WorkflowStatus.Idle;
    }
    st.pending_idx = -1;
    st.last_event = WorkflowEvent.Cancel;
}

fn init_workflow(st: AiWorkflow&) {
    if st.initialized { return; }
    st.initialized = true;
    st.path_count = 2;
    set_u8_24(st.paths[0].id, "urgent");
    set_u8_32(st.paths[0].label_en, "Urgent");
    set_u8_32(st.paths[0].label_zh, "紧急");
    set_u8_24(st.paths[1].id, "other");
    set_u8_32(st.paths[1].label_en, "Other");
    set_u8_32(st.paths[1].label_zh, "其他");
    st.selected_path = 0;
    seed_default_steps(st.steps);
    seed_catalog(st.catalog);
    st.query_editor = kui::editor_new("wf-catalog-search", kui::InputMode.Search, "");
    // Pre-populate a completed pass so all outputs & timings are visible immediately on first render,
    // and clicking "Run again" or switching scenarios replays live!
    for i in 0..st.steps.len {
        if step_is_active(st, st.steps[i]) {
            st.steps[i].status = WorkflowStatus.Done;
            st.steps[i].has_duration = true;
            st.steps[i].duration_ms = step_dur_ms(st.steps[i].base_key);
            fill_step_output(st.steps[i]);
        } else {
            st.steps[i].status = WorkflowStatus.Skipped;
        }
    }
    st.completed = true;
}

fn kind_label(ui: const kui_ui::Ui&, k: WorkflowKind) -> const u8[:] {
    match k {
        Trigger => kui::tr(ui, "Trigger", "触发器"),
        Ai => kui::tr(ui, "AI step", "AI 步骤"),
        Branch => kui::tr(ui, "Branch", "分支"),
        Action => kui::tr(ui, "Action", "操作"),
    }
}

fn status_label(ui: const kui_ui::Ui&, s: WorkflowStatus) -> const u8[:] {
    match s {
        Idle => kui::tr(ui, "Ready", "待执行"),
        Running => kui::tr(ui, "Running", "运行中"),
        Done => kui::tr(ui, "Done", "完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Skipped => kui::tr(ui, "Skipped", "已跳过"),
    }
}

fn format_elapsed(ms: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if ms < 1000 {
        let s = str(ms, "ms");
        for i in 0..min(s.len, 16) { out.push(s[i]); }
        return out;
    }
    let tenths = (ms + 50) / 100;
    let s = str(tenths / 10, ".", tenths % 10, "s");
    for i in 0..min(s.len, 16) { out.push(s[i]); }
    out
}

fn render_step_icon(ui: kui_ui::Ui&, s: WorkflowStep, p: kui::Paint) -> kui_ui::El {
    let bm, has_bm = kui::infer_app_brand(s.app_en);
    if has_bm {
        return kui::brand_mark_el(ui, bm, 15.0, p.ink);
    }
    let gl = match s.kind {
        Trigger => kui::Glyph.Comment,
        Ai => kui::Glyph.Bulb,
        Branch => kui::Glyph.Down,
        Action => kui::Glyph.Arrow,
    };
    let col = match s.kind {
        Trigger => kui_ui::rgb(0xb96043),
        Ai => kui_ui::rgb(0x8e69bd),
        Branch => kui_ui::rgb(0x318a80),
        Action => kui_ui::rgb(0x5d80b9),
    };
    kui::glyph_icon(ui, gl, 15.0, col)
}

fn render(st: AiWorkflow&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("ai-workflow");

    // Advance running workflow timer
    if st.running && st.pending_idx >= 0 {
        let dur_s = (st.pending_dur_ms as f64) / 1000.0;
        if rm || (now - st.pending_started_at) >= dur_s {
            wf_resolve_current(st, now);
        } else {
            ui.request_animation_frame();
        }
    }

    // Handle scenario switcher (Passes / Fails / Loading / Empty)
    for sc in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 5 + sc)) {
            st.scenario = sc;
            st.failed_once = false;
            wf_stop(st);
            st.completed = false;
            st.menu_open = false;
            st.loading = (sc == 2);
            if sc == 3 {
                st.steps.resize(0);
            } else {
                seed_default_steps(st.steps);
                st.selected_path = 0;
                if sc <= 1 { wf_start(st, now); }
            }
        }
    }

    // Handle Run / Stop / Retry / Add menu / Branch tabs / Step remove / Catalog add
    let run_id = kui_ui::eid_hash("workflow-run");
    if ui.was_clicked(run_id) && st.steps.len > 0 && !st.loading {
        if st.running { wf_stop(st); } else { wf_start(st, now); }
    }
    let retry_id = kui_ui::eid_hash("workflow-retry");
    if ui.was_clicked(retry_id) && !st.running {
        for i in 0..st.steps.len {
            if st.steps[i].status == WorkflowStatus.Failed {
                st.steps[i].status = WorkflowStatus.Idle;
                st.steps[i].has_error = false;
                st.running = true;
                wf_advance(st, now);
                break;
            }
        }
    }
    let add_id = kui_ui::eid_hash("workflow-add");
    if ui.was_clicked(add_id) && !st.running && !st.loading {
        st.menu_open = !st.menu_open;
    }
    for pi in 0..st.path_count {
        if ui.was_clicked(kui_ui::eid_index(base, 50 + pi)) && !st.running {
            st.selected_path = pi;
        }
    }
    // Step remove
    if !st.running {
        for i in 0..st.steps.len {
            if st.steps[i].kind != WorkflowKind.Trigger && ui.was_clicked(kui_ui::eid_index(base, 100 + i)) {
                let was_branch = st.steps[i].kind == WorkflowKind.Branch;
                var kept: WorkflowStep[>..] = [];
                for k in 0..st.steps.len {
                    if k == i { continue; }
                    if was_branch && st.steps[k].path_idx >= 0 { continue; }
                    kept.push(st.steps[k]);
                }
                st.steps.resize(0);
                for k in 0..kept.len { st.steps.push(kept[k]); }
                st.completed = false;
                st.last_event = WorkflowEvent.Changed;
                break;
            }
        }
    }
    // Catalog add (either from popover or from empty state)
    let is_empty = !st.loading && st.steps.len == 0;
    if st.menu_open || is_empty {
        if st.menu_open {
            if ui.was_clicked(st.query_editor.id) { ui.set_focus(st.query_editor.id, false); }
            let _ = st.query_editor.handle_input(ui);
        }
        for ci in 0..st.catalog.len {
            let cid = kui_ui::eid_index(base, 200 + ci);
            if ui.was_clicked(cid) && !st.running {
                var ns = st.catalog[ci];
                st.serial += 1;
                set_u8_24(ns.id, str(ns.base_key, "-", st.serial));
                var has_br = false;
                for k in 0..st.steps.len { if st.steps[k].kind == WorkflowKind.Branch { has_br = true; break; } }
                if has_br && ns.kind != WorkflowKind.Trigger { ns.path_idx = st.selected_path; }
                st.steps.push(ns);
                st.completed = false;
                st.menu_open = false;
                st.last_event = WorkflowEvent.Changed;
                break;
            }
        }
    }

    // Scenario switcher pill bar
    var scen_bar = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .justify_center()
        .gap(3.0)
        .p(4.0)
        .bg(p.panel)
        .rounded(8.0)
        .border_1()
        .border_color(p.line);
    for sc in 0..4 {
        let lbl = if sc == 0 { kui::tr(ui, "Passes", "成功") }
            else if sc == 1 { kui::tr(ui, "Fails", "失败") }
            else if sc == 2 { kui::tr(ui, "Loading", "加载中") }
            else { kui::tr(ui, "Empty", "空状态") };
        let active = st.scenario == sc;
        scen_bar = scen_bar.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 5 + sc))
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .selected(active)
                .h(28.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(6.0)
                .bg(if active { p.bright } else { kgpui::transparent_black() })
                .hover_bg(if active { kui::primary_hover(p, 0.12) } else { p.hover })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(12.0).font_medium().text_color(if active { p.inverse } else { p.secondary }).whitespace_nowrap())
        );
    }

    // Main header
    let run_disabled = st.steps.len == 0 || st.loading;
    let run_lbl = if st.running { kui::tr(ui, "Stop", "停止") }
        else if st.completed { kui::tr(ui, "Run again", "重新运行") }
        else { kui::tr(ui, "Test run", "测试运行") };
    let run_gl = if st.running { kui::Glyph.Pause } else if st.completed { kui::Glyph.Redo } else { kui::Glyph.Play };

    let header = kui_ui::div(ui)
        .w_full()
        .min_h(54.0)
        .gap(8.0)
        .py_pad(9.0)
        .pl(16.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Triage incoming requests", "处理新收到的请求")).text_size(13.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "A short trigger, AI step and two action paths", "触发器、AI 步骤和两条操作分支")).text_size(11.5).text_color(p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(run_id)
                .role(kgpui::Role.Button)
                .aria_label(run_lbl)
                .tab_index(if run_disabled { -1 } else { 0 })
                .disabled(run_disabled)
                .h(28.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.bright)
                .hover_bg(kui::primary_hover(p, 0.12))
                .opacity(if run_disabled { 0.42 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, run_gl, 12.0, p.inverse))
                .child(kui_ui::text_el(ui, run_lbl).text_size(12.0).font_medium().text_color(p.inverse).whitespace_nowrap())
        );

    // Build body (Ready steps list, Loading skeleton, or Empty trigger picker)
    let ready = !st.loading && st.steps.len > 0;
    var card_body = kui_ui::div(ui).w_full().flex_col();

    if ready {
        var list = kui_ui::div(ui)
            .id("workflow-steps")
            .role(kgpui::Role.List)
            .w_full()
            .px_pad(8.0)
            .py_pad(7.0)
            .flex_col()
            .gap(2.0);
        var active_indices: i64[>..] = [];
        for i in 0..st.steps.len {
            if step_is_active(st, st.steps[i]) { active_indices.push(i); }
        }
        let pulse = if st.running && !rm {
            kui_ui::clamp01(((now - st.pending_started_at) as f32) / max(0.15, (st.pending_dur_ms as f32) / 1000.0))
        } else { 1.0 };

        for ai in 0..active_indices.len {
            let idx = active_indices[ai];
            let s = st.steps[idx];
            let has_next = ai + 1 < active_indices.len;
            var entry = kui_ui::div(ui).w_full().relative().flex_col();

            if has_next {
                let nxt = st.steps[active_indices[ai + 1]];
                let fill_h: f32 = if nxt.status == WorkflowStatus.Running { pulse } else if nxt.status == WorkflowStatus.Done { 1.0 } else { 0.0 };
                entry = entry.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(16.5)
                        .top(22.0)
                        .bottom(-10.0)
                        .w(1.0)
                        .bg(p.line)
                        .child(kui_ui::div(ui).w_full().h_pct(fill_h).bg(p.faint.opacity(0.75)))
                );
            }

            let st_lbl = status_label(ui, s.status);
            var st_node = kui_ui::div(ui).w(66.0).flex_none().flex_row().items_center().justify_end().gap(4.0);
            match s.status {
                Done => {
                    let dur_s = if s.has_duration { format_elapsed(s.duration_ms) } else { var b: u8[..16] = []; for k in 0..min(st_lbl.len, 16) { b.push(st_lbl[k]); } b };
                    st_node = st_node
                        .child(kui::glyph_icon(ui, kui::Glyph.Check, 12.0, p.success))
                        .child(kui_ui::text_el(ui, dur_s).text_size(11.0).text_color(p.secondary).whitespace_nowrap());
                },
                Failed => {
                    st_node = st_node
                        .child(kui::glyph_icon(ui, kui::Glyph.Alert, 12.0, p.danger))
                        .child(kui_ui::text_el(ui, st_lbl).text_size(11.0).text_color(p.danger).whitespace_nowrap());
                },
                Running => {
                    st_node = st_node
                        .child(kui_ui::div(ui).size(5.0).rounded_full().bg(p.bright))
                        .child(kui_ui::text_el(ui, st_lbl).text_size(11.0).text_color(p.secondary).whitespace_nowrap());
                },
                _ => {},
            }

            var rm_slot = kui_ui::div(ui).size(20.0).flex_none().flex_row().items_center().justify_center();
            if !st.running && s.kind != WorkflowKind.Trigger {
                rm_slot = rm_slot.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 100 + idx))
                        .role(kgpui::Role.Button)
                        .aria_label(str(kui::tr(ui, "Remove", "移除"), " ", kui::tr(ui, s.title_en, s.title_zh)))
                        .tab_index(0)
                        .size(20.0)
                        .rounded(4.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 11.0, p.faint))
                );
            }

            let step_row = kui_ui::div(ui)
                .w_full()
                .min_h(34.0)
                .px_pad(8.0)
                .gap(10.0)
                .rounded(radius)
                .hover_bg(p.hover.opacity(0.32))
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(p.panel)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_step_icon(ui, s, p))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, s.title_en, s.title_zh)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .when(s.detail_en.len > 0) {
                            it.child(kui_ui::text_el(ui, kui::tr(ui, s.detail_en, s.detail_zh)).flex_1().min_w(0.0).text_size(11.0).text_color(p.faint).truncate())
                        }
                )
                .child(st_node)
                .child(rm_slot);

            entry = entry.child(step_row);

            if s.has_output && s.output_l1_en.len > 0 {
                var out_box = kui_ui::div(ui)
                    .w_full()
                    .pl(36.0)
                    .pr(8.0)
                    .pb(8.0)
                    .pt(2.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, s.output_l1_en, s.output_l1_zh)).text_size(12.0).font_medium().text_color(p.ink));
                if s.output_l2_en.len > 0 {
                    out_box = out_box.child(kui_ui::text_el(ui, kui::tr(ui, s.output_l2_en, s.output_l2_zh)).text_size(11.5).line_height(16.0).text_color(p.secondary));
                }
                entry = entry.child(out_box);
            }

            if s.has_error {
                entry = entry.child(
                    kui_ui::div(ui)
                        .w_full()
                        .pl(36.0)
                        .pr(8.0)
                        .pb(7.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Simulated failure. Retry to continue.", "模拟失败，请重试继续。")).flex_1().min_w(0.0).text_size(12.0).text_color(p.danger))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(retry_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Retry", "重试"))
                                .tab_index(0)
                                .h(24.0)
                                .px_pad(8.0)
                                .flex_none()
                                .rounded(5.0)
                                .bg(p.panel)
                                .border_1()
                                .border_color(p.line)
                                .hover_bg(p.hover)
                                .flex_row()
                                .items_center()
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        )
                );
            }

            if s.kind == WorkflowKind.Branch {
                var tabs = kui_ui::div(ui).w_full().pl(34.0).pr(8.0).pb(4.0).flex_row().gap(4.0);
                for pi in 0..st.path_count {
                    let sel = st.selected_path == pi;
                    let plbl = kui::tr(ui, st.paths[pi].label_en, st.paths[pi].label_zh);
                    tabs = tabs.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(base, 50 + pi))
                            .role(kgpui::Role.Tab)
                            .aria_label(plbl)
                            .tab_index(0)
                            .selected(sel)
                            .h(23.0)
                            .px_pad(8.0)
                            .flex_none()
                            .rounded(5.0)
                            .bg(if sel { p.hover } else { kgpui::transparent_black() })
                            .hover_bg(p.hover)
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, plbl).text_size(11.0).font_medium().text_color(if sel { p.ink } else { p.secondary }).whitespace_nowrap())
                    );
                }
                entry = entry.child(tabs);
            }
            list = list.child(entry);
        }
        card_body = card_body.child(list);
    } else if st.loading {
        let sk_ws: f32[5] = [0.52, 0.66, 0.43, 0.59, 0.48];
        var sk = kui_ui::div(ui).id("workflow-loading").role(kgpui::Role.Status).w_full().px_pad(16.0).py_pad(10.0).flex_col().gap(4.0);
        for i in 0..5 {
            sk = sk.child(
                kui_ui::div(ui).w_full().h(34.0).flex_row().items_center().gap(9.0)
                    .child(kui_ui::div(ui).size(16.0).rounded(4.0).bg(p.line))
                    .child(kui_ui::div(ui).w_pct(sk_ws[i]).h(7.0).rounded(3.0).bg(p.line))
            );
        }
        card_body = card_body.child(sk);
    } else {
        // Empty trigger chooser
        var picker = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).flex_col().gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Choose a trigger", "选择触发器")).text_size(12.0).text_color(p.secondary));
        var box = kui_ui::div(ui).w_full().p(6.0).rounded(radius).border_1().border_color(p.line).bg(p.panel).flex_col().gap(3.0);
        for ci in 0..st.catalog.len {
            let cs = st.catalog[ci];
            if cs.kind != WorkflowKind.Trigger { continue; }
            box = box.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 200 + ci))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, cs.title_en, cs.title_zh))
                    .tab_index(0)
                    .w_full()
                    .h(34.0)
                    .px_pad(8.0)
                    .rounded(5.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(render_step_icon(ui, cs, p))
                    .child(kui_ui::text_el(ui, kui::tr(ui, cs.title_en, cs.title_zh)).flex_1().text_size(13.0).text_color(p.ink))
                    .child(kui_ui::text_el(ui, kind_label(ui, cs.kind)).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
            );
        }
        card_body = card_body.child(picker.child(box));
    }

    // Footer status + Add step button + optional popover catalog
    var total_ms: i64 = 0;
    var any_failed = false;
    var active_cnt: i64 = 0;
    var has_branch = false;
    for i in 0..st.steps.len {
        let s = st.steps[i];
        if s.kind == WorkflowKind.Branch { has_branch = true; }
        if step_is_active(st, s) {
            active_cnt += 1;
            if s.has_duration { total_ms += s.duration_ms; }
            if s.status == WorkflowStatus.Failed { any_failed = true; }
        }
    }
    var foot_buf: u8[..64] = [];
    if st.completed {
        set_u8_64(foot_buf, str(kui::tr(ui, "Run complete", "运行完成"), " · ", format_elapsed(total_ms)));
    } else if st.running {
        set_u8_64(foot_buf, kui::tr(ui, "Test run in progress", "正在测试运行"));
    } else if any_failed {
        set_u8_64(foot_buf, kui::tr(ui, "Run failed", "运行失败"));
    } else if st.simulated {
        set_u8_64(foot_buf, kui::tr(ui, "Simulated run", "模拟运行"));
    } else {
        set_u8_64(foot_buf, str(active_cnt, " ", kui::tr(ui, "steps", "个步骤")));
    }

    let add_lbl = if has_branch {
        str(kui::tr(ui, "Add to", "添加到"), " ", kui::tr(ui, st.paths[st.selected_path].label_en, st.paths[st.selected_path].label_zh))
    } else {
        str(kui::tr(ui, "Add step", "添加步骤"))
    };

    var footer = kui_ui::div(ui)
        .w_full()
        .min_h(44.0)
        .px_pad(12.0)
        .py_pad(5.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(kui_ui::text_el(ui, foot_buf).text_size(11.5).text_color(p.faint).whitespace_nowrap());

    if ready {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(add_id)
                .role(kgpui::Role.Button)
                .aria_label(add_lbl)
                .tab_index(0)
                .expanded(st.menu_open)
                .h(27.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(5.0)
                .bg(if st.menu_open { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Plus, 12.0, p.secondary))
                .child(kui_ui::text_el(ui, add_lbl).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );
    }

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(540.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(header)
        .child(card_body)
        .child(footer);

    if st.menu_open && ready {
        var menu = kui_ui::div(ui)
            .w_full()
            .p(8.0)
            .border_t_1()
            .border_color(p.line)
            .bg(p.stage)
            .flex_col()
            .gap(4.0);
        for ci in 0..st.catalog.len {
            let cs = st.catalog[ci];
            if cs.kind == WorkflowKind.Trigger { continue; }
            menu = menu.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 200 + ci))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, cs.title_en, cs.title_zh))
                    .tab_index(0)
                    .w_full()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(5.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(render_step_icon(ui, cs, p))
                    .child(kui_ui::text_el(ui, kui::tr(ui, cs.title_en, cs.title_zh)).flex_1().text_size(12.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, kind_label(ui, cs.kind)).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
            );
        }
        card = card.child(menu);
    }

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(scen_bar)
        .child(card)
}

var g_demo: AiWorkflow = AiWorkflow { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_workflow(g_demo);
    render(g_demo, ui)
}
