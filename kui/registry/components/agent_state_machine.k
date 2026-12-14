// AgentStateMachine — Finite-state machine diagram of an autonomous agent with pulses and rolling counts.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_state_machine.rs.

namespace kui_agent_state_machine;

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

enum MachineStateKind {
    Normal,
    Waiting,
    Error,
    Final,
}

enum AgentStateMachineEvent {
    StateSelected,
    TransitionSelected,
    Transitioned,
    Approved,
}

enum MachineInspect {
    None,
    State,
    Transition,
}

struct MachineState {
    id: const u8[:] = "",
    label: const u8[:] = "",
    kind: MachineStateKind = MachineStateKind.Normal,
    description: const u8[:] = "",
    color_hex: u32 = 0x3b82f6,
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
    dwell_ms: i64 = 0,
    visits: i64 = 0,
    col: i64 = 0,
    row: i64 = 0,
}

struct MachineTransition {
    id: const u8[:] = "",
    from_idx: i64 = 0,
    to_idx: i64 = 0,
    label: const u8[:] = "",
    count: i64 = 0,
    detail: const u8[:] = "",
}

struct ActiveTxPulse {
    tx_idx: i64 = -1,
    started: f32 = -10.0,
    duration: f32 = 0.85,
}

struct TxGeometry {
    tx_idx: i64 = 0,
    pt_count: i64 = 0,
    xs: f32[8] = [0.0; 8],
    ys: f32[8] = [0.0; 8],
    dir_x: f32 = 1.0,
    dir_y: f32 = 0.0,
    pill_x: f32 = 0.0,
    pill_y: f32 = 0.0,
}

root struct AgentStateMachine {
    id_str: const u8[:] = "atlas-sm",
    agent_name: const u8[:] = "Atlas",
    agent_model: const u8[:] = "Claude Opus 5.5",
    states: MachineState[>..] = [],
    transitions: MachineTransition[>..] = [],
    current_idx: i64 = 2, // reading-results
    inspect_kind: MachineInspect = MachineInspect.None,
    inspect_idx: i64 = -1,
    active_pulse: ActiveTxPulse = ActiveTxPulse { .. },
    demo_step: i64 = 0,
    extra_fires: i64 = 0,
    toast_kind: i64 = 0, // 0=none, 1=approved, 2=rejected
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn state_badge_label(ui: const kui_ui::Ui&, kind: MachineStateKind, is_cur: bool) -> const u8[:] {
    match kind {
        Waiting => kui::tr(ui, "Needs approval", "等待批准"),
        Error => kui::tr(ui, "Error", "异常状态"),
        Final => if is_cur { kui::tr(ui, "Completed", "已完成") } else { kui::tr(ui, "Final state", "终止状态") },
        Normal => if is_cur { kui::tr(ui, "Current state", "当前状态") } else { kui::tr(ui, "Visited", "已访问") },
    }
}

fn tr_sm_state(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "planning" { return kui::tr(ui, "Planning", "任务规划"); }
    if id == "calling-tool" { return kui::tr(ui, "Calling tool", "调用工具"); }
    if id == "reading-results" { return kui::tr(ui, "Reading results", "读取结果"); }
    if id == "writing-answer" { return kui::tr(ui, "Writing answer", "撰写回答"); }
    if id == "recalling" { return kui::tr(ui, "Recalling memory", "检索记忆"); }
    if id == "waiting" { return kui::tr(ui, "Waiting for you", "等待确认"); }
    if id == "testing" { return kui::tr(ui, "Running tests", "执行测试"); }
    if id == "done" { return kui::tr(ui, "Done", "已完成"); }
    if id == "delegating" { return kui::tr(ui, "Delegating", "委派子智能体"); }
    if id == "fixing-error" { return kui::tr(ui, "Fixing error", "修复异常"); }
    fallback
}

fn format_dwell_ms(ms: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let secs = ms / 1000;
    if secs >= 60 {
        let m = secs / 60;
        let rem = secs % 60;
        out.append(str(m, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    } else if ms >= 1000 {
        let tenths = (ms % 1000) / 100;
        if secs < 10 && tenths > 0 {
            out.append(str(secs, ".", tenths, "s"));
        } else {
            out.append(str(secs, "s"));
        }
    } else {
        out.append(str(ms, "ms"));
    }
    out
}

fn populate_default_sm(sm: AgentStateMachine&) {
    sm.states.clear();
    sm.transitions.clear();

    // 10 states across 3 rows (indices 0..9)
    sm.states.push(MachineState {
        id: "planning", label: "Planning", kind: MachineStateKind.Normal,
        color_hex: 0x8b5cf6, tool0: "Linear", dwell_ms: 4200, visits: 2, col: 0, row: 0,
        description: "Decomposes the prompt into concrete tool queries, memory lookups, and verification steps.",
    });
    sm.states.push(MachineState {
        id: "calling-tool", label: "Calling tool", kind: MachineStateKind.Normal,
        color_hex: 0x0ea5e9, tool0: "GitHub", tool1: "Notion", dwell_ms: 6400, visits: 3, col: 1, row: 0,
        description: "Executes typed MCP and repository calls with automatic backoff on rate limits.",
    });
    sm.states.push(MachineState {
        id: "reading-results", label: "Reading results", kind: MachineStateKind.Normal,
        color_hex: 0x3b82f6, tool0: "GitHub", dwell_ms: 5100, visits: 3, col: 2, row: 0,
        description: "Parses structured tool payloads, diffs candidate edits, and checks citations.",
    });
    sm.states.push(MachineState {
        id: "writing-answer", label: "Writing answer", kind: MachineStateKind.Normal,
        color_hex: 0x6366f1, dwell_ms: 8900, visits: 1, col: 3, row: 0,
        description: "Synthesizes the final grounded response with inline diff summaries and next steps.",
    });
    sm.states.push(MachineState {
        id: "recalling", label: "Recalling memory", kind: MachineStateKind.Normal,
        color_hex: 0x06b6d4, tool0: "Notion", dwell_ms: 1800, visits: 1, col: 0, row: 1,
        description: "Retrieves workspace conventions, prior incident notes, and user preferences.",
    });
    sm.states.push(MachineState {
        id: "waiting", label: "Waiting for you", kind: MachineStateKind.Waiting,
        color_hex: 0xf59e0b, tool0: "Slack", dwell_ms: 0, visits: 0, col: 1, row: 1,
        description: "Pauses before destructive schema migrations or external pushes so a human can approve.",
    });
    sm.states.push(MachineState {
        id: "testing", label: "Running tests", kind: MachineStateKind.Normal,
        color_hex: 0x14b8a6, tool0: "GitHub", dwell_ms: 7800, visits: 2, col: 2, row: 1,
        description: "Runs unit, integration, and type-check suites against the candidate patch.",
    });
    sm.states.push(MachineState {
        id: "done", label: "Done", kind: MachineStateKind.Final,
        color_hex: 0x16a34a, dwell_ms: 0, visits: 0, col: 3, row: 1,
        description: "All checks passed and final answer delivered to the thread.",
    });
    sm.states.push(MachineState {
        id: "delegating", label: "Delegating", kind: MachineStateKind.Normal,
        color_hex: 0xa855f7, tool0: "Linear", tool1: "GitHub", dwell_ms: 5400, visits: 1, col: 1, row: 2,
        description: "Spawns a specialist sub-agent for isolated benchmark or migration verification.",
    });
    sm.states.push(MachineState {
        id: "fixing-error", label: "Fixing error", kind: MachineStateKind.Error,
        color_hex: 0xef4444, tool0: "GitHub", dwell_ms: 3200, visits: 1, col: 2, row: 2,
        description: "Inspects failing assertion tracebacks and patches edge-case regressions before re-testing.",
    });

    // 15 transitions (0..14)
    sm.transitions.push(MachineTransition { id: "t-plan-call", from_idx: 0, to_idx: 1, label: "invoke tool", count: 2, detail: "Moves from plan synthesis into external tool execution." });
    sm.transitions.push(MachineTransition { id: "t-plan-recall", from_idx: 0, to_idx: 4, label: "check memory", count: 1, detail: "Looks up prior workspace rules before issuing external queries." });
    sm.transitions.push(MachineTransition { id: "t-recall-call", from_idx: 4, to_idx: 1, label: "context loaded", count: 1, detail: "Applies recalled workspace constraints to tool parameters." });
    sm.transitions.push(MachineTransition { id: "t-recall-delegate", from_idx: 4, to_idx: 8, label: "parallelize", count: 1, detail: "Hands off isolated verification scope to a specialist sub-agent." });
    sm.transitions.push(MachineTransition { id: "t-call-retry", from_idx: 1, to_idx: 1, label: "timeout, retry", count: 1, detail: "Retries transient 429/504 tool response with exponential backoff." });
    sm.transitions.push(MachineTransition { id: "t-call-wait", from_idx: 1, to_idx: 5, label: "needs approval", count: 0, detail: "Production write detected; pauses for explicit human sign-off." });
    sm.transitions.push(MachineTransition { id: "t-call-read", from_idx: 1, to_idx: 2, label: "payload ready", count: 3, detail: "Streams structured tool output into the context window." });
    sm.transitions.push(MachineTransition { id: "t-read-write", from_idx: 2, to_idx: 3, label: "ready to reply", count: 1, detail: "Context is complete; begins drafting the grounded final answer." });
    sm.transitions.push(MachineTransition { id: "t-read-test", from_idx: 2, to_idx: 6, label: "verify patch", count: 1, detail: "Triggers automated test suite on candidate code changes." });
    sm.transitions.push(MachineTransition { id: "t-wait-test", from_idx: 5, to_idx: 6, label: "approved", count: 0, detail: "Operator approved gated action; proceeds into verification." });
    sm.transitions.push(MachineTransition { id: "t-delegate-test", from_idx: 8, to_idx: 6, label: "sub-agent done", count: 1, detail: "Specialist sub-agent returned patch; runs full test suite." });
    sm.transitions.push(MachineTransition { id: "t-test-fix", from_idx: 6, to_idx: 9, label: "assertion failed", count: 1, detail: "Edge-case test failed; enters targeted repair branch." });
    sm.transitions.push(MachineTransition { id: "t-fix-test", from_idx: 9, to_idx: 6, label: "re-run suite", count: 1, detail: "Applies fix and re-runs affected test targets." });
    sm.transitions.push(MachineTransition { id: "t-test-done", from_idx: 6, to_idx: 7, label: "all green", count: 0, detail: "Every suite passed with zero warnings; completes run." });
    sm.transitions.push(MachineTransition { id: "t-write-done", from_idx: 3, to_idx: 7, label: "delivered", count: 0, detail: "Final answer streamed and persisted to conversation." });

    let script: i64[10] = [8, 11, 12, 13, 1, 3, 10, 4, 5, 9];
    let steps_to_apply = min(sm.demo_step, 10);
    for s in 0..steps_to_apply {
        let tidx = script[s];
        sm.transitions[tidx].count += 1;
        let to_s = sm.transitions[tidx].to_idx;
        sm.states[to_s].visits += 1;
        sm.states[to_s].dwell_ms += 1200;
    }
    if sm.active_pulse.tx_idx >= 0 && sm.active_pulse.tx_idx < 15 && sm.extra_fires > 0 {
        sm.transitions[sm.active_pulse.tx_idx].count += 1;
    }
}

fn compute_tx_geom(
    tx_idx: i64,
    x0: f32, y0: f32, w0: f32, h0: f32,
    x1: f32, y1: f32, w1: f32, h1: f32,
) -> TxGeometry {
    var g = TxGeometry { tx_idx: tx_idx };

    // 1) Self-retry loop on top of card
    if abs(x0 - x1) < 1.0 && abs(y0 - y1) < 1.0 {
        let rx = x0 + w0 * 0.68;
        let lx = x0 + w0 * 0.32;
        let ty = max(8.0, y0 - 26.0);
        g.pt_count = 6;
        g.xs = [rx, rx, rx - 5.0, lx + 5.0, lx, lx, 0.0, 0.0];
        g.ys = [y0, ty + 5.0, ty, ty, ty + 5.0, y0 - 2.0, 0.0, 0.0];
        g.dir_x = 0.0;
        g.dir_y = 1.0;
        g.pill_x = (lx + rx) * 0.5;
        g.pill_y = ty;
        return g;
    }

    // 2) Same row forward arrow right
    if abs(y0 - y1) < 2.0 && x1 > x0 {
        let sy = y0 + h0 * 0.5;
        let sx = x0 + w0;
        let ex = x1 - 2.0;
        g.pt_count = 2;
        g.xs = [sx, ex, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        g.ys = [sy, sy, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        g.dir_x = 1.0;
        g.dir_y = 0.0;
        g.pill_x = (sx + ex) * 0.5;
        g.pill_y = sy;
        return g;
    }

    // 3) Downward vertical or elbow
    if y1 > y0 {
        let sy = y0 + h0;
        if abs(x0 - x1) < 2.0 {
            let lane_frac: f32 = if y0 > 80.0 { 0.36 } else { 0.52 };
            let sx = x0 + w0 * lane_frac;
            let ey = y1 - 2.0;
            g.pt_count = 2;
            g.xs = [sx, sx, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
            g.ys = [sy, ey, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
            g.dir_x = 0.0;
            g.dir_y = 1.0;
            g.pill_x = sx;
            g.pill_y = (sy + ey) * 0.5;
            return g;
        }
        let sx = x0 + w0 * 0.5;
        let ey = y1 + h1 * 0.5;
        if x1 > x0 {
            let ex = x1 - 2.0;
            g.pt_count = 4;
            g.xs = [sx, sx, sx + 6.0, ex, 0.0, 0.0, 0.0, 0.0];
            g.ys = [sy, ey - 6.0, ey, ey, 0.0, 0.0, 0.0, 0.0];
            g.dir_x = 1.0;
            g.dir_y = 0.0;
            g.pill_x = (sx + ex) * 0.5;
            g.pill_y = ey;
            return g;
        }
        let ex = x1 + w1 + 2.0;
        g.pt_count = 4;
        g.xs = [sx, sx, sx - 6.0, ex, 0.0, 0.0, 0.0, 0.0];
        g.ys = [sy, ey - 6.0, ey, ey, 0.0, 0.0, 0.0, 0.0];
        g.dir_x = -1.0;
        g.dir_y = 0.0;
        g.pill_x = (sx + ex) * 0.5;
        g.pill_y = ey;
        return g;
    }

    // 4) Upward return transition
    if abs(x0 - x1) < 2.0 {
        let sx = x0 + w0 * 0.68;
        let sy = y0;
        let ey = y1 + h1 + 2.0;
        g.pt_count = 2;
        g.xs = [sx, sx, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        g.ys = [sy, ey, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        g.dir_x = 0.0;
        g.dir_y = -1.0;
        g.pill_x = sx;
        g.pill_y = (sy + ey) * 0.5;
        return g;
    }
    let sx = x0 + w0;
    let sy = y0 + h0 * 0.5;
    let ex = x1 + w1 * 0.28;
    let ey = y1 + h1 + 2.0;
    g.pt_count = 4;
    g.xs = [sx, ex - 6.0, ex, ex, 0.0, 0.0, 0.0, 0.0];
    g.ys = [sy, sy, sy - 6.0, ey, 0.0, 0.0, 0.0, 0.0];
    g.dir_x = 0.0;
    g.dir_y = -1.0;
    g.pill_x = (sx + ex) * 0.5;
    g.pill_y = sy;
    g
}

fn paint_arrowhead(dl: kui_ui::DrawList&, tx: f32, ty: f32, dx: f32, dy: f32, sz: f32, col: kgpui::Hsla) {
    let len = max(0.001, sqrt(dx * dx + dy * dy));
    let ux = dx / len;
    let uy = dy / len;
    let nx = -uy;
    let ny = ux;
    let bx = tx - ux * sz * 1.25;
    let by = ty - uy * sz * 1.25;
    let w = sz * 0.78;
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(tx, ty));
    pb.line_to(kui_ui::point(bx + nx * w, by + ny * w));
    pb.line_to(kui_ui::point(bx - nx * w, by - ny * w));
    pb.close();
    pb.fill_into(dl, col);
}

fn sample_geom_point(g: const TxGeometry&, frac: f32) -> kgpui::Point {
    let n = g.pt_count;
    if n <= 1 { return kui_ui::point(g.xs[0], g.ys[0]); }
    var total: f32 = 0.0;
    var lens: f32[8] = [0.0; 8];
    for i in 0..(n - 1) {
        let dx = g.xs[i + 1] - g.xs[i];
        let dy = g.ys[i + 1] - g.ys[i];
        total += sqrt(dx * dx + dy * dy);
        lens[i + 1] = total;
    }
    let target = kui_ui::clamp01(frac) * max(0.001, total);
    for i in 0..(n - 1) {
        if target <= lens[i + 1] || i == n - 2 {
            let seg_len = max(0.001, lens[i + 1] - lens[i]);
            let u = kui_ui::clamp01((target - lens[i]) / seg_len);
            return kui_ui::point(
                g.xs[i] + (g.xs[i + 1] - g.xs[i]) * u,
                g.ys[i] + (g.ys[i + 1] - g.ys[i]) * u,
            );
        }
    }
    kui_ui::point(g.xs[n - 1], g.ys[n - 1])
}

fn render_state_mark(ui: kui_ui::Ui&, st: MachineState, is_cur: bool, p: kui::ProPalette) -> kui_ui::El {
    match st.kind {
        Final => {
            if is_cur || st.visits > 0 {
                kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green).flex_none()
            } else {
                kui_ui::div(ui).size(13.0).rounded(6.5).border_2().border_color(p.muted).flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::div(ui).size(5.0).rounded(2.5).bg(p.muted))
            }
        },
        Waiting => kui_ui::div(ui).size(10.0).rounded(5.0).bg(p.amber).flex_none(),
        Error => kui_ui::div(ui).size(10.0).rounded(5.0).bg(p.red).flex_none(),
        Normal => kui_ui::div(ui).size(9.0).rounded(4.5).bg(kui_ui::rgb(st.color_hex)).flex_none(),
    }
}

fn slide_f32(ui: kui_ui::Ui&, id: u64, target: f32, dur: f32) -> f32 {
    let r .= ui.state_of(id);
    if !r.initialized {
        r.initialized = true;
        r.primary_slide = kui_ui::slide_new(target);
        return target;
    }
    r.primary_slide.duration(target, dur, false);
    let v, _, _ = r.primary_slide.sample(kui_ui::now_secs());
    v
}

fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_btn_icon(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui::pro_icon(ui, icon, 12.0, fg_c).flex_none())
     .child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_icon_btn(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, sz: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(eid).size(sz).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, icon, max(12.0, sz * 0.54), p.muted))
}

fn render(ui: kui_ui::Ui&, sm: AgentStateMachine&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(sm.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let stage_card_w = clamp(ui.viewport_w - 40.0, 560.0, 940.0);
    let inner_w = max(500.0, stage_card_w - 40.0);

    if sm.empty || sm.states.len == 0 {
        return kui::pro_empty_state(
            ui,
            kui::ProIcon.GitBranch,
            kui::tr(ui, "No states defined", "未定义状态节点"),
            kui::tr(ui, "Provide states and transitions to inspect dwell times, retry loops, and live state changes.", "定义状态节点与迁移条件后，即可实时查看状态驻留耗时、重试环路与跳转脉冲。"),
        );
    }

    let sn = sm.states.len;
    let tn = sm.transitions.len;
    let cur_idx = max(0, min(sm.current_idx, sn - 1));
    let cur_st = sm.states[cur_idx];

    let step_btn_id = kui_ui::eid_index(base_eid, 1);
    if ui.was_clicked(step_btn_id) {
        if cur_idx == 7 {
            sm.demo_step = 0;
            sm.current_idx = 0;
            sm.active_pulse = ActiveTxPulse { tx_idx: 0, started: now_s, duration: 0.85 };
        } else {
            let script: i64[10] = [8, 11, 12, 13, 1, 3, 10, 4, 5, 9];
            var fired: i64 = -1;
            for k in 0..10 {
                let cand = script[(sm.demo_step + k) % 10];
                if sm.transitions[cand].from_idx == cur_idx {
                    fired = cand;
                    break;
                }
            }
            if fired < 0 {
                for ti in 0..tn {
                    if sm.transitions[ti].from_idx == cur_idx {
                        fired = ti;
                        break;
                    }
                }
            }
            if fired >= 0 {
                sm.demo_step += 1;
                sm.current_idx = sm.transitions[fired].to_idx;
                sm.active_pulse = ActiveTxPulse { tx_idx: fired, started: now_s, duration: 0.85 };
            }
        }
        populate_default_sm(sm);
    }

    var total_tx: i64 = 0;
    for ti in 0..tn { total_tx += sm.transitions[ti].count; }
    let cur_lbl = tr_sm_state(ui, cur_st.id, cur_st.label);
    let hdr_bg = match cur_st.kind {
        Waiting => p.amber_soft,
        Final => p.green_soft,
        Error => p.red_soft,
        Normal => p.accent_soft,
    };
    let hdr_fg = match cur_st.kind {
        Waiting => p.amber_ink,
        Final => p.green_ink,
        Error => p.red_ink,
        Normal => p.blue,
    };
    let hdr_prefix: const u8[:] = match cur_st.kind {
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Final => kui::tr(ui, "Finished", "已完成"),
        Error => kui::tr(ui, "Error", "异常"),
        Normal => kui::tr(ui, "Running", "运行中"),
    };

    let header = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui::pro_agent_avatar(ui, "claude", 24.0))
                .child(kui_ui::text_el(ui, sm.agent_name).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 12.0, p.ink))
                        .child(kui_ui::text_el(ui, sm.agent_model).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, str(total_tx, " ", kui::tr(ui, "transitions", "次迁移"))).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(22.0).px_pad(8.0).rounded(5.0).bg(hdr_bg).flex_none()
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(hdr_fg).flex_none())
                        .child(kui_ui::text_el(ui, str(hdr_prefix, " · ", cur_lbl)).text_size(11.5).font_medium().text_color(hdr_fg).whitespace_nowrap())
                )
                .child(u64_btn_icon(ui, step_btn_id, kui::ProIcon.Play, kui::tr(ui, "Step", "推进"), false))
        );

    let start_lead: f32 = if inner_w < 580.0 { 22.0 } else { 30.0 };
    let usable_w = max(440.0, inner_w - start_lead - 6.0);
    let min_gap: f32 = if inner_w < 580.0 { 16.0 } else { 28.0 };
    let card_w = clamp((usable_w - min_gap * 3.0) / 4.0, 96.0, 162.0);
    let col_gap = clamp((usable_w - card_w * 4.0) / 3.0, 14.0, 44.0);
    let card_h: f32 = 56.0;
    let top_loop_room: f32 = 38.0;
    let row_pitch: f32 = 94.0;
    let stage_h = top_loop_room + 2.0 * row_pitch + card_h + 18.0;

    var rx: f32[12] = [0.0; 12];
    var ry: f32[12] = [0.0; 12];
    for si in 0..sn {
        let cf: f32 = sm.states[si].col;
        let rf: f32 = sm.states[si].row;
        rx[si] = start_lead + cf * (card_w + col_gap);
        ry[si] = top_loop_room + rf * row_pitch;
    }

    var hov_st: i64 = -1;
    var hov_tx: i64 = -1;
    for si in 0..sn {
        if ui.is_hovered(kui_ui::eid_index(base_eid, 50 + si)) { hov_st = si; }
    }
    for ti in 0..tn {
        if ui.is_hovered(kui_ui::eid_index(base_eid, 100 + ti)) { hov_tx = ti; }
    }
    if hov_st < 0 && hov_tx < 0 {
        if sm.inspect_kind == MachineInspect.State { hov_st = sm.inspect_idx; }
        if sm.inspect_kind == MachineInspect.Transition { hov_tx = sm.inspect_idx; }
    }

    var dl = kui_ui::DrawList { .. };
    let sy0 = ry[0] + card_h * 0.5;
    let sx0 = max(6.0, rx[0] - 20.0);
    var spb = kui_ui::PathBuilder { .. };
    spb.add_circle(sx0, sy0, 4.2, 14);
    spb.fill_into(dl, p.ink.with_alpha(0.75));
    spb.reset();
    spb.move_to(kui_ui::point(sx0 + 4.2, sy0));
    spb.line_to(kui_ui::point(rx[0] - 2.0, sy0));
    spb.stroke_into(dl, 1.5, p.ink.with_alpha(0.55), true);
    paint_arrowhead(dl, rx[0] - 2.0, sy0, 1.0, 0.0, 5.0, p.ink.with_alpha(0.70));

    let pulse_phase = fract(now_s * 0.95);
    let active_tx = if sm.active_pulse.tx_idx >= 0 && sm.active_pulse.tx_idx < tn { sm.active_pulse.tx_idx } else { 6 };

    var pill_xs: f32[16] = [0.0; 16];
    var pill_ys: f32[16] = [0.0; 16];
    var tx_vis: f32[16] = [1.0; 16];

    for ti in 0..tn {
        let tx = sm.transitions[ti];
        let g = compute_tx_geom(ti, rx[tx.from_idx], ry[tx.from_idx], card_w, card_h, rx[tx.to_idx], ry[tx.to_idx], card_w, card_h);
        pill_xs[ti] = g.pill_x;
        pill_ys[ti] = g.pill_y;

        let incident = if hov_tx >= 0 {
            hov_tx == ti
        } else if hov_st >= 0 {
            tx.from_idx == hov_st || tx.to_idx == hov_st
        } else {
            true
        };
        let spot = (hov_tx >= 0 || hov_st >= 0) && incident;
        let vis: f32 = if incident { 1.0 } else { 0.24 };
        tx_vis[ti] = vis;

        let is_pulsing = ti == active_tx;
        let rest_col = if tx.count > 0 {
            p.ink.with_alpha((if p.dark { 0.42 } else { 0.34 }) * vis)
        } else {
            p.line_strong.with_alpha(0.85 * vis)
        };
        let edge_col = if is_pulsing || spot { p.blue.with_alpha(0.88) } else { rest_col };
        let sw: f32 = if is_pulsing || spot { 1.85 } else { 1.4 };

        var pb = kui_ui::PathBuilder { .. };
        for k in 0..g.pt_count {
            let pt = kui_ui::point(g.xs[k], g.ys[k]);
            if k == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, sw, edge_col, true);
        paint_arrowhead(dl, g.xs[g.pt_count - 1], g.ys[g.pt_count - 1], g.dir_x, g.dir_y, 4.8, edge_col);

        if is_pulsing {
            let hp = sample_geom_point(g, kui::pro_ease(pulse_phase));
            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(hp.x, hp.y, 3.2, 12);
            dot.fill_into(dl, p.blue);
        }
    }

    var stage = kui_ui::div(ui).w(inner_w).h(stage_h).relative()
        .child(kui_ui::canvas_el(ui, inner_w, stage_h, dl.vertices).absolute().top(0.0).left(0.0));

    let live_extra_ms: i64 = ((now_s * 1000.0) as i64) % 9000;
    for si in 0..sn {
        let st = sm.states[si];
        let is_cur = si == cur_idx;
        let card_id = kui_ui::eid_index(base_eid, 50 + si);
        if ui.was_clicked(card_id) {
            sm.inspect_kind = MachineInspect.State;
            sm.inspect_idx = si;
        }
        var incident = true;
        if hov_tx >= 0 {
            incident = sm.transitions[hov_tx].from_idx == si || sm.transitions[hov_tx].to_idx == si;
        } else if hov_st >= 0 {
            incident = hov_st == si;
            if !incident {
                for ti in 0..tn {
                    let t = sm.transitions[ti];
                    if (t.from_idx == hov_st && t.to_idx == si) || (t.to_idx == hov_st && t.from_idx == si) {
                        incident = true;
                        break;
                    }
                }
            }
        }
        let st_op = slide_f32(ui, kui_ui::eid_index(base_eid, 160 + si), if incident { 1.0 } else { 0.34 }, 0.22);

        let disp_lbl = tr_sm_state(ui, st.id, st.label);
        let tot_ms = if is_cur && st.kind != MachineStateKind.Final { st.dwell_ms + live_extra_ms } else { st.dwell_ms };
        let meta_txt = if st.visits == 0 && !is_cur {
            str(kui::tr(ui, "Not reached", "未到达"))
        } else {
            str(format_dwell_ms(tot_ms), " · ", max(1, st.visits), "×")
        };

        let card_bg = if st.kind == MachineStateKind.Waiting && is_cur {
            p.amber_soft
        } else if st.kind == MachineStateKind.Final && is_cur {
            p.green_soft
        } else if is_cur {
            if p.dark { kui_ui::rgb(0x1b2434) } else { kui_ui::rgb(0xf2f7ff) }
        } else {
            p.card
        };
        let card_bdr = if st.kind == MachineStateKind.Waiting {
            if is_cur { p.amber } else { p.amber.with_alpha(0.55) }
        } else if st.kind == MachineStateKind.Final && is_cur {
            p.green
        } else if is_cur {
            p.blue
        } else {
            p.line_strong.with_alpha(0.85)
        };

        var bottom_row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(4.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0)
                    .child(kui_ui::text_el(ui, meta_txt).text_size(10.5).text_color(if st.visits == 0 && !is_cur { p.faint } else { p.muted }).whitespace_nowrap())
            );
        if card_w >= 112.0 && st.tool0.len > 0 {
            var tstrip = kui_ui::div(ui).flex_none().flex_row().items_center()
                .child(kui::pro_app_tile(ui, st.tool0, 14.0));
            if st.tool1.len > 0 {
                tstrip = tstrip.child(kui_ui::div(ui).ml(-4.0).child(kui::pro_app_tile(ui, st.tool1, 14.0)));
            }
            bottom_row = bottom_row.child(tstrip);
        }

        let card = kui_ui::div(ui).id_u64(card_id).absolute().left(rx[si]).top(ry[si]).w(card_w).h(card_h)
            .px_pad(9.0).py_pad(7.0).rounded(9.0).bg(card_bg).hover_bg(kui::pro_mix_color(card_bg, p.hover, 0.70))
            .border_1().border_color(card_bdr).opacity(st_op).cursor_pointer()
            .flex_col().justify_between()
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0).min_w(0.0)
                    .child(render_state_mark(ui, st, is_cur, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0)
                            .child(kui_ui::text_el(ui, disp_lbl).text_size(11.5).font_medium().text_color(p.strong))
                    )
            )
            .child(bottom_row);
        stage = stage.child(card);
    }

    let pill_bg = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) };
    for ti in 0..tn {
        let tx = sm.transitions[ti];
        let pid = kui_ui::eid_index(base_eid, 100 + ti);
        if ui.was_clicked(pid) {
            sm.inspect_kind = MachineInspect.Transition;
            sm.inspect_idx = ti;
        }
        let is_sel = sm.inspect_kind == MachineInspect.Transition && sm.inspect_idx == ti;
        let pill = kui_ui::div(ui).id_u64(pid).absolute()
            .left(pill_xs[ti] - 13.0).top(pill_ys[ti] - 9.5)
            .h(19.0).px_pad(5.5).rounded(9.5).bg(pill_bg).hover_bg(p.chip_hover)
            .border_1().border_color(if is_sel { p.blue } else { p.line_strong })
            .opacity(tx_vis[ti]).cursor_pointer().flex_row().items_center().justify_center()
            .child(
                kui_ui::text_el(ui, str(tx.count, "×"))
                    .text_size(10.0).font_medium().text_color(if tx.count > 0 { p.ink } else { p.faint }).whitespace_nowrap()
            );
        stage = stage.child(pill);
    }

    var root_card = kui_ui::div(ui).w(stage_card_w).p(18.0).rounded(14.0)
        .bg(p.card).border_1().border_color(p.line).relative().overflow_hidden()
        .flex_col().gap(10.0)
        .child(header)
        .child(stage);

    if sm.inspect_kind == MachineInspect.State && sm.inspect_idx >= 0 && sm.inspect_idx < sn {
        let si = sm.inspect_idx;
        let st = sm.states[si];
        let is_cur = si == cur_idx;
        let disp_lbl = tr_sm_state(ui, st.id, st.label);
        let tot_ms = if is_cur && st.kind != MachineStateKind.Final { st.dwell_ms + live_extra_ms } else { st.dwell_ms };
        let close_id = kui_ui::eid_index(base_eid, 300);
        let scrim_id = kui_ui::eid_index(base_eid, 301);
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            sm.inspect_kind = MachineInspect.None;
            sm.inspect_idx = -1;
        }

        let b_bg = if st.kind == MachineStateKind.Waiting { p.amber_soft } else if is_cur { p.accent_soft } else { p.chip };
        let b_fg = if st.kind == MachineStateKind.Waiting { p.amber_ink } else if is_cur { p.blue } else { p.muted };

        var dlg = kui_ui::div(ui).w(344.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
            .p(12.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                    .child(render_state_mark(ui, st, is_cur, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0)
                            .child(kui_ui::text_el(ui, disp_lbl).text_size(14.0).font_medium().text_color(p.strong))
                    )
                    .child(
                        kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(4.0).bg(b_bg).flex_none().flex_row().items_center()
                            .child(kui_ui::text_el(ui, state_badge_label(ui, st.kind, is_cur)).text_size(10.5).font_medium().text_color(b_fg).whitespace_nowrap())
                    )
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 24.0))
            )
            .child(kui_ui::text_el(ui, st.description).text_size(12.0).line_height(17.0).text_color(p.text))
            .child(
                kui_ui::div(ui).w_full().py_pad(8.0).border_t_1().border_color(p.line).flex_row().items_center().gap(12.0)
                    .child(
                        kui_ui::div(ui).flex_1().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Dwell time", "驻留耗时")).text_size(11.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, format_dwell_ms(tot_ms)).text_size(13.0).font_medium().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Entries", "进入次数")).text_size(11.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, str(st.visits, "×")).text_size(13.0).font_medium().text_color(p.ink))
                    )
            );

        var exits = kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_col().gap(5.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Exit transitions & reasons", "退出条件与跳转次数")).text_size(11.0).font_medium().text_color(p.muted));
        var has_exits = false;
        for ti in 0..tn {
            let ex = sm.transitions[ti];
            if ex.from_idx != si { continue; }
            has_exits = true;
            let ex_id = kui_ui::eid_index(base_eid, 320 + ti);
            if ui.was_clicked(ex_id) {
                sm.inspect_kind = MachineInspect.None;
                sm.current_idx = ex.to_idx;
                sm.active_pulse = ActiveTxPulse { tx_idx: ti, started: now_s, duration: 0.85 };
                sm.extra_fires += 1;
            }
            let to_lbl = tr_sm_state(ui, sm.states[ex.to_idx].id, sm.states[ex.to_idx].label);
            exits = exits.child(
                kui_ui::div(ui).id_u64(ex_id).w_full().h(28.0).px_pad(8.0).rounded(6.0)
                    .bg(p.subtle).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, ex.label).text_size(11.5).font_medium().text_color(p.ink))
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.0, p.muted).flex_none())
                    .child(kui_ui::text_el(ui, to_lbl).text_size(11.5).text_color(p.text))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui_ui::text_el(ui, str(ex.count, "×")).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
            );
        }
        if has_exits { dlg = dlg.child(exits); }

        if st.kind == MachineStateKind.Waiting {
            let rej_id = kui_ui::eid_index(base_eid, 302);
            let app_id = kui_ui::eid_index(base_eid, 303);
            if ui.was_clicked(rej_id) {
                sm.current_idx = 0;
                sm.inspect_kind = MachineInspect.None;
                sm.toast_kind = 2;
                sm.toast_started = now_s;
            }
            if ui.was_clicked(app_id) {
                sm.current_idx = 6;
                sm.active_pulse = ActiveTxPulse { tx_idx: 9, started: now_s, duration: 0.85 };
                sm.extra_fires += 1;
                sm.inspect_kind = MachineInspect.None;
                sm.toast_kind = 1;
                sm.toast_started = now_s;
            }
            dlg = dlg.child(
                kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(6.0)
                    .child(u64_btn(ui, rej_id, kui::tr(ui, "Reject", "拒绝"), false))
                    .child(u64_btn_icon(ui, app_id, kui::ProIcon.Check, kui::tr(ui, "Approve", "批准继续"), true))
            );
        }

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_card = root_card.child(scrim);
    } else if sm.inspect_kind == MachineInspect.Transition && sm.inspect_idx >= 0 && sm.inspect_idx < tn {
        let ti = sm.inspect_idx;
        let tx = sm.transitions[ti];
        let close_id = kui_ui::eid_index(base_eid, 310);
        let scrim_id = kui_ui::eid_index(base_eid, 311);
        let fire_id = kui_ui::eid_index(base_eid, 312);
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            sm.inspect_kind = MachineInspect.None;
            sm.inspect_idx = -1;
        }
        if ui.was_clicked(fire_id) {
            sm.inspect_kind = MachineInspect.None;
            sm.current_idx = tx.to_idx;
            sm.active_pulse = ActiveTxPulse { tx_idx: ti, started: now_s, duration: 0.85 };
            sm.extra_fires += 1;
        }
        let from_lbl = tr_sm_state(ui, sm.states[tx.from_idx].id, sm.states[tx.from_idx].label);
        let to_lbl = tr_sm_state(ui, sm.states[tx.to_idx].id, sm.states[tx.to_idx].label);

        let dlg = kui_ui::div(ui).w(320.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
            .p(12.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, tx.label).text_size(13.5).font_medium().text_color(p.strong))
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 24.0))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, from_lbl).text_size(12.0).text_color(p.text))
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.0, p.muted).flex_none())
                    .child(kui_ui::text_el(ui, to_lbl).text_size(12.0).text_color(p.text))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui_ui::text_el(ui, str(tx.count, "× ", kui::tr(ui, "taken", "次触发"))).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, tx.detail).text_size(12.0).line_height(17.0).text_color(p.muted))
            .child(
                kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().justify_end()
                    .child(u64_btn_icon(ui, fire_id, kui::ProIcon.Play, kui::tr(ui, "Traverse now", "立即触发迁移"), true))
            );

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_card = root_card.child(scrim);
    }

    let toast_age = now_s - sm.toast_started;
    if sm.toast_kind > 0 && toast_age >= 0.0 && toast_age < 2.6 {
        let tmsg: const u8[:] = if sm.toast_kind == 1 {
            kui::tr(ui, "Approved — resuming state machine", "已批准，状态机继续运行")
        } else {
            kui::tr(ui, "Rejected — returned to Planning", "已拒绝，已回退至规划状态")
        };
        root_card = root_card.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    root_card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-sm-st");
    let st0 = kui_ui::eid_index(st_base, 0);
    let st1 = kui_ui::eid_index(st_base, 1);

    var sm = AgentStateMachine { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            sm.current_idx = r0.int_val;
            sm.demo_step = r0.scroll_x as i64;
            let ik = r0.scroll_y as i64;
            sm.inspect_kind = if ik == 1 { MachineInspect.State } else if ik == 2 { MachineInspect.Transition } else { MachineInspect.None };
        }
    }
    {
        let r1 .= ui.state_of(st1);
        if r1.initialized {
            sm.inspect_idx = r1.int_val;
            sm.active_pulse.tx_idx = (r1.scroll_x as i64) - 1;
            sm.toast_kind = r1.scroll_y as i64;
            sm.toast_started = r1.float_val;
            sm.extra_fires = r1.float_val2 as i64;
        } else {
            sm.active_pulse.tx_idx = 6;
        }
    }

    populate_default_sm(sm);
    let el = render(ui, sm);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = sm.current_idx;
        r0.scroll_x = sm.demo_step;
        r0.scroll_y = match sm.inspect_kind {
            State => 1,
            Transition => 2,
            None => 0,
        };
    }
    {
        let r1 .= ui.state_of(st1);
        r1.initialized = true;
        r1.int_val = sm.inspect_idx;
        r1.scroll_x = sm.active_pulse.tx_idx + 1;
        r1.scroll_y = sm.toast_kind;
        r1.float_val = sm.toast_started;
        r1.float_val2 = sm.extra_fires;
    }
    el
}
