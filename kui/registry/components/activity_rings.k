// Host-controlled daily goals, animated as concentric tick rings.
// Direct pure-K port of upstream KUI `registry/src/components/activity_rings.rs`
// and `apps/story/src/extra_story/charts.rs` ("activity-rings").

namespace kui_activity_rings;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct ActivityGoal {
    id: u8[..32],
    label: u8[..64],
    unit: u8[..32],
    goal: f32,
    color: kgpui::Hsla,
}

fn goal(id: const u8[:], label: const u8[:], goal_val: f32, unit: const u8[:], color: kgpui::Hsla) -> ActivityGoal {
    var gid: u8[..32] = [];
    gid.append(id);
    var gl: u8[..64] = [];
    gl.append(label);
    var gu: u8[..32] = [];
    gu.append(unit);
    return ActivityGoal { id: gid, label: gl, unit: gu, goal: goal_val, color: color };
}

struct ActivityDay {
    id: u8[..32],
    label: u8[..32],
    values: f32[3],
}

fn day(id: const u8[:], label: const u8[:], v0: f32, v1: f32, v2: f32) -> ActivityDay {
    var did: u8[..32] = [];
    did.append(id);
    var dlbl: u8[..32] = [];
    dlbl.append(label);
    return ActivityDay { id: did, label: dlbl, values: [max(0.0, v0), max(0.0, v1), max(0.0, v2)] };
}

struct ActivityRings {
    id: u8[..64],
    title: u8[..96],
    goals: ActivityGoal[..4],
    days: ActivityDay[..14],
    surface: bool,
}

fn new(id: const u8[:], title: const u8[:], goals: ActivityGoal[..4], days: ActivityDay[..14], surface: bool = true) -> ActivityRings {
    var aid: u8[..64] = [];
    aid.append(id);
    var at: u8[..96] = [];
    at.append(title);
    return ActivityRings { id: aid, title: at, goals: goals, days: days, surface: surface };
}

fn paint_main_dial(
    ui: kui_ui::Ui&,
    dial_size: f32,
    colors: const kgpui::Hsla[:],
    progs: const f32[:],
    highlighted: i64,
    p: kui::Paint,
    dial_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = dial_size * 0.5;
    let cy = dial_size * 0.5;
    let scale = dial_size / 220.0;
    let track_alpha: f32 = if dark { 0.14 } else { 0.12 };
    let tau: f32 = 6.2831853;
    let half_pi: f32 = 1.5707963;

    for idx in 0..colors.len {
        let outer_u: f32 = 106.0 - 20.0 * idx;
        if outer_u <= 20.0 { break; }
        let mid_u = outer_u - 6.5;
        let ticks_raw: i64 = (floor((tau * mid_u / 11.0) / 4.0 + 0.5) as i64) * 4;
        let ticks: i64 = max(4, ticks_raw);
        let outer = (outer_u - 1.0) * scale;
        let inner = (outer_u - 12.0) * scale;
        let alpha: f32 = if highlighted < 0 || highlighted == idx { 1.0 } else { 0.22 };
        let prog = progs[idx];

        for tick in 0..ticks {
            let turn: f32 = (tick as f32) / ticks;
            let ang = tau * turn;
            let ca = cos(ang);
            let sa = sin(ang);
            let p0 = kgpui::Point { x: cx + ca * inner, y: cy + sa * inner };
            let p1 = kgpui::Point { x: cx + ca * outer, y: cy + sa * outer };

            pb.reset();
            pb.move_to(p0);
            pb.line_to(p1);
            pb.stroke_into(dl, 2.2 * scale, p.ink.opacity(track_alpha * alpha), false);

            if prog * ticks > tick {
                pb.reset();
                pb.move_to(p0);
                pb.line_to(p1);
                pb.stroke_into(dl, 2.6 * scale, colors[idx].opacity(alpha), false);
            }
        }

        let extra = kui_ui::clamp01(prog - 1.0);
        if extra > 0.005 {
            let lap = (outer_u - 17.0) * scale;
            let steps: i64 = max(2, ceil(ticks * extra) as i64);
            pb.reset();
            for st in 0..steps + 1 {
                let turn: f32 = extra * ((st as f32) / steps);
                let ang = tau * turn;
                let pt = kgpui::Point { x: cx + cos(ang) * lap, y: cy + sin(ang) * lap };
                if st == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
            }
            pb.stroke_into(dl, 1.5 * scale, colors[idx].opacity(alpha), false);
        }

        // Radial pointer on midline at current progress
        let p_ang = -half_pi + tau * prog;
        let mid = mid_u * scale;
        let half_len = 5.5 * scale;
        let head = kgpui::Point { x: cx + cos(p_ang) * (mid - half_len), y: cy + sin(p_ang) * (mid - half_len) };
        let tail = kgpui::Point { x: cx + cos(p_ang) * (mid + half_len), y: cy + sin(p_ang) * (mid + half_len) };

        pb.reset();
        pb.move_to(head);
        pb.line_to(tail);
        pb.stroke_into(dl, 10.0 * scale, dial_bg, false);

        pb.reset();
        pb.move_to(head);
        pb.line_to(tail);
        pb.stroke_into(dl, 6.0 * scale, p.ink, false);
    }

    return kui_ui::canvas_el(ui, dial_size, dial_size, dl.vertices);
}

fn paint_mini_rings(
    ui: kui_ui::Ui&,
    sz: f32,
    colors: const kgpui::Hsla[:],
    shares: const f32[:],
    ink: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = sz * 0.5;
    let cy = sz * 0.5;
    let scale = sz / 32.0;
    let track_alpha: f32 = if dark { 0.14 } else { 0.12 };
    let tau: f32 = 6.2831853;

    for r in 0..colors.len {
        let radius: f32 = (14.0 - 4.5 * r) * scale;
        pb.reset();
        pb.add_circle(cx, cy, radius, 28);
        pb.stroke_into(dl, 2.8 * scale, ink.opacity(track_alpha), true);

        let sh = kui_ui::clamp01(shares[r]);
        if sh > 0.005 {
            pb.reset();
            pb.add_arc(cx, cy, radius, 0.0, tau * sh, max(4, (28.0 * sh) as i64));
            pb.stroke_into(dl, 2.8 * scale, colors[r], false);
        }
    }
    return kui_ui::canvas_el(ui, sz, sz, dl.vertices);
}

fn render(ar: const ActivityRings&, ui: kui_ui::Ui&, selected_day: i64&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let dark = p.panel.l < 0.5;

    let root_eid = kui_ui::eid_hash(ar.id);
    let ng = ar.goals.len;
    let nd = ar.days.len;

    var cur_day = selected_day;
    if nd > 0 {
        if cur_day < 0 { cur_day = nd - 1; }
        if cur_day >= nd { cur_day = nd - 1; }
    } else {
        cur_day = 0;
    }

    // Active (clicked) goal stored in root_eid.int_val (-1 = none)
    var active_goal: i64 = -1;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
        }
        active_goal = st.int_val;
    }

    // Process day clicks & goal clicks/hovers
    let day_base = kui_ui::eid_child(root_eid, "activity-day");
    for di in 0..nd {
        if ui.was_clicked(kui_ui::eid_index(day_base, di)) {
            cur_day = di;
        }
    }
    selected_day = cur_day;

    let goal_base = kui_ui::eid_child(root_eid, "activity-goal");
    var hovered_goal: i64 = -1;
    for gi in 0..ng {
        let geid = kui_ui::eid_index(goal_base, gi);
        if ui.is_hovered(geid) { hovered_goal = gi; }
        if ui.was_clicked(geid) {
            active_goal = if active_goal == gi { -1 } else { gi };
        }
    }

    // Hit-test concentric rings on the main dial
    let visual_eid = kui_ui::eid_child(root_eid, "visual");
    let vis_bounds = ui.bounds_of(visual_eid);
    if vis_bounds.size.width > 1.0 && vis_bounds.size.height > 1.0 {
        let mx = ui.mouse_pos.x - vis_bounds.origin.x - vis_bounds.size.width * 0.5;
        let my = ui.mouse_pos.y - vis_bounds.origin.y - vis_bounds.size.height * 0.5;
        let dist = sqrt(mx * mx + my * my);
        let min_dim = min(vis_bounds.size.width, vis_bounds.size.height);
        if ui.is_hovered(visual_eid) {
            for gi in 0..ng {
                let outer: f32 = 106.0 - 20.0 * gi;
                let mid = (outer - 6.5) * min_dim / 220.0;
                if mid >= 8.0 && abs(dist - mid) <= 8.0 {
                    hovered_goal = gi;
                    if ui.was_clicked(visual_eid) {
                        active_goal = if active_goal == gi { -1 } else { gi };
                    }
                    break;
                }
            }
        }
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = active_goal;
    }

    let highlighted: i64 = if hovered_goal >= 0 { hovered_goal } else { active_goal };

    // Animate per-ring progress slides
    let ring_base = kui_ui::eid_child(root_eid, "ring-slide");
    var colors: kgpui::Hsla[..4] = [];
    var progs: f32[..4] = [];
    var sum_clamped: f32 = 0.0;
    for gi in 0..ng {
        let gval = ar.goals[gi].goal;
        let cur_v: f32 = if nd > 0 && gi < 3 { ar.days[cur_day].values[gi] } else { 0.0 };
        let target: f32 = if gval > 0.0 { kui_ui::clampf(cur_v / gval, 0.0, 2.0) } else { 0.0 };
        sum_clamped = sum_clamped + kui_ui::clamp01(target);

        let reid = kui_ui::eid_index(ring_base, gi);
        var shown_p = target;
        {
            let st .= ui.state_of(reid);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide = kui_ui::slide_new(if reduced { target } else { target });
            } else if abs(st.primary_slide.to - target) > 0.001 {
                st.primary_slide.duration(target, 0.4, reduced);
            }
            let pv, act = st.primary_slide.value(reduced);
            shown_p = kui_ui::clampf(pv, 0.0, 2.0);
            if act { ui.request_animation_frame(); }
        }
        colors.push(ar.goals[gi].color);
        progs.push(shown_p);
    }

    let mean_pct: i64 = if ng > 0 { ((sum_clamped / ng) * 100.0 + 0.5) as i64 } else { 0 };
    let compact = ui.viewport_w < 540.0;
    let dial_size: f32 = if compact { 184.0 } else { 216.0 };
    let center_size: f32 = if compact { 30.0 } else { 36.0 };
    let swatch_h: f32 = if compact { 30.0 } else { 32.0 };
    let dial_bg = if ar.surface { p.panel } else { p.stage };
    let active_bg = if dark { p.tray } else if ar.surface { p.stage } else { p.panel };

    let dial_canvas = paint_main_dial(ui, dial_size, colors, progs, highlighted, p, dial_bg, dark);

    var center_num: u8[>..] = [];
    var center_unit: u8[>..] = [];
    var center_sub: u8[>..] = [];
    if highlighted >= 0 && highlighted < ng {
        let v: f32 = if nd > 0 && highlighted < 3 { ar.days[cur_day].values[highlighted] } else { 0.0 };
        format(center_num, (v + 0.5) as i64);
        center_unit.append(ar.goals[highlighted].unit);
        center_sub.append(ar.goals[highlighted].label);
    } else {
        format(center_num, mean_pct);
        center_unit.append("%");
        center_sub.append(kui::tr(ui, "of goals", "目标"));
    }

    let visual = kui_ui::div(ui)
        .id_u64(visual_eid)
        .relative()
        .flex_none()
        .size(dial_size)
        .cursor_pointer()
        .child(dial_canvas)
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_col()
                .items_center()
                .justify_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .gap(2.0)
                        .child(
                            kui_ui::text_el(ui, center_num)
                                .text_size(center_size)
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, center_unit)
                                .pb(3.0)
                                .text_size(14.0)
                                .text_color(p.secondary)
                        )
                )
                .child(
                    kui_ui::text_el(ui, center_sub)
                        .text_size(12.0)
                        .text_color(p.secondary)
                )
        );

    var legend = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(2.0);
    if compact { legend = legend.w_full(); }

    for gi in 0..ng {
        let geid = kui_ui::eid_index(goal_base, gi);
        let cur_v: f32 = if nd > 0 && gi < 3 { ar.days[cur_day].values[gi] } else { 0.0 };
        let gval = ar.goals[gi].goal;
        let pct: i64 = if gval > 0.0 { ((cur_v / gval) * 100.0 + 0.5) as i64 } else { 0 };
        var sub_txt: u8[>..] = [];
        format(sub_txt, (cur_v + 0.5) as i64, " / ", (gval + 0.5) as i64, " ", ar.goals[gi].unit);
        var pct_txt: u8[>..] = [];
        format(pct_txt, pct, "%");

        let is_hi = highlighted == gi;
        let is_dim = highlighted >= 0 && highlighted != gi;
        let row_bg = if is_hi || ui.is_hovered(geid) { active_bg } else { kui_ui::transparent_black() };

        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(geid)
                .w_full()
                .px_pad(12.0)
                .py_pad(10.0)
                .rounded(r_surf)
                .bg(row_bg)
                .opacity(if is_dim { 0.5 } else { 1.0 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui_ui::div(ui).flex_none().w(3.0).h(swatch_h).rounded(2.0).bg(ar.goals[gi].color))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(
                            kui_ui::text_el(ui, ar.goals[gi].label)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, sub_txt)
                                .text_size(12.0)
                                .text_color(p.secondary)
                        )
                )
                .child(
                    kui_ui::text_el(ui, pct_txt)
                        .flex_none()
                        .text_size(14.0)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        );
    }

    var week = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(2.0);
    for di in 0..nd {
        let deid = kui_ui::eid_index(day_base, di);
        var shares: f32[..4] = [];
        for gi in 0..ng {
            let gval = ar.goals[gi].goal;
            let v: f32 = if gi < 3 { ar.days[di].values[gi] } else { 0.0 };
            shares.push(if gval > 0.0 { kui_ui::clamp01(v / gval) } else { 0.0 });
        }
        let mini = paint_mini_rings(ui, 30.0, colors, shares, p.ink, dark);
        let is_sel = cur_day == di;
        let bdr = if is_sel {
            if dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line }
        } else {
            kui_ui::transparent_black()
        };
        var lbl_el = kui_ui::text_el(ui, ar.days[di].label)
            .text_size(12.0)
            .text_color(if is_sel || ui.is_hovered(deid) { p.ink } else { p.secondary })
            .whitespace_nowrap();
        if is_sel { lbl_el = lbl_el.font_medium(); }

        week = week.child(
            kui_ui::div(ui)
                .id_u64(deid)
                .flex_1()
                .min_w(44.0)
                .pt(8.0)
                .pb(6.0)
                .rounded(r_surf)
                .border_1()
                .border_color(bdr)
                .bg(if is_sel { active_bg } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_col()
                .items_center()
                .gap(4.0)
                .child(mini)
                .child(lbl_el)
        );
    }

    var body = if compact {
        kui_ui::div(ui).w_full().flex_col().items_center().gap(20.0)
    } else {
        kui_ui::div(ui).w_full().flex_row().items_center().justify_center().gap(28.0)
    };
    body = body.child(visual).child(legend);

    var root = kui_ui::div(ui)
        .id(ar.id)
        .w_full()
        .max_w(608.0)
        .flex_col()
        .gap(20.0);
    if ar.surface {
        root = root
            .p(16.0)
            .rounded(r_surf)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .child(
                kui_ui::text_el(ui, ar.title)
                    .text_size(15.0)
                    .font_medium()
                    .text_color(p.ink)
            );
    }
    root = root.child(body).child(week);
    if nd == 0 {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, "No activity yet", "暂无活动数据"))
                .text_size(13.0)
                .text_color(p.secondary)
        );
    }
    return root;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let state_eid = kui_ui::eid_hash("activity-rings-demo-state");

    var sel_day: i64 = 6;
    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 6;
        }
        sel_day = st.int_val;
    }

    let b0_eid = kui_ui::eid_hash("activity-log-0");
    let b1_eid = kui_ui::eid_hash("activity-log-1");
    let b2_eid = kui_ui::eid_hash("activity-log-2");
    let reset_eid = kui_ui::eid_hash("activity-reset");

    let reset_clicked = ui.was_clicked(reset_eid);
    let inc0 = ui.was_clicked(b0_eid);
    let inc1 = ui.was_clicked(b1_eid);
    let inc2 = ui.was_clicked(b2_eid);

    let day_ids: const u8[:][7] = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
    let day_en: const u8[:][7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    let day_zh: const u8[:][7] = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"];
    let base_v0: f32[7] = [180.0, 120.0, 180.0, 165.0, 95.0, 60.0, 130.0];
    let base_v1: f32[7] = [1200.0, 860.0, 1200.0, 1190.0, 540.0, 300.0, 940.0];
    let base_v2: f32[7] = [32.0, 40.0, 18.0, 40.0, 26.0, 40.0, 22.0];

    let day_bonus_base = kui_ui::eid_child(state_eid, "bonus");
    var days: ActivityDay[..14] = [];
    for di in 0..7 {
        let beid0 = kui_ui::eid_index(day_bonus_base, di * 2);
        let beid1 = kui_ui::eid_index(day_bonus_base, di * 2 + 1);
        var add0: f32 = 0.0;
        var add1: f32 = 0.0;
        var add2: f32 = 0.0;
        {
            let s0 .= ui.state_of(beid0);
            if reset_clicked { s0.float_val = 0.0; s0.float_val2 = 0.0; }
            if di == sel_day {
                if inc0 { s0.float_val = s0.float_val + 25.0; }
                if inc1 { s0.float_val2 = s0.float_val2 + 250.0; }
            }
            add0 = s0.float_val;
            add1 = s0.float_val2;
        }
        {
            let s1 .= ui.state_of(beid1);
            if reset_clicked { s1.float_val = 0.0; }
            if di == sel_day && inc2 { s1.float_val = s1.float_val + 10.0; }
            add2 = s1.float_val;
        }
        days.push(day(
            day_ids[di],
            kui::tr(ui, day_en[di], day_zh[di]),
            base_v0[di] + add0,
            base_v1[di] + add1,
            base_v2[di] + add2,
        ));
    }

    var goals: ActivityGoal[..4] = [];
    goals.push(goal("deep", kui::tr(ui, "Deep work", "深度工作"), 180.0, kui::tr(ui, "min", "分钟"), kui_ui::rgb(0x6572e4)));
    goals.push(goal("writing", kui::tr(ui, "Writing", "写作"), 1200.0, kui::tr(ui, "words", "字"), kui_ui::rgb(0xeb992e)));
    goals.push(goal("reading", kui::tr(ui, "Reading", "阅读"), 40.0, kui::tr(ui, "pages", "页"), kui_ui::rgb(0x5da37f)));

    let ar = new("activity-rings", kui::tr(ui, "Activity rings", "活动圆环"), goals, days, false);
    let chart_el = render(ar, ui, sel_day);

    {
        let st .= ui.state_of(state_eid);
        st.int_val = sel_day;
    }

    let controls = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .justify_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(b0_eid)
                .flex_none()
                .h(32.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(b0_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Clock, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "25 min", "25 分钟")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(b1_eid)
                .flex_none()
                .h(32.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(b1_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Edit, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "250 words", "250 字")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(b2_eid)
                .flex_none()
                .h(32.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(b2_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Book, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "10 pages", "10 页")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(reset_eid)
                .flex_none()
                .size(32.0)
                .rounded(r_surf)
                .bg(if ui.is_hovered(reset_eid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(516.0)
                .flex_col()
                .gap(12.0)
                .child(chart_el)
                .child(controls)
        );
}
