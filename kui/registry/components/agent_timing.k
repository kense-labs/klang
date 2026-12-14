namespace kui_agent_timing;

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
// AgentTiming — Digital-logic inspired multi-agent timing diagram with
// continuous step waveforms (Idle/Thinking/Waiting/Tool), vertical dashed
// hand-offs, live "now" sweep, and click-to-inspect popovers.
// 1:1 port of upstream `registry/src/components/agent_timing.rs`.
// ---------------------------------------------------------------------------

let TIMING_ROW_H: f32 = 54.0;
let TIMING_BASELINE_Y: f32 = 44.0;
let TIMING_LVL_THINKING: f32 = 14.0;
let TIMING_LVL_WAITING: f32 = 22.0;
let TIMING_LVL_TOOL: f32 = 31.0;

enum TimingParticipantKind {
    Person,
    Agent,
}

struct TimingParticipant {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    kind: TimingParticipantKind = TimingParticipantKind.Agent,
}

enum TimingState {
    Thinking,
    Tool,
    Waiting,
}

struct TimingSegment {
    id: const u8[:] = "",
    row_idx: i64 = 0,
    start_s: f32 = 0.0,
    end_s: f32 = 0.0,
    ongoing: bool = false,
    state: TimingState = TimingState.Thinking,
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    detail: const u8[:] = "",
}

struct TimingHandoff {
    id: const u8[:] = "",
    from_row: i64 = 0,
    to_row: i64 = 0,
    at_s: f32 = 0.0,
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
}

enum TimingInspection {
    None,
    Segment,
    Handoff,
}

enum AgentTimingEvent {
    SegmentSelected,
    HandoffSelected,
    Replayed,
}

struct AgentTiming {
    id: const u8[:] = "agent-timing",
    title: const u8[:] = "Fix the cart total",
    title_zh: const u8[:] = "修复购物车总价计算",
    duration_secs: f32 = 40.0,
    base_now_secs: f32 = 35.6,
    participants: TimingParticipant[..8] = [],
    segments: TimingSegment[..16] = [],
    handoffs: TimingHandoff[..8] = [],
    inspected: TimingInspection = TimingInspection.None,
    inspected_idx: i64 = -1,
}

fn populate_default_timing(t: AgentTiming&) {
    t.id = "agent-timing";
    t.title = "Fix the cart total";
    t.title_zh = "修复购物车总价计算";
    t.duration_secs = 40.0;
    t.base_now_secs = 35.6;
    t.participants.clear();
    t.participants.push(TimingParticipant { id: "you", name: "You", name_zh: "您", kind: TimingParticipantKind.Person });
    t.participants.push(TimingParticipant { id: "lead", name: "Lead", name_zh: "主控", kind: TimingParticipantKind.Agent });
    t.participants.push(TimingParticipant { id: "coder", name: "Coder", name_zh: "编码", kind: TimingParticipantKind.Agent });
    t.participants.push(TimingParticipant { id: "tester", name: "Tester", name_zh: "测试", kind: TimingParticipantKind.Agent });
    t.participants.push(TimingParticipant { id: "reviewer", name: "Reviewer", name_zh: "审查", kind: TimingParticipantKind.Agent });
    t.participants.push(TimingParticipant { id: "docs", name: "Docs", name_zh: "文档", kind: TimingParticipantKind.Agent });

    t.segments.clear();
    t.segments.push(TimingSegment { id: "s0", row_idx: 0, start_s: 0.2, end_s: 2.0, ongoing: false, state: TimingState.Thinking, label: "Prompt: negative cart total", label_zh: "提问：负数购物车总额缺陷", detail: "Stacked percentage coupons can push subtotal below $0.00" });
    t.segments.push(TimingSegment { id: "s1", row_idx: 1, start_s: 2.0, end_s: 3.8, ongoing: false, state: TimingState.Thinking, label: "Plan reproduction & patch", label_zh: "规划复现与修补方案", detail: "Route coupon rounding audit to Coder & Vitest suite to Tester" });
    t.segments.push(TimingSegment { id: "s2", row_idx: 1, start_s: 3.8, end_s: 10.0, ongoing: false, state: TimingState.Tool, label: "search_code", label_zh: "search_code", detail: "rg \"applyCoupon\" packages/checkout/src" });
    t.segments.push(TimingSegment { id: "s3", row_idx: 2, start_s: 10.0, end_s: 12.2, ongoing: false, state: TimingState.Thinking, label: "Inspect coupon rounding", label_zh: "排查优惠券舍入逻辑", detail: "cart.ts:142 subtracts flat coupon after percentage floor" });
    t.segments.push(TimingSegment { id: "s4", row_idx: 2, start_s: 12.2, end_s: 18.6, ongoing: false, state: TimingState.Tool, label: "edit_file", label_zh: "edit_file", detail: "Clamp subtotal with Math.max(0, rawCents) in cart.ts" });
    t.segments.push(TimingSegment { id: "s5", row_idx: 3, start_s: 18.6, end_s: 22.6, ongoing: false, state: TimingState.Tool, label: "vitest", label_zh: "vitest", detail: "1 failing edge case on stacked 20% + $15 promo" });
    t.segments.push(TimingSegment { id: "s6", row_idx: 2, start_s: 22.6, end_s: 28.6, ongoing: false, state: TimingState.Tool, label: "apply_patch", label_zh: "apply_patch", detail: "Reorder discount pipeline & add 2 regression specs" });
    t.segments.push(TimingSegment { id: "s7", row_idx: 1, start_s: 28.6, end_s: 29.4, ongoing: false, state: TimingState.Thinking, label: "Summarize diff", label_zh: "汇总变更差异", detail: "2 files changed, +24 -6, all unit tests passing" });
    t.segments.push(TimingSegment { id: "s8", row_idx: 1, start_s: 29.4, end_s: 35.6, ongoing: true, state: TimingState.Waiting, label: "Approve hotfix PR #419", label_zh: "请批准热修复 PR #419", detail: "Waiting on your confirmation before merging to main" });
    t.segments.push(TimingSegment { id: "s9", row_idx: 3, start_s: 27.6, end_s: 35.6, ongoing: true, state: TimingState.Tool, label: "playwright", label_zh: "playwright", detail: "Running end-to-end checkout flow across 3 viewports" });
    t.segments.push(TimingSegment { id: "s10", row_idx: 4, start_s: 28.6, end_s: 30.4, ongoing: false, state: TimingState.Thinking, label: "Audit negative floor", label_zh: "审计下界保护", detail: "Verifying tax calculation when subtotal == 0" });
    t.segments.push(TimingSegment { id: "s11", row_idx: 4, start_s: 30.4, end_s: 35.6, ongoing: true, state: TimingState.Tool, label: "gh_diff", label_zh: "gh_diff", detail: "Checking PR #419 against billing invariants" });
    t.segments.push(TimingSegment { id: "s12", row_idx: 5, start_s: 31.0, end_s: 35.6, ongoing: true, state: TimingState.Thinking, label: "Draft changelog", label_zh: "起草变更日志", detail: "Prepare v2.14.3 release note entry" });

    t.handoffs.clear();
    t.handoffs.push(TimingHandoff { id: "h0", from_row: 0, to_row: 1, at_s: 2.0, label: "Fix negative cart total bug", label_zh: "修复购物车金额为负的缺陷" });
    t.handoffs.push(TimingHandoff { id: "h1", from_row: 1, to_row: 2, at_s: 10.0, label: "Clamp subtotal floor in cart.ts", label_zh: "在 cart.ts 中限制小计下界" });
    t.handoffs.push(TimingHandoff { id: "h2", from_row: 2, to_row: 3, at_s: 18.6, label: "Run unit tests on cart.ts", label_zh: "对 cart.ts 运行单元测试" });
    t.handoffs.push(TimingHandoff { id: "h3", from_row: 3, to_row: 2, at_s: 22.6, label: "1 failure on stacked coupons", label_zh: "叠加优惠券场景 1 项用例失败" });
    t.handoffs.push(TimingHandoff { id: "h4", from_row: 2, to_row: 4, at_s: 28.6, label: "Review updated guard logic", label_zh: "审查更新后的守卫逻辑" });
    t.handoffs.push(TimingHandoff { id: "h5", from_row: 1, to_row: 0, at_s: 29.4, label: "Approve merge for PR #419?", label_zh: "确认合并 PR #419？" });
}

fn state_level(st: TimingState) -> f32 {
    match st {
        Thinking => TIMING_LVL_THINKING,
        Waiting => TIMING_LVL_WAITING,
        Tool => TIMING_LVL_TOOL,
    }
}

fn state_color(st: TimingState, p: kui::ProPalette) -> kgpui::Hsla {
    match st {
        Thinking => p.blue,
        Tool => p.teal,
        Waiting => p.amber,
    }
}

fn state_label(ui: kui_ui::Ui&, st: TimingState) -> const u8[:] {
    match st {
        Thinking => kui::tr(ui, "Thinking", "思考中"),
        Tool => kui::tr(ui, "Tool call", "工具调用"),
        Waiting => kui::tr(ui, "Waiting on you", "等待您确认"),
    }
}

fn format_sec_mmss(s: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if s < 0.0 { 0.0 } else { s };
    let sec_i: i64 = clamped as i64;
    let m = sec_i / 60;
    let rem = sec_i % 60;
    if rem < 10 {
        out.append(str(m, ":0", rem));
    } else {
        out.append(str(m, ":", rem));
    }
    out
}

fn format_sec_dec(s: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if s < 0.0 { 0.0 } else { s };
    let tenths: i64 = (clamped * 10.0) as i64;
    out.append(str(tenths / 10, ".", tenths % 10, "s"));
    out
}

fn draw_dashed_line(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, dash: f32, gap: f32, width: f32, col: kgpui::Hsla) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let dist = sqrt(dx * dx + dy * dy);
    if dist < 0.5 { return; }
    let step = dash + gap;
    var d: f32 = 0.0;
    while d < dist {
        let d2 = if d + dash > dist { dist } else { d + dash };
        let t0 = d / dist;
        let t1 = d2 / dist;
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(x0 + dx * t0, y0 + dy * t0));
        pb.line_to(kui_ui::point(x0 + dx * t1, y0 + dy * t1));
        pb.stroke_into(dl, width, col, false);
        d = d + step;
    }
}

fn render(ui: kui_ui::Ui&, tm: AgentTiming&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State:
    // sid1: int_val = inspected_kind (0=none, 1=seg, 2=handoff) | (inspected_idx << 2)
    // sid2: float_val = replay_started_at
    let sid1 = kui_ui::eid_hash(str(tm.id, "_insp"));
    let sid2 = kui_ui::eid_hash(str(tm.id, "_clk"));

    var insp_kind: i64 = 0;
    var insp_idx: i64 = 0;
    var replay_t0: f32 = now - 10.0;

    {
        let r .= ui.state_of(sid1);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        insp_kind = r.int_val & 3;
        insp_idx = (r.int_val >> 2) & 31;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.float_val = now - 10.0;
        }
        replay_t0 = r2.float_val;
    }

    let eid_replay = kui_ui::eid_hash(str(tm.id, "_replay"));
    let eid_close_pop = kui_ui::eid_hash(str(tm.id, "_close_pop"));

    var state_changed = false;
    if ui.was_clicked(eid_replay) {
        replay_t0 = now;
        insp_kind = 0;
        state_changed = true;
    }
    if ui.was_clicked(eid_close_pop) {
        insp_kind = 0;
        state_changed = true;
    }

    // Check segment & handoff clicks
    var si: i64 = 0;
    while si < tm.segments.len {
        let seg_eid = kui_ui::eid_hash(str(tm.id, "_seg_", si));
        if ui.was_clicked(seg_eid) {
            if insp_kind == 1 && insp_idx == si {
                insp_kind = 0;
            } else {
                insp_kind = 1;
                insp_idx = si;
            }
            state_changed = true;
        }
        si = si + 1;
    }
    var hi: i64 = 0;
    while hi < tm.handoffs.len {
        let ho_eid = kui_ui::eid_hash(str(tm.id, "_ho_", hi));
        if ui.was_clicked(ho_eid) {
            if insp_kind == 2 && insp_idx == hi {
                insp_kind = 0;
            } else {
                insp_kind = 2;
                insp_idx = hi;
            }
            state_changed = true;
        }
        hi = hi + 1;
    }

    if state_changed {
        {
            let r .= ui.state_of(sid1);
            r.int_val = (insp_kind & 3) | ((insp_idx & 31) << 2);
        }
        {
            let r2 .= ui.state_of(sid2);
            r2.float_val = replay_t0;
        }
    }

    tm.inspected = match insp_kind {
        1 => TimingInspection.Segment,
        2 => TimingInspection.Handoff,
        _ => TimingInspection.None,
    };
    tm.inspected_idx = insp_idx;

    // Replay sweep progress (4.2s smooth sweep up to base_now_secs, then gentle live pulse)
    let sweep_raw = (now - replay_t0) / 4.2;
    let sweep_t = if sweep_raw < 0.0 { 0.0 } else if sweep_raw > 1.0 { 1.0 } else { kui::pro_ease(sweep_raw) };
    let live_now_s = tm.base_now_secs * sweep_t;
    let pulse = 0.5 + 0.5 * sin(now * 3.6);

    // Canvas geometry
    let chart_w: f32 = 560.0;
    let n_rows_f: f32 = tm.participants.len;
    let chart_h: f32 = n_rows_f * TIMING_ROW_H;
    let pad_l: f32 = 12.0;
    let pad_r: f32 = 14.0;
    let usable_w = chart_w - pad_l - pad_r;
    let now_x = pad_l + (live_now_s / tm.duration_secs) * usable_w;

    // Build waveform + handoff canvas DrawList
    var dl = kui_ui::DrawList { .. };

    // 1. Vertical time grid lines every 10s (0, 10, 20, 30, 40)
    var tk: i64 = 0;
    while tk <= 4 {
        let tkf: f32 = tk;
        let gx = pad_l + (tkf / 4.0) * usable_w;
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kui_ui::point(gx, 0.0));
        gl.line_to(kui_ui::point(gx, chart_h));
        gl.stroke_into(dl, 1.0, p.line.with_alpha(0.55), false);
        tk = tk + 1;
    }

    // 2. Row horizontal separators & idle baselines + continuous rounded step waveforms
    var ri: i64 = 0;
    while ri < tm.participants.len {
        let rif: f32 = ri;
        let row_top = rif * TIMING_ROW_H;
        let base_y = row_top + TIMING_BASELINE_Y;

        if ri > 0 {
            var sep = kui_ui::PathBuilder { .. };
            sep.move_to(kui_ui::point(0.0, row_top));
            sep.line_to(kui_ui::point(chart_w, row_top));
            sep.stroke_into(dl, 1.0, p.line.with_alpha(0.45), false);
        }

        // Faint full-width baseline
        var bl = kui_ui::PathBuilder { .. };
        bl.move_to(kui_ui::point(pad_l, base_y));
        bl.line_to(kui_ui::point(pad_l + usable_w, base_y));
        bl.stroke_into(dl, 1.0, p.line_strong.with_alpha(0.55), false);

        // Draw each segment belonging to this row
        var s_idx: i64 = 0;
        while s_idx < tm.segments.len {
            let seg .= tm.segments[s_idx];
            if seg.row_idx == ri && seg.start_s < live_now_s {
                let raw_end = if seg.ongoing { live_now_s } else { seg.end_s };
                let eff_end = if raw_end > live_now_s { live_now_s } else { raw_end };
                if eff_end > seg.start_s {
                    let x0 = pad_l + (seg.start_s / tm.duration_secs) * usable_w;
                    let x1 = pad_l + (eff_end / tm.duration_secs) * usable_w;
                    let lvl = state_level(seg.state);
                    let top_y = base_y - lvl;
                    let scol = state_color(seg.state, p);
                    let is_sel = insp_kind == 1 && insp_idx == s_idx;

                    // Soft translucent fill under active waveform plateau
                    let slope = if (x1 - x0) > 10.0 { 4.0 } else { 1.5 };
                    var fill_pb = kui_ui::PathBuilder { .. };
                    fill_pb.move_to(kui_ui::point(x0, base_y));
                    fill_pb.line_to(kui_ui::point(x0 + slope, top_y));
                    fill_pb.line_to(kui_ui::point(x1 - (if seg.ongoing { 0.0 } else { slope }), top_y));
                    fill_pb.line_to(kui_ui::point(x1, base_y));
                    fill_pb.close();
                    fill_pb.fill_into(dl, scol.with_alpha(if is_sel { 0.28 } else { 0.14 }));

                    // Stroke waveform top + risers (dashed amber for Waiting, solid for Thinking/Tool)
                    if seg.state == TimingState.Waiting {
                        draw_dashed_line(dl, x0, base_y, x0 + slope, top_y, 3.5, 2.5, 1.8, scol);
                        draw_dashed_line(dl, x0 + slope, top_y, x1, top_y, 4.5, 3.0, if is_sel { 2.5 } else { 1.9 }, scol);
                    } else {
                        var wave = kui_ui::PathBuilder { .. };
                        wave.move_to(kui_ui::point(x0, base_y));
                        wave.line_to(kui_ui::point(x0 + slope, top_y));
                        wave.line_to(kui_ui::point(x1 - (if seg.ongoing { 0.0 } else { slope }), top_y));
                        if !seg.ongoing {
                            wave.line_to(kui_ui::point(x1, base_y));
                        }
                        wave.stroke_into(dl, if is_sel { 2.5 } else { 1.85 }, scol, false);
                    }

                    // Pulsing live dot on ongoing segments hitting the now line
                    if seg.ongoing && eff_end >= live_now_s - 0.05 {
                        var halo = kui_ui::PathBuilder { .. };
                        halo.add_circle(x1, top_y, 4.5 + 2.2 * pulse, 16);
                        halo.fill_into(dl, scol.with_alpha(0.24 * (1.0 - 0.4 * pulse)));
                        var dot = kui_ui::PathBuilder { .. };
                        dot.add_circle(x1, top_y, 3.0, 14);
                        dot.fill_into(dl, scol);
                    }
                }
            }
            s_idx = s_idx + 1;
        }
        ri = ri + 1;
    }

    // 3. Vertical dashed hand-offs + hollow landing dots
    var h_idx: i64 = 0;
    while h_idx < tm.handoffs.len {
        let ho .= tm.handoffs[h_idx];
        if ho.at_s <= live_now_s {
            let hx = pad_l + (ho.at_s / tm.duration_secs) * usable_w;
            let from_f: f32 = ho.from_row;
            let to_f: f32 = ho.to_row;
            let y_from = from_f * TIMING_ROW_H + TIMING_BASELINE_Y - 12.0;
            let y_to = to_f * TIMING_ROW_H + TIMING_BASELINE_Y - 12.0;
            let is_sel = insp_kind == 2 && insp_idx == h_idx;
            let hcol = if ho.to_row == 0 { p.amber } else if is_sel { p.blue } else { p.purple };

            draw_dashed_line(dl, hx, y_from, hx, y_to, 3.5, 3.0, if is_sel { 2.0 } else { 1.35 }, hcol.with_alpha(0.85));

            // Source filled dot
            var src_dot = kui_ui::PathBuilder { .. };
            src_dot.add_circle(hx, y_from, 2.8, 12);
            src_dot.fill_into(dl, hcol);

            // Landing hollow dot
            var dst_bg = kui_ui::PathBuilder { .. };
            dst_bg.add_circle(hx, y_to, 3.6, 14);
            dst_bg.fill_into(dl, p.card);
            var dst_ring = kui_ui::PathBuilder { .. };
            dst_ring.add_circle(hx, y_to, 3.6, 14);
            dst_ring.stroke_into(dl, 1.6, hcol, true);
        }
        h_idx = h_idx + 1;
    }

    // 4. Live vertical "now" sweep line
    var now_line = kui_ui::PathBuilder { .. };
    now_line.move_to(kui_ui::point(now_x, 0.0));
    now_line.line_to(kui_ui::point(now_x, chart_h));
    now_line.stroke_into(dl, 1.35, p.blue.with_alpha(0.75), false);

    // Header
    var ho_count_buf: u8[..32] = [];
    if is_zh {
        ho_count_buf.append(str(tm.handoffs.len, " 次交接"));
    } else {
        ho_count_buf.append(str(tm.handoffs.len, " hand-offs"));
    }
    let now_clock = format_sec_mmss(live_now_s);

    let header = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(9.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, tm.title, tm.title_zh)).text_size(14.0).font_semibold().text_color(p.strong))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(7.5)
                        .py_pad(2.5)
                        .rounded(999.0)
                        .bg(p.amber.with_alpha(0.14))
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(p.amber.with_alpha(0.55 + 0.45 * pulse)))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting on you", "等待您确认")).text_size(11.0).font_medium().text_color(p.amber).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui_ui::text_el(ui, ho_count_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(7.0)
                        .py_pad(2.5)
                        .rounded(6.0)
                        .bg(p.blue.with_alpha(0.12))
                        .child(kui_ui::text_el(ui, now_clock).text_size(11.0).font_semibold().text_color(p.blue).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_replay)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .rounded(7.0)
                        .bg(if ui.is_hovered(eid_replay) { p.hover } else { p.chip })
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重放")).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );

    // Legend bar
    let legend = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(7.0)
        .border_b_1()
        .border_color(p.line)
        .bg(p.subtle.with_alpha(0.5))
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(14.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(p.blue))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Thinking", "思考中")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(p.teal))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Tool call", "工具调用")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(p.amber))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting on you", "等待您确认")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.0).rounded(2.0).bg(p.purple))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Hand-off", "交接")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Click any wave or hand-off to inspect", "点击任意波形或交接线查看详情")).text_size(10.5).text_color(p.faint).whitespace_nowrap());

    // Left participant gutter (fixed 124px)
    var gutter = kui_ui::div(ui)
        .flex_none()
        .w(124.0)
        .border_r_1()
        .border_color(p.line)
        .flex_col();

    var pi: i64 = 0;
    while pi < tm.participants.len {
        let pt .= tm.participants[pi];
        // Determine participant live status at live_now_s
        var live_st_code: i64 = 0; // 0=Idle, 1=Thinking, 2=Tool, 3=Waiting
        var active_tool_idx: i64 = -1;
        var s_k: i64 = 0;
        while s_k < tm.segments.len {
            let sg .= tm.segments[s_k];
            if sg.row_idx == pi && sg.start_s <= live_now_s && (sg.ongoing || sg.end_s >= live_now_s) {
                live_st_code = match sg.state {
                    Thinking => 1,
                    Tool => 2,
                    Waiting => 3,
                };
                active_tool_idx = s_k;
            }
            s_k = s_k + 1;
        }
        let st_txt: const u8[:] = match live_st_code {
            1 => kui::tr(ui, "Thinking", "思考中"),
            2 => if active_tool_idx >= 0 { tm.segments[active_tool_idx].label } else { kui::tr(ui, "Tool call", "工具调用") },
            3 => kui::tr(ui, "Waiting on you", "等待您确认"),
            _ => kui::tr(ui, "Idle", "空闲"),
        };
        let st_col = match live_st_code {
            1 => p.blue,
            2 => p.teal,
            3 => p.amber,
            _ => p.faint,
        };

        let av = if pt.kind == TimingParticipantKind.Person {
            kui::pro_person_avatar(ui, "You", 22.0, false, kui::ProPresence.Hidden)
        } else {
            kui::pro_agent_avatar(ui, pt.id, 22.0)
        };

        var row_cell = kui_ui::div(ui)
            .w_full()
            .h(TIMING_ROW_H)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).flex_none().child(av))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(1.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, pt.name, pt.name_zh)).text_size(12.0).font_medium().text_color(p.strong).truncate())
                    .child(kui_ui::text_el(ui, st_txt).text_size(10.0).text_color(st_col).truncate())
            );
        if pi > 0 {
            row_cell = row_cell.border_t_1().border_color(p.line.with_alpha(0.45));
        }
        gutter = gutter.child(row_cell);
        pi = pi + 1;
    }

    // Right waveform stage with clickable hitboxes overlaid on canvas
    var stage = kui_ui::div(ui)
        .relative()
        .w(chart_w)
        .h(chart_h)
        .child(kui_ui::canvas_el(ui, chart_w, chart_h, dl.vertices));

    // Segment clickable hitboxes + crisp inline micro-labels for wide plateaus
    var s_hit: i64 = 0;
    while s_hit < tm.segments.len {
        let sg .= tm.segments[s_hit];
        if sg.start_s < live_now_s {
            let raw_e = if sg.ongoing { live_now_s } else { sg.end_s };
            let eff_e = if raw_e > live_now_s { live_now_s } else { raw_e };
            let x0 = pad_l + (sg.start_s / tm.duration_secs) * usable_w;
            let x1 = pad_l + (eff_e / tm.duration_secs) * usable_w;
            let bw = if (x1 - x0) < 16.0 { 16.0 } else { x1 - x0 };
            let r_f: f32 = sg.row_idx;
            let top_y = r_f * TIMING_ROW_H + TIMING_BASELINE_Y - state_level(sg.state) - 4.0;
            let seg_eid = kui_ui::eid_hash(str(tm.id, "_seg_", s_hit));
            var hit = kui_ui::div(ui)
                .id_u64(seg_eid)
                .absolute()
                .left(x0)
                .top(top_y)
                .w(bw)
                .h(state_level(sg.state) + 6.0)
                .overflow_hidden()
                .cursor_pointer();
            if bw >= 54.0 {
                hit = hit.px_pad(5.0).pt(3.0).child(
                    kui_ui::text_el(ui, kui::tr(ui, sg.label, sg.label_zh))
                        .w_full()
                        .text_size(9.5)
                        .font_medium()
                        .text_color(state_color(sg.state, p))
                        .truncate()
                );
            }
            stage = stage.child(hit);
        }
        s_hit = s_hit + 1;
    }

    // Handoff clickable pins
    var h_hit: i64 = 0;
    while h_hit < tm.handoffs.len {
        let ho .= tm.handoffs[h_hit];
        if ho.at_s <= live_now_s {
            let hx = pad_l + (ho.at_s / tm.duration_secs) * usable_w;
            let to_f: f32 = ho.to_row;
            let y_to = to_f * TIMING_ROW_H + TIMING_BASELINE_Y - 12.0;
            let ho_eid = kui_ui::eid_hash(str(tm.id, "_ho_", h_hit));
            stage = stage.child(
                kui_ui::div(ui)
                    .id_u64(ho_eid)
                    .absolute()
                    .left(hx - 7.0)
                    .top(y_to - 7.0)
                    .size(14.0)
                    .rounded(999.0)
                    .cursor_pointer()
            );
        }
        h_hit = h_hit + 1;
    }

    // X-axis footer aligned with chart
    let axis_row = kui_ui::div(ui)
        .w_full()
        .h(26.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(kui_ui::div(ui).flex_none().w(124.0).px_pad(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Timeline", "时间轴")).text_size(10.5).text_color(p.faint).whitespace_nowrap()))
        .child(
            kui_ui::div(ui)
                .relative()
                .w(chart_w)
                .h(26.0)
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, "0:00").text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "0:10").text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "0:20").text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "0:30").text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "0:40").text_size(10.5).text_color(p.faint).whitespace_nowrap())
        );

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(700.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(legend)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .child(gutter)
                .child(stage)
        )
        .child(axis_row);

    // Inspection drawer below axis when a segment or hand-off is clicked
    if insp_kind == 1 && insp_idx >= 0 && insp_idx < tm.segments.len {
        let sg .= tm.segments[insp_idx];
        let pt .= tm.participants[sg.row_idx];
        let scol = state_color(sg.state, p);
        let dur_s = (if sg.ongoing { live_now_s } else { sg.end_s }) - sg.start_s;
        let end_buf = format_sec_dec(sg.end_s);
        let end_lbl: const u8[:] = if sg.ongoing { kui::tr(ui, "now", "此刻") } else { end_buf };
        var span_buf: u8[..64] = [];
        span_buf.append(str(format_sec_dec(sg.start_s), " → ", end_lbl, "  (", format_sec_dec(dur_s), ")"));

        let insp_bar = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .py_pad(10.0)
            .border_t_1()
            .border_color(p.line)
            .bg(p.subtle)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(7.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, pt.name, pt.name_zh)).text_size(12.0).font_semibold().text_color(p.strong).whitespace_nowrap())
                            .child(
                                kui_ui::div(ui).px_pad(6.5).py_pad(1.5).rounded(999.0).bg(scol.with_alpha(0.14))
                                    .child(kui_ui::text_el(ui, state_label(ui, sg.state)).text_size(10.5).font_medium().text_color(scol).whitespace_nowrap())
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, sg.label, sg.label_zh)).text_size(12.0).font_medium().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, str(sg.detail, "  ·  ", span_buf)).text_size(11.0).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_close_pop)
                    .flex_none()
                    .size(24.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(eid_close_pop) { p.hover } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
            );
        card = card.child(insp_bar);
    } else if insp_kind == 2 && insp_idx >= 0 && insp_idx < tm.handoffs.len {
        let ho .= tm.handoffs[insp_idx];
        let fp .= tm.participants[ho.from_row];
        let tp .= tm.participants[ho.to_row];
        var route_buf: u8[..64] = [];
        route_buf.append(str(kui::tr(ui, fp.name, fp.name_zh), " → ", kui::tr(ui, tp.name, tp.name_zh)));
        var sent_buf: u8[..48] = [];
        sent_buf.append(str(kui::tr(ui, "Sent at", "发送于"), " ", format_sec_dec(ho.at_s)));

        let insp_bar = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .py_pad(10.0)
            .border_t_1()
            .border_color(p.line)
            .bg(p.subtle)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(7.0)
                            .child(
                                kui_ui::div(ui).px_pad(6.5).py_pad(1.5).rounded(999.0).bg(p.purple.with_alpha(0.14))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Hand-off", "交接")).text_size(10.5).font_medium().text_color(p.purple).whitespace_nowrap())
                            )
                            .child(kui_ui::text_el(ui, route_buf).text_size(12.0).font_semibold().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, sent_buf).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, ho.label, ho.label_zh)).text_size(12.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_close_pop)
                    .flex_none()
                    .size(24.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(eid_close_pop) { p.hover } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
            );
        card = card.child(insp_bar);
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var tm = AgentTiming { .. };
    populate_default_timing(tm);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, tm))
}
