// Card — Content card with sunlit lounge cover art, hover lift/zoom, independent Save/Saved action,
// and click-to-expand quick-look details dialog.
// Source-to-source pure-K port of KUI registry/src/components/card.rs,
// apps/story/src/family_story/insights.rs, and apps/story/assets/lounge.svg.

namespace kui_card;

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
import primitives.glyph;

enum CardEvent {
    None,
    Open,
    Saved,
    Unsaved,
}

struct State {
    id_str: const u8[:],
    saved: bool = false,
    open: bool = false,
    note_code: i64 = 0, // 0=none, 1=added, 2=removed
    lift: kui_ui::Slide = kui_ui::Slide {},
    zoom: kui_ui::Slide = kui_ui::Slide {},
    presence: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "content-card") -> State {
    State {
        id_str: id,
        saved: false,
        open: false,
        note_code: 0,
        lift: kui_ui::slide_snappy(0.0),
        zoom: kui_ui::slide_new(0.0),
        presence: kui_ui::slide_new(0.0),
    }
}

// Direct vector port of upstream apps/story/assets/lounge.svg (viewBox 0 0 680 340) with optional hover zoom.
fn lounge_cover(ui: kui_ui::Ui&, w_px: f32, h_px: f32, zoom: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let z = 1.0 + 0.05 * zoom;
    let sx = (w_px * z) / 680.0;
    let sy = (h_px * z) / 340.0;
    let ox = -(w_px * (z - 1.0)) * 0.5;
    let oy = -(h_px * (z - 1.0)) * 0.5;

    fn px_x(x: f32, ox_v: f32, sx_v: f32) -> f32 { ox_v + x * sx_v }
    fn px_y(y: f32, oy_v: f32, sy_v: f32) -> f32 { oy_v + y * sy_v }

    // Dark green wall horizontal gradient bands (#283f37 -> #476555 -> #254236)
    let bands = 14;
    let c0 = kui_ui::rgb(0x283f37);
    let c1 = kui_ui::rgb(0x476555);
    let c2 = kui_ui::rgb(0x254236);
    for bi in 0..bands {
        let t0 = (bi as f32) / bands;
        let t1 = ((bi + 1) as f32) / bands;
        let tm = (t0 + t1) * 0.5;
        let col = if tm < 0.7 {
            kui_ui::mix_color(c0, c1, tm / 0.7)
        } else {
            kui_ui::mix_color(c1, c2, (tm - 0.7) / 0.3)
        };
        pb.reset();
        pb.add_rect(px_x(t0 * 680.0, ox, sx), px_y(0.0, oy, sy), (t1 - t0) * 680.0 * sx + 1.0, 244.0 * sy);
        pb.fill_into(dl, col);
    }

    // Wooden floor (#634d38)
    pb.reset();
    pb.add_rect(px_x(0.0, ox, sx), px_y(240.0, oy, sy), 680.0 * sx, 102.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0x634d38));

    // Sunlit shaft on floor (#e2c685, opacity 0.45)
    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(455.0, ox, sx), y: px_y(199.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(606.0, ox, sx), y: px_y(213.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(680.0, ox, sx), y: px_y(257.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(680.0, ox, sx), y: px_y(306.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(419.0, ox, sx), y: px_y(279.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0xe2c685).opacity(0.45));

    // Window frame (#b4c3ac) & 4 sunlit window panes (#e4dfbb)
    pb.reset();
    pb.add_rect(px_x(494.0, ox, sx), px_y(0.0, oy, sy), 123.0 * sx, 181.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xb4c3ac));

    let pane_col = kui_ui::rgb(0xe4dfbb);
    pb.reset(); pb.add_rect(px_x(502.0, ox, sx), px_y(0.0, oy, sy), 49.0 * sx, 80.0 * sy); pb.fill_into(dl, pane_col);
    pb.reset(); pb.add_rect(px_x(561.0, ox, sx), px_y(0.0, oy, sy), 48.0 * sx, 80.0 * sy); pb.fill_into(dl, pane_col);
    pb.reset(); pb.add_rect(px_x(502.0, ox, sx), px_y(88.0, oy, sy), 49.0 * sx, 84.0 * sy); pb.fill_into(dl, pane_col);
    pb.reset(); pb.add_rect(px_x(561.0, ox, sx), px_y(88.0, oy, sy), 48.0 * sx, 84.0 * sy); pb.fill_into(dl, pane_col);

    // Ground shadow ellipse (#3b352a @ 0.65)
    pb.reset();
    pb.add_ellipse(px_x(275.0, ox, sx), px_y(300.0, oy, sy), 170.0 * sx, 21.0 * sy, 28);
    pb.fill_into(dl, kui_ui::rgb(0x3b352a).opacity(0.65));

    // Armchair legs (#433224)
    let leg_col = kui_ui::rgb(0x433224);
    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(175.0, ox, sx), y: px_y(228.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(166.0, ox, sx), y: px_y(298.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(176.0, ox, sx), y: px_y(298.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(200.0, ox, sx), y: px_y(230.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, leg_col);

    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(298.0, ox, sx), y: px_y(229.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(312.0, ox, sx), y: px_y(298.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(322.0, ox, sx), y: px_y(298.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(318.0, ox, sx), y: px_y(223.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, leg_col);

    // Armchair backrest (rounded rect 164, 96, 164x120, rx 36, warm leather #d4a664 -> #9e764a)
    pb.reset();
    pb.add_rounded_rect(px_x(164.0, ox, sx), px_y(96.0, oy, sy), 164.0 * sx, 120.0 * sy, 36.0 * sx, 36.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xc09257));
    pb.reset();
    pb.add_rounded_rect(px_x(170.0, ox, sx), px_y(100.0, oy, sy), 152.0 * sx, 68.0 * sy, 30.0 * sx, 30.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xd4a664).opacity(0.65));

    // Armchair base cushion (#a48258)
    pb.reset();
    pb.add_rounded_rect(px_x(156.0, ox, sx), px_y(179.0, oy, sy), 179.0 * sx, 58.0 * sy, 24.0 * sx, 24.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xa48258));

    // Armrests shell (#b99665)
    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(149.0, ox, sx), y: px_y(163.0, oy, sy) });
    pb.quad_to(
        kgpui::Point { x: px_x(163.0, ox, sx), y: px_y(145.0, oy, sy) },
        kgpui::Point { x: px_x(183.0, ox, sx), y: px_y(164.0, oy, sy) },
    );
    pb.line_to(kgpui::Point { x: px_x(195.0, ox, sx), y: px_y(212.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(298.0, ox, sx), y: px_y(212.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(309.0, ox, sx), y: px_y(161.0, oy, sy) });
    pb.quad_to(
        kgpui::Point { x: px_x(326.0, ox, sx), y: px_y(145.0, oy, sy) },
        kgpui::Point { x: px_x(340.0, ox, sx), y: px_y(163.0, oy, sy) },
    );
    pb.line_to(kgpui::Point { x: px_x(332.0, ox, sx), y: px_y(239.0, oy, sy) });
    pb.quad_to(
        kgpui::Point { x: px_x(330.0, ox, sx), y: px_y(249.0, oy, sy) },
        kgpui::Point { x: px_x(316.0, ox, sx), y: px_y(250.0, oy, sy) },
    );
    pb.line_to(kgpui::Point { x: px_x(174.0, ox, sx), y: px_y(250.0, oy, sy) });
    pb.quad_to(
        kgpui::Point { x: px_x(159.0, ox, sx), y: px_y(247.0, oy, sy) },
        kgpui::Point { x: px_x(157.0, ox, sx), y: px_y(233.0, oy, sy) },
    );
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0xb99665));

    // Sunlit pillow (#dec18a)
    pb.reset();
    pb.add_rounded_rect(px_x(192.0, ox, sx), px_y(191.0, oy, sy), 108.0 * sx, 28.0 * sy, 12.0 * sx, 12.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xdec18a));

    // Ottoman legs (#40352a) and cushion
    let ott_leg = kui_ui::rgb(0x40352a);
    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(374.0, ox, sx), y: px_y(248.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(368.0, ox, sx), y: px_y(282.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(376.0, ox, sx), y: px_y(282.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(384.0, ox, sx), y: px_y(248.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, ott_leg);

    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(433.0, ox, sx), y: px_y(246.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(441.0, ox, sx), y: px_y(278.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(449.0, ox, sx), y: px_y(278.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(445.0, ox, sx), y: px_y(243.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, ott_leg);

    pb.reset();
    pb.add_rounded_rect(px_x(361.0, ox, sx), px_y(213.0, oy, sy), 92.0 * sx, 40.0 * sy, 14.0 * sx, 14.0 * sy);
    pb.fill_into(dl, kui_ui::rgb(0xc4975b));

    // Floor lamp stem (#ad9477) and shade (#dbc99e)
    let lamp_col = kui_ui::rgb(0xad9477);
    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(70.0, ox, sx), y: px_y(246.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(115.0, ox, sx), y: px_y(246.0, oy, sy) });
    pb.stroke_into(dl, max(2.0, 4.0 * sy), lamp_col, true);

    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(91.0, ox, sx), y: px_y(242.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(91.0, ox, sx), y: px_y(104.0, oy, sy) });
    pb.stroke_into(dl, max(2.0, 4.0 * sx), lamp_col, true);

    pb.reset();
    pb.move_to(kgpui::Point { x: px_x(70.0, ox, sx), y: px_y(64.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(52.0, ox, sx), y: px_y(107.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(132.0, ox, sx), y: px_y(107.0, oy, sy) });
    pb.line_to(kgpui::Point { x: px_x(115.0, ox, sx), y: px_y(64.0, oy, sy) });
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0xdbc99e));

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let card_eid = kui_ui::eid_child(base, "content-card");
    let cover_eid = kui_ui::eid_child(base, "card-cover");
    let open_eid = kui_ui::eid_child(base, "card-open");
    let save_eid = kui_ui::eid_child(base, "card-bookmark");
    let close_eid = kui_ui::eid_child(base, "close-card");
    let backdrop_eid = kui_ui::eid_child(base, "card-backdrop");

    // Process interactions
    if ui.was_clicked(save_eid) {
        st.saved = !st.saved;
        st.note_code = if st.saved { 1 } else { 2 };
    }
    if ui.was_clicked(cover_eid) || ui.was_clicked(open_eid) {
        st.open = true;
        st.presence.duration(1.0, 0.30, ui.reduced_motion);
        ui.request_animation_frame();
    }
    if st.open && (ui.was_clicked(close_eid) || ui.was_clicked(backdrop_eid) || ui.key_pressed_named("escape")) {
        st.open = false;
        st.presence.duration(0.0, 0.26, ui.reduced_motion);
        ui.request_animation_frame();
    }

    let hovered = ui.is_hovered(card_eid) || ui.is_hovered(cover_eid) || ui.is_hovered(open_eid) || ui.is_hovered(save_eid);
    st.lift.set(if hovered { 1.0 } else { 0.0 }, ui.reduced_motion);
    st.zoom.duration(if hovered { 1.0 } else { 0.0 }, if hovered { 0.96 } else { 0.48 }, ui.reduced_motion);

    let v, lift_act = st.lift.value(ui.reduced_motion);
    let zoom, zoom_act = st.zoom.value(ui.reduced_motion);
    let progress_raw, pres_act = st.presence.value(ui.reduced_motion);
    let progress = kui_ui::clamp01(progress_raw);
    if lift_act || zoom_act || pres_act { ui.request_animation_frame(); }

    let heading = kui::tr(ui, "Lobby lounge", "大堂休息室");
    let description = kui::tr(
        ui,
        "An armchair beside a sunlit window and a dark green wall.",
        "深绿色的墙面旁，一把扶手椅沐浴在窗边的阳光下。",
    );
    let byline = kui::tr(ui, "Updated 2 hours ago", "2 小时前更新");
    let details = kui::tr(ui, "Space · Lobby, level 2", "空间 · 二层入口大厅");
    let save_lbl = if st.saved { kui::tr(ui, "Saved", "已保存") } else { kui::tr(ui, "Save", "保存") };
    let close_lbl = kui::tr(ui, "Close", "关闭");

    let card_w = min(340.0, max(260.0, ui.viewport_w - 32.0));
    let cover_h: f32 = 170.0;

    let card_el = kui_ui::div(ui)
        .id_u64(card_eid)
        .role(kgpui::Role.Article)
        .aria_label(heading)
        .relative()
        .top(-2.0 * v)
        .w(card_w)
        .max_w(card_w)
        .flex_col()
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .opacity(if st.open || progress > 0.001 { 0.0 } else { 1.0 })
        .child(
            kui_ui::div(ui)
                .id_u64(cover_eid)
                .role(kgpui::Role.Button)
                .aria_label(heading)
                .tab_index(0)
                .cursor_pointer()
                .relative()
                .w(card_w)
                .h(cover_h)
                .overflow_hidden()
                .child(lounge_cover(ui, card_w, cover_h, zoom)),
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .p(16.0)
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(open_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(heading)
                        .tab_index(0)
                        .h(28.0)
                        .flex_row()
                        .items_center()
                        .justify_start()
                        .cursor_pointer()
                        .rounded(4.0)
                        .hover_bg(p.hover.opacity(0.45))
                        .child(
                            kui_ui::text_el(ui, heading)
                                .text_size(15.0)
                                .font_medium()
                                .text_color(p.ink),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, description)
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(p.secondary),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .mt(4.0)
                        .child(
                            kui_ui::text_el(ui, byline)
                                .text_size(12.0)
                                .text_color(p.faint)
                                .flex_1()
                                .min_w_0(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(save_eid)
                                .role(kgpui::Role.Button)
                                .aria_label(save_lbl)
                                .tab_index(0)
                                .flex_none()
                                .h(30.0)
                                .px_pad(12.0)
                                .rounded(radius)
                                .bg(if st.saved { p.bright } else { p.panel })
                                .hover_bg(if st.saved { kui::primary_hover(p, 0.14) } else { p.hover })
                                .border_1()
                                .border_color(if st.saved { p.bright } else { p.line })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .cursor_pointer()
                                .child(
                                    kui_ui::text_el(ui, save_lbl)
                                        .text_size(12.5)
                                        .font_medium()
                                        .whitespace_nowrap()
                                        .text_color(if st.saved { p.inverse } else { p.ink }),
                                ),
                        ),
                ),
        );

    var wrap = kui_ui::div(ui)
        .relative()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card_el);

    if st.note_code > 0 && !st.open && progress <= 0.001 {
        let note = if st.note_code == 1 {
            kui::tr(ui, "Added to saved places", "已加入收藏地点")
        } else {
            kui::tr(ui, "Removed from saved places", "已取消收藏")
        };
        wrap = wrap.child(
            kui_ui::text_el(ui, note)
                .text_size(12.0)
                .text_color(p.secondary),
        );
    }

    if st.open || progress > 0.001 {
        let dlg_w = min(460.0, max(300.0, ui.viewport_w - 40.0));
        let dlg_cover_h = 170.0 + (236.0 - 170.0) * progress;
        let cur_w = card_w + (dlg_w - card_w) * progress;

        let panel = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "card-quicklook"))
            .role(kgpui::Role.Dialog)
            .aria_label(heading)
            .relative()
            .w(cur_w)
            .rounded(radius)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .overflow_hidden()
            .flex_col()
            .child(lounge_cover(ui, cur_w, dlg_cover_h, 0.0))
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .p(16.0)
                    .gap(8.0)
                    .child(
                        kui_ui::text_el(ui, heading)
                            .text_size(16.0)
                            .font_semibold()
                            .text_color(p.ink),
                    )
                    .child(
                        kui_ui::text_el(ui, description)
                            .text_size(13.0)
                            .line_height(19.0)
                            .text_color(p.secondary),
                    )
                    .child(
                        kui_ui::text_el(ui, byline)
                            .text_size(12.0)
                            .text_color(p.faint),
                    )
                    .child(
                        kui_ui::div(ui)
                            .pt(8.0)
                            .opacity(progress * progress)
                            .child(
                                kui_ui::text_el(ui, details)
                                    .text_size(12.5)
                                    .text_color(p.secondary),
                            ),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(close_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(close_lbl)
                    .tab_index(0)
                    .absolute()
                    .top(8.0)
                    .right(8.0)
                    .size(32.0)
                    .rounded(8.0)
                    .bg(p.panel.opacity(0.92))
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .opacity(progress)
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.ink)),
            );

        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(backdrop_eid)
                .overlay()
                .absolute()
                .top(-80.0)
                .left(-120.0)
                .right(-120.0)
                .bottom(-80.0)
                .bg(kgpui::black().opacity(0.46 * progress))
                .flex_col()
                .items_center()
                .justify_center()
                .child(panel),
        );
    }

    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:card");
    let sid_zoom = kui_ui::eid_hash("demo:card:zoom");
    var st = new("content-card");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.saved = r.bool_val;
            st.open = (r.int_val & 1) != 0;
            st.note_code = (r.int_val >> 1) & 3;
            st.lift = r.hover_slide;
            st.presence = r.primary_slide;
        }
    }
    {
        let rz .= ui.state_of(sid_zoom);
        if rz.initialized {
            st.zoom = rz.primary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = st.saved;
        r.int_val = (if st.open { 1 } else { 0 }) | ((st.note_code & 3) << 1);
        r.hover_slide = st.lift;
        r.primary_slide = st.presence;
    }
    {
        let rz .= ui.state_of(sid_zoom);
        rz.initialized = true;
        rz.primary_slide = st.zoom;
    }
    el
}
