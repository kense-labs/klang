// ControlCenter — Workspace quick settings panel with Focus sessions & circular duration dial,
// Notifications & channel switches, Presenting toggle, and 28-segment elastic Volume & Text Size meters.
// Source-to-source pure-K port of KUI registry/src/components/control_center.rs
// and apps/story/src/extra_story/control_center.rs.

namespace kui_control_center;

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

let PANEL_W: f32 = 360.0;
let PANEL_H: f32 = 396.0;
let SEGMENTS: i64 = 28;

enum DetailKind {
    None,
    Focus,
    Notifications,
}

enum CcMark {
    Headphones,
    Monitor,
    Speaker,
    TypeMark,
    GlyphIcon,
}

struct FocusMode {
    id: const u8[:],
    label: const u8[:],
    glyph: kui::Glyph,
    description: const u8[:],
    default_minutes: i64,
}

struct NotificationChannel {
    id: const u8[:],
    label: const u8[:],
    description: const u8[:],
    default_on: bool,
}

fn focus_mode_for(ui: const kui_ui::Ui&, idx: i64) -> FocusMode {
    if idx == 1 {
        return FocusMode {
            id: "meetings",
            label: kui::tr(ui, "Meetings", "会议"),
            glyph: kui::Glyph.Clock,
            description: kui::tr(ui, "Chat is held, calendar alerts stay on", "暂停聊天提醒，保留日历通知"),
            default_minutes: 30,
        };
    }
    if idx == 2 {
        return FocusMode {
            id: "rest",
            label: kui::tr(ui, "Wind down", "休息"),
            glyph: kui::Glyph.Moon,
            description: kui::tr(ui, "Everything waits until tomorrow morning", "通知延后到明天早上"),
            default_minutes: 90,
        };
    }
    FocusMode {
        id: "deep",
        label: kui::tr(ui, "Deep work", "深度工作"),
        glyph: kui::Glyph.Lock,
        description: kui::tr(ui, "Only mentions from your team get through", "只接收团队成员的提及"),
        default_minutes: 50,
    }
}

fn channel_for(ui: const kui_ui::Ui&, idx: i64) -> NotificationChannel {
    if idx == 0 {
        return NotificationChannel {
            id: "mentions",
            label: kui::tr(ui, "Mentions", "提及"),
            description: kui::tr(ui, "When someone tags you", "有人提及时提醒"),
            default_on: true,
        };
    }
    if idx == 1 {
        return NotificationChannel {
            id: "dm",
            label: kui::tr(ui, "Direct messages", "私信"),
            description: kui::tr(ui, "One to one and small groups", "一对一与小组对话"),
            default_on: true,
        };
    }
    NotificationChannel {
        id: "deploys",
        label: kui::tr(ui, "Deploy alerts", "部署提醒"),
        description: kui::tr(ui, "Failed builds on main", "主分支构建失败时提醒"),
        default_on: false,
    }
}

fn format_end_time(ui: const kui_ui::Ui&, minutes: i64) -> u8[>..] {
    // Deterministic local clock display offset from 2:00 PM baseline + minutes
    let total_min = 14 * 60 + minutes;
    let h24 = (total_min / 60) % 24;
    let m = total_min % 60;
    var out: u8[>..] = [];
    if ui.chinese {
        if h24 < 10 { out.push('0'); }
        format(out, h24, ":");
        if m < 10 { out.push('0'); }
        format(out, m);
    } else {
        let pm = h24 >= 12;
        var h12 = h24 % 12;
        if h12 == 0 { h12 = 12; }
        format(out, h12, ":");
        if m < 10 { out.push('0'); }
        format(out, m, if pm { " PM" } else { " AM" });
    }
    out
}

fn render_cc_mark(ui: kui_ui::Ui&, kind: CcMark, g: kui::Glyph, side: f32, ink: kgpui::Hsla) -> kui_ui::El {
    if kind == CcMark.GlyphIcon {
        return kui::glyph_icon(ui, g, side, ink);
    }
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sc = side / 24.0;
    let sw = max(1.1, 1.45 * sc);

    if kind == CcMark.Headphones {
        pb.move_to(kgpui::Point { x: 3.0 * sc, y: 16.0 * sc });
        pb.line_to(kgpui::Point { x: 3.0 * sc, y: 11.5 * sc });
        pb.cubic_to(
            kgpui::Point { x: 3.0 * sc, y: 2.0 * sc },
            kgpui::Point { x: 21.0 * sc, y: 2.0 * sc },
            kgpui::Point { x: 21.0 * sc, y: 11.5 * sc },
        );
        pb.line_to(kgpui::Point { x: 21.0 * sc, y: 16.0 * sc });
        pb.stroke_into(dl, sw, ink, true);
        pb.reset(); pb.add_rounded_rect(3.0 * sc, 13.0 * sc, 5.0 * sc, 7.0 * sc, 1.8 * sc, 1.8 * sc); pb.stroke_into(dl, sw, ink, true);
        pb.reset(); pb.add_rounded_rect(16.0 * sc, 13.0 * sc, 5.0 * sc, 7.0 * sc, 1.8 * sc, 1.8 * sc); pb.stroke_into(dl, sw, ink, true);
    } else if kind == CcMark.Monitor {
        pb.move_to(kgpui::Point { x: 3.0 * sc, y: 4.0 * sc });
        pb.line_to(kgpui::Point { x: 21.0 * sc, y: 4.0 * sc });
        pb.line_to(kgpui::Point { x: 20.0 * sc, y: 15.0 * sc });
        pb.line_to(kgpui::Point { x: 4.0 * sc, y: 15.0 * sc });
        pb.close();
        pb.move_to(kgpui::Point { x: 12.0 * sc, y: 15.0 * sc }); pb.line_to(kgpui::Point { x: 12.0 * sc, y: 21.0 * sc });
        pb.move_to(kgpui::Point { x: 12.0 * sc, y: 16.0 * sc }); pb.line_to(kgpui::Point { x: 6.0 * sc, y: 21.0 * sc });
        pb.move_to(kgpui::Point { x: 12.0 * sc, y: 16.0 * sc }); pb.line_to(kgpui::Point { x: 18.0 * sc, y: 21.0 * sc });
        pb.stroke_into(dl, sw, ink, true);
    } else if kind == CcMark.Speaker {
        pb.move_to(kgpui::Point { x: 3.0 * sc, y: 9.0 * sc });
        pb.line_to(kgpui::Point { x: 7.0 * sc, y: 9.0 * sc });
        pb.line_to(kgpui::Point { x: 12.0 * sc, y: 4.0 * sc });
        pb.line_to(kgpui::Point { x: 12.0 * sc, y: 20.0 * sc });
        pb.line_to(kgpui::Point { x: 7.0 * sc, y: 15.0 * sc });
        pb.line_to(kgpui::Point { x: 3.0 * sc, y: 15.0 * sc });
        pb.close();
        pb.stroke_into(dl, sw, ink, true);
        pb.reset(); pb.add_arc(12.5 * sc, 12.0 * sc, 4.2 * sc, -0.75, 0.75, 10); pb.stroke_into(dl, sw, ink, true);
        pb.reset(); pb.add_arc(12.5 * sc, 12.0 * sc, 7.6 * sc, -0.78, 0.78, 12); pb.stroke_into(dl, sw, ink, true);
    } else {
        // TypeMark ("T")
        pb.move_to(kgpui::Point { x: 4.0 * sc, y: 8.0 * sc });
        pb.line_to(kgpui::Point { x: 4.0 * sc, y: 4.0 * sc });
        pb.line_to(kgpui::Point { x: 20.0 * sc, y: 4.0 * sc });
        pb.line_to(kgpui::Point { x: 20.0 * sc, y: 8.0 * sc });
        pb.move_to(kgpui::Point { x: 12.0 * sc, y: 4.0 * sc }); pb.line_to(kgpui::Point { x: 12.0 * sc, y: 21.0 * sc });
        pb.move_to(kgpui::Point { x: 8.0 * sc, y: 21.0 * sc }); pb.line_to(kgpui::Point { x: 16.0 * sc, y: 21.0 * sc });
        pb.stroke_into(dl, sw, ink, true);
    }
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

// 28-segment elastic meter bar matching control_center.rs `paint_meter`.
fn render_meter_canvas(ui: kui_ui::Ui&, w_px: f32, h_px: f32, level: f32, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let gap: f32 = 3.0;
    let seg_w = max(2.0, (w_px - gap * ((SEGMENTS - 1) as f32)) / (SEGMENTS as f32));
    let fill_x = w_px * kui_ui::clamp01(level);
    let track_col = ink.opacity(0.11);

    for i in 0..SEGMENTS {
        let sx = (i as f32) * (seg_w + gap);
        pb.reset();
        pb.add_rounded_rect(sx, 2.0, seg_w, h_px - 4.0, 2.0, 2.0);
        pb.fill_into(dl, track_col);
        if fill_x >= sx + seg_w {
            pb.reset();
            pb.add_rounded_rect(sx, 2.0, seg_w, h_px - 4.0, 2.0, 2.0);
            pb.fill_into(dl, ink);
        } else if fill_x > sx {
            pb.reset();
            pb.add_rounded_rect(sx, 2.0, fill_x - sx, h_px - 4.0, 2.0, 2.0);
            pb.fill_into(dl, ink);
        }
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

// Circular 24-tick focus duration dial matching control_center.rs `paint_dial`.
fn render_dial_canvas(ui: kui_ui::Ui&, side: f32, minutes: f32, tile_bg: kgpui::Hsla, ink: kgpui::Hsla, sec: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let rad = side * 0.452;

    // Track ring
    pb.add_circle(cx, cy, rad, 48);
    pb.stroke_into(dl, 3.0, ink.opacity(0.10), true);

    // 24 radial ticks (major every 6)
    for i in 0..24 {
        let theta = ((i as f32) / 24.0) * TAU - (PI as f32) * 0.5;
        let inner = rad - (if (i % 6) == 0 { 15.0 } else { 11.0 });
        pb.reset();
        pb.move_to(kgpui::Point { x: cx + cos(theta) * (rad - 5.0), y: cy + sin(theta) * (rad - 5.0) });
        pb.line_to(kgpui::Point { x: cx + cos(theta) * inner, y: cy + sin(theta) * inner });
        pb.stroke_into(dl, 1.3, ink.opacity(0.28), true);
    }

    // Active progress arc starting from 12 o'clock
    let prog = kui_ui::clampf(minutes, 0.0, 120.0) / 120.0;
    let a0 = -(PI as f32) * 0.5;
    let a1 = a0 + prog * TAU;
    if prog > 0.005 {
        pb.reset();
        pb.add_arc(cx, cy, rad, a0, a1, max(8, round(prog * 64.0) as i64));
        pb.stroke_into(dl, 3.3, sec, true);
    }

    // Draggable thumb knob on rim
    let kx = cx + cos(a1) * rad;
    let ky = cy + sin(a1) * rad;
    pb.reset(); pb.add_circle(kx, ky, 7.5, 18); pb.fill_into(dl, tile_bg);
    pb.reset(); pb.add_circle(kx, ky, 7.5, 18); pb.stroke_into(dl, 2.8, sec, true);

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

struct State {
    id_str: const u8[:],
    focus_active: bool = false,
    focus_mode: i64 = 0,       // 0=deep, 1=meetings, 2=rest
    focus_minutes: i64 = 50,
    draft_mode: i64 = 0,
    draft_minutes: i64 = 50,
    notifications: bool = true,
    ch_mask: i64 = 3,          // bit 0: mentions=1, bit 1: dm=1, bit 2: deploys=0
    presenting: bool = false,
    volume: i64 = 64,          // 0..100
    text_size: i64 = 100,      // 85..130 step 5
    detail: DetailKind = DetailKind.None,
    shown: DetailKind = DetailKind.None,
    reveal: kui_ui::Slide = kui_ui::Slide {},
    vol_slide: kui_ui::Slide = kui_ui::Slide {},
    txt_slide: kui_ui::Slide = kui_ui::Slide {},
    dial_slide: kui_ui::Slide = kui_ui::Slide {},
    mode_lens: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "workspace-quick-settings") -> State {
    State {
        id_str: id,
        focus_active: false,
        focus_mode: 0,
        focus_minutes: 50,
        draft_mode: 0,
        draft_minutes: 50,
        notifications: true,
        ch_mask: 3,
        presenting: false,
        volume: 64,
        text_size: 100,
        detail: DetailKind.None,
        shown: DetailKind.None,
        reveal: kui_ui::slide_new(0.0),
        vol_slide: kui_ui::slide_snappy(0.64),
        txt_slide: kui_ui::slide_snappy((100.0 - 85.0) / 45.0),
        dial_slide: kui_ui::slide_new(50.0),
        mode_lens: kui_ui::slide_snappy(0.0),
    }
}

fn render_badge(ui: kui_ui::Ui&, kind: CcMark, g: kui::Glyph, on: bool, shell: kgpui::Hsla, p: kui::Paint) -> kui_ui::El {
    let bg = if on { shell.blend(p.ink.opacity(0.78)) } else { shell };
    let fg = if on { p.inverse } else { p.ink };
    kui_ui::div(ui)
        .flex_none()
        .size(36.0)
        .rounded_full()
        .bg(bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(render_cc_mark(ui, kind, g, 18.0, fg))
}

fn render_switch(ui: kui_ui::Ui&, eid: u64, label: const u8[:], checked: bool, sel_bg: kgpui::Hsla, p: kui::Paint) -> kui_ui::El {
    let pos: f32 = if checked { 1.0 } else { 0.0 };
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Switch)
        .aria_label(label)
        .checked(checked)
        .tab_index(0)
        .relative()
        .flex_none()
        .w(40.0)
        .h(24.0)
        .rounded_full()
        .bg(if checked { p.ink } else { sel_bg })
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(3.0 + 16.0 * pos)
                .top(3.0)
                .size(18.0)
                .rounded_full()
                .bg(if checked { p.inverse } else { p.ink }),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let shell_bg = p.stage.blend(p.panel.opacity(0.46));
    let tile_bg = p.stage;
    let selected_bg = p.hover;
    let lens_bg = shell_bg.blend(p.panel.opacity(0.50));

    let base = kui_ui::eid_hash(st.id_str);
    let tile0_eid = kui_ui::eid_child(base, "tile-0");
    let tile1_eid = kui_ui::eid_child(base, "tile-1");
    let tile2_eid = kui_ui::eid_child(base, "tile-2");
    let chev0_eid = kui_ui::eid_child(base, "chev-0");
    let chev1_eid = kui_ui::eid_child(base, "chev-1");
    let meter0_eid = kui_ui::eid_child(base, "meter-0");
    let meter1_eid = kui_ui::eid_child(base, "meter-1");
    let close_eid = kui_ui::eid_child(base, "center-close");
    let dial_eid = kui_ui::eid_child(base, "center-dial");
    let commit_eid = kui_ui::eid_child(base, "center-commit");
    let end_eid = kui_ui::eid_child(base, "center-end");
    let sw_all_eid = kui_ui::eid_child(base, "sw-all");

    // Process detail panel interactions when open
    if st.detail != DetailKind.None {
        if ui.was_clicked(close_eid) || ui.key_pressed_named("escape") {
            st.detail = DetailKind.None;
            st.reveal.duration(0.0, 0.34, ui.reduced_motion);
            ui.request_animation_frame();
        }
        if st.detail == DetailKind.Focus {
            for mi in 0..3 {
                let meid = kui_ui::eid_index(kui_ui::eid_child(base, "center-mode"), mi);
                if ui.was_clicked(meid) && st.draft_mode != mi {
                    st.draft_mode = mi;
                    st.draft_minutes = focus_mode_for(ui, mi).default_minutes;
                    st.dial_slide.set(st.draft_minutes as f32, ui.reduced_motion);
                    st.mode_lens.set(mi as f32, ui.reduced_motion);
                    ui.request_animation_frame();
                }
            }
            // Click/drag on circular dial computes angle -> minutes (5..120 step 5)
            let db = ui.bounds_of(dial_eid);
            let dial_hit = (ui.was_clicked(dial_eid) || (ui.mouse_down_left && ui.is_hovered(dial_eid)))
                && db.size.width > 10.0;
            if dial_hit {
                let dx = ui.mouse_pos.x - (db.origin.x + db.size.width * 0.5);
                let dy = ui.mouse_pos.y - (db.origin.y + db.size.height * 0.5);
                if sqrt(dx * dx + dy * dy) >= 14.0 {
                    var ang = atan2(dy, dx) + (PI as f32) * 0.5;
                    if ang < 0.0 { ang += TAU; }
                    let raw_min = (ang / TAU) * 120.0;
                    var snapped = (round(raw_min / 5.0) as i64) * 5;
                    if snapped < 5 { snapped = 5; }
                    if snapped > 120 { snapped = 120; }
                    st.draft_minutes = snapped;
                    st.dial_slide.duration(snapped as f32, 0.24, ui.reduced_motion);
                    ui.request_animation_frame();
                }
            }
            if ui.was_clicked(commit_eid) {
                st.focus_active = true;
                st.focus_mode = st.draft_mode;
                st.focus_minutes = st.draft_minutes;
                st.detail = DetailKind.None;
                st.reveal.duration(0.0, 0.34, ui.reduced_motion);
                ui.request_animation_frame();
            }
            if st.focus_active && ui.was_clicked(end_eid) {
                st.focus_active = false;
                st.detail = DetailKind.None;
                st.reveal.duration(0.0, 0.34, ui.reduced_motion);
                ui.request_animation_frame();
            }
        } else if st.detail == DetailKind.Notifications {
            if ui.was_clicked(sw_all_eid) {
                st.notifications = !st.notifications;
            }
            for ci in 0..3 {
                let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "sw-ch"), ci);
                if ui.was_clicked(ceid) {
                    st.ch_mask ^= (1 << ci);
                }
            }
        }
    } else {
        // Main panel interactions (chevrons first so they don't also toggle the tile)
        if ui.was_clicked(chev0_eid) {
            st.draft_mode = if st.focus_active { st.focus_mode } else { 0 };
            st.draft_minutes = if st.focus_active { st.focus_minutes } else { focus_mode_for(ui, 0).default_minutes };
            st.dial_slide.reset(st.draft_minutes as f32);
            st.mode_lens.reset(st.draft_mode as f32);
            st.detail = DetailKind.Focus;
            st.shown = DetailKind.Focus;
            st.reveal.duration(1.0, 0.36, ui.reduced_motion);
            ui.request_animation_frame();
        } else if ui.was_clicked(chev1_eid) {
            st.detail = DetailKind.Notifications;
            st.shown = DetailKind.Notifications;
            st.reveal.duration(1.0, 0.36, ui.reduced_motion);
            ui.request_animation_frame();
        } else if ui.was_clicked(tile0_eid) {
            st.focus_active = !st.focus_active;
            if st.focus_active {
                st.focus_mode = 0;
                st.focus_minutes = focus_mode_for(ui, 0).default_minutes;
            }
        } else if ui.was_clicked(tile1_eid) {
            st.notifications = !st.notifications;
        } else if ui.was_clicked(tile2_eid) {
            st.presenting = !st.presenting;
        }

        // Meter interactions (click or drag horizontally on Volume & Text size meters)
        let mb0 = ui.bounds_of(meter0_eid);
        if (ui.was_clicked(meter0_eid) || (ui.mouse_down_left && ui.is_hovered(meter0_eid))) && mb0.size.width > 4.0 {
            let frac = kui_ui::clamp01((ui.mouse_pos.x - mb0.origin.x) / mb0.size.width);
            st.volume = round(frac * 100.0) as i64;
            st.vol_slide.duration(frac, 0.24, ui.reduced_motion);
            ui.request_animation_frame();
        }
        let mb1 = ui.bounds_of(meter1_eid);
        if (ui.was_clicked(meter1_eid) || (ui.mouse_down_left && ui.is_hovered(meter1_eid))) && mb1.size.width > 4.0 {
            let frac = kui_ui::clamp01((ui.mouse_pos.x - mb1.origin.x) / mb1.size.width);
            let step_i = round(frac * 9.0) as i64;
            st.text_size = 85 + step_i * 5;
            st.txt_slide.duration((step_i as f32) / 9.0, 0.24, ui.reduced_motion);
            ui.request_animation_frame();
        }
    }

    let rev_raw, rev_act = st.reveal.value(ui.reduced_motion);
    let vol_lvl, vol_act = st.vol_slide.value(ui.reduced_motion);
    let txt_lvl, txt_act = st.txt_slide.value(ui.reduced_motion);
    let dial_val, dial_act = st.dial_slide.value(ui.reduced_motion);
    let lens_val, lens_act = st.mode_lens.value(ui.reduced_motion);
    if rev_act || vol_act || txt_act || dial_act || lens_act { ui.request_animation_frame(); }

    let show = kui_ui::clamp01(rev_raw);
    if st.detail == DetailKind.None && show <= 0.001 {
        st.shown = DetailKind.None;
    }

    let width = min(PANEL_W, max(300.0, ui.viewport_w - 32.0));
    let inset: f32 = 11.0;
    let inner_w = width - inset * 2.0;
    let half_w = (inner_w - 8.0) * 0.5;

    // Tile 0: Focus (full width, h=84)
    let active_mode = focus_mode_for(ui, st.focus_mode);
    let focus_title = if st.focus_active { active_mode.label } else { kui::tr(ui, "Focus", "专注") };
    let focus_sub: u8[>..] = if st.focus_active {
        str(kui::tr(ui, "Until", "持续至"), " ", format_end_time(ui, st.focus_minutes))
    } else {
        str(kui::tr(ui, "Off", "关闭"))
    };
    let focus_badge = if st.focus_active {
        render_badge(ui, CcMark.GlyphIcon, active_mode.glyph, true, shell_bg, p)
    } else {
        render_badge(ui, CcMark.Headphones, kui::Glyph.Bell, false, shell_bg, p)
    };

    let tile0 = kui_ui::div(ui)
        .relative()
        .w(inner_w)
        .h(84.0)
        .rounded(radius)
        .bg(if st.focus_active { selected_bg } else { tile_bg })
        .child(
            kui_ui::div(ui)
                .id_u64(tile0_eid)
                .role(kgpui::Role.Button)
                .aria_label(focus_title)
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .absolute()
                .inset_0()
                .px_pad(14.0)
                .pr(50.0)
                .rounded(radius)
                .hover_bg(p.ink.opacity(0.04))
                .flex_row()
                .items_center()
                .gap(12.0)
                .cursor_pointer()
                .child(focus_badge)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, focus_title).text_size(14.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, focus_sub).text_size(12.0).text_color(p.secondary).truncate()),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(chev0_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Focus session settings", "专注会话设置"))
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .absolute()
                .top(26.0)
                .right(12.0)
                .size(32.0)
                .rounded_full()
                .hover_bg(p.ink.opacity(0.09))
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "›").text_size(18.0).text_color(p.secondary)),
        );

    // Tile 1: Notifications (half width, h=104)
    var on_ch: i64 = 0;
    for ci in 0..3 { if ((st.ch_mask >> ci) & 1) != 0 { on_ch += 1; } }
    let notif_title = kui::tr(ui, "Notifications", "通知");
    let notif_sub: u8[>..] = if st.notifications {
        if ui.chinese { str(on_ch, " / 3 个频道") } else { str(on_ch, " of 3 channels") }
    } else {
        str(kui::tr(ui, "Paused", "已暂停"))
    };

    let tile1 = kui_ui::div(ui)
        .relative()
        .w(half_w)
        .h(104.0)
        .rounded(radius)
        .bg(if st.notifications { selected_bg } else { tile_bg })
        .child(
            kui_ui::div(ui)
                .id_u64(tile1_eid)
                .role(kgpui::Role.Button)
                .aria_label(notif_title)
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .absolute()
                .inset_0()
                .px_pad(14.0)
                .pt(12.0)
                .rounded(radius)
                .hover_bg(p.ink.opacity(0.04))
                .flex_col()
                .gap(7.0)
                .cursor_pointer()
                .child(render_badge(ui, CcMark.GlyphIcon, kui::Glyph.Bell, st.notifications, shell_bg, p))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, notif_title).text_size(14.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, notif_sub).text_size(12.0).text_color(p.secondary).truncate()),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(chev1_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Notification channels", "通知频道"))
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .absolute()
                .top(8.0)
                .right(8.0)
                .size(30.0)
                .rounded_full()
                .hover_bg(p.ink.opacity(0.09))
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "›").text_size(18.0).text_color(p.secondary)),
        );

    // Tile 2: Presenting (half width, h=104)
    let pres_title = kui::tr(ui, "Presenting", "演示");
    let pres_sub = if st.presenting { kui::tr(ui, "Previews hidden", "已隐藏预览") } else { kui::tr(ui, "Off", "关闭") };
    let tile2 = kui_ui::div(ui)
        .id_u64(tile2_eid)
        .role(kgpui::Role.Button)
        .aria_label(pres_title)
        .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
        .w(half_w)
        .h(104.0)
        .px_pad(14.0)
        .pt(12.0)
        .rounded(radius)
        .bg(if st.presenting { selected_bg } else { tile_bg })
        .hover_bg(p.ink.opacity(0.06))
        .flex_col()
        .gap(7.0)
        .cursor_pointer()
        .child(render_badge(ui, CcMark.Monitor, kui::Glyph.Monitor, st.presenting, shell_bg, p))
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, pres_title).text_size(14.0).font_medium().text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, pres_sub).text_size(12.0).text_color(p.secondary).truncate()),
        );

    // Two 28-segment elastic meters
    let meter_w = width - 34.0;
    let vol_pct = str(st.volume, "%");
    let txt_pct = str(st.text_size, "%");
    let sample_sz = 14.0 * (85.0 + 45.0 * kui_ui::clamp01(txt_lvl)) / 100.0;

    let meter0 = kui_ui::div(ui)
        .w(meter_w)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .h(20.0)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(render_cc_mark(ui, CcMark.Speaker, kui::Glyph.Bell, 16.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Alert volume", "提示音量")).text_size(13.5).text_color(p.ink).flex_1().min_w_0().truncate())
                .child(kui_ui::text_el(ui, vol_pct).flex_none().text_size(12.0).whitespace_nowrap().text_color(p.secondary)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(meter0_eid)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Alert volume", "提示音量"))
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .w(meter_w)
                .h(28.0)
                .cursor_pointer()
                .child(render_meter_canvas(ui, meter_w, 28.0, vol_lvl, p.ink)),
        );

    let meter1 = kui_ui::div(ui)
        .w(meter_w)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .h(20.0)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(render_cc_mark(ui, CcMark.TypeMark, kui::Glyph.Edit, 16.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Text size", "文字大小")).text_size(13.5).text_color(p.ink).flex_1().min_w_0().truncate())
                .child(kui_ui::text_el(ui, "Aa").flex_none().text_size(sample_sz).line_height(20.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, txt_pct).flex_none().text_size(12.0).whitespace_nowrap().text_color(p.secondary)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(meter1_eid)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Text size", "文字大小"))
                .tab_index(if st.detail == DetailKind.None { 0 } else { -1 })
                .w(meter_w)
                .h(28.0)
                .cursor_pointer()
                .child(render_meter_canvas(ui, meter_w, 28.0, txt_lvl, p.ink)),
        );

    let main_grid = kui_ui::div(ui)
        .size_full()
        .p(inset)
        .flex_col()
        .gap(10.0)
        .opacity(max(0.0, 1.0 - show))
        .child(tile0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .gap(8.0)
                .child(tile1)
                .child(tile2),
        )
        .child(
            kui_ui::div(ui)
                .mt(8.0)
                .px_pad(6.0)
                .flex_col()
                .gap(14.0)
                .child(meter0)
                .child(meter1),
        );

    var shell = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Workspace quick settings", "工作区快捷设置"))
        .relative()
        .w(width)
        .h(PANEL_H)
        .rounded(radius)
        .bg(shell_bg)
        .border_1()
        .border_color(p.ink.opacity(0.08))
        .shadow_lg()
        .overflow_hidden()
        .child(main_grid);

    // Detail surface (Focus or Notifications) morphing cleanly over the shell
    if st.shown != DetailKind.None && (st.detail != DetailKind.None || show > 0.001) {
        let is_focus = st.shown == DetailKind.Focus;
        let det_title = if is_focus { kui::tr(ui, "Focus", "专注") } else { kui::tr(ui, "Notifications", "通知") };
        let det_w = width - 18.0;
        let det_h = PANEL_H - 18.0;

        var det_box = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "center-detail"))
            .role(kgpui::Role.Dialog)
            .aria_label(det_title)
            .absolute()
            .left(9.0)
            .top(9.0)
            .w(det_w)
            .h(det_h)
            .rounded(radius)
            .bg(tile_bg)
            .border_1()
            .border_color(p.line)
            .opacity(kui_ui::ease(show))
            .flex_col()
            .p(14.0)
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .h(36.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(render_badge(
                        ui,
                        if is_focus { CcMark.Headphones } else { CcMark.GlyphIcon },
                        kui::Glyph.Bell,
                        true,
                        shell_bg,
                        p,
                    ))
                    .child(kui_ui::text_el(ui, det_title).text_size(14.0).font_medium().text_color(p.ink).flex_1().min_w_0())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(close_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Close", "关闭"))
                            .tab_index(0)
                            .size(30.0)
                            .flex_none()
                            .rounded_full()
                            .bg(shell_bg)
                            .hover_bg(selected_bg)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.ink)),
                    ),
            );

        if is_focus {
            let cur_draft_mode = focus_mode_for(ui, st.draft_mode);
            let seg_inner_w = det_w - 34.0;
            let seg_w = seg_inner_w / 3.0;
            var modes_bar = kui_ui::div(ui)
                .role(kgpui::Role.RadioGroup)
                .aria_label(kui::tr(ui, "Focus mode", "专注模式"))
                .relative()
                .w_full()
                .h(36.0)
                .p(3.0)
                .rounded_full()
                .bg(selected_bg.opacity(0.75))
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(3.0 + kui_ui::clampf(lens_val, 0.0, 2.0) * seg_w)
                        .top(3.0)
                        .w(seg_w)
                        .h(30.0)
                        .rounded_full()
                        .bg(lens_bg),
                );
            for mi in 0..3 {
                let m = focus_mode_for(ui, mi);
                let meid = kui_ui::eid_index(kui_ui::eid_child(base, "center-mode"), mi);
                let chosen = mi == st.draft_mode;
                modes_bar = modes_bar.child(
                    kui_ui::div(ui)
                        .id_u64(meid)
                        .role(kgpui::Role.RadioButton)
                        .aria_label(m.label)
                        .checked(chosen)
                        .tab_index(0)
                        .flex_1()
                        .min_w_0()
                        .h(30.0)
                        .rounded_full()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, m.label)
                                .text_size(12.0)
                                .whitespace_nowrap()
                                .text_color(if chosen { p.ink } else { p.secondary }),
                        ),
                );
            }

            let dial_side: f32 = 154.0;
            let min_str = str(st.draft_minutes);
            let until_str = str(kui::tr(ui, "Until", "持续至"), " ", format_end_time(ui, st.draft_minutes));
            let dial_el = kui_ui::div(ui)
                .id_u64(dial_eid)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Session length", "会话时长"))
                .tab_index(0)
                .relative()
                .size(dial_side)
                .flex_none()
                .rounded_full()
                .flex_col()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .inset_0()
                        .child(render_dial_canvas(ui, dial_side, dial_val, tile_bg, p.ink, p.secondary)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, min_str).text_size(34.0).line_height(36.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "min", "分钟")).text_size(13.0).pb(3.0).text_color(p.secondary)),
                )
                .child(kui_ui::text_el(ui, until_str).text_size(11.5).text_color(p.secondary));

            var btns = kui_ui::div(ui).w_full().flex_row().gap(8.0);
            if st.focus_active {
                let end_lbl = kui::tr(ui, "End session", "结束会话");
                btns = btns.child(
                    kui_ui::div(ui)
                        .id_u64(end_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(end_lbl)
                        .tab_index(0)
                        .flex_1()
                        .min_w_0()
                        .h(38.0)
                        .rounded_full()
                        .bg(shell_bg)
                        .hover_bg(selected_bg)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, end_lbl).text_size(13.5).font_medium().whitespace_nowrap().text_color(p.ink)),
                );
            }
            let commit_lbl = if st.focus_active {
                kui::tr(ui, "Update session", "更新会话")
            } else {
                kui::tr(ui, "Start session", "开始会话")
            };
            btns = btns.child(
                kui_ui::div(ui)
                    .id_u64(commit_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(commit_lbl)
                    .tab_index(0)
                    .flex_1()
                    .min_w_0()
                    .h(38.0)
                    .rounded_full()
                    .bg(p.ink)
                    .hover_bg(p.secondary)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, commit_lbl).text_size(13.5).font_medium().whitespace_nowrap().text_color(p.inverse)),
            );

            det_box = det_box
                .child(modes_bar)
                .child(
                    kui_ui::text_el(ui, cur_draft_mode.description)
                        .text_size(12.0)
                        .text_center()
                        .text_color(p.secondary),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(dial_el),
                )
                .child(btns);
        } else {
            // Notifications detail sheet
            let master_sub = if st.notifications {
                kui::tr(ui, "Delivered as they arrive", "收到后立即提醒")
            } else {
                kui::tr(ui, "Paused until you resume", "暂停至手动恢复")
            };
            let master_lbl = kui::tr(ui, "All notifications", "全部通知");
            det_box = det_box
                .child(
                    kui_ui::div(ui)
                        .h(44.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, master_lbl).text_size(14.0).text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, master_sub).text_size(12.0).text_color(p.secondary).truncate()),
                        )
                        .child(render_switch(ui, sw_all_eid, master_lbl, st.notifications, selected_bg, p)),
                )
                .child(kui_ui::div(ui).w_full().h(1.0).bg(p.ink.opacity(0.06)));

            var ch_col = kui_ui::div(ui).flex_1().w_full().flex_col().gap(4.0);
            for ci in 0..3 {
                let ch = channel_for(ui, ci);
                let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "sw-ch"), ci);
                let on = ((st.ch_mask >> ci) & 1) != 0;
                ch_col = ch_col.child(
                    kui_ui::div(ui)
                        .h(48.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, ch.label).text_size(13.5).text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, ch.description).text_size(12.0).text_color(p.secondary).truncate()),
                        )
                        .child(render_switch(ui, ceid, ch.label, on, selected_bg, p)),
                );
            }

            // Allowed people footer (Emily, Tyler, Ryan)
            let av_a: u32[3] = [0xd539a3, 0x665bf4, 0x8ad2d1];
            let av_b: u32[3] = [0xb9dc6c, 0x7ccaf3, 0xe2ec83];
            var av_row = kui_ui::div(ui).flex_none().flex_row().items_center();
            for pi in 0..3 {
                var dot = kui_ui::div(ui)
                    .size(26.0)
                    .flex_none()
                    .rounded_full()
                    .border_1()
                    .border_color(tile_bg)
                    .bg_gradient(kui_ui::rgb(av_a[pi]), kui_ui::rgb(av_b[pi]), 0.8);
                if pi > 0 { dot = dot.ml(-6.0); }
                av_row = av_row.child(dot);
            }
            let people_lbl = kui::tr(
                ui,
                "Emily, Tyler, Ryan can reach you during focus",
                "Emily, Tyler, Ryan 可在专注期间联系你",
            );
            det_box = det_box
                .child(ch_col)
                .child(
                    kui_ui::div(ui)
                        .pt(8.0)
                        .border_t_1()
                        .border_color(p.ink.opacity(0.06))
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .child(av_row)
                        .child(
                            kui_ui::text_el(ui, people_lbl)
                                .flex_1()
                                .min_w_0()
                                .text_size(11.5)
                                .line_height(15.0)
                                .text_color(p.secondary),
                        ),
                );
        }

        shell = shell.child(det_box);
    }

    shell
}

fn detail_to_i64(d: DetailKind) -> i64 {
    match d {
        None => 0,
        Focus => 1,
        Notifications => 2,
    }
}

fn detail_from_i64(v: i64) -> DetailKind {
    if v == 1 { return DetailKind.Focus; }
    if v == 2 { return DetailKind.Notifications; }
    DetailKind.None
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:control_center");
    let sid2 = kui_ui::eid_hash("demo:control_center:slides");
    let sid3 = kui_ui::eid_hash("demo:control_center:dial");
    var st = new("workspace-quick-settings");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.focus_active = (v & 1) != 0;
            st.focus_mode = (v >> 1) & 3;
            st.focus_minutes = (v >> 3) & 255;
            st.draft_mode = (v >> 11) & 3;
            st.draft_minutes = (v >> 13) & 255;
            st.notifications = ((v >> 21) & 1) != 0;
            st.ch_mask = (v >> 22) & 7;
            st.presenting = ((v >> 25) & 1) != 0;
            st.volume = (v >> 26) & 127;
            st.text_size = 85 + (((v >> 33) & 15) * 5);
            st.detail = detail_from_i64((v >> 37) & 3);
            st.shown = detail_from_i64((v >> 39) & 3);
            st.reveal = r.primary_slide;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.vol_slide = r2.primary_slide;
            st.txt_slide = r2.secondary_slide;
        }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            st.dial_slide = r3.primary_slide;
            st.mode_lens = r3.secondary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        let txt_step = ((st.text_size - 85) / 5) & 15;
        r.int_val = (if st.focus_active { 1 } else { 0 })
            | ((st.focus_mode & 3) << 1)
            | ((st.focus_minutes & 255) << 3)
            | ((st.draft_mode & 3) << 11)
            | ((st.draft_minutes & 255) << 13)
            | (if st.notifications { 1 << 21 } else { 0 })
            | ((st.ch_mask & 7) << 22)
            | (if st.presenting { 1 << 25 } else { 0 })
            | ((st.volume & 127) << 26)
            | (txt_step << 33)
            | ((detail_to_i64(st.detail) & 3) << 37)
            | ((detail_to_i64(st.shown) & 3) << 39);
        r.primary_slide = st.reveal;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.initialized = true;
        r2.primary_slide = st.vol_slide;
        r2.secondary_slide = st.txt_slide;
    }
    {
        let r3 .= ui.state_of(sid3);
        r3.initialized = true;
        r3.primary_slide = st.dial_slide;
        r3.secondary_slide = st.mode_lens;
    }
    el
}
