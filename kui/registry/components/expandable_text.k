// ExpandableText — Measured line clamping with overflow-dependent Read more / Show less
// spring disclosure, gradient fade mask, and ceramic teabowl product + reviews story.
// Source-to-source pure-K port of KUI registry/src/components/expandable_text.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_expandable_text;

import std;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct TextExpanded {
    expanded: bool = false,
    changed: bool = false,
}

struct ExpandableText {
    id_str: const u8[:],
    text: const u8[:],
    lines: i64 = 2,
    expanded: bool = false,
}

fn new(id: const u8[:], text: const u8[:], lines: i64 = 2) -> ExpandableText {
    ExpandableText {
        id_str: id,
        text: text,
        lines: max(1, lines),
        expanded: false,
    }
}

fn estimate_wrapped_height(text: const u8[:], col_w: f32, chinese: bool) -> f32 {
    // Approximate visual character units per line at 14px text_size
    var units: f32 = 0.0;
    for b in text {
        if (b & 0xC0) == 0x80 { continue; }
        if b >= 0x80 { units += 1.0; } else { units += 0.56; }
    }
    let char_px: f32 = if chinese { 14.2 } else { 13.5 };
    let chars_per_line = max(12.0, col_w / char_px);
    let line_count = max(1.0, ceil(units / chars_per_line));
    line_count * 21.0
}

fn render_teabowl_art(ui: kui_ui::Ui&, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Studio warm stone backdrop
    pb.add_rect(0.0, 0.0, w, h);
    pb.fill_into(dl, kui_ui::rgb(0x23201d));

    // Soft plinth shadow
    pb.reset();
    pb.add_rect(0.0, h * 0.72, w, h * 0.28);
    pb.fill_into(dl, kui_ui::rgb(0x1a1714));

    // Teabowl silhouette (curved dark stoneware bowl with tortoiseshell glaze spots)
    let cx = w * 0.5;
    let rim_y = h * 0.40;
    let base_y = h * 0.76;
    let rx = w * 0.38;
    let bx = w * 0.16;

    pb.reset();
    pb.move_to(kui_ui::point(cx - rx, rim_y));
    pb.line_to(kui_ui::point(cx + rx, rim_y));
    pb.line_to(kui_ui::point(cx + rx * 0.88, rim_y + (base_y - rim_y) * 0.52));
    pb.line_to(kui_ui::point(cx + bx, base_y));
    pb.line_to(kui_ui::point(cx - bx, base_y));
    pb.line_to(kui_ui::point(cx - rx * 0.88, rim_y + (base_y - rim_y) * 0.52));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x3a2c22));

    // Golden amber tortoiseshell glaze highlights along rim & body
    pb.reset();
    pb.add_rect(cx - rx, rim_y - 2.0, rx * 2.0, 6.0);
    pb.fill_into(dl, kui_ui::rgb(0xb88b58));

    pb.reset();
    pb.add_circle(cx - rx * 0.36, rim_y + 22.0, 12.0, 18);
    pb.fill_into(dl, kui_ui::rgb(0x8e6238).opacity(0.62));
    pb.reset();
    pb.add_circle(cx + rx * 0.28, rim_y + 30.0, 10.0, 18);
    pb.fill_into(dl, kui_ui::rgb(0xa07144).opacity(0.55));
    pb.reset();
    pb.add_circle(cx - rx * 0.08, rim_y + 44.0, 9.0, 18);
    pb.fill_into(dl, kui_ui::rgb(0x7c5330).opacity(0.50));

    // Foot ring
    pb.reset();
    pb.add_rect(cx - bx, base_y, bx * 2.0, 6.0);
    pb.fill_into(dl, kui_ui::rgb(0x524234));

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(et: ExpandableText&, ui: kui_ui::Ui&, col_w: f32) -> kui_ui::El, TextExpanded {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(et.id_str);
    let more_id = kui_ui::eid_child(base, "more");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = TextExpanded { expanded: et.expanded, changed: false };

    let max_h = 21.0 * et.lines;
    let full_h = estimate_wrapped_height(et.text, col_w, ui.chinese);
    let overflow = full_h > max_h + 2.0;

    if overflow && ui.was_clicked(more_id) {
        et.expanded = !et.expanded;
        ev = TextExpanded { expanded: et.expanded, changed: true };
    }

    var a: f32 = if et.expanded { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(a);
        }
        let dist = max(0.0, full_h - max_h);
        let dur = if et.expanded { 0.42 + min(0.10, dist / 1600.0) } else { 0.32 + min(0.05, dist / 2000.0) };
        rs.primary_slide.duration(if et.expanded { 1.0 } else { 0.0 }, dur, rm);
        let a_raw, aa = rs.primary_slide.value(rm);
        a = kui_ui::clamp01(a_raw);
        anim_active = aa;
    }
    if anim_active { ui.request_animation_frame(); }

    let cur_h = if !overflow { full_h } else { min(full_h, max_h) + max(0.0, full_h - max_h) * a };

    var clip_box = kui_ui::div(ui)
        .relative().w_full().h(cur_h).overflow_hidden()
        .child(
            kui_ui::text_el(ui, et.text)
                .text_size(14.0).line_height(21.0).text_color(p.secondary)
        );

    if overflow && a < 0.99 {
        clip_box = clip_box.child(
            kui_ui::div(ui)
                .absolute().left(0.0).right(0.0).bottom(0.0).h(18.0)
                .opacity(1.0 - a)
                .bg_gradient(p.stage.opacity(0.0), p.stage, 1.5708)
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().min_w(0.0)
        .flex_col().gap(4.0)
        .child(clip_box);

    if overflow {
        let lbl = if et.expanded {
            kui::tr(ui, "Show less", "收起")
        } else {
            kui::tr(ui, "Read more", "阅读全文")
        };
        root = root.child(
            kui_ui::div(ui)
                .id_u64(more_id)
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .expanded(et.expanded)
                .tab_index(0)
                .h(30.0).px_pad(6.0).flex_none().rounded(r).hover_bg(p.hover)
                .flex_row().items_center().justify_start().gap(4.0)
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::glyph_icon(ui, if a > 0.5 { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary))
        );
    }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:expandable-text");

    let product_txt = kui::tr(
        ui,
        "A study in glaze and clay. Dark patches gather across the surface of this teabowl while the lighter edge traces its rounded profile. Look closely at the changing color around the rim and the foot. The photograph comes from the open-access collection of the Cleveland Museum of Art.",
        "这只茶碗展示了釉色与陶土的关系。深色斑纹散落在器身表面，较浅的杯沿勾勒出流畅的轮廓。仔细观察杯沿和圈足附近，颜色会随光线悄然变化。图片来自克利夫兰艺术博物馆的开放馆藏。"
    );
    let rev0_txt = kui::tr(
        ui,
        "The walls feel substantial without making the rim heavy. We have used these for coffee every morning. The small handle fits two fingers comfortably. I reach for a saucer when the cup is fresh from the kettle.",
        "杯壁厚实，杯沿却很轻巧。我们每天早晨都用它喝咖啡。小杯把刚好能放下两根手指。刚倒入热水时，我习惯再搭配一个杯碟。"
    );
    let rev1_txt = kui::tr(
        ui,
        "Soft lines at the rim catch the light. I keep noticing new details in the glaze as I turn the bowl toward the window. The photographs reveal a much deeper and more varied surface than I expected.",
        "杯沿线条柔和。转动茶碗迎向窗边时，釉面的细节随光线变化。和最初的印象相比，照片展示出的釉色更加深邃丰富。"
    );
    let rev2_txt = kui::tr(
        ui,
        "Love the quiet contrast between the dark glaze and the rim.",
        "喜欢深色釉面和杯沿之间含蓄的对比。"
    );

    var mask: u64 = 0;
    {
        let rs .= ui.state_of(sid);
        mask = rs.int_val as u64;
    }

    let total_w = min(520.0, max(300.0, ui.viewport_w - 32.0));
    let narrow = ui.viewport_w < 380.0;
    let img_w: f32 = if narrow { 80.0 } else { 152.0 };
    let img_h: f32 = if narrow { 116.0 } else { 178.0 };

    var et0 = new("et-product", product_txt, 3);
    et0.expanded = (mask & 1) != 0;
    var et1 = new("et-rev0", rev0_txt, 2);
    et1.expanded = (mask & 2) != 0;
    var et2 = new("et-rev1", rev1_txt, 2);
    et2.expanded = (mask & 4) != 0;
    var et3 = new("et-rev2", rev2_txt, 3);
    et3.expanded = (mask & 8) != 0;

    let el0, _ = et0.render(ui, max(160.0, total_w - img_w - 16.0));
    let el1, _ = et1.render(ui, total_w);
    let el2, _ = et2.render(ui, total_w);
    let el3, _ = et3.render(ui, total_w);

    let next_mask: u64 = (if et0.expanded { 1 } else { 0 })
        | (if et1.expanded { 2 } else { 0 })
        | (if et2.expanded { 4 } else { 0 })
        | (if et3.expanded { 8 } else { 0 });
    {
        let rs .= ui.state_of(sid);
        rs.int_val = next_mask as i64;
    }

    let intro = kui_ui::div(ui)
        .w_full().flex_row().items_start().gap(14.0)
        .child(
            kui_ui::div(ui).w(img_w).h(img_h).flex_none().rounded(r).overflow_hidden()
                .child(render_teabowl_art(ui, img_w, img_h))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tortoiseshell teabowl", "玳瑁釉茶碗")).text_size(16.0).font_semibold().text_color(p.ink))
                .child(el0)
        );

    let names: const u8[:][3] = ["Hannah Walsh", "Daniel Kim", "Sofia Ramirez"];
    let inits: const u8[:][3] = ["HW", "DK", "SR"];
    let dates: const u8[:][3] = ["Sep 18", "Sep 9", "Aug 30"];
    let summaries: const u8[:][3] = [
        kui::tr(ui, "A glaze full of detail", "细节丰富的釉面"),
        kui::tr(ui, "Lovely curves", "柔和的轮廓"),
        kui::tr(ui, "Beautiful contrast", "漂亮的对比"),
    ];
    let stars: const u8[:][3] = ["★★★★★", "★★★★☆", "★★★★★"];
    let colors: u32[3] = [0x725784, 0x547890, 0x8f6f47];

    var root = kui_ui::div(ui)
        .w(total_w).max_w(520.0)
        .flex_col().gap(16.0)
        .child(intro)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reviews   4.7 from 128", "点评   4.7 分 · 128 条"))
                .text_size(14.0).font_medium().text_color(p.ink)
        );

    let review_els: kui_ui::El[3] = [el1, el2, el3];
    for i in 0..3 {
        let rev_card = kui_ui::div(ui)
            .w_full().pb(12.0).border_b_1().border_color(p.line)
            .flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).size(26.0).flex_none().rounded_full().bg(kui_ui::rgb(colors[i]))
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, inits[i]).text_size(10.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, names[i]).text_size(13.0).font_medium().text_color(p.ink).flex_1().min_w(0.0))
                    .child(kui_ui::text_el(ui, dates[i]).text_size(12.0).text_color(p.faint).flex_none().whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, str(stars[i], "   ", summaries[i])).text_size(13.0).font_medium().text_color(p.ink))
            .child(review_els[i]);
        root = root.child(rev_card);
    }

    root
}
