// AgentLanes — Live horizontal multi-agent swimlane timeline with inter-lane handoff curves and inline approvals.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_lanes.rs.

namespace kui_agent_lanes;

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

let LANE_H: f32 = 48.0;
let BLOCK_TOP: f32 = 10.0;
let BLOCK_H: f32 = 28.0;
let AGENT_COL_W: f32 = 158.0;
let DEFAULT_SPAN_MS: i64 = 1800000;

let SPARK_BAR_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"/><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"/>";

enum LaneTaskStatus {
    Done,
    Running,
    Waiting,
    Failed,
}

enum AgentLanesEvent {
    Approve,
    Reject,
    OpenTask,
    SelectTask,
}

struct LaneAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    model: const u8[:] = "",
    avatar: const u8[:] = "claude",
}

struct LaneTask {
    id: const u8[:] = "",
    agent_idx: i64 = 0,
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    status: LaneTaskStatus = LaneTaskStatus.Done,
    start_ms: i64 = 0,
    end_ms: i64 = -1, // -1 = live to now
    handoff_to_idx: i64 = -1,
    ask: const u8[:] = "",
    ask_zh: const u8[:] = "",
    summary0: const u8[:] = "",
    summary1: const u8[:] = "",
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
}

root struct AgentLanes {
    id_str: const u8[:] = "agent-control-room",
    title: const u8[:] = "",
    agents: LaneAgent[>..] = [],
    tasks: LaneTask[>..] = [],
    span_ms: i64 = DEFAULT_SPAN_MS,
    stripe_decision: i64 = 0, // 0=Waiting, 1=Approved(Running), 2=Rejected(Failed)
    selected_task_idx: i64 = -1,
    loading: bool = false,
    empty: bool = false,
}

fn populate_default_lanes(al: AgentLanes&) {
    al.agents.clear();
    al.tasks.clear();

    // 4 agents (0..3)
    al.agents.push(LaneAgent { id: "research", name: "Researcher", name_zh: "研究智能体", model: "Opus 5.5", avatar: "claude" });
    al.agents.push(LaneAgent { id: "writer", name: "Writer", name_zh: "写作智能体", model: "GPT-6 Sol", avatar: "gpt" });
    al.agents.push(LaneAgent { id: "reviewer", name: "Reviewer", name_zh: "审查智能体", model: "Gemini 3 Pro", avatar: "gemini" });
    al.agents.push(LaneAgent { id: "ops", name: "Ops", name_zh: "运维智能体", model: "Gemini 3.8 Flash", avatar: "gemini" });

    // 6 tasks (0..5) across 30m window [0..1_800_000]
    // 0: t-audit -> hands off to t-copy(2)
    al.tasks.push(LaneTask {
        id: "t-audit", agent_idx: 0, title: "Competitor pricing audit", title_zh: "竞品定价调研",
        status: LaneTaskStatus.Done, start_ms: 60000, end_ms: 760000, handoff_to_idx: 2,
        tool0: "Drive", tool1: "Notion",
        summary0: "Compared 6 SaaS tier tables and seat models",
        summary1: "Saved structured matrix to Notion brief",
    });
    // 1: t-sla
    al.tasks.push(LaneTask {
        id: "t-sla", agent_idx: 0, title: "Enterprise SLA benchmarks", title_zh: "企业级 SLA 基准对比",
        status: LaneTaskStatus.Running, start_ms: 1080000, end_ms: -1, handoff_to_idx: -1,
        tool0: "Notion",
        summary0: "Reviewing uptime credit clauses across 4 vendors",
        summary1: "Drafting SOC2 & SSO tier inclusions",
    });
    // 2: t-copy -> hands off to t-verify(3)
    al.tasks.push(LaneTask {
        id: "t-copy", agent_idx: 1, title: "Draft tier copy & FAQs", title_zh: "撰写套餐文案与常见问答",
        status: LaneTaskStatus.Done, start_ms: 660000, end_ms: 1320000, handoff_to_idx: 3,
        tool0: "Slack", tool1: "Figma",
        summary0: "Wrote headline, 3 tier cards, and 8 billing FAQs",
        summary1: "Synced copy frames directly into Figma",
    });
    // 3: t-verify
    al.tasks.push(LaneTask {
        id: "t-verify", agent_idx: 2, title: "Verify annual billing math", title_zh: "校验年付折扣计费逻辑",
        status: LaneTaskStatus.Running, start_ms: 1120000, end_ms: -1, handoff_to_idx: -1,
        tool0: "GitHub", tool1: "Linear",
        summary0: "Checked 20% annual discount & proration edge cases",
        summary1: "Running Playwright checkout assertions",
    });
    // 4: t-crm -> hands off to t-stripe(5)
    al.tasks.push(LaneTask {
        id: "t-crm", agent_idx: 3, title: "Sync CRM plan tags", title_zh: "同步 CRM 套餐标签",
        status: LaneTaskStatus.Done, start_ms: 160000, end_ms: 740000, handoff_to_idx: 5,
        tool0: "HubSpot",
        summary0: "Mapped Pro & Enterprise lifecycle properties in HubSpot",
    });
    // 5: t-stripe (Waiting -> Approved/Rejected)
    let st_status = if al.stripe_decision == 1 {
        LaneTaskStatus.Running
    } else if al.stripe_decision == 2 {
        LaneTaskStatus.Failed
    } else {
        LaneTaskStatus.Waiting
    };
    let st_end: i64 = if al.stripe_decision == 2 { 1500000 } else { -1 };
    al.tasks.push(LaneTask {
        id: "t-stripe", agent_idx: 3, title: "Publish Stripe price IDs", title_zh: "发布 Stripe 正式价格 ID",
        status: st_status, start_ms: 780000, end_ms: st_end, handoff_to_idx: -1,
        tool0: "Stripe",
        ask: "Create live Stripe price IDs for Pro ($29/mo) and Team ($79/mo) in production?",
        ask_zh: "确认在生产环境创建 Pro（$29/月）与 Team（$79/月）的正式 Stripe 价格 ID？",
        summary0: "Staged 4 monthly/annual price objects in Stripe",
    });
}

fn paint_dashed_cubic_handoff(
    dl: kui_ui::DrawList&,
    x0: f32, y0: f32, x1: f32, y1: f32,
    phase: f32,
    col: kgpui::Hsla,
) {
    let steps: i64 = 24;
    let dx = max(18.0, abs(x1 - x0));
    let c1x = x0 + dx * 0.52;
    let c2x = x1 - dx * 0.52;
    for i in 0..steps {
        let fi: f32 = i;
        let fs: f32 = steps;
        let u0 = fi / fs;
        let u1 = (fi + 0.55) / fs;
        // Animate dashed shift
        let shift = fract(u0 - phase * 0.25);
        if ((shift * 12.0) as i64) % 2 != 0 { continue; }

        let inv0 = 1.0 - u0;
        let bx0 = inv0 * inv0 * inv0 * x0 + 3.0 * inv0 * inv0 * u0 * c1x + 3.0 * inv0 * u0 * u0 * c2x + u0 * u0 * u0 * x1;
        let by0 = inv0 * inv0 * inv0 * y0 + 3.0 * inv0 * inv0 * u0 * y0 + 3.0 * inv0 * u0 * u0 * y1 + u0 * u0 * u0 * y1;
        let inv1 = 1.0 - min(1.0, u1);
        let uu1 = min(1.0, u1);
        let bx1 = inv1 * inv1 * inv1 * x0 + 3.0 * inv1 * inv1 * uu1 * c1x + 3.0 * inv1 * uu1 * uu1 * c2x + uu1 * uu1 * uu1 * x1;
        let by1 = inv1 * inv1 * inv1 * y0 + 3.0 * inv1 * inv1 * uu1 * y0 + 3.0 * inv1 * uu1 * uu1 * y1 + uu1 * uu1 * uu1 * y1;
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(bx0, by0));
        pb.line_to(kui_ui::point(bx1, by1));
        pb.stroke_into(dl, 1.35, col, true);
    }
}

fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(24.0).px_pad(8.0).rounded(5.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.0);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.0).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn render(ui: kui_ui::Ui&, al: AgentLanes&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(al.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let card_w = clamp(ui.viewport_w - 40.0, 560.0, 840.0);
    let track_w = max(360.0, card_w - AGENT_COL_W - 18.0);
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.10) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.07) };
    let run_bg = if p.dark { kui_ui::rgb(0x0077ff).with_alpha(0.24) } else { kui_ui::rgb(0x008ff5).with_alpha(0.11) };
    let run_fg = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x006dcb) };
    let run_edge = run_fg.with_alpha(0.62);
    let warn_bg = if p.dark { kui_ui::rgb(0xfb6a00).with_alpha(0.18) } else { kui_ui::rgb(0xff9c00).with_alpha(0.17) };
    let warn_fg = p.amber_ink;
    let done_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.065) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.05) };
    let rail_c = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.22) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.16) };

    let pulse_alpha = 0.55 + 0.45 * abs(cos((now_s / 1.6) * 6.2831853));
    let flow_phase = fract(now_s / 0.90);

    let an = al.agents.len;
    let tn = al.tasks.len;
    var running_cnt: i64 = 0;
    var waiting_cnt: i64 = 0;
    for i in 0..tn {
        if al.tasks[i].status == LaneTaskStatus.Running { running_cnt += 1; }
        if al.tasks[i].status == LaneTaskStatus.Waiting { waiting_cnt += 1; }
    }

    let title_str: const u8[:] = if al.title.len > 0 { al.title } else { kui::tr(ui, "Agents", "智能体泳道") };
    let span_mins = max(1, al.span_ms / 60000);
    let win_lbl = if zh { str("最近 ", span_mins, " 分钟") } else { str("Last ", span_mins, "m") };

    var counts_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(12.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(run_fg).flex_none())
                .child(kui_ui::text_el(ui, str(running_cnt, " ", kui::tr(ui, "running", "个运行中"))).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    if waiting_cnt > 0 {
        counts_row = counts_row.child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(warn_fg.with_alpha(pulse_alpha)).flex_none())
                .child(kui_ui::text_el(ui, str(waiting_cnt, " ", kui::tr(ui, "needs you", "个待确认"))).text_size(12.0).font_medium().text_color(warn_fg).whitespace_nowrap())
        );
    }

    let bar_header = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).border_b_1().border_color(p.line)
        .flex_row().items_center().gap(10.0)
        .child(kui_ui::svg_el(ui, SPARK_BAR_SVG, 15.0, 14.0, run_fg).flex_none())
        .child(kui_ui::text_el(ui, title_str).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
        .child(counts_row)
        .child(
            kui_ui::div(ui).h(21.0).px_pad(8.0).rounded(6.0).bg(p.chip).flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, win_lbl).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
        );

    // Left agents column (offset top by 20px for time axis)
    var agents_col = kui_ui::div(ui).w(AGENT_COL_W).pt(20.0).flex_none().flex_col();
    for ai in 0..an {
        let ag = al.agents[ai];
        var has_run = false;
        var has_wait = false;
        for ti in 0..tn {
            if al.tasks[ti].agent_idx == ai {
                if al.tasks[ti].status == LaneTaskStatus.Running { has_run = true; }
                if al.tasks[ti].status == LaneTaskStatus.Waiting { has_wait = true; }
            }
        }
        var name_row = kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w(0.0)
            .child(kui_ui::text_el(ui, if zh { ag.name_zh } else { ag.name }).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
        if has_wait {
            name_row = name_row.child(
                kui_ui::div(ui).h(16.0).px_pad(4.5).rounded(4.0).bg(warn_bg).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认")).text_size(10.0).font_medium().text_color(warn_fg).whitespace_nowrap())
            );
        } else if !has_run {
            name_row = name_row.child(
                kui_ui::div(ui).h(16.0).px_pad(4.5).rounded(4.0).bg(p.chip).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Idle", "空闲")).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
            );
        }
        agents_col = agents_col.child(
            kui_ui::div(ui).w_full().h(LANE_H).pl(14.0).pr(6.0).flex_row().items_center().gap(8.0)
                .child(kui::pro_agent_avatar(ui, ag.avatar, 24.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                        .child(name_row)
                        .child(kui_ui::text_el(ui, ag.model).text_size(11.0).text_color(p.muted))
                )
        );
    }

    // Top time axis (`-25m .. -5m` + `now`)
    var top_ticks = kui_ui::div(ui).w(track_w).h(20.0).relative();
    for step in 1..6 {
        let mins_ago = ((6 - step) * span_mins) / 6;
        let sf: f32 = step;
        let lx = (sf / 6.0) * track_w - 14.0;
        top_ticks = top_ticks.child(
            kui_ui::div(ui).absolute().left(lx).top(2.0)
                .child(kui_ui::text_el(ui, str("−", mins_ago, "m")).text_size(10.5).text_color(p.faint).whitespace_nowrap())
        );
    }
    top_ticks = top_ticks.child(
        kui_ui::div(ui).absolute().right(0.0).top(2.0).h(15.0).px_pad(5.0).rounded(4.0).bg(run_bg)
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "now", "此刻")).text_size(10.0).font_medium().text_color(run_fg).whitespace_nowrap())
    );

    // Track canvas: horizontal dividers, dashed time ticks, right `now` line, and curved handoffs
    let track_h = an * LANE_H;
    let span_f: f32 = al.span_ms;
    var dl = kui_ui::DrawList { .. };
    for r in 1..(an + 1) {
        let ly = r * LANE_H;
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(0.0, ly));
        pb.line_to(kui_ui::point(track_w, ly));
        pb.stroke_into(dl, 1.0, p.line, true);
    }
    for step in 1..6 {
        let sf: f32 = step;
        let tx = (sf / 6.0) * track_w;
        var y: f32 = 0.0;
        while y < track_h {
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(tx, y));
            pb.line_to(kui_ui::point(tx, min(track_h, y + 2.5)));
            pb.stroke_into(dl, 1.0, p.line, true);
            y += 5.5;
        }
    }
    // Right-edge `now` cursor line
    var npb = kui_ui::PathBuilder { .. };
    npb.move_to(kui_ui::point(track_w - 0.75, 0.0));
    npb.line_to(kui_ui::point(track_w - 0.75, track_h));
    npb.stroke_into(dl, 1.5, run_edge, true);

    // Inter-lane curved handoffs
    for ti in 0..tn {
        let src = al.tasks[ti];
        if src.handoff_to_idx < 0 || src.handoff_to_idx >= tn { continue; }
        let dst = al.tasks[src.handoff_to_idx];
        let end_ms = if src.end_ms >= 0 { src.end_ms } else { al.span_ms };
        let u0 = kui_ui::clamp01(end_ms / span_f);
        let u1 = kui_ui::clamp01(dst.start_ms / span_f);
        let x0 = u0 * track_w;
        let y0 = src.agent_idx * LANE_H + LANE_H * 0.5;
        let x1 = max(x0 + 4.0, u1 * track_w);
        let y1 = dst.agent_idx * LANE_H + LANE_H * 0.5;
        let is_live = dst.status == LaneTaskStatus.Running || dst.status == LaneTaskStatus.Waiting;
        paint_dashed_cubic_handoff(dl, x0, y0, x1, y1, if is_live { flow_phase } else { 0.0 }, if is_live { run_edge } else { rail_c });
    }

    var track_box = kui_ui::div(ui).w(track_w).h(track_h).relative()
        .child(kui_ui::canvas_el(ui, track_w, track_h, dl.vertices).absolute().top(0.0).left(0.0));

    // Inline Reject / Approve handlers for waiting Stripe block
    let inl_rej_id = kui_ui::eid_index(base_eid, 200);
    let inl_app_id = kui_ui::eid_index(base_eid, 201);
    if ui.was_clicked(inl_rej_id) {
        al.stripe_decision = 2;
        al.selected_task_idx = -1;
        populate_default_lanes(al);
    }
    if ui.was_clicked(inl_app_id) {
        al.stripe_decision = 1;
        al.selected_task_idx = -1;
        populate_default_lanes(al);
    }

    // Render 6 task blocks
    for ti in 0..tn {
        let t = al.tasks[ti];
        let blk_id = kui_ui::eid_index(base_eid, 50 + ti);
        if ui.was_clicked(blk_id) {
            if al.selected_task_idx == ti { al.selected_task_idx = -1; } else { al.selected_task_idx = ti; }
        }
        let end_ms = if t.end_ms >= 0 { t.end_ms } else { al.span_ms };
        let l_frac = kui_ui::clamp01(t.start_ms / span_f);
        let w_frac = clamp((end_ms - t.start_ms) / span_f, 0.06, 1.0 - l_frac);
        let lx = l_frac * track_w;
        let bw = max(36.0, w_frac * track_w);
        let ty = t.agent_idx * LANE_H + BLOCK_TOP;

        let blk_bg = match t.status {
            Done => done_bg,
            Running => run_bg,
            Waiting => warn_bg,
            Failed => p.red_soft,
        };
        let blk_fg = match t.status {
            Done => p.text,
            Running => run_fg,
            Waiting => warn_fg,
            Failed => p.red_ink,
        };
        let is_sel = al.selected_task_idx == ti;
        let disp_title = if zh { t.title_zh } else { t.title };

        var blk = kui_ui::div(ui).id_u64(blk_id).absolute().left(lx).top(ty).w(bw).h(BLOCK_H)
            .px_pad(7.0).rounded(6.0).overflow_hidden().bg(blk_bg)
            .border_1().border_color(if is_sel { run_edge } else if t.status == LaneTaskStatus.Running { run_edge.with_alpha(0.45) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .cursor_pointer().flex_row().items_center().gap(4.5);

        if t.status == LaneTaskStatus.Done {
            blk = blk.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green_ink).flex_none());
        }
        if t.tool0.len > 0 {
            blk = blk.child(kui::pro_app_tile(ui, t.tool0, 13.0));
        }
        blk = blk.child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, disp_title).text_size(11.0).font_medium().text_color(blk_fg).whitespace_nowrap())
        );

        if t.status == LaneTaskStatus.Waiting && bw >= 170.0 {
            blk = blk
                .child(
                    kui_ui::div(ui).id_u64(inl_rej_id).h(19.0).px_pad(5.5).rounded(4.0).bg(card_bg).hover_bg(p.hover)
                        .border_1().border_color(p.line_strong).cursor_pointer().flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(10.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(inl_app_id).h(19.0).px_pad(6.0).rounded(4.0).bg(p.primary).cursor_pointer().flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(10.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                );
        }
        track_box = track_box.child(blk);
    }

    // Popover when a task block is clicked
    if al.selected_task_idx >= 0 && al.selected_task_idx < tn {
        let st = al.tasks[al.selected_task_idx];
        let close_pop_id = kui_ui::eid_index(base_eid, 210);
        if ui.was_clicked(close_pop_id) { al.selected_task_idx = -1; }
        let pop_y = clamp(st.agent_idx * LANE_H + 6.0, 4.0, max(4.0, track_h - 106.0));
        let disp_title = if zh { st.title_zh } else { st.title };

        if st.status == LaneTaskStatus.Waiting {
            let ask_txt = if zh { st.ask_zh } else { st.ask };
            let pop = kui_ui::div(ui).absolute().right(8.0).top(pop_y).w(284.0).p(11.0).rounded(10.0)
                .bg(card_bg).border_1().border_color(p.line_strong).flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, disp_title).text_size(12.5).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::div(ui).id_u64(close_pop_id).size(20.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, p.muted))
                        )
                )
                .child(kui_ui::text_el(ui, ask_txt).text_size(11.5).line_height(16.5).text_color(p.text))
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_end().gap(6.0)
                        .child(u64_btn(ui, inl_rej_id, kui::tr(ui, "Reject", "拒绝"), false))
                        .child(u64_btn(ui, inl_app_id, kui::tr(ui, "Approve", "批准"), true))
                );
            track_box = track_box.child(pop);
        } else {
            let tip_bg = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0x18181b) };
            let ag = al.agents[st.agent_idx];
            let ag_lbl = if zh { ag.name_zh } else { ag.name };
            var pop = kui_ui::div(ui).absolute().right(8.0).top(pop_y).w(272.0).p(10.0).rounded(9.0)
                .bg(tip_bg).border_1().border_color(kui_ui::hsla(0.0, 0.0, 1.0, 0.14)).flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, str(ag_lbl, " · ", disp_title)).text_size(11.5).font_medium().text_color(kui_ui::rgb(0xffffff)))
                        .child(
                            kui_ui::div(ui).id_u64(close_pop_id).size(18.0).rounded(4.0).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, kui_ui::hsla(0.0, 0.0, 1.0, 0.72)))
                        )
                );
            if st.summary0.len > 0 {
                pop = pop.child(kui_ui::text_el(ui, str("• ", st.summary0)).text_size(11.0).line_height(15.5).text_color(kui_ui::hsla(0.0, 0.0, 1.0, 0.84)));
            }
            if st.summary1.len > 0 {
                pop = pop.child(kui_ui::text_el(ui, str("• ", st.summary1)).text_size(11.0).line_height(15.5).text_color(kui_ui::hsla(0.0, 0.0, 1.0, 0.84)));
            }
            track_box = track_box.child(pop);
        }
    }

    let body = kui_ui::div(ui).w_full().pb(10.0).pr(14.0).flex_row().items_start()
        .child(agents_col)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(top_ticks)
                .child(track_box)
        );

    let card = kui_ui::div(ui).w(card_w).rounded(10.0).bg(card_bg)
        .border_1().border_color(card_border).overflow_hidden().flex_col()
        .child(bar_header)
        .child(body);

    kui_ui::div(ui).w_full().flex_row().justify_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-lanes-st");
    let st0 = kui_ui::eid_index(st_base, 0);

    var al = AgentLanes { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            al.stripe_decision = r0.int_val;
            al.selected_task_idx = (r0.scroll_x as i64) - 1;
        }
    }

    populate_default_lanes(al);
    let el = render(ui, al);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = al.stripe_decision;
        r0.scroll_x = al.selected_task_idx + 1;
    }
    el
}
