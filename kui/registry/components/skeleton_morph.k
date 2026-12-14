// Measured skeleton blocks that resolve in place into host-provided content.
// Direct pure-K port of upstream KUI `registry/src/components/skeleton_morph.rs`
// and `apps/story/src/extra_story/skeleton_morph.rs`.

namespace kui_skeleton_morph;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let STAGGER: f32 = 0.04;
let BLOCK_SECONDS: f32 = 0.34;
let REDUCED_SECONDS: f32 = 0.13;

enum MorphRadius {
    Theme,
    Fixed,
    Circle,
}

fn critical_progress(age: f32, dur: f32) -> f32 {
    if age >= dur { return 1.0; }
    let x = max(0.0, age / dur) * 7.5;
    return 1.0 - (1.0 + x) * exp(-x);
}

struct MorphCtx {
    loading: bool,
    has_reveal: bool,
    reveal_age: f32,
    pulse: f32,
    stagger: f32,
    reduced: bool,
    ink: kgpui::Hsla,
    radius: f32,
    index: i64,
    running: bool,
}

fn render_placeholder(
    ui: kui_ui::Ui&,
    w_px: f32,
    full_w: bool,
    h_px: f32,
    lines: i64,
    rad_kind: MorphRadius,
    fixed_rad: f32,
    theme_rad: f32,
    ink: kgpui::Hsla,
) -> kui_ui::El {
    let count: i64 = max(1, lines);
    let row_h = h_px / count;
    let bar_h = if lines > 0 { row_h * 0.6 } else { row_h };
    let rad = match rad_kind {
        Theme => min(theme_rad, bar_h * 0.5),
        Fixed => min(max(0.0, fixed_rad), bar_h * 0.5),
        Circle => bar_h * 0.5,
    };

    var box = kui_ui::div(ui)
        .h(h_px)
        .flex_col()
        .justify_around();
    if full_w {
        box = box.w_full();
    } else {
        box = box.w(w_px);
    }

    for i in 0..count {
        let is_last_multi = count > 1 && i + 1 == count;
        var bar = kui_ui::div(ui)
            .h(bar_h)
            .rounded(rad)
            .bg(ink);
        if is_last_multi {
            bar = bar.w_pct(0.62);
        } else {
            bar = bar.w_full();
        }
        box = box.child(bar);
    }
    return box;
}

fn morph_block(
    ctx: MorphCtx&,
    ui: kui_ui::Ui&,
    w_px: f32,
    full_w: bool,
    h_px: f32,
    lines: i64,
    rad_kind: MorphRadius,
    fixed_rad: f32,
    actual: kui_ui::El,
) -> kui_ui::El {
    let idx = ctx.index;
    ctx.index = ctx.index + 1;
    let delay: f32 = if ctx.reduced { 0.0 } else { ctx.stagger * idx };
    let elapsed: f32 = if ctx.has_reveal { ctx.reveal_age - delay } else { 10.0 };
    let waiting = ctx.has_reveal && elapsed < 0.0;
    let is_skel = ctx.loading || waiting;

    if is_skel {
        if waiting { ctx.running = true; }
        let skel = render_placeholder(
            ui, w_px, full_w, h_px, lines, rad_kind, fixed_rad, ctx.radius,
            ctx.ink.opacity(ctx.pulse),
        );
        var wrap = kui_ui::div(ui).relative().min_w_0().flex_none();
        if full_w { wrap = wrap.w_full(); }
        return wrap.child(skel);
    }

    let vis_dur: f32 = if ctx.reduced { REDUCED_SECONDS } else { 0.16 };
    let u = kui_ui::clamp01(elapsed / vis_dur);
    let visible: f32 = if ctx.has_reveal { 1.0 - (1.0 - u) * (1.0 - u) } else { 1.0 };

    var outer = kui_ui::div(ui)
        .relative()
        .min_w_0()
        .flex_none()
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .opacity(visible)
                .child(actual)
        );
    if full_w { outer = outer.w_full(); }

    let morph_dur: f32 = if ctx.reduced { REDUCED_SECONDS } else { BLOCK_SECONDS };
    if ctx.has_reveal && elapsed < morph_dur {
        ctx.running = true;
        let faded = if ctx.reduced { visible } else { critical_progress(elapsed, 0.29) };
        let overlay = render_placeholder(
            ui, w_px, full_w, h_px, lines, rad_kind, fixed_rad, ctx.radius,
            ctx.ink.opacity(max(0.0, 1.0 - faded)),
        );
        outer = outer.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(overlay)
        );
    }
    return outer;
}

fn gradient_avatar(ui: kui_ui::Ui&, diam: f32, c0: u32, c1: u32) -> kui_ui::El {
    return kui_ui::div(ui)
        .flex_none()
        .size(diam)
        .rounded_full()
        .bg_gradient(kui_ui::rgb(c0), kui_ui::rgb(c1), 2.41);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let state_eid = kui_ui::eid_hash("skeleton-morph-demo-state");
    let reload_eid = kui_ui::eid_hash("skeleton-reload");
    let follow_eid = kui_ui::eid_hash("skeleton-morph-follow");

    let clicked_reload = ui.was_clicked(reload_eid);
    let clicked_follow = ui.was_clicked(follow_eid);

    var loading = true;
    var following = false;
    var has_reveal = false;
    var reveal_age: f32 = 0.0;
    var pulse: f32 = 1.0;

    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
            st.int_val = 0;
            st.clock.restart(false);
        }
        loading = st.bool_val;
        following = (st.int_val & 1) != 0;
        has_reveal = (st.int_val & 2) != 0;

        if clicked_follow {
            following = !following;
        }
        if clicked_reload && !loading {
            loading = true;
            has_reveal = false;
            st.clock.restart(false);
        }

        if loading {
            let age = st.clock.age(false);
            if age >= 1.42 {
                loading = false;
                has_reveal = true;
                st.clock2.restart(false);
            } else if !reduced {
                let cyc = (age / 2.8) - floor(age / 2.8);
                let fade = (1.0 - cos(cyc * 6.2831853)) * 0.5;
                pulse = 1.0 - 0.45 * fade * fade;
                ui.request_animation_frame();
            }
        } else if has_reveal {
            reveal_age = st.clock2.age(false);
        }

        st.bool_val = loading;
        st.int_val = (if following { 1 } else { 0 }) | (if has_reveal { 2 } else { 0 });
    }

    var ctx1 = MorphCtx {
        loading: loading,
        has_reveal: has_reveal,
        reveal_age: reveal_age,
        pulse: pulse,
        stagger: STAGGER,
        reduced: reduced,
        ink: p.line,
        radius: r_surf,
        index: 0,
        running: false,
    };

    let p_avatar = morph_block(ctx1, ui, 52.0, false, 52.0, 0, MorphRadius.Circle, 0.0, gradient_avatar(ui, 52.0, 0x8ee6a3, 0xe35bd5));
    let p_name = morph_block(
        ctx1, ui, 124.0, false, 20.0, 1, MorphRadius.Theme, 0.0,
        kui_ui::text_el(ui, kui::tr(ui, "Riley Morgan", "莱利·摩根")).text_size(16.0).font_medium().text_color(p.ink),
    );
    let p_role = morph_block(
        ctx1, ui, 164.0, false, 18.0, 1, MorphRadius.Theme, 0.0,
        kui_ui::text_el(ui, kui::tr(ui, "Design lead at Northbank", "北岸设计负责人")).text_size(14.0).text_color(p.secondary),
    );
    let p_bio = morph_block(
        ctx1, ui, 0.0, true, 60.0, 3, MorphRadius.Theme, 0.0,
        kui_ui::text_el(
            ui,
            kui::tr(
                ui,
                "Designs thoughtful tools for busy teams. Now improving how Northbank plans and shares its work.",
                "为忙碌的团队设计易用工具，正在改善北岸团队的工作安排和协作体验。",
            ),
        )
        .text_size(14.0)
        .text_color(p.secondary),
    );
    let p_stats = morph_block(
        ctx1, ui, 169.0, false, 20.0, 1, MorphRadius.Theme, 0.0,
        kui_ui::text_el(ui, kui::tr(ui, "2.4k followers · 184 posts", "2.4k 关注者 · 184 条动态")).text_size(13.5).text_color(p.secondary),
    );

    let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
    let follow_lbl = if following { kui::tr(ui, "Following", "已关注") } else { kui::tr(ui, "Follow", "关注") };
    let follow_bg = if following {
        if ui.is_hovered(follow_eid) { p.hover } else { p.panel }
    } else {
        if ui.is_hovered(follow_eid) { kui::primary_hover(p, 0.1) } else { prim_bg }
    };
    let follow_actual = kui_ui::div(ui)
        .id_u64(follow_eid)
        .flex_none()
        .w(90.0)
        .h(36.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if following { p.line } else { kui_ui::transparent_black() })
        .bg(follow_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, follow_lbl)
                .text_size(13.0)
                .font_medium()
                .text_color(if following { p.ink } else { prim_fg })
                .whitespace_nowrap()
        );
    let p_action = morph_block(ctx1, ui, 90.0, false, 36.0, 0, MorphRadius.Theme, 0.0, follow_actual);

    let profile_card = kui_ui::div(ui)
        .id("skeleton-morph-profile")
        .w_full()
        .max_w(312.0)
        .min_w(0.0)
        .p(20.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(p_avatar)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .items_start()
                        .gap(4.0)
                        .child(p_name)
                        .child(p_role)
                )
        )
        .child(p_bio)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(p_stats))
                .child(p_action)
        );

    var ctx2 = MorphCtx {
        loading: loading,
        has_reveal: has_reveal,
        reveal_age: reveal_age,
        pulse: pulse,
        stagger: STAGGER,
        reduced: reduced,
        ink: p.line,
        radius: r_surf,
        index: 0,
        running: false,
    };

    let pay_title = morph_block(
        ctx2, ui, 100.0, false, 20.0, 1, MorphRadius.Theme, 0.0,
        kui_ui::text_el(ui, kui::tr(ui, "Recent payouts", "近期打款")).text_size(14.0).font_medium().text_color(p.ink),
    );

    let pay_names_en: const u8[:][3] = ["Morgan Lee", "Avery Tran", "Noah Kim"];
    let pay_names_zh: const u8[:][3] = ["摩根·李", "艾弗里·陈", "诺亚·金"];
    let pay_notes_en: const u8[:][3] = ["Paid today", "Paid Sep 22", "Scheduled Sep 30"];
    let pay_notes_zh: const u8[:][3] = ["今天已支付", "9 月 22 日支付", "定于 9 月 30 日"];
    let pay_amts: const u8[:][3] = ["$1,240", "$860", "$2,115"];
    let pay_c0: u32[3] = [0x66e4bd, 0xa4dc55, 0x8be1e0];
    let pay_c1: u32[3] = [0xed5f9d, 0x7854d4, 0xe28383];

    var pay_rows = kui_ui::div(ui).w_full().flex_col().gap(14.0);
    for i in 0..3 {
        let av = morph_block(ctx2, ui, 36.0, false, 36.0, 0, MorphRadius.Circle, 0.0, gradient_avatar(ui, 36.0, pay_c0[i], pay_c1[i]));
        let nm = morph_block(
            ctx2, ui, 104.0, false, 18.0, 1, MorphRadius.Theme, 0.0,
            kui_ui::text_el(ui, kui::tr(ui, pay_names_en[i], pay_names_zh[i])).text_size(14.0).text_color(p.ink),
        );
        let nt = morph_block(
            ctx2, ui, 76.0, false, 16.0, 1, MorphRadius.Theme, 0.0,
            kui_ui::text_el(ui, kui::tr(ui, pay_notes_en[i], pay_notes_zh[i])).text_size(12.0).text_color(p.faint),
        );
        let am = morph_block(
            ctx2, ui, 44.0, false, 18.0, 1, MorphRadius.Theme, 0.0,
            kui_ui::text_el(ui, pay_amts[i]).text_size(14.0).text_color(p.ink).whitespace_nowrap(),
        );
        pay_rows = pay_rows.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(av)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .items_start()
                        .gap(2.0)
                        .child(nm)
                        .child(nt)
                )
                .child(am)
        );
    }

    let payouts_card = kui_ui::div(ui)
        .id("skeleton-morph-payouts")
        .w_full()
        .max_w(312.0)
        .min_w(0.0)
        .p(20.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .items_start()
        .gap(16.0)
        .child(pay_title)
        .child(pay_rows);

    if ctx1.running || ctx2.running {
        ui.request_animation_frame();
    } else if has_reveal {
        let st .= ui.state_of(state_eid);
        st.int_val = st.int_val & ~2;
    }

    let stacked = ui.viewport_w < 640.0;
    var cards_row = if stacked {
        kui_ui::div(ui).w_full().max_w(640.0).flex_col().items_center().gap(16.0)
    } else {
        kui_ui::div(ui).w_full().max_w(640.0).flex_row().items_start().justify_center().gap(16.0)
    };
    cards_row = cards_row.child(profile_card).child(payouts_card);

    let reload_btn = kui_ui::div(ui)
        .id_u64(reload_eid)
        .flex_none()
        .h(36.0)
        .px_pad(14.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if !loading && ui.is_hovered(reload_eid) { p.hover } else { p.panel })
        .opacity(if loading { 0.44 } else { 1.0 })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::glyph_icon(ui, kui::Glyph.Redo, 14.0, p.secondary))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reload", "重新加载"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(22.0)
        .child(cards_row)
        .child(reload_btn);
}
