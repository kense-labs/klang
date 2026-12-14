// RadarChart — Interactive 6-axis radial comparison chart with rival switcher, axis inspection tooltip, and focusable legend.
// Source-to-source pure-K port of KUI registry/src/components/radar_chart.rs & extra_story/charts.rs.

namespace kui_radar_chart;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

struct RadarAxis {
    id: const u8[:],
    label: const u8[:],
}

struct RadarProfile {
    id: const u8[:],
    label: const u8[:],
    values: f32[6],
    color: kgpui::Hsla,
}

struct RadarChart {
    id_str: const u8[:],
    title: const u8[:],
    meta: const u8[:] = "",
    rival_idx: i64 = 0,
    focused_profile: i64 = -1,
    pinned_axis: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:], meta: const u8[:] = "") -> RadarChart {
    RadarChart { id_str: id, title: title, meta: meta, rival_idx: 0, focused_profile: -1, pinned_axis: -1 }
}

fn axis_angle(i: i64, n: i64) -> f32 {
    i * (TAU as f32) / max(1, n)
}

fn stage_point(cx: f32, cy: f32, i: i64, n: i64, r: f32) -> f32, f32 {
    let a = axis_angle(i, n);
    return cx + sin(a) * r, cy - cos(a) * r;
}

fn format_minus_diff(diff: f32) -> u8[>..] {
    let v = round(diff) as i64;
    if v < 0 { return str("−", -v); }
    str(v)
}

fn render_radar(
    rc: RadarChart&,
    ui: kui_ui::Ui&,
    axes: const RadarAxis[:],
    profiles: const RadarProfile[:],
    rivals: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let base = kui_ui::eid_hash(rc.id_str);
    let stage_id = kui_ui::eid_child(base, "stage");

    for i in 0..rivals.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "riv"), i);
        if ui.was_clicked(rid) {
            rc.rival_idx = i;
        }
    }

    for s in 0..profiles.len {
        let kid = kui_ui::eid_index(kui_ui::eid_child(base, "key"), s);
        if ui.was_clicked(kid) {
            rc.focused_profile = if rc.focused_profile == s { -1 } else { s };
        }
    }

    let n = axes.len;
    let stage_w: f32 = 440.0;
    let stage_h: f32 = 340.0;
    let cx = stage_w * 0.5;
    let cy = stage_h * 0.5;
    let max_r: f32 = 114.0;

    var hovered_axis: i64 = -1;
    for i in 0..n {
        let aid = kui_ui::eid_index(kui_ui::eid_child(base, "ax"), i);
        if ui.is_hovered(aid) { hovered_axis = i; }
        if ui.was_clicked(aid) {
            rc.pinned_axis = if rc.pinned_axis == i { -1 } else { i };
        }
    }

    let sb = ui.bounds_of(stage_id);
    if n >= 3 && sb.size.width > 10.0 && sb.size.height > 10.0 && (ui.is_hovered(stage_id) || ui.was_clicked(stage_id)) {
        let dx = (ui.mouse_pos.x - sb.origin.x) - cx;
        let dy = (ui.mouse_pos.y - sb.origin.y) - cy;
        let dist = sqrt(dx * dx + dy * dy);
        if dist >= 8.0 && dist <= max_r + 28.0 {
            var ang = atan2(dx, -dy);
            if ang < 0.0 { ang += TAU as f32; }
            let hit = (round((ang / (TAU as f32)) * n) as i64) % n;
            if ui.was_clicked(stage_id) {
                rc.pinned_axis = if rc.pinned_axis == hit { -1 } else { hit };
            } else if hovered_axis < 0 {
                hovered_axis = hit;
            }
        }
    }
    let active_axis = if hovered_axis >= 0 { hovered_axis } else { rc.pinned_axis };

    // Build GPU vector polygon grid, spokes, profiles, and markers
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if n >= 3 {
        // 4 concentric rings (25 / 50 / 75 / 100)
        for level in 1..5 {
            let r_lvl = max_r * (level / 4.0);
            pb.reset();
            for i in 0..n {
                let px, py = stage_point(cx, cy, i, n, r_lvl);
                if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
            }
            pb.close();
            pb.stroke_into(dl, 1.0, p.line, false);
        }

        // Spokes
        for i in 0..n {
            let ex, ey = stage_point(cx, cy, i, n, max_r);
            let sc = if active_axis == i { p.ink.opacity(0.45) } else { p.line };
            pb.reset();
            pb.move_to(kui_ui::point(cx, cy));
            pb.line_to(kui_ui::point(ex, ey));
            pb.stroke_into(dl, if active_axis == i { 1.4 } else { 1.0 }, sc, false);
        }

        // Profiles (fill + 2px stroke)
        for slot in 0..profiles.len {
            let prof = profiles[slot];
            let is_on = rc.focused_profile == slot;
            let base_fill: f32 = if slot == 0 { 0.13 } else { 0.07 };
            let fill_a: f32 = if is_on { 0.22 } else { base_fill };
            let dim: f32 = if rc.focused_profile >= 0 && !is_on { 0.22 } else { 1.0 };

            pb.reset();
            for i in 0..n {
                let val = kui_ui::clampf(prof.values[min(5, i)], 0.0, 100.0);
                let px, py = stage_point(cx, cy, i, n, max_r * val / 100.0);
                if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
            }
            pb.close();
            pb.fill_into(dl, prof.color.opacity(fill_a * dim));

            pb.reset();
            for i in 0..n {
                let val = kui_ui::clampf(prof.values[min(5, i)], 0.0, 100.0);
                let px, py = stage_point(cx, cy, i, n, max_r * val / 100.0);
                if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
            }
            pb.close();
            pb.stroke_into(dl, 2.0, prof.color.opacity(dim), true);
        }

        // Active axis markers
        if active_axis >= 0 && active_axis < n {
            for slot in 0..profiles.len {
                let prof = profiles[slot];
                let val = kui_ui::clampf(prof.values[min(5, active_axis)], 0.0, 100.0);
                let mx, my = stage_point(cx, cy, active_axis, n, max_r * val / 100.0);
                pb.reset();
                pb.add_circle(mx, my, 5.5, 14);
                pb.fill_into(dl, p.panel);
                pb.reset();
                pb.add_circle(mx, my, 4.2, 14);
                pb.fill_into(dl, prof.color);
            }
        }
    }

    var stage = kui_ui::div(ui)
        .id_u64(stage_id)
        .role(kgpui::Role.Group)
        .aria_label(rc.title)
        .tab_index(0)
        .relative()
        .w(stage_w)
        .h(stage_h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices));

    // Spoke-end axis labels
    for i in 0..n {
        let aid = kui_ui::eid_index(kui_ui::eid_child(base, "ax"), i);
        let ang = axis_angle(i, n);
        let sa = sin(ang);
        let lx_raw = cx + sa * (max_r + 12.0);
        let ly_raw = cy - cos(ang) * (max_r + 14.0);
        let lw: f32 = if abs(sa) < 0.25 { 104.0 } else { 88.0 };
        let left_x = if abs(sa) < 0.25 {
            lx_raw - lw * 0.5
        } else if sa > 0.0 {
            lx_raw
        } else {
            lx_raw - lw
        };
        let on = active_axis == i;
        let op: f32 = if active_axis < 0 || on { 1.0 } else { 0.55 };

        var lbl_el = kui_ui::text_el(ui, axes[i].label)
            .text_size(12.0)
            .line_height(15.0)
            .text_color(if on { p.ink } else { p.secondary })
            .whitespace_nowrap();
        if abs(sa) < 0.25 {
            lbl_el = lbl_el.text_center();
        } else if sa < 0.0 {
            lbl_el = lbl_el.text_right();
        }

        stage = stage.child(
            kui_ui::div(ui)
                .id_u64(aid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .absolute()
                .left(max(0.0, min(stage_w - lw, left_x)))
                .top(max(0.0, min(stage_h - 18.0, ly_raw - 8.0)))
                .w(lw)
                .opacity(op)
                .cursor_pointer()
                .child(lbl_el),
        );
    }

    // Floating inspection tooltip (sorted descending with gap to leader)
    if active_axis >= 0 && active_axis < n && profiles.len > 0 {
        var order: i64[>..] = [];
        for s in 0..profiles.len { order.push(s); }
        for a in 0..order.len {
            for b in (a + 1)..order.len {
                if profiles[order[b]].values[min(5, active_axis)] > profiles[order[a]].values[min(5, active_axis)] {
                    let tmp = order[a];
                    order[a] = order[b];
                    order[b] = tmp;
                }
            }
        }
        let best_v = profiles[order[0]].values[min(5, active_axis)];
        let sx, sy = stage_point(cx, cy, active_axis, n, max_r);
        let tip_w: f32 = 178.0;
        let tip_h: f32 = 84.0;
        let tip_x = if sx + 14.0 + tip_w <= stage_w - 6.0 {
            sx + 14.0
        } else {
            max(6.0, sx - 14.0 - tip_w)
        };
        let tip_y = max(6.0, min(stage_h - tip_h - 6.0, sy - tip_h * 0.5));

        var tip = kui_ui::div(ui)
            .absolute()
            .left(tip_x)
            .top(tip_y)
            .w(tip_w)
            .px_pad(12.0)
            .py_pad(9.0)
            .rounded(12.0)
            .bg(p.tray)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .flex_col()
            .gap(4.0)
            .child(kui_ui::text_el(ui, axes[active_axis].label).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

        for rank in 0..order.len {
            let slot = order[rank];
            let prof = profiles[slot];
            let val = prof.values[min(5, active_axis)];
            let gap_str: u8[>..] = if rank > 0 { format_minus_diff(val - best_v) } else { str("") };
            tip = tip.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(prof.color).flex_none())
                    .child(kui_ui::text_el(ui, prof.label).flex_1().min_w(0.0).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(round(val) as i64)).flex_none().text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, gap_str).flex_none().w(26.0).text_right().text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap()),
            );
        }
        stage = stage.child(tip);
    }

    // Rival city selector pills
    let track_bg = if dark { p.tray } else { p.stage };
    var rival_bar = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .flex_none()
        .p(3.0)
        .rounded(rad)
        .bg(track_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for i in 0..rivals.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "riv"), i);
        let sel = rc.rival_idx == i;
        rival_bar = rival_bar.child(
            kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(max(4.0, rad - 2.0))
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, rivals[i])
                        .text_size(12.5)
                        .font_medium()
                        .text_color(if sel { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    // Legend keys toggle focus on one profile
    var legend = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(6.0);
    for slot in 0..profiles.len {
        let kid = kui_ui::eid_index(kui_ui::eid_child(base, "key"), slot);
        let pressed = rc.focused_profile == slot;
        let dimmed = rc.focused_profile >= 0 && !pressed;
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(kid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(30.0)
                .px_pad(10.0)
                .rounded_full()
                .bg(if pressed { p.ink.opacity(0.06) } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .opacity(if dimmed { 0.48 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).w(14.0).h(2.5).rounded(2.0).bg(profiles[slot].color).flex_none())
                .child(
                    kui_ui::text_el(ui, profiles[slot].label)
                        .text_size(13.0)
                        .text_color(if pressed { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    var heading = kui_ui::div(ui)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, rc.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if rc.meta.len > 0 {
        heading = heading.child(kui_ui::text_el(ui, rc.meta).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(522.0)
        .p(22.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .items_center()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_start()
                .gap(10.0)
                .child(heading)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Compare with", "对比城市")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                        .child(rival_bar),
                ),
        )
        .child(stage)
        .child(legend)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:radar-chart");
    var rival: i64 = 0;
    var focused: i64 = -1;
    var pinned: i64 = -1;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            rival = max(0, min(2, r.int_val & 3));
            focused = ((r.int_val >> 2) & 3) - 1;
            pinned = ((r.int_val >> 4) & 15) - 1;
        }
    }

    let axes: RadarAxis[6] = [
        RadarAxis { id: "talent", label: kui::tr(ui, "Talent pool", "人才库") },
        RadarAxis { id: "cost", label: kui::tr(ui, "Affordability", "成本") },
        RadarAxis { id: "transit", label: kui::tr(ui, "Transit", "交通") },
        RadarAxis { id: "time", label: kui::tr(ui, "Time zone fit", "时区契合") },
        RadarAxis { id: "life", label: kui::tr(ui, "Quality of life", "生活质量") },
        RadarAxis { id: "tax", label: kui::tr(ui, "Tax climate", "税务环境") },
    ];
    let rivals: (const u8[:])[3] = [
        kui::tr(ui, "Berlin", "柏林"),
        kui::tr(ui, "Toronto", "多伦多"),
        kui::tr(ui, "Austin", "奥斯汀"),
    ];
    let v_berlin: f32[6] = [86.0, 58.0, 92.0, 80.0, 78.0, 46.0];
    let v_toronto: f32[6] = [81.0, 42.0, 64.0, 72.0, 82.0, 55.0];
    let v_austin: f32[6] = [74.0, 54.0, 26.0, 60.0, 71.0, 84.0];

    let rival_vals = if rival == 1 { v_toronto } else if rival == 2 { v_austin } else { v_berlin };
    let profiles: RadarProfile[2] = [
        RadarProfile {
            id: "baseline",
            label: kui::tr(ui, "Lisbon", "里斯本"),
            values: [64.0, 78.0, 71.0, 88.0, 86.0, 66.0],
            color: kui_ui::rgb(0x55adff),
        },
        RadarProfile {
            id: "rival",
            label: rivals[rival],
            values: rival_vals,
            color: kui_ui::rgb(0x9c37be),
        },
    ];

    var rc = new(
        "radar-chart-demo",
        kui::tr(ui, "Lisbon compared with", "里斯本对比"),
        kui::tr(ui, "Second office shortlist, scored out of 100", "第二办公室候选名单,满分 100 分"),
    );
    rc.rival_idx = rival;
    rc.focused_profile = focused;
    rc.pinned_axis = pinned;

    let el = render_radar(rc, ui, axes, profiles, rivals);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (rc.rival_idx & 3) | (((rc.focused_profile + 1) & 3) << 2) | (((rc.pinned_axis + 1) & 15) << 4);
    }
    el
}
