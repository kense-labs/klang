// Toast — Transient announcement with stroke-revealed check mark, hover-paused timeout, and dismiss.
// Source-to-source pure-K port of KUI registry/src/components/toast.rs & family_story/insights.rs.

namespace kui_toast;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum ToastEvent {
    None,
    Action,
    Dismissed,
}

struct Toast {
    id_str: const u8[:],
    message: const u8[:],
    description: const u8[:] = "",
    action: const u8[:] = "",
    shown: bool = true,
    in_stack: bool = false,
    stack_front: bool = true,
    timeout_secs: f32 = 0.0,
    paused: bool = false,
    retriggered: bool = false,
}

fn new(id: const u8[:] = "toast", message: const u8[:] = "") -> Toast {
    Toast {
        id_str: id,
        message: message,
        description: "",
        action: "",
        shown: true,
        in_stack: false,
        stack_front: true,
        timeout_secs: 0.0,
        paused: false,
        retriggered: false,
    }
}

fn with_description(t: Toast, desc: const u8[:]) -> Toast {
    Toast { description: desc, ..t }
}

fn with_action(t: Toast, label: const u8[:]) -> Toast {
    Toast { action: label, ..t }
}

fn with_timeout(t: Toast, secs: f32) -> Toast {
    Toast { timeout_secs: max(0.0, secs), ..t }
}

fn with_stack_chrome(t: Toast, front: bool) -> Toast {
    Toast { in_stack: true, stack_front: front, ..t }
}

// Animated vector check stroke matching upstream `transformed(Glyph::Check, 16., p.success, ..., check)`.
fn check_reveal_canvas(ui: kui_ui::Ui&, size_px: f32, reveal: f32, color: kgpui::Hsla) -> kui_ui::El {
    let f = kui_ui::clamp01(reveal);
    var dl = kui_ui::DrawList { .. };
    if f > 0.01 {
        var pb = kui_ui::PathBuilder { .. };
        let s = size_px / 24.0;
        let p0x = 3.0 * s;
        let p0y = 12.0 * s;
        let p1x = 9.0 * s;
        let p1y = 18.0 * s;
        let p2x = 21.0 * s;
        let p2y = 5.0 * s;
        pb.move_to(kui_ui::point(p0x, p0y));
        let knee: f32 = 0.34;
        if f <= knee {
            let u = f / knee;
            pb.line_to(kui_ui::point(p0x + (p1x - p0x) * u, p0y + (p1y - p0y) * u));
        } else {
            pb.line_to(kui_ui::point(p1x, p1y));
            let u = (f - knee) / (1.0 - knee);
            pb.line_to(kui_ui::point(p1x + (p2x - p1x) * u, p1y + (p2y - p1y) * u));
        }
        pb.stroke_into(dl, max(1.4, 1.8 * s), color, true);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn render(t: Toast&, ui: kui_ui::Ui&) -> kui_ui::El, ToastEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(t.id_str);
    let surf_id = kui_ui::eid_child(base, "surface");
    let act_id = kui_ui::eid_child(base, "action");
    let close_id = kui_ui::eid_child(base, "close");

    var ev = ToastEvent.None;
    if t.shown && t.action.len > 0 && ui.was_clicked(act_id) {
        t.shown = false;
        ev = ToastEvent.Action;
    } else if t.shown && ui.was_clicked(close_id) {
        t.shown = false;
        ev = ToastEvent.Dismissed;
    }

    let hovered = ui.is_hovered(surf_id) || ui.is_hovered(act_id) || ui.is_hovered(close_id);
    let paused = t.paused || hovered;
    let now_s: f32 = kui_ui::now_secs() as f32;

    var y_off: f32 = 0.0;
    var opacity: f32 = if t.shown { 1.0 } else { 0.0 };
    var check_t: f32 = if t.shown { 1.0 } else { 0.0 };
    var anim = false;

    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = t.shown;
            st.primary_slide.reset(if t.shown { 0.0 } else { 16.0 });
            st.secondary_slide.reset(if t.shown { 1.0 } else { 0.0 });
            st.float_val = t.timeout_secs;
            st.float_val2 = now_s;
        }
        if t.retriggered {
            st.bool_val = true;
            st.primary_slide.reset(16.0);
            st.secondary_slide.reset(0.0);
            st.clock.restart(rm);
            st.float_val = t.timeout_secs;
            st.float_val2 = now_s;
        } else if t.shown != st.bool_val {
            st.bool_val = t.shown;
            if t.shown {
                st.primary_slide.reset(16.0);
                st.clock.restart(rm);
                st.float_val = t.timeout_secs;
                st.float_val2 = now_s;
            }
        }

        // Hover-paused countdown timer when timeout_secs > 0
        let dt = clamp(now_s - st.float_val2, 0.0, 0.1);
        st.float_val2 = now_s;
        if t.shown && t.timeout_secs > 0.0 {
            if !paused {
                st.float_val = max(0.0, st.float_val - dt);
                if st.float_val <= 0.0 {
                    t.shown = false;
                    st.bool_val = false;
                    ev = ToastEvent.Dismissed;
                } else {
                    anim = true;
                }
            }
        }

        st.primary_slide.duration(if t.shown { 0.0 } else { 8.0 }, if t.shown { 0.42 } else { 0.18 }, rm);
        st.secondary_slide.duration(if t.shown { 1.0 } else { 0.0 }, if t.shown { 0.24 } else { 0.18 }, rm);
        let yv, ya = st.primary_slide.value(rm);
        let ov, oa = st.secondary_slide.value(rm);
        let age, ca = st.clock.time(0.36, rm);
        y_off = yv;
        opacity = kui_ui::clamp01(ov);
        check_t = if rm || st.clock.start_secs < 0.0 {
            if t.shown { 1.0 } else { 0.0 }
        } else {
            kui_ui::ease((age - 0.12) / 0.24)
        };
        if ya || oa || ca { anim = true; }
    }
    if anim && !rm { ui.request_animation_frame(); }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(360.0)
        .flex_col();

    if t.shown || opacity > 0.01 {
        var text_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
            .child(kui_ui::text_el(ui, t.message).text_size(14.0).font_medium().text_color(p.ink));
        if t.description.len > 0 {
            text_col = text_col.child(
                kui_ui::text_el(ui, t.description).text_size(12.0).line_height(17.0).text_color(p.secondary)
            );
        }

        var row = kui_ui::div(ui)
            .id_u64(surf_id)
            .role(kgpui::Role.Status)
            .relative().top(y_off).opacity(opacity)
            .w_full().min_h(76.0).max_w(360.0)
            .bg(p.panel).rounded(r)
            .border_1().border_color(p.line)
            .flex_row().items_center().gap(10.0);

        if t.in_stack {
            row = row.pt(12.0).pr(12.0).pb(12.0).pl(16.0);
        } else {
            row = row.p(16.0);
        }
        if t.in_stack && t.stack_front {
            row = row.shadow_lg();
        } else {
            row = row.shadow_sm();
        }

        row = row
            .child(
                kui_ui::div(ui)
                    .size(28.0).flex_none().rounded_full()
                    .bg(p.success.opacity(0.12))
                    .flex_row().items_center().justify_center()
                    .child(check_reveal_canvas(ui, 16.0, check_t, p.success))
            )
            .child(text_col);

        if t.action.len > 0 {
            row = row.child(
                kui_ui::div(ui)
                    .id_u64(act_id)
                    .role(kgpui::Role.Button)
                    .aria_label(t.action)
                    .tab_index(0)
                    .flex_none().h(30.0).px_pad(10.0).rounded(r)
                    .bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line)
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, t.action).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }

        let dismiss_lbl = kui::tr(ui, "Dismiss", "关闭");
        row = row.child(
            kui_ui::div(ui)
                .id_u64(close_id)
                .role(kgpui::Role.Button)
                .aria_label(dismiss_lbl)
                .tab_index(0)
                .flex_none().size(28.0).rounded(8.0)
                .hover_bg(p.tray)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary))
        );

        root = root.child(row);
    }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:toast");
    let trig_id = kui_ui::eid_child(sid, "save-draft");

    var shown = true;
    var timed = false;
    var undone = false;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            shown = st.bool_val;
            timed = (st.int_val & 1) != 0;
            undone = ((st.int_val >> 1) & 1) != 0;
        } else {
            st.initialized = true;
            st.bool_val = true;
            st.int_val = 0;
        }
    }

    var retrigger = false;
    if ui.was_clicked(trig_id) {
        shown = true;
        timed = true;
        undone = false;
        retrigger = true;
    }

    var toast = new("toast-demo", kui::tr(ui, "Draft saved", "草稿已保存"))
        .with_description(kui::tr(ui, "Your work is ready to continue later.", "草稿已保存，可稍后继续。"));
    toast.shown = shown;
    toast.timeout_secs = if timed { 5.0 } else { 0.0 };
    toast.retriggered = retrigger;

    let toast_el, ev = toast.render(ui);
    if ev == ToastEvent.Action {
        undone = true;
    }

    {
        let rw .= ui.state_of(sid);
        rw.bool_val = toast.shown;
        rw.int_val = (if timed { 1 } else { 0 }) | (if undone { 2 } else { 0 });
    }

    let save_lbl = kui::tr(ui, "Save a draft", "保存草稿");
    var root = kui_ui::div(ui)
        .w_full().max_w(380.0)
        .flex_col().items_center().gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full().min_h(92.0)
                .flex_col().items_center().justify_center()
                .child(toast_el)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(trig_id)
                .role(kgpui::Role.Button)
                .aria_label(save_lbl)
                .tab_index(0)
                .h(34.0).px_pad(14.0).rounded(r)
                .bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, save_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    if undone {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, "Save undone", "已撤销保存"))
                .text_size(12.0).text_color(p.secondary)
        );
    }

    root
}
