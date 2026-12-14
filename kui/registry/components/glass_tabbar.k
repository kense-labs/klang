// GlassTabBar — Floating frosted-glass section navigation with scroll-driven compact collapse,
// detached circular action bubble, and spring-stretched refractive selection lens.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/glass_tabbar.rs
// and apps/story/src/extra_story/glass_tabs.rs.

namespace kui_glass_tabbar;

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
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let SMOOTH: f32 = 0.40;
let INSET: f32 = 4.0;
let ACTION_GAP: f32 = 10.0;
let DRAG_THRESHOLD: f32 = 4.0;
let SCROLL_THRESHOLD: f32 = 8.0;

enum GlassTabIcon {
    Home,
    Explore,
    Saved,
    Profile,
    Search,
}

struct GlassTabBarItem {
    value: const u8[:],
    label: const u8[:],
    icon: GlassTabIcon,
    badge: const u8[:] = "",
    badge_label: const u8[:] = "",
}

struct GlassTabBarValueChanged {
    value: const u8[:],
}

struct GlassTabBarCompactChanged {
    compact: bool,
}

struct GlassTabBackdrop {
    scroll_y: f32 = 0.0,
    feed_height: f32 = 1518.0,
}

struct Layout {
    slot: f32 = 78.0,
    height: f32 = 62.0,
    track: f32 = 320.0,
    action: f32 = 62.0,
    count: i64 = 4,
    rtl: bool = false,
}

struct Slot {
    item: GlassTabBarItem,
}

enum Axis {
    Pending,
    Horizontal,
    Vertical,
}

struct Drag {
    active: bool = false,
    from: i64 = 0,
    index: f32 = 0.0,
    axis: Axis = Axis.Pending,
}

struct Palette {
    dark: bool,
    solid: bool,
    contrast: bool,
    ink: kgpui::Hsla,
    selected: kgpui::Hsla,
    focus: kgpui::Hsla,
}

struct MotionFrame {
    compact: f32,
    lens_index: f32,
    lens_alpha: f32,
    action: f32,
    lift: f32,
    stretch: f32,
}

struct GlassTabBar {
    id_str: const u8[:],
    label: const u8[:],
    value: const u8[:] = "home",
    roving: i64 = 0,
    compact: bool = false,
    collapse_on_scroll: bool = true,
    solid: bool = false,
    increased_contrast: bool = false,
}

fn glass_tab_item(value: const u8[:], label: const u8[:], icon: GlassTabIcon, badge: const u8[:] = "", badge_label: const u8[:] = "") -> GlassTabBarItem {
    GlassTabBarItem { value: value, label: label, icon: icon, badge: badge, badge_label: badge_label }
}

fn compute_layout(width: f32, count: i64, has_action: bool, compact: f32, rtl: bool) -> Layout {
    let h = 62.0 - 14.0 * compact;
    let bubble: f32 = if has_action { min(h, width) } else { 0.0 };
    let cnt = max(1, count) as f32;
    let act_norm: f32 = if has_action { 62.0 + ACTION_GAP } else { 0.0 };
    let act_small: f32 = if has_action { 48.0 + ACTION_GAP } else { 0.0 };
    let normal = min(78.0, max(0.0, width - act_norm - 2.0 * INSET) / cnt);
    let small = min(48.0, max(0.0, width - act_small - 2.0 * INSET) / cnt);
    let slot = normal + (small - normal) * compact;
    let track: f32 = if count == 0 { 0.0 } else { slot * (count as f32) + 2.0 * INSET };
    Layout {
        slot: slot,
        height: h,
        track: track,
        action: bubble,
        count: count,
        rtl: rtl,
    }
}

fn layout_gap(l: Layout) -> f32 {
    if l.track > 0.0 && l.action > 0.0 { ACTION_GAP } else { 0.0 }
}

fn layout_width(l: Layout) -> f32 {
    l.track + layout_gap(l) + l.action
}

fn track_left(l: Layout) -> f32 {
    if l.rtl { l.action + layout_gap(l) } else { 0.0 }
}

fn action_left(l: Layout) -> f32 {
    if l.rtl { 0.0 } else { l.track + layout_gap(l) }
}

fn slot_center(l: Layout, idx: f32) -> f32 {
    let i = if l.rtl { (l.count as f32) - 1.0 - idx } else { idx };
    track_left(l) + INSET + (i + 0.5) * l.slot
}

fn palette_new(solid: bool, contrast: bool) -> Palette {
    let theme = kui::theme_global();
    let dark = theme.mode == kui::ThemeMode.Dark;
    let sel_base = kui_ui::rgb(if dark { 0xf2f2f2 } else { 0x0b0b0b });
    let idle = kui_ui::rgb(if dark { 0xf5f5f5 } else { 0x161616 });
    let accent = theme.accent.for_mode(theme.mode);
    let ink_a: f32 = if contrast { 1.0 } else if dark { 0.86 } else { 0.88 };
    Palette {
        dark: dark,
        solid: solid,
        contrast: contrast,
        ink: idle.opacity(ink_a),
        selected: if accent.is_transparent() { sel_base } else { accent },
        focus: theme.tokens.colors.focus_outline,
    }
}

// Exact vector icons matching glass_tabbar.rs `paint_icon`
fn render_glass_icon(ui: kui_ui::Ui&, mark: GlassTabIcon, sz: f32, color: kgpui::Hsla) -> kui_ui::El {
    let sc = sz / 24.0;
    let sw = max(1.3, 1.8 * sc);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    match mark {
        Home => {
            pb.move_to(kui_ui::point(3.0 * sc, 9.6 * sc));
            pb.line_to(kui_ui::point(11.0 * sc, 2.8 * sc));
            pb.quad_to(kui_ui::point(12.0 * sc, 2.0 * sc), kui_ui::point(13.0 * sc, 2.8 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 9.6 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 20.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 21.5 * sc), kui_ui::point(19.5 * sc, 21.5 * sc));
            pb.line_to(kui_ui::point(4.5 * sc, 21.5 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 21.5 * sc), kui_ui::point(3.0 * sc, 20.0 * sc));
            pb.close();
            pb.move_to(kui_ui::point(9.0 * sc, 21.5 * sc));
            pb.line_to(kui_ui::point(9.0 * sc, 12.0 * sc));
            pb.line_to(kui_ui::point(15.0 * sc, 12.0 * sc));
            pb.line_to(kui_ui::point(15.0 * sc, 21.5 * sc));
        },
        Explore => {
            pb.add_circle(12.0 * sc, 12.0 * sc, 10.0 * sc, 28);
            pb.move_to(kui_ui::point(15.7 * sc, 8.3 * sc));
            pb.line_to(kui_ui::point(13.5 * sc, 13.5 * sc));
            pb.line_to(kui_ui::point(8.3 * sc, 15.7 * sc));
            pb.line_to(kui_ui::point(10.5 * sc, 10.5 * sc));
            pb.close();
        },
        Saved => {
            pb.move_to(kui_ui::point(5.0 * sc, 5.0 * sc));
            pb.quad_to(kui_ui::point(5.0 * sc, 3.0 * sc), kui_ui::point(7.0 * sc, 3.0 * sc));
            pb.line_to(kui_ui::point(17.0 * sc, 3.0 * sc));
            pb.quad_to(kui_ui::point(19.0 * sc, 3.0 * sc), kui_ui::point(19.0 * sc, 5.0 * sc));
            pb.line_to(kui_ui::point(19.0 * sc, 21.0 * sc));
            pb.line_to(kui_ui::point(12.0 * sc, 17.0 * sc));
            pb.line_to(kui_ui::point(5.0 * sc, 21.0 * sc));
            pb.close();
        },
        Profile => {
            pb.add_circle(12.0 * sc, 7.0 * sc, 4.0 * sc, 22);
            pb.move_to(kui_ui::point(4.0 * sc, 22.0 * sc));
            pb.cubic_to(kui_ui::point(4.0 * sc, 11.5 * sc), kui_ui::point(20.0 * sc, 11.5 * sc), kui_ui::point(20.0 * sc, 22.0 * sc));
        },
        Search => {
            pb.add_circle(10.5 * sc, 10.5 * sc, 7.5 * sc, 24);
            pb.move_to(kui_ui::point(16.2 * sc, 16.2 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 21.0 * sc));
        },
    }
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, sz, sz, dl.vertices)
}

fn glass_capsule_el(ui: kui_ui::Ui&, left_x: f32, w: f32, h: f32, p: Palette) -> kui_ui::El {
    let tint = kui_ui::rgb(if p.dark { 0x191919 } else { 0xfcfcfc });
    let edge = if p.dark { kgpui::white() } else { kgpui::black() };
    let alpha: f32 = if p.solid { 1.0 } else if p.contrast { 0.80 } else if p.dark { 0.64 } else { 0.62 };
    let border_a: f32 = if p.contrast { 0.30 } else { 0.09 };
    let top_rim_a: f32 = if p.dark { 0.32 } else { 0.90 };
    let sh = if p.dark {
        kui_ui::box_shadow(kgpui::black().opacity(0.58), kui_ui::point(0.0, 10.0), 28.0, -8.0)
    } else {
        kui_ui::box_shadow(kgpui::black().opacity(0.24), kui_ui::point(0.0, 8.0), 26.0, -8.0)
    };

    kui_ui::div(ui)
        .absolute()
        .left(left_x)
        .top(0.0)
        .w(w)
        .h(h)
        .rounded_full()
        .bg(tint.opacity(alpha))
        .border(1.0)
        .border_color(edge.opacity(border_a))
        .shadow(sh)
        .overflow_hidden()
        // Specular top glass highlight rim
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.5)
                .left(h * 0.22)
                .right(h * 0.22)
                .h(1.0)
                .rounded_full()
                .bg(kgpui::white().opacity(top_rim_a))
        )
        // Soft inner ambient gloss gradient
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .rounded_full()
                .bg_gradient(
                    kgpui::white().opacity(if p.dark { 0.08 } else { 0.36 }),
                    kgpui::white().opacity(0.0),
                    1.5708,
                )
        )
}

fn glass_lens_el(ui: kui_ui::Ui&, x: f32, y: f32, w: f32, h: f32, p: Palette, alpha: f32, lift: f32) -> kui_ui::El {
    let shade = if p.dark { kgpui::white() } else { kgpui::black() };
    let amount: f32 = if p.contrast { 0.24 } else if p.dark { 0.14 } else { 0.08 };
    let fill_c = shade.opacity(alpha * amount * (1.0 - 0.45 * lift));
    let rim_c = kgpui::white().opacity(alpha * ((if p.dark { 0.12 } else { 0.50 }) + 0.30 * lift));

    kui_ui::div(ui)
        .absolute()
        .left(x)
        .top(y)
        .w(w)
        .h(h)
        .rounded_full()
        .bg(fill_c)
        .border(1.0)
        .border_color(rim_c)
}

fn render_bar(
    bar: GlassTabBar&,
    ui: kui_ui::Ui&,
    items: const GlassTabBarItem[:],
    action_item: GlassTabBarItem,
    has_action: bool,
    avail_w: f32,
) -> kui_ui::El, bool {
    let p = palette_new(bar.solid, bar.increased_contrast);
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(bar.id_str);
    let lens_eid = kui_ui::eid_child(base, "lens");
    let act_eid = kui_ui::eid_child(base, "act-fill");
    var changed = false;

    let total_slots = items.len + (if has_action { 1 } else { 0 });

    // Determine currently selected index
    var sel_idx: i64 = -1;
    for i in 0..items.len {
        if items[i].value == bar.value { sel_idx = i; }
    }
    if has_action && action_item.value == bar.value {
        sel_idx = items.len;
    }

    // Handle click & keyboard navigation (wrapping through action bubble)
    for i in 0..total_slots {
        let is_act = has_action && i == items.len;
        let val = if is_act { action_item.value } else { items[i].value };
        let tid = kui_ui::eid_child(base, str("tab-", val));
        if ui.was_clicked(tid) {
            bar.roving = i;
            if bar.value != val {
                bar.value = val;
                sel_idx = i;
                changed = true;
            }
            if bar.compact {
                bar.compact = false;
            }
            ui.set_focus(tid, false);
        }
        if ui.is_focused(tid) && total_slots > 1 {
            if ui.key_pressed_named("Right") {
                let nxt = (i + 1) % total_slots;
                bar.roving = nxt;
                bar.value = if has_action && nxt == items.len { action_item.value } else { items[nxt].value };
                sel_idx = nxt;
                changed = true;
            } else if ui.key_pressed_named("Left") {
                let prv = (i + total_slots - 1) % total_slots;
                bar.roving = prv;
                bar.value = if has_action && prv == items.len { action_item.value } else { items[prv].value };
                sel_idx = prv;
                changed = true;
            } else if ui.key_pressed_named("Home") {
                bar.roving = 0;
                bar.value = items[0].value;
                sel_idx = 0;
                changed = true;
            } else if ui.key_pressed_named("End") {
                let last = total_slots - 1;
                bar.roving = last;
                bar.value = if has_action && last == items.len { action_item.value } else { items[last].value };
                sel_idx = last;
                changed = true;
            } else if ui.key_pressed_named("Return") || ui.key_pressed_named("Space") {
                bar.compact = false;
            }
        }
    }

    // Sample springs: lens index, compact factor, lens opacity, action fill
    let in_main = sel_idx >= 0 && sel_idx < items.len;
    let in_act = has_action && sel_idx == items.len;
    let lens_target: f32 = if in_main { sel_idx as f32 } else { 0.0 };
    let compact_target: f32 = if bar.compact { 1.0 } else { 0.0 };
    let op_target: f32 = if in_main { 1.0 } else { 0.0 };
    let act_target: f32 = if in_act { 1.0 } else { 0.0 };

    var lens_pos: f32 = lens_target;
    var lens_speed: f32 = 0.0;
    var compact_val: f32 = compact_target;
    var lens_alpha: f32 = op_target;
    var act_fill: f32 = act_target;
    var anim_active = false;

    {
        let st .= ui.state_of(lens_eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(lens_target);
            st.secondary_slide.reset(compact_target);
        } else {
            if in_main { st.primary_slide.duration(lens_target, SMOOTH, rm); }
            st.secondary_slide.duration(compact_target, SMOOTH, rm);
        }
        let pos, spd, run = st.primary_slide.sample(kui_ui::now_secs());
        if rm {
            lens_pos = st.primary_slide.to;
            lens_speed = 0.0;
        } else {
            lens_pos = pos;
            lens_speed = spd;
            if run { anim_active = true; }
        }
        let cv, ca = st.secondary_slide.value(rm);
        compact_val = kui_ui::clamp01(cv);
        if ca { anim_active = true; }
    }
    {
        let ast .= ui.state_of(act_eid);
        if !ast.initialized {
            ast.initialized = true;
            ast.primary_slide.reset(op_target);
            ast.secondary_slide.reset(act_target);
        } else {
            ast.primary_slide.duration(op_target, 0.18, rm);
            ast.secondary_slide.duration(act_target, 0.18, rm);
        }
        let ov, oa = ast.primary_slide.value(rm);
        let av, aa = ast.secondary_slide.value(rm);
        lens_alpha = kui_ui::clamp01(ov);
        act_fill = kui_ui::clamp01(av);
        if oa || aa { anim_active = true; }
    }
    if anim_active { ui.request_animation_frame(); }

    let travel = if rm { 0.0 } else { kui_ui::clamp01(abs(lens_speed) / 13.0) };
    let motion = MotionFrame {
        compact: compact_val,
        lens_index: lens_pos,
        lens_alpha: lens_alpha,
        action: act_fill,
        lift: travel,
        stretch: travel,
    };

    let l = compute_layout(avail_w, items.len, has_action, motion.compact, ui.rtl);
    let total_w = layout_width(l);

    var tabs_wrap = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.TabList)
        .aria_label(bar.label)
        .relative()
        .w(total_w)
        .h(l.height)
        .flex_none();

    // Main track frosted glass capsule + refractive gliding lens
    if l.track > 0.0 {
        tabs_wrap = tabs_wrap.child(glass_capsule_el(ui, track_left(l), l.track, l.height, p));
        if motion.lens_alpha > 0.002 {
            let lw = l.slot * (1.0 + 0.15 * motion.stretch);
            let lh = l.height - 2.0 * INSET + 6.0 * motion.lift;
            let cx = slot_center(l, motion.lens_index);
            let ly = (l.height - lh) * 0.5 - 3.0 * motion.lift;
            tabs_wrap = tabs_wrap.child(glass_lens_el(ui, cx - lw * 0.5, ly, lw, lh, p, motion.lens_alpha, motion.lift));
        }
    }
    // Detached circular Search action glass bubble
    if l.action > 0.0 {
        let ax = action_left(l);
        tabs_wrap = tabs_wrap.child(glass_capsule_el(ui, ax, l.action, l.height, p));
        if motion.action > 0.002 {
            tabs_wrap = tabs_wrap.child(glass_lens_el(ui, ax + INSET, INSET, l.action - 2.0 * INSET, l.height - 2.0 * INSET, p, motion.action, 0.0));
        }
    }

    // Render all main slots + action bubble slot
    for i in 0..total_slots {
        let is_act = has_action && i == items.len;
        let item = if is_act { action_item } else { items[i] };
        let tid = kui_ui::eid_child(base, str("tab-", item.value));
        let slot_w = if is_act { l.action } else { l.slot };
        let slot_left = if is_act { action_left(l) } else { slot_center(l, i as f32) - slot_w * 0.5 };
        let strength = if is_act {
            motion.action
        } else {
            motion.lens_alpha * kui_ui::clamp01(1.0 - abs(motion.lens_index - (i as f32)))
        };
        let ink = p.ink.blend(p.selected.opacity(strength));
        let icon_sz = 22.0 * (1.0 + 0.10 * strength * motion.lift);
        let icon_y = if is_act { l.height * 0.5 } else { 23.0 + motion.compact };

        var aria_name: u8[>..] = [];
        aria_name.append(item.label);
        if item.badge.len > 0 {
            aria_name.append(", ");
            if item.badge_label.len > 0 {
                aria_name.append(item.badge_label);
            } else {
                aria_name.append(str(item.badge, " ", kui::tr(ui, "new", "条新消息")));
            }
        }

        var tab_btn = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Tab)
            .aria_label(aria_name)
            .selected(sel_idx == i)
            .tab_index(if bar.roving == i { 0 } else { -1 })
            .absolute()
            .left(slot_left)
            .top(0.0)
            .w(slot_w)
            .h(l.height)
            .rounded_full()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left((slot_w - icon_sz) * 0.5)
                    .top(icon_y - icon_sz * 0.5)
                    .size(icon_sz)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(render_glass_icon(ui, item.icon, icon_sz, ink))
            );

        if item.badge.len > 0 {
            let dot_c = kui_ui::rgb(if p.dark { 0xbebebe } else { 0x373737 });
            let rim_c = kui_ui::rgb(if p.dark { 0x191919 } else { 0xfcfcfc });
            let badge_fg = if p.dark { kgpui::black() } else { kgpui::white() };
            tab_btn = tab_btn.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(slot_w * 0.5 + 3.0)
                    .top(icon_y - 16.0)
                    .min_w(16.0)
                    .h(16.0)
                    .px_pad(4.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .rounded_full()
                    .bg(dot_c)
                    .border(1.5)
                    .border_color(rim_c.opacity(if p.dark { 0.65 } else { 0.72 }))
                    .child(kui_ui::text_el(ui, item.badge).text_size(10.0).font_semibold().text_color(badge_fg).whitespace_nowrap())
            );
        }

        if !is_act && motion.compact < 0.995 {
            tab_btn = tab_btn.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(2.0)
                    .right(2.0)
                    .top(37.0 + 5.0 * motion.compact)
                    .h(16.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(1.0 - kui_ui::ease(motion.compact))
                    .child(kui_ui::text_el(ui, item.label).text_size(11.5).font_medium().text_color(ink).whitespace_nowrap())
            );
        }

        tabs_wrap = tabs_wrap.child(tab_btn);
    }

    let root = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "nav"))
        .role(kgpui::Role.Navigation)
        .aria_label(bar.label)
        .w_full()
        .h(l.height)
        .flex_row()
        .justify_center()
        .child(tabs_wrap);

    return root, changed;
}

// Feed backdrop matching upstream extra_story/glass_tabs.rs (`feed_image`)
fn build_feed_backdrop(ui: kui_ui::Ui&, feed_w: f32, dark: bool) -> kui_ui::El {
    let neutral = kui_ui::rgb(if dark { 0x282828 } else { 0xe9e9e9 });
    let acc0 = kui_ui::rgb(if dark { 0x3f4c50 } else { 0xc7d8d9 });
    let acc1 = kui_ui::rgb(if dark { 0x4b3d4b } else { 0xe0d1e2 });

    let wides: bool[14] = [true, false, true, true, false, true, false, true, false, true, true, false, true, true];
    let talls: bool[14] = [true, false, false, false, true, false, true, true, false, false, true, false, false, true];

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sx = feed_w / 420.0;
    var y: f32 = 34.0;
    for i in 0..14 {
        let cw: f32 = (if wides[i] { 364.0 } else { 226.0 }) * sx;
        let ch: f32 = if talls[i] { 112.0 } else { 58.0 };
        let cx: f32 = if wides[i] || (i % 2) == 0 { 28.0 * sx } else { (392.0 * sx) - cw };
        let col = if i == 6 || i == 8 || i == 2 { acc0 }
            else if i == 7 || i == 10 || i == 13 || i == 4 { acc1 }
            else { neutral };
        pb.reset();
        pb.add_rounded_rect(cx, y, cw, ch, 8.0, 8.0);
        pb.fill_into(dl, col);
        y += ch + 12.0;
    }
    let total_h = y + 96.0;
    kui_ui::canvas_el(ui, feed_w, total_h, dl.vertices)
}

// Upstream extra_story/glass_tabs.rs demo:
// Scrollable architectural card feed behind the floating frosted GlassTabBar + compact scroll collapse.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let sid = kui_ui::eid_hash("demo:glass-tabbar");
    let feed_eid = kui_ui::eid_child(sid, "feed");
    let compact_btn_eid = kui_ui::eid_child(sid, "compact-toggle");

    var sel_idx: i64 = 0;
    var compact = false;
    var scroll_y: f32 = 0.0;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            sel_idx = st.int_val & 7;
            compact = st.bool_val;
            scroll_y = st.scroll_y;
        }
    }

    let items: GlassTabBarItem[4] = [
        glass_tab_item("home", kui::tr(ui, "Home", "首页"), GlassTabIcon.Home),
        glass_tab_item("explore", kui::tr(ui, "Explore", "探索"), GlassTabIcon.Explore),
        glass_tab_item("saved", kui::tr(ui, "Saved", "收藏"), GlassTabIcon.Saved, "3"),
        glass_tab_item("profile", kui::tr(ui, "Profile", "我的"), GlassTabIcon.Profile),
    ];
    let action_item = glass_tab_item("search", kui::tr(ui, "Search", "搜索"), GlassTabIcon.Search);

    // Handle scroll wheel over the feed viewport to trigger compact collapse / re-expand
    let feed_w = min(420.0, max(300.0, ui.viewport_w - 32.0));
    let feed_h = min(468.0, max(380.0, ui.viewport_h - 32.0));
    let max_scroll: f32 = 760.0;
    let wheel = ui.wheel_delta_y();
    let feed_bounds = ui.bounds_of(feed_eid);
    if abs(wheel) > 0.01 && kui_ui::contains(feed_bounds, ui.mouse_pos) {
        let prev = scroll_y;
        scroll_y = kui_ui::clampf(scroll_y - wheel * 28.0, 0.0, max_scroll);
        let delta = scroll_y - prev;
        if abs(delta) >= SCROLL_THRESHOLD || scroll_y <= 0.5 {
            compact = scroll_y > 0.5 && delta > 0.0;
        }
    }
    if ui.was_clicked(compact_btn_eid) {
        compact = !compact;
        if compact && scroll_y < 140.0 { scroll_y = 220.0; }
        if !compact { scroll_y = 0.0; }
    }

    let cur_val = if sel_idx == 4 { action_item.value } else { items[max(0, min(3, sel_idx))].value };
    var bar = GlassTabBar {
        id_str: "glass-demo",
        label: kui::tr(ui, "Main", "主要导航"),
        value: cur_val,
        roving: sel_idx,
        compact: compact,
        collapse_on_scroll: true,
        solid: false,
        increased_contrast: false,
    };

    let bar_el, _ = render_bar(bar, ui, items, action_item, true, feed_w - 24.0);

    // Sync updated state
    var new_sel: i64 = 0;
    for i in 0..4 {
        if items[i].value == bar.value { new_sel = i; }
    }
    if action_item.value == bar.value { new_sel = 4; }
    {
        let st .= ui.state_of(sid);
        st.initialized = true;
        st.int_val = new_sel;
        st.bool_val = bar.compact;
        st.scroll_y = scroll_y;
    }

    let feed_bg = kui_ui::rgb(if dark { 0x242424 } else { 0xf4f4f4 });
    let active_title = if new_sel == 4 { action_item.label } else { items[new_sel].label };
    let mode_lbl = if bar.compact { kui::tr(ui, "Expand bar", "展开导航栏") } else { kui::tr(ui, "Compact mode", "紧凑模式") };

    let stage = kui_ui::div(ui)
        .id_u64(feed_eid)
        .relative()
        .w(feed_w)
        .h(feed_h)
        .rounded(18.0)
        .bg(feed_bg)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        // Scrollable neutral + muted accent backdrop feed
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(-scroll_y)
                .w(feed_w)
                .child(build_feed_backdrop(ui, feed_w, dark))
        )
        // Subtle top bar showing active destination + quick compact toggle
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(12.0)
                .left(16.0)
                .right(16.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, active_title)
                        .text_size(13.0)
                        .font_semibold()
                        .text_color(p.secondary)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(compact_btn_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(mode_lbl)
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(10.0)
                        .flex_row()
                        .items_center()
                        .rounded_full()
                        .bg(p.panel.opacity(0.85))
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(p.line)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, mode_lbl).text_size(11.0).font_medium().text_color(p.secondary).whitespace_nowrap())
                )
        )
        // Floating frosted GlassTabBar pinned to bottom
        .child(
            kui_ui::div(ui)
                .absolute()
                .bottom(20.0)
                .left(12.0)
                .right(12.0)
                .child(bar_el)
        );

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(stage)
}
