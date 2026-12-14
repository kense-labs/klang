namespace kui_agent_workbench;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// ---------------------------------------------------------------------------
// AgentWorkbench — Spatial 3-column workbench (User | Assistant | Files)
// wired to a 3-card connected Tools row (Gmail / Google Calendar / Google
// Drive) with orthogonal rounded PathBuilder connectors, live traveling pulse,
// step playbook controls, and click-to-inspect detail popovers.
// 1:1 port of upstream `registry/src/components/agent_workbench.rs`.
// ---------------------------------------------------------------------------

struct WorkbenchFact {
    label: const u8[:] = "",
    value: const u8[:] = "",
}

struct WorkbenchUser {
    name: const u8[:] = "Ryan Brooks",
    request: const u8[:] = "",
    request_zh: const u8[:] = "",
}

struct WorkbenchAgent {
    id: const u8[:] = "assistant",
    name: const u8[:] = "Assistant",
    name_zh: const u8[:] = "智能助手",
    subtitle: const u8[:] = "Works in your Google account",
    subtitle_zh: const u8[:] = "运行于你的 Google 账户",
    details: WorkbenchFact[..4] = [],
}

struct WorkbenchFile {
    id: const u8[:] = "",
    name: const u8[:] = "",
    meta: const u8[:] = "",
    meta_zh: const u8[:] = "",
    details: WorkbenchFact[..4] = [],
}

struct WorkbenchTool {
    id: const u8[:] = "",
    app: const u8[:] = "",
    name: const u8[:] = "",
    scope: const u8[:] = "",
    scope_zh: const u8[:] = "",
    last_action: const u8[:] = "",
    last_action_zh: const u8[:] = "",
    when: const u8[:] = "",
    when_zh: const u8[:] = "",
    details: WorkbenchFact[..4] = [],
}

struct WorkbenchStep {
    id: const u8[:] = "",
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    at: const u8[:] = "",
    file_id: const u8[:] = "",
    running: bool = false,
}

enum WorkbenchTarget {
    None,
    Agent,
    File,
    Tool,
}

enum AgentWorkbenchEvent {
    TargetInspected,
    StepAdvanced,
    LiveToggled,
    Reset,
}

struct CardSensor {
    x: f32 = 0.0,
    y: f32 = 0.0,
    w: f32 = 0.0,
    h: f32 = 0.0,
}

struct AgentWorkbench {
    id: const u8[:] = "agent-workbench",
    user: WorkbenchUser = WorkbenchUser { .. },
    agent: WorkbenchAgent = WorkbenchAgent { .. },
    files: WorkbenchFile[..4] = [],
    tools: WorkbenchTool[..4] = [],
    steps: WorkbenchStep[..6] = [],
    phase: i64 = 1,
    inspected: WorkbenchTarget = WorkbenchTarget.None,
    inspected_idx: i64 = 0,
    sensor: CardSensor = CardSensor { .. },
}

fn populate_default_workbench(wb: AgentWorkbench&) {
    wb.id = "agent-workbench";
    wb.user = WorkbenchUser {
        name: "Ryan Brooks",
        request: "Find 30 minutes with Marc next week and send him the Q4 budget before we meet.",
        request_zh: "下周帮我约 Marc 聊 30 分钟，并在会前把 Q4 预算表发给他。",
    };
    wb.agent = WorkbenchAgent {
        id: "assistant",
        name: "Assistant",
        name_zh: "智能助手",
        subtitle: "Works in your Google account",
        subtitle_zh: "运行于你的 Google 账户",
    };
    wb.agent.details.clear();
    wb.agent.details.push(WorkbenchFact { label: "Model", value: "Claude Sonnet 4.5" });
    wb.agent.details.push(WorkbenchFact { label: "Account", value: "ryan@lumen.co" });
    wb.agent.details.push(WorkbenchFact { label: "Guardrail", value: "Ask before external sends" });

    wb.files.clear();
    var f0 = WorkbenchFile { id: "budget", name: "budget-q4.xlsx", meta: "48 KB", meta_zh: "48 KB" };
    f0.details.push(WorkbenchFact { label: "Type", value: "Excel workbook" });
    f0.details.push(WorkbenchFact { label: "Sheets", value: "Summary, Headcount, Runway" });
    f0.details.push(WorkbenchFact { label: "Updated", value: "Today, 09:14" });
    wb.files.push(f0);

    var f1 = WorkbenchFile { id: "brief", name: "kickoff-brief.docx", meta: "6 pages", meta_zh: "6 页" };
    f1.details.push(WorkbenchFact { label: "Type", value: "Word document" });
    f1.details.push(WorkbenchFact { label: "Author", value: "Ryan Brooks" });
    f1.details.push(WorkbenchFact { label: "Updated", value: "Yesterday" });
    wb.files.push(f1);

    var f2 = WorkbenchFile { id: "contract", name: "vendor-contract.pdf", meta: "12 pages", meta_zh: "12 页" };
    f2.details.push(WorkbenchFact { label: "Type", value: "PDF document" });
    f2.details.push(WorkbenchFact { label: "Status", value: "Signed" });
    f2.details.push(WorkbenchFact { label: "Updated", value: "Nov 10" });
    wb.files.push(f2);

    wb.tools.clear();
    var t0 = WorkbenchTool {
        id: "gmail", app: "gmail", name: "Gmail",
        scope: "Read & send · ryan@lumen.co", scope_zh: "读取与发送 · ryan@lumen.co",
        last_action: "Sent the weekly digest", last_action_zh: "已发送每周摘要邮件",
        when: "2h ago", when_zh: "2 小时前",
    };
    t0.details.push(WorkbenchFact { label: "Account", value: "ryan@lumen.co" });
    t0.details.push(WorkbenchFact { label: "Permissions", value: "Read threads & send drafts" });
    t0.details.push(WorkbenchFact { label: "Rate limit", value: "60 sends / hr" });
    wb.tools.push(t0);

    var t1 = WorkbenchTool {
        id: "calendar", app: "google-calendar", name: "Google Calendar",
        scope: "Read & book · Work", scope_zh: "读取与预订 · 工作日历",
        last_action: "Moved the design review", last_action_zh: "已调整设计评审时间",
        when: "Yesterday", when_zh: "昨天",
    };
    t1.details.push(WorkbenchFact { label: "Calendar", value: "Work · America/New_York" });
    t1.details.push(WorkbenchFact { label: "Permissions", value: "Free/busy & hold slots" });
    t1.details.push(WorkbenchFact { label: "Default duration", value: "30 minutes" });
    wb.tools.push(t1);

    var t2 = WorkbenchTool {
        id: "drive", app: "google-drive", name: "Google Drive",
        scope: "Read · Q4 planning", scope_zh: "只读 · Q4 规划目录",
        last_action: "Found the Q3 report", last_action_zh: "已找到 Q3 季度报告",
        when: "Mon", when_zh: "周一",
    };
    t2.details.push(WorkbenchFact { label: "Folder", value: "Lumen / Q4 planning" });
    t2.details.push(WorkbenchFact { label: "Permissions", value: "Read-only access" });
    t2.details.push(WorkbenchFact { label: "Indexed", value: "142 files" });
    wb.tools.push(t2);

    wb.steps.clear();
    wb.steps.push(WorkbenchStep { id: "st0", text: "Reading Ryan's request", text_zh: "正在阅读 Ryan 的请求", at: "user", running: false });
    wb.steps.push(WorkbenchStep { id: "st1", text: "Reading budget-q4.xlsx", text_zh: "正在读取 budget-q4.xlsx", at: "files", file_id: "budget", running: true });
    wb.steps.push(WorkbenchStep { id: "st2", text: "Checking Marc's calendar availability", text_zh: "正在查询 Marc 下周的日历空档", at: "calendar", running: false });
    wb.steps.push(WorkbenchStep { id: "st3", text: "Checking Q4 folder access", text_zh: "正在核对 Q4 文件夹访问权限", at: "drive", running: false });
    wb.steps.push(WorkbenchStep { id: "st4", text: "Sending Q4 budget & Tue 14:00 invite", text_zh: "正在发送 Q4 预算与周二 14:00 邀请", at: "gmail", running: false });
}

fn draw_workbench_bus(ui: kui_ui::Ui&, w: f32, h: f32, active_tool_idx: i64, now: f32, line_c: kgpui::Hsla, active_c: kgpui::Hsla, surface_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = w * 0.5;
    let mid_y = h * 0.5;
    let x0 = w * 0.166;
    let x1 = w * 0.5;
    let x2 = w * 0.833;

    // 3 orthogonal routed bus wires from top center (Assistant) down to 3 tool columns
    var i: i64 = 0;
    while i < 3 {
        let tx = if i == 0 { x0 } else if i == 1 { x1 } else { x2 };
        let is_act = active_tool_idx == i;
        let col = if is_act { active_c } else { line_c };
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(cx, 3.0));
        pb.line_to(kui_ui::point(cx, mid_y));
        pb.line_to(kui_ui::point(tx, mid_y));
        pb.line_to(kui_ui::point(tx, h - 3.0));
        pb.stroke_into(dl, if is_act { 2.0 } else { 1.3 }, col, false);

        // Traveling pulse dot along active wire
        if is_act {
            let t = now * 0.85 - floor(now * 0.85);
            var px = cx;
            var py: f32 = 3.0;
            if t < 0.3 {
                let u = t / 0.3;
                py = 3.0 + (mid_y - 3.0) * u;
            } else if t < 0.7 {
                let u = (t - 0.3) / 0.4;
                px = cx + (tx - cx) * u;
                py = mid_y;
            } else {
                let u = (t - 0.7) / 0.3;
                px = tx;
                py = mid_y + (h - 3.0 - mid_y) * u;
            }
            var halo = kui_ui::PathBuilder { .. };
            halo.add_circle(px, py, 5.2, 14);
            halo.fill_into(dl, active_c.with_alpha(0.24));
            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(px, py, 2.8, 12);
            dot.fill_into(dl, active_c);
        }

        // Bottom hollow port
        var pbg = kui_ui::PathBuilder { .. };
        pbg.add_circle(tx, h - 3.5, 3.2, 12);
        pbg.fill_into(dl, surface_c);
        var pr = kui_ui::PathBuilder { .. };
        pr.add_circle(tx, h - 3.5, 3.2, 12);
        pr.stroke_into(dl, 1.5, col, true);

        i = i + 1;
    }

    // Top center hollow port
    var tbg = kui_ui::PathBuilder { .. };
    tbg.add_circle(cx, 3.5, 3.4, 12);
    tbg.fill_into(dl, surface_c);
    var tring = kui_ui::PathBuilder { .. };
    tring.add_circle(cx, 3.5, 3.4, 12);
    tring.stroke_into(dl, 1.5, if active_tool_idx >= 0 { active_c } else { line_c }, true);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn draw_side_link(ui: kui_ui::Ui&, w: f32, active: bool, now: f32, line_c: kgpui::Hsla, active_c: kgpui::Hsla, surface_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cy: f32 = 12.0;
    let col = if active { active_c } else { line_c };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(3.0, cy));
    pb.line_to(kui_ui::point(w - 3.0, cy));
    pb.stroke_into(dl, if active { 2.0 } else { 1.3 }, col, false);

    if active {
        let t = now * 0.9 - floor(now * 0.9);
        let px = 4.0 + (w - 8.0) * t;
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(px, cy, 2.8, 12);
        dot.fill_into(dl, active_c);
    }

    var p0 = kui_ui::PathBuilder { .. };
    p0.add_circle(3.5, cy, 3.0, 12);
    p0.fill_into(dl, surface_c);
    var r0 = kui_ui::PathBuilder { .. };
    r0.add_circle(3.5, cy, 3.0, 12);
    r0.stroke_into(dl, 1.4, col, true);

    var p1 = kui_ui::PathBuilder { .. };
    p1.add_circle(w - 3.5, cy, 3.0, 12);
    p1.fill_into(dl, surface_c);
    var r1 = kui_ui::PathBuilder { .. };
    r1.add_circle(w - 3.5, cy, 3.0, 12);
    r1.stroke_into(dl, 1.4, col, true);

    kui_ui::canvas_el(ui, w, 24.0, dl.vertices)
}

fn render(ui: kui_ui::Ui&, wb: AgentWorkbench&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State bitfield:
    // bits 0..2: phase (0..5; 5 = Done)
    // bits 3..4: insp_kind (0=None, 1=Agent, 2=File, 3=Tool)
    // bits 5..6: insp_idx (0..2)
    let sid = kui_ui::eid_hash(str(wb.id, "_state"));
    var phase: i64 = 1;
    var insp_kind: i64 = 0;
    var insp_idx: i64 = 0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 1;
        }
        phase = r.int_val & 7;
        insp_kind = (r.int_val >> 3) & 3;
        insp_idx = (r.int_val >> 5) & 3;
    }

    let eid_next = kui_ui::eid_hash(str(wb.id, "_next"));
    let eid_reset = kui_ui::eid_hash(str(wb.id, "_reset"));
    let eid_agent = kui_ui::eid_hash(str(wb.id, "_agent"));
    let eid_close = kui_ui::eid_hash(str(wb.id, "_close"));

    var dirty = false;
    if ui.was_clicked(eid_next) {
        if phase < 5 { phase = phase + 1; } else { phase = 0; }
        dirty = true;
    }
    if ui.was_clicked(eid_reset) {
        phase = 1;
        insp_kind = 0;
        dirty = true;
    }
    if ui.was_clicked(eid_agent) {
        if insp_kind == 1 { insp_kind = 0; } else { insp_kind = 1; insp_idx = 0; }
        dirty = true;
    }
    if ui.was_clicked(eid_close) {
        insp_kind = 0;
        dirty = true;
    }
    var fi: i64 = 0;
    while fi < wb.files.len {
        let feid = kui_ui::eid_hash(str(wb.id, "_file_", fi));
        if ui.was_clicked(feid) {
            if insp_kind == 2 && insp_idx == fi { insp_kind = 0; } else { insp_kind = 2; insp_idx = fi; }
            dirty = true;
        }
        fi = fi + 1;
    }
    var ti: i64 = 0;
    while ti < wb.tools.len {
        let teid = kui_ui::eid_hash(str(wb.id, "_tool_", ti));
        if ui.was_clicked(teid) {
            if insp_kind == 3 && insp_idx == ti { insp_kind = 0; } else { insp_kind = 3; insp_idx = ti; }
            dirty = true;
        }
        ti = ti + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (phase & 7) | ((insp_kind & 3) << 3) | ((insp_idx & 3) << 5);
    }

    wb.phase = phase;
    wb.inspected = match insp_kind {
        1 => WorkbenchTarget.Agent,
        2 => WorkbenchTarget.File,
        3 => WorkbenchTarget.Tool,
        _ => WorkbenchTarget.None,
    };
    wb.inspected_idx = insp_idx;

    let pulse = 0.5 + 0.5 * sin(now * 3.5);
    let is_done = phase >= 5;
    let user_link_active = phase == 0;
    let file_link_active = phase == 1;
    let active_tool_idx: i64 = if phase == 2 { 1 } else if phase == 3 { 2 } else if phase == 4 { 0 } else { -1 };

    // Top control strip
    var step_badge_buf: u8[..24] = [];
    let shown_step = if phase >= 5 { 5 } else { phase + 1 };
    step_badge_buf.append(str(shown_step, " / 5"));

    let top_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agent Workbench", "智能体工作台")).text_size(13.5).font_semibold().text_color(p.strong))
                .child(
                    kui_ui::div(ui)
                        .px_pad(7.0)
                        .py_pad(2.0)
                        .rounded(999.0)
                        .bg(if is_done { p.green.with_alpha(0.14) } else { p.blue.with_alpha(0.13) })
                        .child(kui_ui::text_el(ui, if is_done { kui::tr(ui, "Done", "已完成") } else { kui::tr(ui, "Working", "运行中") }).text_size(10.5).font_medium().text_color(if is_done { p.green } else { p.blue }).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui_ui::text_el(ui, step_badge_buf).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_next)
                        .flex_none()
                        .px_pad(9.0)
                        .py_pad(4.5)
                        .rounded(7.0)
                        .bg(p.blue)
                        .flex_row()
                        .items_center()
                        .gap(4.5)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Play, 10.5, kgpui::white()))
                        .child(kui_ui::text_el(ui, if is_done { kui::tr(ui, "Restart", "重新开始") } else { kui::tr(ui, "Next step", "下一步") }).text_size(11.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_reset)
                        .flex_none()
                        .size(26.0)
                        .rounded(7.0)
                        .bg(if ui.is_hovered(eid_reset) { p.hover } else { p.chip })
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.ink))
                )
        );

    // Column 1: User Request Card
    let user_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .p(12.0)
        .rounded(10.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if user_link_active { p.blue } else { p.line })
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_person_avatar(ui, wb.user.name, 26.0, false, kui::ProPresence.Online))
                .child(kui_ui::text_el(ui, wb.user.name).text_size(12.5).font_semibold().text_color(p.strong))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, wb.user.request, wb.user.request_zh))
                .text_size(11.5)
                .text_color(p.ink)
        );

    // Column 2: Central Assistant Card (with 3-row live work log)
    var log_col = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    let win_start = if phase >= 3 { phase - 2 } else { 0 };
    var si: i64 = win_start;
    var shown: i64 = 0;
    while si < wb.steps.len && shown < 3 {
        let stp .= wb.steps[si];
        let st_done = si < phase;
        let st_run = si == phase && !is_done;
        let dot_c = if st_done { p.green } else if st_run { p.blue } else { p.faint };
        log_col = log_col.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).flex_none().size(6.0).rounded(999.0).bg(dot_c.with_alpha(if st_run { 0.55 + 0.45 * pulse } else { 0.9 })))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, stp.text, stp.text_zh))
                        .text_size(11.0)
                        .text_color(if st_run { p.strong } else if st_done { p.ink } else { p.faint })
                )
        );
        si = si + 1;
        shown = shown + 1;
    }

    let agent_card = kui_ui::div(ui)
        .id_u64(eid_agent)
        .flex_1()
        .min_w(0.0)
        .p(12.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(if insp_kind == 1 { p.blue } else { p.line_strong })
        .flex_col()
        .gap(9.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_agent_avatar(ui, "claude assistant", 26.0))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, wb.agent.name, wb.agent.name_zh)).text_size(12.5).font_semibold().text_color(p.strong))
                                .child(kui_ui::text_el(ui, kui::tr(ui, wb.agent.subtitle, wb.agent.subtitle_zh)).text_size(10.0).text_color(p.muted))
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(8.0)
                .rounded(7.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .child(log_col)
        );

    // Column 3: Uploaded Files Card
    var files_rows = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    var fli: i64 = 0;
    while fli < wb.files.len {
        let fl .= wb.files[fli];
        let feid = kui_ui::eid_hash(str(wb.id, "_file_", fli));
        let is_reading = phase == 1 && fli == 0;
        let is_read = phase > 1 && fli == 0;
        let is_insp = insp_kind == 2 && insp_idx == fli;
        let badge_txt: const u8[:] = if is_reading {
            kui::tr(ui, "Reading", "读取中")
        } else if is_read {
            kui::tr(ui, "Read", "已读取")
        } else {
            kui::tr(ui, fl.meta, fl.meta_zh)
        };
        let badge_c = if is_reading { p.blue } else if is_read { p.green } else { p.muted };

        files_rows = files_rows.child(
            kui_ui::div(ui)
                .id_u64(feid)
                .w_full()
                .px_pad(8.0)
                .py_pad(5.5)
                .rounded(7.0)
                .bg(if is_reading || is_insp { p.blue.with_alpha(0.10) } else if ui.is_hovered(feid) { p.hover } else { p.card })
                .border_1()
                .border_color(if is_reading || is_insp { p.blue.with_alpha(0.35) } else { p.line })
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, fl.name).text_size(11.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, badge_txt).text_size(10.0).text_color(badge_c).whitespace_nowrap())
        );
        fli = fli + 1;
    }

    var fcnt_buf: u8[..24] = [];
    if is_zh { fcnt_buf.append(str(wb.files.len, " 个文件")); } else { fcnt_buf.append(str(wb.files.len, " files")); }

    let files_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .p(12.0)
        .rounded(10.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if file_link_active { p.blue } else { p.line })
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 13.0, p.amber))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Uploaded files", "已上传文件")).text_size(12.0).font_semibold().text_color(p.strong))
                )
                .child(kui_ui::text_el(ui, fcnt_buf).text_size(10.5).text_color(p.faint).whitespace_nowrap())
        )
        .child(files_rows);

    let top_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(user_card)
        .child(draw_side_link(ui, 26.0, user_link_active, now, p.line_strong, p.blue, p.card))
        .child(agent_card)
        .child(draw_side_link(ui, 26.0, file_link_active, now, p.line_strong, p.blue, p.card))
        .child(files_card);

    // Bottom 3-card Tools Row
    var tools_row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(10.0);
    var tli: i64 = 0;
    while tli < wb.tools.len {
        let tl .= wb.tools[tli];
        let teid = kui_ui::eid_hash(str(wb.id, "_tool_", tli));
        let is_calling = active_tool_idx == tli;
        let is_used = (tli == 1 && phase > 2) || (tli == 2 && phase > 3) || (tli == 0 && phase > 4);
        let is_insp = insp_kind == 3 && insp_idx == tli;

        let pill_lbl: const u8[:] = if is_calling {
            kui::tr(ui, "Calling", "调用中")
        } else if is_used {
            kui::tr(ui, "Used", "已使用")
        } else {
            kui::tr(ui, "Ready", "就绪")
        };
        let pill_c = if is_calling { p.blue } else if is_used { p.green } else { p.muted };

        let tcard = kui_ui::div(ui)
            .id_u64(teid)
            .flex_1()
            .min_w(0.0)
            .p(11.0)
            .rounded(10.0)
            .bg(if is_calling || is_insp { p.blue.with_alpha(0.06) } else { p.subtle })
            .border_1()
            .border_color(if is_calling || is_insp { p.blue } else { p.line })
            .flex_col()
            .gap(7.0)
            .cursor_pointer()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .items_center()
                            .gap(7.0)
                            .child(kui::pro_app_tile(ui, tl.app, 22.0))
                            .child(kui_ui::text_el(ui, tl.name).text_size(12.0).font_semibold().text_color(p.strong))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .px_pad(6.5)
                            .py_pad(2.0)
                            .rounded(999.0)
                            .bg(pill_c.with_alpha(0.13))
                            .child(kui_ui::text_el(ui, pill_lbl).text_size(10.0).font_medium().text_color(pill_c).whitespace_nowrap())
                    )
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, tl.scope, tl.scope_zh)).text_size(10.5).text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(5.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, tl.last_action, tl.last_action_zh)).text_size(10.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, tl.when, tl.when_zh)).text_size(10.0).text_color(p.faint).whitespace_nowrap())
            );
        tools_row = tools_row.child(tcard);
        tli = tli + 1;
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(740.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .flex_col()
                .items_center()
                .gap(0.0)
                .child(top_row)
                .child(draw_workbench_bus(ui, 680.0, 38.0, active_tool_idx, now, p.line_strong, p.blue, p.card))
                .child(tools_row)
        );

    // Click-to-inspect detail drawer (Agent, File, or Tool)
    if insp_kind != 0 {
        var det_title: const u8[:] = "";
        var det_sub: const u8[:] = "";
        var facts_row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);

        if insp_kind == 1 {
            det_title = kui::tr(ui, wb.agent.name, wb.agent.name_zh);
            det_sub = kui::tr(ui, wb.agent.subtitle, wb.agent.subtitle_zh);
            var di: i64 = 0;
            while di < wb.agent.details.len {
                let fc .= wb.agent.details[di];
                facts_row = facts_row.child(
                    kui_ui::div(ui).flex_1().min_w(0.0).p(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, fc.label).text_size(10.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, fc.value).text_size(11.5).font_medium().text_color(p.strong))
                );
                di = di + 1;
            }
        } else if insp_kind == 2 && insp_idx < wb.files.len {
            let fl .= wb.files[insp_idx];
            det_title = fl.name;
            det_sub = kui::tr(ui, fl.meta, fl.meta_zh);
            var di: i64 = 0;
            while di < fl.details.len {
                let fc .= fl.details[di];
                facts_row = facts_row.child(
                    kui_ui::div(ui).flex_1().min_w(0.0).p(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, fc.label).text_size(10.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, fc.value).text_size(11.5).font_medium().text_color(p.strong))
                );
                di = di + 1;
            }
        } else if insp_kind == 3 && insp_idx < wb.tools.len {
            let tl .= wb.tools[insp_idx];
            det_title = tl.name;
            det_sub = kui::tr(ui, tl.scope, tl.scope_zh);
            var di: i64 = 0;
            while di < tl.details.len {
                let fc .= tl.details[di];
                facts_row = facts_row.child(
                    kui_ui::div(ui).flex_1().min_w(0.0).p(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, fc.label).text_size(10.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, fc.value).text_size(11.5).font_medium().text_color(p.strong))
                );
                di = di + 1;
            }
        }

        let drawer = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .py_pad(12.0)
            .border_t_1()
            .border_color(p.line)
            .bg(p.subtle)
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui_ui::text_el(ui, det_title).text_size(12.5).font_semibold().text_color(p.strong))
                            .child(kui_ui::text_el(ui, det_sub).text_size(11.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, str("· ", kui::tr(ui, "For this request", "本次请求记录"))).text_size(11.0).text_color(p.blue))
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_close)
                            .size(24.0)
                            .rounded(6.0)
                            .bg(if ui.is_hovered(eid_close) { p.hover } else { p.chip })
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                    )
            )
            .child(facts_row);
        card = card.child(drawer);
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var wb = AgentWorkbench { .. };
    populate_default_workbench(wb);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, wb))
}
