// Dock — Controlled tool dock with gliding selection highlight, integrated shouldered
// group tray, animated comment badge, floating shortcut tooltip, and interactive canvas board.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/dock.rs
// and apps/story/src/extra_story/dock.rs.

namespace kui_dock;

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

let SLOT: f32 = 40.0;
let STEP: f32 = 44.0;
let PAD_PX: f32 = 6.0;
let BAR: f32 = 52.0;
let TRAY: f32 = 48.0;
let MEMBER: f32 = 36.0;
let MEMBER_STEP: f32 = 40.0;
let DRAG_SLOP: f32 = 6.0;

enum DockIcon {
    Pointer,
    Hand,
    Rectangle,
    Ellipse,
    Triangle,
    Star,
    Text,
    Note,
    Comment,
}

struct DockItem {
    id: const u8[:],
    label: const u8[:],
    icon: DockIcon,
    shortcut: const u8[:] = "",
    badge: i64 = 0,
    member_count: i64 = 0,
}

struct DockSelected {
    id: const u8[:],
}

struct DockReordered {
    id: const u8[:],
    index: i64,
}

enum TargetKind {
    None,
    Slot,
    Member,
}

struct Target {
    kind: TargetKind = TargetKind.None,
    slot: i64 = 0,
    member: i64 = 0,
}

struct Slot {
    item: DockItem,
    shown: i64 = 0,
}

struct Drag {
    active: bool = false,
    slot: i64 = 0,
    to: i64 = 0,
    moving: bool = false,
}

struct Dock {
    id_str: const u8[:],
    label: const u8[:],
    value: const u8[:] = "move",
    reorderable: bool = true,
    roving: i64 = 0,
    open_slot: i64 = -1,
    retained_slot: i64 = -1,
    shape_shown: i64 = 0,
    comment_badge: i64 = 2,
}

enum PinAnchor {
    LeadPhoto,
    SidePhoto,
    Canvas,
}

struct Pin {
    anchor: PinAnchor,
    x: f32,
    y: f32,
    label: const u8[:],
    visible: bool = true,
}

enum BoardShape {
    Rectangle,
    Ellipse,
    Triangle,
    Star,
}

struct Board {
    dock: Dock,
    selected: const u8[:] = "move",
    pin0_visible: bool = true,
    pin1_visible: bool = true,
    extra_comments: i64 = 0,
    placed_shape_kind: i64 = -1, // -1 none, 0..3 shape
    placed_note: bool = false,
    placed_text: bool = false,
    dirty: bool = false,
}

fn dock_item(id: const u8[:], label: const u8[:], icon: DockIcon, shortcut: const u8[:] = "", badge: i64 = 0, member_count: i64 = 0) -> DockItem {
    DockItem { id: id, label: label, icon: icon, shortcut: shortcut, badge: badge, member_count: member_count }
}

fn add_polyline(pb: kui_ui::PathBuilder&, xs: const f32[:], ys: const f32[:], scale: f32, closed: bool) {
    if xs.len == 0 { return; }
    pb.move_to(kui_ui::point(xs[0] * scale, ys[0] * scale));
    for i in 1..xs.len {
        pb.line_to(kui_ui::point(xs[i] * scale, ys[i] * scale));
    }
    if closed { pb.close(); }
}

fn draw_dock_icon_el(ui: kui_ui::Ui&, icon: DockIcon, sz: f32, color: kgpui::Hsla) -> kui_ui::El {
    if icon == DockIcon.Comment {
        return kui::glyph_icon(ui, kui::Glyph.Comment, sz, color);
    }
    let sc = sz / 24.0;
    let sw = max(1.2, 1.75 * sc);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    match icon {
        Pointer => {
            let xs: f32[4] = [3.0, 20.0, 13.0, 10.0];
            let ys: f32[4] = [3.0, 10.0, 13.0, 20.0];
            add_polyline(pb, xs, ys, sc, true);
        },
        Hand => {
            pb.move_to(kui_ui::point(7.0 * sc, 13.0 * sc));
            let fx: f32[4] = [7.0, 10.0, 13.0, 16.0];
            let ft: f32[4] = [6.0, 3.0, 4.0, 7.0];
            for k in 0..4 {
                let x = fx[k];
                let top_y = ft[k];
                pb.line_to(kui_ui::point(x * sc, (top_y + 1.5) * sc));
                pb.quad_to(kui_ui::point(x * sc, top_y * sc), kui_ui::point((x + 1.5) * sc, top_y * sc));
                pb.quad_to(kui_ui::point((x + 3.0) * sc, top_y * sc), kui_ui::point((x + 3.0) * sc, (top_y + 1.5) * sc));
                pb.line_to(kui_ui::point((x + 3.0) * sc, 12.0 * sc));
            }
            pb.line_to(kui_ui::point(19.0 * sc, 15.0 * sc));
            pb.cubic_to(kui_ui::point(19.0 * sc, 22.0 * sc), kui_ui::point(12.0 * sc, 23.0 * sc), kui_ui::point(8.0 * sc, 20.0 * sc));
            pb.line_to(kui_ui::point(4.0 * sc, 16.0 * sc));
            pb.cubic_to(kui_ui::point(1.0 * sc, 13.0 * sc), kui_ui::point(5.0 * sc, 11.0 * sc), kui_ui::point(7.0 * sc, 13.0 * sc));
            pb.close();
        },
        Rectangle => {
            pb.move_to(kui_ui::point(5.0 * sc, 3.0 * sc));
            pb.line_to(kui_ui::point(19.0 * sc, 3.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 3.0 * sc), kui_ui::point(21.0 * sc, 5.0 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 19.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 21.0 * sc), kui_ui::point(19.0 * sc, 21.0 * sc));
            pb.line_to(kui_ui::point(5.0 * sc, 21.0 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 21.0 * sc), kui_ui::point(3.0 * sc, 19.0 * sc));
            pb.line_to(kui_ui::point(3.0 * sc, 5.0 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 3.0 * sc), kui_ui::point(5.0 * sc, 3.0 * sc));
            pb.close();
        },
        Ellipse => {
            pb.add_circle(12.0 * sc, 12.0 * sc, 9.0 * sc, 24);
        },
        Triangle => {
            let xs: f32[3] = [12.0, 21.5, 2.5];
            let ys: f32[3] = [3.0, 20.0, 20.0];
            add_polyline(pb, xs, ys, sc, true);
        },
        Star => {
            var xs: f32[>..] = [];
            var ys: f32[>..] = [];
            for i in 0..10 {
                let ang = (PI as f32) * ((i as f32) / 5.0 - 0.5);
                let rr: f32 = if (i % 2) == 0 { 10.0 } else { 4.4 };
                xs.push(12.0 + rr * cos(ang));
                ys.push(12.0 + rr * sin(ang));
            }
            add_polyline(pb, xs, ys, sc, true);
        },
        Text => {
            let xs1: f32[4] = [5.0, 5.0, 19.0, 19.0];
            let ys1: f32[4] = [7.0, 4.0, 4.0, 7.0];
            add_polyline(pb, xs1, ys1, sc, false);
            pb.move_to(kui_ui::point(12.0 * sc, 4.0 * sc));
            pb.line_to(kui_ui::point(12.0 * sc, 20.0 * sc));
            pb.move_to(kui_ui::point(8.0 * sc, 20.0 * sc));
            pb.line_to(kui_ui::point(16.0 * sc, 20.0 * sc));
        },
        Note => {
            let xs1: f32[5] = [3.0, 14.0, 21.0, 21.0, 3.0];
            let ys1: f32[5] = [4.0, 4.0, 11.0, 20.0, 20.0];
            add_polyline(pb, xs1, ys1, sc, true);
            let xs2: f32[3] = [14.0, 14.0, 21.0];
            let ys2: f32[3] = [4.0, 11.0, 11.0];
            add_polyline(pb, xs2, ys2, sc, false);
        },
        Comment => {},
    }
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, sz, sz, dl.vertices)
}

// Single seamless dock + integrated shouldered group tray surface (exact port of dock.rs draw_surface)
fn build_surface_canvas(
    ui: kui_ui::Ui&,
    bar_w: f32,
    tray_x: f32,
    tray_w: f32,
    rise: f32,
    radius_in: f32,
    p: kui::Paint,
) -> kui_ui::El {
    let total_h = TRAY + BAR;
    let w = max(1.0, bar_w - 1.0);
    let r = min(radius_in, w * 0.5);
    let ox: f32 = 0.5;
    let oy: f32 = TRAY + 0.5;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    pb.move_to(kui_ui::point(ox + r, oy));
    if rise > 0.1 && tray_w > 2.0 {
        let left_x = kui_ui::clampf(tray_x, r, max(r, w - r - 2.0));
        let right_x = kui_ui::clampf(tray_x + tray_w, left_x + 1.0, max(left_x + 1.0, w - r));
        let tr = min(radius_in, min(rise * 0.5, (right_x - left_x) * 0.25));
        let shoulder = max(0.0, min(tr, min(left_x - radius_in, w - radius_in - right_x)));

        pb.line_to(kui_ui::point(ox + left_x - shoulder, oy));
        pb.quad_to(kui_ui::point(ox + left_x, oy), kui_ui::point(ox + left_x, oy - shoulder));
        pb.line_to(kui_ui::point(ox + left_x, oy - rise + tr));
        pb.quad_to(kui_ui::point(ox + left_x, oy - rise), kui_ui::point(ox + left_x + tr, oy - rise));
        pb.line_to(kui_ui::point(ox + right_x - tr, oy - rise));
        pb.quad_to(kui_ui::point(ox + right_x, oy - rise), kui_ui::point(ox + right_x, oy - rise + tr));
        pb.line_to(kui_ui::point(ox + right_x, oy - shoulder));
        pb.quad_to(kui_ui::point(ox + right_x, oy), kui_ui::point(ox + right_x + shoulder, oy));
    }
    pb.line_to(kui_ui::point(ox + w - r, oy));
    pb.quad_to(kui_ui::point(ox + w, oy), kui_ui::point(ox + w, oy + r));
    pb.line_to(kui_ui::point(ox + w, oy + BAR - 1.0 - r));
    pb.quad_to(kui_ui::point(ox + w, oy + BAR - 1.0), kui_ui::point(ox + w - r, oy + BAR - 1.0));
    pb.line_to(kui_ui::point(ox + r, oy + BAR - 1.0));
    pb.quad_to(kui_ui::point(ox, oy + BAR - 1.0), kui_ui::point(ox, oy + BAR - 1.0 - r));
    pb.line_to(kui_ui::point(ox, oy + r));
    pb.quad_to(kui_ui::point(ox, oy), kui_ui::point(ox + r, oy));
    pb.close();

    let fill_col = p.panel.blend(p.stage.opacity(0.45));
    pb.fill_into(dl, fill_col);
    pb.stroke_into(dl, 1.0, p.ink.opacity(0.12), true);

    kui_ui::canvas_el(ui, bar_w, total_h, dl.vertices)
}

// Render stylized board shapes (exact colors & geometry from extra_story/dock.rs BoardShape::paint)
fn render_board_shape(ui: kui_ui::Ui&, shape: BoardShape, dark: bool, radius: f32) -> kui_ui::El {
    let outline_hex: u32 = match shape {
        Rectangle => 0x2f8adc,
        Ellipse => 0x23ac74,
        Triangle => 0xe48233,
        Star => 0xdca81c,
    };
    let fill_hex: u32 = match shape {
        Rectangle => if dark { 0x22303f } else { 0xd3e6f9 },
        Ellipse => if dark { 0x23362c } else { 0xd6eddf },
        Triangle => if dark { 0x412f23 } else { 0xfce4d5 },
        Star => if dark { 0x3e3523 } else { 0xf8ecd5 },
    };
    let outline = kui_ui::rgb(outline_hex);
    let fill_c = kui_ui::rgb(fill_hex);

    if shape == BoardShape.Rectangle {
        return kui_ui::div(ui)
            .w(96.0).h(64.0).rounded(radius)
            .bg(fill_c).border(1.5).border_color(outline);
    }
    if shape == BoardShape.Ellipse {
        return kui_ui::div(ui)
            .w(76.0).h(76.0).rounded_full()
            .bg(fill_c).border(1.5).border_color(outline);
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if shape == BoardShape.Triangle {
        pb.move_to(kui_ui::point(42.0, 4.0));
        pb.line_to(kui_ui::point(80.0, 70.0));
        pb.line_to(kui_ui::point(4.0, 70.0));
        pb.close();
        pb.fill_into(dl, fill_c);
        pb.stroke_into(dl, 1.5, outline, true);
        return kui_ui::canvas_el(ui, 84.0, 74.0, dl.vertices);
    }
    // Star
    for i in 0..10 {
        let ang = (PI as f32) * ((i as f32) / 5.0 - 0.5);
        let rr: f32 = if (i % 2) == 0 { 36.0 } else { 18.0 };
        let px = 40.0 + rr * cos(ang);
        let py = 40.0 + rr * sin(ang);
        if i == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
    }
    pb.close();
    pb.fill_into(dl, fill_c);
    pb.stroke_into(dl, 1.5, outline, true);
    kui_ui::canvas_el(ui, 80.0, 77.0, dl.vertices)
}

// Vector scenic artwork for the two photography cards on the board (Lake Crescent & Atlantic coast)
fn build_photo_art(ui: kui_ui::Ui&, is_lake: bool, w: f32, h: f32, radius: f32, dark: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if is_lake {
        // Lake Crescent, morning — misty teal/slate dawn mountains reflected in calm water
        pb.add_rect(0.0, 0.0, w, h * 0.58);
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x2e4352 } else { 0x9bb7c7 }));
        pb.reset();
        pb.add_rect(0.0, h * 0.58, w, h * 0.42);
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x1c2b36 } else { 0x5c7f94 }));
        // Distant misty ridge
        pb.reset();
        pb.move_to(kui_ui::point(0.0, h * 0.58));
        pb.line_to(kui_ui::point(w * 0.28, h * 0.34));
        pb.line_to(kui_ui::point(w * 0.58, h * 0.48));
        pb.line_to(kui_ui::point(w * 0.84, h * 0.28));
        pb.line_to(kui_ui::point(w, h * 0.42));
        pb.line_to(kui_ui::point(w, h * 0.58));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x263947 } else { 0x6f90a3 }));
        // Foreground pine headland
        pb.reset();
        pb.move_to(kui_ui::point(0.0, h * 0.60));
        pb.line_to(kui_ui::point(w * 0.45, h * 0.45));
        pb.line_to(kui_ui::point(w * 0.72, h * 0.60));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x1a2a33 } else { 0x456375 }));
        // Morning sun disc
        pb.reset();
        pb.add_circle(w * 0.68, h * 0.22, 10.0, 20);
        pb.fill_into(dl, kui_ui::rgb(0xf4e4c1).opacity(0.85));
        // Soft water shimmer lines
        for row_i in 0..4 {
            pb.reset();
            let ry = h * 0.66 + (row_i as f32) * 9.0;
            let rw = max(16.0, w * (0.42 - (row_i as f32) * 0.06));
            pb.add_rect(w * 0.52 - rw * 0.3, ry, rw, 2.0);
            pb.fill_into(dl, kui_ui::rgb(0xe8eef2).opacity(0.28));
        }
    } else {
        // Atlantic coast, dusk — warm amber-violet horizon and ocean swell
        pb.add_rect(0.0, 0.0, w, h * 0.44);
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x3b354d } else { 0x9b8fa8 }));
        pb.reset();
        pb.add_rect(0.0, h * 0.36, w, h * 0.24);
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x70514a } else { 0xdba98d }));
        pb.reset();
        pb.add_rect(0.0, h * 0.58, w, h * 0.42);
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x222c3b } else { 0x526b82 }));
        // Coastal headland silhouette
        pb.reset();
        pb.move_to(kui_ui::point(0.0, h * 0.58));
        pb.line_to(kui_ui::point(w * 0.36, h * 0.48));
        pb.line_to(kui_ui::point(w * 0.52, h * 0.58));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(if dark { 0x1c212c } else { 0x3f4756 }));
        // Warm sunset reflection
        for row_i in 0..4 {
            pb.reset();
            let ry = h * 0.64 + (row_i as f32) * 8.0;
            let rw = max(18.0, w * (0.50 - (row_i as f32) * 0.08));
            pb.add_rect(w * 0.66 - rw * 0.5, ry, rw, 2.2);
            pb.fill_into(dl, kui_ui::rgb(0xf5c89e).opacity(0.38));
        }
    }

    kui_ui::div(ui)
        .w(w).h(h).rounded(radius).overflow_hidden()
        .child(kui_ui::canvas_el(ui, w, h, dl.vertices))
}

fn build_dots_grid(ui: kui_ui::Ui&, w: f32, h: f32, dot_color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    var y: f32 = 12.0;
    while y < h {
        var x: f32 = 12.0;
        while x < w {
            pb.reset();
            pb.add_rect(x, y, 2.0, 2.0);
            pb.fill_into(dl, dot_color);
            x += 22.0;
        }
        y += 22.0;
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_dock(dock: Dock&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(dock.id_str);
    let sel_eid = kui_ui::eid_child(base, "sel-slide");
    let tray_eid = kui_ui::eid_child(base, "tray-slide");
    let tip_eid = kui_ui::eid_child(base, "tip-slide");
    var changed = false;

    // 4 shape group members matching upstream extra_story/dock.rs
    let shape_members: DockItem[4] = [
        dock_item("rectangle", kui::tr(ui, "Rectangle", "矩形"), DockIcon.Rectangle, "R"),
        dock_item("ellipse", kui::tr(ui, "Ellipse", "椭圆"), DockIcon.Ellipse, "O"),
        dock_item("triangle", kui::tr(ui, "Triangle", "三角形"), DockIcon.Triangle, ""),
        dock_item("star", kui::tr(ui, "Star", "星形"), DockIcon.Star, ""),
    ];
    let shown_shape = max(0, min(3, dock.shape_shown));
    let shown_shape_item = shape_members[shown_shape];

    // 6 dock tool slots matching upstream extra_story/dock.rs
    let slots: DockItem[6] = [
        dock_item("move", kui::tr(ui, "Move", "移动"), DockIcon.Pointer, "V"),
        dock_item("hand", kui::tr(ui, "Hand", "抓手"), DockIcon.Hand, "H"),
        dock_item("shapes", kui::tr(ui, "Shapes", "形状"), shown_shape_item.icon, shown_shape_item.shortcut, 0, 4),
        dock_item("text", kui::tr(ui, "Text", "文本"), DockIcon.Text, "T"),
        dock_item("note", kui::tr(ui, "Sticky note", "便签"), DockIcon.Note, "N"),
        dock_item("comment", kui::tr(ui, "Comment", "评论"), DockIcon.Comment, "C", dock.comment_badge),
    ];

    // Keyboard shortcuts (V, H, R, O, T, N, C) & Escape to close tray
    if ui.key_pressed_named("Escape") && dock.open_slot >= 0 {
        dock.open_slot = -1;
    }
    if ui.key_pressed_named("v") || ui.key_pressed_named("V") { dock.value = "move"; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("h") || ui.key_pressed_named("H") { dock.value = "hand"; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("r") || ui.key_pressed_named("R") { dock.value = "rectangle"; dock.shape_shown = 0; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("o") || ui.key_pressed_named("O") { dock.value = "ellipse"; dock.shape_shown = 1; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("t") || ui.key_pressed_named("T") { dock.value = "text"; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("n") || ui.key_pressed_named("N") { dock.value = "note"; dock.open_slot = -1; changed = true; }
    if ui.key_pressed_named("c") || ui.key_pressed_named("C") { dock.value = "comment"; dock.open_slot = -1; changed = true; }

    // Process slot & tray member clicks
    for i in 0..6 {
        let seid = kui_ui::eid_child(base, str("slot-", slots[i].id));
        if ui.was_clicked(seid) {
            dock.roving = i;
            if slots[i].member_count > 0 {
                if dock.open_slot == i {
                    dock.open_slot = -1;
                } else {
                    dock.open_slot = i;
                    dock.retained_slot = i;
                }
                dock.value = shape_members[shown_shape].id;
            } else {
                dock.open_slot = -1;
                dock.value = slots[i].id;
            }
            changed = true;
        }
    }
    if dock.open_slot == 2 {
        for j in 0..4 {
            let meid = kui_ui::eid_child(base, str("member-", shape_members[j].id));
            if ui.was_clicked(meid) {
                dock.shape_shown = j;
                dock.value = shape_members[j].id;
                dock.open_slot = -1;
                changed = true;
            }
        }
    }

    // Active slot index from dock.value
    var active_slot: i64 = 0;
    if dock.value == "move" { active_slot = 0; }
    else if dock.value == "hand" { active_slot = 1; }
    else if dock.value == "rectangle" || dock.value == "ellipse" || dock.value == "triangle" || dock.value == "star" || dock.value == "shapes" { active_slot = 2; }
    else if dock.value == "text" { active_slot = 3; }
    else if dock.value == "note" { active_slot = 4; }
    else if dock.value == "comment" { active_slot = 5; }

    let natural_width = 5.0 * STEP + SLOT + 2.0 * PAD_PX; // 272px
    let bar_width = natural_width;

    // Sample gliding selection slide (0.25s)
    let sel_target = PAD_PX + (active_slot as f32) * STEP;
    var sel_x: f32 = sel_target;
    var anim_active = false;
    {
        let st .= ui.state_of(sel_eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(sel_target);
        } else {
            st.primary_slide.duration(sel_target, 0.25, rm);
        }
        let sv, sa = st.primary_slide.value(rm);
        sel_x = sv;
        if sa { anim_active = true; }
    }

    // Sample tray rise & tray horizontal center springs (0.27s open / 0.19s close)
    let tray_open = dock.open_slot == 2;
    let tray_w = min(bar_width, 2.0 * PAD_PX + MEMBER + MEMBER_STEP * 3.0);
    let tray_target_x = kui_ui::clampf(PAD_PX + 2.0 * STEP + SLOT * 0.5 - tray_w * 0.5, 0.0, max(0.0, bar_width - tray_w));
    var tray_amount: f32 = if tray_open { 1.0 } else { 0.0 };
    var tray_left: f32 = tray_target_x;
    {
        let tst .= ui.state_of(tray_eid);
        if !tst.initialized {
            tst.initialized = true;
            tst.primary_slide.reset(tray_amount);
            tst.secondary_slide.reset(tray_target_x);
        } else {
            tst.primary_slide.duration(if tray_open { 1.0 } else { 0.0 }, if tray_open { 0.27 } else { 0.19 }, rm);
            tst.secondary_slide.duration(tray_target_x, 0.22, rm);
        }
        let tv, ta = tst.primary_slide.value(rm);
        let tx, txa = tst.secondary_slide.value(rm);
        tray_amount = kui_ui::clamp01(tv);
        tray_left = tx;
        if ta || txa { anim_active = true; }
    }
    let tray_top = TRAY * tray_amount;

    // Detect hovered slot or member for floating tooltip
    var hover_kind = TargetKind.None;
    var hover_idx: i64 = 0;
    for i in 0..6 {
        let seid = kui_ui::eid_child(base, str("slot-", slots[i].id));
        if ui.is_hovered(seid) {
            hover_kind = TargetKind.Slot;
            hover_idx = i;
        }
    }
    if tray_open {
        for j in 0..4 {
            let meid = kui_ui::eid_child(base, str("member-", shape_members[j].id));
            if ui.is_hovered(meid) {
                hover_kind = TargetKind.Member;
                hover_idx = j;
            }
        }
    }

    // Build sliding selection pill + 6 tool buttons
    let tint = p.bright.opacity(0.13);
    var track = kui_ui::div(ui)
        .relative()
        .w(natural_width)
        .h(BAR)
        .flex_none()
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "dock-selection"))
                .absolute()
                .left(sel_x)
                .top(PAD_PX)
                .size(SLOT)
                .rounded(radius)
                .bg(tint)
        );

    let sel_suffix = kui::tr(ui, ", selected", "，已选中");
    for i in 0..6 {
        let item = slots[i];
        let is_sel = active_slot == i;
        let is_group = item.member_count > 0;
        let seid = kui_ui::eid_child(base, str("slot-", item.id));
        let slot_x = PAD_PX + (i as f32) * STEP;
        let icon_color = if is_sel { p.ink } else { p.secondary };
        var aria_name: u8[>..] = [];
        aria_name.append(item.label);
        if is_group {
            aria_name.append(": ");
            aria_name.append(shape_members[shown_shape].label);
            if is_sel { aria_name.append(sel_suffix); }
        }

        var btn = kui_ui::div(ui)
            .id_u64(seid)
            .role(kgpui::Role.Button)
            .aria_label(aria_name)
            .selected(is_sel)
            .tab_index(if dock.roving == i { 0 } else { -1 })
            .absolute()
            .left(slot_x)
            .top(PAD_PX)
            .size(SLOT)
            .flex_row()
            .items_center()
            .justify_center()
            .rounded(radius)
            .hover_bg(p.hover.opacity(0.4))
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(draw_dock_icon_el(ui, item.icon, 20.0, icon_color));

        if is_group {
            btn = btn.expanded(tray_open).child(
                kui_ui::div(ui)
                    .absolute()
                    .right(5.0)
                    .bottom(5.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.Down, 9.0, p.faint))
            );
        }
        if item.badge > 0 {
            btn = btn.child(
                kui_ui::div(ui)
                    .absolute()
                    .right(2.0)
                    .top(3.0)
                    .min_w(16.0)
                    .h(16.0)
                    .px_pad(4.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .rounded_full()
                    .bg(kui_ui::rgb(0xe86587))
                    .child(
                        kui_ui::text_el(ui, str(item.badge))
                            .text_size(10.0)
                            .font_semibold()
                            .text_color(kgpui::white())
                            .whitespace_nowrap()
                    )
            );
        }
        track = track.child(btn);
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Toolbar)
        .aria_label(if dock.label.len > 0 { dock.label } else { kui::tr(ui, "Tools", "工具") })
        .relative()
        .w(natural_width)
        .h(BAR)
        .flex_none()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(-TRAY)
                .w(bar_width)
                .h(TRAY + BAR)
                .child(build_surface_canvas(ui, bar_width, tray_left, tray_w, tray_top, radius, p))
        )
        .child(track);

    // Integrated rising shape group tray
    if tray_amount > 0.01 {
        var tray_row = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "dock-tray"))
            .role(kgpui::Role.Group)
            .aria_label(kui::tr(ui, "Shapes", "形状"))
            .absolute()
            .left(tray_left)
            .top(-tray_top)
            .w(tray_w)
            .h(tray_top)
            .overflow_hidden()
            .flex_row()
            .items_end()
            .pb(PAD_PX)
            .px_pad(PAD_PX)
            .gap(4.0);

        for j in 0..4 {
            let m = shape_members[j];
            let meid = kui_ui::eid_child(base, str("member-", m.id));
            let is_m_sel = shown_shape == j;
            var mbtn = kui_ui::div(ui)
                .id_u64(meid)
                .role(kgpui::Role.Button)
                .aria_label(m.label)
                .selected(is_m_sel)
                .tab_index(0)
                .size(MEMBER)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(radius)
                .opacity(tray_amount)
                .hover_bg(p.hover.opacity(0.4))
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(draw_dock_icon_el(ui, m.icon, 19.0, p.ink));
            if is_m_sel {
                mbtn = mbtn.bg(p.hover.opacity(0.65));
            }
            tray_row = tray_row.child(mbtn);
        }
        root = root.child(tray_row);
    }

    // Floating spring tooltip above hovered tool or member
    var tip_alpha: f32 = 0.0;
    var tip_x: f32 = 0.0;
    var tip_w: f32 = 64.0;
    let has_hover = hover_kind != TargetKind.None;
    var tip_lbl: const u8[:] = "";
    var tip_sc: const u8[:] = "";
    var tip_center: f32 = bar_width * 0.5;
    var tip_y: f32 = -38.0;
    if has_hover {
        if hover_kind == TargetKind.Slot {
            let it = if hover_idx == 2 { shown_shape_item } else { slots[hover_idx] };
            tip_lbl = it.label;
            tip_sc = it.shortcut;
            tip_center = PAD_PX + (hover_idx as f32) * STEP + SLOT * 0.5;
        } else {
            let it = shape_members[hover_idx];
            tip_lbl = it.label;
            tip_sc = it.shortcut;
            tip_center = tray_left + PAD_PX + MEMBER * 0.5 + (hover_idx as f32) * MEMBER_STEP;
            tip_y = -38.0 - tray_top;
        }
        let lw = ceil(kui_ui::measure_text_width(tip_lbl, 12.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Regular));
        let sw_extra: f32 = if tip_sc.len > 0 { ceil(kui_ui::measure_text_width(tip_sc, 10.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Regular)) + 16.0 } else { 0.0 };
        tip_w = min(bar_width, lw + 22.0 + sw_extra);
    }
    let tip_left_target = kui_ui::clampf(tip_center - tip_w * 0.5, 0.0, max(0.0, bar_width - tip_w));
    {
        let tst .= ui.state_of(tip_eid);
        if !tst.initialized {
            tst.initialized = true;
            tst.primary_slide.reset(0.0);
            tst.secondary_slide.reset(tip_left_target);
        } else {
            tst.primary_slide.duration(if has_hover { 1.0 } else { 0.0 }, if has_hover { 0.14 } else { 0.12 }, rm);
            if has_hover {
                tst.secondary_slide.duration(tip_left_target, 0.22, rm);
            }
        }
        let a, aa = tst.primary_slide.value(rm);
        let x, xa = tst.secondary_slide.value(rm);
        tip_alpha = kui_ui::clamp01(a);
        tip_x = x;
        if aa || xa { anim_active = true; }
    }
    if has_hover && tip_alpha > 0.01 {
        var tip = kui_ui::div(ui)
            .absolute()
            .left(tip_x)
            .top(tip_y)
            .w(tip_w)
            .h(28.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .justify_center()
            .gap(6.0)
            .rounded(radius)
            .bg(p.bright)
            .opacity(tip_alpha)
            .overflow_hidden()
            .child(kui_ui::text_el(ui, tip_lbl).text_size(12.0).text_color(p.inverse).whitespace_nowrap());
        if tip_sc.len > 0 {
            tip = tip.child(
                kui_ui::div(ui)
                    .flex_none()
                    .px_pad(4.0)
                    .py_pad(1.0)
                    .rounded(4.0)
                    .bg(p.inverse.opacity(0.14))
                    .child(kui_ui::text_el(ui, tip_sc).text_size(10.0).text_color(p.inverse).whitespace_nowrap())
            );
        }
        root = root.child(tip);
    }

    if anim_active { ui.request_animation_frame(); }
    return root, changed;
}

// Upstream extra_story/dock.rs Board demo:
// Dotted canvas with Lake Crescent & Atlantic coast photos, clickable comment pins,
// shape/note/comment placement, Reset board button, and the controlled floating Dock.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let sid = kui_ui::eid_hash("demo:dock");
    let pin0_eid = kui_ui::eid_child(sid, "pin-0");
    let pin1_eid = kui_ui::eid_child(sid, "pin-1");
    let reset_eid = kui_ui::eid_child(sid, "reset");
    let scene_eid = kui_ui::eid_child(sid, "scene");

    // Pack/unpack demo state in RetainedState
    // int_val bits:
    //   0..3: selected index (0=move,1=hand,2=rectangle,3=ellipse,4=triangle,5=star,6=text,7=note,8=comment)
    //   4..5: shape_shown (0..3)
    //   6: tray_open
    //   7: pin0_visible
    //   8: pin1_visible
    //   9..11: extra_comments (0..4)
    //   12..14: placed_shape (0=none, 1..4=shape+1)
    //   15: placed_note
    //   16: placed_text
    //   17: dirty
    var sel_code: i64 = 0;
    var shape_shown: i64 = 0;
    var tray_open = false;
    var pin0_vis = true;
    var pin1_vis = true;
    var extra_comments: i64 = 0;
    var placed_shape: i64 = 0;
    var placed_note = false;
    var placed_text = false;
    var dirty = false;

    {
        let st .= ui.state_of(sid);
        if st.initialized {
            let v = st.int_val;
            sel_code = v & 15;
            shape_shown = (v >> 4) & 3;
            tray_open = ((v >> 6) & 1) == 1;
            pin0_vis = ((v >> 7) & 1) == 1;
            pin1_vis = ((v >> 8) & 1) == 1;
            extra_comments = (v >> 9) & 7;
            placed_shape = (v >> 12) & 7;
            placed_note = ((v >> 15) & 1) == 1;
            placed_text = ((v >> 16) & 1) == 1;
            dirty = ((v >> 17) & 1) == 1;
        }
    }

    // Handle Reset button click
    if dirty && ui.was_clicked(reset_eid) {
        sel_code = 0;
        shape_shown = 0;
        tray_open = false;
        pin0_vis = true;
        pin1_vis = true;
        extra_comments = 0;
        placed_shape = 0;
        placed_note = false;
        placed_text = false;
        dirty = false;
    }

    // Handle comment pin clicks (resolve pin & decrement comment badge)
    if pin0_vis && ui.was_clicked(pin0_eid) {
        pin0_vis = false;
        dirty = true;
    }
    if pin1_vis && ui.was_clicked(pin1_eid) {
        pin1_vis = false;
        dirty = true;
    }

    // Handle clicking empty board canvas to place active tool mark
    if ui.was_clicked(scene_eid) {
        if sel_code >= 2 && sel_code <= 5 {
            placed_shape = sel_code - 1;
            dirty = true;
        } else if sel_code == 6 {
            placed_text = true;
            dirty = true;
        } else if sel_code == 7 {
            placed_note = true;
            dirty = true;
        } else if sel_code == 8 && extra_comments < 3 {
            extra_comments += 1;
            dirty = true;
        }
    }

    let sel_id: const u8[:] = if sel_code == 1 { "hand" }
        else if sel_code == 2 { "rectangle" }
        else if sel_code == 3 { "ellipse" }
        else if sel_code == 4 { "triangle" }
        else if sel_code == 5 { "star" }
        else if sel_code == 6 { "text" }
        else if sel_code == 7 { "note" }
        else if sel_code == 8 { "comment" }
        else { "move" };

    let badge_count = (if pin0_vis { 1 } else { 0 }) + (if pin1_vis { 1 } else { 0 }) + extra_comments;
    var dock = Dock {
        id_str: "dock-toolbar",
        label: kui::tr(ui, "Board tools", "画板工具"),
        value: sel_id,
        reorderable: true,
        roving: 0,
        open_slot: if tray_open { 2 } else { -1 },
        retained_slot: 2,
        shape_shown: shape_shown,
        comment_badge: badge_count,
    };

    let dock_el, dock_changed = render_dock(dock, ui);
    if dock_changed {
        if dock.value != sel_id { dirty = true; }
        sel_code = if dock.value == "hand" { 1 }
            else if dock.value == "rectangle" { 2 }
            else if dock.value == "ellipse" { 3 }
            else if dock.value == "triangle" { 4 }
            else if dock.value == "star" { 5 }
            else if dock.value == "text" { 6 }
            else if dock.value == "note" { 7 }
            else if dock.value == "comment" { 8 }
            else { 0 };
        shape_shown = dock.shape_shown;
        tray_open = dock.open_slot == 2;
    }

    // Persist demo state
    {
        let st .= ui.state_of(sid);
        st.initialized = true;
        var v: i64 = (sel_code & 15) | ((shape_shown & 3) << 4);
        if tray_open { v = v | (1 << 6); }
        if pin0_vis { v = v | (1 << 7); }
        if pin1_vis { v = v | (1 << 8); }
        v = v | ((extra_comments & 7) << 9);
        v = v | ((placed_shape & 7) << 12);
        if placed_note { v = v | (1 << 15); }
        if placed_text { v = v | (1 << 16); }
        if dirty { v = v | (1 << 17); }
        st.int_val = v;
    }

    // Responsive board geometry matching extra_story/dock.rs
    let board_w = min(522.0, max(320.0, ui.viewport_w - 32.0));
    let board_h = min(446.0, max(360.0, ui.viewport_h - 48.0));
    let compact = board_w < 420.0;

    let photo0_w = board_w * 0.26;
    let photo0_h: f32 = if compact { 128.0 } else { 171.0 };
    let photo1_w = board_w * 0.34;
    let photo1_h: f32 = if compact { 90.0 } else { 120.0 };

    var scene = kui_ui::div(ui)
        .id_u64(scene_eid)
        .relative()
        .size_full()
        .overflow_hidden()
        // Lead photo: Lake Crescent, morning
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.08)
                .top(53.0)
                .w(photo0_w)
                .flex_col()
                .gap(5.0)
                .child(build_photo_art(ui, true, photo0_w, photo0_h, radius, dark))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Lake Crescent, morning", "清晨的新月湖")).text_size(11.5).text_color(p.secondary))
        )
        // Side photo: Atlantic coast, dusk
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.56)
                .top(70.0)
                .w(photo1_w)
                .flex_col()
                .gap(5.0)
                .child(build_photo_art(ui, false, photo1_w, photo1_h, radius, dark))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Atlantic coast, dusk", "暮色中的大西洋海岸")).text_size(11.5).text_color(p.secondary))
        );

    // Placed interactive marks on the board
    if placed_shape >= 1 && placed_shape <= 4 {
        let bs = if placed_shape == 1 { BoardShape.Rectangle }
            else if placed_shape == 2 { BoardShape.Ellipse }
            else if placed_shape == 3 { BoardShape.Triangle }
            else { BoardShape.Star };
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.42)
                .top(board_h * 0.50)
                .child(render_board_shape(ui, bs, dark, radius))
        );
    }
    if placed_text {
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.36)
                .top(board_h * 0.34)
                .w(126.0)
                .h(28.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .rounded(radius)
                .bg(p.panel.opacity(0.88))
                .border_1()
                .border_color(p.line)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Board text", "画板文字")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        );
    }
    if placed_note {
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.62)
                .top(board_h * 0.54)
                .size(104.0)
                .p(8.0)
                .rounded(radius)
                .bg(p.panel.blend(kui_ui::rgb(0xd2a755).opacity(0.25)))
                .border_1()
                .border_color(kui_ui::rgb(0xd2a755).opacity(0.35))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Type here…", "输入文字…")).text_size(12.0).text_color(p.ink))
        );
    }

    // Comment Pin 0 (Lead photo)
    if pin0_vis {
        let p0_lbl = kui::tr(ui, "Lead the board with this one?", "把这张放在开头？");
        var pin0 = kui_ui::div(ui)
            .id_u64(pin0_eid)
            .role(kgpui::Role.Button)
            .aria_label(p0_lbl)
            .tab_index(0)
            .absolute()
            .left(board_w * 0.08)
            .top(14.0)
            .h(30.0)
            .px_pad(4.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .rounded(radius)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_sm()
            .cursor_pointer()
            .child(
                kui_ui::div(ui)
                    .size(22.0)
                    .flex_none()
                    .rounded_full()
                    .bg_gradient(kui_ui::rgb(0xddbd6a), kui_ui::rgb(0x8c77cc), 2.356)
            );
        if !compact {
            pin0 = pin0.child(kui_ui::text_el(ui, p0_lbl).pr(4.0).text_size(12.0).text_color(p.ink).whitespace_nowrap());
        }
        scene = scene.child(pin0);
    }

    // Comment Pin 1 (Side photo)
    if pin1_vis {
        let p1_lbl = kui::tr(ui, "Try a warmer tone", "试试暖一点的色调");
        var pin1 = kui_ui::div(ui)
            .id_u64(pin1_eid)
            .role(kgpui::Role.Button)
            .aria_label(p1_lbl)
            .tab_index(0)
            .absolute()
            .right(board_w * 0.06)
            .top(52.0)
            .h(30.0)
            .px_pad(4.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .rounded(radius)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_sm()
            .cursor_pointer();
        if !compact {
            pin1 = pin1.child(kui_ui::text_el(ui, p1_lbl).pl(4.0).text_size(12.0).text_color(p.ink).whitespace_nowrap());
        }
        pin1 = pin1.child(
            kui_ui::div(ui)
                .size(22.0)
                .flex_none()
                .rounded_full()
                .bg_gradient(kui_ui::rgb(0xbc6ec7), kui_ui::rgb(0x69c99c), 2.356)
        );
        scene = scene.child(pin1);
    }

    if extra_comments > 0 {
        let nc_lbl = kui::tr(ui, "New comment", "新评论");
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(board_w * 0.24)
                .top(board_h * 0.62)
                .h(30.0)
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .rounded(radius)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .shadow_sm()
                .child(kui::glyph_icon(ui, kui::Glyph.Comment, 12.0, p.faint))
                .child(kui_ui::text_el(ui, nc_lbl).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );
    }

    var board = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "dock-board"))
        .relative()
        .w(board_w)
        .h(board_h)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(board_w)
                .h(board_h)
                .child(build_dots_grid(ui, board_w, board_h, p.ink.opacity(0.085)))
        )
        .child(scene);

    if dirty {
        let rst_lbl = kui::tr(ui, "Reset board", "重置画板");
        board = board.child(
            kui_ui::div(ui)
                .id_u64(reset_eid)
                .role(kgpui::Role.Button)
                .aria_label(rst_lbl)
                .tab_index(0)
                .absolute()
                .right(12.0)
                .top(12.0)
                .size(32.0)
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(radius)
                .bg(p.panel)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 16.0, p.ink))
        );
    }

    // Centered floating tool dock anchored near bottom of board (bottom: 26px)
    board = board.child(
        kui_ui::div(ui)
            .absolute()
            .left(0.0)
            .right(0.0)
            .bottom(26.0)
            .flex_row()
            .justify_center()
            .child(dock_el)
    );

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(board)
}
