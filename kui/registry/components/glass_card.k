// GlassCard — A 4:5 photo card with a pointer-lit frosted glass panel and measured detail disclosure.
// Source-to-source pure-K port of KUI registry/src/components/glass_card.rs,
// apps/story/src/extra_story/glass_card.rs, and apps/story/assets/glass/profile.svg.

namespace kui_glass_card;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;

let INSET: f32 = 12.0;
let EXPAND_SECONDS: f32 = 0.42;

struct State {
    id_str: const u8[:],
    open: bool = false,
    following: bool = false,
    booked: bool = false,
    tilt_deg: f32 = 6.0,
    progress: kui_ui::Slide = kui_ui::Slide {},
    fade: kui_ui::Slide = kui_ui::Slide {},
    ptr_x: kui_ui::Slide = kui_ui::Slide {},
    ptr_y: kui_ui::Slide = kui_ui::Slide {},
    highlight: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "profile-card") -> State {
    State {
        id_str: id,
        open: false,
        following: false,
        booked: false,
        tilt_deg: 6.0,
        progress: kui_ui::slide_new(0.0),
        fade: kui_ui::slide_new(0.0),
        ptr_x: kui_ui::slide_snappy(0.0),
        ptr_y: kui_ui::slide_snappy(0.0),
        highlight: kui_ui::slide_snappy(0.0),
    }
}

fn render_rim_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    radius: f32,
    dark: bool,
    rim: f32,
    px_norm: f32,
    py_norm: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let base_a: f32 = if dark { 0.14 } else { 0.42 };
    let edge_a = base_a + rim * 0.36;
    pb.add_rounded_rect(0.5, 0.5, max(1.0, w_px - 1.0), max(1.0, h_px - 1.0), radius, radius);
    pb.stroke_into(dl, 1.0, kgpui::white().opacity(edge_a), true);

    // Pointer-oriented specular highlight arc along the lit edge of the glass panel
    if rim > 0.02 {
        let hx = (0.5 + px_norm * 0.42) * w_px;
        let hy = if py_norm <= 0.0 { 1.0 } else { h_px - 1.0 };
        pb.reset();
        pb.move_to(kgpui::Point { x: max(radius, hx - w_px * 0.28), y: hy });
        pb.line_to(kgpui::Point { x: min(w_px - radius, hx + w_px * 0.28), y: hy });
        pb.stroke_into(dl, 1.4, kgpui::white().opacity(rim * 0.48), true);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let ink = kui_ui::rgb(if dark { 0xf2f2f2 } else { 0x0b0b0b });
    let secondary = kui_ui::rgb(if dark { 0xb5b5b5 } else { 0x585858 });
    let faint = kui_ui::rgb(if dark { 0x8c8c8c } else { 0x7d7d7d });
    let primary_bg = kui_ui::rgb(if dark { 0xbebebe } else { 0x373737 });
    let primary_text = kui_ui::rgb(if dark { 0x141414 } else { 0xffffff });
    let radius = kui::surface_radius();

    let base = kui_ui::eid_hash(st.id_str);
    let frame_eid = kui_ui::eid_child(base, "glass-frame");
    let photo_eid = kui_ui::eid_child(base, "glass-card-photo");
    let header_eid = kui_ui::eid_child(base, "glass-card-header");
    let follow_eid = kui_ui::eid_child(base, "glass-follow");
    let book_eid = kui_ui::eid_child(base, "glass-book");

    // Process button clicks inside disclosed details first so they don't collapse the panel
    var inner_clicked = false;
    if st.open && ui.was_clicked(follow_eid) {
        st.following = !st.following;
        inner_clicked = true;
    }
    if st.open && ui.was_clicked(book_eid) {
        st.booked = !st.booked;
        inner_clicked = true;
    }
    if !inner_clicked && (ui.was_clicked(header_eid) || ui.was_clicked(photo_eid)) {
        st.open = !st.open;
        st.progress.duration(if st.open { 1.0 } else { 0.0 }, EXPAND_SECONDS, ui.reduced_motion);
        st.fade.duration(if st.open { 1.0 } else { 0.0 }, if st.open { 0.18 } else { 0.14 }, ui.reduced_motion);
        ui.request_animation_frame();
    }
    if st.open && ui.key_pressed_named("escape") {
        st.open = false;
        st.progress.duration(0.0, EXPAND_SECONDS, ui.reduced_motion);
        st.fade.duration(0.0, 0.14, ui.reduced_motion);
        ui.request_animation_frame();
    }

    // Pointer tracking over the 4:5 card bounds
    let b = ui.bounds_of(frame_eid);
    let inside = b.size.width > 1.0 && b.size.height > 1.0
        && ui.mouse_pos.x >= b.origin.x && ui.mouse_pos.x <= b.origin.x + b.size.width
        && ui.mouse_pos.y >= b.origin.y && ui.mouse_pos.y <= b.origin.y + b.size.height;
    if inside && !ui.reduced_motion {
        let nx = kui_ui::clampf(2.0 * (ui.mouse_pos.x - (b.origin.x + b.size.width * 0.5)) / b.size.width, -1.0, 1.0);
        let ny = kui_ui::clampf(2.0 * (ui.mouse_pos.y - (b.origin.y + b.size.height * 0.5)) / b.size.height, -1.0, 1.0);
        st.ptr_x.set(nx, ui.reduced_motion);
        st.ptr_y.set(ny, ui.reduced_motion);
        st.highlight.set(1.0, ui.reduced_motion);
    } else {
        st.ptr_x.set(0.0, ui.reduced_motion);
        st.ptr_y.set(0.0, ui.reduced_motion);
        st.highlight.set(0.0, ui.reduced_motion);
    }

    let open_raw, open_act = st.progress.value(ui.reduced_motion);
    let fade_raw, fade_act = st.fade.value(ui.reduced_motion);
    let px_val, px_act = st.ptr_x.value(ui.reduced_motion);
    let py_val, py_act = st.ptr_y.value(ui.reduced_motion);
    let rim_val, rim_act = st.highlight.value(ui.reduced_motion);
    if open_act || fade_act || px_act || py_act || rim_act { ui.request_animation_frame(); }

    let open_t = kui_ui::clamp01(open_raw);
    let fade_t = kui_ui::clamp01(fade_raw);
    let rim = if ui.reduced_motion { 0.0 } else { kui_ui::clamp01(rim_val) };
    let px_n = if ui.reduced_motion { 0.0 } else { px_val };
    let py_n = if ui.reduced_motion { 0.0 } else { py_val };

    let card_w = min(352.0, max(280.0, ui.viewport_w - 32.0));
    let card_h = min(card_w * 1.25, max(360.0, ui.viewport_h - 48.0));
    let inset = min(INSET, card_w / 5.0);
    let header_h: f32 = 73.0;
    let body_full_h: f32 = 178.0;
    let max_body = max(0.0, card_h - inset * 2.0 - header_h);
    let panel_w = card_w - inset * 2.0;
    let panel_h = header_h + min(body_full_h, max_body) * open_t;

    // Pointer-driven subtle parallax offset matching GlassLayers::paint
    let pan_x = sin(radians(px_n * st.tilt_deg)) * 20.0;
    let pan_y = sin(radians(py_n * st.tilt_deg)) * 20.0;

    // Exact profile.svg mesh gradient art (#91d7a4 -> #d07ac5 + radial green #76ed92 + radial pink #df6ed2)
    let photo_layer = kui_ui::div(ui)
        .id_u64(photo_eid)
        .role(kgpui::Role.Button)
        .aria_label("Leon Zhu")
        .tab_index(-1)
        .cursor_pointer()
        .absolute()
        .inset_0()
        .rounded(radius)
        .overflow_hidden()
        .bg_gradient(kui_ui::rgb(0x91d7a4), kui_ui::rgb(0xd07ac5), 2.30)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(-card_w * 0.55 + pan_x)
                .top(card_h * 0.05 + pan_y)
                .child(kui_ui::radial_glow_el(ui, card_w * 1.35, card_h * 0.90, kui_ui::rgb(0x76ed92).opacity(0.72))),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(card_w * 0.25 + pan_x * 0.8)
                .top(card_h * 0.28 + pan_y * 0.8)
                .child(kui_ui::radial_glow_el(ui, card_w * 1.20, card_h * 0.86, kui_ui::rgb(0xdf6ed2).opacity(0.68))),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(card_w * 0.12 - pan_x * 0.5)
                .top(-card_h * 0.10 - pan_y * 0.5)
                .child(kui_ui::radial_glow_el(ui, card_w * 0.95, card_h * 0.65, kui_ui::rgb(0x93ceb4).opacity(0.42))),
        )
        // Bottom ambient shade gradient (0.55 -> 1.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .bottom(0.0)
                .h(card_h * 0.48)
                .bg_gradient(kgpui::transparent_black(), kgpui::black().opacity(0.14 + 0.10 * open_t), 1.5708),
        );

    // Header row inside glass panel (title, subtitle, rating aside)
    let subtitle_str = kui::tr(ui, "Design lead, Lisbon", "设计负责人 · 里斯本");
    let header_el = kui_ui::div(ui)
        .id_u64(header_eid)
        .role(kgpui::Role.Button)
        .aria_label("Leon Zhu")
        .expanded(st.open)
        .tab_index(0)
        .w_full()
        .h(header_h)
        .flex_none()
        .px_pad(16.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .cursor_pointer()
        .rounded(radius)
        .focus_ring(ink.opacity(0.85))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::text_el(ui, "Leon Zhu")
                        .text_size(16.0)
                        .line_height(22.4)
                        .font_medium()
                        .text_color(ink)
                        .truncate(),
                )
                .child(
                    kui_ui::text_el(ui, subtitle_str)
                        .text_size(14.0)
                        .line_height(19.6)
                        .text_color(secondary)
                        .truncate(),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, "★")
                        .text_size(14.0)
                        .font_medium()
                        .text_color(secondary),
                )
                .child(
                    kui_ui::text_el(ui, "4.9")
                        .text_size(14.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(ink),
                ),
        );

    let tint_base = kui_ui::rgb(if dark { 0x191919 } else { 0xffffff });
    let panel_bg = tint_base.opacity(if dark { 0.72 } else { 0.76 });

    var panel = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "glass-card-panel"))
        .absolute()
        .bottom(inset)
        .left(inset)
        .right(inset)
        .h(panel_h)
        .overflow_hidden()
        .rounded(radius)
        .bg(panel_bg)
        .shadow_md()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(render_rim_canvas(ui, panel_w, panel_h, radius, dark, rim, px_n, py_n)),
        )
        .child(header_el);

    if st.open || fade_t > 0.01 {
        let bio = kui::tr(
            ui,
            "Leads design systems at Meridian. Mentors on motion, type, and shipping small teams fast.",
            "负责 Meridian 的设计系统。指导小团队打磨动效、字体和发布流程。",
        );
        let stat_labels: const u8[:][3] = [
            kui::tr(ui, "Sessions", "场次"),
            kui::tr(ui, "Followers", "关注者"),
            kui::tr(ui, "Replies in", "回复用时"),
        ];
        let stat_vals: const u8[:][3] = [
            "128",
            "12.4k",
            kui::tr(ui, "2 h", "2 小时"),
        ];
        var stats_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .gap(8.0);
        for si in 0..3 {
            stats_row = stats_row.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::text_el(ui, stat_labels[si])
                            .text_size(12.0)
                            .line_height(17.0)
                            .text_color(faint),
                    )
                    .child(
                        kui_ui::text_el(ui, stat_vals[si])
                            .text_size(16.0)
                            .line_height(22.0)
                            .font_medium()
                            .text_color(ink),
                    ),
            );
        }

        let follow_lbl = if st.following {
            kui::tr(ui, "Following", "已关注")
        } else {
            kui::tr(ui, "Follow", "关注")
        };
        let book_lbl = if st.booked {
            kui::tr(ui, "Requested", "已申请")
        } else {
            kui::tr(ui, "Book a session", "预约会谈")
        };

        let actions_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(follow_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(follow_lbl)
                    .tab_index(0)
                    .h(40.0)
                    .flex_1()
                    .min_w_0()
                    .px_pad(8.0)
                    .rounded(radius)
                    .bg(primary_bg)
                    .hover_bg(primary_bg.blend(kgpui::white().opacity(0.12)))
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, follow_lbl)
                            .text_size(13.5)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(primary_text),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(book_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(book_lbl)
                    .tab_index(0)
                    .h(40.0)
                    .flex_1()
                    .min_w_0()
                    .px_pad(8.0)
                    .rounded(radius)
                    .bg(ink.opacity(0.08))
                    .hover_bg(ink.opacity(0.15))
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, book_lbl)
                            .text_size(13.5)
                            .font_medium()
                            .whitespace_nowrap()
                            .text_color(ink),
                    ),
            );

        panel = panel.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "glass-card-details"))
                .role(kgpui::Role.Region)
                .aria_label("Leon Zhu")
                .relative()
                .top(if ui.reduced_motion { 0.0 } else { 6.0 * (1.0 - fade_t) })
                .w_full()
                .px_pad(16.0)
                .pb(14.0)
                .flex_col()
                .gap(12.0)
                .opacity(fade_t)
                .child(
                    kui_ui::text_el(ui, bio)
                        .text_size(13.0)
                        .line_height(18.8)
                        .text_color(secondary),
                )
                .child(stats_row)
                .child(actions_row),
        );
    }

    kui_ui::div(ui)
        .id_u64(frame_eid)
        .relative()
        .w(card_w)
        .h(card_h)
        .rounded(radius)
        .bg(p.tray)
        .shadow_lg()
        .overflow_hidden()
        .child(photo_layer)
        .child(panel)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:glass_card");
    let sid_ptr = kui_ui::eid_hash("demo:glass_card:ptr");
    var st = new("profile-card");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.open = r.bool_val;
            st.following = (r.int_val & 1) != 0;
            st.booked = ((r.int_val >> 1) & 1) != 0;
            st.progress = r.primary_slide;
            st.fade = r.secondary_slide;
            st.highlight = r.hover_slide;
        }
    }
    {
        let rp .= ui.state_of(sid_ptr);
        if rp.initialized {
            st.ptr_x = rp.primary_slide;
            st.ptr_y = rp.secondary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = st.open;
        r.int_val = (if st.following { 1 } else { 0 }) | (if st.booked { 2 } else { 0 });
        r.primary_slide = st.progress;
        r.secondary_slide = st.fade;
        r.hover_slide = st.highlight;
    }
    {
        let rp .= ui.state_of(sid_ptr);
        rp.initialized = true;
        rp.primary_slide = st.ptr_x;
        rp.secondary_slide = st.ptr_y;
    }
    el
}
