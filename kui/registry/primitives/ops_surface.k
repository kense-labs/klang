// Shared Operations & Agent Systems surface primitives.
// Exact 1:1 port of KUI registry/src/primitives/ops_surface.rs.

namespace kui;

import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .pro_icons;

fn ops_panel(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = paint_get();
    let r = surface_radius();
    kui_ui::div(ui)
        .flex_col()
        .gap(12.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
}

fn ops_divider(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = paint_get();
    kui_ui::div(ui).w_full().h(1.0).bg(p.line)
}

fn ops_badge(ui: kui_ui::Ui&, text: const u8[:], tint: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_center()
        .h(22.0)
        .px_pad(8.0)
        .rounded_full()
        .bg(tint.opacity(0.14))
        .border_1()
        .border_color(tint.opacity(0.32))
        .child(kui_ui::text_el(ui, text).text_size(11.0).font_medium().text_color(tint).whitespace_nowrap())
}

fn ops_status_dot(ui: kui_ui::Ui&, color: kgpui::Hsla, size_px: f32 = 8.0) -> kui_ui::El {
    kui_ui::div(ui).size(size_px).rounded_full().bg(color).flex_none()
}

fn ops_btn(ui: kui_ui::Ui&, id_name: const u8[:], label: const u8[:], primary: bool = false) -> kui_ui::El, bool {
    let p = paint_get();
    let r = surface_radius();
    let eid = kui_ui::eid_hash(id_name);
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(32.0)
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0)
        .rounded(r)
        .bg(if primary { p.bright } else { p.panel })
        .border_1()
        .border_color(if primary { p.bright } else { p.line })
        .when(!primary) { it.hover_bg(p.hover) }
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, label)
                .text_size(12.0)
                .font_medium()
                .text_color(if primary { p.inverse } else { p.ink })
                .whitespace_nowrap()
        );
    return el, ui.was_clicked(eid);
}

// ops_surface.rs panel text and action metrics.
fn ops_note(ui: kui_ui::Ui&, text: const u8[:]) -> kui_ui::El {
    kui_ui::text_el(ui,text).min_w(0.0).text_size(12.0).line_height(17.0).text_color(paint_get().secondary)
}

fn ops_title(ui: kui_ui::Ui&, text: const u8[:]) -> kui_ui::El {
    kui_ui::text_el(ui,text).min_w(0.0).text_size(14.0).line_height(20.0).font_semibold().text_color(paint_get().ink)
}

fn ops_action(ui: kui_ui::Ui&, id: u64, label: const u8[:], primary: bool = false) -> kui_ui::El {
    let p = paint_get();
    var el = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0)
        .flex_none().flex_row().items_center().justify_center().rounded(surface_radius())
        .cursor_pointer().focus_ring(p.focus);
    if primary { return el.bg(p.bright); }
    el.hover_bg(p.hover)
}

fn ops_text_action(ui: kui_ui::Ui&, id: u64, label: const u8[:], primary: bool = false) -> kui_ui::El {
    let p = paint_get();
    ops_action(ui,id,label,primary).h(32.0).px_pad(9.0)
        .child(kui_ui::text_el(ui,label).text_size(12.0).whitespace_nowrap().text_color(if primary {p.inverse} else {p.ink}))
}

fn ops_transition(ui: kui_ui::Ui&, id: u64, target: f32, seconds: f32) -> f32 {
    let reduced = disabled_motion() || ui.reduced_motion;
    let state .= ui.state_of(id);
    if !state.initialized {
        state.initialized = true;
        state.primary_slide.reset(target);
    }
    state.primary_slide.duration(target,seconds,reduced);
    let v, moving = state.primary_slide.value(reduced);
    if moving { ui.request_animation_frame(); }
    v
}

fn ops_swap_label(ui: kui_ui::Ui&, id: u64, text: const u8[:], size:f32, ink:kgpui::Hsla, height:f32 = 20.0, truncate:bool = false) -> kui_ui::El {
    let rm = ui.reduced_motion || disabled_motion();
    let prev = kui_ui::eid_child(id,"outgoing");
    // Keep weights when a second update interrupts a crossfade.
    let hash = kui_ui::eid_hash(text) as! i64;
    if ui.state_of(id).int_val != hash {
        let age = ui.state_of(id).clock.age(rm);
        let exit = kui_ui::clamp01(1.0-age/0.10);
        var kept: i64 = 0;
        for i in 0..ui.state_of(prev).int_val {
            let from = kui_ui::eid_index(prev,i);
            let weight = ui.state_of(from).float_val*exit;
            if weight > 0.01 {
                let dest = kui_ui::eid_index(prev,kept);
                let label = ui.read_text_state(from,"");
                ui.write_text_state(dest,label);
                ui.state_of(dest).float_val = weight;
                kept += 1;
            }
        }
        if ui.state_of(id).int_val != 0 {
            let weight = kui_ui::clamp01(age/0.16);
            if weight > 0.01 && !rm {
                let dest = kui_ui::eid_index(prev,kept);
                let label = ui.read_text_state(id,"");
                ui.write_text_state(dest,label);
                ui.state_of(dest).float_val = weight;
                kept += 1;
            }
            ui.state_of(id).clock.restart(rm);
        }
        ui.state_of(prev).int_val = kept;
        ui.write_text_state(id,text);
        ui.state_of(id).int_val = hash;
    }
    let t, active = ui.state_of(id).clock.time(0.16,rm);
    if active { ui.request_animation_frame(); }
    let enter = t/0.16;
    let leave = kui_ui::clamp01(1.0-t/0.10);
    var row = kui_ui::div(ui).relative().h(height).overflow_hidden()
        .child(kui_ui::text_el(ui,text).text_size(size).line_height(height).text_color(ink).whitespace_nowrap()
            .when(truncate) { it.w_full().truncate() }.absolute().top(2.0*(1.0-enter)).left(0.0).opacity(enter));
    if leave <= 0.0 { ui.state_of(prev).int_val = 0; }
    for i in 0..ui.state_of(prev).int_val {
        let key = kui_ui::eid_index(prev,i);
        let label = ui.read_text_state(key,"");
        row = row.child(kui_ui::text_el(ui,label).text_size(size).line_height(height).text_color(ink)
            .whitespace_nowrap().when(truncate) { it.w_full().truncate() }.absolute().left(0.0).top(-2.0*(1.0-leave)).opacity(leave*ui.state_of(key).float_val));
    }
    row
}
