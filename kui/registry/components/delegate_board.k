// DelegateBoard — Task delegation board with hand-off previews, "Busy until …" proportional timelines, spinning task arcs, and Auto routing.
// Direct pure-K port of upstream KUI `registry/src/components/delegate_board.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("delegate-board").

namespace kui_delegate_board;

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

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";
let GRIP_DOTS_SVG: const u8[:] = "<circle cx=\"4.3\" cy=\"3\" r=\"0.95\" fill=\"currentColor\"></circle><circle cx=\"7.7\" cy=\"3\" r=\"0.95\" fill=\"currentColor\"></circle><circle cx=\"4.3\" cy=\"6\" r=\"0.95\" fill=\"currentColor\"></circle><circle cx=\"7.7\" cy=\"6\" r=\"0.95\" fill=\"currentColor\"></circle><circle cx=\"4.3\" cy=\"9\" r=\"0.95\" fill=\"currentColor\"></circle><circle cx=\"7.7\" cy=\"9\" r=\"0.95\" fill=\"currentColor\"></circle>";
let CHECK_MARK_SVG: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let BASE_HOUR: i64 = 7;
let BASE_MIN: i64 = 57;

enum DelegateBoardEvent {
    Assigned,
    ModeChanged,
    TaskAdded,
    Reset,
}

enum DelegateMode {
    Manual,
    Auto,
}

struct DelegateAgent {
    id: u8[..24],
    name: u8[..32],
    name_zh: u8[..32],
    model: u8[..24],
    provider: u8[..16],
    current_minutes: i64,
    rate_cents_per_min: i64,
}

fn agent_new(id: const u8[:], name: const u8[:], name_zh: const u8[:], model: const u8[:], prov: const u8[:], cur_m: i64, rate_c: i64) -> DelegateAgent {
    var aid: u8[..24] = []; aid.append(id);
    var n: u8[..32] = []; n.append(name);
    var nz: u8[..32] = []; nz.append(name_zh);
    var m: u8[..24] = []; m.append(model);
    var pr: u8[..16] = []; pr.append(prov);
    DelegateAgent { id: aid, name: n, name_zh: nz, model: m, provider: pr, current_minutes: cur_m, rate_cents_per_min: rate_c }
}

struct DelegateTask {
    id: u8[..24],
    title: u8[..48],
    title_zh: u8[..48],
    estimate_minutes: i64,
    tools: u8[..16][..2],
    default_agent: i64, // -1 unassigned, 0..3 agent index
}

fn task_new(id: const u8[:], title: const u8[:], title_zh: const u8[:], est: i64, t0: const u8[:], t1: const u8[:], ag: i64) -> DelegateTask {
    var tid: u8[..24] = []; tid.append(id);
    var tt: u8[..48] = []; tt.append(title);
    var tz: u8[..48] = []; tz.append(title_zh);
    var ts: u8[..16][..2] = [];
    if t0.len > 0 { var x: u8[..16] = []; x.append(t0); ts.push(x); }
    if t1.len > 0 { var y: u8[..16] = []; y.append(t1); ts.push(y); }
    DelegateTask { id: tid, title: tt, title_zh: tz, estimate_minutes: est, tools: ts, default_agent: ag }
}

struct DelegateSuggestion {
    task_idx: i64,
    agent_idx: i64,
}

struct DelegateBoard {
    id_str: u8[..48],
    mode: DelegateMode,
    picked_task_idx: i64,
    extra_tasks: i64,
    owners: i64[12], // -1 unassigned, 0..3 agent idx
}

fn default_agents() -> DelegateAgent[..4] {
    var list: DelegateAgent[..4] = [];
    list.push(agent_new("researcher", "Researcher", "研究智能体", "Opus 5.5", "claude", 6, 8));
    list.push(agent_new("writer", "Writer", "撰稿智能体", "Sonnet 5.5", "claude", 12, 3));
    list.push(agent_new("coder", "Coder", "编码智能体", "GPT-6 Sol", "openai", 8, 6));
    list.push(agent_new("ops", "Ops", "运维智能体", "Gemini 3.8 Flash", "gemini", 0, 1));
    list
}

fn all_tasks(extra: i64) -> DelegateTask[..12] {
    var list: DelegateTask[..12] = [];
    // 0..3 unassigned initially
    list.push(task_new("t-flaky", "Fix flaky checkout test", "修复偶发失败的结账单测", 20, "github", "", -1));
    list.push(task_new("t-churn", "Summarize churn calls", "汇总流失客户访谈纪要", 15, "slack", "notion", -1));
    list.push(task_new("t-pricing", "Update pricing page", "更新官网定价页视觉", 10, "figma", "", -1));
    list.push(task_new("t-crm", "Clean up CRM duplicates", "清理 CRM 重复客户档案", 18, "hubspot", "", -1));
    // 4..7 active & queued ($2.16 total)
    list.push(task_new("r-scan", "Competitor scan", "竞品动态扫描", 6, "", "", 0));
    list.push(task_new("w-notes", "Write release notes", "撰写版本发布说明", 12, "", "", 1));
    list.push(task_new("c-auth", "Refactor auth", "重构鉴权模块", 8, "", "", 2));
    list.push(task_new("c-stripe", "Upgrade Stripe SDK", "升级 Stripe SDK", 14, "stripe", "github", 2));
    // Extra tasks via + Task
    if extra >= 1 { list.push(task_new("t-auto-1", "Audit webhook retry backoff", "审查 Webhook 退避重试逻辑", 14, "stripe", "github", -1)); }
    if extra >= 2 { list.push(task_new("t-auto-2", "Draft Q4 customer digest", "撰写 Q4 客户进展双周报", 12, "notion", "", -1)); }
    if extra >= 3 { list.push(task_new("t-auto-3", "Verify staging CSP headers", "核验预发环境 CSP 安全响应头", 9, "github", "", -1)); }
    list
}

fn new(id: const u8[:] = "delegate-board") -> DelegateBoard {
    var idb: u8[..48] = []; idb.append(id);
    DelegateBoard {
        id_str: idb,
        mode: DelegateMode.Manual,
        picked_task_idx: -1,
        extra_tasks: 0,
        owners: [-1, -1, -1, -1, 0, 1, 2, 2, -1, -1, -1, -1],
    }
}

fn agent_busy_minutes(ag_idx: i64, tasks: const DelegateTask[:], owners: const i64[12]) -> i64 {
    var total: i64 = 0;
    for i in 0..tasks.len {
        if owners[i] == ag_idx {
            total += tasks[i].estimate_minutes;
        }
    }
    total
}

fn earliest_free_agent_idx(agents: const DelegateAgent[:], tasks: const DelegateTask[:], owners: const i64[12]) -> i64 {
    var best_idx: i64 = 0;
    var best_mins: i64 = 999999;
    for i in 0..agents.len {
        let m = agent_busy_minutes(i, tasks, owners);
        if m < best_mins {
            best_mins = m;
            best_idx = i;
        }
    }
    best_idx
}

fn format_busy_clock(added_minutes: i64) -> u8[..12] {
    let total = BASE_HOUR * 60 + BASE_MIN + added_minutes;
    let hh = (total / 60) % 24;
    let mm = total % 60;
    var out: u8[..12] = [];
    if hh < 10 { out.append("0"); }
    format(out, hh, ":");
    if mm < 10 { out.append("0"); }
    format(out, mm);
    out
}

fn fmt_usd_cents(cents: i64) -> u8[..16] {
    let dollars = cents / 100;
    let rem = cents % 100;
    var out: u8[..16] = [];
    if rem < 10 {
        format(out, "$", dollars, ".0", rem);
    } else {
        format(out, "$", dollars, ".", rem);
    }
    out
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    var out = target;
    var active = false;
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.primary_slide.reset(target);
        } else {
            s.primary_slide.duration(target, dur, rm);
        }
        let v, a = s.primary_slide.value(rm);
        out = v; active = a;
    }
    if active { ui.request_animation_frame(); }
    out
}

fn render_spinner_canvas(ui: kui_ui::Ui&, angle: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 6.5;
    let cy: f32 = 6.5;
    let r: f32 = 4.5;
    pb.add_circle(cx, cy, r, 16);
    pb.stroke_into(dl, 1.4, color.opacity(0.25), true);
    pb.reset();
    pb.add_arc(cx, cy, r, angle, angle + TAU * 0.28, 10);
    pb.stroke_into(dl, 1.6, color, true);
    kui_ui::canvas_el(ui, 13.0, 13.0, dl.vertices)
}

fn render(st: DelegateBoard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);
    let agents = default_agents();

    let eid_reset = kui_ui::eid_child(base, "reset-board-btn");
    let eid_add = kui_ui::eid_child(base, "add-task-btn");
    let eid_auto_clk = kui_ui::eid_child(base, "auto-clock");
    let eid_utask_base = kui_ui::eid_child(base, "utask");
    let eid_agent_base = kui_ui::eid_child(base, "agent-assign");
    let eid_qchip_base = kui_ui::eid_child(base, "qchip");

    // Auto switch control
    var is_auto = st.mode == DelegateMode.Auto;
    let sw_el, sw_toggled = kui::pro_switch(ui, "delegate-board-auto-sw", is_auto);
    if sw_toggled {
        st.mode = if is_auto { DelegateMode.Auto } else { DelegateMode.Manual };
        if is_auto {
            st.picked_task_idx = -1;
            {
                let c .= ui.state_of(eid_auto_clk);
                c.clock.restart(rm);
            }
        }
    }

    if ui.was_clicked(eid_reset) {
        st.mode = DelegateMode.Manual;
        st.picked_task_idx = -1;
        st.extra_tasks = 0;
        st.owners = [-1, -1, -1, -1, 0, 1, 2, 2, -1, -1, -1, -1];
        is_auto = false;
    }
    if ui.was_clicked(eid_add) {
        if st.extra_tasks < 3 {
            let ni = 8 + st.extra_tasks;
            st.owners[ni] = -1;
            st.extra_tasks += 1;
        }
    }

    let tasks = all_tasks(st.extra_tasks);

    // Handle unassigned task pick
    for ti in 0..tasks.len {
        if st.owners[ti] < 0 && ui.was_clicked(kui_ui::eid_index(eid_utask_base, ti)) {
            st.picked_task_idx = if st.picked_task_idx == ti { -1 } else { ti };
        }
        // Handle queued chip click to unassign (for non-first tasks of an agent)
        if st.owners[ti] >= 0 && ui.was_clicked(kui_ui::eid_index(eid_qchip_base, ti)) {
            st.owners[ti] = -1;
            st.picked_task_idx = ti;
        }
    }

    // Handle click on agent assign header
    for ai in 0..agents.len {
        if ui.was_clicked(kui_ui::eid_index(eid_agent_base, ai)) {
            var target_task = st.picked_task_idx;
            if target_task < 0 || target_task >= tasks.len || st.owners[target_task] >= 0 {
                // Assign suggested task t-flaky if unassigned and ai == coder, else first unassigned
                if ai == 2 && st.owners[0] < 0 {
                    target_task = 0;
                } else {
                    for ti in 0..tasks.len {
                        if st.owners[ti] < 0 { target_task = ti; break; }
                    }
                }
            }
            if target_task >= 0 && target_task < tasks.len && st.owners[target_task] < 0 {
                st.owners[target_task] = ai;
                st.picked_task_idx = -1;
            }
        }
    }

    // Auto-route one task every 0.85s when Auto is on
    var unassigned_cnt: i64 = 0;
    var first_unassigned: i64 = -1;
    for ti in 0..tasks.len {
        if st.owners[ti] < 0 {
            if first_unassigned < 0 { first_unassigned = ti; }
            unassigned_cnt += 1;
        }
    }
    if st.mode == DelegateMode.Auto && first_unassigned >= 0 {
        if rm {
            for ti in 0..tasks.len {
                if st.owners[ti] < 0 {
                    st.owners[ti] = earliest_free_agent_idx(agents, tasks, st.owners);
                }
            }
            unassigned_cnt = 0;
            first_unassigned = -1;
        } else {
            var due = false;
            {
                let c .= ui.state_of(eid_auto_clk);
                let _, act = c.clock.time(0.85, false);
                if !act {
                    due = true;
                    c.clock.restart(false);
                }
            }
            if due {
                st.owners[first_unassigned] = earliest_free_agent_idx(agents, tasks, st.owners);
                unassigned_cnt -= 1;
                first_unassigned = -1;
                for ti in 0..tasks.len {
                    if st.owners[ti] < 0 { first_unassigned = ti; break; }
                }
            }
            ui.request_animation_frame();
        }
    }

    // Compute spinning arc angle for busy agents
    var any_busy = false;
    for ai in 0..agents.len {
        if agent_busy_minutes(ai, tasks, st.owners) > 0 { any_busy = true; break; }
    }
    let spin_angle: f32 = if rm || !any_busy {
        -1.2
    } else {
        ui.request_animation_frame();
        let t = (kui_ui::now_secs() / 0.90) as f32;
        (t - floor(t)) * TAU
    };

    // Determine active preview pair (task_idx -> agent_idx)
    var prev_task: i64 = -1;
    var prev_agent: i64 = -1;
    if st.mode == DelegateMode.Auto && first_unassigned >= 0 {
        prev_task = first_unassigned;
        prev_agent = earliest_free_agent_idx(agents, tasks, st.owners);
    } else if st.picked_task_idx >= 0 && st.picked_task_idx < tasks.len && st.owners[st.picked_task_idx] < 0 {
        prev_task = st.picked_task_idx;
        // Preview on hovered agent or earliest free
        prev_agent = earliest_free_agent_idx(agents, tasks, st.owners);
        for ai in 0..agents.len {
            if ui.is_hovered(kui_ui::eid_index(eid_agent_base, ai)) {
                prev_agent = ai;
                break;
            }
        }
    } else if st.owners[0] < 0 {
        // Default upstream suggestion: t-flaky -> coder (idx 2)
        prev_task = 0;
        prev_agent = 2;
    }

    // Total queued spend
    var total_cents: i64 = 0;
    for ai in 0..agents.len {
        total_cents += agent_busy_minutes(ai, tasks, st.owners) * agents[ai].rate_cents_per_min;
    }
    let anim_cents = spring_val(ui, kui_ui::eid_child(base, "spend-rn"), total_cents, 0.32, rm);
    let spend_s = fmt_usd_cents((anim_cents + 0.5) as i64);

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let lane_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };

    // 1. Header Bar
    let hint_str = if st.mode == DelegateMode.Auto {
        if unassigned_cnt > 0 {
            kui::tr(ui, "Auto-routing tasks to whichever agent frees up earliest…", "正自动将待办任务分发给最早空闲的智能体…")
        } else {
            kui::tr(ui, "All tasks delegated — add a task to watch Auto route it", "全部任务已分派 —— 点击“+ 任务”可观察自动路由")
        }
    } else if st.picked_task_idx >= 0 {
        kui::tr(ui, "Click an agent row to assign, or toggle Auto", "点击右侧智能体行即可指派，或开启自动指派")
    } else {
        kui::tr(ui, "Drag a task onto an agent", "将任务拖放到右侧智能体卡片上")
    };

    var hdr = kui_ui::div(ui)
        .w_full().px_pad(14.0).py_pad(10.0).border_b_1().border_color(p.line)
        .flex_row().items_center().gap(9.0)
        .child(kui::pro_svg(ui, SPARK_SVG, 15.0, 14.0, p.accent_info))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Delegate", "任务委派看板")).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, hint_str).text_size(12.0).text_color(p.muted).truncate()));

    if unassigned_cnt == 0 || st.extra_tasks > 0 {
        hdr = hdr
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_reset).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reset", "重置")).tab_index(0)
                    .h(25.0).px_pad(7.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center().gap(4.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, p.text))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
            );
    }
    hdr = hdr
        .child(
            kui_ui::div(ui)
                .id_u64(eid_add).role(kgpui::Role.Button).aria_label(kui::tr(ui, "+ Task", "+ 任务")).tab_index(0)
                .h(25.0).px_pad(8.0).rounded(6.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                .cursor_pointer().flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "+ Task", "+ 任务")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Auto", "自动指派")).text_size(12.0).font_medium().text_color(if st.mode == DelegateMode.Auto { p.strong } else { p.muted }).whitespace_nowrap())
                .child(sw_el)
        );

    // 2. Left Unassigned Pile
    var u_stack = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    if unassigned_cnt == 0 {
        u_stack = u_stack.child(
            kui_ui::div(ui).min_h(80.0).px_pad(10.0).flex_col().items_center().justify_center().gap(6.0)
                .child(kui::pro_svg(ui, CHECK_MARK_SVG, 18.0, 16.0, p.green_ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "All tasks handed off", "待办池已全部指派")).text_size(12.0).text_color(p.muted).text_center())
        );
    } else {
        for ti in 0..tasks.len {
            if st.owners[ti] >= 0 { continue; }
            let tk = tasks[ti];
            let teid = kui_ui::eid_index(eid_utask_base, ti);
            let is_picked = st.picked_task_idx == ti || prev_task == ti;
            let ttl: const u8[:] = if ui.chinese { tk.title_zh } else { tk.title };
            var est_buf: u8[..16] = [];
            format(est_buf, "~", tk.estimate_minutes, " min");

            var meta = kui_ui::div(ui).flex_row().items_center().gap(5.0);
            for tool_i in 0..tk.tools.len {
                meta = meta.child(kui::pro_app_tile(ui, tk.tools[tool_i], 15.0));
            }
            meta = meta.child(kui_ui::text_el(ui, est_buf).text_size(11.0).text_color(p.muted).whitespace_nowrap());

            u_stack = u_stack.child(
                kui_ui::div(ui)
                    .id_u64(teid).role(kgpui::Role.Button).aria_label(ttl).selected(is_picked).tab_index(0)
                    .w_full().px_pad(8.0).py_pad(7.5).rounded(8.0)
                    .bg(if is_picked { p.accent_soft } else { card_bg }).hover_bg(if is_picked { p.accent_soft } else { p.hover })
                    .border_1().border_color(if is_picked { p.blue.opacity(0.42) } else { p.line })
                    .cursor_pointer().flex_row().items_start().gap(6.0)
                    .child(kui_ui::div(ui).pt(2.5).flex_none().child(kui::pro_svg(ui, GRIP_DOTS_SVG, 12.0, 12.0, p.faint)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.5)
                            .child(kui_ui::text_el(ui, ttl).text_size(12.0).font_medium().text_color(p.ink).truncate())
                            .child(meta)
                    )
            );
        }
    }

    var ucnt_buf: u8[..8] = [];
    format(ucnt_buf, unassigned_cnt);
    let left_pile = kui_ui::div(ui)
        .w(224.0).flex_none().m(10.0).mr(0.0).p(8.0).rounded(10.0).bg(lane_bg)
        .flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).px_pad(4.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Unassigned", "待分配")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).min_w(17.0).h(17.0).px_pad(4.5).rounded(4.0).bg(card_bg).border_1().border_color(p.line)
                        .flex_none().flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, ucnt_buf).text_size(10.5).font_medium().text_color(p.text))
                )
        )
        .child(kui_ui::div(ui).w_full().max_h(340.0).overflow_y_scroll().child(u_stack));

    // 3. Right Specialist Agents Roster
    var roster = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    for ai in 0..agents.len {
        let ag = agents[ai];
        let ag_name: const u8[:] = if ui.chinese { ag.name_zh } else { ag.name };
        let busy_m = agent_busy_minutes(ai, tasks, st.owners);
        let is_targeted = prev_agent == ai && prev_task >= 0;
        let add_m = if is_targeted { tasks[prev_task].estimate_minutes } else { 0 };
        let aeid = kui_ui::eid_index(eid_agent_base, ai);

        // Proportional 0..60m bar via Slide
        let cur_r: f32 = min(1.0, max(0.0, (busy_m as f32) / 60.0));
        let anim_cur = max(0.0, min(1.0, spring_val(ui, kui_ui::eid_child(aeid, "cur"), cur_r, 0.34, rm)));
        let add_r: f32 = min(max(0.0, 1.0 - anim_cur), max(0.0, (add_m as f32) / 60.0));
        let anim_add = max(0.0, min(max(0.0, 1.0 - anim_cur), spring_val(ui, kui_ui::eid_child(aeid, "add"), add_r, 0.28, rm)));
        let spot = spring_val(ui, kui_ui::eid_child(aeid, "spot"), if is_targeted { 1.0 } else { 0.0 }, 0.22, rm);

        // Load / Busy-until badge + preview delta cost
        var badge_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if is_targeted {
            let dc_s = fmt_usd_cents(add_m * ag.rate_cents_per_min);
            var plus_dc: u8[..20] = []; format(plus_dc, "+", dc_s);
            let until_s = format_busy_clock(busy_m + add_m);
            var prev_lbl: u8[..32] = [];
            format(prev_lbl, "+", add_m, "m ", kui::tr(ui, "until", "至"), " ", until_s);
            badge_el = badge_el
                .child(kui_ui::text_el(ui, plus_dc).text_size(11.0).font_medium().font_mono().text_color(p.accent_info).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(card_bg).border_1().border_color(p.blue.opacity(0.35)).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, prev_lbl).text_size(10.5).font_medium().text_color(p.accent_info).whitespace_nowrap())
                );
        } else if busy_m == 0 {
            badge_el = badge_el.child(
                kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(p.green_soft).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Free", "空闲")).text_size(10.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
            );
        } else {
            let until_s = format_busy_clock(busy_m);
            var busy_lbl: u8[..32] = [];
            format(busy_lbl, kui::tr(ui, "Busy until", "忙至"), " ", until_s);
            badge_el = badge_el.child(
                kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(p.chip).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, busy_lbl).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
            );
        }

        // Rate label
        let rate_s = fmt_usd_cents(ag.rate_cents_per_min);
        var rate_buf: u8[..24] = [];
        format(rate_buf, rate_s, "/min");

        // Timeline bar
        var bar = kui_ui::div(ui).w_full().h(4.0).rounded(2.0).bg(p.chip).overflow_hidden().flex_row().items_center();
        if anim_cur > 0.003 { bar = bar.child(kui_ui::div(ui).h_full().w_pct(anim_cur).bg(p.ink.opacity(0.26))); }
        if anim_add > 0.003 { bar = bar.child(kui_ui::div(ui).h_full().w_pct(anim_add).bg(p.accent_info)); }

        // Queued task chips (sibling below clickable agent header so zero stolen clicks!)
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(5.0);
        var q_count: i64 = 0;
        for ti in 0..tasks.len {
            if st.owners[ti] != ai { continue; }
            let tk = tasks[ti];
            let ttl: const u8[:] = if ui.chinese { tk.title_zh } else { tk.title };
            if q_count == 0 {
                chips = chips.child(
                    kui_ui::div(ui).h(22.0).pl(6.0).pr(8.0).rounded(5.5).bg(p.accent_soft).flex_none()
                        .flex_row().items_center().gap(5.0)
                        .child(render_spinner_canvas(ui, spin_angle, p.accent_info))
                        .child(kui_ui::text_el(ui, ttl).text_size(11.5).font_medium().text_color(p.accent_info).whitespace_nowrap())
                );
            } else if q_count < 3 {
                var qbtn = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(eid_qchip_base, ti)).role(kgpui::Role.Button).aria_label(ttl).tab_index(0)
                    .h(22.0).pl(6.0).pr(8.0).rounded(5.5).bg(card_bg).hover_bg(p.hover).border_1().border_color(p.line_strong)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(4.5);
                for tool_i in 0..tk.tools.len {
                    qbtn = qbtn.child(kui::pro_app_tile(ui, tk.tools[tool_i], 13.0));
                }
                qbtn = qbtn.child(kui_ui::text_el(ui, ttl).text_size(11.5).text_color(p.ink).whitespace_nowrap());
                chips = chips.child(qbtn);
            }
            q_count += 1;
        }
        if q_count > 3 {
            var more_buf: u8[..8] = []; format(more_buf, "+", q_count - 3);
            chips = chips.child(
                kui_ui::div(ui).h(22.0).px_pad(6.5).rounded(5.5).bg(card_bg).border_1().border_color(p.line).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, more_buf).text_size(11.0).font_medium().text_color(p.text))
            );
        }

        let row_bg = kui::pro_mix_color(kgpui::transparent_black(), p.accent_soft, spot);
        let row_edge = kui::pro_mix_color(p.line_soft, p.blue.opacity(0.38), spot);

        // Agent header is the clickable assign target; chips sit as sibling below (0 nested clickables!)
        let ag_header = kui_ui::div(ui)
            .id_u64(aeid).role(kgpui::Role.Button).aria_label(ag_name).tab_index(0)
            .w_full().rounded(6.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(9.0)
                    .child(kui::pro_app_tile(ui, ag.provider, 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, ag_name).text_size(12.5).font_medium().text_color(p.strong).truncate())
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                    .child(kui_ui::text_el(ui, ag.model).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                                    .child(kui_ui::text_el(ui, rate_buf).text_size(11.0).font_mono().text_color(p.faint).whitespace_nowrap())
                            )
                    )
            )
            .child(badge_el);

        var ag_card = kui_ui::div(ui)
            .w_full().p(8.0).rounded(9.0).bg(row_bg).border_1().border_color(row_edge)
            .flex_col().gap(5.5)
            .child(ag_header)
            .child(bar);
        if q_count > 0 { ag_card = ag_card.child(chips); }
        roster = roster.child(ag_card);
    }

    let right_roster = kui_ui::div(ui)
        .flex_1().min_w(0.0).p(12.0).flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).px_pad(4.0).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agents", "智能体队列")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, spend_s).text_size(12.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "in queues", "队列预计费用")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(roster);

    let board = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Delegate", "任务委派看板"))
        .w_full()
        .max_w(736.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .overflow_hidden()
        .flex_col()
        .child(hdr)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_stretch()
                .child(left_pile)
                .child(right_roster)
        );

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .bg(p.page)
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(board)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("delegate-board-demo-state");
    let oid = kui_ui::eid_child(sid, "owners");
    var st = new("delegate-board-demo");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0; // manual, picked=-1, extra=0
        }
        let v = r.int_val;
        st.mode = if (v & 1) != 0 { DelegateMode.Auto } else { DelegateMode.Manual };
        st.picked_task_idx = ((v >> 1) & 15) - 1;
        st.extra_tasks = (v >> 5) & 3;
    }
    {
        let o .= ui.state_of(oid);
        if !o.initialized {
            o.initialized = true;
            // Encode 12 owners * 3 bits (val + 1 in 0..5): default [-1,-1,-1,-1, 0,1,2,2, -1,-1,-1,-1]
            var packed: i64 = 0;
            for i in 0..12 {
                let code = st.owners[i] + 1;
                packed = packed | ((code & 7) << (i * 3));
            }
            o.int_val = packed;
        } else {
            let packed = o.int_val;
            for i in 0..12 {
                st.owners[i] = ((packed >> (i * 3)) & 7) - 1;
            }
        }
    }
    let el = render(st, ui);
    {
        let w .= ui.state_of(sid);
        w.int_val = (if st.mode == DelegateMode.Auto { 1 } else { 0 })
            | (((st.picked_task_idx + 1) & 15) << 1)
            | ((st.extra_tasks & 3) << 5);
    }
    {
        let o .= ui.state_of(oid);
        var packed: i64 = 0;
        for i in 0..12 {
            packed = packed | (((st.owners[i] + 1) & 7) << (i * 3));
        }
        o.int_val = packed;
    }
    el
}
