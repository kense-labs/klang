// PhotoGrid — 16-photo square album with density levels (5/3/2), favorites, and in-place filmstrip viewer.
// Source-to-source pure-K port of KUI `components/photo_grid.rs` and `extra_story/photo_grid.rs`.

namespace kui_photo_grid;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;

let PHOTO_COUNT: i64 = 16;
let GAP: f32 = 3.0;
let HEADER_H: f32 = 60.0;
let PANEL_H: f32 = 400.0;

struct State {
    id_str: const u8[:],
    columns: i64 = 3,
    active: i64 = -1,
}

fn new(id: const u8[:] = "kui-photo-grid") -> State {
    State {
        id_str: id,
        columns: 3,
        active: -1,
    }
}

fn fill_r(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rect(x, y, w, h);
    pb.fill_into(dl, col);
}

fn fill_rr(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, r: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rounded_rect(x, y, w, h, r, r);
    pb.fill_into(dl, col);
}

fn bit_for(idx: i64) -> i64 {
    var b: i64 = 1;
    for _ in 0..idx { b *= 2; }
    b
}

fn photo_title(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "A quiet room", "安静的房间"); }
    if idx == 1 { return kui::tr(ui, "Light through the dome", "穹顶上的天光"); }
    if idx == 2 { return kui::tr(ui, "The drawing room", "会客厅"); }
    if idx == 3 { return kui::tr(ui, "The Nantucket kitchen", "楠塔基特的厨房"); }
    if idx == 4 { return kui::tr(ui, "A quiet aisle", "静谧的过道"); }
    if idx == 5 { return kui::tr(ui, "Inside the synagogue", "会堂内部"); }
    if idx == 6 { return kui::tr(ui, "Glazed teabowl", "釉色茶碗"); }
    if idx == 7 { return kui::tr(ui, "The Blue Marble", "蓝色弹珠"); }
    if idx == 8 { return kui::tr(ui, "Lunar orbit", "月球轨道"); }
    if idx == 9 { return kui::tr(ui, "Apollo 17", "阿波罗十七号"); }
    if idx == 10 { return kui::tr(ui, "Preparing for flight", "飞行准备"); }
    if idx == 11 { return kui::tr(ui, "On the lunar surface", "月球表面"); }
    if idx == 12 { return kui::tr(ui, "Apollo mission photograph", "登月任务照片"); }
    if idx == 13 { return kui::tr(ui, "The lunar field", "月面考察"); }
    if idx == 14 { return kui::tr(ui, "Across the Moon", "横越月面"); }
    kui::tr(ui, "A lunar panorama", "月面全景")
}

fn photo_detail(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx < 7 { return kui::tr(ui, "Museum collection", "馆藏精选"); }
    kui::tr(ui, "Apollo archive", "阿波罗档案")
}

fn photo_ratio(idx: i64) -> f32 {
    if idx == 0 { return 338.0 / 460.0; }
    if idx == 1 { return 354.0 / 460.0; }
    if idx == 2 { return 460.0 / 366.0; }
    if idx == 3 { return 460.0 / 313.0; }
    if idx == 4 { return 398.0 / 460.0; }
    if idx == 5 { return 460.0 / 376.0; }
    if idx == 6 { return 460.0 / 322.0; }
    if idx == 7 { return 415.0 / 520.0; }
    if idx == 8 { return 427.0 / 520.0; }
    if idx == 9 { return 516.0 / 520.0; }
    if idx == 10 { return 435.0 / 520.0; }
    if idx == 11 { return 532.0 / 520.0; }
    if idx == 15 { return 660.0 / 260.0; }
    1.0
}

fn render_photo_scene(ui: kui_ui::Ui&, idx: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if idx == 0 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.72, kui_ui::rgb(0xdfd5c6));
        fill_r(dl, pb, 0.0, h * 0.72, w, h * 0.28, kui_ui::rgb(0xa48563));
        fill_rr(dl, pb, w * 0.56, h * 0.16, w * 0.28, h * 0.44, w * 0.14, kui_ui::rgb(0xfaf0dc));
        fill_rr(dl, pb, w * 0.14, h * 0.64, w * 0.46, h * 0.08, 2.0, kui_ui::rgb(0x7c593c));
    } else if idx == 1 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0x3a322b));
        fill_rr(dl, pb, w * 0.06, -h * 0.06, w * 0.88, h * 0.56, w * 0.44, kui_ui::rgb(0x6d5c4c));
        fill_rr(dl, pb, w * 0.37, h * 0.07, w * 0.26, h * 0.10, w * 0.08, kui_ui::rgb(0xf8ecd2));
        pb.reset();
        pb.move_to(kgpui::Point { x: w * 0.39, y: h * 0.16 });
        pb.line_to(kgpui::Point { x: w * 0.61, y: h * 0.16 });
        pb.line_to(kgpui::Point { x: w * 0.86, y: h * 0.86 });
        pb.line_to(kgpui::Point { x: w * 0.52, y: h * 0.86 });
        pb.close();
        pb.fill_into(dl, kui_ui::rgba(0xffe9bc46));
        fill_r(dl, pb, 0.0, h * 0.74, w, h * 0.26, kui_ui::rgb(0xc4b198));
    } else if idx == 2 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.70, kui_ui::rgb(0x556257));
        fill_r(dl, pb, 0.0, h * 0.70, w, h * 0.30, kui_ui::rgb(0x7c593c));
        fill_r(dl, pb, w * 0.30, h * 0.44, w * 0.40, h * 0.26, kui_ui::rgb(0xe2d9ce));
        fill_r(dl, pb, w * 0.38, h * 0.52, w * 0.24, h * 0.18, kui_ui::rgb(0x282320));
        fill_rr(dl, pb, w * 0.36, h * 0.14, w * 0.28, h * 0.28, w * 0.14, kui_ui::rgb(0xc8a462));
        fill_rr(dl, pb, w * 0.12, h * 0.76, w * 0.76, h * 0.18, 3.0, kui_ui::rgb(0x9b4f3d));
    } else if idx == 3 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.68, kui_ui::rgb(0xd4cbbd));
        fill_r(dl, pb, 0.0, h * 0.68, w, h * 0.32, kui_ui::rgb(0x886a4c));
        fill_r(dl, pb, w * 0.10, h * 0.18, w * 0.26, h * 0.34, kui_ui::rgb(0xf4efe4));
        fill_r(dl, pb, w * 0.46, h * 0.46, w * 0.44, h * 0.22, kui_ui::rgb(0x5a6e6a));
        fill_r(dl, pb, w * 0.44, h * 0.43, w * 0.48, h * 0.04, kui_ui::rgb(0xb48a5a));
        fill_rr(dl, pb, w * 0.18, h * 0.62, w * 0.24, h * 0.16, 4.0, kui_ui::rgb(0x9a6d43));
    } else if idx == 4 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0x2c2b30));
        fill_r(dl, pb, w * 0.18, h * 0.08, w * 0.64, h * 0.66, kui_ui::rgb(0x494750));
        fill_rr(dl, pb, w * 0.37, h * 0.16, w * 0.26, h * 0.26, w * 0.13, kui_ui::rgb(0xd8a86a));
        fill_rr(dl, pb, w * 0.42, h * 0.21, w * 0.16, h * 0.16, w * 0.08, kui_ui::rgb(0x7099c4));
        fill_r(dl, pb, 0.0, h * 0.74, w, h * 0.26, kui_ui::rgb(0x857f76));
    } else if idx == 5 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.72, kui_ui::rgb(0xc8baa5));
        fill_r(dl, pb, 0.0, h * 0.72, w, h * 0.28, kui_ui::rgb(0x765940));
        fill_rr(dl, pb, w * 0.22, h * 0.14, w * 0.56, h * 0.50, w * 0.28, kui_ui::rgb(0x8f765b));
        fill_rr(dl, pb, w * 0.32, h * 0.26, w * 0.36, h * 0.36, w * 0.18, kui_ui::rgb(0xf4e3be));
        fill_r(dl, pb, w * 0.10, h * 0.66, w * 0.80, h * 0.08, kui_ui::rgb(0x5b422d));
    } else if idx == 6 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.70, kui_ui::rgb(0x252423));
        fill_r(dl, pb, 0.0, h * 0.70, w, h * 0.30, kui_ui::rgb(0x3a3632));
        fill_rr(dl, pb, w * 0.24, h * 0.34, w * 0.52, h * 0.42, w * 0.20, kui_ui::rgb(0x526b62));
        fill_rr(dl, pb, w * 0.26, h * 0.34, w * 0.48, h * 0.14, w * 0.10, kui_ui::rgb(0x8ba89c));
        fill_r(dl, pb, w * 0.36, h * 0.74, w * 0.28, h * 0.06, kui_ui::rgb(0x4b3b2f));
    } else if idx == 7 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0x090c12));
        let d = min(w, h) * 0.72;
        let ox = (w - d) * 0.5;
        let oy = (h - d) * 0.5;
        fill_rr(dl, pb, ox, oy, d, d, d * 0.5, kui_ui::rgb(0x24569e));
        fill_rr(dl, pb, ox + d * 0.16, oy + d * 0.18, d * 0.42, d * 0.36, d * 0.16, kui_ui::rgb(0xb89668));
        fill_rr(dl, pb, ox + d * 0.26, oy + d * 0.66, d * 0.48, d * 0.22, d * 0.11, kui_ui::rgb(0xeaf2f8));
        fill_rr(dl, pb, ox + d * 0.12, oy + d * 0.44, d * 0.66, d * 0.14, d * 0.07, kui_ui::rgba(0xffffff88));
    } else if idx == 8 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0x080a0f));
        fill_rr(dl, pb, -w * 0.12, h * 0.46, w * 1.24, h * 0.85, w * 0.60, kui_ui::rgb(0x9a9894));
        fill_rr(dl, pb, w * 0.26, h * 0.62, w * 0.16, w * 0.12, w * 0.06, kui_ui::rgb(0x767470));
        fill_rr(dl, pb, w * 0.58, h * 0.70, w * 0.22, w * 0.14, w * 0.07, kui_ui::rgb(0x7c7a75));
        fill_rr(dl, pb, w * 0.64, h * 0.18, w * 0.14, w * 0.14, w * 0.07, kui_ui::rgb(0x4b82c8));
    } else if idx == 9 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.68, kui_ui::rgb(0x0b0d12));
        fill_r(dl, pb, 0.0, h * 0.68, w, h * 0.32, kui_ui::rgb(0x8c8a85));
        fill_rr(dl, pb, w * 0.34, h * 0.32, w * 0.32, h * 0.24, 6.0, kui_ui::rgb(0xcfa146));
        fill_rr(dl, pb, w * 0.38, h * 0.20, w * 0.24, h * 0.16, 8.0, kui_ui::rgb(0xc6c8cc));
        fill_r(dl, pb, w * 0.28, h * 0.54, 3.0, h * 0.20, kui_ui::rgb(0xbeb8aa));
        fill_r(dl, pb, w * 0.69, h * 0.54, 3.0, h * 0.20, kui_ui::rgb(0xbeb8aa));
    } else if idx == 10 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.76, kui_ui::rgb(0x2d4a72));
        fill_r(dl, pb, 0.0, h * 0.76, w, h * 0.24, kui_ui::rgb(0x3b423c));
        fill_r(dl, pb, w * 0.45, h * 0.14, w * 0.10, h * 0.62, kui_ui::rgb(0xf0f2f4));
        fill_r(dl, pb, w * 0.45, h * 0.30, w * 0.10, h * 0.08, kui_ui::rgb(0x1f2226));
        fill_r(dl, pb, w * 0.45, h * 0.56, w * 0.10, h * 0.06, kui_ui::rgb(0x1f2226));
        fill_r(dl, pb, w * 0.32, h * 0.20, w * 0.09, h * 0.56, kui_ui::rgb(0xb54b38));
    } else if idx == 11 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.58, kui_ui::rgb(0x0c0e13));
        fill_r(dl, pb, 0.0, h * 0.58, w, h * 0.42, kui_ui::rgb(0x9a9791));
        fill_rr(dl, pb, w * 0.38, h * 0.26, w * 0.24, h * 0.22, w * 0.11, kui_ui::rgb(0xeaeae6));
        fill_rr(dl, pb, w * 0.42, h * 0.31, w * 0.16, h * 0.11, w * 0.05, kui_ui::rgb(0xc8993e));
        fill_rr(dl, pb, w * 0.34, h * 0.46, w * 0.32, h * 0.30, 8.0, kui_ui::rgb(0xe2e2dd));
    } else if idx == 12 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.56, kui_ui::rgb(0x0a0c10));
        fill_r(dl, pb, 0.0, h * 0.56, w, h * 0.44, kui_ui::rgb(0x94918c));
        fill_r(dl, pb, w * 0.42, h * 0.24, 3.0, h * 0.50, kui_ui::rgb(0xd4d6d8));
        fill_r(dl, pb, w * 0.45, h * 0.26, w * 0.28, h * 0.18, kui_ui::rgb(0xc24844));
        fill_r(dl, pb, w * 0.45, h * 0.26, w * 0.12, h * 0.10, kui_ui::rgb(0x2a4578));
    } else if idx == 13 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.46, kui_ui::rgb(0x090b0f));
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.52 });
        pb.line_to(kgpui::Point { x: w * 0.38, y: h * 0.34 });
        pb.line_to(kgpui::Point { x: w, y: h * 0.48 });
        pb.line_to(kgpui::Point { x: w, y: h });
        pb.line_to(kgpui::Point { x: 0.0, y: h });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x888580));
        fill_rr(dl, pb, w * 0.54, h * 0.52, w * 0.32, h * 0.26, 10.0, kui_ui::rgb(0xb4b1aa));
        fill_rr(dl, pb, w * 0.58, h * 0.56, w * 0.16, h * 0.18, 6.0, kui_ui::rgb(0x585652));
    } else if idx == 14 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0x080a0e));
        let d = min(w, h) * 0.74;
        let ox = (w - d) * 0.5;
        let oy = (h - d) * 0.5;
        fill_rr(dl, pb, ox, oy, d, d, d * 0.5, kui_ui::rgb(0xc7c4be));
        fill_rr(dl, pb, ox + d * 0.18, oy + d * 0.24, d * 0.34, d * 0.28, d * 0.14, kui_ui::rgb(0x888682));
        fill_rr(dl, pb, ox + d * 0.46, oy + d * 0.48, d * 0.30, d * 0.26, d * 0.12, kui_ui::rgb(0x74726e));
        fill_rr(dl, pb, ox + d * 0.54, oy + d * 0.20, d * 0.16, d * 0.16, d * 0.08, kui_ui::rgb(0x9e9c96));
    } else {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.44, kui_ui::rgb(0x0a0c11));
        fill_r(dl, pb, 0.0, h * 0.44, w, h * 0.56, kui_ui::rgb(0x9b9892));
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.44 });
        pb.line_to(kgpui::Point { x: w * 0.28, y: h * 0.32 });
        pb.line_to(kgpui::Point { x: w * 0.62, y: h * 0.40 });
        pb.line_to(kgpui::Point { x: w * 0.85, y: h * 0.30 });
        pb.line_to(kgpui::Point { x: w, y: h * 0.42 });
        pb.line_to(kgpui::Point { x: w, y: h * 0.52 });
        pb.line_to(kgpui::Point { x: 0.0, y: h * 0.52 });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x7a7772));
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_heart_icon(ui: kui_ui::Ui&, size: f32, col: kgpui::Hsla, filled: bool) -> kui_ui::El {
    let frag: const u8[:] = if filled {
        "<path d=\"M12 20.4C12 20.4 3.5 14.8 3.5 8.8C3.5 5.9 5.7 3.8 8.3 3.8C10 3.8 11.4 4.7 12 6C12.6 4.7 14 3.8 15.7 3.8C18.3 3.8 20.5 5.9 20.5 8.8C20.5 14.8 12 20.4 12 20.4Z\" fill=\"currentColor\"/>"
    } else {
        "<path d=\"M12 20.4C12 20.4 3.5 14.8 3.5 8.8C3.5 5.9 5.7 3.8 8.3 3.8C10 3.8 11.4 4.7 12 6C12.6 4.7 14 3.8 15.7 3.8C18.3 3.8 20.5 5.9 20.5 8.8C20.5 14.8 12 20.4 12 20.4Z\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linejoin=\"round\"/>"
    };
    kui_ui::svg_el(ui, frag, size, 24.0, col)
}

fn render_mosaic_icon(ui: kui_ui::Ui&, cols: i64, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = if cols < 2 { 2 } else if cols > 5 { 5 } else { cols };
    let gap: f32 = 1.5;
    let side = (15.0 - ((n - 1) as f32) * gap) / (n as f32);
    for r in 0..n {
        for c in 0..n {
            fill_r(dl, pb, (c as f32) * (side + gap), (r as f32) * (side + gap), side, side, col);
        }
    }
    kui_ui::canvas_el(ui, 15.0, 15.0, dl.vertices)
}

fn render_dir_icon(ui: kui_ui::Ui&, back: bool, arrow: bool, col: kgpui::Hsla) -> kui_ui::El {
    let frag: const u8[:] = if back && arrow {
        "<path d=\"M15 12H5m0 0 4-4m-4 4 4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
    } else if back {
        "<path d=\"M12 6 7 12l5 6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
    } else {
        "<path d=\"M8 6l5 6-5 6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
    };
    kui_ui::svg_el(ui, frag, 16.0, 20.0, col)
}

fn level_for(idx: i64) -> i64 {
    if idx == 0 { return 5; }
    if idx == 1 { return 3; }
    2
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let back_eid = kui_ui::eid_child(sid, "back");
    let fav_eid = kui_ui::eid_child(sid, "fav");
    let prev_eid = kui_ui::eid_child(sid, "prev");
    let next_eid = kui_ui::eid_child(sid, "next");
    let dens_base = kui_ui::eid_child(sid, "dens");
    let tile_base = kui_ui::eid_child(sid, "tile");
    let strip_base = kui_ui::eid_child(sid, "strip");

    var clicked_cols: i64 = -1;
    for li in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(dens_base, li)) {
            clicked_cols = level_for(li);
        }
    }

    var clicked_tile: i64 = -1;
    var clicked_strip: i64 = -1;
    for pi in 0..PHOTO_COUNT {
        if ui.was_clicked(kui_ui::eid_index(tile_base, pi)) { clicked_tile = pi; }
        if ui.was_clicked(kui_ui::eid_index(strip_base, pi)) { clicked_strip = pi; }
    }

    let clicked_back = ui.was_clicked(back_eid) || ui.key_pressed_named("Escape");
    let clicked_fav = ui.was_clicked(fav_eid);
    let clicked_prev = ui.was_clicked(prev_eid);
    let clicked_next = ui.was_clicked(next_eid);

    var columns: i64 = 3;
    var active: i64 = -1;
    var fav_mask: i64 = 0;
    var viewer_t: f32 = 0.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 3;
            r.float_val = -1.0;
            r.float_val2 = (bit_for(2) + bit_for(14)) as f32;
            r.primary_slide = kui_ui::slide_new(0.0);
        }

        if clicked_cols > 0 { r.int_val = clicked_cols; }
        let cur_active = r.float_val as i64;
        if cur_active < 0 {
            if clicked_tile >= 0 {
                r.float_val = clicked_tile as f32;
                r.primary_slide.duration(1.0, 0.30, ui.reduced_motion);
            }
        } else {
            if clicked_back {
                r.float_val = -1.0;
                r.primary_slide.duration(0.0, 0.24, ui.reduced_motion);
            } else if clicked_strip >= 0 {
                r.float_val = clicked_strip as f32;
            } else if (clicked_prev || ui.key_pressed_named("ArrowLeft")) && cur_active > 0 {
                r.float_val = (cur_active - 1) as f32;
            } else if (clicked_next || ui.key_pressed_named("ArrowRight")) && cur_active + 1 < PHOTO_COUNT {
                r.float_val = (cur_active + 1) as f32;
            } else if clicked_fav {
                let mask_i = r.float_val2 as i64;
                let bit = bit_for(cur_active);
                if (mask_i & bit) != 0 {
                    r.float_val2 = (mask_i - bit) as f32;
                } else {
                    r.float_val2 = (mask_i + bit) as f32;
                }
            }
        }

        columns = r.int_val;
        active = r.float_val as i64;
        fav_mask = r.float_val2 as i64;
        let vt, va = r.primary_slide.value(ui.reduced_motion);
        viewer_t = kui_ui::clamp01(vt);
        if va { needs_raf = true; }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.columns = columns;
    st.active = active;

    var fav_count: i64 = 0;
    for fi in 0..PHOTO_COUNT {
        if (fav_mask & bit_for(fi)) != 0 { fav_count += 1; }
    }

    let panel_w = kui_ui::clampf(ui.viewport_w - 48.0, 310.0, 522.0);
    let compact = panel_w < 440.0;

    var cnt_buf: u8[>..] = [];
    format(cnt_buf, PHOTO_COUNT, " ", kui::tr(ui, "photos", "张照片"));
    var meta_row = kui_ui::div(ui)
        .flex()
        .items_center()
        .gap(6.0)
        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, cnt_buf)));
    if fav_count > 0 {
        var fbuf: u8[>..] = [];
        format(fbuf, fav_count);
        meta_row = meta_row.child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(4.0)
                .pl(4.0)
                .child(render_heart_icon(ui, 13.0, p.secondary, true))
                .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, fbuf))),
        );
    }

    var density_pill = kui_ui::div(ui)
        .flex_none()
        .p(3.0)
        .gap(2.0)
        .rounded_full()
        .bg(p.hover)
        .flex()
        .items_center();

    for dli in 0..3 {
        let n = level_for(dli);
        let is_act = columns == n;
        let deid = kui_ui::eid_index(dens_base, dli);
        var dlbl: u8[>..] = [];
        format(dlbl, n, " ", kui::tr(ui, "photos per row", "张/行"));
        density_pill = density_pill.child(
            kui_ui::div(ui)
                .id_u64(deid)
                .role(kgpui::Role.Button)
                .aria_label(dlbl)
                .w(if compact { 30.0 } else { 38.0 })
                .h(30.0)
                .rounded_full()
                .bg(if is_act || ui.is_hovered(deid) { p.panel } else { kgpui::transparent_black() })
                .flex()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(render_mosaic_icon(ui, n, if is_act { p.ink } else { p.secondary })),
        );
    }

    let header = kui_ui::div(ui)
        .w(panel_w)
        .h(HEADER_H)
        .px_pad(12.0)
        .flex()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(16.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Light and distance", "光与远方"))),
                )
                .child(meta_row),
        )
        .child(density_pill);

    let grid_h = PANEL_H - HEADER_H;
    let side = (panel_w - GAP * ((columns + 1) as f32)) / (columns as f32);
    let pitch = side + GAP;

    var tiles_box = kui_ui::div(ui)
        .relative()
        .w(panel_w)
        .h(grid_h)
        .overflow_hidden();

    for ti in 0..PHOTO_COUNT {
        let row = ti / columns;
        let col = ti % columns;
        let tx = GAP + pitch * (col as f32);
        let ty = pitch * (row as f32);
        if ty < grid_h + 2.0 {
            let is_fav = (fav_mask & bit_for(ti)) != 0;
            let teid = kui_ui::eid_index(tile_base, ti);
            var cell = kui_ui::div(ui)
                .id_u64(teid)
                .role(kgpui::Role.Button)
                .aria_label(photo_title(ui, ti))
                .absolute()
                .left(tx)
                .top(ty)
                .size(side)
                .rounded(4.0)
                .overflow_hidden()
                .cursor_pointer()
                .child(render_photo_scene(ui, ti, side, side));

            if is_fav {
                cell = cell.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(6.0)
                        .bottom(5.0)
                        .child(render_heart_icon(ui, 14.0, kui_ui::rgb(0xffffff), true)),
                );
            }
            tiles_box = tiles_box.child(cell);
        }
    }

    var panel = kui_ui::div(ui)
        .relative()
        .w(panel_w)
        .h(PANEL_H)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_hidden()
        .flex()
        .flex_col()
        .child(header)
        .child(tiles_box);

    if active >= 0 && active < PHOTO_COUNT {
        let cur_title = photo_title(ui, active);
        let cur_detail = photo_detail(ui, active);
        let cur_ratio = photo_ratio(active);
        let is_fav = (fav_mask & bit_for(active)) != 0;
        var pos_buf: u8[>..] = [];
        format(pos_buf, cur_detail, " · ", active + 1, " / ", PHOTO_COUNT);

        let top_bar_h: f32 = 58.0;
        let strip_h: f32 = 58.0;
        let room_w = panel_w - 32.0;
        let room_h = PANEL_H - top_bar_h - strip_h - 12.0;
        var fit_w = room_w;
        var fit_h = fit_w / cur_ratio;
        if fit_h > room_h {
            fit_h = room_h;
            fit_w = fit_h * cur_ratio;
        }
        if fit_w > room_w { fit_w = room_w; }

        let back_btn = kui_ui::div(ui)
            .id_u64(back_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Back to all photos", "返回所有照片"))
            .size(36.0)
            .rounded_full()
            .border_1()
            .border_color(p.line)
            .bg(if ui.is_hovered(back_eid) { p.hover } else { p.panel })
            .flex()
            .items_center()
            .justify_center()
            .flex_none()
            .cursor_pointer()
            .child(render_dir_icon(ui, true, true, p.ink));

        let fav_btn = kui_ui::div(ui)
            .id_u64(fav_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Favorite", "收藏"))
            .size(36.0)
            .rounded_full()
            .border_1()
            .border_color(p.line)
            .bg(if ui.is_hovered(fav_eid) { p.hover } else { p.panel })
            .flex()
            .items_center()
            .justify_center()
            .flex_none()
            .cursor_pointer()
            .child(render_heart_icon(ui, 16.0, if is_fav { p.danger } else { p.ink }, is_fav));

        let viewer_top = kui_ui::div(ui)
            .w(panel_w)
            .h(top_bar_h)
            .px_pad(10.0)
            .flex()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(back_btn)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .items_center()
                    .child(kui_ui::div(ui).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap().child(kui_ui::text_el(ui, cur_title)))
                    .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).whitespace_nowrap().child(kui_ui::text_el(ui, pos_buf))),
            )
            .child(fav_btn);

        let stage_area = kui_ui::div(ui)
            .relative()
            .w(panel_w)
            .h(room_h + 12.0)
            .flex()
            .items_center()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(fit_w)
                    .h(fit_h)
                    .rounded(r_surf)
                    .overflow_hidden()
                    .child(render_photo_scene(ui, active, fit_w, fit_h)),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(prev_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Previous photo", "上一张"))
                    .absolute()
                    .left(10.0)
                    .top((room_h + 12.0 - 34.0) * 0.5)
                    .size(34.0)
                    .rounded_full()
                    .border_1()
                    .border_color(p.line)
                    .bg(p.panel.opacity(0.86))
                    .opacity(if active == 0 { 0.35 } else { 1.0 })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(render_dir_icon(ui, true, false, p.ink)),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(next_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Next photo", "下一张"))
                    .absolute()
                    .right(10.0)
                    .top((room_h + 12.0 - 34.0) * 0.5)
                    .size(34.0)
                    .rounded_full()
                    .border_1()
                    .border_color(p.line)
                    .bg(p.panel.opacity(0.86))
                    .opacity(if active + 1 >= PHOTO_COUNT { 0.35 } else { 1.0 })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(render_dir_icon(ui, false, false, p.ink)),
            );

        var strip_row = kui_ui::div(ui)
            .w(panel_w)
            .h(strip_h)
            .px_pad(12.0)
            .flex()
            .items_center()
            .justify_center()
            .gap(3.0)
            .overflow_hidden();

        for sti in 0..PHOTO_COUNT {
            let is_cur = sti == active;
            let tw: f32 = if is_cur { 42.0 } else { 22.0 };
            let th: f32 = 38.0;
            let seid = kui_ui::eid_index(strip_base, sti);
            strip_row = strip_row.child(
                kui_ui::div(ui)
                    .id_u64(seid)
                    .role(kgpui::Role.Button)
                    .aria_label(photo_title(ui, sti))
                    .w(tw)
                    .h(th)
                    .flex_none()
                    .rounded(4.0)
                    .border_1()
                    .border_color(if is_cur { p.bright } else { kgpui::transparent_black() })
                    .overflow_hidden()
                    .opacity(if is_cur || ui.is_hovered(seid) { 1.0 } else { 0.55 })
                    .cursor_pointer()
                    .child(render_photo_scene(ui, sti, tw, th)),
            );
        }

        let viewer = kui_ui::div(ui)
            .role(kgpui::Role.Dialog)
            .aria_label(kui::tr(ui, "Photo viewer", "照片查看器"))
            .absolute()
            .top(0.0)
            .left(0.0)
            .w(panel_w)
            .h(PANEL_H)
            .bg(p.panel.opacity(0.98 * viewer_t + 0.02))
            .flex()
            .flex_col()
            .child(viewer_top)
            .child(stage_area)
            .child(strip_row);

        panel = panel.child(viewer);
    }

    let hint_text = if active >= 0 {
        kui::tr(ui, "Swipe or scrub the filmstrip between photos. Drag down to return.", "滑动照片或拖动胶片条切换，下拉即可返回。")
    } else {
        kui::tr(ui, "Pinch, or hold Control and scroll, to zoom. Tap a photo to open it.", "捏合或按住 Control 滚动以缩放，点按照片查看。")
    };

    kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w(panel_w)
                .flex()
                .flex_col()
                .items_center()
                .gap(12.0)
                .child(panel)
                .child(kui_ui::div(ui).text_size(13.0).text_color(p.secondary).child(kui_ui::text_el(ui, hint_text))),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-photo-grid-demo");
    render(st, ui)
}
