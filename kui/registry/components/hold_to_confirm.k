// HoldToConfirm — Hold a pointer or key until the fill reaches the far edge.
// Source-to-source pure-K port of KUI `registry/src/components/hold_to_confirm.rs` & `family_story/collections.rs`.

namespace kui_hold_to_confirm;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum HoldEvent {
    Idle,
    Holding,
    Released,
    Confirmed,
}

struct HoldToConfirm {
    id_str: const u8[:],
    label: const u8[:],
    done_label: const u8[:] = "Done",
    duration_secs: f32 = 1.2,
    progress: f32 = 0.0,
    confirmed: bool = false,
    holding: bool = false,
    keyboard: bool = false,
    event: HoldEvent = HoldEvent.Idle,
    origin: f32 = 0.0,
    timer: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    face: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    fill: kui_ui::Slide = kui_ui::Slide {},
    scale: kui_ui::Slide = kui_ui::Slide {},
    danger: bool = false,
    glyph: kui::Glyph = kui::Glyph.Trash,
}

fn new(id: const u8[:], label: const u8[:] = "Hold to delete") -> HoldToConfirm {
    HoldToConfirm {
        id_str: id,
        label: label,
        fill: kui_ui::slide_snappy(0.0),
        scale: kui_ui::slide_snappy(1.0),
    }
}

fn with_duration(h: HoldToConfirm, duration_secs: f32) -> HoldToConfirm {
    HoldToConfirm { duration_secs: max(0.001, duration_secs), ..h }
}

fn with_done_label(h: HoldToConfirm, label: const u8[:]) -> HoldToConfirm {
    HoldToConfirm { done_label: label, ..h }
}

fn with_icon(h: HoldToConfirm, g: kui::Glyph) -> HoldToConfirm {
    HoldToConfirm { glyph: g, ..h }
}

fn danger(h: HoldToConfirm) -> HoldToConfirm {
    HoldToConfirm { danger: true, ..h }
}

fn reset(h: HoldToConfirm&, ui: kui_ui::Ui&) {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    if h.confirmed { h.face.restart(rm); }
    if h.holding { h.fill.reset(h.elapsed()); }
    h.event = if h.holding { HoldEvent.Released } else { HoldEvent.Idle };
    h.holding = false;
    h.confirmed = false;
    h.fill.set(0.0,rm);
    h.scale.set(1.0,rm);
    let value,_ = h.fill.value(rm);
    h.progress = kui_ui::clamp01(value);
}

fn elapsed(h: const HoldToConfirm&) -> f32 {
    kui_ui::clamp01(h.origin + h.timer.age(false)/max(0.001,h.duration_secs))
}

// Only a new down event can start a hold. Moving back over the button
// after cancelling the gesture must never start another destructive action.
fn update(h: HoldToConfirm&, ui: kui_ui::Ui&, id: u64, rm: bool) -> bool {
    h.event = HoldEvent.Idle;
    let b = ui.bounds_of(id);
    var fresh = false;
    var outside = false;
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.MouseDown && e.button == 1 && ui.is_pressed(id) {
            fresh = true;
        }
        if e.kind == kui_ui::UiEventKind.KeyDown && ui.key_press_eid == id {
            let key = ui.event_key_name(e);
            if key == "Space" || key == " " || key == "Enter" || key == "Return" { fresh = true; }
        }
        if e.kind == kui_ui::UiEventKind.MouseMove && (e.x < b.origin.x-24.0 || e.y < b.origin.y-24.0
            || e.x > b.origin.x+b.size.width+24.0 || e.y > b.origin.y+b.size.height+24.0) {
            outside = true;
        }
    }
    if fresh && !h.confirmed && !h.holding && ui.is_focused(id) {
        h.keyboard = ui.key_press_eid == id;
        let current,_ = h.fill.value(rm);
        h.origin = kui_ui::clamp01(current);
        h.timer.restart(false);
        h.holding = true;
        h.scale.set(0.97,rm);
        h.event = HoldEvent.Holding;
    }
    if h.holding {
        h.progress = h.elapsed();
        let engaged = if h.keyboard { ui.key_press_eid == id } else { ui.is_pressed(id) && !outside };
        if !engaged || !ui.is_focused(id) {
            h.reset(ui);
        } else if h.progress >= 1.0 {
            h.confirmed = true;
            h.holding = false;
            h.event = HoldEvent.Confirmed;
            h.face.restart(rm);
            h.fill.reset(1.0);
            h.scale.set(1.0,rm);
        } else { ui.request_animation_frame(); }
    }
    if !h.holding {
        let frac,active = h.fill.value(rm);
        h.progress = kui_ui::clamp01(frac);
        if active { ui.request_animation_frame(); }
    }
    h.event == HoldEvent.Confirmed
}

fn contents(h: const HoldToConfirm&, ui: kui_ui::Ui&, sw: f32, sh: f32, width: f32, age: f32, ink: kgpui::Hsla) -> kui_ui::El {
    let label = if h.confirmed { h.done_label } else { h.label };
    let old = if h.confirmed { h.label } else { h.done_label };
    let current = if h.confirmed { kui::Glyph.Check } else { h.glyph };
    let prev = if h.confirmed { h.glyph } else { kui::Glyph.Check };
    var mark = kui_ui::div(ui).relative().flex_none().size(18.0);
    if age < 0.10 {
        mark = mark.child(kui::glyph_icon(ui,prev,18.0,ink.opacity(1.0-kui_ui::ease(age/0.10))).absolute().inset_0());
    }
    mark = mark.child(kui::glyph_reveal(ui,current,18.0,ink.opacity(kui_ui::ease(age/0.16)),
        if h.confirmed { kui_ui::ease(age/0.22) } else { 1.0 }));
    kui_ui::div(ui).w(sw).h(sh).flex_none().flex_row().items_center().justify_center().gap(8.0)
        .child(mark)
        .child(kui::control_lettering(ui,old,label,14.0,ink,max(1.0,width-67.0),age))
}

fn render(h: HoldToConfirm&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(h.id_str);
    let confirmed_now = h.update(ui,base,rm);
    let active_label = if h.confirmed { h.done_label } else { h.label };
    let disp_w = kui::control_width(ui,base,kui::label_advance(active_label,14.0)+67.0,0.0,rm);
    let scale_val,scaling = h.scale.value(rm);
    let age,moving = h.face.time(0.48,rm);
    if moving || scaling { ui.request_animation_frame(); }
    let fill_val = h.progress;
    let sw = disp_w * scale_val;
    let sh = 44.0 * scale_val;
    let fg = if h.danger { p.danger } else { p.ink };
    let bg = if h.danger { p.danger } else { p.bright };
    let inv_ink = if h.danger { p.neutral_inverse } else { p.inverse };
    let base_layer = h.contents(ui,sw,sh,disp_w,age,fg);
    let fill_layer = h.contents(ui,sw,sh,disp_w,age,inv_ink).rounded(r).bg(bg);

    let fill_clip = kui_ui::div(ui)
        .absolute()
        .top(0.0)
        .left(0.0)
        .h(sh)
        .w(sw * fill_val)
        .overflow_hidden()
        .child(fill_layer);

    let border_overlay = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .rounded(r)
        .border_1()
        .border_color(if h.confirmed { bg } else { p.line });

    let shell = kui_ui::div(ui)
        .relative()
        .w(sw)
        .h(sh)
        .rounded(r)
        .overflow_hidden()
        .bg(p.panel)
        .child(base_layer)
        .child(fill_clip)
        .child(border_overlay);

    let el = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Button)
        .aria_label(active_label)
        .tab_index(0)
        .relative()
        .flex_none()
        .w(disp_w)
        .h(44.0)
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(r)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(shell);

    return el, confirmed_now;
}

var previews: HoldToConfirm[24] = [HoldToConfirm { id_str: "delete", label: "" };24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let restore_id = kui_ui::eid_hash("demo:hold-to-confirm:restore");
    let h .= previews[ui.preview_slot];
    if ui.begin_demo("demo:hold-to-confirm:state",true) {
        h = new("delete", kui::tr(ui, "Hold to delete", "按住删除"))
            .with_done_label(kui::tr(ui, "Deleted", "已删除"));
    }
    if ui.was_clicked(restore_id) { h.reset(ui); }
    let ctrl, _ = h.render(ui);

    var footer = kui_ui::div(ui)
        .h(24.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0);

    if !h.confirmed {
        let hint_txt = if h.holding {
            kui::tr(ui, "Keep holding to delete", "继续按住以删除")
        } else {
            kui::tr(ui, "Hold for 1.2 seconds, or hold Space", "按住 1.2 秒，或按住空格键")
        };
        footer = footer.child(
            kui_ui::text_el(ui, hint_txt)
                .text_size(13.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
        );
    } else {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(restore_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Restore", "还原"))
                .tab_index(0)
                .h(24.0)
                .px_pad(8.0)
                .rounded(r)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Restore", "还原"))
                        .text_size(13.0)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        );
    }

    kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(14.0)
        .child(ctrl)
        .child(footer)
}
