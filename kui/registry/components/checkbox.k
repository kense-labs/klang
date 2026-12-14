// Checkbox — A tri-state checkbox with a persistent input label and animated vector stroke.
// Source-to-source pure-K port of KUI registry/src/components/checkbox.rs & family_story/forms.rs.

namespace kui_checkbox;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

enum CheckValue {
    Off,
    On,
    Mixed,
}

struct Checkbox {
    id_str: const u8[:],
    label_str: const u8[:],
    description_str: const u8[:] = "",
    val: CheckValue = CheckValue.Off,
    checked: bool = false,
    indeterminate: bool = false,
    is_disabled: bool = false,
}

fn new(id: const u8[:], label: const u8[:], checked: bool = false) -> Checkbox {
    Checkbox {
        id_str: id,
        label_str: label,
        description_str: "",
        val: if checked { CheckValue.On } else { CheckValue.Off },
        checked: checked,
        indeterminate: false,
        is_disabled: false,
    }
}

fn new_tri(id: const u8[:], label: const u8[:], v: CheckValue) -> Checkbox {
    Checkbox {
        id_str: id,
        label_str: label,
        description_str: "",
        val: v,
        checked: v == CheckValue.On,
        indeterminate: v == CheckValue.Mixed,
        is_disabled: false,
    }
}

fn with_description(cb: Checkbox, desc: const u8[:]) -> Checkbox {
    Checkbox { description_str: desc, ..cb }
}

fn with_disabled(cb: Checkbox, d: bool) -> Checkbox {
    Checkbox { is_disabled: d, ..cb }
}

fn value(cb: const Checkbox&) -> CheckValue {
    if cb.indeterminate { return CheckValue.Mixed; }
    if cb.checked { return CheckValue.On; }
    cb.val
}

fn render_check_stroke(ui: kui_ui::Ui&, t: f32, mixed_t: f32, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sc = side / 16.0;
    let u = kui_ui::clamp01(t);
    let m = kui_ui::clamp01(mixed_t);
    if u > 0.02 && col.a > 0.005 {
        let sw = max(1.6, 1.9 * sc);
        let x0 = (3.2 + (3.6 - 3.2) * m) * sc;
        let y0 = (8.2 + (8.0 - 8.2) * m) * sc;
        let x1 = (6.5 + (8.0 - 6.5) * m) * sc;
        let y1 = (11.6 + (8.0 - 11.6) * m) * sc;
        let x2 = (12.8 + (12.4 - 12.8) * m) * sc;
        let y2 = (4.6 + (8.0 - 4.6) * m) * sc;

        let l1 = sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
        let l2 = sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
        let draw_len = (l1 + l2) * u;
        pb.move_to(kgpui::Point { x: x0, y: y0 });
        if draw_len <= l1 {
            let f = draw_len / max(0.001, l1);
            pb.line_to(kgpui::Point { x: x0 + (x1 - x0) * f, y: y0 + (y1 - y0) * f });
        } else {
            pb.line_to(kgpui::Point { x: x1, y: y1 });
            let f = min(1.0, (draw_len - l1) / max(0.001, l2));
            pb.line_to(kgpui::Point { x: x1 + (x2 - x1) * f, y: y1 + (y2 - y1) * f });
        }
        pb.stroke_into(dl, sw, col, true);
    }
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn render(cb: Checkbox&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let eid = kui_ui::eid_hash(cb.id_str);
    var changed = false;

    if !cb.is_disabled && ui.was_clicked(eid) {
        if cb.val == CheckValue.On || cb.checked {
            cb.val = CheckValue.Off;
            cb.checked = false;
            cb.indeterminate = false;
        } else {
            cb.val = CheckValue.On;
            cb.checked = true;
            cb.indeterminate = false;
        }
        changed = true;
    }

    let is_mixed = cb.indeterminate || cb.val == CheckValue.Mixed;
    let is_on = !is_mixed && (cb.checked || cb.val == CheckValue.On);
    let active = is_on || is_mixed;

    var tint: f32 = if active { 1.0 } else { 0.0 };
    var mix_t: f32 = if is_mixed { 1.0 } else { 0.0 };
    var needs_anim = false;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(if active { 1.0 } else { 0.0 });
            st.secondary_slide.reset(if is_mixed { 1.0 } else { 0.0 });
        }
        st.primary_slide.duration(if active { 1.0 } else { 0.0 }, 0.26, rm);
        st.secondary_slide.duration(if is_mixed { 1.0 } else { 0.0 }, 0.26, rm);
        let t_raw, a1 = st.primary_slide.value(rm);
        let m_raw, a2 = st.secondary_slide.value(rm);
        tint = kui_ui::clamp01(t_raw);
        mix_t = kui_ui::clamp01(m_raw);
        needs_anim = a1 || a2;
    }
    if needs_anim { ui.request_animation_frame(); }

    let p = kui::paint_get();
    let r = kui::surface_radius();
    let box_bg = p.panel.blend(p.bright.opacity(tint));
    let box_bc = p.faint.blend(p.bright.opacity(tint));
    let inner_sz = 20.0 * (0.6 + 0.4 * tint);

    let bx = kui_ui::div(ui)
        .size(22.0)
        .flex_none()
        .rounded(r)
        .border_1().border_color(box_bc)
        .bg(box_bg)
        .flex_row().items_center().justify_center()
        .child(kui_ui::div(ui).size(inner_sz).flex_row().items_center().justify_center()
            .child(render_check_stroke(ui, tint, mix_t, 16.0, p.inverse.opacity(tint))));

    var text_col = kui_ui::div(ui).flex_col().gap(2.0)
        .child(kui_ui::text_el(ui, cb.label_str).text_size(14.0).font_medium().text_color(p.ink));
    if cb.description_str.len > 0 {
        text_col = text_col.child(
            kui_ui::text_el(ui, cb.description_str).text_size(12.0).line_height(17.0).text_color(p.faint)
        );
    }

    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(cb.label_str)
        .tab_index(if cb.is_disabled { -1 } else { 0 })
        .disabled(cb.is_disabled)
        .checked(is_on)
        .h(48.0).flex_none().justify_center()
        .rounded(r)
        .flex_row().items_center().gap(12.0)
        .focus_ring(p.focus)
        .child(bx)
        .child(text_col);

    if cb.is_disabled { el = el.opacity(0.45); }
    else { el = el.cursor_pointer(); }

    return el, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:checkbox");
    var checked = true;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
        }
        checked = st.bool_val;
    }
    var cb = new(
        "checkbox-archived",
        kui::tr(ui, "Include archived projects", "包含归档项目"),
        checked,
    ).with_description(
        kui::tr(ui, "Show projects that are no longer active.", "显示不再活跃的项目。")
    );
    let el, _ = cb.render(ui);
    {
        let st2 .= ui.state_of(sid);
        st2.bool_val = cb.checked;
    }
    el
}
