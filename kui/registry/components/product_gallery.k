// ProductGallery — Linen duvet set gallery with thumbnail rail, hover loupe lens, gliding swatch/size rings, and fullscreen viewer.
// Source-to-source pure-K port of KUI `components/product_gallery.rs` and `extra_story/media.rs`.

namespace kui_product_gallery;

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
import primitives.glyph;

let THUMB_W: f32 = 64.0;
let THUMB_H: f32 = 80.0;
let THUMB_STEP: f32 = 88.0;
let SWATCH_SIZE: f32 = 32.0;
let SWATCH_STEP: f32 = 44.0;
let SIZE_H: f32 = 44.0;
let LENS_SIZE: f32 = 152.0;

struct State {
    id_str: const u8[:],
    color_idx: i64 = 0,
    photo_idx: i64 = 0,
    size_idx: i64 = -1,
    bag_count: i64 = 0,
    viewer_open: bool = false,
}

fn new(id: const u8[:] = "kui-product-gallery") -> State {
    State {
        id_str: id,
        color_idx: 0,
        photo_idx: 0,
        size_idx: -1,
        bag_count: 0,
        viewer_open: false,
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

fn photo_count_for_color(color_idx: i64) -> i64 {
    if color_idx == 0 { return 3; }
    if color_idx == 1 { return 2; }
    1
}

fn swatch_color(color_idx: i64) -> kgpui::Hsla {
    if color_idx == 1 { return kui_ui::rgb(0x365541); }
    if color_idx == 2 { return kui_ui::rgb(0x6b4631); }
    kui_ui::rgb(0xdccfbc)
}

fn color_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 1 { return kui::tr(ui, "Forest", "森林绿"); }
    if idx == 2 { return kui::tr(ui, "Walnut", "胡桃"); }
    kui::tr(ui, "Oat", "燕麦")
}

fn size_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Twin", "单人"); }
    if idx == 1 { return kui::tr(ui, "Full", "双人"); }
    if idx == 2 { return kui::tr(ui, "Queen", "大床"); }
    if idx == 3 { return kui::tr(ui, "King", "特大"); }
    kui::tr(ui, "Cal king", "加长特大")
}

fn is_size_sold_out(color_idx: i64, size_idx: i64) -> bool {
    if size_idx == 3 && color_idx == 1 { return true; }
    if size_idx == 4 && (color_idx == 0 || color_idx == 1) { return true; }
    false
}

fn paint_linen_photo(dl: kui_ui::DrawList&, color_idx: i64, photo_idx: i64, w: f32, h: f32) {
    var pb = kui_ui::PathBuilder { .. };
    let base = swatch_color(color_idx);
    let light = kui_ui::mix_color(base, kui_ui::rgb(0xfbf8f2), 0.24);
    let mid = kui_ui::mix_color(base, kui_ui::rgb(0x231f1b), 0.14);
    let deep = kui_ui::mix_color(base, kui_ui::rgb(0x181512), 0.34);

    if photo_idx == 0 {
        fill_r(dl, pb, 0.0, 0.0, w, h * 0.44, kui_ui::rgb(0xe8e2d8));
        fill_r(dl, pb, 0.0, h * 0.44, w, h * 0.56, kui_ui::rgb(0xc6b8a6));
        fill_rr(dl, pb, w * 0.08, h * 0.16, w * 0.84, h * 0.28, 6.0, kui_ui::rgb(0x8c6745));
        fill_r(dl, pb, w * 0.10, h * 0.21, w * 0.80, 2.0, kui_ui::rgba(0x4b321b44));
        fill_r(dl, pb, w * 0.10, h * 0.29, w * 0.80, 2.0, kui_ui::rgba(0x4b321b44));
        fill_rr(dl, pb, w * 0.13, h * 0.26, w * 0.35, h * 0.19, 14.0, kui_ui::rgb(0xf2ece2));
        fill_rr(dl, pb, w * 0.52, h * 0.26, w * 0.35, h * 0.19, 14.0, kui_ui::rgb(0xf2ece2));
        for pi in 0..5 {
            let py = h * (0.29 + (pi as f32) * 0.028);
            fill_r(dl, pb, w * 0.15, py, w * 0.31, 1.5, base.opacity(0.38));
            fill_r(dl, pb, w * 0.54, py, w * 0.31, 1.5, base.opacity(0.38));
        }
        fill_rr(dl, pb, w * 0.05, h * 0.41, w * 0.90, h * 0.54, 14.0, base);
        fill_rr(dl, pb, w * 0.05, h * 0.41, w * 0.90, h * 0.13, 12.0, light);
        fill_rr(dl, pb, w * 0.08, h * 0.58, w * 0.84, h * 0.06, 8.0, mid.opacity(0.36));
        fill_rr(dl, pb, w * 0.10, h * 0.72, w * 0.80, h * 0.08, 10.0, deep.opacity(0.24));
        pb.reset();
        pb.move_to(kgpui::Point { x: w * 0.58, y: 0.0 });
        pb.line_to(kgpui::Point { x: w, y: 0.0 });
        pb.line_to(kgpui::Point { x: w * 0.78, y: h });
        pb.line_to(kgpui::Point { x: w * 0.24, y: h });
        pb.close();
        pb.fill_into(dl, kui_ui::rgba(0xfff7e424));
    } else if photo_idx == 1 {
        fill_r(dl, pb, 0.0, 0.0, w, h, kui_ui::rgb(0xe5dfd6));
        fill_rr(dl, pb, w * 0.12, h * 0.76, w * 0.76, h * 0.08, 20.0, kui_ui::rgba(0x30271f28));
        fill_rr(dl, pb, w * 0.13, h * 0.55, w * 0.74, h * 0.22, 16.0, deep);
        fill_rr(dl, pb, w * 0.15, h * 0.39, w * 0.70, h * 0.20, 15.0, mid);
        fill_rr(dl, pb, w * 0.17, h * 0.24, w * 0.66, h * 0.19, 14.0, base);
        fill_rr(dl, pb, w * 0.20, h * 0.26, w * 0.60, h * 0.07, 10.0, light.opacity(0.75));
        fill_r(dl, pb, w * 0.45, h * 0.23, w * 0.10, h * 0.55, kui_ui::rgba(0xf4efe6cc));
        fill_rr(dl, pb, w * 0.41, h * 0.46, w * 0.18, h * 0.06, 6.0, kui_ui::rgb(0xf7f3ec));
    } else {
        fill_r(dl, pb, 0.0, 0.0, w, h, base);
        let step_px = kui_ui::clampf(w / 22.0, 4.0, 14.0);
        let v_cnt = (w / step_px) as i64 + 1;
        for gi in 0..v_cnt {
            let pos = (gi as f32) * step_px;
            let col_v = if (gi % 2) == 0 { light.opacity(0.35) } else { mid.opacity(0.28) };
            fill_r(dl, pb, pos, 0.0, step_px * 0.42, h, col_v);
        }
        let h_cnt = (h / step_px) as i64 + 1;
        for gj in 0..h_cnt {
            let pos = (gj as f32) * step_px;
            let col_h = if (gj % 2) == 0 { light.opacity(0.28) } else { deep.opacity(0.20) };
            fill_r(dl, pb, 0.0, pos, w, step_px * 0.42, col_h);
        }
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: 0.0 });
        pb.line_to(kgpui::Point { x: w * 0.72, y: 0.0 });
        pb.line_to(kgpui::Point { x: w * 0.25, y: h });
        pb.line_to(kgpui::Point { x: 0.0, y: h });
        pb.close();
        pb.fill_into(dl, kui_ui::rgba(0xfff9ec22));
    }
}

fn render_photo_canvas(ui: kui_ui::Ui&, color_idx: i64, photo_idx: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    paint_linen_photo(dl, color_idx, photo_idx, w, h);
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let add_eid = kui_ui::eid_child(sid, "add");
    let viewer_close_eid = kui_ui::eid_child(sid, "vclose");
    let viewer_bg_eid = kui_ui::eid_child(sid, "vbg");
    let color_base = kui_ui::eid_child(sid, "col");
    let thumb_base = kui_ui::eid_child(sid, "thumb");
    let size_base = kui_ui::eid_child(sid, "sz");

    var clicked_color: i64 = -1;
    for ci in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(color_base, ci)) { clicked_color = ci; }
    }
    var clicked_thumb: i64 = -1;
    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(thumb_base, ti)) { clicked_thumb = ti; }
    }
    var clicked_size: i64 = -1;
    for si in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(size_base, si)) { clicked_size = si; }
    }
    let clicked_add = ui.was_clicked(add_eid);
    let clicked_stage = ui.was_clicked(stage_eid);
    let clicked_v_close = ui.was_clicked(viewer_close_eid) || ui.was_clicked(viewer_bg_eid) || ui.key_pressed_named("Escape");

    var color_idx: i64 = st.color_idx;
    var photo_idx: i64 = st.photo_idx;
    var size_idx: i64 = st.size_idx;
    var bag_count: i64 = st.bag_count;
    var viewer_open = st.viewer_open;
    var track_pos: f32 = 0.0;
    var rail_pos: f32 = 0.0;
    var swatch_pos: f32 = 0.0;
    var size_pos: f32 = -1.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.float_val = 0.0;
            r.float_val2 = -1.0;
            r.scroll_x = 0.0;
            r.bool_val = false;
            r.primary_slide = kui_ui::slide_new(0.0);
            r.secondary_slide = kui_ui::slide_new(0.0);
            r.hover_slide = kui_ui::slide_new(0.0);
            r.press_slide = kui_ui::slide_new(-1.0);
        }

        if clicked_color >= 0 && clicked_color != r.int_val {
            r.int_val = clicked_color;
            r.float_val = 0.0;
            r.primary_slide.reset(0.0);
            r.secondary_slide.reset(0.0);
            r.hover_slide.duration(clicked_color as f32, 0.28, ui.reduced_motion);
            let cur_sz = r.float_val2 as i64;
            if cur_sz >= 0 && is_size_sold_out(clicked_color, cur_sz) {
                r.float_val2 = -1.0;
            }
        }

        let pcount = photo_count_for_color(r.int_val);
        if clicked_thumb >= 0 && clicked_thumb < pcount {
            r.float_val = clicked_thumb as f32;
            r.primary_slide.duration(clicked_thumb as f32, 0.45, ui.reduced_motion);
            r.secondary_slide.duration(clicked_thumb as f32, 0.28, ui.reduced_motion);
        }

        if clicked_size >= 0 && !is_size_sold_out(r.int_val, clicked_size) {
            let prev_sz = r.float_val2 as i64;
            r.float_val2 = clicked_size as f32;
            if prev_sz < 0 {
                r.press_slide.reset(clicked_size as f32);
            } else {
                r.press_slide.duration(clicked_size as f32, 0.26, ui.reduced_motion);
            }
        }

        if clicked_add { r.scroll_x += 1.0; }
        if clicked_stage && !r.bool_val {
            r.bool_val = true;
        } else if r.bool_val && clicked_v_close {
            r.bool_val = false;
        }

        color_idx = r.int_val;
        photo_idx = r.float_val as i64;
        size_idx = r.float_val2 as i64;
        bag_count = r.scroll_x as i64;
        viewer_open = r.bool_val;

        let tv, ta = r.primary_slide.value(ui.reduced_motion);
        let rv, ra = r.secondary_slide.value(ui.reduced_motion);
        let swv, swa = r.hover_slide.value(ui.reduced_motion);
        let szv, sza = r.press_slide.value(ui.reduced_motion);
        track_pos = tv;
        rail_pos = rv;
        swatch_pos = swv;
        size_pos = szv;
        if ta || ra || swa || sza { needs_raf = true; }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.color_idx = color_idx;
    st.photo_idx = photo_idx;
    st.size_idx = size_idx;
    st.bag_count = bag_count;
    st.viewer_open = viewer_open;

    let edge_pad = kui_ui::clampf(ui.viewport_w * 0.04, 16.0, 36.0);
    let total_w = kui_ui::clampf(ui.viewport_w - edge_pad * 2.0, 320.0, 824.0);
    let wide = total_w > 640.0;
    let media_w = if wide { (total_w - 24.0) * 0.54 } else { total_w };
    let details_w = if wide { (total_w - 24.0) * 0.46 } else { total_w };
    let vertical_rail = media_w > 340.0;
    let stage_w = if vertical_rail { media_w - THUMB_W - 12.0 } else { media_w };
    let stage_h = kui_ui::clampf(stage_w / 0.84, 240.0, 396.0);

    let pcount = photo_count_for_color(color_idx);
    let stage_hovered = ui.is_hovered(stage_eid) && !viewer_open;
    let sb = ui.bounds_of(stage_eid);

    var slides_row = kui_ui::div(ui).flex().w(stage_w * (pcount as f32)).h(stage_h);
    for pi in 0..pcount {
        slides_row = slides_row.child(
            kui_ui::div(ui)
                .w(stage_w)
                .h(stage_h)
                .flex_none()
                .child(render_photo_canvas(ui, color_idx, pi, stage_w, stage_h)),
        );
    }

    var stage_inner = kui_ui::div(ui)
        .id_u64(stage_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Product photos", "商品图片"))
        .relative()
        .w(stage_w)
        .h(stage_h)
        .bg(p.panel)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(-track_pos * stage_w)
                .w(stage_w * (pcount as f32))
                .h(stage_h)
                .child(slides_row),
        );

    if stage_hovered && sb.size.width > 1.0 && sb.size.height > 1.0 {
        let rel_x = kui_ui::clamp01((ui.mouse_pos.x - sb.origin.x) / sb.size.width);
        let rel_y = kui_ui::clamp01((ui.mouse_pos.y - sb.origin.y) / sb.size.height);
        let lx = kui_ui::clampf(rel_x * stage_w - LENS_SIZE * 0.5, 4.0, stage_w - LENS_SIZE - 4.0);
        let ly = kui_ui::clampf(rel_y * stage_h - LENS_SIZE * 0.5, 4.0, stage_h - LENS_SIZE - 4.0);
        let zoom: f32 = 2.2;
        let zw = stage_w * zoom;
        let zh = stage_h * zoom;
        let loupe = kui_ui::div(ui)
            .absolute()
            .left(lx)
            .top(ly)
            .size(LENS_SIZE)
            .rounded_full()
            .border_2()
            .border_color(kui_ui::rgba(0xffffffcc))
            .overflow_hidden()
            .bg(p.panel)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(LENS_SIZE * 0.5 - zw * rel_x)
                    .top(LENS_SIZE * 0.5 - zh * rel_y)
                    .w(zw)
                    .h(zh)
                    .child(render_photo_canvas(ui, color_idx, photo_idx, zw, zh)),
            );
        stage_inner = stage_inner.child(loupe);
    }

    var rail = kui_ui::div(ui)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Photos", "照片"))
        .relative()
        .flex()
        .gap(8.0)
        .flex_none();
    if vertical_rail {
        rail = rail.flex_col().w(THUMB_W);
    } else {
        rail = rail.flex_row();
    }

    for rti in 0..pcount {
        let teid = kui_ui::eid_index(thumb_base, rti);
        let sel = rti == photo_idx;
        rail = rail.child(
            kui_ui::div(ui)
                .id_u64(teid)
                .role(kgpui::Role.Tab)
                .w(THUMB_W)
                .h(THUMB_H)
                .flex_none()
                .rounded(r_surf)
                .overflow_hidden()
                .opacity(if sel || ui.is_hovered(teid) { 1.0 } else { 0.62 })
                .cursor_pointer()
                .child(render_photo_canvas(ui, color_idx, rti, THUMB_W, THUMB_H)),
        );
    }

    let ring_left = if vertical_rail { -2.0 } else { rail_pos * (THUMB_W + 8.0) - 2.0 };
    let ring_top = if vertical_rail { rail_pos * THUMB_STEP - 2.0 } else { -2.0 };
    rail = rail.child(
        kui_ui::div(ui)
            .absolute()
            .left(ring_left)
            .top(ring_top)
            .w(THUMB_W + 4.0)
            .h(THUMB_H + 4.0)
            .rounded(r_surf + 2.0)
            .border_2()
            .border_color(p.ink),
    );

    let media_block = if vertical_rail {
        kui_ui::div(ui).flex().gap(12.0).flex_none().child(rail).child(stage_inner)
    } else {
        kui_ui::div(ui).flex().flex_col().gap(12.0).flex_none().child(stage_inner).child(rail)
    };

    var bag_buf: u8[>..] = [];
    format(bag_buf, bag_count);
    let bag_pill = kui_ui::div(ui)
        .h(32.0)
        .px_pad(10.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex()
        .items_center()
        .gap(6.0)
        .flex_none()
        .child(kui::glyph_icon(ui, kui::Glyph.Bag, 14.0, p.ink))
        .child(
            kui_ui::div(ui)
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, bag_buf)),
        );

    let header_block = kui_ui::div(ui)
        .w_full()
        .flex()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex()
                .items_start()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .text_size(24.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Washed linen duvet set", "水洗亚麻被套组"))),
                )
                .child(bag_pill),
        )
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(10.0)
                .child(kui_ui::div(ui).text_size(20.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, "$248")))
                .child(kui_ui::div(ui).text_size(13.0).text_color(p.faint).child(kui_ui::text_el(ui, kui::tr(ui, "From $188 · queen shown", "单件 $188 · 展示为大床")))),
        )
        .child(
            kui_ui::div(ui)
                .text_size(13.5)
                .text_color(p.secondary)
                .child(kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Stonewashed European flax that softens with every wash. Hover the photo to look closer.",
                        "石洗欧洲亚麻，越洗越柔。把指针移到图片上可以细看纹理。",
                    ),
                )),
        );

    var swatches = kui_ui::div(ui).role(kgpui::Role.RadioGroup).relative().flex().gap(12.0);
    for swi in 0..3 {
        let sweid = kui_ui::eid_index(color_base, swi);
        swatches = swatches.child(
            kui_ui::div(ui)
                .id_u64(sweid)
                .role(kgpui::Role.RadioButton)
                .aria_label(color_label(ui, swi))
                .size(SWATCH_SIZE)
                .rounded_full()
                .bg(swatch_color(swi))
                .border_1()
                .border_color(p.line)
                .cursor_pointer(),
        );
    }
    swatches = swatches.child(
        kui_ui::div(ui)
            .absolute()
            .left(swatch_pos * SWATCH_STEP - 2.0)
            .top(-2.0)
            .size(SWATCH_SIZE + 4.0)
            .rounded_full()
            .border_2()
            .border_color(p.ink),
    );

    let color_picker = kui_ui::div(ui)
        .flex()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(8.0)
                .text_size(14.0)
                .child(kui_ui::div(ui).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Color", "颜色"))))
                .child(kui_ui::div(ui).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, color_label(ui, color_idx)))),
        )
        .child(swatches);

    let size_val_str = if size_idx >= 0 && size_idx < 5 {
        size_label(ui, size_idx)
    } else {
        kui::tr(ui, "Select a size", "选择尺码")
    };
    let size_gap: f32 = 5.0;
    let slot_w = kui_ui::clampf((details_w - size_gap * 4.0) / 5.0, 52.0, 82.0);
    var sizes_row = kui_ui::div(ui).role(kgpui::Role.RadioGroup).relative().flex().gap(size_gap);

    if size_idx >= 0 {
        sizes_row = sizes_row.child(
            kui_ui::div(ui)
                .absolute()
                .left(kui_ui::clampf(size_pos, 0.0, 4.0) * (slot_w + size_gap))
                .top(0.0)
                .w(slot_w)
                .h(SIZE_H)
                .rounded(r_surf)
                .bg(p.ink),
        );
    }

    for szi in 0..5 {
        let szeid = kui_ui::eid_index(size_base, szi);
        let unavail = is_size_sold_out(color_idx, szi);
        let sel = size_idx == szi;
        let tcol = if unavail { p.faint } else if sel { p.inverse } else { p.ink };
        let slbl = size_label(ui, szi);
        var sbtn = kui_ui::div(ui)
            .id_u64(szeid)
            .role(kgpui::Role.RadioButton)
            .aria_label(slbl)
            .relative()
            .w(slot_w)
            .h(SIZE_H)
            .rounded(r_surf)
            .border_1()
            .border_color(if sel { p.ink } else { p.line })
            .flex()
            .items_center()
            .justify_center()
            .text_size(12.5)
            .font_medium()
            .text_color(tcol)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, slbl));

        if !unavail {
            sbtn = sbtn.cursor_pointer();
        } else {
            sbtn = sbtn.opacity(0.55).child(
                kui_ui::div(ui)
                    .absolute()
                    .top(SIZE_H * 0.5)
                    .left(6.0)
                    .w(slot_w - 12.0)
                    .h(1.0)
                    .bg(p.faint),
            );
        }
        sizes_row = sizes_row.child(sbtn);
    }

    let size_picker = kui_ui::div(ui)
        .flex()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(8.0)
                .text_size(14.0)
                .child(kui_ui::div(ui).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Size", "尺码"))))
                .child(kui_ui::div(ui).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, size_val_str))),
        )
        .child(sizes_row);

    let add_lbl = kui::tr(ui, "Add to bag", "加入购物袋");
    let add_btn = kui_ui::div(ui)
        .id_u64(add_eid)
        .role(kgpui::Role.Button)
        .aria_label(add_lbl)
        .w_full()
        .h(46.0)
        .rounded(r_surf)
        .bg(if ui.is_hovered(add_eid) { kui::primary_hover(p, 0.12) } else { p.bright })
        .flex()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .text_size(15.0)
        .font_medium()
        .text_color(p.inverse)
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, add_lbl));

    let sold_out_note: const u8[:] = if color_idx == 0 {
        kui::tr(ui, "Sold out in oat: Cal king", "燕麦色缺货：加长特大")
    } else if color_idx == 1 {
        kui::tr(ui, "Sold out in forest: King, Cal king", "森林绿色缺货：特大、加长特大")
    } else {
        ""
    };

    var details = kui_ui::div(ui)
        .w(details_w)
        .min_w_0()
        .flex()
        .flex_col()
        .gap(16.0)
        .child(header_block)
        .child(color_picker)
        .child(size_picker)
        .child(add_btn);

    if sold_out_note.len > 0 {
        details = details.child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.faint)
                .child(kui_ui::text_el(ui, sold_out_note)),
        );
    }

    var body = kui_ui::div(ui)
        .w(total_w)
        .flex()
        .gap(24.0)
        .child(media_block)
        .child(details);
    if wide {
        body = body.flex_row().items_start();
    } else {
        body = body.flex_col();
    }

    var root = kui_ui::div(ui)
        .relative()
        .w_full()
        .p(edge_pad)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .justify_center()
        .child(body);

    if viewer_open {
        let vw = kui_ui::clampf(total_w * 0.56, 260.0, 400.0);
        let vh = vw / 0.84;
        var cnt_buf: u8[>..] = [];
        format(cnt_buf, photo_idx + 1, " / ", pcount);
        let viewer_overlay = kui_ui::div(ui)
            .id_u64(viewer_bg_eid)
            .role(kgpui::Role.Dialog)
            .aria_label(kui::tr(ui, "Product photos", "商品图片"))
            .absolute()
            .inset_0()
            .bg(p.stage.opacity(0.94))
            .flex()
            .flex_col()
            .items_center()
            .justify_center()
            .gap(12.0)
            .child(
                kui_ui::div(ui)
                    .relative()
                    .w(vw)
                    .h(vh)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .overflow_hidden()
                    .child(render_photo_canvas(ui, color_idx, photo_idx, vw, vh))
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .top(12.0)
                            .left(14.0)
                            .px_pad(10.0)
                            .h(26.0)
                            .rounded_full()
                            .bg(kui_ui::rgba(0x101215b4))
                            .flex()
                            .items_center()
                            .text_size(12.5)
                            .font_medium()
                            .text_color(kui_ui::rgb(0xf8fafc))
                            .child(kui_ui::text_el(ui, cnt_buf)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(viewer_close_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Close", "关闭"))
                            .absolute()
                            .top(12.0)
                            .right(12.0)
                            .size(34.0)
                            .rounded_full()
                            .bg(p.panel)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.ink)),
                    ),
            );
        root = root.child(viewer_overlay);
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-product-gallery-demo");
    render(st, ui)
}
