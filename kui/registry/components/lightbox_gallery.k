// PhotoExhibit — Responsive masonry gallery and a keyboard/gesture-operated image viewer.
// Pure-K port of KUI registry/src/components/lightbox_gallery.rs + family_story/navigation.rs (12 Apollo 17 photographs).

namespace kui_lightbox_gallery;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct GalleryPhoto {
    title_en: const u8[:],
    title_zh: const u8[:],
    caption: const u8[:],
    ratio: f32 = 1.0,
    scene: i64 = 0,
}

struct GallerySelection {
    active: i64 = -1,
}

struct PhotoExhibit {
    id_str: const u8[:],
    photos: GalleryPhoto[12],
    active: i64 = -1,
    zoom: f32 = 1.0,
    offset_x: f32 = 0.0,
    offset_y: f32 = 0.0,
    dragging: bool = false,
    drag_start_x: f32 = 0.0,
    drag_start_y: f32 = 0.0,
    base_off_x: f32 = 0.0,
    base_off_y: f32 = 0.0,
}

fn new(id: const u8[:] = "lightbox-gallery") -> PhotoExhibit {
    // Exact 12 upstream NASA Apollo 17 photographs from family_story/navigation.rs
    PhotoExhibit {
        id_str: id,
        photos: [
            GalleryPhoto { title_en: "Panorama I", title_zh: "月面全景一", caption: "NASA · Apollo 17 · jsc2004e52772", ratio: 1.509, scene: 0 },
            GalleryPhoto { title_en: "Ejecta experiment", title_zh: "溅射物实验", caption: "NASA · Apollo 17 · S72-37257", ratio: 0.801, scene: 1 },
            GalleryPhoto { title_en: "Panorama II", title_zh: "月面全景二", caption: "NASA · Apollo 17 · jsc2004e52775", ratio: 1.000, scene: 2 },
            GalleryPhoto { title_en: "Panorama III", title_zh: "月面全景三", caption: "NASA · Apollo 17 · jsc2004e52777", ratio: 1.374, scene: 3 },
            GalleryPhoto { title_en: "Panorama IV", title_zh: "月面全景四", caption: "NASA · Apollo 17 · jsc2004e52776", ratio: 0.668, scene: 4 },
            GalleryPhoto { title_en: "Lunar surface", title_zh: "月球表面", caption: "NASA · Apollo 17 · 9312448", ratio: 0.668, scene: 5 },
            GalleryPhoto { title_en: "Sampling the boulder", title_zh: "巨石采样", caption: "NASA · Apollo 17 · 7035876", ratio: 0.751, scene: 6 },
            GalleryPhoto { title_en: "Lunar traverse", title_zh: "月面行走", caption: "NASA · Apollo 17 · 7036672", ratio: 1.509, scene: 7 },
            GalleryPhoto { title_en: "At the lunar module", title_zh: "登月舱旁", caption: "NASA · Apollo 17 · as17-134-20481", ratio: 1.509, scene: 8 },
            GalleryPhoto { title_en: "Orange soil at Shorty crater", title_zh: "短坑的橙色月壤", caption: "NASA · Apollo 17 · as17-137-20989", ratio: 0.668, scene: 9 },
            GalleryPhoto { title_en: "Command module over Taurus–Littrow", title_zh: "金牛–利特罗上空的指令舱", caption: "NASA · Apollo 17 · as17-147-22465", ratio: 1.779, scene: 10 },
            GalleryPhoto { title_en: "Beside the rover", title_zh: "月球车旁", caption: "NASA · Apollo 17 · as17-134-20476", ratio: 0.668, scene: 11 },
        ],
        active: -1,
        zoom: 1.0,
        offset_x: 0.0,
        offset_y: 0.0,
        dragging: false,
        drag_start_x: 0.0,
        drag_start_y: 0.0,
        base_off_x: 0.0,
        base_off_y: 0.0,
    }
}

fn open_photo(ex: PhotoExhibit&, idx: i64) {
    if idx < 0 || idx >= 12 { return; }
    ex.active = idx;
    ex.zoom = 1.0;
    ex.offset_x = 0.0;
    ex.offset_y = 0.0;
    ex.dragging = false;
}

fn close_photo(ex: PhotoExhibit&) {
    ex.active = -1;
    ex.zoom = 1.0;
    ex.offset_x = 0.0;
    ex.offset_y = 0.0;
    ex.dragging = false;
}

fn step_photo(ex: PhotoExhibit&, delta: i64) {
    if ex.active < 0 { return; }
    let next = (ex.active + delta + 12) % 12;
    open_photo(ex, next);
}

// Bespoke vector photography of Apollo 17 Taurus-Littrow lunar scenes
fn paint_apollo_photo(ui: kui_ui::Ui&, scene: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Deep lunar vacuum sky
    let sky_c = if scene == 10 { kui_ui::rgb(0x06080f) } else { kui_ui::rgb(0x0a0b0e) };
    pb.reset();
    pb.add_rect(0.0, 0.0, w, h);
    pb.fill_into(dl, sky_c);

    // Subtle stars + camera reseau crosses (+)
    for s in 0..8 {
        let sx = w * (0.09 + ((s * 37 + scene * 19) % 83) / 100.0);
        let sy = h * (0.07 + ((s * 23 + scene * 11) % 34) / 100.0);
        pb.reset();
        pb.add_circle(sx, sy, 1.0, 8);
        pb.fill_into(dl, kgpui::white().opacity(0.45));
    }

    // Earth orb or sun flare in sky for selected frames
    if scene == 0 || scene == 2 || scene == 8 || scene == 10 {
        let ex = w * (if scene == 10 { 0.72 } else { 0.24 + (scene % 3) * 0.24 });
        let ey = h * 0.20;
        let er = min(w, h) * (if scene == 10 { 0.09 } else { 0.055 });
        let orb_col = if scene == 8 { kui_ui::rgb(0xfef3c7) } else { kui_ui::rgb(0x60a5fa) };
        pb.reset();
        pb.add_circle(ex, ey, er * 1.9, 20);
        pb.fill_into(dl, orb_col.opacity(0.16));
        pb.reset();
        pb.add_circle(ex, ey, er, 20);
        pb.fill_into(dl, orb_col.opacity(0.88));
        if scene != 8 {
            pb.reset();
            pb.add_circle(ex - er * 0.22, ey - er * 0.12, er * 0.45, 14);
            pb.fill_into(dl, kgpui::white().opacity(0.65));
        }
    }

    // Horizon & distant Taurus-Littrow massifs
    let horizon_y = h * (if scene == 10 { 0.62 } else if scene == 9 { 0.34 } else { 0.44 + (scene % 3) * 0.04 });
    let massif_c = if scene == 9 { kui_ui::rgb(0x4a433d) } else { kui_ui::rgb(0x52525b) };
    let regolith_mid = if scene == 9 { kui_ui::rgb(0x8c7f73) } else { kui_ui::rgb(0x9ca3af) };
    let regolith_near = if scene == 9 { kui_ui::rgb(0xd97706) } else { kui_ui::rgb(0xd4d4d8) };

    pb.reset();
    pb.move_to(kui_ui::point(0.0, h));
    for k in 0..13 {
        let u: f32 = k / 12.0;
        let ph: f32 = scene * 1.3;
        let ridge = horizon_y - h * (0.12 * abs(sin(u * 3.1 + ph)) + 0.04 * cos(u * 8.0 + ph));
        pb.line_to(kui_ui::point(u * w, ridge));
    }
    pb.line_to(kui_ui::point(w, h));
    pb.close();
    pb.fill_into(dl, massif_c);

    // Sunlit lunar plain
    pb.reset();
    pb.move_to(kui_ui::point(0.0, h));
    for k in 0..13 {
        let u: f32 = k / 12.0;
        let ph: f32 = scene * 0.9 + 0.5;
        let y = horizon_y + h * (0.07 + 0.04 * sin(u * 4.5 + ph));
        pb.line_to(kui_ui::point(u * w, y));
    }
    pb.line_to(kui_ui::point(w, h));
    pb.close();
    pb.fill_into(dl, regolith_mid);

    // Foreground regolith / Shorty crater orange soil patch / craters
    pb.reset();
    pb.move_to(kui_ui::point(0.0, h));
    for k in 0..11 {
        let u: f32 = k / 10.0;
        let y = h * (0.76 - 0.05 * cos(u * 5.2 + scene));
        pb.line_to(kui_ui::point(u * w, y));
    }
    pb.line_to(kui_ui::point(w, h));
    pb.close();
    pb.fill_into(dl, if scene == 9 { kui_ui::rgb(0xb45309).opacity(0.88) } else { regolith_near.opacity(0.85) });

    // Crater ellipses & dark shadows
    for c in 0..3 {
        let cx = w * (0.20 + ((c * 29 + scene * 17) % 64) / 100.0);
        let cy = horizon_y + h * (0.18 + c * 0.11);
        let cr = min(w, h) * (0.04 + (c % 2) * 0.025);
        pb.reset();
        pb.add_circle(cx, cy, cr, 16);
        pb.fill_into(dl, kui_ui::rgb(0x27272a).opacity(0.55));
        pb.reset();
        pb.add_circle(cx + cr * 0.25, cy + cr * 0.15, cr * 0.72, 14);
        pb.fill_into(dl, regolith_near.opacity(0.45));
    }

    // Scene-specific subjects: LM gold foil (8), boulder (6), rover (11), command module (10), astronaut (7)
    if scene == 8 {
        let lx = w * 0.56;
        let ly = horizon_y + h * 0.06;
        let ls = min(w, h) * 0.22;
        pb.reset();
        pb.add_rect(lx - ls * 0.55, ly - ls * 0.4, ls * 1.1, ls * 0.65);
        pb.fill_into(dl, kui_ui::rgb(0xd97706));
        pb.reset();
        pb.add_rect(lx - ls * 0.42, ly - ls * 0.95, ls * 0.84, ls * 0.55);
        pb.fill_into(dl, kui_ui::rgb(0xe5e7eb));
        // Landing legs
        pb.reset();
        pb.move_to(kui_ui::point(lx - ls * 0.5, ly + ls * 0.2));
        pb.line_to(kui_ui::point(lx - ls * 0.85, ly + ls * 0.75));
        pb.move_to(kui_ui::point(lx + ls * 0.5, ly + ls * 0.2));
        pb.line_to(kui_ui::point(lx + ls * 0.85, ly + ls * 0.75));
        pb.stroke_into(dl, 2.0, kui_ui::rgb(0xfbbf24));
    } else if scene == 6 {
        // Split giant boulder
        pb.reset();
        pb.move_to(kui_ui::point(w * 0.24, h * 0.78));
        pb.line_to(kui_ui::point(w * 0.34, h * 0.36));
        pb.line_to(kui_ui::point(w * 0.74, h * 0.40));
        pb.line_to(kui_ui::point(w * 0.82, h * 0.78));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x71717a));
    } else if scene == 10 {
        // Orbiting Command & Service Module
        let cx = w * 0.38;
        let cy = h * 0.32;
        let sz = min(w, h) * 0.14;
        pb.reset();
        pb.add_rect(cx - sz, cy - sz * 0.45, sz * 1.3, sz * 0.9);
        pb.fill_into(dl, kui_ui::rgb(0xd4d4d8));
        pb.reset();
        pb.move_to(kui_ui::point(cx + sz * 0.3, cy - sz * 0.45));
        pb.line_to(kui_ui::point(cx + sz * 1.1, cy));
        pb.line_to(kui_ui::point(cx + sz * 0.3, cy + sz * 0.45));
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0xf4f4f5));
    } else if scene == 11 || scene == 7 {
        // Lunar Rover & astronaut silhouette
        let rx = w * 0.52;
        let ry = h * 0.66;
        let rs = min(w, h) * 0.18;
        pb.reset();
        pb.add_rect(rx - rs, ry - rs * 0.25, rs * 1.8, rs * 0.35);
        pb.fill_into(dl, kui_ui::rgb(0xe5e7eb));
        pb.reset();
        pb.add_circle(rx - rs * 0.65, ry + rs * 0.22, rs * 0.24, 14);
        pb.fill_into(dl, kui_ui::rgb(0x3f3f46));
        pb.reset();
        pb.add_circle(rx + rs * 0.55, ry + rs * 0.22, rs * 0.24, 14);
        pb.fill_into(dl, kui_ui::rgb(0x3f3f46));
        // Dish antenna
        pb.reset();
        pb.move_to(kui_ui::point(rx + rs * 0.4, ry - rs * 0.25));
        pb.line_to(kui_ui::point(rx + rs * 0.6, ry - rs * 0.85));
        pb.stroke_into(dl, 1.8, kui_ui::rgb(0xfbbf24));
    }

    // Subtle Hasselblad fiducial cross in center
    let mx = w * 0.5;
    let my = h * 0.5;
    pb.reset();
    pb.move_to(kui_ui::point(mx - 4.0, my));
    pb.line_to(kui_ui::point(mx + 4.0, my));
    pb.move_to(kui_ui::point(mx, my - 4.0));
    pb.line_to(kui_ui::point(mx, my + 4.0));
    pb.stroke_into(dl, 0.9, kgpui::black().opacity(0.42));

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(ex: PhotoExhibit&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(ex.id_str);

    for i in 0..12 {
        let tid = kui_ui::eid_index(kui_ui::eid_child(base, "photo"), i);
        if ui.was_clicked(tid) {
            open_photo(ex, i);
        }
    }

    let prev_id = kui_ui::eid_index(kui_ui::eid_child(base, "action"), 0);
    let next_id = kui_ui::eid_index(kui_ui::eid_child(base, "action"), 1);
    let zoom_id = kui_ui::eid_index(kui_ui::eid_child(base, "action"), 2);
    let close_id = kui_ui::eid_index(kui_ui::eid_child(base, "action"), 3);
    let stage_id = kui_ui::eid_child(base, "viewer-stage");

    if ex.active >= 0 {
        if ui.was_clicked(prev_id) || ui.key_pressed_named("left") {
            step_photo(ex, -1);
        } else if ui.was_clicked(next_id) || ui.key_pressed_named("right") {
            step_photo(ex, 1);
        } else if ui.was_clicked(zoom_id) {
            ex.zoom = if ex.zoom > 1.0 { 1.0 } else { 2.0 };
            ex.offset_x = 0.0;
            ex.offset_y = 0.0;
        } else if ui.was_clicked(close_id) || ui.key_pressed_named("escape") {
            close_photo(ex);
        } else if ex.dragging {
            if ui.mouse_down_left {
                ex.offset_x = ex.base_off_x + (ui.mouse_pos.x - ex.drag_start_x);
                ex.offset_y = ex.base_off_y + (ui.mouse_pos.y - ex.drag_start_y);
            } else {
                let dx = ui.mouse_pos.x - ex.drag_start_x;
                let dy = ui.mouse_pos.y - ex.drag_start_y;
                ex.dragging = false;
                if ex.zoom <= 1.01 {
                    if abs(dy) > 70.0 && abs(dy) > abs(dx) {
                        close_photo(ex);
                    } else if abs(dx) > 45.0 {
                        step_photo(ex, if dx > 0.0 { -1 } else { 1 });
                    }
                    ex.offset_x = 0.0;
                    ex.offset_y = 0.0;
                }
            }
        } else if ui.mouse_down_left && ui.pressed_eid == stage_id {
            ex.dragging = true;
            ex.drag_start_x = ui.mouse_pos.x;
            ex.drag_start_y = ui.mouse_pos.y;
            ex.base_off_x = ex.offset_x;
            ex.base_off_y = ex.offset_y;
        }
    }

    // Responsive 2- or 3-column masonry matching upstream greedy shortest-column placement
    let width: f32 = min(522.0, max(280.0, ui.viewport_w - 40.0));
    let cols: i64 = if width < 340.0 { 2 } else { 3 };
    let col_w: f32 = (width - 8.0 * (cols - 1)) / cols;

    var heights: f32[3] = [0.0, 0.0, 0.0];
    var col_assign: i64[12] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    for i in 0..12 {
        var best_c: i64 = 0;
        for c in 1..cols {
            if heights[c] < heights[best_c] { best_c = c; }
        }
        col_assign[i] = best_c;
        let ratio = clamp(ex.photos[i].ratio, 0.25, 4.0);
        heights[best_c] = heights[best_c] + (col_w / ratio) + 8.0;
    }

    var grid = kui_ui::div(ui)
        .w(width)
        .flex_row()
        .items_start()
        .gap(8.0);

    for c in 0..cols {
        var stack = kui_ui::div(ui).w(col_w).flex_col().gap(8.0);
        for i in 0..12 {
            if col_assign[i] != c { continue; }
            let ph_data = ex.photos[i];
            let ratio = clamp(ph_data.ratio, 0.25, 4.0);
            let tile_h = clamp(col_w / ratio, 72.0, 220.0);
            let tid = kui_ui::eid_index(kui_ui::eid_child(base, "photo"), i);
            let title = kui::tr(ui, ph_data.title_en, ph_data.title_zh);
            let is_sel = ex.active == i;

            stack = stack.child(
                kui_ui::div(ui)
                    .id_u64(tid)
                    .role(kgpui::Role.Button)
                    .aria_label(title)
                    .tab_index(0)
                    .relative()
                    .w(col_w)
                    .h(tile_h)
                    .rounded(r)
                    .bg(p.hover)
                    .border_1()
                    .border_color(if is_sel { p.bright } else { p.line })
                    .overflow_hidden()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(paint_apollo_photo(ui, ph_data.scene, col_w, tile_h))
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .bottom(0.0)
                            .px_pad(7.0)
                            .py_pad(4.0)
                            .bg(kgpui::black().opacity(0.45))
                            .child(
                                kui_ui::text_el(ui, title)
                                    .text_size(11.0)
                                    .text_color(kgpui::white())
                                    .truncate()
                            )
                    )
            );
        }
        grid = grid.child(stack);
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(width)
        .flex_col()
        .gap(12.0);

    if ex.active >= 0 {
        let cur = ex.active;
        let v = ex.photos[cur];
        let v_title = kui::tr(ui, v.title_en, v.title_zh);
        let ratio = clamp(v.ratio, 0.25, 4.0);
        let max_vw = width - 24.0;
        let max_vh: f32 = 280.0;
        var vw = min(max_vw, max_vh * ratio);
        var vh = vw / ratio;
        if ex.zoom > 1.0 {
            vw = min(max_vw, vw * 1.35);
            vh = min(320.0, vh * 1.35);
        }

        let bar = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .child(
                kui_ui::div(ui)
                    .id_u64(prev_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Previous", "上一张"))
                    .tab_index(0)
                    .size(32.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Undo, 16.0, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(next_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Next", "下一张"))
                    .tab_index(0)
                    .size(32.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 16.0, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(zoom_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Zoom", "缩放"))
                    .tab_index(0)
                    .size(32.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, if ex.zoom > 1.0 { kui::Glyph.ZoomOut } else { kui::Glyph.ZoomIn }, 16.0, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(close_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Close", "关闭"))
                    .tab_index(0)
                    .size(32.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.ink))
            );

        let counter = str(cur + 1, " / 12", if ex.zoom > 1.0 { " · 200%" } else { "" });

        let viewer = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "viewer"))
            .role(kgpui::Role.Dialog)
            .aria_label(v_title)
            .w_full()
            .p(12.0)
            .rounded(r)
            .bg(kgpui::black().opacity(0.93))
            .flex_col()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::text_el(ui, counter)
                            .text_size(12.0)
                            .font_mono()
                            .text_color(kgpui::white().opacity(0.75))
                    )
                    .child(bar)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(stage_id)
                    .relative()
                    .w(vw)
                    .h(vh)
                    .rounded(r)
                    .overflow_hidden()
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .relative()
                            .left(clamp(ex.offset_x, -80.0, 80.0))
                            .top(clamp(ex.offset_y, -80.0, 80.0))
                            .child(paint_apollo_photo(ui, v.scene, vw, vh))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::text_el(ui, v_title)
                            .text_size(15.0)
                            .text_color(kgpui::white())
                    )
                    .child(
                        kui_ui::text_el(ui, v.caption)
                            .text_size(12.0)
                            .text_color(kgpui::white().opacity(0.75))
                    )
            );

        root = root.child(viewer);
    }

    root.child(grid)
}

var g_ex: PhotoExhibit = PhotoExhibit {
    id_str: "demo-lightbox-gallery",
    photos: [
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 0 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 1 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 2 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 3 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 4 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 5 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 6 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 7 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 8 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 9 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 10 },
        GalleryPhoto { title_en: "", title_zh: "", caption: "", ratio: 1.0, scene: 11 },
    ],
    active: -1,
    zoom: 1.0,
    offset_x: 0.0,
    offset_y: 0.0,
    dragging: false,
    drag_start_x: 0.0,
    drag_start_y: 0.0,
    base_off_x: 0.0,
    base_off_y: 0.0,
};
var g_ex_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_ex_init {
        g_ex = new("demo-lightbox-gallery");
        g_ex_init = true;
    }
    render(g_ex, ui)
}
