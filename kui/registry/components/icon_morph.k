// IconMorph — An icon that interpolates its strokes when toggled.
// Source-to-source pure-K port of KUI registry/src/components/icon_morph.rs,
// primitives/glyph.rs::morph_mark, & family_story.rs.

namespace kui_icon_morph;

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
import primitives.clipboard;
import primitives.family;
import primitives.glyph;

let TILE_FADE_SECONDS: f32 = 0.16;

struct MorphChanged {
    on: bool,
}

struct IconMorph {
    id_str: const u8[:],
    pair_a: kui::Glyph,
    pair_b: kui::Glyph,
    label_off: const u8[:],
    label_on: const u8[:],
    caption_off: const u8[:] = "",
    caption_on: const u8[:] = "",
    has_captions: bool = false,
    tile: f32 = 44.0,
    is_controlled: bool = false,
    on: bool = false,
    explicit: bool = false,
    requested: bool = false,
}

fn new(
    id: const u8[:],
    pair_a: kui::Glyph,
    pair_b: kui::Glyph,
    label_off: const u8[:],
    label_on: const u8[:],
) -> IconMorph {
    IconMorph {
        id_str: id,
        pair_a: pair_a,
        pair_b: pair_b,
        label_off: label_off,
        label_on: label_on,
        caption_off: "",
        caption_on: "",
        has_captions: false,
        tile: 44.0,
        is_controlled: false,
        on: false,
    }
}

fn with_captions(m: IconMorph, cap_off: const u8[:], cap_on: const u8[:]) -> IconMorph {
    IconMorph { caption_off: cap_off, caption_on: cap_on, has_captions: true, tile: 124.5, ..m }
}

fn controlled(m: IconMorph, enabled: bool) -> IconMorph {
    IconMorph { is_controlled: enabled, ..m }
}

fn set(m: IconMorph&, on: bool) {
    m.on = on;
    m.explicit = true;
}

fn render(m: IconMorph&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let eid = kui_ui::eid_hash(m.id_str);
    let hovered = ui.is_hovered(eid);

    var clicked = false;
    var slide_t: f32 = if m.on { 1.0 } else { 0.0 };
    var moment_age: f32 = 9999.0;
    var active_tint: f32 = if m.on { 1.0 } else { 0.0 };
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = m.on;
            st.primary_slide.reset(if m.on { 1.0 } else { 0.0 });
            st.float_val = if m.on { 1.0 } else { 0.0 };
        }
        clicked = ui.was_clicked(eid);
        let current = if m.is_controlled || m.explicit { m.on } else { st.bool_val };
        m.requested = if clicked { !current } else { current };
        let next = if m.is_controlled { current } else { m.requested };
        if st.bool_val != next {
            // A reversal starts at the sampled tint, not at either endpoint.
            let end: f32 = if st.bool_val { 1.0 } else { 0.0 };
            let f = kui_ui::standard_ease(kui_ui::clamp01(st.clock.age(rm)/TILE_FADE_SECONDS));
            st.float_val += (end-st.float_val)*f;
            st.clock.restart(rm);
            if (m.pair_a == kui::Glyph.Heart && next) || (m.pair_a == kui::Glyph.Bell && !next) {
                st.clock2.restart(rm);
            } else { st.clock2.stop(); }
            st.bool_val = next;
            st.primary_slide.set(if next { 1.0 } else { 0.0 },rm);
        }
        m.explicit = false;
        m.on = next;

        let tv, mv = st.primary_slide.value(rm);
        slide_t = kui_ui::clamp01(tv);
        if mv { ui.request_animation_frame(); }

        let dur: f32 = if m.pair_a == kui::Glyph.Bell { 0.95 } else { 0.60 };
        let ma, m_anim = st.clock2.time(dur, rm);
        moment_age = ma;
        if m_anim { ui.request_animation_frame(); }

        let fa, f_anim = st.clock.time(TILE_FADE_SECONDS, rm);
        if f_anim { ui.request_animation_frame(); }
        let target: f32 = if m.on { 1.0 } else { 0.0 };
        active_tint = if m.pair_a == kui::Glyph.Bell {
            0.0
        } else {
            st.float_val + (target - st.float_val) * kui_ui::standard_ease(kui_ui::clamp01(fa / TILE_FADE_SECONDS))
        };
    }

    let elev = if hovered { max(active_tint, 0.65) } else { active_tint };
    let base_surface = if dark { kui_ui::rgb(0x1e1e22) } else { p.panel };
    let elev_overlay = if dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.08 * elev)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.04 * elev)
    };
    let surface = base_surface.blend(elev_overlay);
    let base_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line };
    let active_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { p.ink.opacity(0.18) };
    let border = base_border.blend(active_border.opacity(elev));
    let caption_col = if hovered || (m.on && m.pair_a != kui::Glyph.Bell) { p.ink } else { p.secondary };

    let side = min(m.tile, max(1.0, (ui.viewport_w - 28.0) * 0.5));
    let aria_lbl = if m.on { m.label_on } else { m.label_off };
    let icon_sz: f32 = if m.has_captions { 32.0 } else { 24.0 };

    var tile_el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria_lbl)
        .selected(m.on)
        .tab_index(0)
        .flex_none()
        .w(side).h(side)
        .rounded(r)
        .bg(surface)
        .border_1().border_color(border)
        .flex_col().items_center().justify_center().gap(12.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::morph_mark_canvas(ui, m.pair_a, m.pair_b, slide_t, moment_age, icon_sz, p.ink, p.danger, surface));

    if m.has_captions {
        let cap = if m.on { m.caption_on } else { m.caption_off };
        tile_el = tile_el.child(
            kui_ui::text_el(ui, cap).text_size(12.0).text_color(caption_col).whitespace_nowrap()
        );
    }

    return tile_el, clicked;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let copy_sid = kui_ui::eid_hash("demo:icon-morph:copy-ctrl");
    let copy_on = ui.state_of(copy_sid).clock.age(false) < 1.6;
    let failed = ui.state_of(copy_sid).clock2.age(false) < 1.8;
    if copy_on || failed { ui.request_animation_frame(); }

    var m0 = new("morph-0", kui::Glyph.Menu, kui::Glyph.Close,
        kui::tr(ui, "Open menu", "打开菜单"), kui::tr(ui, "Close menu", "关闭菜单"))
        .with_captions(kui::tr(ui, "Menu", "菜单"), kui::tr(ui, "Menu open", "关闭"));
    var m1 = new("morph-1", kui::Glyph.Play, kui::Glyph.Pause,
        kui::tr(ui, "Play", "播放"), kui::tr(ui, "Pause", "暂停"))
        .with_captions(kui::tr(ui, "Paused", "已暂停"), kui::tr(ui, "Playing", "播放中"));
    var m2 = new("morph-2", kui::Glyph.Plus, kui::Glyph.Check,
        kui::tr(ui, "Add to list", "加入列表"), kui::tr(ui, "Remove from list", "移出列表"))
        .with_captions(kui::tr(ui, "Add to list", "加入列表"), kui::tr(ui, "Added", "已加入"));
    var m3 = new("morph-3", kui::Glyph.Copy, kui::Glyph.Check,
        kui::tr(ui, "Copy install command", "复制安装命令"), kui::tr(ui, "Copy again", "再次复制"))
        .with_captions(kui::tr(ui, "Copy command", "复制命令"), kui::tr(ui, "Copied", "已复制"))
        .controlled(true);
    m3.on = copy_on;
    var m4 = new("morph-4", kui::Glyph.Sun, kui::Glyph.Moon,
        kui::tr(ui, "Switch tile to dark", "切换至深色"), kui::tr(ui, "Switch tile to light", "切换至浅色"))
        .with_captions(kui::tr(ui, "Light", "浅色"), kui::tr(ui, "Dark", "深色"));
    var m5 = new("morph-5", kui::Glyph.Down, kui::Glyph.Up,
        kui::tr(ui, "Show details", "显示详情"), kui::tr(ui, "Hide details", "隐藏详情"))
        .with_captions(kui::tr(ui, "Show details", "显示详情"), kui::tr(ui, "Hide details", "隐藏详情"));
    var m6 = new("morph-6", kui::Glyph.Bell, kui::Glyph.BellOff,
        kui::tr(ui, "Turn alerts off", "关闭通知"), kui::tr(ui, "Turn alerts on", "打开通知"))
        .with_captions(kui::tr(ui, "Alerts on", "通知开启"), kui::tr(ui, "Alerts off", "通知关闭"));
    var m7 = new("morph-7", kui::Glyph.Heart, kui::Glyph.Heart,
        kui::tr(ui, "Like", "喜欢"), kui::tr(ui, "Unlike", "取消喜欢"))
        .with_captions(kui::tr(ui, "128 likes", "128 人喜欢"), kui::tr(ui, "129 likes", "129 人喜欢"));

    let e0, _ = m0.render(ui);
    let e1, _ = m1.render(ui);
    let e2, _ = m2.render(ui);
    let e3, hit3 = m3.render(ui);
    let result = kui::copy_feedback(ui, copy_sid, "kui add icon-morph", hit3 && !copy_on);
    if result != 0 {
        let cs .= ui.state_of(copy_sid);
        if result > 0 { cs.clock.restart(false); cs.clock2.stop(); }
        else { cs.clock.stop(); cs.clock2.restart(false); }
        ui.request_animation_frame();
    }
    let e4, _ = m4.render(ui);
    let e5, _ = m5.render(ui);
    let e6, _ = m6.render(ui);
    let e7, _ = m7.render(ui);

    let narrow = ui.viewport_w < 532.0;
    var grid = kui_ui::div(ui).relative().flex_col().items_center().gap(8.0);
    if failed {
        grid = grid.child(kui_ui::text_el(ui, kui::tr(ui, "Copy failed", "复制失败"))
            .absolute().bottom(34.0-(max(ui.viewport_h,if narrow { 560.0 } else { 520.0 })-(if narrow { 522.0 } else { 257.0 }))*0.5).text_size(12.0).text_color(kui::paint_get().secondary));
    }
    if narrow {
        return grid
            .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e0).child(e1))
            .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e2).child(e3))
            .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e4).child(e5))
            .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e6).child(e7));
    }

    grid
        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e0).child(e1).child(e2).child(e3))
        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(e4).child(e5).child(e6).child(e7))
}
