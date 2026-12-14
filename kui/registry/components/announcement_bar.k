// AnnouncementBar — Dismissible announcement strip with optional action, countdown, rotation ring, and Surface/Inverted tones.
// Source-to-source pure-K port of KUI registry/src/components/announcement_bar.rs & extra_story/inputs.rs.

namespace kui_announcement_bar;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum AnnouncementTone {
    Surface,
    Inverted,
}

struct Announcement {
    id: const u8[:],
    message: const u8[:],
    action: const u8[:] = "",
    countdown_secs: i64 = 0,
}

fn announcement(id: const u8[:], message: const u8[:], action: const u8[:] = "", countdown_secs: i64 = 0) -> Announcement {
    Announcement { id: id, message: message, action: action, countdown_secs: countdown_secs }
}

enum AnnouncementEvent {
    None,
    Action,
    Dismissed,
}

struct AnnouncementBar {
    id_str: const u8[:],
    tone: AnnouncementTone = AnnouncementTone.Surface,
    active: i64 = 0,
    dismissed: bool = false,
}

fn new(id: const u8[:] = "announcement-bar", tone: AnnouncementTone = AnnouncementTone.Surface) -> AnnouncementBar {
    AnnouncementBar {
        id_str: id,
        tone: tone,
        active: 0,
        dismissed: false,
    }
}

fn format_two_digits(out: u8[>..]&, v: i64) {
    let n = clamp(v, 0, 99);
    if n < 10 {
        format(out, "0", n);
    } else {
        format(out, n);
    }
}

fn format_countdown(secs_in: i64) -> u8[>..] {
    let seconds = max(0, secs_in);
    let d = seconds / 86400;
    let h = (seconds / 3600) % 24;
    let m = (seconds / 60) % 60;
    let s = seconds % 60;
    var out: u8[>..] = [];
    if d > 0 {
        format(out, d, "d ");
        format_two_digits(out, h);
        out.push(':');
        format_two_digits(out, m);
        out.push(':');
        format_two_digits(out, s);
    } else if h > 0 {
        format_two_digits(out, h);
        out.push(':');
        format_two_digits(out, m);
        out.push(':');
        format_two_digits(out, s);
    } else {
        format_two_digits(out, m);
        out.push(':');
        format_two_digits(out, s);
    }
    out
}

fn render(bar: AnnouncementBar&, ui: kui_ui::Ui&, messages: const Announcement[:]) -> kui_ui::El, AnnouncementEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(bar.id_str);
    let strip_id = kui_ui::eid_child(base, "strip");
    let act_id = kui_ui::eid_child(base, "action");
    let next_id = kui_ui::eid_child(base, "next");
    let dismiss_id = kui_ui::eid_child(base, "dismiss");

    if messages.len == 0 {
        return kui_ui::div(ui).id_u64(base), AnnouncementEvent.None;
    }

    var ev = AnnouncementEvent.None;
    var manual_advance = false;
    if !bar.dismissed {
        if messages.len > 1 && ui.was_clicked(next_id) {
            bar.active = (bar.active + 1) % messages.len;
            manual_advance = true;
        }
        if ui.was_clicked(act_id) {
            ev = AnnouncementEvent.Action;
        }
        if ui.was_clicked(dismiss_id) {
            bar.dismissed = true;
            ev = AnnouncementEvent.Dismissed;
        }
    }

    if bar.active < 0 || bar.active >= messages.len {
        bar.active = 0;
    }

    let hovered = ui.is_hovered(strip_id) || ui.is_hovered(act_id) || ui.is_hovered(next_id) || ui.is_hovered(dismiss_id);
    let now_s: f32 = kui_ui::now_secs() as f32;

    var visibility: f32 = if bar.dismissed { 0.0 } else { 1.0 };
    var content_op: f32 = 1.0;
    var rot_progress: f32 = 1.0;
    var elapsed_total: f32 = 0.0;
    var anim = false;

    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(if bar.dismissed { 0.0 } else { 1.0 });
            st.secondary_slide.reset(1.0);
            st.float_val = 0.0;
            st.float_val2 = now_s;
            st.clock.restart(false);
        }
        if manual_advance {
            st.float_val = 0.0;
            st.secondary_slide.reset(0.0);
            st.secondary_slide.duration(1.0, 0.46, rm);
        }

        let dt = clamp(now_s - st.float_val2, 0.0, 0.1);
        st.float_val2 = now_s;
        if !bar.dismissed && !hovered && messages.len > 1 {
            st.float_val += dt;
            if st.float_val >= 6.0 {
                st.float_val = 0.0;
                bar.active = (bar.active + 1) % messages.len;
                st.secondary_slide.reset(0.0);
                st.secondary_slide.duration(1.0, 0.46, rm);
            }
            anim = true;
        }
        rot_progress = kui_ui::clamp01(1.0 - st.float_val / 6.0);
        let age, _ = st.clock.time(86400.0, false);
        elapsed_total = age;

        st.primary_slide.duration(if bar.dismissed { 0.0 } else { 1.0 }, 0.44, rm);
        let vv, va = st.primary_slide.value(rm);
        let cv, ca = st.secondary_slide.value(rm);
        visibility = kui_ui::clamp01(vv);
        content_op = kui_ui::clamp01(cv);
        if va || ca { anim = true; }
    }

    let msg = messages[bar.active];
    if msg.countdown_secs > 0 && !bar.dismissed {
        anim = true;
    }
    if anim && !rm { ui.request_animation_frame(); }

    if visibility <= 0.01 {
        return kui_ui::div(ui).id_u64(base).w_full().h(0.0).overflow_hidden(), ev;
    }

    let inverted = bar.tone == AnnouncementTone.Inverted;
    let bg_c = if inverted { p.bright } else { p.tray };
    let fg_c = if inverted { p.inverse } else { p.ink };
    let muted_c = if inverted { p.inverse.opacity(0.66) } else { p.secondary };
    let hover_c = if inverted { p.inverse.opacity(0.10) } else { p.hover };
    let compact = ui.viewport_w <= 560.0;
    let controls_w: f32 = if messages.len > 1 { 66.0 } else { 32.0 };

    var center = kui_ui::div(ui)
        .flex_1().min_w(0.0)
        .flex_row().flex_wrap().items_center()
        .gap(12.0).py_pad(4.0)
        .opacity(content_op)
        .child(kui_ui::text_el(ui, msg.message).text_size(14.0).text_color(fg_c));
    if !compact {
        center = center.justify_center();
    }

    if msg.countdown_secs > 0 {
        let rem = max(0, msg.countdown_secs - (floor(elapsed_total) as i64));
        let time_str = format_countdown(rem);
        center = center.child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ends in", "剩余")).text_size(13.0).text_color(muted_c).whitespace_nowrap())
                .child(kui_ui::text_el(ui, time_str).text_size(13.0).font_mono().font_medium().text_color(fg_c).whitespace_nowrap())
        );
    }

    if msg.action.len > 0 {
        center = center.child(
            kui_ui::div(ui)
                .id_u64(act_id)
                .role(kgpui::Role.Button)
                .aria_label(msg.action)
                .tab_index(0)
                .flex_none().h(26.0).px_pad(8.0).rounded(r)
                .hover_bg(hover_c)
                .flex_row().items_center().gap(4.0)
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, msg.action).text_size(13.5).font_medium().text_color(fg_c).whitespace_nowrap())
                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 13.0, fg_c))
        );
    }

    var controls = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
    if messages.len > 1 {
        let next_lbl = kui::tr(ui, "Next announcement", "下一条公告");
        controls = controls.child(
            kui_ui::div(ui)
                .id_u64(next_id)
                .role(kgpui::Role.Button)
                .aria_label(next_lbl)
                .tab_index(0)
                .size(32.0).rounded(16.0).hover_bg(hover_c)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_countdown_ring(ui, 20.0, rot_progress, muted_c.opacity(0.28), muted_c))
        );
    }
    let dismiss_lbl = kui::tr(ui, "Dismiss announcement", "关闭公告");
    controls = controls.child(
        kui_ui::div(ui)
            .id_u64(dismiss_id)
            .role(kgpui::Role.Button)
            .aria_label(dismiss_lbl)
            .tab_index(0)
            .size(32.0).rounded(16.0).hover_bg(hover_c)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, muted_c))
    );

    var strip = kui_ui::div(ui)
        .id_u64(strip_id)
        .role(kgpui::Role.Status)
        .w_full().min_h(44.0)
        .pl(if compact { 14.0 } else { 16.0 }).pr(8.0).py_pad(6.0)
        .rounded(r).bg(bg_c)
        .flex_row().items_center().gap(12.0);

    if !inverted {
        strip = strip.border_1().border_color(p.line);
    }
    if !compact {
        strip = strip.child(kui_ui::div(ui).flex_none().w(controls_w));
    }
    strip = strip.child(center).child(controls);

    let root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().overflow_hidden().opacity(visibility)
        .child(strip);

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:announcement-bar");
    let reopen_id = kui_ui::eid_child(sid, "reopen");

    var bar = new("announcement-bar", AnnouncementTone.Surface);
    var acted = false;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            bar.active = st.int_val & 7;
            acted = ((st.int_val >> 3) & 1) != 0;
            bar.dismissed = st.bool_val;
        } else {
            st.initialized = true;
            st.int_val = 0;
            st.bool_val = false;
        }
    }

    if bar.dismissed && ui.was_clicked(reopen_id) {
        bar.dismissed = false;
        acted = false;
    }

    let messages: Announcement[1] = [
        announcement(
            "launch",
            kui::tr(ui, "Meet the new KUI components", "发现全新的 KUI 组件"),
            kui::tr(ui, "Learn more", "了解更多"),
            0,
        ),
    ];

    let bar_el, ev = bar.render(ui, messages);
    if ev == AnnouncementEvent.Action {
        acted = true;
    }

    {
        let rw .= ui.state_of(sid);
        rw.int_val = (bar.active & 7) | (if acted { 1 << 3 } else { 0 });
        rw.bool_val = bar.dismissed;
    }

    var root = kui_ui::div(ui)
        .w_full().max_w(640.0)
        .flex_col().items_center().gap(10.0)
        .child(bar_el);

    if bar.dismissed {
        let reopen_lbl = kui::tr(ui, "Show announcement", "重新显示公告");
        root = root.child(
            kui_ui::div(ui)
                .id_u64(reopen_id)
                .role(kgpui::Role.Button)
                .aria_label(reopen_lbl)
                .tab_index(0)
                .h(34.0).px_pad(14.0).rounded(r)
                .bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, reopen_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    } else if acted {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, "Opening release notes…", "正在打开更新说明…"))
                .text_size(12.0).text_color(p.secondary)
        );
    }

    root
}
