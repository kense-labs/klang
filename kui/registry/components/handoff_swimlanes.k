// HandoffSwimlanes — Process swimlane diagram across people, agents, and tools with live handoff pulses and gate approvals.
// Direct pure-K port of upstream KUI `registry/src/components/handoff_swimlanes.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("handoff-swimlanes").

namespace kui_handoff_swimlanes;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let VERCEL_MARK_SVG: const u8[:] = "<path d=\"M12 3.5 22 20.5H2z\" fill=\"currentColor\"></path>";
let CROSS_TINY_SVG: const u8[:] = "<path d=\"M7 7l10 10M17 7 7 17\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-linecap=\"round\"></path>";
let GATE_ASK_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"2.6\" fill=\"currentColor\"></circle>";
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let LANE_H: f32 = 54.0;
let TASK_H: f32 = 36.0;
let GATE_HIT: f32 = 26.0;
let EVENT_SIDE: f32 = 18.0;
let CANVAS_W: f32 = 716.0;
let LABEL_W: f32 = 108.0;
let TAU: f32 = 6.2831853;

enum SwimLaneKind {
    Person,
    Agent,
    Tool,
}

enum SwimLaneTone {
    Blue,
    Purple,
    Cyan,
    Green,
    Amber,
    Neutral,
}

struct SwimLane {
    id: u8[..16],
    name: u8[..32],
    name_zh: u8[..32],
    kind: SwimLaneKind,
    role: u8[..32],
    role_zh: u8[..32],
    logo: u8[..16],
    tone: SwimLaneTone,
    description: u8[..128],
    description_zh: u8[..128],
}

enum SwimTaskKind {
    Task,
    Gate,
    Start,
    End,
}

enum SwimTaskStatus {
    Queued,
    Active,
    Waiting,
    Done,
    Failed,
    Skipped,
}

struct SwimTask {
    id: u8[..16],
    lane_idx: i64,
    title: u8[..40],
    title_zh: u8[..40],
    status: SwimTaskStatus,
    kind: SwimTaskKind,
    pred0: i64,
    pred1: i64,
    col: i64,
    duration: u8[..12],
    detail: u8[..140],
    detail_zh: u8[..140],
}

enum SwimSelection {
    None,
    Task,
    Lane,
}

enum HandoffSwimlanesEvent {
    Select,
    Approve,
    Reject,
    Advance,
}

struct PlacedNode {
    task_idx: i64,
    lane_idx: i64,
    col: i64,
    x_left: f32,
    x_right: f32,
    x_center: f32,
    y_center: f32,
}

enum EdgeVisualState {
    Done,
    Live,
    Next,
}

struct SwimGraph {
    nodes: PlacedNode[..10],
    col_count: i64,
}

struct HandoffSwimlanes {
    sel_kind: SwimSelection,
    sel_idx: i64,
    phase: i64, // 0=initial(approve waiting, docs active), 1=approved(deploy active), 2=shipped(all done), 3=rejected(approve failed, deploy/end skipped)
    docs_done: bool,
}

fn tone_color(tone: SwimLaneTone, kind: SwimLaneKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Person => p.ink,
        Tool => p.muted,
        Agent => match tone {
            Blue => if p.dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.88) } else { kgpui::hsla(214.0 / 360.0, 1.0, 0.45, 0.82) },
            Purple => p.purple.opacity(0.88),
            Cyan => p.cyan.opacity(0.88),
            Green => p.green.opacity(0.92),
            Amber => p.amber.opacity(0.90),
            Neutral => p.ink,
        },
    }
}

fn status_label(ui: const kui_ui::Ui&, st: SwimTaskStatus) -> const u8[:] {
    match st {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Active => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Waiting for you", "待你确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Skipped => kui::tr(ui, "Skipped", "已跳过"),
    }
}

fn make_lane(
    id: const u8[:],
    name: const u8[:],
    name_zh: const u8[:],
    kind: SwimLaneKind,
    role: const u8[:],
    role_zh: const u8[:],
    logo: const u8[:],
    tone: SwimLaneTone,
    desc: const u8[:],
    desc_zh: const u8[:],
) -> SwimLane {
    var b_id: u8[..16] = []; b_id.append(id);
    var b_nm: u8[..32] = []; b_nm.append(name);
    var b_nz: u8[..32] = []; b_nz.append(name_zh);
    var b_rl: u8[..32] = []; b_rl.append(role);
    var b_rz: u8[..32] = []; b_rz.append(role_zh);
    var b_lg: u8[..16] = []; b_lg.append(logo);
    var b_ds: u8[..128] = []; b_ds.append(desc);
    var b_dz: u8[..128] = []; b_dz.append(desc_zh);
    SwimLane {
        id: b_id, name: b_nm, name_zh: b_nz, kind: kind,
        role: b_rl, role_zh: b_rz, logo: b_lg, tone: tone,
        description: b_ds, description_zh: b_dz,
    }
}

fn default_swim_lanes() -> SwimLane[..6] {
    var out: SwimLane[..6] = [];
    out.push(make_lane(
        "you", "You", "你", SwimLaneKind.Person, "Owner", "负责人", "", SwimLaneTone.Neutral,
        "Starts the run, reviews release risk at human gates, and signs off production deploys.",
        "发起任务运行，在人工审批门把控发布风险并确认生产环境上线。",
    ));
    out.push(make_lane(
        "planner", "Planner", "规划智能体", SwimLaneKind.Agent, "Splits the work", "拆解任务", "claude", SwimLaneTone.Blue,
        "Breaks incoming requests into parallel code, test, and changelog workstreams.",
        "将需求拆解为并行的代码修复、测试验证与更新日志分支。",
    ));
    out.push(make_lane(
        "coder", "Coder", "编码智能体", SwimLaneKind.Agent, "Writes code", "编写代码", "gpt", SwimLaneTone.Purple,
        "Patches billing rounding logic, updates unit tests, and opens pull requests.",
        "修复账单舍入逻辑、补充回归测试并提交拉取请求。",
    ));
    out.push(make_lane(
        "writer", "Writer", "文档智能体", SwimLaneKind.Agent, "Docs & changelog", "文档与日志", "claude", SwimLaneTone.Cyan,
        "Drafts customer-facing changelog entries and migration notes alongside code changes.",
        "同步撰写面向用户的版本更新说明与接口变更记录。",
    ));
    out.push(make_lane(
        "reviewer", "Reviewer", "审查智能体", SwimLaneKind.Agent, "Reviews PRs", "审查 PR", "gemini", SwimLaneTone.Green,
        "Verifies invoice math edge cases, tax totals, and test coverage before human sign-off.",
        "在人工审批前核验发票精度边界、税额汇总与测试覆盖率。",
    ));
    out.push(make_lane(
        "vercel", "Vercel", "Vercel", SwimLaneKind.Tool, "Deploys", "生产部署", "vercel", SwimLaneTone.Neutral,
        "Builds and promotes the approved release artifact to production edge regions.",
        "在人工放行后构建并将制品发布至生产边缘节点。",
    ));
    out
}

fn make_task(
    id: const u8[:],
    lane_idx: i64,
    title: const u8[:],
    title_zh: const u8[:],
    status: SwimTaskStatus,
    kind: SwimTaskKind,
    pred0: i64,
    pred1: i64,
    col: i64,
    dur: const u8[:],
    detail: const u8[:],
    detail_zh: const u8[:],
) -> SwimTask {
    var b_id: u8[..16] = []; b_id.append(id);
    var b_ti: u8[..40] = []; b_ti.append(title);
    var b_tz: u8[..40] = []; b_tz.append(title_zh);
    var b_du: u8[..12] = []; b_du.append(dur);
    var b_dt: u8[..140] = []; b_dt.append(detail);
    var b_dz: u8[..140] = []; b_dz.append(detail_zh);
    SwimTask {
        id: b_id, lane_idx: lane_idx, title: b_ti, title_zh: b_tz,
        status: status, kind: kind, pred0: pred0, pred1: pred1, col: col,
        duration: b_du, detail: b_dt, detail_zh: b_dz,
    }
}

fn build_swim_tasks(phase: i64, docs_done: bool) -> SwimTask[..8] {
    let docs_st = if docs_done || phase == 1 || phase == 2 { SwimTaskStatus.Done } else { SwimTaskStatus.Active };
    let docs_dur: const u8[:] = if docs_st == SwimTaskStatus.Done { "12s" } else { "9s" };
    let app_st = if phase == 1 || phase == 2 {
        SwimTaskStatus.Done
    } else if phase == 3 {
        SwimTaskStatus.Failed
    } else {
        SwimTaskStatus.Waiting
    };
    let app_dur: const u8[:] = if app_st == SwimTaskStatus.Done { "2s" } else { "" };
    let dep_st = if phase == 2 {
        SwimTaskStatus.Done
    } else if phase == 1 {
        SwimTaskStatus.Active
    } else if phase == 3 {
        SwimTaskStatus.Skipped
    } else {
        SwimTaskStatus.Queued
    };
    let dep_dur: const u8[:] = if dep_st == SwimTaskStatus.Done { "15s" } else { "" };
    let end_st = if phase == 2 {
        SwimTaskStatus.Done
    } else if phase == 3 {
        SwimTaskStatus.Skipped
    } else {
        SwimTaskStatus.Queued
    };

    var out: SwimTask[..8] = [];
    out.push(make_task(
        "start", 0, "Ship the billing fix", "发布账单精度修复",
        SwimTaskStatus.Done, SwimTaskKind.Start, -1, -1, 0, "",
        "Triggered from #billing-ops after multi-currency cent rounding drifted by $0.01.",
        "源于多币种分位舍入偏差 $0.01 的线上修复请求。",
    ));
    out.push(make_task(
        "plan", 1, "Split into tasks", "拆解并行子任务",
        SwimTaskStatus.Done, SwimTaskKind.Task, 0, -1, 1, "14s",
        "Split into parallel invoice patch and changelog tracks, converging at deploy approval.",
        "拆分为账单补丁与更新日志两条并行轨道，并在部署审批门汇合。",
    ));
    out.push(make_task(
        "fix", 2, "Fix invoice rounding", "修复发票分位舍入",
        SwimTaskStatus.Done, SwimTaskKind.Task, 1, -1, 2, "19s",
        "Switched line-item tax aggregation to banker's rounding and added 12 currency fixtures.",
        "将税额聚合切换为银行家舍入法并新增 12 组多币种回归用例。",
    ));
    out.push(make_task(
        "docs", 3, "Draft the changelog", "撰写更新日志",
        docs_st, SwimTaskKind.Task, 1, -1, 2, docs_dur,
        "Summarizing the invoice rounding fix for the October billing release notes.",
        "正在整理十月账单版本说明中的舍入修复摘要。",
    ));
    out.push(make_task(
        "review", 4, "Review PR #482", "审查 PR #482",
        SwimTaskStatus.Done, SwimTaskKind.Task, 2, -1, 3, "11s",
        "All 148 billing checks green; zero regressions across USD, EUR, and JPY invoices.",
        "全部 148 项账单测试通过，USD、EUR 与 JPY 发票零回归。",
    ));
    out.push(make_task(
        "approve", 0, "Approve deploy", "批准上线",
        app_st, SwimTaskKind.Gate, 4, -1, 4, app_dur,
        "PR #482 passed automated review. Approve to promote build #914 to Vercel production.",
        "PR #482 已通过自动审查。批准后将构建 #914 发布至 Vercel 生产环境。",
    ));
    out.push(make_task(
        "deploy", 5, "Deploy to production", "部署至生产环境",
        dep_st, SwimTaskKind.Task, 5, 3, 5, dep_dur,
        "Promotes build #914 across global regions and verifies health checks.",
        "在审批通过与日志就绪后将构建 #914 推送至生产集群。",
    ));
    out.push(make_task(
        "end", 0, "Shipped", "已上线",
        end_st, SwimTaskKind.End, 6, -1, 6, "",
        "Billing hotfix is live in production and release notes are published.",
        "账单热修复已在生产环境生效并同步发布版本说明。",
    ));
    out
}

fn layout_swim_graph(tasks: const SwimTask[:]) -> SwimGraph {
    // Column widths across cols 0..6 (fits cleanly inside 716px total width)
    let col_w: f32[7] = [EVENT_SIDE, 94.0, 102.0, 94.0, GATE_HIT, 102.0, EVENT_SIDE];
    let gap_x: f32 = 22.0;
    var col_x: f32[7] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var cur = LABEL_W + 10.0;
    for c in 0..7 {
        col_x[c] = cur;
        cur += col_w[c] + gap_x;
    }

    var nodes: PlacedNode[..10] = [];
    for i in 0..tasks.len {
        let t = tasks[i];
        let nw = match t.kind {
            Start => EVENT_SIDE,
            End => EVENT_SIDE,
            Gate => GATE_HIT,
            Task => col_w[t.col],
        };
        let cx = col_x[t.col] + col_w[t.col] * 0.5;
        let cy = t.lane_idx * LANE_H + LANE_H * 0.5;
        nodes.push(PlacedNode {
            task_idx: i,
            lane_idx: t.lane_idx,
            col: t.col,
            x_left: cx - nw * 0.5,
            x_right: cx + nw * 0.5,
            x_center: cx,
            y_center: cy,
        });
    }
    SwimGraph { nodes: nodes, col_count: 7 }
}

fn paint_orth_edge(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    state: EdgeVisualState,
    col: kgpui::Hsla,
    pulse_phase: f32,
    rm: bool,
    box_surface: kgpui::Hsla,
    draw_dot: bool,
) {
    let tip_x = x1;
    let end_x = max(x0 + 2.0, x1 - 4.5);
    let mid_x = (x0 + end_x) * 0.5;

    if state == EdgeVisualState.Next {
        // Crisp dashed orthogonal connector
        let pts_x: f32[4] = [x0, mid_x, mid_x, end_x];
        let pts_y: f32[4] = [y0, y0, y1, y1];
        for s in 0..3 {
            let ax = pts_x[s]; let ay = pts_y[s];
            let bx = pts_x[s + 1]; let by = pts_y[s + 1];
            let dx = bx - ax; let dy = by - ay;
            let slen = sqrt(dx * dx + dy * dy);
            if slen < 0.5 { continue; }
            var d: f32 = 0.0;
            while d < slen {
                let d1 = min(slen, d + 4.0);
                let t0 = d / slen; let t1 = d1 / slen;
                pb.reset();
                pb.move_to(kui_ui::point(ax + dx * t0, ay + dy * t0));
                pb.line_to(kui_ui::point(ax + dx * t1, ay + dy * t1));
                pb.stroke_into(dl, 1.4, col, true);
                d += 8.0;
            }
        }
    } else {
        pb.reset();
        pb.move_to(kui_ui::point(x0, y0));
        pb.line_to(kui_ui::point(mid_x, y0));
        pb.line_to(kui_ui::point(mid_x, y1));
        pb.line_to(kui_ui::point(end_x, y1));
        pb.stroke_into(dl, 1.55, col, true);

        // Live traveling pulse dot along orthogonal path
        if state == EdgeVisualState.Live && !rm {
            let l1 = abs(mid_x - x0);
            let l2 = abs(y1 - y0);
            let l3 = abs(end_x - mid_x);
            let tot = max(1.0, l1 + l2 + l3);
            let target = pulse_phase * tot;
            var px = x0;
            var py = y0;
            if target <= l1 {
                let u = if l1 > 0.1 { target / l1 } else { 0.0 };
                px = x0 + (mid_x - x0) * u;
                py = y0;
            } else if target <= l1 + l2 {
                let u = if l2 > 0.1 { (target - l1) / l2 } else { 0.0 };
                px = mid_x;
                py = y0 + (y1 - y0) * u;
            } else {
                let u = if l3 > 0.1 { (target - l1 - l2) / l3 } else { 0.0 };
                px = mid_x + (end_x - mid_x) * u;
                py = y1;
            }
            pb.reset();
            pb.add_circle(px, py, 3.0, 12);
            pb.fill_into(dl, col.opacity(1.0));
        }
    }

    // Arrowhead
    pb.reset();
    pb.move_to(kui_ui::point(tip_x - 6.0, y1 - 3.5));
    pb.line_to(kui_ui::point(tip_x, y1));
    pb.line_to(kui_ui::point(tip_x - 6.0, y1 + 3.5));
    pb.close();
    pb.fill_into(dl, col);

    if draw_dot {
        pb.reset();
        pb.add_circle(x0, y0, 3.0, 10);
        pb.fill_into(dl, box_surface);
        pb.reset();
        pb.add_circle(x0, y0, 3.0, 10);
        pb.stroke_into(dl, 1.4, col, true);
    }
}

fn paint_diamond(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32,
    cy: f32,
    half: f32,
    fill_c: kgpui::Hsla,
    stroke_c: kgpui::Hsla,
    stroke_w: f32,
) {
    pb.reset();
    pb.move_to(kui_ui::point(cx, cy - half));
    pb.line_to(kui_ui::point(cx + half, cy));
    pb.line_to(kui_ui::point(cx, cy + half));
    pb.line_to(kui_ui::point(cx - half, cy));
    pb.close();
    if fill_c.a > 0.001 {
        pb.fill_into(dl, fill_c);
    }
    if stroke_w > 0.1 {
        pb.reset();
        pb.move_to(kui_ui::point(cx, cy - half));
        pb.line_to(kui_ui::point(cx + half, cy));
        pb.line_to(kui_ui::point(cx, cy + half));
        pb.line_to(kui_ui::point(cx - half, cy));
        pb.close();
        pb.stroke_into(dl, stroke_w, stroke_c, true);
    }
}

fn render_lane_mark(ui: kui_ui::Ui&, p: kui::ProPalette, lane: SwimLane, sz: f32) -> kui_ui::El {
    let side = max(16.0, sz);
    match lane.kind {
        Person => kui::pro_person_avatar(ui, lane.name, side),
        Agent => kui::pro_agent_avatar(ui, lane.logo, side),
        Tool => kui_ui::div(ui)
            .size(side)
            .flex_none()
            .rounded(6.0)
            .bg(p.logo_tile)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_svg(ui, VERCEL_MARK_SVG, max(10.0, side * 0.56), 24.0, p.ink)),
    }
}

fn render_status_chip(ui: kui_ui::Ui&, p: kui::ProPalette, st: SwimTaskStatus) -> kui_ui::El {
    let bg = match st {
        Active => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg = match st {
        Active => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };
    var chip = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(bg)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.5);
    if st == SwimTaskStatus.Done {
        chip = chip.child(kui::pro_svg(ui, SVG_CHECK, 11.0, 16.0, fg));
    }
    chip.child(kui_ui::text_el(ui, status_label(ui, st)).text_size(11.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_handoff_swimlanes(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "hsw-st");
    let eid_reset = kui_ui::eid_child(base, "hsw-reset");
    let eid_close = kui_ui::eid_child(base, "hsw-close");
    let eid_approve = kui_ui::eid_child(base, "hsw-approve");
    let eid_reject = kui_ui::eid_child(base, "hsw-reject");
    let eid_advance = kui_ui::eid_child(base, "hsw-advance");
    let eid_lane_base = kui_ui::eid_child(base, "hsw-lane");
    let eid_node_base = kui_ui::eid_child(base, "hsw-node");

    let lanes = default_swim_lanes();
    let now_t = kui_ui::now_secs();

    // Retained state: int_val = phase (0..3), bool_val = docs_done, float_val = sel_kind (0=None,1=Task,2=Lane), float_val2 = sel_idx
    var phase: i64 = 0;
    var docs_done = false;
    var sel_kind_i: i64 = 0;
    var sel_idx: i64 = -1;
    {
        let st .= ui.state_of(eid_state);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.bool_val = false;
            st.float_val = 0.0;
            st.float_val2 = -1.0;
        }
        phase = st.int_val;
        docs_done = st.bool_val;
        sel_kind_i = st.float_val as i64;
        sel_idx = st.float_val2 as i64;
    }

    // Handle interactions
    if ui.was_clicked(eid_reset) {
        phase = 0;
        docs_done = false;
        sel_kind_i = 0;
        sel_idx = -1;
    }
    if ui.was_clicked(eid_close) {
        sel_kind_i = 0;
        sel_idx = -1;
    }
    if ui.was_clicked(eid_approve) {
        phase = 1;
        docs_done = true;
        sel_kind_i = 0;
        sel_idx = -1;
    }
    if ui.was_clicked(eid_reject) {
        phase = 3;
        sel_kind_i = 0;
        sel_idx = -1;
    }
    if ui.was_clicked(eid_advance) {
        if sel_kind_i == 1 && sel_idx == 3 {
            docs_done = true;
        } else if sel_kind_i == 1 && sel_idx == 5 && phase == 3 {
            phase = 0;
        } else if sel_kind_i == 1 && sel_idx == 6 && phase == 1 {
            phase = 2;
        }
        sel_kind_i = 0;
        sel_idx = -1;
    }

    for li in 0..lanes.len {
        if ui.was_clicked(kui_ui::eid_index(eid_lane_base, li)) {
            if sel_kind_i == 2 && sel_idx == li {
                sel_kind_i = 0;
                sel_idx = -1;
            } else {
                sel_kind_i = 2;
                sel_idx = li;
            }
        }
    }
    for ti in 0..8 {
        if ui.was_clicked(kui_ui::eid_index(eid_node_base, ti)) {
            if sel_kind_i == 1 && sel_idx == ti {
                sel_kind_i = 0;
                sel_idx = -1;
            } else {
                sel_kind_i = 1;
                sel_idx = ti;
            }
        }
    }

    // Save state
    {
        let st .= ui.state_of(eid_state);
        st.int_val = phase;
        st.bool_val = docs_done;
        st.float_val = sel_kind_i;
        st.float_val2 = sel_idx;
    }

    let tasks = build_swim_tasks(phase, docs_done);
    let graph = layout_swim_graph(tasks);

    // Overall run status & step counts (excluding Start/End)
    var done_count: i64 = 0;
    var total_count: i64 = 0;
    var has_failed = false;
    var has_waiting = false;
    var has_active = false;
    for i in 0..tasks.len {
        let t = tasks[i];
        if t.kind == SwimTaskKind.Start || t.kind == SwimTaskKind.End { continue; }
        total_count += 1;
        match t.status {
            Done => { done_count += 1; },
            Failed => { has_failed = true; },
            Waiting => { has_waiting = true; },
            Active => { has_active = true; },
            _ => {},
        }
    }
    let run_status = if has_failed {
        SwimTaskStatus.Failed
    } else if has_waiting {
        SwimTaskStatus.Waiting
    } else if has_active {
        SwimTaskStatus.Active
    } else {
        SwimTaskStatus.Done
    };

    let has_motion = run_status == SwimTaskStatus.Active || run_status == SwimTaskStatus.Waiting;
    if has_motion && !rm {
        ui.request_animation_frame();
    }

    let pulse_raw = (now_t / 1.55) as f32;
    let pulse_phase = pulse_raw - floor(pulse_raw);
    let ask_breath: f32 = if rm { 0.0 } else { 0.5 + 0.5 * sin((now_t as f32 / 2.0) * TAU) };
    let dot_alpha: f32 = if rm { 1.0 } else { 0.45 + 0.55 * (0.5 + 0.5 * cos((now_t as f32 / 1.6) * TAU)) };

    let card_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let box_surface = if p.dark { kui_ui::rgb(0x2c2c2f) } else { kui_ui::rgb(0xffffff) };
    let edge_done = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.30) };
    let edge_next = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.18) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.18) };

    // 1. Header
    let state_bg = match run_status {
        Active => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let state_fg = match run_status {
        Active => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.text,
    };
    let show_pulse_dot = run_status == SwimTaskStatus.Active || run_status == SwimTaskStatus.Waiting;
    let show_reset = phase != 0 || docs_done;

    var cnt_buf: u8[..24] = [];
    format(cnt_buf, done_count, " ", kui::tr(ui, "of", "/"), " ", total_count);

    var hdr_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
    if show_reset {
        hdr_right = hdr_right.child(
            kui_ui::div(ui)
                .id_u64(eid_reset).cursor_pointer().h(24.0).px_pad(8.0).rounded(6.0)
                .bg(card_surface).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_none().flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重放")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }
    hdr_right = hdr_right.child(
        kui_ui::text_el(ui, cnt_buf).text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap()
    );

    var status_pill = kui_ui::div(ui)
        .h(20.0).px_pad(7.0).rounded(5.0).bg(state_bg).flex_none().flex_row().items_center().gap(5.0);
    if show_pulse_dot {
        status_pill = status_pill.child(kui_ui::div(ui).size(6.0).rounded_full().bg(state_fg.opacity(dot_alpha)));
    } else if run_status == SwimTaskStatus.Done {
        status_pill = status_pill.child(kui::pro_svg(ui, SVG_CHECK, 11.5, 16.0, state_fg));
    }
    status_pill = status_pill.child(
        kui_ui::text_el(ui, status_label(ui, run_status)).text_size(11.5).font_medium().text_color(state_fg).whitespace_nowrap()
    );
    hdr_right = hdr_right.child(status_pill);

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Ship the billing fix", "发布账单精度修复"))
                .text_size(13.0).font_medium().text_color(p.strong).truncate()
        )
        .child(hdr_right);

    // 2. Swimlane Background Rows + Clickable Lane Headers
    let total_h: f32 = lanes.len * LANE_H;
    var lanes_stack = kui_ui::div(ui).w(CANVAS_W).h(total_h).flex_col();
    for li in 0..lanes.len {
        let ln = lanes[li];
        let leid = kui_ui::eid_index(eid_lane_base, li);
        let is_open = sel_kind_i == 2 && sel_idx == li;
        let ln_name: const u8[:] = if ui.chinese { ln.name_zh } else { ln.name };
        let ln_role: const u8[:] = if ui.chinese { ln.role_zh } else { ln.role };

        let lane_btn = kui_ui::div(ui)
            .id_u64(leid)
            .cursor_pointer()
            .w(LABEL_W)
            .h(LANE_H - 4.0)
            .px_pad(4.0)
            .rounded(6.0)
            .bg(if is_open { p.select } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(render_lane_mark(ui, p, ln, 18.0))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col()
                    .child(kui_ui::text_el(ui, ln_name).text_size(12.0).font_medium().text_color(if is_open { p.strong } else { p.ink }).truncate())
                    .child(kui_ui::text_el(ui, ln_role).text_size(10.5).text_color(p.muted).truncate())
            );

        lanes_stack = lanes_stack.child(
            kui_ui::div(ui)
                .w_full()
                .h(LANE_H)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .child(lane_btn)
        );
    }

    // 3. Vector Edge + Gate Diamond Canvas Layer
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for di in 0..graph.nodes.len {
        let dst = graph.nodes[di];
        let dst_t = tasks[dst.task_idx];
        let dst_ln = lanes[dst.lane_idx];
        let dst_c = if dst_t.status == SwimTaskStatus.Waiting { p.amber } else { tone_color(dst_ln.tone, dst_ln.kind, p) };

        let preds: i64[2] = [dst_t.pred0, dst_t.pred1];
        for pi in 0..2 {
            let si = preds[pi];
            if si < 0 || si >= graph.nodes.len { continue; }
            let src = graph.nodes[si];
            let src_t = tasks[src.task_idx];
            let st = if src_t.status == SwimTaskStatus.Done && (dst_t.status == SwimTaskStatus.Active || dst_t.status == SwimTaskStatus.Waiting) {
                EdgeVisualState.Live
            } else if src_t.status == SwimTaskStatus.Done && dst_t.status == SwimTaskStatus.Done {
                EdgeVisualState.Done
            } else {
                EdgeVisualState.Next
            };
            let ec = match st {
                Live => dst_c.opacity(0.75),
                Done => edge_done,
                Next => edge_next,
            };
            paint_orth_edge(dl, pb, src.x_right, src.y_center, dst.x_left, dst.y_center, st, ec, pulse_phase, rm, box_surface, src_t.kind == SwimTaskKind.Task);
        }

        // Paint approval gate diamond + breathing amber halo right on the edge canvas
        if dst_t.kind == SwimTaskKind.Gate {
            let fill_c = match dst_t.status {
                Waiting => kui::pro_mix_color(box_surface, p.amber, if p.dark { 0.22 } else { 0.16 }),
                Failed => kui::pro_mix_color(box_surface, p.red, if p.dark { 0.22 } else { 0.14 }),
                _ => box_surface,
            };
            let stroke_c = match dst_t.status {
                Waiting => p.amber.opacity(0.75),
                Failed => p.red.opacity(0.72),
                Done => p.green.opacity(0.70),
                _ => edge_done,
            };
            if dst_t.status == SwimTaskStatus.Waiting && !rm {
                let halo_a = 0.30 * (1.0 - ask_breath);
                let halo_r = 11.8 + 3.8 * ask_breath;
                paint_diamond(dl, pb, dst.x_center, dst.y_center, halo_r, kgpui::transparent_black(), p.amber.opacity(halo_a), 1.5);
            }
            paint_diamond(dl, pb, dst.x_center, dst.y_center, 11.5, fill_c, stroke_c, 1.3);
        }
    }

    let edge_layer = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .child(kui_ui::canvas_el(ui, CANVAS_W, total_h, dl.vertices));

    // 4. Positioned Interactive Nodes Layer (Start/End circles, Gate diamond button, Task boxes)
    var nodes_layer = kui_ui::div(ui).absolute().inset_0();
    for ni in 0..graph.nodes.len {
        let node = graph.nodes[ni];
        let t = tasks[node.task_idx];
        let ln = lanes[node.lane_idx];
        let lane_c = tone_color(ln.tone, ln.kind, p);
        let neid = kui_ui::eid_index(eid_node_base, ni);
        let is_open = sel_kind_i == 1 && sel_idx == ni;
        let t_title: const u8[:] = if ui.chinese { t.title_zh } else { t.title };

        if t.kind == SwimTaskKind.Start || t.kind == SwimTaskKind.End {
            let is_end = t.kind == SwimTaskKind.End;
            let ring_w: f32 = if is_end { 2.8 } else { 1.5 };
            let ring_c = if is_open {
                p.ink
            } else if is_end {
                if t.status == SwimTaskStatus.Done { p.ink } else { edge_next }
            } else {
                edge_done
            };
            nodes_layer = nodes_layer.child(
                kui_ui::div(ui)
                    .id_u64(neid)
                    .cursor_pointer()
                    .absolute()
                    .left(node.x_left)
                    .top(node.y_center - EVENT_SIDE * 0.5)
                    .size(EVENT_SIDE)
                    .rounded_full()
                    .bg(box_surface)
                    .border(ring_w)
                    .border_color(ring_c)
            );
        } else if t.kind == SwimTaskKind.Gate {
            let glyph_c = match t.status {
                Waiting => p.amber_ink,
                Failed => p.red_ink,
                Done => p.green_ink,
                _ => p.muted,
            };
            let glyph_el = if t.status == SwimTaskStatus.Done {
                kui::pro_svg(ui, SVG_CHECK, 11.5, 16.0, glyph_c)
            } else if t.status == SwimTaskStatus.Failed {
                kui::pro_svg(ui, CROSS_TINY_SVG, 10.5, 24.0, glyph_c)
            } else {
                kui::pro_svg(ui, GATE_ASK_SVG, 11.0, 24.0, glyph_c)
            };
            let pill_bg = match t.status {
                Waiting => kui::pro_mix_color(box_surface, p.amber, if p.dark { 0.20 } else { 0.14 }),
                Failed => kui::pro_mix_color(box_surface, p.red, if p.dark { 0.20 } else { 0.12 }),
                _ => box_surface,
            };
            let pill_w: f32 = 88.0;
            nodes_layer = nodes_layer.child(
                kui_ui::div(ui)
                    .id_u64(neid)
                    .cursor_pointer()
                    .absolute()
                    .left(node.x_center - GATE_HIT * 0.5)
                    .top(node.y_center - GATE_HIT * 0.5)
                    .size(GATE_HIT)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(glyph_el)
            );
            // Quiet caption pill below diamond
            nodes_layer = nodes_layer.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(node.x_center - pill_w * 0.5)
                    .top(node.y_center + 14.0)
                    .w(pill_w)
                    .h(16.0)
                    .px_pad(4.0)
                    .rounded(4.5)
                    .bg(pill_bg)
                    .border_1()
                    .border_color(if is_open { p.focus } else { p.line })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, t_title).text_size(9.5).font_medium().text_color(glyph_c).truncate())
            );
        } else {
            let bw = max(50.0, node.x_right - node.x_left);
            let bg_c = match t.status {
                Active => kui::pro_mix_color(box_surface, lane_c, if p.dark { 0.16 } else { 0.11 }),
                Done => kui::pro_mix_color(box_surface, lane_c, if p.dark { 0.09 } else { 0.06 }),
                Waiting => kui::pro_mix_color(box_surface, p.amber, if p.dark { 0.18 } else { 0.13 }),
                Failed => kui::pro_mix_color(box_surface, p.red, if p.dark { 0.18 } else { 0.12 }),
                _ => box_surface,
            };
            let border_c = if is_open {
                p.focus
            } else {
                match t.status {
                    Active => lane_c.opacity(0.60),
                    Waiting => p.amber.opacity(0.55),
                    Failed => p.red.opacity(0.55),
                    _ => p.line,
                }
            };
            let text_c = match t.status {
                Active => p.strong,
                Done => p.text,
                Waiting => p.amber_ink,
                Failed => p.red_ink,
                _ => p.muted,
            };

            var box_el = kui_ui::div(ui)
                .id_u64(neid)
                .cursor_pointer()
                .absolute()
                .left(node.x_left)
                .top(node.y_center - TASK_H * 0.5)
                .w(bw)
                .h(TASK_H)
                .px_pad(7.0)
                .rounded(7.5)
                .bg(bg_c)
                .hover_bg(kui::pro_mix_color(bg_c, lane_c, 0.08))
                .border_1()
                .border_color(border_c)
                .opacity(if t.status == SwimTaskStatus.Skipped { 0.45 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(5.0);

            if t.status == SwimTaskStatus.Done {
                box_el = box_el.child(kui::pro_svg(ui, SVG_CHECK, 11.0, 16.0, lane_c));
            } else if t.status == SwimTaskStatus.Active {
                box_el = box_el.child(kui_ui::div(ui).size(6.0).rounded_full().bg(lane_c.opacity(dot_alpha)).flex_none());
            } else if t.status == SwimTaskStatus.Failed {
                box_el = box_el.child(kui::pro_svg(ui, CROSS_TINY_SVG, 10.5, 24.0, p.red_ink));
            }

            box_el = box_el.child(
                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                    .child(kui_ui::text_el(ui, t_title).text_size(11.0).text_color(text_c).truncate())
            );
            nodes_layer = nodes_layer.child(box_el);
        }
    }

    let stage = kui_ui::div(ui)
        .relative()
        .w(CANVAS_W)
        .h(total_h)
        .child(lanes_stack)
        .child(edge_layer)
        .child(nodes_layer);

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(752.0)
        .pt(14.0)
        .px_pad(16.0)
        .pb(12.0)
        .rounded(14.0)
        .bg(card_surface)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(header)
        .child(stage);

    // 5. Interactive Detail Card (rendered cleanly below stage when a Task/Gate or Lane is selected)
    if sel_kind_i == 1 && sel_idx >= 0 && sel_idx < tasks.len {
        let t = tasks[sel_idx];
        let ln = lanes[t.lane_idx];
        let t_title: const u8[:] = if ui.chinese { t.title_zh } else { t.title };
        let t_detail: const u8[:] = if ui.chinese { t.detail_zh } else { t.detail };
        let ln_name: const u8[:] = if ui.chinese { ln.name_zh } else { ln.name };
        let ln_role: const u8[:] = if ui.chinese { ln.role_zh } else { ln.role };

        var det = kui_ui::div(ui)
            .w_full()
            .p(10.0)
            .rounded(9.0)
            .bg(if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xfafafa) })
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                            .child(render_status_chip(ui, p, t.status))
                            .child(kui_ui::text_el(ui, t_title).text_size(12.5).font_medium().text_color(p.strong).truncate())
                            .when(t.duration.len > 0) { it.child(kui_ui::text_el(ui, t.duration).text_size(11.0).font_mono().text_color(p.muted).whitespace_nowrap()) }
                    )
                    .child(
                        kui_ui::div(ui).id_u64(eid_close).cursor_pointer().size(20.0).rounded(5.0).hover_bg(p.hover)
                            .flex_none().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                    .child(render_lane_mark(ui, p, ln, 16.0))
                    .child(kui_ui::text_el(ui, ln_name).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, ln_role).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").text_size(11.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, t_detail).text_size(11.5).text_color(p.text).truncate())
            );

        if t.status == SwimTaskStatus.Waiting {
            det = det.child(
                kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(6.0)
                    .child(
                        kui_ui::div(ui).id_u64(eid_reject).cursor_pointer().h(26.0).px_pad(10.0).rounded(6.5)
                            .bg(card_surface).hover_bg(p.red_soft).border_1().border_color(p.line_strong)
                            .flex_none().flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(eid_approve).cursor_pointer().h(26.0).px_pad(10.0).rounded(6.5)
                            .bg(p.primary).hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                            .flex_none().flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );
        } else if t.status == SwimTaskStatus.Active || t.status == SwimTaskStatus.Failed {
            let is_fail = t.status == SwimTaskStatus.Failed;
            let btn_lbl: const u8[:] = if is_fail {
                kui::tr(ui, "Retry step", "重试步骤")
            } else {
                kui::tr(ui, "Complete step", "完成此步")
            };
            det = det.child(
                kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().justify_end()
                    .child(
                        kui_ui::div(ui).id_u64(eid_advance).cursor_pointer().h(26.0).px_pad(10.0).rounded(6.5)
                            .bg(card_surface).hover_bg(p.hover).border_1().border_color(p.line_strong)
                            .flex_none().flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, if is_fail { kui::ProIcon.Refresh } else { kui::ProIcon.Check }, 11.5, p.ink))
                            .child(kui_ui::text_el(ui, btn_lbl).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
            );
        }
        card = card.child(det);
    } else if sel_kind_i == 2 && sel_idx >= 0 && sel_idx < lanes.len {
        let ln = lanes[sel_idx];
        let ln_name: const u8[:] = if ui.chinese { ln.name_zh } else { ln.name };
        let ln_role: const u8[:] = if ui.chinese { ln.role_zh } else { ln.role };
        let ln_desc: const u8[:] = if ui.chinese { ln.description_zh } else { ln.description };
        let kind_lbl: const u8[:] = match ln.kind {
            Person => kui::tr(ui, "Person", "成员"),
            Agent => kui::tr(ui, "Agent", "智能体"),
            Tool => kui::tr(ui, "Tool", "工具"),
        };
        var ln_tot: i64 = 0;
        var ln_done: i64 = 0;
        for ti in 0..tasks.len {
            if tasks[ti].lane_idx == sel_idx {
                ln_tot += 1;
                if tasks[ti].status == SwimTaskStatus.Done { ln_done += 1; }
            }
        }
        var stat_buf: u8[..24] = [];
        format(stat_buf, ln_done, "/", ln_tot, " ", kui::tr(ui, "Completed", "已完成"));

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .p(10.0)
                .rounded(9.0)
                .bg(if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xfafafa) })
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                .child(render_lane_mark(ui, p, ln, 18.0))
                                .child(kui_ui::text_el(ui, ln_name).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                                .child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, kind_lbl).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap()))
                                .child(kui_ui::text_el(ui, ln_role).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                                .child(kui_ui::text_el(ui, stat_buf).text_size(11.0).font_mono().text_color(p.muted).whitespace_nowrap())
                                .child(
                                    kui_ui::div(ui).id_u64(eid_close).cursor_pointer().size(20.0).rounded(5.0).hover_bg(p.hover)
                                        .flex_none().flex_row().items_center().justify_center()
                                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                                )
                        )
                )
                .child(kui_ui::text_el(ui, ln_desc).text_size(11.5).text_color(p.text))
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_handoff_swimlanes(ui, "story-handoff-swimlanes")
}
