// GlassSegmented — A translucent, single-selection control with a fluid elastic moving indicator.
// Preserves full capsule (`radius.full`) chrome & asymmetric spring stretch.
// Source-to-source pure-K port of KUI registry/src/components/glass_segmented.rs & extra_story/inputs.rs.

namespace kui_glass_segmented;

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

struct GlassSegmentOption {
    value: const u8[:],
    label: const u8[:],
    icon: kui::Glyph = kui::Glyph.Check,
    has_icon: bool = false,
    badge: const u8[:] = "",
    disabled: bool = false,
}

struct GlassSegmentChanged {
    value: const u8[:],
    index: i64,
}

struct GlassSegmented {
    id_str: const u8[:],
    selected: i64 = 0,
    tall: bool = false, // false = 36px (small), true = 44px
    is_disabled: bool = false,
}

// Preserved public contract used by tests/all_components_test.k:
//   var gs = kui_glass_segmented::new("gs1", 0, false);
//   let gs_el, changed = gs.render(ui, labels);
fn new(id: const u8[:], selected: i64 = 0, tall: bool = false) -> GlassSegmented {
    GlassSegmented { id_str: id, selected: selected, tall: tall, is_disabled: false }
}

fn with_disabled(gs: GlassSegmented, d: bool) -> GlassSegmented {
    GlassSegmented { is_disabled: d, ..gs }
}

fn render(gs: GlassSegmented&, ui: kui_ui::Ui&, labels: const (const u8[:])[:]) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let full_r = kui::theme_global().tokens.radius.full;
    let base = kui_ui::eid_hash(gs.id_str);
    let h_px: f32 = if gs.tall { 44.0 } else { 36.0 };
    var changed = false;

    for i in 0..labels.len {
        let eid = kui_ui::eid_index(base, i);
        if !gs.is_disabled && ui.was_clicked(eid) && gs.selected != i {
            gs.selected = i;
            changed = true;
        }
    }

    let count: f32 = max(1, labels.len);
    let target_l: f32 = gs.selected;
    let target_r: f32 = target_l + 1.0;

    // Asymmetric leading/trailing spring creates the authentic liquid-glass stretch!
    var l_pos: f32 = target_l;
    var r_pos: f32 = target_r;
    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(target_l);
            st.secondary_slide = kui_ui::slide_snappy(target_r);
        }
        let cur_l, _ = st.primary_slide.value(rm);
        let forward = cur_l < target_l;
        st.primary_slide.duration(target_l, if forward { 0.50 } else { 0.26 }, rm);
        st.secondary_slide.duration(target_r, if forward { 0.26 } else { 0.50 }, rm);
        let lv, la = st.primary_slide.value(rm);
        let rv, ra = st.secondary_slide.value(rm);
        l_pos = kui_ui::clampf(lv, 0.0, count);
        r_pos = kui_ui::clampf(rv, l_pos, count);
        if la || ra { ui.request_animation_frame(); }
    }

    let stretch = min(1.0, abs(r_pos - l_pos - 1.0));
    let track_b = ui.bounds_of(base);
    let inner_w = if track_b.size.width > 12.0 { track_b.size.width - 8.0 } else { 0.0 };
    let inner_h = h_px - 8.0;

    let glass_pill_bg = if dark {
        kgpui::white().opacity(0.10).blend(p.bright.opacity(0.30))
    } else {
        kgpui::white().opacity(0.82).blend(p.bright.opacity(0.14))
    };
    let glass_pill_border = kgpui::white().opacity(if dark { 0.16 } else { 0.90 });

    var track = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.RadioGroup)
        .relative().w_full().max_w(440.0)
        .p(4.0).h(h_px)
        .rounded(full_r)
        .border_1().border_color(if dark { kgpui::white().opacity(0.12) } else { p.ink.opacity(0.12) })
        .bg(p.panel.opacity(if dark { 0.54 } else { 0.62 }))
        .shadow_md()
        .overflow_hidden()
        .flex_row().items_center();

    if inner_w > 8.0 {
        let px_left = 4.0 + (l_pos / count) * inner_w;
        let px_w = max(inner_h, ((r_pos - l_pos) / count) * inner_w);
        let top_off = 4.0 + inner_h * stretch * 0.09;
        let h_eff = inner_h * (1.0 - stretch * 0.18);
        track = track.child(
            kui_ui::div(ui)
                .absolute().left(px_left).top(top_off).w(px_w).h(h_eff)
                .rounded(full_r)
                .bg(glass_pill_bg)
                .border_1().border_color(glass_pill_border)
                .shadow_sm()
        );
    }

    for i in 0..labels.len {
        let eid = kui_ui::eid_index(base, i);
        let active = gs.selected == i;
        let hovered = !gs.is_disabled && ui.is_hovered(eid);
        let ink = if active {
            p.ink.blend(p.bright.opacity(0.70))
        } else if hovered {
            p.ink
        } else {
            p.secondary
        };

        var cell = kui_ui::div(ui)
            .id_u64(eid)
            .role(kgpui::Role.RadioButton)
            .aria_label(labels[i])
            .checked(active)
            .disabled(gs.is_disabled)
            .tab_index(if active && !gs.is_disabled { 0 } else { -1 })
            .flex_1().min_w(0.0).h(inner_h)
            .px_pad(if gs.tall { 14.0 } else { 10.0 })
            .rounded(full_r)
            .flex_row().items_center().justify_center().gap(6.0)
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, labels[i])
                    .text_size(if gs.tall { 14.0 } else { 12.5 })
                    .font_medium().text_color(ink).whitespace_nowrap()
            );
        if inner_w <= 8.0 && active {
            cell = cell.bg(glass_pill_bg).border_1().border_color(glass_pill_border).shadow_sm();
        }
        if gs.is_disabled { cell = cell.opacity(0.4).cursor_not_allowed(); }
        else { cell = cell.cursor_pointer(); }
        track = track.child(cell);
    }

    return track, changed;
}

// Painterly Lisbon coastal backdrop vector art for the 4 upstream GlassExample scenes.
fn scene_canvas(ui: kui_ui::Ui&, scene_idx: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if scene_idx == 0 {
        // Alfama at sunset: warm terracotta rooftops, golden sun, river horizon
        pb.add_rect(0.0, 0.0, w, h * 0.56);
        pb.fill_into(dl, kui_ui::rgb(0xdf8252));
        pb.reset();
        pb.add_circle(w * 0.72, h * 0.28, 34.0, 32);
        pb.fill_into(dl, kui_ui::rgb(0xfde68a).opacity(0.85));
        pb.reset();
        pb.add_rect(0.0, h * 0.54, w, h * 0.46);
        pb.fill_into(dl, kui_ui::rgb(0x3a4a63));
        // Cascading Alfama terracotta roofs
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.64 });
        pb.line_to(kgpui::Point { x: w * 0.18, y: h * 0.48 });
        pb.line_to(kgpui::Point { x: w * 0.36, y: h * 0.57 });
        pb.line_to(kgpui::Point { x: w * 0.58, y: h * 0.44 });
        pb.line_to(kgpui::Point { x: w * 0.78, y: h * 0.55 });
        pb.line_to(kgpui::Point { x: w, y: h * 0.46 });
        pb.line_to(kgpui::Point { x: w, y: h });
        pb.line_to(kgpui::Point { x: 0.0, y: h });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x8c3b2b));
    } else if scene_idx == 1 {
        // Tram through Graça: ochre street walls + classic Lisbon yellow tram 28 silhouette
        pb.add_rect(0.0, 0.0, w, h);
        pb.fill_into(dl, kui_ui::rgb(0x3b4d61));
        pb.reset();
        pb.add_rect(0.0, h * 0.62, w, h * 0.38);
        pb.fill_into(dl, kui_ui::rgb(0x272a33));
        pb.reset();
        pb.add_rounded_rect(w * 0.28, h * 0.28, w * 0.44, h * 0.42, 14.0, 14.0);
        pb.fill_into(dl, kui_ui::rgb(0xeab308));
        pb.reset();
        pb.add_rounded_rect(w * 0.32, h * 0.34, w * 0.36, h * 0.18, 6.0, 6.0);
        pb.fill_into(dl, kui_ui::rgb(0x1f2937).opacity(0.85));
    } else if scene_idx == 2 {
        // Across the Tagus: twilight indigo sky + suspension bridge towers & cables
        pb.add_rect(0.0, 0.0, w, h * 0.58);
        pb.fill_into(dl, kui_ui::rgb(0x283655));
        pb.reset();
        pb.add_rect(0.0, h * 0.58, w, h * 0.42);
        pb.fill_into(dl, kui_ui::rgb(0x18253d));
        // Bridge deck & red suspension towers
        pb.reset();
        pb.add_rect(0.0, h * 0.54, w, 6.0);
        pb.fill_into(dl, kui_ui::rgb(0xd1493f));
        pb.reset();
        pb.add_rect(w * 0.26, h * 0.22, 10.0, h * 0.44);
        pb.fill_into(dl, kui_ui::rgb(0xd1493f));
        pb.reset();
        pb.add_rect(w * 0.72, h * 0.22, 10.0, h * 0.44);
        pb.fill_into(dl, kui_ui::rgb(0xd1493f));
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.54 });
        pb.quad_to(kgpui::Point { x: w * 0.14, y: h * 0.46 }, kgpui::Point { x: w * 0.26, y: h * 0.24 });
        pb.quad_to(kgpui::Point { x: w * 0.50, y: h * 0.56 }, kgpui::Point { x: w * 0.72, y: h * 0.24 });
        pb.quad_to(kgpui::Point { x: w * 0.86, y: h * 0.46 }, kgpui::Point { x: w, y: h * 0.54 });
        pb.stroke_into(dl, 2.5, kui_ui::rgb(0xef6c60), true);
    } else {
        // Atlantic coast: deep teal ocean, foam curve, coastal cliffs
        pb.add_rect(0.0, 0.0, w, h * 0.48);
        pb.fill_into(dl, kui_ui::rgb(0x52809c));
        pb.reset();
        pb.add_rect(0.0, h * 0.48, w, h * 0.52);
        pb.fill_into(dl, kui_ui::rgb(0x175676));
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.44 });
        pb.line_to(kgpui::Point { x: w * 0.34, y: h * 0.34 });
        pb.line_to(kgpui::Point { x: w * 0.52, y: h * 0.54 });
        pb.line_to(kgpui::Point { x: 0.0, y: h * 0.64 });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x2d4a53));
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.74 });
        pb.quad_to(kgpui::Point { x: w * 0.48, y: h * 0.66 }, kgpui::Point { x: w, y: h * 0.76 });
        pb.stroke_into(dl, 4.0, kgpui::white().opacity(0.45), true);
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:glass-segmented");

    var sel0: i64 = 0;
    {
        let st .= ui.state_of(sid);
        sel0 = st.int_val;
    }

    var gs = new("glass-seg-photo", sel0, true);
    let labels: (const u8[:])[4] = [
        kui::tr(ui, "Alfama", "老城"),
        kui::tr(ui, "Tram", "电车"),
        kui::tr(ui, "Bridge", "大桥"),
        kui::tr(ui, "Coast", "海岸"),
    ];
    let control_el, _ = gs.render(ui, labels);

    {
        let st2 .= ui.state_of(sid);
        st2.int_val = gs.selected;
    }

    let titles: (const u8[:])[4] = [
        kui::tr(ui, "Alfama at sunset", "日落下的老城"),
        kui::tr(ui, "Tram through Graça", "驶过山城的电车"),
        kui::tr(ui, "Across the Tagus", "跨越塔霍河"),
        kui::tr(ui, "Atlantic coast", "大西洋海岸"),
    ];
    let cur = max(0, min(3, gs.selected));
    let card_w = min(480.0, max(300.0, ui.viewport_w - 48.0));
    let card_h: f32 = 300.0;

    kui_ui::div(ui)
        .relative().w(card_w).h(card_h)
        .rounded(r).overflow_hidden()
        .child(
            kui_ui::div(ui).absolute().inset_0()
                .child(scene_canvas(ui, cur, card_w, card_h))
        )
        .child(
            kui_ui::div(ui)
                .absolute().inset_0().p(16.0)
                .flex_col().justify_between().items_start()
                .child(
                    kui_ui::div(ui)
                        .rounded(r).bg(kgpui::black().opacity(0.38))
                        .px_pad(10.0).py_pad(7.0)
                        .child(kui_ui::text_el(ui, titles[cur]).text_size(14.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
                .child(control_el)
        )
}
