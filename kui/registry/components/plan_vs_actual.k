// PlanVsActual — Planned-vs-actual execution Gantt chart with dashed ghost baseline windows,
// solid actual bars, amber overrun extensions, shifted downstream forecast bars, dependency
// elbow connectors, Plan vs ETA markers, and expandable step variance drawer.
// Source-level 1:1 port of KUI registry/src/components/plan_vs_actual.rs.

namespace kui_plan_vs_actual;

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
import primitives.pro_icons;
import components.pro_chrome;

let ROW_H: f32 = 32.0;
let BAR_H: f32 = 14.0;
let NAME_COL_W: f32 = 204.0;
let TRACK_W: f32 = 506.0;
let TAU: f32 = 6.28318530718;

enum PlanStepStatus {
    Done,
    Running,
    Waiting,
}

struct PlanStep {
    id: const u8[:],
    title: const u8[:],
    title_zh: const u8[:],
    plan_ms: i64,
    dep0: i64,
    dep1: i64,
    start_ms: i64,
    end_ms: i64,
    icon: const u8[:],
    planned_cost: f64,
    actual_cost: f64,
}

struct ComputedRow {
    status: PlanStepStatus,
    plan_start_ms: i64,
    plan_end_ms: i64,
    actual_start_ms: i64,
    actual_end_ms: i64,
    base_dur_ms: i64,
    over_dur_ms: i64,
    delta_ms: i64,
}

fn default_steps() -> PlanStep[..7] {
    var list: PlanStep[..7] = [];
    list.push(PlanStep {
        id: "brief", title: "Read the brief", title_zh: "阅读需求简报",
        plan_ms: 20000, dep0: -1, dep1: -1, start_ms: 0, end_ms: 16000,
        icon: "slack", planned_cost: 0.06, actual_cost: 0.05,
    });
    list.push(PlanStep {
        id: "copy", title: "Draft the copy", title_zh: "起草页面文案",
        plan_ms: 40000, dep0: 0, dep1: -1, start_ms: 16000, end_ms: 52000,
        icon: "notion", planned_cost: 0.14, actual_cost: 0.12,
    });
    list.push(PlanStep {
        id: "layout", title: "Build the layout", title_zh: "构建响应式布局",
        plan_ms: 60000, dep0: 0, dep1: -1, start_ms: 16000, end_ms: 98000,
        icon: "figma", planned_cost: 0.24, actual_cost: 0.33,
    });
    list.push(PlanStep {
        id: "tests", title: "Write the tests", title_zh: "编写单元测试",
        plan_ms: 30000, dep0: 1, dep1: -1, start_ms: 52000, end_ms: 84000,
        icon: "github", planned_cost: 0.15, actual_cost: 0.16,
    });
    list.push(PlanStep {
        id: "stripe", title: "Wire up Stripe", title_zh: "接入 Stripe 支付",
        plan_ms: 45000, dep0: 2, dep1: -1, start_ms: 98000, end_ms: 160000,
        icon: "stripe", planned_cost: 0.22, actual_cost: 0.29,
    });
    list.push(PlanStep {
        id: "fix", title: "Run tests and fix", title_zh: "执行测试并修复",
        plan_ms: 35000, dep0: 3, dep1: 4, start_ms: 160000, end_ms: 192000,
        icon: "github", planned_cost: 0.15, actual_cost: 0.14,
    });
    list.push(PlanStep {
        id: "pr", title: "Open the pull request", title_zh: "发起合并请求",
        plan_ms: 15000, dep0: 5, dep1: -1, start_ms: 192000, end_ms: 206000,
        icon: "github", planned_cost: 0.07, actual_cost: 0.07,
    });
    list
}

fn format_plan_ms(ms: i64) -> u8[..16] {
    var s = ms / 1000;
    if s < 0 { s = 0; }
    let m = s / 60;
    let rem = s % 60;
    var out: u8[..16] = [];
    out.append(str(m));
    out.append(":");
    if rem < 10 { out.append("0"); }
    out.append(str(rem));
    out
}

fn fmt_signed_delta(delta_ms: i64) -> u8[..16] {
    let s = delta_ms / 1000;
    var out: u8[..16] = [];
    if s > 0 {
        out.append("+");
        out.append(str(s));
        out.append("s");
    } else {
        out.append("−");
        out.append(str(-s));
        out.append("s");
    }
    out
}

fn fmt_usd2(val: f64) -> u8[..20] {
    var cents = (val * 100.0 + 0.5) as i64;
    if cents < 0 { cents = 0; }
    let d = cents / 100;
    let c = cents % 100;
    var out: u8[..20] = [];
    out.append("$");
    out.append(str(d));
    out.append(".");
    if c < 10 { out.append("0"); }
    out.append(str(c));
    out
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    v
}

fn header_gantt_icon(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var p0 = kui_ui::PathBuilder { .. };
    p0.add_rounded_rect(1.5, 2.5, 7.0, 3.0, 1.5, 1.5);
    p0.fill_into(dl, color);
    var p1 = kui_ui::PathBuilder { .. };
    p1.add_rounded_rect(5.0, 6.5, 8.0, 3.0, 1.5, 1.5);
    p1.fill_into(dl, color.opacity(0.62));
    var p2 = kui_ui::PathBuilder { .. };
    p2.add_rounded_rect(8.5, 10.5, 6.0, 3.0, 1.5, 1.5);
    p2.fill_into(dl, color.opacity(0.34));
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices).flex_none()
}

fn draw_dashed_rect(dl: kui_ui::DrawList&, x0: f32, y0: f32, w: f32, h: f32, col: kgpui::Hsla) {
    if w <= 2.0 || h <= 2.0 { return; }
    let dash: f32 = 3.5;
    let step: f32 = 6.3;
    var sx = x0;
    while sx < x0 + w {
        let ex = if sx + dash < x0 + w { sx + dash } else { x0 + w };
        if ex > sx {
            var pb_t = kui_ui::PathBuilder { .. };
            pb_t.move_to(kui_ui::point(sx, y0 + 0.5));
            pb_t.line_to(kui_ui::point(ex, y0 + 0.5));
            pb_t.stroke_into(dl, 1.0, col, false);

            var pb_b = kui_ui::PathBuilder { .. };
            pb_b.move_to(kui_ui::point(sx, y0 + h - 0.5));
            pb_b.line_to(kui_ui::point(ex, y0 + h - 0.5));
            pb_b.stroke_into(dl, 1.0, col, false);
        }
        sx += step;
    }
    var pb_l = kui_ui::PathBuilder { .. };
    pb_l.move_to(kui_ui::point(x0 + 0.5, y0 + 1.5));
    pb_l.line_to(kui_ui::point(x0 + 0.5, y0 + h - 1.5));
    pb_l.stroke_into(dl, 1.0, col, false);

    var pb_r = kui_ui::PathBuilder { .. };
    pb_r.move_to(kui_ui::point(x0 + w - 0.5, y0 + 1.5));
    pb_r.line_to(kui_ui::point(x0 + w - 0.5, y0 + h - 1.5));
    pb_r.stroke_into(dl, 1.0, col, false);
}

fn render_status_glyph(ui: kui_ui::Ui&, st: PlanStepStatus, accent: kgpui::Hsla, green_ink: kgpui::Hsla, faint: kgpui::Hsla, spin_angle: f32) -> kui_ui::El {
    if st == PlanStepStatus.Done {
        return kui::pro_icon(ui, kui::ProIcon.Check, 13.5, green_ink);
    }
    var dl = kui_ui::DrawList { .. };
    if st == PlanStepStatus.Running {
        var trk = kui_ui::PathBuilder { .. };
        trk.add_circle(7.0, 7.0, 5.0, 20);
        trk.stroke_into(dl, 1.5, accent.opacity(0.24), true);

        var arc = kui_ui::PathBuilder { .. };
        arc.add_arc(7.0, 7.0, 5.0, spin_angle, spin_angle + TAU * 0.28, 10);
        arc.stroke_into(dl, 1.6, accent, false);
        return kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices).flex_none();
    }
    // Waiting dashed ring
    for d in 0..7 {
        let df: f32 = d;
        let a0 = (df / 7.0) * TAU;
        let a1 = a0 + (TAU / 7.0) * 0.52;
        var seg = kui_ui::PathBuilder { .. };
        seg.move_to(kui_ui::point(7.0 + 4.5 * cos(a0), 7.0 + 4.5 * sin(a0)));
        seg.line_to(kui_ui::point(7.0 + 4.5 * cos(a1), 7.0 + 4.5 * sin(a1)));
        seg.stroke_into(dl, 1.25, faint, false);
    }
    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices).flex_none()
}

fn render_plan_vs_actual(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let steps = default_steps();
    let n_rows = steps.len;

    // State layout:
    // st.int_val = open_step_idx (-1 = none, 0..6 = selected)
    // st.bool_val = replay_mode
    // st.float_val = base_now_ms (default 149000)
    // st.clock.start_secs = started_at (f64)
    var open_idx: i64 = -1;
    var replay_mode = false;
    var base_now_ms: i64 = 149000;
    var started_at: f64 = now_t;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.bool_val = false;
            st.float_val = 149000.0;
            st.clock.start_secs = now_t;
        }
        open_idx = st.int_val;
        replay_mode = st.bool_val;
        base_now_ms = st.float_val as i64;
        started_at = st.clock.start_secs;
    }

    let replay_eid = kui_ui::eid_child(base_eid, "replay");
    if ui.was_clicked(replay_eid) {
        replay_mode = true;
        started_at = now_t;
    }
    for i in 0..n_rows {
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "row"), i);
        if ui.was_clicked(row_eid) {
            open_idx = if open_idx == i { -1 } else { i };
        }
    }

    // Current simulated now_ms
    let elapsed_s = (now_t - started_at) as f32;
    var now_ms: i64 = base_now_ms;
    if replay_mode && !rm {
        now_ms = (elapsed_s * 21000.0) as i64;
        if now_ms > 208000 { now_ms = 208000; }
    } else if !rm {
        let extra = (elapsed_s * 1800.0) as i64;
        now_ms = base_now_ms + extra;
        if now_ms > 208000 { now_ms = 208000; }
    }

    // Compute schedule
    var rows: ComputedRow[..7] = [];
    var planned_finish: i64 = 0;
    var projected_finish: i64 = 0;
    var any_running = false;

    for i in 0..n_rows {
        let s = steps[i];
        var p_start: i64 = 0;
        var dep_exp: i64 = 0;

        if s.dep0 >= 0 && s.dep0 < i {
            let dr = rows[s.dep0];
            if dr.plan_end_ms > p_start { p_start = dr.plan_end_ms; }
            var de = dr.actual_end_ms;
            if dr.status == PlanStepStatus.Running {
                let min_e = dr.actual_start_ms + steps[s.dep0].plan_ms;
                if min_e > de { de = min_e; }
            }
            if de > dep_exp { dep_exp = de; }
        }
        if s.dep1 >= 0 && s.dep1 < i {
            let dr = rows[s.dep1];
            if dr.plan_end_ms > p_start { p_start = dr.plan_end_ms; }
            var de = dr.actual_end_ms;
            if dr.status == PlanStepStatus.Running {
                let min_e = dr.actual_start_ms + steps[s.dep1].plan_ms;
                if min_e > de { de = min_e; }
            }
            if de > dep_exp { dep_exp = de; }
        }

        let p_end = p_start + s.plan_ms;
        if p_end > planned_finish { planned_finish = p_end; }

        var st_kind = PlanStepStatus.Waiting;
        var act_s: i64 = 0;
        var act_e: i64 = 0;
        var base_d: i64 = s.plan_ms;
        var over_d: i64 = 0;
        var delta: i64 = 0;

        if s.start_ms <= now_ms && s.end_ms <= now_ms {
            st_kind = PlanStepStatus.Done;
            act_s = s.start_ms;
            act_e = s.end_ms;
            let dur = act_e - act_s;
            base_d = if dur < s.plan_ms { dur } else { s.plan_ms };
            over_d = if dur > s.plan_ms { dur - s.plan_ms } else { 0 };
            delta = dur - s.plan_ms;
        } else if s.start_ms <= now_ms {
            st_kind = PlanStepStatus.Running;
            act_s = s.start_ms;
            act_e = now_ms;
            let el = now_ms - act_s;
            base_d = if el < s.plan_ms { el } else { s.plan_ms };
            over_d = if el > s.plan_ms { el - s.plan_ms } else { 0 };
            delta = over_d;
            any_running = true;
        } else {
            st_kind = PlanStepStatus.Waiting;
            act_s = if dep_exp > now_ms { dep_exp } else { now_ms };
            act_e = act_s + s.plan_ms;
            base_d = s.plan_ms;
            over_d = 0;
            delta = 0;
        }

        var row_proj = act_e;
        if st_kind == PlanStepStatus.Running {
            let min_e = act_s + s.plan_ms;
            if min_e > row_proj { row_proj = min_e; }
        }
        if row_proj > projected_finish { projected_finish = row_proj; }

        rows.push(ComputedRow {
            status: st_kind,
            plan_start_ms: p_start,
            plan_end_ms: p_end,
            actual_start_ms: act_s,
            actual_end_ms: act_e,
            base_dur_ms: base_d,
            over_dur_ms: over_d,
            delta_ms: delta,
        });
    }

    if any_running && !rm {
        ui.request_animation_frame();
    }
    if replay_mode && !any_running && now_ms >= projected_finish {
        replay_mode = false;
        base_now_ms = now_ms;
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = open_idx;
        st.bool_val = replay_mode;
        st.float_val = base_now_ms;
        st.clock.start_secs = started_at;
    }

    var raw_max = planned_finish;
    if projected_finish > raw_max { raw_max = projected_finish; }
    if now_ms > raw_max { raw_max = now_ms; }
    raw_max += 20000;
    var ticks = (raw_max + 29999) / 30000;
    if ticks < 2 { ticks = 2; }
    let axis_range_ms = ticks * 30000;
    let axis_range_target: f32 = axis_range_ms;
    var smooth_range_ms = spring_val(ui, kui_ui::eid_child(base_eid, "axis-range"), axis_range_target, 0.36, rm);
    if smooth_range_ms < 30000.0 { smooth_range_ms = 30000.0; }

    // Palette
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kui_ui::rgba(0xffffff1a) } else { kui_ui::rgba(0x00000010) };
    let accent = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgba(0x0060e2c4) };
    let ghost_c = if p.dark { kui_ui::rgba(0xffffff4d) } else { kui_ui::rgba(0x00000042) };
    let actual_bg = p.purple.opacity(if p.dark { 0.22 } else { 0.14 });
    let actual_edge = p.purple.opacity(if p.dark { 0.48 } else { 0.36 });
    let over_bg = p.orange.opacity(if p.dark { 0.24 } else { 0.18 });
    let over_edge = p.orange.opacity(if p.dark { 0.54 } else { 0.46 });
    let over_ink = p.amber_ink;
    let forecast_bg = if p.dark { kui_ui::rgba(0xffffff0d) } else { kui_ui::rgba(0x0000000a) };
    let forecast_edge = if p.dark { kui_ui::rgba(0xffffff1a) } else { kui_ui::rgba(0x00000014) };
    let grid_c = if p.dark { kui_ui::rgba(0xffffff0d) } else { kui_ui::rgba(0x0000000a) };
    let link_c = if p.dark { kui_ui::rgba(0xffffff8c) } else { kui_ui::rgba(0x0000007a) };

    // Cost rollups
    var planned_cost_sum: f64 = 0.0;
    var actual_cost_sum: f64 = 0.0;
    for i in 0..n_rows {
        let s = steps[i];
        let r = rows[i];
        planned_cost_sum += s.planned_cost;
        if r.status == PlanStepStatus.Done {
            actual_cost_sum += s.actual_cost;
        } else if r.status == PlanStepStatus.Running {
            let num: f64 = r.actual_end_ms - r.actual_start_ms;
            let den: f64 = if s.plan_ms > 0 { s.plan_ms } else { 1 };
            var f = num / den;
            if f < 0.0 { f = 0.0; }
            if f > 1.35 { f = 1.35; }
            actual_cost_sum += s.planned_cost * f;
        }
    }

    let finish_diff_ms = projected_finish - planned_finish;
    let finish_diff_secs = finish_diff_ms / 1000;
    var verdict_buf: u8[..32] = [];
    var verdict_bg = p.chip;
    var verdict_fg = p.text;
    if finish_diff_secs > 2 {
        verdict_bg = over_bg;
        verdict_fg = over_ink;
        if ui.chinese {
            verdict_buf.append("延迟 ");
            verdict_buf.append(str(finish_diff_secs));
            verdict_buf.append("s");
        } else {
            verdict_buf.append(str(finish_diff_secs));
            verdict_buf.append("s behind");
        }
    } else if finish_diff_secs < -2 {
        verdict_bg = p.green_soft;
        verdict_fg = p.green_ink;
        let ahead = -finish_diff_secs;
        if ui.chinese {
            verdict_buf.append("提前 ");
            verdict_buf.append(str(ahead));
            verdict_buf.append("s");
        } else {
            verdict_buf.append(str(ahead));
            verdict_buf.append("s ahead");
        }
    } else {
        verdict_buf.append(kui::tr(ui, "On plan", "符合计划"));
    }

    let shown_elapsed = if now_ms < projected_finish { now_ms } else { projected_finish };
    var time_plan_s: u8[..24] = [];
    time_plan_s.append("/ ");
    time_plan_s.append(format_plan_ms(planned_finish));
    var cost_plan_s: u8[..24] = [];
    cost_plan_s.append("/ ");
    cost_plan_s.append(fmt_usd2(planned_cost_sum));

    let header = kui_ui::div(ui)
        .w_full().px_pad(16.0).py_pad(12.0)
        .border_b_1().border_color(p.line)
        .flex_row().items_center().gap(8.0)
        .child(header_gantt_icon(ui, accent))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Plan vs actual", "计划与实际对比")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
        .child(
            kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ship the pricing page", "上线定价页面")).text_size(13.0).text_color(p.muted).truncate())
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Time", "耗时")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, format_plan_ms(shown_elapsed)).text_size(12.0).font_medium().text_color(if finish_diff_secs > 2 { over_ink } else { p.ink }).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, time_plan_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "成本")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, fmt_usd2(actual_cost_sum)).text_size(12.0).font_medium().text_color(if actual_cost_sum > planned_cost_sum + 0.02 { over_ink } else { p.ink }).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, cost_plan_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).min_w(72.0).h(22.0).px_pad(8.0).rounded(6.0).bg(verdict_bg).flex_none()
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, verdict_buf).text_size(11.5).font_medium().text_color(verdict_fg).whitespace_nowrap())
                )
        );

    // Axis header bar
    var axis_ticks = kui_ui::div(ui).w(TRACK_W).h(30.0).relative().flex_none();
    for t in 1..ticks + 1 {
        let ms = t * 30000;
        let ms_f: f32 = ms;
        let frac = ms_f / smooth_range_ms;
        if frac <= 0.94 {
            axis_ticks = axis_ticks.child(
                kui_ui::div(ui).absolute().left(frac * TRACK_W + 4.0).top(7.0)
                    .child(kui_ui::text_el(ui, format_plan_ms(ms)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
            );
        }
    }

    let axis_bar = kui_ui::div(ui)
        .w_full().h(30.0).px_pad(16.0)
        .border_b_1().border_color(p.line)
        .flex_row().items_center().gap(14.0)
        .child(kui_ui::div(ui).w(NAME_COL_W).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "STEP", "执行步骤")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap()))
        .child(axis_ticks);

    // Determine lit steps when inspecting one step
    var lit: bool[7] = [true, true, true, true, true, true, true];
    if open_idx >= 0 && open_idx < n_rows {
        for i in 0..7 { lit[i] = false; }
        lit[open_idx] = true;
        let fs = steps[open_idx];
        if fs.dep0 >= 0 { lit[fs.dep0] = true; }
        if fs.dep1 >= 0 { lit[fs.dep1] = true; }
        for i in 0..n_rows {
            if steps[i].dep0 == open_idx || steps[i].dep1 == open_idx {
                lit[i] = true;
            }
        }
    }

    // Build Gantt bars + gridlines + markers + dependency elbows on one crisp PathBuilder canvas!
    let rows_total_h: f32 = n_rows * ROW_H;
    var gantt_dl = kui_ui::DrawList { .. };

    // 1. 30s vertical gridlines
    for t in 1..ticks + 1 {
        let ms_f: f32 = t * 30000;
        let u = ms_f / smooth_range_ms;
        if u < 0.995 {
            let gx = u * TRACK_W;
            var vl = kui_ui::PathBuilder { .. };
            vl.move_to(kui_ui::point(gx, 0.0));
            vl.line_to(kui_ui::point(gx, rows_total_h));
            vl.stroke_into(gantt_dl, 1.0, grid_c, false);
        }
    }

    // 2. Plan vs ETA gap wash
    let pf_f: f32 = planned_finish;
    let ef_f: f32 = projected_finish;
    let plan_x = (pf_f / smooth_range_ms) * TRACK_W;
    let eta_x = (ef_f / smooth_range_ms) * TRACK_W;
    if eta_x - plan_x > 2.0 || plan_x - eta_x > 2.0 {
        let xl = if plan_x < eta_x { plan_x } else { eta_x };
        let wg = if eta_x > plan_x { eta_x - plan_x } else { plan_x - eta_x };
        let gap_c = if eta_x > plan_x { p.orange.opacity(0.07) } else { p.green.opacity(0.06) };
        var gb = kui_ui::PathBuilder { .. };
        gb.add_rect(xl, 0.0, wg, rows_total_h);
        gb.fill_into(gantt_dl, gap_c);
    }

    // 3. Plan dashed vertical line
    var dy: f32 = 0.0;
    while dy < rows_total_h {
        let dy1 = if dy + 3.0 < rows_total_h { dy + 3.0 } else { rows_total_h };
        var dp = kui_ui::PathBuilder { .. };
        dp.move_to(kui_ui::point(plan_x, dy));
        dp.line_to(kui_ui::point(plan_x, dy1));
        dp.stroke_into(gantt_dl, 1.0, ghost_c, false);
        dy += 5.5;
    }

    // 4. Projected ETA solid line
    if eta_x - plan_x > 2.0 || plan_x - eta_x > 2.0 {
        let eta_c = if eta_x > plan_x { over_edge } else { p.green.opacity(0.50) };
        var ep = kui_ui::PathBuilder { .. };
        ep.move_to(kui_ui::point(eta_x, 0.0));
        ep.line_to(kui_ui::point(eta_x, rows_total_h));
        ep.stroke_into(gantt_dl, 1.2, eta_c, false);
    }

    // 5. Bars for every row + right-of-bar label overlay container
    var tags_overlay = kui_ui::div(ui).absolute().inset_0();
    for i in 0..n_rows {
        let s = steps[i];
        let r = rows[i];
        let row_y: f32 = i * ROW_H;
        let bar_y = row_y + (ROW_H - BAR_H) * 0.5;
        let is_lit = lit[i];
        let op_mul: f32 = if is_lit { 1.0 } else { 0.38 };

        let ps_f: f32 = r.plan_start_ms;
        let pd_f: f32 = s.plan_ms;
        let gx = (ps_f / smooth_range_ms) * TRACK_W;
        let gw = (pd_f / smooth_range_ms) * TRACK_W;
        draw_dashed_rect(gantt_dl, gx, bar_y, gw, BAR_H, ghost_c.opacity(ghost_c.a * op_mul));

        let as_t: f32 = r.actual_start_ms;
        let bd_t: f32 = r.base_dur_ms;
        let od_t: f32 = r.over_dur_ms;
        let smooth_as = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "bs"), i), as_t, 0.30, rm);
        let smooth_bd = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "bb"), i), bd_t, 0.26, rm);
        let smooth_od = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "bo"), i), od_t, 0.26, rm);

        let ax = (smooth_as / smooth_range_ms) * TRACK_W;
        var bw = (smooth_bd / smooth_range_ms) * TRACK_W;
        if bw < 3.0 { bw = 3.0; }
        let ow = (smooth_od / smooth_range_ms) * TRACK_W;

        if r.status == PlanStepStatus.Waiting {
            var fb = kui_ui::PathBuilder { .. };
            fb.add_rounded_rect(ax, bar_y, bw, BAR_H, 4.0, 4.0);
            fb.fill_into(gantt_dl, forecast_bg.opacity(forecast_bg.a * op_mul));
            fb.stroke_into(gantt_dl, 1.0, forecast_edge.opacity(forecast_edge.a * op_mul), true);
        } else {
            var ab = kui_ui::PathBuilder { .. };
            ab.add_rounded_rect(ax, bar_y, bw, BAR_H, 4.0, 4.0);
            ab.fill_into(gantt_dl, actual_bg.opacity(actual_bg.a * op_mul));
            ab.stroke_into(gantt_dl, 1.0, actual_edge.opacity(actual_edge.a * op_mul), true);

            if ow > 1.5 {
                var ob = kui_ui::PathBuilder { .. };
                ob.add_rounded_rect(ax + bw - 1.0, bar_y, ow + 1.0, BAR_H, 3.5, 3.5);
                ob.fill_into(gantt_dl, over_bg.opacity(over_bg.a * op_mul));
                ob.stroke_into(gantt_dl, 1.0, over_edge.opacity(over_edge.a * op_mul), true);
            }
        }

        // Right-of-bar duration + delta badge
        var tag_x = ax + bw + ow + 5.0;
        if tag_x > TRACK_W - 82.0 { tag_x = TRACK_W - 82.0; }
        let dur_shown = if r.status == PlanStepStatus.Waiting { s.plan_ms } else { r.actual_end_ms - r.actual_start_ms };

        var tag_box = kui_ui::div(ui)
            .absolute()
            .left(tag_x)
            .top(row_y + 7.0)
            .h(18.0)
            .px_pad(4.0)
            .rounded(4.0)
            .bg(card_bg.opacity(0.88))
            .opacity(op_mul)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui_ui::text_el(ui, format_plan_ms(dur_shown)).text_size(11.0).text_color(if r.status == PlanStepStatus.Waiting { p.faint } else { p.ink }).whitespace_nowrap());

        if r.delta_ms >= 1000 || r.delta_ms <= -1000 {
            let is_late = r.delta_ms > 0;
            tag_box = tag_box.child(
                kui_ui::div(ui).h(15.5).px_pad(4.0).rounded(4.0)
                    .bg(if is_late { over_bg } else { p.green_soft })
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, fmt_signed_delta(r.delta_ms)).text_size(10.5).font_medium().text_color(if is_late { over_ink } else { p.green_ink }).whitespace_nowrap())
            );
        }
        tags_overlay = tags_overlay.child(tag_box);
    }

    // 6. Live now line + top dot
    let now_f: f32 = now_ms;
    if any_running && now_f < smooth_range_ms {
        let nx = (now_f / smooth_range_ms) * TRACK_W;
        var nl = kui_ui::PathBuilder { .. };
        nl.move_to(kui_ui::point(nx, 0.0));
        nl.line_to(kui_ui::point(nx, rows_total_h));
        nl.stroke_into(gantt_dl, 1.15, accent.opacity(0.60), false);

        var nd = kui_ui::PathBuilder { .. };
        nd.add_circle(nx, 2.5, 2.5, 12);
        nd.fill_into(gantt_dl, accent);
    }

    // 7. Dependency elbow links when a row is inspected
    if open_idx >= 0 && open_idx < n_rows {
        for i in 0..n_rows {
            let st_cur = steps[i];
            let d0 = st_cur.dep0;
            let d1 = st_cur.dep1;
            if i == open_idx {
                if d0 >= 0 {
                    let rf = rows[d0];
                    let rt = rows[i];
                    let a1_x = (rf.actual_end_ms / smooth_range_ms) * TRACK_W;
                    let b0_x = (rt.actual_start_ms / smooth_range_ms) * TRACK_W;
                    var sx = if a1_x < b0_x - 6.0 { a1_x } else { b0_x - 6.0 };
                    if sx < 2.0 { sx = 2.0; }
                    let sy: f32 = d0 * ROW_H + ROW_H * 0.5 + BAR_H * 0.5;
                    let ey: f32 = i * ROW_H + ROW_H * 0.5;
                    let ex = if b0_x > sx + 4.0 { b0_x } else { sx + 4.0 };
                    var lk = kui_ui::PathBuilder { .. };
                    lk.move_to(kui_ui::point(sx, sy));
                    lk.line_to(kui_ui::point(sx, ey));
                    lk.line_to(kui_ui::point(ex, ey));
                    lk.stroke_into(gantt_dl, 1.25, link_c, false);
                    var sq = kui_ui::PathBuilder { .. };
                    sq.add_rect(ex - 2.2, ey - 2.2, 4.4, 4.4);
                    sq.fill_into(gantt_dl, link_c);
                }
                if d1 >= 0 {
                    let rf = rows[d1];
                    let rt = rows[i];
                    let a1_x = (rf.actual_end_ms / smooth_range_ms) * TRACK_W;
                    let b0_x = (rt.actual_start_ms / smooth_range_ms) * TRACK_W;
                    var sx = if a1_x < b0_x - 6.0 { a1_x } else { b0_x - 6.0 };
                    if sx < 2.0 { sx = 2.0; }
                    let sy: f32 = d1 * ROW_H + ROW_H * 0.5 + BAR_H * 0.5;
                    let ey: f32 = i * ROW_H + ROW_H * 0.5;
                    let ex = if b0_x > sx + 4.0 { b0_x } else { sx + 4.0 };
                    var lk = kui_ui::PathBuilder { .. };
                    lk.move_to(kui_ui::point(sx, sy));
                    lk.line_to(kui_ui::point(sx, ey));
                    lk.line_to(kui_ui::point(ex, ey));
                    lk.stroke_into(gantt_dl, 1.25, link_c, false);
                    var sq = kui_ui::PathBuilder { .. };
                    sq.add_rect(ex - 2.2, ey - 2.2, 4.4, 4.4);
                    sq.fill_into(gantt_dl, link_c);
                }
            } else if d0 == open_idx || d1 == open_idx {
                let rf = rows[open_idx];
                let rt = rows[i];
                let a1_x = (rf.actual_end_ms / smooth_range_ms) * TRACK_W;
                let b0_x = (rt.actual_start_ms / smooth_range_ms) * TRACK_W;
                var sx = if a1_x < b0_x - 6.0 { a1_x } else { b0_x - 6.0 };
                if sx < 2.0 { sx = 2.0; }
                let sy: f32 = open_idx * ROW_H + ROW_H * 0.5 + BAR_H * 0.5;
                let ey: f32 = i * ROW_H + ROW_H * 0.5;
                let ex = if b0_x > sx + 4.0 { b0_x } else { sx + 4.0 };
                var lk = kui_ui::PathBuilder { .. };
                lk.move_to(kui_ui::point(sx, sy));
                lk.line_to(kui_ui::point(sx, ey));
                lk.line_to(kui_ui::point(ex, ey));
                lk.stroke_into(gantt_dl, 1.25, link_c, false);
                var sq = kui_ui::PathBuilder { .. };
                sq.add_rect(ex - 2.2, ey - 2.2, 4.4, 4.4);
                sq.fill_into(gantt_dl, link_c);
            }
        }
    }

    // Left clickable step names column + Right Gantt canvas side-by-side
    let spin_raw = (now_t / 0.90) as f32;
    let spin_angle = if rm { -0.785 } else { (spin_raw - (spin_raw as i64)) * TAU - 1.5707 };

    var names_col = kui_ui::div(ui).w(NAME_COL_W).flex_none().flex_col();
    for i in 0..n_rows {
        let s = steps[i];
        let r = rows[i];
        let is_open = open_idx == i;
        let is_lit = lit[i];
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "row"), i);

        let name_row = kui_ui::div(ui)
            .id_u64(row_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full()
            .h(ROW_H)
            .px_pad(6.0)
            .rounded(6.0)
            .bg(if is_open { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .opacity(if is_lit { 1.0 } else { 0.42 })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(render_status_glyph(ui, r.status, accent, p.green_ink, p.faint, spin_angle))
            .child(kui::pro_app_tile(ui, s.icon, 18.0))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                    .child(kui_ui::text_el(ui, kui::tr(ui, s.title, s.title_zh)).text_size(12.5).text_color(if r.status == PlanStepStatus.Waiting { p.text } else { p.ink }).truncate())
            );
        names_col = names_col.child(name_row);
    }

    let gantt_area = kui_ui::div(ui)
        .w_full().px_pad(16.0)
        .flex_row().items_start().gap(14.0)
        .child(names_col)
        .child(
            kui_ui::div(ui).w(TRACK_W).h(rows_total_h).relative().flex_none()
                .child(kui_ui::canvas_el(ui, TRACK_W, rows_total_h, gantt_dl.vertices))
                .child(tags_overlay)
        );

    // Finish pills (`Plan 2:55` and `ETA 3:18`)
    let plan_frac = spring_val(ui, kui_ui::eid_child(base_eid, "plan-f"), pf_f / smooth_range_ms, 0.28, rm);
    let eta_frac = spring_val(ui, kui_ui::eid_child(base_eid, "eta-f"), ef_f / smooth_range_ms, 0.28, rm);
    let show_eta = (finish_diff_ms >= 2000 || finish_diff_ms <= -2000) && (eta_frac - plan_frac > 0.02 || plan_frac - eta_frac > 0.02);

    var plan_lbl: u8[..24] = [];
    plan_lbl.append(kui::tr(ui, "Plan ", "计划 "));
    plan_lbl.append(format_plan_ms(planned_finish));

    var eta_lbl: u8[..24] = [];
    eta_lbl.append(kui::tr(ui, "ETA ", "预计 "));
    eta_lbl.append(format_plan_ms(projected_finish));

    var plan_pill_x = (plan_frac - (if show_eta && eta_frac > plan_frac { 0.14 } else { 0.05 })) * TRACK_W;
    if plan_pill_x < 0.0 { plan_pill_x = 0.0; }
    if plan_pill_x > TRACK_W - 84.0 { plan_pill_x = TRACK_W - 84.0; }

    var finish_track = kui_ui::div(ui).w(TRACK_W).h(26.0).relative().flex_none()
        .child(
            kui_ui::div(ui).absolute().top(3.0).left(plan_pill_x).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, plan_lbl).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
        );

    if show_eta {
        var eta_pill_x = eta_frac * TRACK_W;
        if eta_pill_x < 10.0 { eta_pill_x = 10.0; }
        if eta_pill_x > TRACK_W - 76.0 { eta_pill_x = TRACK_W - 76.0; }
        let is_late = finish_diff_ms > 0;
        finish_track = finish_track.child(
            kui_ui::div(ui).absolute().top(3.0).left(eta_pill_x).h(20.0).px_pad(6.0).rounded(5.0)
                .bg(if is_late { over_bg } else { p.green_soft })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, eta_lbl).text_size(11.0).font_medium().text_color(if is_late { over_ink } else { p.green_ink }).whitespace_nowrap())
        );
    }

    let finish_strip = kui_ui::div(ui).w_full().h(26.0).px_pad(16.0)
        .flex_row().items_center().gap(14.0)
        .child(kui_ui::div(ui).w(NAME_COL_W).flex_none())
        .child(finish_track);

    // Legend swatches
    var ghost_sw_dl = kui_ui::DrawList { .. };
    draw_dashed_rect(ghost_sw_dl, 0.0, 0.0, 14.0, 8.0, ghost_c);

    let replay_btn = kui_ui::div(ui)
        .id_u64(replay_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(24.0).px_pad(8.0).rounded(6.0)
        .hover_bg(p.hover)
        .cursor_pointer()
        .flex_none()
        .flex_row().items_center().gap(4.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重放")).text_size(11.5).text_color(p.muted).whitespace_nowrap());

    let footer = kui_ui::div(ui)
        .w_full().h(40.0).px_pad(16.0)
        .border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::canvas_el(ui, 14.0, 8.0, ghost_sw_dl.vertices).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "计划窗口")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).w(14.0).h(8.0).rounded(2.5).bg(actual_bg).border_1().border_color(actual_edge).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Actual", "实际执行")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).w(14.0).h(8.0).rounded(2.5).bg(over_bg).border_1().border_color(over_edge).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Over plan", "超出计划")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(replay_btn);

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(756.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(axis_bar)
        .child(gantt_area)
        .child(finish_strip);

    // Optional step variance inspector drawer
    if open_idx >= 0 && open_idx < n_rows {
        let st_i = steps[open_idx];
        let r_i = rows[open_idx];

        var p_win: u8[..40] = [];
        p_win.append(format_plan_ms(r_i.plan_start_ms));
        p_win.append(" – ");
        p_win.append(format_plan_ms(r_i.plan_end_ms));
        p_win.append(" (");
        p_win.append(format_plan_ms(st_i.plan_ms));
        p_win.append(")");

        var a_win: u8[..40] = [];
        a_win.append(format_plan_ms(r_i.actual_start_ms));
        a_win.append(" – ");
        a_win.append(format_plan_ms(r_i.actual_end_ms));
        a_win.append(" (");
        a_win.append(format_plan_ms(r_i.actual_end_ms - r_i.actual_start_ms));
        a_win.append(")");

        var c_str: u8[..32] = [];
        c_str.append(fmt_usd2(st_i.actual_cost));
        c_str.append(" / ");
        c_str.append(fmt_usd2(st_i.planned_cost));

        var dep_str: u8[..40] = [];
        if st_i.dep0 < 0 {
            dep_str.append(kui::tr(ui, "Root step", "根步骤"));
        } else {
            dep_str.append(steps[st_i.dep0].id);
            if st_i.dep1 >= 0 {
                dep_str.append(", ");
                dep_str.append(steps[st_i.dep1].id);
            }
        }

        var title_box = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        if r_i.status == PlanStepStatus.Done {
            title_box = title_box.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.5, p.green_ink));
        }
        title_box = title_box.child(kui_ui::text_el(ui, kui::tr(ui, st_i.title, st_i.title_zh)).text_size(12.5).font_semibold().text_color(p.strong).whitespace_nowrap());

        let insp = kui_ui::div(ui).w_full().px_pad(16.0).pb(8.0)
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).py_pad(10.0).rounded(9.0)
                    .bg(p.subtle).border_1().border_color(p.line)
                    .flex_row().items_center().justify_between().gap(12.0)
                    .child(title_box)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(14.0)
                            .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "PLANNED", "计划窗口")).text_size(9.5).text_color(p.muted)).child(kui_ui::text_el(ui, p_win).text_size(11.5).text_color(p.ink).whitespace_nowrap()))
                            .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "ACTUAL / ETA", "实际 / 预计")).text_size(9.5).text_color(p.muted)).child(kui_ui::text_el(ui, a_win).text_size(11.5).text_color(p.ink).whitespace_nowrap()))
                            .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "COST", "费用")).text_size(9.5).text_color(p.muted)).child(kui_ui::text_el(ui, c_str).text_size(11.5).text_color(p.ink).whitespace_nowrap()))
                            .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "DEPENDS ON", "前置依赖")).text_size(9.5).text_color(p.muted)).child(kui_ui::text_el(ui, dep_str).text_size(11.5).text_color(p.text).whitespace_nowrap()))
                    )
            );
        card = card.child(insp);
    }

    card = card.child(footer);

    kui_ui::div(ui)
        .w_full()
        .py_pad(12.0)
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_plan_vs_actual(ui, "plan-vs-actual-demo")
}
