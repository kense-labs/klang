// FlowBuilder — Top-down in-place workflow automation builder with conditional forks, undo, and live test runs.
// Direct pure-K port of upstream KUI `registry/src/components/flow_builder.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("flow-builder").

namespace kui_flow_builder;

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

let STEP_W: f32 = 256.0;
let STEP_H: f32 = 86.0;
let LANE_PAD_X: f32 = 12.0;
let LANE_W: f32 = STEP_W + 2.0 * LANE_PAD_X;
let LINK_H: f32 = 34.0;
let FORK_TOP_H: f32 = 28.0;
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum FlowStepKind {
    Trigger,
    Action,
    Agent,
    Branch,
    Wait,
}

enum FlowRunStatus {
    Idle,
    Running,
    Done,
    Failed,
    Skipped,
}

struct FlowStep {
    id: u8[..24],
    kind: FlowStepKind,
    icon: u8[..24],
    title: u8[..48],
    title_zh: u8[..48],
    detail: u8[..48],
    detail_zh: u8[..48],
    note: u8[..64],
    note_zh: u8[..64],
    duration_s: f32,
    lane: i64, // 0 = root, 1 = enterprise branch, 2 = self-serve branch
}

struct FlowBranchPath {
    id: u8[..24],
    label: u8[..32],
    label_zh: u8[..32],
    lane_id: i64,
}

struct FlowTemplate {
    kind: FlowStepKind,
    icon: u8[..24],
    title: u8[..48],
    title_zh: u8[..48],
    detail: u8[..48],
    detail_zh: u8[..48],
    note: u8[..64],
    note_zh: u8[..64],
}

enum FlowInsertTarget {
    Root,
    Branch,
}

enum FlowBuilderEvent {
    StepsChanged,
    Select,
    TestRunStarted,
    TestRunStopped,
    TestRunCompleted,
    Undone,
}

struct RunEntry {
    step_idx: i64,
    start_s: f32,
    end_s: f32,
}

struct LiveRun {
    active: bool,
    started_at: f64,
    total_s: f32,
}

struct FlowBuilder {
    name: u8[..48],
    name_zh: u8[..48],
    selected_idx: i64,
    open_menu_slot: i64,
    inserted_count: i64,
    removed_mask: i64,
    swapped_ent: bool,
    swapped_ss: bool,
    live_run: LiveRun,
}

fn make_step(
    id: const u8[:],
    kind: FlowStepKind,
    icon: const u8[:],
    title: const u8[:],
    title_zh: const u8[:],
    detail: const u8[:],
    detail_zh: const u8[:],
    note: const u8[:],
    note_zh: const u8[:],
    dur: f32,
    lane: i64,
) -> FlowStep {
    var b_id: u8[..24] = []; b_id.append(id);
    var b_ic: u8[..24] = []; b_ic.append(icon);
    var b_ti: u8[..48] = []; b_ti.append(title);
    var b_tz: u8[..48] = []; b_tz.append(title_zh);
    var b_dt: u8[..48] = []; b_dt.append(detail);
    var b_dz: u8[..48] = []; b_dz.append(detail_zh);
    var b_nt: u8[..64] = []; b_nt.append(note);
    var b_nz: u8[..64] = []; b_nz.append(note_zh);
    FlowStep {
        id: b_id,
        kind: kind,
        icon: b_ic,
        title: b_ti,
        title_zh: b_tz,
        detail: b_dt,
        detail_zh: b_dz,
        note: b_nt,
        note_zh: b_nz,
        duration_s: dur,
        lane: lane,
    }
}

fn make_template(
    kind: FlowStepKind,
    icon: const u8[:],
    title: const u8[:],
    title_zh: const u8[:],
    detail: const u8[:],
    detail_zh: const u8[:],
    note: const u8[:],
    note_zh: const u8[:],
) -> FlowTemplate {
    var b_ic: u8[..24] = []; b_ic.append(icon);
    var b_ti: u8[..48] = []; b_ti.append(title);
    var b_tz: u8[..48] = []; b_tz.append(title_zh);
    var b_dt: u8[..48] = []; b_dt.append(detail);
    var b_dz: u8[..48] = []; b_dz.append(detail_zh);
    var b_nt: u8[..64] = []; b_nt.append(note);
    var b_nz: u8[..64] = []; b_nz.append(note_zh);
    FlowTemplate {
        kind: kind,
        icon: b_ic,
        title: b_ti,
        title_zh: b_tz,
        detail: b_dt,
        detail_zh: b_dz,
        note: b_nt,
        note_zh: b_nz,
    }
}

fn default_templates() -> FlowTemplate[..6] {
    var out: FlowTemplate[..6] = [];
    out.push(make_template(
        FlowStepKind.Agent, "enrich-agent",
        "AI research step", "AI 联网调研步骤",
        "Claude · web & docs", "Claude · 网页与文档检索",
        "Summarizes account signals and intent", "归纳客户意图与关键业务信号",
    ));
    out.push(make_template(
        FlowStepKind.Action, "slack",
        "Send Slack message", "发送 Slack 通知",
        "Slack · #growth-feed", "Slack · #growth-feed",
        "Posts formatted summary to channel", "向指定频道发送结构化摘要",
    ));
    out.push(make_template(
        FlowStepKind.Action, "gmail",
        "Send email", "发送电子邮件",
        "Gmail · automated follow-up", "Gmail · 自动跟进邮件",
        "Delivers personalized follow-up note", "发送个性化跟进邮件",
    ));
    out.push(make_template(
        FlowStepKind.Wait, "wait",
        "Wait 24 hours", "等待 24 小时",
        "Delay · business hours", "延时 · 工作日窗口",
        "Holds until the next workday window", "暂停至下一个工作日时间窗",
    ));
    out.push(make_template(
        FlowStepKind.Branch, "branch",
        "If / else condition", "If / else 条件分支",
        "Split into True / Else paths", "拆分为双命名路径",
        "Routes execution based on rule match", "根据条件表达式分流执行路径",
    ));
    out
}

fn build_onboarding_steps(removed_mask: i64, swapped_ent: bool, swapped_ss: bool, extra_slot: i64, extra_tpl: i64) -> FlowStep[..12] {
    var base_steps: FlowStep[..8] = [];
    base_steps.push(make_step("signup", FlowStepKind.Trigger, "form", "New signup", "新用户注册", "Signup form", "官网注册表单", "Someone signs up on the website", "访客在产品官网提交注册信息", 0.6, 0));
    base_steps.push(make_step("research", FlowStepKind.Agent, "research-agent", "Research the company", "调研企业背景", "Claude · web search", "Claude · 联网检索", "Reads their site, finds size and industry", "读取官网，识别团队规模与所属行业", 1.2, 0));
    base_steps.push(make_step("company-size", FlowStepKind.Branch, "branch", "Company size", "判断企业规模", "employees > 200", "员工人数 > 200", "Goes on as Enterprise or Self-serve", "按企业大客户或自助团队分流", 0.5, 0));
    base_steps.push(make_step("crm-deal", FlowStepKind.Action, "hubspot", "Create CRM deal", "创建 CRM 商机", "HubSpot · Enterprise pipeline", "HubSpot · 企业销售漏斗", "Opens deal with enriched headcount", "附带团队规模与行业数据创建商机", 0.7, 1));
    base_steps.push(make_step("slack-ae", FlowStepKind.Action, "slack", "Notify account exec", "通知客户经理", "Slack · #enterprise-signups", "Slack · #enterprise-signups", "Posts company brief and booking link", "发送客户简报与会议预约链接", 0.6, 1));
    base_steps.push(make_step("welcome-mail", FlowStepKind.Action, "gmail", "Send welcome email", "发送欢迎邮件", "Gmail · personalized note", "Gmail · 个性化欢迎信", "A personal welcome written from research", "结合调研摘要生成定制欢迎邮件", 0.7, 2));
    base_steps.push(make_step("wait-2d", FlowStepKind.Wait, "wait", "Wait 2 days", "等待 2 天", "Delay · check workspace activity", "延时 · 检查工作区活跃度", "Pauses until initial trial session", "等待用户完成首次试用操作", 0.5, 2));
    base_steps.push(make_step("quickstart", FlowStepKind.Action, "gmail", "Send quickstart tips", "发送快速上手指南", "Gmail · activation guide", "Gmail · 激活引导", "Shares tailored templates for their stack", "推送匹配其技术栈的模板", 0.6, 2));

    var ordered: FlowStep[..12] = [];
    let tpls = default_templates();

    // Order indices accounting for optional swaps inside branches
    var idx_seq: i64[8] = [0, 1, 2, 3, 4, 5, 6, 7];
    if swapped_ent {
        idx_seq[3] = 4;
        idx_seq[4] = 3;
    }
    if swapped_ss {
        idx_seq[5] = 6;
        idx_seq[6] = 5;
    }

    for k in 0..8 {
        let orig = idx_seq[k];
        if orig != 0 && ((removed_mask & (1 << orig)) != 0) {
            continue;
        }
        ordered.push(base_steps[orig]);
        // Optional inserted template right after slot (1=after signup, 2=after research, 3=enterprise tail, 4=self-serve tail)
        if extra_tpl >= 0 && extra_tpl < tpls.len {
            let matches_slot = (extra_slot == 1 && orig == 0)
                || (extra_slot == 2 && orig == 1)
                || (extra_slot == 3 && k == 4)
                || (extra_slot == 4 && k == 7);
            if matches_slot {
                let tp = tpls[extra_tpl];
                let ins_lane: i64 = if extra_slot == 3 { 1 } else if extra_slot == 4 { 2 } else { 0 };
                ordered.push(make_step(
                    "custom-step", tp.kind, tp.icon, tp.title, tp.title_zh,
                    tp.detail, tp.detail_zh, tp.note, tp.note_zh, 0.8, ins_lane,
                ));
            }
        }
    }
    ordered
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving {
        ui.request_animation_frame();
    }
    v
}

fn format_dur_s(s: f32) -> u8[..16] {
    let tenths = (s * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    var out: u8[..16] = [];
    format(out, whole, ".", frac, "s");
    out
}

fn render_step_icon(ui: kui_ui::Ui&, p: kui::ProPalette, st: FlowStep) -> kui_ui::El {
    if st.kind == FlowStepKind.Agent {
        return kui::pro_agent_avatar(ui, "claude", 24.0);
    }
    if str_eq(st.icon, "slack") || str_eq(st.icon, "gmail") || str_eq(st.icon, "hubspot")
        || str_eq(st.icon, "stripe") || str_eq(st.icon, "github") || str_eq(st.icon, "notion")
        || str_eq(st.icon, "linear") {
        return kui::pro_app_tile(ui, st.icon, 24.0);
    }
    let is_trig = st.kind == FlowStepKind.Trigger;
    let tile_bg = if is_trig { p.primary } else if p.dark { kui_ui::rgb(0x222226) } else { p.card };
    let tile_fg = if is_trig { p.on_primary } else { p.ink };
    let ic = match st.kind {
        Branch => kui::ProIcon.GitBranch,
        Wait => kui::ProIcon.Clock,
        Trigger => if str_eq(st.icon, "form") { kui::ProIcon.Note } else { kui::ProIcon.Bolt },
        _ => kui::ProIcon.Sparkles,
    };
    var tbox = kui_ui::div(ui)
        .w(24.0)
        .h(24.0)
        .flex_none()
        .rounded(7.0)
        .bg(tile_bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, ic, 13.0, tile_fg));
    if !is_trig {
        tbox = tbox.border_1().border_color(p.line_strong);
    }
    tbox
}

fn render_status_pill(ui: kui_ui::Ui&, p: kui::ProPalette, kind: FlowStepKind, status: FlowRunStatus) -> kui_ui::El {
    let blue_bg = if p.dark { p.blue.opacity(0.16) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) };
    let blue_fg = if p.dark { kui_ui::rgb(0x6cbcff) } else { kui_ui::rgb(0x006dcb) };

    if status == FlowRunStatus.Idle && kind != FlowStepKind.Branch {
        return kui_ui::div(ui).w(0.0).h(0.0);
    }

    let bg = match status {
        Running => blue_bg,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg = match status {
        Running => blue_fg,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };
    let lbl: const u8[:] = match status {
        Running => kui::tr(ui, "Running", "运行中"),
        Done => kui::tr(ui, "Passed", "已通过"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Skipped => kui::tr(ui, "Skipped", "已跳过"),
        Idle => kui::tr(ui, "If / else", "条件分支"),
    };

    var pill = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(4.0)
        .bg(bg)
        .flex_row()
        .items_center()
        .gap(3.5);
    if status == FlowRunStatus.Done {
        pill = pill.child(kui::pro_svg(ui, SVG_CHECK, 11.0, 16.0, fg));
    } else if status == FlowRunStatus.Running {
        pill = pill.child(kui_ui::div(ui).w(6.0).h(6.0).rounded(99.0).border_1().border_color(fg));
    }
    pill.child(kui_ui::text_el(ui, lbl).text_size(10.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_connector_rail(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    btn_eid: u64,
    has_pulse: bool,
    pulse_prog: f32,
    skipped: bool,
    menu_open: bool,
) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.panel };
    let link_c = kui::pro_mix_color(p.blue, card_bg, if p.dark { 0.35 } else { 0.42 }).opacity(if skipped { 0.30 } else { 0.85 });
    let rail_w: f32 = 24.0;
    let rail_h: f32 = LINK_H;
    let mid_x: f32 = rail_w * 0.5;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(mid_x, 0.0));
    pb.line_to(kui_ui::point(mid_x, rail_h));
    pb.stroke_into(dl, 1.5, link_c, false);

    if has_pulse && !skipped {
        let py = max(2.0, min(rail_h - 2.0, pulse_prog * rail_h));
        pb.reset();
        pb.move_to(kui_ui::point(mid_x, max(0.0, py - 8.0)));
        pb.line_to(kui_ui::point(mid_x, min(rail_h, py + 4.0)));
        pb.stroke_into(dl, 2.4, p.blue, false);
        pb.reset();
        pb.add_circle(mid_x, py, 2.8, 10);
        pb.fill_into(dl, p.blue);
    }

    let is_hov = ui.is_hovered(btn_eid);
    let plus_btn = kui_ui::div(ui)
        .id_u64(btn_eid)
        .cursor_pointer()
        .w(20.0)
        .h(20.0)
        .rounded(99.0)
        .bg(if menu_open { p.primary } else if is_hov { p.hover } else { card_bg })
        .border_1()
        .border_color(if menu_open { p.primary } else if is_hov { p.line_strong } else { p.line })
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.5, if menu_open { p.on_primary } else { p.muted }));

    kui_ui::div(ui)
        .w(rail_w)
        .h(rail_h)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui).w(rail_w).h(rail_h).flex_row().items_center().justify_center()
                .child(kui_ui::canvas_el(ui, rail_w, rail_h, dl.vertices))
        )
        .child(plus_btn)
}

fn render_branch_fork_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    pulse_ent: bool,
    pulse_prog: f32,
    ss_skipped: bool,
) -> kui_ui::El {
    let total_w: f32 = 2.0 * LANE_W;
    let h: f32 = FORK_TOP_H;
    let mid_x: f32 = total_w * 0.5;
    let left_cx: f32 = LANE_W * 0.5;
    let right_cx: f32 = LANE_W * 1.5;
    let mid_y: f32 = h * 0.5;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.panel };
    let link_c = kui::pro_mix_color(p.blue, card_bg, if p.dark { 0.35 } else { 0.42 });

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Left (Enterprise) elbow rail
    pb.move_to(kui_ui::point(mid_x, 0.0));
    pb.line_to(kui_ui::point(mid_x, mid_y));
    pb.line_to(kui_ui::point(left_cx, mid_y));
    pb.line_to(kui_ui::point(left_cx, h));
    pb.stroke_into(dl, 1.6, link_c, false);

    // Right (Self-serve) elbow rail
    let r_op: f32 = if ss_skipped { 0.30 } else { 0.90 };
    pb.reset();
    pb.move_to(kui_ui::point(mid_x, 0.0));
    pb.line_to(kui_ui::point(mid_x, mid_y));
    pb.line_to(kui_ui::point(right_cx, mid_y));
    pb.line_to(kui_ui::point(right_cx, h));
    pb.stroke_into(dl, 1.6, link_c.opacity(r_op), false);

    // Animated pulse traveling down Enterprise branch during test run
    if pulse_ent {
        let px = mid_x + (left_cx - mid_x) * min(1.0, max(0.0, (pulse_prog - 0.25) / 0.5));
        let py = if pulse_prog < 0.25 {
            (pulse_prog / 0.25) * mid_y
        } else if pulse_prog < 0.75 {
            mid_y
        } else {
            mid_y + ((pulse_prog - 0.75) / 0.25) * (h - mid_y)
        };
        pb.reset();
        pb.add_circle(px, py, 3.0, 10);
        pb.fill_into(dl, p.blue);
    }

    // Center port dot at top
    pb.reset();
    pb.add_circle(mid_x, 3.5, 3.2, 12);
    pb.fill_into(dl, card_bg);
    pb.reset();
    pb.add_circle(mid_x, 3.5, 3.2, 12);
    pb.stroke_into(dl, 1.5, link_c, true);

    kui_ui::canvas_el(ui, total_w, h, dl.vertices)
}

fn render_step_card(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    step: FlowStep,
    card_eid: u64,
    status: FlowRunStatus,
    meter_ratio: f32,
    is_selected: bool,
    now_t: f64,
) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let is_hov = ui.is_hovered(card_eid);
    let is_running = status == FlowRunStatus.Running;
    let is_skipped = status == FlowRunStatus.Skipped;

    let border_c = if is_selected {
        p.focus
    } else if is_running {
        p.blue.opacity(0.68)
    } else if status == FlowRunStatus.Done {
        p.green.opacity(0.45)
    } else if is_hov {
        p.line_strong
    } else {
        p.line
    };

    let bg_c = if is_running {
        kui::pro_mix_color(card_bg, p.blue, if p.dark { 0.08 } else { 0.04 })
    } else if is_hov {
        kui::pro_mix_color(card_bg, p.ink, 0.02)
    } else {
        card_bg
    };

    let meter_fill = match status {
        Running => p.blue,
        Done => p.green,
        Failed => p.red,
        _ => p.line_strong,
    };

    let title_s: const u8[:] = if ui.chinese { step.title_zh } else { step.title };
    let detail_s: const u8[:] = if ui.chinese { step.detail_zh } else { step.detail };
    let note_s: const u8[:] = if ui.chinese { step.note_zh } else { step.note };
    let note_c = if is_running {
        kui::pro_mix_color(p.muted, p.blue, (0.5 + 0.5 * sin(now_t * 5.0)) as f32)
    } else {
        p.muted
    };

    let dur_txt = format_dur_s(step.duration_s);
    let bar_el = kui::pro_spring_bar(ui, meter_ratio, meter_fill, 3.0);

    kui_ui::div(ui)
        .id_u64(card_eid)
        .cursor_pointer()
        .w(STEP_W)
        .h(STEP_H)
        .px_pad(10.0)
        .py_pad(9.0)
        .rounded(8.0)
        .bg(bg_c)
        .border_1()
        .border_color(border_c)
        .opacity(if is_skipped { 0.45 } else { 1.0 })
        .flex_none()
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(render_step_icon(ui, p, step))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, title_s).text_size(12.5).font_medium().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, detail_s).text_size(11.0).text_color(p.muted).truncate())
                )
                .child(render_status_pill(ui, p, step.kind, status))
        )
        .child(
            kui_ui::text_el(ui, note_s).text_size(11.0).text_color(note_c).truncate()
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(bar_el))
                .child(kui_ui::text_el(ui, dur_txt).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap().flex_none())
        )
}

fn render_flow_builder(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "flb-st");
    let eid_state2 = kui_ui::eid_child(base, "flb-st2");
    let eid_run = kui_ui::eid_child(base, "flb-run");
    let eid_undo = kui_ui::eid_child(base, "flb-undo");
    let eid_swap = kui_ui::eid_child(base, "flb-swap");
    let eid_rm = kui_ui::eid_child(base, "flb-rm");
    let eid_card_base = kui_ui::eid_child(base, "flb-card");
    let eid_plus_base = kui_ui::eid_child(base, "flb-plus");
    let eid_tpl_base = kui_ui::eid_child(base, "flb-tpl");

    let now_t = kui_ui::now_secs();

    // State 1: int_val = selected_idx (-1 none), bool_val = is_running, float_val = run_started_at, float_val2 = open_menu_slot (0 none, 1..4)
    // State 2: int_val = removed_mask, bool_val = swapped_ent, float_val = extra_slot (0 none, 1..4), float_val2 = extra_tpl (-1 none, 0..4)
    var selected_idx: i64 = -1;
    var is_running = false;
    var run_started: f64 = 0.0;
    var open_menu_slot: i64 = 0;
    {
        let s1 .= ui.state_of(eid_state);
        if !s1.initialized {
            s1.initialized = true;
            s1.int_val = -1;
            s1.bool_val = false;
            s1.clock.start_secs = 0.0;
            s1.float_val2 = 0.0;
        }
        selected_idx = s1.int_val;
        is_running = s1.bool_val;
        run_started = s1.clock.start_secs;
        open_menu_slot = s1.float_val2 as i64;
    }

    var removed_mask: i64 = 0;
    var swapped_ent = false;
    var extra_slot: i64 = 0;
    var extra_tpl: i64 = -1;
    {
        let s2 .= ui.state_of(eid_state2);
        if !s2.initialized {
            s2.initialized = true;
            s2.int_val = 0;
            s2.bool_val = false;
            s2.float_val = 0.0;
            s2.float_val2 = -1.0;
        }
        removed_mask = s2.int_val;
        swapped_ent = s2.bool_val;
        extra_slot = s2.float_val as i64;
        extra_tpl = s2.float_val2 as i64;
    }

    // Handle controls
    if ui.was_clicked(eid_run) {
        if is_running {
            is_running = false;
        } else {
            is_running = true;
            run_started = now_t;
            open_menu_slot = 0;
            ui.request_animation_frame();
        }
    }
    if ui.was_clicked(eid_undo) {
        removed_mask = 0;
        swapped_ent = false;
        extra_slot = 0;
        extra_tpl = -1;
        selected_idx = -1;
        open_menu_slot = 0;
    }

    let pre_steps = build_onboarding_steps(removed_mask, swapped_ent, false, extra_slot, extra_tpl);
    for i in 0..pre_steps.len {
        let ceid = kui_ui::eid_index(eid_card_base, i);
        if ui.was_clicked(ceid) {
            selected_idx = if selected_idx == i { -1 } else { i };
            open_menu_slot = 0;
        }
    }

    // Connector '+' buttons (slots 1..4)
    for slot in 1..5 {
        let peid = kui_ui::eid_index(eid_plus_base, slot);
        if ui.was_clicked(peid) {
            open_menu_slot = if open_menu_slot == slot { 0 } else { slot };
        }
    }
    // Template picker options (0..5)
    if open_menu_slot > 0 {
        for ti in 0..5 {
            let teid = kui_ui::eid_index(eid_tpl_base, ti);
            if ui.was_clicked(teid) {
                extra_slot = open_menu_slot;
                extra_tpl = ti;
                open_menu_slot = 0;
            }
        }
    }

    // Footer contextual actions for selected step (reorder inside branch / remove non-trigger)
    if ui.was_clicked(eid_swap) {
        swapped_ent = !swapped_ent;
    }
    if ui.was_clicked(eid_rm) && selected_idx > 0 && selected_idx < pre_steps.len {
        let sel_id = pre_steps[selected_idx].id;
        if str_eq(sel_id, "custom-step") {
            extra_slot = 0;
            extra_tpl = -1;
        } else if str_eq(sel_id, "crm-deal") {
            removed_mask = removed_mask | (1 << 3);
        } else if str_eq(sel_id, "slack-ae") {
            removed_mask = removed_mask | (1 << 4);
        } else if str_eq(sel_id, "welcome-mail") {
            removed_mask = removed_mask | (1 << 5);
        } else if str_eq(sel_id, "wait-2d") {
            removed_mask = removed_mask | (1 << 6);
        } else if str_eq(sel_id, "quickstart") {
            removed_mask = removed_mask | (1 << 7);
        }
        selected_idx = -1;
    }

    let steps = build_onboarding_steps(removed_mask, swapped_ent, false, extra_slot, extra_tpl);
    if selected_idx >= steps.len { selected_idx = -1; }

    // Evaluate live run schedule along root + Enterprise branch (lane 0 & lane 1)
    var statuses: FlowRunStatus[..12] = [];
    var meters: f32[..12] = [];
    var active_title: u8[..48] = [];
    var banner_status = FlowRunStatus.Idle;
    var has_banner = false;

    let run_age: f32 = if is_running {
        if rm { 99.0 } else { max(0.0, (now_t - run_started) as f32) }
    } else {
        -1.0
    };

    var cur_t: f32 = 0.0;
    var branch_passed = false;
    var fork_pulse = false;
    var fork_prog: f32 = 0.0;

    for i in 0..steps.len {
        let s = steps[i];
        if !is_running {
            statuses.push(FlowRunStatus.Idle);
            meters.push(0.0);
        } else if s.lane == 2 {
            // Self-serve branch is skipped after branch evaluates Enterprise
            statuses.push(if branch_passed { FlowRunStatus.Skipped } else { FlowRunStatus.Idle });
            meters.push(0.0);
        } else {
            let start_s = cur_t;
            let end_s = cur_t + s.duration_s;
            cur_t = end_s + 0.16;
            if run_age >= end_s {
                statuses.push(FlowRunStatus.Done);
                meters.push(1.0);
                if s.kind == FlowStepKind.Branch { branch_passed = true; }
            } else if run_age >= start_s {
                statuses.push(FlowRunStatus.Running);
                meters.push(min(1.0, max(0.05, (run_age - start_s) / max(0.2, s.duration_s))));
                active_title.resize(0);
                let at_s: const u8[:] = if ui.chinese { s.title_zh } else { s.title };
                active_title.append(at_s);
                banner_status = FlowRunStatus.Running;
                has_banner = true;
            } else {
                statuses.push(FlowRunStatus.Idle);
                meters.push(0.0);
                if s.lane == 1 && branch_passed && !fork_pulse && run_age >= start_s - 0.20 {
                    fork_pulse = true;
                    fork_prog = min(1.0, max(0.0, (run_age - (start_s - 0.20)) / 0.20));
                }
            }
        }
    }

    if is_running {
        if run_age >= cur_t && cur_t > 0.1 {
            banner_status = FlowRunStatus.Done;
            has_banner = true;
            if run_age >= cur_t + 2.4 {
                is_running = false;
            }
        }
        if !rm {
            ui.request_animation_frame();
        }
    }

    // Save state
    {
        let s1 .= ui.state_of(eid_state);
        s1.int_val = selected_idx;
        s1.bool_val = is_running;
        s1.clock.start_secs = run_started;
        s1.float_val2 = open_menu_slot;
    }
    {
        let s2 .= ui.state_of(eid_state2);
        s2.int_val = removed_mask;
        s2.bool_val = swapped_ent;
        s2.float_val = extra_slot;
        s2.float_val2 = extra_tpl;
    }

    let can_undo = removed_mask != 0 || swapped_ent || extra_tpl >= 0;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };

    // 1. Header (`Onboard new signups` + rolling step count + `Test run` / `Stop`)
    let anim_steps = (spring_val(ui, kui_ui::eid_child(base, "scnt"), steps.len, 0.24, rm) + 0.5) as i64;
    var cnt_buf: u8[..24] = [];
    format(cnt_buf, anim_steps, kui::tr(ui, " steps", " 个步骤"));

    let run_lbl: const u8[:] = if is_running {
        kui::tr(ui, "Stop", "停止")
    } else {
        kui::tr(ui, "Test run", "测试运行")
    };
    let run_ic = if is_running {
        kui_ui::div(ui).w(8.0).h(8.0).rounded(2.0).bg(p.ink)
    } else {
        kui::pro_icon(ui, kui::ProIcon.Play, 11.0, p.on_primary)
    };
    let run_btn = kui_ui::div(ui)
        .id_u64(eid_run)
        .cursor_pointer()
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.5)
        .bg(if is_running { card_bg } else { p.primary })
        .border_1()
        .border_color(if is_running { p.line_strong } else { p.primary })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(run_ic)
        .child(kui_ui::text_el(ui, run_lbl).text_size(12.0).font_medium().text_color(if is_running { p.ink } else { p.on_primary }).whitespace_nowrap());

    let header = kui_ui::div(ui)
        .w_full()
        .min_h(30.0)
        .mb(6.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Onboard new signups", "新注册用户自动引导")).text_size(13.0).font_medium().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, cnt_buf).text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap().flex_none())
        )
        .child(run_btn);

    // 2. Scrollable Workflow Tree Canvas
    var root_col = kui_ui::div(ui).w_full().py_pad(8.0).flex_col().items_center();

    // Render root lane (lane == 0)
    var root_seen: i64 = 0;
    for i in 0..steps.len {
        if steps[i].lane != 0 { continue; }
        if root_seen > 0 {
            let slot_id: i64 = if root_seen == 1 { 1 } else { 2 };
            let peid = kui_ui::eid_index(eid_plus_base, slot_id);
            let pulse_on = is_running && statuses[i] == FlowRunStatus.Running;
            let p_prog = if pulse_on { (now_t * 2.4) as f32 - floor((now_t * 2.4) as f32) } else { 0.0 };
            root_col = root_col.child(render_connector_rail(ui, p, peid, pulse_on, p_prog, false, open_menu_slot == slot_id));
        }
        let ceid = kui_ui::eid_index(eid_card_base, i);
        root_col = root_col.child(render_step_card(ui, p, steps[i], ceid, statuses[i], meters[i], selected_idx == i, now_t));
        root_seen += 1;
    }

    // Branch fork connectors + parallel Enterprise / Self-serve lanes
    let ss_skipped = is_running && branch_passed;
    root_col = root_col.child(render_branch_fork_canvas(ui, p, fork_pulse, fork_prog, ss_skipped));

    let brand_bg = if p.dark { p.blue.opacity(0.14) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) };
    let brand_fg = if p.dark { kui_ui::rgb(0x6cbcff) } else { kui_ui::rgb(0x006dcb) };

    // Build lane 1 (Enterprise) & lane 2 (Self-serve)
    var lane1_col = kui_ui::div(ui)
        .w(LANE_W)
        .px_pad(LANE_PAD_X)
        .flex_none()
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui).h(18.0).px_pad(8.0).mb(6.0).rounded(99.0).bg(brand_bg).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Enterprise", "企业客户")).text_size(11.0).font_medium().text_color(brand_fg).whitespace_nowrap())
        );

    var l1_seen: i64 = 0;
    for i in 0..steps.len {
        if steps[i].lane != 1 { continue; }
        if l1_seen > 0 {
            let p_on = is_running && statuses[i] == FlowRunStatus.Running;
            let p_prog = if p_on { (now_t * 2.4) as f32 - floor((now_t * 2.4) as f32) } else { 0.0 };
            lane1_col = lane1_col.child(render_connector_rail(ui, p, kui_ui::eid_index(eid_plus_base, 11 + l1_seen), p_on, p_prog, false, false));
        }
        lane1_col = lane1_col.child(render_step_card(ui, p, steps[i], kui_ui::eid_index(eid_card_base, i), statuses[i], meters[i], selected_idx == i, now_t));
        l1_seen += 1;
    }
    lane1_col = lane1_col.child(render_connector_rail(ui, p, kui_ui::eid_index(eid_plus_base, 3), false, 0.0, false, open_menu_slot == 3));

    var lane2_col = kui_ui::div(ui)
        .w(LANE_W)
        .px_pad(LANE_PAD_X)
        .flex_none()
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui).h(18.0).px_pad(8.0).mb(6.0).rounded(99.0).bg(brand_bg).opacity(if ss_skipped { 0.45 } else { 1.0 }).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Self-serve", "自助团队")).text_size(11.0).font_medium().text_color(brand_fg).whitespace_nowrap())
        );

    var l2_seen: i64 = 0;
    for i in 0..steps.len {
        if steps[i].lane != 2 { continue; }
        if l2_seen > 0 {
            lane2_col = lane2_col.child(render_connector_rail(ui, p, kui_ui::eid_index(eid_plus_base, 21 + l2_seen), false, 0.0, ss_skipped, false));
        }
        lane2_col = lane2_col.child(render_step_card(ui, p, steps[i], kui_ui::eid_index(eid_card_base, i), statuses[i], meters[i], selected_idx == i, now_t));
        l2_seen += 1;
    }
    lane2_col = lane2_col.child(render_connector_rail(ui, p, kui_ui::eid_index(eid_plus_base, 4), false, 0.0, ss_skipped, open_menu_slot == 4));

    root_col = root_col.child(
        kui_ui::div(ui).flex_row().items_start().justify_center()
            .child(lane1_col)
            .child(lane2_col)
    );

    let canvas_scroll = kui_ui::div(ui)
        .w_full()
        .h(370.0)
        .rounded(10.0)
        .bg(if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xfafafa) })
        .border_1()
        .border_color(p.line)
        .overflow_y_scroll()
        .child(root_col);

    // Optional inline template insertion bar when a '+' connector is active
    var outer = kui_ui::div(ui)
        .w_full()
        .max_w(620.0)
        .flex_col()
        .child(header)
        .child(canvas_scroll);

    if open_menu_slot > 0 {
        let tpls = default_templates();
        var tpl_row = kui_ui::div(ui)
            .w_full()
            .mt(6.0)
            .p(8.0)
            .rounded(8.0)
            .bg(card_bg)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Insert step template:", "选择要插入的步骤模板："))
                    .text_size(11.0).font_medium().text_color(p.muted)
            );
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
        for ti in 0..tpls.len {
            let teid = kui_ui::eid_index(eid_tpl_base, ti);
            let tl: const u8[:] = if ui.chinese { tpls[ti].title_zh } else { tpls[ti].title };
            chips = chips.child(
                kui_ui::div(ui)
                    .id_u64(teid)
                    .cursor_pointer()
                    .h(24.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(teid) { p.hover } else { p.chip })
                    .border_1()
                    .border_color(p.line)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.5, p.accent_info))
                    .child(kui_ui::text_el(ui, tl).text_size(11.0).text_color(p.ink).whitespace_nowrap())
            );
        }
        tpl_row = tpl_row.child(chips);
        outer = outer.child(tpl_row);
    }

    // 3. Footer status banner / contextual step actions / Undo button
    var left_foot = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0);
    if has_banner {
        left_foot = left_foot.child(render_status_pill(ui, p, FlowStepKind.Action, banner_status));
        if banner_status == FlowRunStatus.Done {
            left_foot = left_foot.child(
                kui_ui::text_el(ui, kui::tr(ui, "Enterprise branch passed · Self-serve skipped", "企业客户分支已通过 · 自助团队分支已跳过"))
                    .text_size(11.5).text_color(p.muted).truncate()
            );
        } else {
            left_foot = left_foot.child(
                kui_ui::text_el(ui, active_title).text_size(11.5).text_color(p.muted).truncate()
            );
        }
    } else if selected_idx >= 0 && selected_idx < steps.len {
        let sel = steps[selected_idx];
        var sel_msg: u8[..80] = [];
        if ui.chinese {
            format(sel_msg, "已选 ", sel.id, " · 可调整顺序或删除");
        } else {
            format(sel_msg, "Selected ", sel.id, " · reorder or remove");
        }
        left_foot = left_foot.child(kui_ui::text_el(ui, sel_msg).text_size(11.5).text_color(p.muted).truncate());
    } else {
        left_foot = left_foot.child(
            kui_ui::text_el(ui, kui::tr(
                ui,
                "Click + on any connector to insert a step, or Test run to trace live",
                "点击任意连线上的 + 插入步骤，或点击“测试运行”观察脉冲执行",
            ))
            .text_size(11.5).text_color(p.muted).truncate()
        );
    }

    var right_foot = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if selected_idx >= 0 && selected_idx < steps.len {
        let sel = steps[selected_idx];
        if sel.lane == 1 {
            right_foot = right_foot.child(
                kui_ui::div(ui)
                    .id_u64(eid_swap).cursor_pointer().h(24.0).px_pad(7.0).rounded(6.0)
                    .bg(if ui.is_hovered(eid_swap) { p.hover } else { p.chip })
                    .border_1().border_color(p.line).flex_none().flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reorder", "调换顺序")).text_size(11.0).text_color(p.ink).whitespace_nowrap())
            );
        }
        if sel.kind != FlowStepKind.Trigger && sel.kind != FlowStepKind.Branch {
            right_foot = right_foot.child(
                kui_ui::div(ui)
                    .id_u64(eid_rm).cursor_pointer().h(24.0).px_pad(7.0).rounded(6.0)
                    .bg(if ui.is_hovered(eid_rm) { p.red_soft } else { p.chip })
                    .border_1().border_color(p.line).flex_none().flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Remove", "删除")).text_size(11.0).text_color(p.red_ink).whitespace_nowrap())
            );
        }
    }
    if can_undo {
        right_foot = right_foot.child(
            kui_ui::div(ui)
                .id_u64(eid_undo).cursor_pointer().h(24.0).px_pad(8.0).rounded(6.0)
                .bg(if ui.is_hovered(eid_undo) { p.hover } else { card_bg })
                .border_1().border_color(p.line).flex_none().flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.0, p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let footer = kui_ui::div(ui)
        .w_full()
        .min_h(28.0)
        .mt(6.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(left_foot)
        .child(right_foot);

    outer = outer.child(footer);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(outer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_flow_builder(ui, "story-flow-builder")
}
