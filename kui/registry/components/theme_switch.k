// ThemeSwitch — Request a theme change with the bounds of the trigger.
// Supports Reveal, Eclipse, Split, and Rise full-stage transitions.
// Source-to-source pure-K port of KUI registry/src/components/theme_switch.rs & family_story.rs.

namespace kui_theme_switch;

import std;
import math;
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
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum ThemeTransition {
    Reveal,
    Eclipse,
    Split,
    Rise,
}

struct ThemeChange {
    next: kui::ThemeMode,
    mode: ThemeTransition,
    trigger: kui_ui::Bounds,
}

struct ThemeSwitch {
    id_str: const u8[:],
    transition: ThemeTransition = ThemeTransition.Reveal,
    show_label: bool = true,
    accessible_label: const u8[:] = "",
    requested: bool = false,
    request: ThemeChange = ThemeChange {next:kui::ThemeMode.Light,mode:ThemeTransition.Reveal,trigger:kui_ui::Bounds {}},
}

fn new(
    id: const u8[:],
    transition: ThemeTransition = ThemeTransition.Reveal,
    show_label: bool = true,
) -> ThemeSwitch {
    ThemeSwitch {
        id_str: id,
        transition: transition,
        show_label: show_label,
        accessible_label: "",
    }
}

fn with_mode(ts: ThemeSwitch, mode: ThemeTransition) -> ThemeSwitch {
    ThemeSwitch { transition: mode, ..ts }
}

fn with_icon_only(ts: ThemeSwitch, icon_only: bool) -> ThemeSwitch {
    ThemeSwitch { show_label: !icon_only, ..ts }
}

fn with_accessible_label(ts: ThemeSwitch, label: const u8[:]) -> ThemeSwitch {
    ThemeSwitch { accessible_label: label, ..ts }
}

fn rot_xy(x: f32, y: f32, cx: f32, cy: f32, ang: f32) -> f32, f32 {
    let s = sin(ang);
    let c = cos(ang);
    return cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c;
}

// Draw Sun & Moon icons sharing one 20x20 pivot with independent rotation, optical scale, and opacity.
fn render_sun_moon_pivot(
    ui: kui_ui::Ui&,
    t: f32,
    icon_size: f32,
    is_reveal: bool,
    ink: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let box_sz: f32 = 20.0;
    let offset = (box_sz - icon_size) * 0.5;
    let sc = icon_size / 24.0;

    // Sun (rotates +t * PI/6, scales 1 - 0.3*t, fades out)
    let sun_a = 1.0 - t;
    if sun_a > 0.01 {
        let sun_ang = t * (PI / 6.0);
        let sun_scale = 1.0 - 0.3 * t;
        let sun_col = ink.opacity(sun_a);
        let sw = max(1.2, 1.75 * sun_scale * sc);

        // Sun core circle (radius 5 at (12,12))
        pb.reset();
        for i in 0..24 {
            let a: f32 = i * TAU / 24.0;
            let gx = 12.0 + 5.0 * cos(a) * sun_scale;
            let gy = 12.0 + 5.0 * sin(a) * sun_scale;
            let px_s = offset + gx * sc;
            let py_s = offset + gy * sc;
            if i == 0 { pb.move_to(kgpui::Point { x: px_s, y: py_s }); }
            else { pb.line_to(kgpui::Point { x: px_s, y: py_s }); }
        }
        pb.close();
        pb.stroke_into(dl, sw, sun_col, true);

        // 8 Sun rays
        for i in 0..8 {
            let ra = i * (PI * 0.25) + sun_ang;
            let r0 = 8.0 * sun_scale;
            let r1 = 10.6 * sun_scale;
            let x0 = offset + (12.0 + r0 * cos(ra)) * sc;
            let y0 = offset + (12.0 + r0 * sin(ra)) * sc;
            let x1 = offset + (12.0 + r1 * cos(ra)) * sc;
            let y1 = offset + (12.0 + r1 * sin(ra)) * sc;
            pb.reset();
            pb.move_to(kgpui::Point { x: x0, y: y0 });
            pb.line_to(kgpui::Point { x: x1, y: y1 });
            pb.stroke_into(dl, sw, sun_col, true);
        }
    }

    // Moon (rotates -PI/6 * (1-t), scales (0.7 + 0.3*t) * (1.08 if Reveal else 1.0), fades in)
    if t > 0.01 {
        let moon_ang = -(PI / 6.0) * (1.0 - t);
        let reveal_mul: f32 = if is_reveal { 1.0 + 0.08 * t } else { 1.0 };
        let moon_scale = (0.7 + 0.3 * t) * reveal_mul;
        let moon_col = ink.opacity(t);
        let sw = max(1.2, 1.75 * moon_scale * sc);

        let mx: f32[18] = [17.0, 20.0, 22.0, 21.0, 18.0, 14.0, 10.0, 6.0, 3.0, 2.0, 3.0, 6.0, 10.0, 9.0, 9.0, 11.0, 14.0, 17.0];
        let my: f32[18] = [16.0, 15.0, 13.0, 17.0, 20.0, 22.0, 22.0, 20.0, 17.0, 12.0, 8.0, 4.0, 2.0, 5.0, 9.0, 13.0, 15.0, 16.0];
        pb.reset();
        for i in 0..18 {
            let rx, ry = rot_xy(mx[i], my[i], 12.0, 12.0, moon_ang);
            let gx = 12.0 + (rx - 12.0) * moon_scale;
            let gy = 12.0 + (ry - 12.0) * moon_scale;
            let px_m = offset + gx * sc;
            let py_m = offset + gy * sc;
            if i == 0 { pb.move_to(kgpui::Point { x: px_m, y: py_m }); }
            else { pb.line_to(kgpui::Point { x: px_m, y: py_m }); }
        }
        pb.stroke_into(dl, sw, moon_col, true);
    }

    kui_ui::canvas_el(ui, box_sz, box_sz, dl.vertices)
}

fn render(ts: ThemeSwitch&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let eid = kui_ui::eid_hash(ts.id_str);
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    ts.requested = ui.was_clicked(eid);
    ts.request = ThemeChange {
        next: if dark { kui::ThemeMode.Light } else { kui::ThemeMode.Dark },
        mode: ts.transition,
        trigger: ui.bounds_of(eid),
    };
    let rm = kui::disabled_motion() || ui.reduced_motion;
    // A host reversing a wipe can move the icon before changing the page theme.
    let target_dark = if ui.theme_intent.len > 0 { ui.theme_intent == "dark" } else { dark };
    let dest: f32 = if target_dark { 1.0 } else { 0.0 };
    let hovered = ui.is_hovered(eid);
    let pressed = ui.control_pressed(eid);

    var t: f32 = dest;
    var depression: f32 = 0.0;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(dest);
            st.press_slide = kui_ui::slide_snappy(0.0);
        }
        st.primary_slide.set(dest, rm);
        st.press_slide.set(if pressed { 1.0 } else { 0.0 }, rm);
        let tv, ta = st.primary_slide.value(rm);
        let pv, pa = st.press_slide.value(rm);
        t = kui_ui::clamp01(tv);
        depression = kui_ui::clamp01(pv);
        if ta || pa { ui.request_animation_frame(); }
    }

    let light = kui::paint_for_mode(kui::ThemeMode.Light);
    let night = kui::paint_for_mode(kui::ThemeMode.Dark);
    let panel = light.panel.blend(night.panel.opacity(t));
    let ink = light.ink.blend(night.ink.opacity(t));
    let line = light.line.blend(night.line.opacity(t));
    let sec = light.secondary.blend(night.secondary.opacity(t));
    let focus = kui::theme_global().tokens.colors.focus_outline;
    let r = kui::surface_radius();

    let icon_only = !ts.show_label;
    let icon_size: f32 = if ts.transition == ThemeTransition.Reveal && !icon_only { 18.0 } else { 16.0 };
    let aria_lbl: const u8[:] = if ts.accessible_label.len > 0 {
        ts.accessible_label
    } else if dark {
        kui::tr(ui, "Switch to light mode", "切换至浅色")
    } else {
        kui::tr(ui, "Switch to dark mode", "切换至深色")
    };

    let bg_card = panel.blend(ink.opacity(depression * 0.07));
    let bc_card = if hovered { sec.opacity(0.55) } else { line };
    let btn_h: f32 = if icon_only { 38.0 } else { 36.0 };

    let bg_plate = kui_ui::div(ui)
        .absolute()
        .top(depression).right(depression).bottom(depression).left(depression)
        .rounded(r)
        .border_1().border_color(bc_card)
        .bg(bg_card);

    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria_lbl)
        .checked(dark)
        .tab_index(0)
        .relative().flex_none()
        .h(btn_h).border_1().border_color(kgpui::transparent_black())
        .px_pad(if icon_only { 0.0 } else { 12.0 })
        .flex_row().items_center().justify_center().gap(6.0)
        .rounded(r)
        .cursor_pointer()
        .focus_ring(focus)
        .child(bg_plate)
        .child(render_sun_moon_pivot(ui, t, icon_size, ts.transition == ThemeTransition.Reveal, ink));
    if icon_only {
        el = el.w(38.0);
    } else {
        el = el.child(
            kui_ui::text_el(ui, kui::tr(ui, "Switch theme", "切换主题"))
                .text_size(14.0).line_height(19.6).font_medium().text_color(ink).whitespace_nowrap()
        );
    }

    return el, ts.requested;
}

fn duration(transition: ThemeTransition) -> f32 {
    match transition { Reveal => 0.38, Eclipse => 0.43, Split => 0.39, Rise => 0.36 }
}

fn mode_name(transition: ThemeTransition) -> const u8[:] {
    match transition { Reveal => "reveal", Eclipse => "eclipse", Split => "split", Rise => "rise" }
}

// Only the standalone story changes the theme here. Embedded previews send
// their measured bounds to the page and use a single host-owned transition.
fn render_stage(ui: kui_ui::Ui&, id: const u8[:], transition: ThemeTransition) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let sid = kui_ui::eid_hash(str("stage:", id));
    let prev_dark = kui::theme_global().mode == kui::ThemeMode.Dark;

    // Commit before painting so the reduced-motion frame is already final.
    if !ui.theme_hosted && ui.was_clicked(kui_ui::eid_hash(id)) {
        kui::theme_global_mut().toggle_mode();
        kui::sync_theme_to_ui(ui);
    }
    var ts = new(id, transition, true);
    let btn_el, toggled = ts.render(ui);

    if ui.theme_hosted {
        ui.theme_transition = mode_name(ts.transition);
        if toggled {
            ui.theme_request = if ts.request.next == kui::ThemeMode.Dark { "dark" } else { "light" };
        }
        return kui_ui::div(ui).w_full().h(220.0).flex_none().flex_col().items_center().justify_center().bg(kui::paint_get().stage).child(btn_el);
    }
    let dur = duration(transition);

    var anim_t: f32 = 1.0;
    var old_was_dark = prev_dark;
    {
        let st .= ui.state_of(sid);
        if toggled {
            st.bool_val = prev_dark;
            st.clock.restart(rm);
        }
        old_was_dark = st.bool_val;
        let elapsed, running = st.clock.time(dur, rm);
        if running {
            anim_t = kui_ui::standard_ease(kui_ui::clamp01(elapsed / dur));
            ui.request_animation_frame();
        }
    }

    let p = kui::paint_get();
    let old_stage = if old_was_dark {
        kui::paint_for_mode(kui::ThemeMode.Dark).stage
    } else {
        kui::paint_for_mode(kui::ThemeMode.Light).stage
    };
    let sw = ui.viewport_w;
    let sh: f32 = 220.0;

    var stage = kui_ui::div(ui)
        .relative()
        .w(sw).h(sh).flex_none()
        .overflow_hidden()
        .flex_col().items_center().justify_center()
        .bg(if anim_t < 1.0 { old_stage } else { p.stage });

    if anim_t < 1.0 {
        if transition == ThemeTransition.Reveal {
            stage = stage.child(
                kui_ui::div(ui).absolute().left(0.0).top(0.0).h(sh).w(sw * anim_t).bg(p.stage)
            );
        } else if transition == ThemeTransition.Split {
            stage = stage.child(
                kui_ui::div(ui).absolute().left(0.0).top(sh * (1.0 - anim_t) * 0.5).w(sw).h(sh * anim_t).bg(p.stage)
            );
        } else if transition == ThemeTransition.Rise {
            stage = stage.child(
                kui_ui::div(ui).absolute().left(0.0).bottom(0.0).w(sw).h(sh * anim_t).bg(p.stage)
            );
        } else {
            // Eclipse: elliptical path sweeping outward from stage center (exact upstream geometry)
            var dl = kui_ui::DrawList { .. };
            var pb = kui_ui::PathBuilder { .. };
            let cx = sw * 0.5;
            let cy = sh * 0.5;
            let rx = sw * 0.8 * anim_t;
            let ry = sh * 1.1;
            if rx > 0.001 {
                pb.add_ellipse(cx, cy, rx, ry, 96);
                pb.fill_into(dl, p.stage);
            }
            stage = stage.child(
                kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, sw, sh, dl.vertices))
            );
        }
    }

    stage.child(btn_el)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_stage(ui, "theme-switch", ThemeTransition.Reveal)
}
