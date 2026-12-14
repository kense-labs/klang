// OrbitMenu — Radial action arc with staggered orbital reveal, drawn guide arc,
// magnetic hover highlight lens, morphing trigger glyph, and floating label pill.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/orbit_menu.rs
// and apps/story/src/extra_story/orbit_photo.rs.

namespace kui_orbit_menu;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let TRIGGER: f32 = 56.0;
let BUTTON: f32 = 46.0;
let DEFAULT_RADIUS: f32 = 104.0;
let DEAD_ZONE: f32 = 34.0;
let REACH_MARGIN: f32 = 60.0;

enum OrbitIcon {
    Heart,
    Album,
    Share,
    Download,
    Trash,
    Pin,
}

enum OrbitTone {
    Neutral,
    Danger,
}

struct OrbitAction {
    id: const u8[:],
    label: const u8[:],
    icon: OrbitIcon,
    done: const u8[:] = "",
    tone: OrbitTone = OrbitTone.Neutral,
}

struct OrbitInvoked {
    id: const u8[:],
}

struct OrbitOpenChanged {
    open: bool,
}

struct Material {
    text: kgpui::Hsla,
    inverse: kgpui::Hsla,
    solid: kgpui::Hsla,
    glass: kgpui::Hsla,
    action: kgpui::Hsla,
    line: kgpui::Hsla,
    track: kgpui::Hsla,
    danger: kgpui::Hsla,
    shadow: kgpui::BoxShadow,
}

struct PhotoState {
    liked: bool = false,
    album: bool = false,
    shared: bool = false,
    deleted: bool = false,
}

struct OrbitMenu {
    id_str: const u8[:],
    label: const u8[:],
    radius: f32 = 104.0,
    spread: f32 = 150.0,
    direction: f32 = -90.0,
    disabled: bool = false,
    open: bool = false,
    target: i64 = -1,
    roving: i64 = -1,
    done_idx: i64 = -1,
}

fn orbit_action(id: const u8[:], label: const u8[:], icon: OrbitIcon, done: const u8[:] = "", tone: OrbitTone = OrbitTone.Neutral) -> OrbitAction {
    OrbitAction { id: id, label: label, icon: icon, done: done, tone: tone }
}

fn material_get() -> Material {
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let text_hex: u32 = if dark { 0xf2f2f2 } else { 0x0b0b0b };
    let inv_hex: u32 = if dark { 0x141414 } else { 0xffffff };
    let surf_hex: u32 = if dark { 0x1f1f1f } else { 0xffffff };
    let line_hex: u32 = if dark { 0x484848 } else { 0xd6d6d6 };
    let trk_hex: u32 = if dark { 0x484848 } else { 0xc4c4c4 };
    let dng_hex: u32 = if dark { 0xf0738f } else { 0xbb2c54 };
    let sh = if dark {
        kui_ui::box_shadow(kgpui::black().opacity(0.22), kui_ui::point(0.0, 8.0), 22.0)
    } else {
        kui_ui::box_shadow(kgpui::black().opacity(0.075), kui_ui::point(0.0, 6.0), 18.0)
    };
    Material {
        text: kui_ui::rgb(text_hex),
        inverse: kui_ui::rgb(inv_hex),
        solid: kui_ui::rgb(text_hex),
        glass: kui_ui::rgb(surf_hex).opacity(0.84),
        action: kui_ui::rgb(surf_hex).opacity(0.95),
        line: kui_ui::rgb(line_hex).opacity(0.55),
        track: kui_ui::rgb(trk_hex),
        danger: kui_ui::rgb(dng_hex),
        shadow: sh,
    }
}

fn action_angle(i: i64, n: i64, direction: f32, spread: f32) -> f32 {
    if n <= 1 { return direction; }
    direction + spread * (i / (n - 1) - 0.5)
}

fn orbit_offset(radius: f32, angle_deg: f32) -> f32, f32 {
    let rad = radians(angle_deg);
    return cos(rad) * radius, sin(rad) * radius;
}

// Exact vector marks matching orbit_menu.rs `action_mark`
fn render_orbit_icon(ui: kui_ui::Ui&, icon: OrbitIcon, sz: f32, ink: kgpui::Hsla) -> kui_ui::El {
    match icon {
        Heart => kui::glyph_icon(ui, kui::Glyph.Heart, sz, ink),
        Download => kui::glyph_icon(ui, kui::Glyph.Download, sz, ink),
        Trash => kui::glyph_icon(ui, kui::Glyph.Trash, sz, ink),
        Pin => kui::glyph_icon(ui, kui::Glyph.Pin, sz, ink),
        Album => {
            let sc = sz / 24.0;
            var dl = kui_ui::DrawList { .. };
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(3.0 * sc, 6.0 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 4.0 * sc), kui_ui::point(5.0 * sc, 4.0 * sc));
            pb.line_to(kui_ui::point(9.0 * sc, 4.0 * sc));
            pb.line_to(kui_ui::point(12.0 * sc, 7.0 * sc));
            pb.line_to(kui_ui::point(19.0 * sc, 7.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 7.0 * sc), kui_ui::point(21.0 * sc, 9.0 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 18.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 20.0 * sc), kui_ui::point(19.0 * sc, 20.0 * sc));
            pb.line_to(kui_ui::point(5.0 * sc, 20.0 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 20.0 * sc), kui_ui::point(3.0 * sc, 18.0 * sc));
            pb.close();
            pb.move_to(kui_ui::point(12.0 * sc, 10.0 * sc));
            pb.line_to(kui_ui::point(12.0 * sc, 17.0 * sc));
            pb.move_to(kui_ui::point(8.5 * sc, 13.5 * sc));
            pb.line_to(kui_ui::point(15.5 * sc, 13.5 * sc));
            pb.stroke_into(dl, max(1.2, sz * 1.75 / 24.0), ink, true);
            kui_ui::canvas_el(ui, sz, sz, dl.vertices)
        },
        Share => {
            let sc = sz / 24.0;
            var dl = kui_ui::DrawList { .. };
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(8.0 * sc, 10.5 * sc));
            pb.line_to(kui_ui::point(15.3 * sc, 6.3 * sc));
            pb.move_to(kui_ui::point(8.0 * sc, 13.5 * sc));
            pb.line_to(kui_ui::point(15.3 * sc, 17.7 * sc));
            pb.add_circle(5.0 * sc, 12.0 * sc, 3.0 * sc, 16);
            pb.add_circle(18.0 * sc, 5.0 * sc, 3.0 * sc, 16);
            pb.add_circle(18.0 * sc, 19.0 * sc, 3.0 * sc, 16);
            pb.stroke_into(dl, max(1.2, sz * 1.75 / 24.0), ink, true);
            kui_ui::canvas_el(ui, sz, sz, dl.vertices)
        },
    }
}

fn build_arc_rail(ui: kui_ui::Ui&, radius: f32, direction: f32, spread: f32, arc_t: f32, line_color: kgpui::Hsla) -> kui_ui::El {
    let box_sz = (radius + BUTTON) * 2.0;
    let cx = box_sz * 0.5;
    let cy = box_sz * 0.5;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..33 {
        let a = direction + spread * (i / 32.0 - 0.5) * arc_t;
        let ox, oy = orbit_offset(radius * arc_t, a);
        let pt = kui_ui::point(cx + ox, cy + oy);
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.5, line_color, true);
    kui_ui::canvas_el(ui, box_sz, box_sz, dl.vertices)
}

fn render_orbit(
    menu: OrbitMenu&,
    ui: kui_ui::Ui&,
    actions: const OrbitAction[:],
) -> kui_ui::El, i64 {
    let m = material_get();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(menu.id_str);
    let trigger_eid = kui_ui::eid_child(base, "orbit-trigger");
    let arc_eid = kui_ui::eid_child(base, "arc");
    let lens_eid = kui_ui::eid_child(base, "lens");
    let pill_eid = kui_ui::eid_child(base, "pill");
    var fired_idx: i64 = -1;

    let enabled = !menu.disabled && actions.len > 0;
    if !enabled {
        menu.open = false;
    }

    // Handle trigger & action clicks + keyboard Escape/Arrows
    if enabled {
        if ui.was_clicked(trigger_eid) {
            menu.open = !menu.open;
            if menu.open {
                menu.done_idx = -1;
            }
            menu.target = -1;
            ui.set_focus(trigger_eid, false);
        }
        if menu.open && ui.key_pressed_named("Escape") {
            menu.open = false;
            menu.target = -1;
            ui.set_focus(trigger_eid, true);
        }
        if menu.open {
            for i in 0..actions.len {
                let aid = kui_ui::eid_child(base, actions[i].id);
                if ui.was_clicked(aid) {
                    fired_idx = i;
                    menu.done_idx = i;
                    menu.open = false;
                    menu.target = -1;
                    ui.set_focus(trigger_eid, false);
                }
            }
        }
    }

    // Detect hovered action while open
    var hovered_idx: i64 = -1;
    if menu.open {
        for i in 0..actions.len {
            let aid = kui_ui::eid_child(base, actions[i].id);
            if ui.is_hovered(aid) { hovered_idx = i; }
        }
    }
    menu.target = hovered_idx;

    // Sample arc & trigger scale springs
    var arc_val: f32 = if menu.open { 1.0 } else { 0.0 };
    var trig_scale: f32 = if menu.open { 0.94 } else { 1.0 };
    var anim_active = false;
    {
        let st .= ui.state_of(arc_eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(arc_val);
            st.secondary_slide.reset(trig_scale);
        } else {
            st.primary_slide.duration(if menu.open { 1.0 } else { 0.0 }, if menu.open { 0.38 } else { 0.20 }, rm);
            st.secondary_slide.duration(if menu.open { 0.94 } else { 1.0 }, 0.26, rm);
        }
        let av, aa = st.primary_slide.value(rm);
        let sv, sa = st.secondary_slide.value(rm);
        arc_val = kui_ui::clamp01(av);
        trig_scale = sv;
        if aa || sa { anim_active = true; }
    }

    // Done confirmation auto-fade clock (1.4s)
    var done_showing = false;
    {
        let pst .= ui.state_of(pill_eid);
        if fired_idx >= 0 {
            pst.clock.restart(rm);
            pst.int_val = fired_idx;
            pst.bool_val = true;
        }
        if menu.open {
            pst.bool_val = false;
        }
        if pst.bool_val {
            let age = pst.clock.age(rm);
            if age < 1.4 {
                done_showing = true;
                menu.done_idx = pst.int_val;
                if !rm { anim_active = true; }
            } else {
                pst.bool_val = false;
                menu.done_idx = -1;
            }
        }
    }

    let moving = menu.open || arc_val > 0.005;
    let trig_bounds = ui.bounds_of(trigger_eid);
    let has_pointer = menu.open && !rm && trig_bounds.size.width > 1.0;
    let ptr_dx = ui.mouse_pos.x - (trig_bounds.origin.x + trig_bounds.size.width * 0.5);
    let ptr_dy = ui.mouse_pos.y - (trig_bounds.origin.y + trig_bounds.size.height * 0.5);
    let ptr_near = has_pointer && hypot(ptr_dx, ptr_dy) <= menu.radius + REACH_MARGIN;

    // Sample per-action orbital position, stagger reveal, and emphasis springs
    var xs: f32[>..] = [];
    var ys: f32[>..] = [];
    var sides: f32[>..] = [];
    var reveals: f32[>..] = [];
    var highs: f32[>..] = [];

    let count = actions.len;
    for i in 0..count {
        let sid_i = kui_ui::eid_child(base, str("slot-", i));
        let stagger = if menu.open { i * 0.022 } else { (count - 1 - i) * 0.016 };
        var rev: f32 = if menu.open { 1.0 } else { 0.0 };
        var emp: f32 = if menu.open && menu.target == i { 1.0 } else { 0.0 };
        {
            let st .= ui.state_of(sid_i);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide.reset(rev);
                st.secondary_slide.reset(emp);
            } else {
                st.primary_slide.delayed(if menu.open { 1.0 } else { 0.0 }, if menu.open { 0.42 } else { 0.24 }, stagger, rm);
                st.secondary_slide.duration(if menu.open && menu.target == i { 1.0 } else { 0.0 }, 0.26, rm);
            }
            let rv, ra = st.primary_slide.value(rm);
            let ev, ea = st.secondary_slide.value(rm);
            rev = kui_ui::clamp01(rv);
            emp = kui_ui::clamp01(ev);
            if ra || ea { anim_active = true; }
        }
        let ang = action_angle(i, count, menu.direction, menu.spread);
        let swirl: f32 = if rm { 0.0 } else { 44.0 * (1.0 - rev) };
        var ox, oy = orbit_offset(menu.radius * rev, ang + swirl);
        if ptr_near {
            let ddx = ptr_dx - ox;
            let ddy = ptr_dy - oy;
            let pull = 0.16 * kui_ui::clamp01(1.0 - hypot(ddx, ddy) / 78.0);
            ox += ddx * pull;
            oy += ddy * pull;
        }
        let side = BUTTON * (0.4 + rev * 0.6) * (1.0 + emp * 0.10);
        xs.push(ox);
        ys.push(oy);
        sides.push(side);
        reveals.push(rev);
        highs.push(emp);
    }

    // Gliding highlight lens behind hovered orbital item
    let has_target = menu.open && menu.target >= 0 && menu.target < count;
    var lens_x: f32 = 0.0;
    var lens_y: f32 = 0.0;
    var lens_alpha: f32 = 0.0;
    {
        let lst .= ui.state_of(lens_eid);
        if has_target {
            let tx = xs[menu.target];
            let ty = ys[menu.target];
            if !lst.bool_val {
                lst.primary_slide.reset(tx);
                lst.secondary_slide.reset(ty);
                lst.bool_val = true;
            } else {
                lst.primary_slide.duration(tx, 0.24, rm);
                lst.secondary_slide.duration(ty, 0.24, rm);
            }
        }
        lst.hover_slide.duration(if has_target { 1.0 } else { 0.0 }, 0.22, rm);
        let lx, lxa = lst.primary_slide.value(rm);
        let ly, lya = lst.secondary_slide.value(rm);
        let la, laa = lst.hover_slide.value(rm);
        lens_x = lx;
        lens_y = ly;
        lens_alpha = kui_ui::clamp01(la);
        if lens_alpha < 0.002 && !has_target { lst.bool_val = false; }
        if lxa || lya || laa { anim_active = true; }
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size(TRIGGER)
        .flex_none();

    // Drawn orbital arc track
    if moving {
        let box_sz = (menu.radius + BUTTON) * 2.0;
        let off_xy = TRIGGER * 0.5 - box_sz * 0.5;
        root = root.child(
            kui_ui::div(ui)
                .absolute()
                .left(off_xy)
                .top(off_xy)
                .size(box_sz)
                .child(build_arc_rail(ui, menu.radius, menu.direction, menu.spread, arc_val, m.track.opacity(arc_val * 0.88)))
        );
    }

    // Gliding solid orbital lens
    if lens_alpha > 0.002 {
        let lens_side = (if has_target { max(BUTTON, sides[menu.target]) } else { BUTTON * 1.1 }) * (0.86 + 0.14 * lens_alpha);
        let lens_ink = if has_target && actions[menu.target].tone == OrbitTone.Danger {
            m.solid.blend(m.danger.opacity(0.14))
        } else {
            m.solid
        };
        root = root.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "orbit-lens"))
                .absolute()
                .left(TRIGGER * 0.5 + lens_x - lens_side * 0.5)
                .top(TRIGGER * 0.5 + lens_y - lens_side * 0.5)
                .size(lens_side)
                .rounded_full()
                .bg(lens_ink)
                .shadow(m.shadow)
                .opacity(lens_alpha)
        );
    }

    // Orbital action buttons
    if moving {
        var menu_layer = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "orbit-actions"))
            .role(kgpui::Role.Menu)
            .aria_label(menu.label)
            .absolute()
            .inset_0();

        for i in 0..count {
            let act = actions[i];
            let x = xs[i];
            let y = ys[i];
            let side = sides[i];
            let rev = reveals[i];
            let high = highs[i];
            let fore = if high >= 0.52 { m.inverse }
                else if act.tone == OrbitTone.Danger { m.danger }
                else { m.text };

            var item_btn = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, act.id))
                .role(kgpui::Role.MenuItem)
                .aria_label(act.label)
                .tab_index(if menu.open { 0 } else { -1 })
                .absolute()
                .left(TRIGGER * 0.5 + x - side * 0.5)
                .top(TRIGGER * 0.5 + y - side * 0.5)
                .size(side)
                .flex_row()
                .items_center()
                .justify_center()
                .rounded_full()
                .opacity(rev)
                .cursor_pointer()
                .focus_ring(m.track)
                .child(render_orbit_icon(ui, act.icon, 18.0 * side / BUTTON, fore));

            if high < 0.99 {
                item_btn = item_btn
                    .bg(m.action.opacity(1.0 - high))
                    .border_1()
                    .border_color(m.line.opacity(1.0 - high))
                    .shadow(m.shadow);
            }
            menu_layer = menu_layer.child(item_btn);
        }
        root = root.child(menu_layer);
    }

    // Center circular trigger button (More -> Close -> Check)
    let trig_sz = TRIGGER * trig_scale;
    let trig_fore = if menu.open { m.text } else { m.inverse };
    let trig_glyph = if menu.open { kui::Glyph.Close } else if done_showing { kui::Glyph.Check } else { kui::Glyph.More };
    var trig_inner = kui_ui::div(ui)
        .size(trig_sz)
        .rounded_full()
        .flex_row()
        .items_center()
        .justify_center()
        .bg(if menu.open { m.glass } else { m.solid })
        .shadow(m.shadow)
        .opacity(if enabled { 1.0 } else { 0.42 })
        .child(kui::glyph_icon(ui, trig_glyph, 22.0 * trig_scale, trig_fore));
    if menu.open {
        trig_inner = trig_inner.border_1().border_color(m.line);
    }

    let trigger_el = kui_ui::div(ui)
        .id_u64(trigger_eid)
        .role(kgpui::Role.Button)
        .aria_label(menu.label)
        .expanded(menu.open)
        .disabled(!enabled)
        .tab_index(if enabled { 0 } else { -1 })
        .relative()
        .size(TRIGGER)
        .flex_row()
        .items_center()
        .justify_center()
        .rounded_full()
        .cursor_pointer()
        .focus_ring(m.track)
        .child(trig_inner);
    root = root.child(trigger_el);

    // Floating status / hovered action label pill midway along orbital direction
    var pill_text: u8[>..] = [];
    if has_target {
        pill_text.append(actions[menu.target].label);
    } else if menu.open {
        pill_text.append(menu.label);
    } else if done_showing && menu.done_idx >= 0 && menu.done_idx < count {
        let d = actions[menu.done_idx].done;
        if d.len > 0 { pill_text.append(d); } else { pill_text.append(actions[menu.done_idx].label); }
    }
    let show_pill = pill_text.len > 0;
    let target_pill_w = if show_pill {
        max(52.0, ceil(kui_ui::measure_text_width(pill_text, 13.5, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium)) + 28.0)
    } else {
        52.0
    };
    var pill_alpha: f32 = 0.0;
    var pill_w: f32 = target_pill_w;
    {
        let pst .= ui.state_of(pill_eid);
        if !pst.initialized {
            pst.initialized = true;
            pst.primary_slide.reset(if show_pill { 1.0 } else { 0.0 });
            pst.secondary_slide.reset(target_pill_w);
        } else {
            pst.primary_slide.duration(if show_pill { 1.0 } else { 0.0 }, 0.22, rm);
            if show_pill {
                pst.secondary_slide.duration(target_pill_w, 0.31, rm);
            }
        }
        let pa, paa = pst.primary_slide.value(rm);
        let pw, pwa = pst.secondary_slide.value(rm);
        pill_alpha = kui_ui::clamp01(pa);
        pill_w = max(46.0, pw);
        if paa || pwa { anim_active = true; }
    }
    if show_pill && pill_alpha > 0.005 {
        let px_off, py_off = orbit_offset(menu.radius * 0.5, menu.direction);
        root = root.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "orbit-pill"))
                .absolute()
                .left(TRIGGER * 0.5 + px_off - pill_w * 0.5)
                .top(TRIGGER * 0.5 + py_off - 16.0 + (1.0 - pill_alpha) * 6.0)
                .w(pill_w)
                .h(32.0)
                .flex_row()
                .items_center()
                .justify_center()
                .rounded_full()
                .border_1()
                .border_color(m.line)
                .bg(m.glass)
                .shadow(m.shadow)
                .opacity(pill_alpha)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, pill_text)
                        .text_size(13.5)
                        .font_medium()
                        .text_color(m.text)
                        .whitespace_nowrap()
                )
        );
    }

    if anim_active { ui.request_animation_frame(); }
    return root, fired_idx;
}

// Vector scenic artwork for the Mountain Cabin photo card (Pacific Northwest cabin in pines)
fn build_cabin_photo(ui: kui_ui::Ui&, w: f32, h: f32, dark: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Alpine sky
    pb.add_rect(0.0, 0.0, w, h * 0.62);
    pb.fill_into(dl, kui_ui::rgb(if dark { 0x263442 } else { 0x98b4c9 }));
    // Misty valley band
    pb.reset();
    pb.add_rect(0.0, h * 0.54, w, h * 0.46);
    pb.fill_into(dl, kui_ui::rgb(if dark { 0x1c2824 } else { 0x4b6456 }));
    // Distant alpine mountain peaks
    pb.reset();
    pb.move_to(kui_ui::point(0.0, h * 0.62));
    pb.line_to(kui_ui::point(w * 0.22, h * 0.24));
    pb.line_to(kui_ui::point(w * 0.42, h * 0.46));
    pb.line_to(kui_ui::point(w * 0.68, h * 0.18));
    pb.line_to(kui_ui::point(w * 0.92, h * 0.44));
    pb.line_to(kui_ui::point(w, h * 0.36));
    pb.line_to(kui_ui::point(w, h * 0.62));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(if dark { 0x324354 } else { 0x6c879c }));
    // Snow cap highlight on main peak
    pb.reset();
    pb.move_to(kui_ui::point(w * 0.68, h * 0.18));
    pb.line_to(kui_ui::point(w * 0.60, h * 0.31));
    pb.line_to(kui_ui::point(w * 0.67, h * 0.28));
    pb.line_to(kui_ui::point(w * 0.75, h * 0.31));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0xe8eff5).opacity(0.75));
    // Evergreen treeline silhouettes
    let tx: f32[5] = [0.12, 0.26, 0.78, 0.88, 0.96];
    let th: f32[5] = [0.36, 0.42, 0.34, 0.40, 0.32];
    for k in 0..5 {
        let bx = w * tx[k];
        let top_y = h * th[k];
        pb.reset();
        pb.move_to(kui_ui::point(bx, top_y));
        pb.line_to(kui_ui::point(bx - 16.0, h * 0.84));
        pb.line_to(kui_ui::point(bx + 16.0, h * 0.84));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x15221d } else { 0x2f4739 }));
    }
    // Cozy timber A-frame cabin center-left
    let cx = w * 0.48;
    let cy = h * 0.76;
    pb.reset();
    pb.add_rect(cx - 26.0, cy - 26.0, 52.0, 30.0);
    pb.fill_into(dl, kui_ui::rgb(0x6e4f3a));
    // Pitched cabin roof
    pb.reset();
    pb.move_to(kui_ui::point(cx, cy - 48.0));
    pb.line_to(kui_ui::point(cx - 34.0, cy - 24.0));
    pb.line_to(kui_ui::point(cx + 34.0, cy - 24.0));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x3a2b24));
    // Warm glowing cabin windows
    pb.reset();
    pb.add_rect(cx - 12.0, cy - 18.0, 9.0, 11.0);
    pb.fill_into(dl, kui_ui::rgb(0xf7c976));
    pb.reset();
    pb.add_rect(cx + 3.0, cy - 18.0, 9.0, 11.0);
    pb.fill_into(dl, kui_ui::rgb(0xf7c976));

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

// Upstream extra_story/orbit_photo.rs exact demo:
// Mountain cabin photo card with live Like/Album/Share/Download/Delete orbital arc & Reset photo button.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let rm = kui::disabled_motion();
    let sid = kui_ui::eid_hash("demo:orbit-menu");
    let reset_eid = kui_ui::eid_child(sid, "orbit-reset");

    // Pack PhotoState + open/changed flags in RetainedState
    // bit 0: open, bit 1: liked, bit 2: album, bit 3: shared, bit 4: deleted, bit 5: changed
    var is_open = false;
    var liked = false;
    var album = false;
    var shared = false;
    var deleted = false;
    var changed = false;
    var open_prog: f32 = 0.0;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            let v = st.int_val;
            is_open = (v & 1) == 1;
            liked = ((v >> 1) & 1) == 1;
            album = ((v >> 2) & 1) == 1;
            shared = ((v >> 3) & 1) == 1;
            deleted = ((v >> 4) & 1) == 1;
            changed = ((v >> 5) & 1) == 1;
        }
    }

    if changed && ui.was_clicked(reset_eid) {
        is_open = false;
        liked = false;
        album = false;
        shared = false;
        deleted = false;
        changed = false;
    }

    let actions: OrbitAction[5] = [
        orbit_action(
            "like",
            if liked { kui::tr(ui, "Unlike", "取消点赞") } else { kui::tr(ui, "Like", "点赞") },
            OrbitIcon.Heart,
            if liked { kui::tr(ui, "Like removed", "已取消点赞") } else { kui::tr(ui, "Liked", "已点赞") },
        ),
        orbit_action(
            "album",
            if album { kui::tr(ui, "Remove from album", "从相册移除") } else { kui::tr(ui, "Add to album", "添加到相册") },
            OrbitIcon.Album,
            if album { kui::tr(ui, "Removed from album", "已从相册移除") } else { kui::tr(ui, "Added to album", "已添加到相册") },
        ),
        orbit_action(
            "share",
            kui::tr(ui, "Share with Ryan", "与 Ryan 分享"),
            OrbitIcon.Share,
            kui::tr(ui, "Shared", "已分享"),
        ),
        orbit_action(
            "download",
            kui::tr(ui, "Download", "下载"),
            OrbitIcon.Download,
            kui::tr(ui, "Download ready", "下载已就绪"),
        ),
        orbit_action(
            "delete",
            kui::tr(ui, "Delete", "删除"),
            OrbitIcon.Trash,
            kui::tr(ui, "Deleted", "已删除"),
            OrbitTone.Danger,
        ),
    ];

    var menu = OrbitMenu {
        id_str: "photo-actions",
        label: kui::tr(ui, "Photo actions", "照片操作"),
        radius: DEFAULT_RADIUS,
        spread: 150.0,
        direction: -90.0,
        disabled: deleted,
        open: is_open,
        target: -1,
        roving: -1,
        done_idx: -1,
    };

    let orbit_el, fired = render_orbit(menu, ui, actions);
    is_open = menu.open;
    if fired >= 0 {
        changed = true;
        if fired == 0 { liked = !liked; }
        else if fired == 1 { album = !album; }
        else if fired == 2 { shared = true; }
        else if fired == 4 { deleted = true; is_open = false; }
    }

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.primary_slide.reset(if is_open { 1.0 } else { 0.0 });
        } else {
            st.primary_slide.duration(if is_open { 1.0 } else { 0.0 }, 0.24, rm);
        }
        let ov, oa = st.primary_slide.value(rm);
        open_prog = kui_ui::clamp01(ov);
        if oa { ui.request_animation_frame(); }

        st.initialized = true;
        var v: i64 = if is_open { 1 } else { 0 };
        if liked { v = v | (1 << 1); }
        if album { v = v | (1 << 2); }
        if shared { v = v | (1 << 3); }
        if deleted { v = v | (1 << 4); }
        if changed { v = v | (1 << 5); }
        st.int_val = v;
    }

    let stage_w = min(522.0, max(320.0, ui.viewport_w - 32.0));
    let narrow = stage_w < 400.0;
    let stage_h = min(if narrow { 410.0 } else { 446.0 }, max(360.0, ui.viewport_h - 86.0));
    let hero_h: f32 = if stage_h < 420.0 { 150.0 } else { 184.0 };
    let card_base_w = min(360.0, max(240.0, stage_w - 32.0));
    let scale = 1.0 - open_prog * 0.03;
    let card_w = card_base_w * scale;
    let card_bg = kui_ui::rgb(if dark { 0x191919 } else { 0xffffff });
    let stage_bg = kui_ui::rgb(if dark { 0x242424 } else { 0xf8f8f8 });

    var stage = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "orbit-photo-stage"))
        .relative()
        .w(stage_w)
        .h(stage_h)
        .flex_col()
        .items_center()
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(stage_bg)
        .overflow_hidden();

    if deleted {
        stage = stage.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_col()
                .items_center()
                .justify_center()
                .gap(10.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Trash, 28.0, p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Photo removed", "照片已移除")).text_size(14.0).text_color(p.secondary))
        );
    } else {
        let likes = if liked { 129 } else { 128 };
        var note_buf: u8[>..] = [];
        note_buf.append(str(likes, " ", kui::tr(ui, "likes", "个赞")));
        if album {
            note_buf.append(" · ");
            note_buf.append(kui::tr(ui, "In the album", "已在相册中"));
        } else if shared {
            note_buf.append(" · ");
            note_buf.append(kui::tr(ui, "Shared in the example", "演示已分享"));
        } else if !liked {
            note_buf.append(", ");
            note_buf.append(kui::tr(ui, "not in an album", "未添加到相册"));
        }

        var likes_row = kui_ui::div(ui).flex_row().items_center().gap(5.0);
        if liked {
            likes_row = likes_row.child(kui::glyph_icon(ui, kui::Glyph.Heart, 12.0, p.faint));
        }
        likes_row = likes_row.child(kui_ui::text_el(ui, note_buf).text_size(12.0).text_color(p.faint));

        let card_sh = kui_ui::box_shadow(kgpui::black().opacity(if dark { 0.22 } else { 0.065 }), kui_ui::point(0.0, if dark { 8.0 } else { 6.0 }), if dark { 22.0 } else { 18.0 });
        let card_mt = (if narrow { 14.0 } else { 20.0 }) + (1.0 - scale) * hero_h * 0.5;
        let photo_card = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(sid, "orbit-photo-card"))
            .aria_label(kui::tr(ui, "Mountain cabin", "山间木屋"))
            .w(card_w)
            .mt(card_mt)
            .flex_col()
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .bg(card_bg)
            .shadow(card_sh)
            .overflow_hidden()
            .opacity(1.0 - open_prog * 0.45)
            .child(build_cabin_photo(ui, card_w, hero_h * scale, dark))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .px_pad(16.0)
                    .py_pad(12.0)
                    .flex_col()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .child(
                                kui_ui::div(ui)
                                    .size(28.0)
                                    .flex_none()
                                    .rounded_full()
                                    .bg_gradient(kui_ui::rgb(0xc6be84), kui_ui::rgb(0x9873cc), 2.27)
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(1.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Mountain cabin", "山间木屋")).text_size(15.0).font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Trail journal · Pacific Northwest", "徒步手记 · 太平洋西北地区")).text_size(12.0).text_color(p.secondary))
                            )
                    )
                    .child(likes_row)
            );
        stage = stage.child(photo_card);
    }

    // OrbitMenu anchored near bottom center of stage
    stage = stage.child(
        kui_ui::div(ui)
            .absolute()
            .left(0.0)
            .right(0.0)
            .bottom(24.0)
            .flex_row()
            .justify_center()
            .child(orbit_el)
    );

    let reset_lbl = kui::tr(ui, "Reset photo", "重置照片");
    var reset_btn = kui_ui::div(ui)
        .id_u64(reset_eid)
        .role(kgpui::Role.Button)
        .aria_label(reset_lbl)
        .disabled(!changed)
        .tab_index(if changed { 0 } else { -1 })
        .h(34.0)
        .px_pad(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .rounded_full()
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .opacity(if changed { 1.0 } else { 0.38 })
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.secondary))
        .child(kui_ui::text_el(ui, reset_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if changed {
        reset_btn = reset_btn.hover_bg(p.hover).cursor_pointer();
    }

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(12.0)
        .p(14.0)
        .child(stage)
        .child(
            kui_ui::div(ui)
                .w(stage_w)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(reset_btn)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(ui, "Tap to open orbital actions", "点击圆钮展开环形菜单"),
                    )
                    .text_size(12.0)
                    .text_color(p.faint)
                )
        )
}
