// LiquidTabBar — Section tabs with an underdamped bounce morph lens, magnetic hover lean,
// filled/inverted active marks, rolling badge, and three label display modes.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/liquid_tab_bar.rs
// and apps/story/src/extra_story/liquid_tabs.rs.

namespace kui_liquid_tab_bar;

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
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.family;

let SLOT: f32 = 44.0;
let HEIGHT: f32 = 48.0;
let INSET: f32 = 4.0;
let GAP_PX: f32 = 2.0;
let TITLE_X: f32 = 40.0;
let LABEL_GAP: f32 = 10.0;
let MORPH_SECONDS: f32 = 0.42;
let BOUNCE: f32 = 0.16;

enum LiquidTabLabels {
    Active,
    Always,
    None,
}

enum LiquidTabIcon {
    Home,
    Bookmark,
    Inbox,
    Profile,
}

struct LiquidTabItem {
    value: const u8[:],
    label: const u8[:],
    icon: LiquidTabIcon,
    badge: i64 = 0,
    badge_label: const u8[:] = "",
}

struct LiquidTabChanged {
    value: const u8[:],
}

// Underdamped harmonic spring matching upstream liquid_tab_bar.rs `Morph` (MORPH_SECONDS=0.42, BOUNCE=0.16)
struct Morph {
    from: f32 = 0.0,
    to: f32 = 0.0,
    speed: f32 = 0.0,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

struct Slot {
    item: LiquidTabItem,
}

struct Span {
    left: f32 = 0.0,
    width: f32 = 44.0,
}

enum GestureAxis {
    Pending,
    Horizontal,
    Vertical,
}

struct Ink {
    track: kgpui::Hsla,
    rim: kgpui::Hsla,
    idle: kgpui::Hsla,
    lens: kgpui::Hsla,
    active: kgpui::Hsla,
    badge: kgpui::Hsla,
    focus: kgpui::Hsla,
}

struct LiquidTabBar {
    id_str: const u8[:],
    label: const u8[:],
    value: const u8[:] = "home",
    labels: LiquidTabLabels = LiquidTabLabels.Active,
    roving: i64 = 0,
}

fn liquid_tab_item(value: const u8[:], label: const u8[:], icon: LiquidTabIcon, badge: i64 = 0, badge_label: const u8[:] = "") -> LiquidTabItem {
    LiquidTabItem { value: value, label: label, icon: icon, badge: badge, badge_label: badge_label }
}

fn morph_sample(from_v: f32, to_v: f32, speed: f32, age: f32, rm: bool) -> f32, f32, bool {
    if age >= MORPH_SECONDS || rm {
        return to_v, 0.0, false;
    }
    let ratio: f32 = 1.0 - BOUNCE;
    let sine = sqrt(1.0 - ratio * ratio);
    let decay = log(ratio / (0.001 * sine)) / MORPH_SECONDS;
    let freq = decay * sine / ratio;
    let offset = from_v - to_v;
    let b = (speed + decay * offset) / freq;
    let ang = freq * age;
    let s = sin(ang);
    let c = cos(ang);
    let wave = offset * c + b * s;
    let env = exp(-decay * age);
    let val = to_v + env * wave;
    let vel = env * (freq * (b * c - offset * s) - decay * wave);
    return val, vel, true;
}

// Drive a Morph persisted in RetainedState (primary_slide.inner.from = from, primary_slide.to = to, primary_slide.inner.velocity = speed, clock = start)
fn step_morph(ui: kui_ui::Ui&, eid: u64, target: f32, rm: bool) -> f32, bool {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide.inner.from = target;
        st.primary_slide.to = target;
        st.primary_slide.inner.velocity = 0.0;
        st.clock.stop();
        return target, false;
    }
    let age = st.clock.age(rm);
    let cur, spd, _ = morph_sample(st.primary_slide.inner.from, st.primary_slide.to, st.primary_slide.inner.velocity, age, rm);
    if abs(target - st.primary_slide.to) > 0.001 {
        if rm {
            st.primary_slide.inner.from = target;
            st.primary_slide.to = target;
            st.primary_slide.inner.velocity = 0.0;
            st.clock.stop();
            return target, false;
        }
        st.primary_slide.inner.from = cur;
        st.primary_slide.to = target;
        st.primary_slide.inner.velocity = spd;
        st.clock.restart(rm);
        return cur, true;
    }
    let v, _, moving = morph_sample(st.primary_slide.inner.from, st.primary_slide.to, st.primary_slide.inner.velocity, age, rm);
    return v, moving;
}

fn ink_new() -> Ink {
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    if dark {
        return Ink {
            track: kui_ui::rgb(0x242424),
            rim: kui_ui::rgb(0x222222),
            idle: kui_ui::rgb(0xb5b5b5),
            lens: kui_ui::rgb(0xf2f2f2),
            active: kui_ui::rgb(0x141414),
            badge: kui_ui::rgb(0xf2f2f2),
            focus: kui_ui::rgb(0xe1e1e1).opacity(0.72),
        };
    }
    Ink {
        track: kui_ui::rgb(0xf8f8f8),
        rim: kui_ui::rgb(0xf3f3f3),
        idle: kui_ui::rgb(0x575757),
        lens: kui_ui::rgb(0x0b0b0b),
        active: kui_ui::rgb(0xffffff),
        badge: kui_ui::rgb(0x0b0b0b),
        focus: kui_ui::rgb(0x1f1f1f).opacity(0.72),
    }
}

fn badge_width(digits: i64) -> f32 {
    10.0 + 7.0 * (digits as f32)
}

fn caption_clearance(digits: i64) -> f32 {
    if digits <= 0 { return 0.0; }
    25.0 + badge_width(digits) + 4.0 - TITLE_X
}

// Exact vector marks matching upstream liquid_tab_bar.rs `paint_mark` (both outline & filled active!)
fn render_liquid_mark(ui: kui_ui::Ui&, icon: LiquidTabIcon, color: kgpui::Hsla, filled: bool) -> kui_ui::El {
    let sc: f32 = 20.0 / 24.0;
    let sw: f32 = 1.75 * sc;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    match icon {
        Home => {
            pb.move_to(kui_ui::point(3.0 * sc, 10.0 * sc));
            pb.line_to(kui_ui::point(10.7 * sc, 2.9 * sc));
            pb.quad_to(kui_ui::point(12.0 * sc, 1.7 * sc), kui_ui::point(13.3 * sc, 2.9 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 10.0 * sc));
            pb.line_to(kui_ui::point(21.0 * sc, 19.0 * sc));
            pb.quad_to(kui_ui::point(21.0 * sc, 21.0 * sc), kui_ui::point(19.0 * sc, 21.0 * sc));
            pb.line_to(kui_ui::point(5.0 * sc, 21.0 * sc));
            pb.quad_to(kui_ui::point(3.0 * sc, 21.0 * sc), kui_ui::point(3.0 * sc, 19.0 * sc));
            pb.close();
            if filled { pb.fill_into(dl, color); }
            pb.stroke_into(dl, sw, color, true);
            if !filled {
                pb.reset();
                pb.move_to(kui_ui::point(9.0 * sc, 21.0 * sc));
                pb.line_to(kui_ui::point(9.0 * sc, 13.0 * sc));
                pb.quad_to(kui_ui::point(9.0 * sc, 12.0 * sc), kui_ui::point(10.0 * sc, 12.0 * sc));
                pb.line_to(kui_ui::point(14.0 * sc, 12.0 * sc));
                pb.quad_to(kui_ui::point(15.0 * sc, 12.0 * sc), kui_ui::point(15.0 * sc, 13.0 * sc));
                pb.line_to(kui_ui::point(15.0 * sc, 21.0 * sc));
                pb.stroke_into(dl, sw, color, true);
            }
        },
        Bookmark => {
            pb.move_to(kui_ui::point(5.0 * sc, 5.0 * sc));
            pb.quad_to(kui_ui::point(5.0 * sc, 3.0 * sc), kui_ui::point(7.0 * sc, 3.0 * sc));
            pb.line_to(kui_ui::point(17.0 * sc, 3.0 * sc));
            pb.quad_to(kui_ui::point(19.0 * sc, 3.0 * sc), kui_ui::point(19.0 * sc, 5.0 * sc));
            pb.line_to(kui_ui::point(19.0 * sc, 19.8 * sc));
            pb.quad_to(kui_ui::point(19.0 * sc, 21.4 * sc), kui_ui::point(17.5 * sc, 20.7 * sc));
            pb.line_to(kui_ui::point(12.0 * sc, 17.6 * sc));
            pb.line_to(kui_ui::point(6.5 * sc, 20.7 * sc));
            pb.quad_to(kui_ui::point(5.0 * sc, 21.4 * sc), kui_ui::point(5.0 * sc, 19.8 * sc));
            pb.close();
            if filled { pb.fill_into(dl, color); }
            pb.stroke_into(dl, sw, color, true);
        },
        Inbox => {
            pb.move_to(kui_ui::point(4.1 * sc, 17.0 * sc));
            pb.cubic_to(kui_ui::point(1.8 * sc, 13.8 * sc), kui_ui::point(1.6 * sc, 9.2 * sc), kui_ui::point(4.0 * sc, 6.0 * sc));
            pb.cubic_to(kui_ui::point(9.9 * sc, -2.5 * sc), kui_ui::point(22.2 * sc, 2.7 * sc), kui_ui::point(21.9 * sc, 11.9 * sc));
            pb.cubic_to(kui_ui::point(22.1 * sc, 19.8 * sc), kui_ui::point(14.8 * sc, 24.4 * sc), kui_ui::point(7.4 * sc, 21.0 * sc));
            pb.line_to(kui_ui::point(3.0 * sc, 22.0 * sc));
            pb.quad_to(kui_ui::point(1.8 * sc, 22.2 * sc), kui_ui::point(2.2 * sc, 20.8 * sc));
            pb.close();
            if filled { pb.fill_into(dl, color); }
            pb.stroke_into(dl, sw, color, true);
        },
        Profile => {
            pb.add_circle(12.0 * sc, 7.0 * sc, 4.0 * sc, 22);
            if filled { pb.fill_into(dl, color); }
            pb.stroke_into(dl, sw, color, true);
            pb.reset();
            pb.move_to(kui_ui::point(5.0 * sc, 21.0 * sc));
            pb.line_to(kui_ui::point(5.0 * sc, 19.0 * sc));
            pb.quad_to(kui_ui::point(5.0 * sc, 15.0 * sc), kui_ui::point(9.0 * sc, 15.0 * sc));
            pb.line_to(kui_ui::point(15.0 * sc, 15.0 * sc));
            pb.quad_to(kui_ui::point(19.0 * sc, 15.0 * sc), kui_ui::point(19.0 * sc, 19.0 * sc));
            pb.line_to(kui_ui::point(19.0 * sc, 21.0 * sc));
            if filled {
                pb.close();
                pb.fill_into(dl, color);
            }
            pb.stroke_into(dl, sw, color, true);
        },
    }
    kui_ui::canvas_el(ui, 20.0, 20.0, dl.vertices)
}

fn render_bar(
    bar: LiquidTabBar&,
    ui: kui_ui::Ui&,
    tabs: const LiquidTabItem[:],
) -> kui_ui::El, bool {
    let ink = ink_new();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(bar.id_str);
    let lens_cx_eid = kui_ui::eid_child(base, "lens-cx");
    let lens_w_eid = kui_ui::eid_child(base, "lens-w");
    var changed = false;

    if tabs.len == 0 {
        return kui_ui::div(ui).id_u64(base), false;
    }

    var sel_idx: i64 = 0;
    for i in 0..tabs.len {
        if tabs[i].value == bar.value { sel_idx = i; }
    }

    // Handle tab clicks & keyboard Left/Right/Home/End
    var hovered_idx: i64 = -1;
    for i in 0..tabs.len {
        let tid = kui_ui::eid_child(base, str("tab-", tabs[i].value));
        if ui.is_hovered(tid) { hovered_idx = i; }
        if ui.was_clicked(tid) {
            bar.roving = i;
            if sel_idx != i {
                sel_idx = i;
                bar.value = tabs[i].value;
                changed = true;
            }
            ui.set_focus(tid, false);
        }
        if ui.is_focused(tid) && tabs.len > 1 {
            if ui.key_pressed_named("Right") {
                sel_idx = (i + 1) % tabs.len;
                bar.roving = sel_idx;
                bar.value = tabs[sel_idx].value;
                changed = true;
            } else if ui.key_pressed_named("Left") {
                sel_idx = (i + tabs.len - 1) % tabs.len;
                bar.roving = sel_idx;
                bar.value = tabs[sel_idx].value;
                changed = true;
            } else if ui.key_pressed_named("Home") {
                sel_idx = 0;
                bar.roving = 0;
                bar.value = tabs[0].value;
                changed = true;
            } else if ui.key_pressed_named("End") {
                sel_idx = tabs.len - 1;
                bar.roving = sel_idx;
                bar.value = tabs[sel_idx].value;
                changed = true;
            }
        }
    }

    // Compute per-slot morphing caption widths
    var target_widths: f32[>..] = [];
    var widths: f32[>..] = [];
    var anim_active = false;
    for i in 0..tabs.len {
        let is_open = bar.labels == LiquidTabLabels.Always || (bar.labels == LiquidTabLabels.Active && sel_idx == i);
        let digits: i64 = if tabs[i].badge <= 0 { 0 } else if tabs[i].badge < 10 { 1 } else { 2 };
        let extra: f32 = if is_open {
            let cw = ceil(kui_ui::measure_text_width(tabs[i].label, 14.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium));
            cw + caption_clearance(digits) + LABEL_GAP
        } else {
            0.0
        };
        target_widths.push(SLOT + extra);
        let wid = kui_ui::eid_child(base, str("cw-", i));
        let cur_extra, moving = step_morph(ui, wid, extra, rm);
        if moving { anim_active = true; }
        widths.push(SLOT + max(0.0, cur_extra));
    }

    // Layout live spans & target spans
    var spans: Span[>..] = [];
    var end_x: f32 = INSET;
    for i in 0..tabs.len {
        spans.push(Span { left: end_x, width: widths[i] });
        end_x += widths[i] + GAP_PX;
    }
    let full_w = max(INSET * 2.0, end_x - GAP_PX + INSET);

    var targets: Span[>..] = [];
    var tend_x: f32 = INSET;
    for i in 0..tabs.len {
        targets.push(Span { left: tend_x, width: target_widths[i] });
        tend_x += target_widths[i] + GAP_PX;
    }

    // Magnetic hover lean (±3px toward hovered neighbor) + underdamped lens Morph
    let tgt = targets[sel_idx];
    let tgt_cx = tgt.left + tgt.width * 0.5;
    var lean: f32 = 0.0;
    if hovered_idx >= 0 && hovered_idx != sel_idx && !rm {
        let h_cx = targets[hovered_idx].left + targets[hovered_idx].width * 0.5;
        lean = if h_cx > tgt_cx { 3.0 } else { -3.0 };
    }
    let lens_cx, m_cx = step_morph(ui, lens_cx_eid, tgt_cx + lean, rm);
    let lens_w_raw, m_w = step_morph(ui, lens_w_eid, tgt.width, rm);
    if m_cx || m_w { anim_active = true; }
    let lens_w = max(SLOT - 2.0, lens_w_raw);

    if anim_active { ui.request_animation_frame(); }

    let lens_left = lens_cx - lens_w * 0.5;

    var track = kui_ui::div(ui)
        .relative()
        .w(full_w)
        .h(HEIGHT)
        .flex_none()
        // High-contrast inverted liquid pill lens
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(lens_left)
                .top(INSET)
                .w(lens_w)
                .h(40.0)
                .rounded_full()
                .bg(ink.lens)
        );

    // Render interactive tab slots with inverted active marks, badges, and sliding captions
    for i in 0..tabs.len {
        let item = tabs[i];
        let sp = spans[i];
        let is_sel = sel_idx == i;
        let tid = kui_ui::eid_child(base, str("tab-", item.value));
        let fg = if is_sel { ink.active } else { ink.idle };
        let digits: i64 = if item.badge <= 0 { 0 } else if item.badge < 10 { 1 } else { 2 };
        let clearance = caption_clearance(digits);

        var aria_name: u8[>..] = [];
        aria_name.append(item.label);
        if item.badge > 0 {
            aria_name.append(", ");
            if item.badge_label.len > 0 {
                aria_name.append(item.badge_label);
            } else {
                aria_name.append(str(item.badge, " ", kui::tr(ui, "notifications", "条通知")));
            }
        }

        var slot_el = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Tab)
            .aria_label(aria_name)
            .selected(is_sel)
            .tab_index(if bar.roving == i { 0 } else { -1 })
            .absolute()
            .left(sp.left)
            .top(INSET)
            .w(sp.width)
            .h(40.0)
            .rounded_full()
            .overflow_hidden()
            .cursor_pointer()
            .focus_ring(ink.focus)
            // Icon mark (filled & inverted inside active lens)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(12.0)
                    .top(10.0)
                    .size(20.0)
                    .child(render_liquid_mark(ui, item.icon, fg, is_sel))
            );

        // Counter badge pill with matching cutout halo
        if item.badge > 0 {
            let bw = badge_width(digits);
            let b_bg = if is_sel { ink.active } else { ink.badge };
            let b_fg = if is_sel { ink.lens } else { ink.active };
            let ring_bg = if is_sel { ink.lens } else { ink.track };
            slot_el = slot_el.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(23.0)
                    .top(3.0)
                    .w(bw + 4.0)
                    .h(20.0)
                    .rounded_full()
                    .bg(ring_bg)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .w(bw)
                            .h(16.0)
                            .rounded_full()
                            .bg(b_bg)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::text_el(ui, str(item.badge)).text_size(10.5).font_semibold().text_color(b_fg).whitespace_nowrap())
                    )
            );
        }

        // Expanding label caption
        let show_caption = bar.labels == LiquidTabLabels.Always || (bar.labels == LiquidTabLabels.Active && is_sel);
        let room = sp.width - (TITLE_X + clearance) - 4.0;
        if show_caption && room > 6.0 {
            let cap_alpha = kui_ui::clamp01(room / 24.0);
            slot_el = slot_el.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(TITLE_X + clearance)
                    .top(0.0)
                    .bottom(0.0)
                    .flex_row()
                    .items_center()
                    .opacity(cap_alpha)
                    .child(kui_ui::text_el(ui, item.label).text_size(14.0).font_medium().text_color(fg).whitespace_nowrap())
            );
        }

        track = track.child(slot_el);
    }

    let root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.TabList)
        .aria_label(if bar.label.len > 0 { bar.label } else { kui::tr(ui, "Sections", "栏目") })
        .relative()
        .w(full_w)
        .max_w(ui.viewport_w - 32.0)
        .h(HEIGHT)
        .flex_none()
        .rounded_full()
        .bg(ink.track)
        .border_1()
        .border_color(ink.rim)
        .overflow_hidden()
        .child(track);

    return root, changed;
}

// Upstream extra_story/liquid_tabs.rs exact demo:
// Home / Saved / Inbox (badge 2) / Profile + directional TabPanel + 3 label display mode pills.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let rm = kui::disabled_motion();
    let narrow = ui.viewport_w < 420.0;
    let sid = kui_ui::eid_hash("demo:liquid-tab-bar");

    var sel_idx: i64 = 0;
    var mode_idx: i64 = 0; // 0=Active, 1=Always, 2=None
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            sel_idx = st.int_val & 3;
            mode_idx = (st.int_val >> 2) & 3;
        }
    }
    if narrow && mode_idx == 1 { mode_idx = 0; }

    // Handle label mode switcher clicks
    for m in 0..3 {
        let meid = kui_ui::eid_child(sid, str("mode-", m));
        if ui.was_clicked(meid) {
            mode_idx = m;
        }
    }

    let labels_mode = if mode_idx == 1 { LiquidTabLabels.Always } else if mode_idx == 2 { LiquidTabLabels.None } else { LiquidTabLabels.Active };

    let tabs: LiquidTabItem[4] = [
        liquid_tab_item("home", kui::tr(ui, "Home", "首页"), LiquidTabIcon.Home),
        liquid_tab_item("saved", kui::tr(ui, "Saved", "收藏"), LiquidTabIcon.Bookmark),
        liquid_tab_item("inbox", kui::tr(ui, "Inbox", "收件箱"), LiquidTabIcon.Inbox, 2, kui::tr(ui, "2 unread", "2 条未读")),
        liquid_tab_item("profile", kui::tr(ui, "Profile", "我的"), LiquidTabIcon.Profile),
    ];

    var bar = LiquidTabBar {
        id_str: "sections-example",
        label: kui::tr(ui, "Sections", "栏目"),
        value: tabs[sel_idx].value,
        labels: labels_mode,
        roving: sel_idx,
    };

    let bar_el, changed = render_bar(bar, ui, tabs);
    for i in 0..4 {
        if tabs[i].value == bar.value { sel_idx = i; }
    }

    // Panel transition clock
    var panel_alpha: f32 = 1.0;
    var panel_y: f32 = 0.0;
    {
        let st .= ui.state_of(sid);
        if changed {
            st.clock.restart(rm);
        }
        let t, active = st.clock.time(0.26, rm);
        if active {
            ui.request_animation_frame();
            let a = kui_ui::ease(max(0.0, (t - 0.06) / 0.20));
            panel_alpha = a;
            panel_y = 4.0 * (1.0 - a);
        }
        st.initialized = true;
        st.int_val = (sel_idx & 3) | ((mode_idx & 3) << 2);
    }

    let notes: const u8[:][4] = [
        kui::tr(ui, "Your feed", "你的动态"),
        kui::tr(ui, "3 saved places", "3 个收藏地点"),
        kui::tr(ui, "2 unread messages", "2 条未读消息"),
        kui::tr(ui, "Your profile", "你的个人资料"),
    ];
    let active_section = tabs[sel_idx].label;
    let active_note = notes[sel_idx];

    let panel = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, str("panel-", tabs[sel_idx].value)))
        .role(kgpui::Role.TabPanel)
        .aria_label(active_section)
        .h(22.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(panel_y)
                .opacity(panel_alpha)
                .child(kui_ui::text_el(ui, active_note).text_size(14.0).text_color(p.secondary))
        );

    let mode_labels: const u8[:][3] = [
        kui::tr(ui, "Active label", "当前标签"),
        kui::tr(ui, "All labels", "全部标签"),
        kui::tr(ui, "Icons only", "仅图标"),
    ];
    var modes = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "liquid-label-modes"))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Tab labels", "标签显示"))
        .h(44.0)
        .p(3.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(p.stage);

    for m in 0..3 {
        if narrow && m == 1 { continue; }
        let is_m = mode_idx == m;
        let meid = kui_ui::eid_child(sid, str("mode-", m));
        var pill = kui_ui::div(ui)
            .id_u64(meid)
            .role(kgpui::Role.Button)
            .aria_label(mode_labels[m])
            .selected(is_m)
            .tab_index(0)
            .h(36.0)
            .px_pad(12.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .rounded_full()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, mode_labels[m])
                    .text_size(13.0)
                    .text_color(if is_m { p.ink } else { p.secondary })
                    .whitespace_nowrap()
            );
        if is_m {
            pill = pill.bg(if dark { kui_ui::rgb(0x181818) } else { kui_ui::rgb(0xffffff) });
        } else {
            pill = pill.hover_bg(p.hover);
        }
        modes = modes.child(pill);
    }

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(16.0)
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(522.0)
                .h(180.0)
                .flex_col()
                .items_center()
                .justify_center()
                .gap(16.0)
                .child(bar_el)
                .child(panel)
        )
        .child(modes)
}
