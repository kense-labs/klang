// Popover — An anchored, non-modal contextual panel with icon trigger,
// smooth spring entrance, Escape dismissal, and Got it action.
// Source-to-source pure-K port of KUI registry/src/components/popover.rs,
// primitives/disclosure.rs, and apps/story/src/family_story/workspace.rs.

namespace kui_popover;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import components.button.style;
import components.button.button;

struct PopoverStyle {}

enum SurfaceEvent {
    None,
    Opened,
    Closed,
    Confirmed,
}

struct Popover {
    id_str: const u8[:],
    trigger_label: const u8[:],
    title: const u8[:],
    description: const u8[:] = "",
    cancel_label: const u8[:] = "Got it",
    has_icon: bool = true,
    icon_glyph: kui::Glyph = kui::Glyph.HelpCircle,
    open: bool = false,
}

fn new(
    id: const u8[:] = "why",
    trigger_label: const u8[:] = "Why this status?",
    title: const u8[:] = "Ready for review",
) -> Popover {
    Popover {
        id_str: id,
        trigger_label: trigger_label,
        title: title,
        description: "",
        cancel_label: "Got it",
        has_icon: true,
        icon_glyph: kui::Glyph.HelpCircle,
        open: false,
    }
}

fn with_icon(pop: Popover, g: kui::Glyph) -> Popover {
    Popover { has_icon: true, icon_glyph: g, ..pop }
}

fn with_description(pop: Popover, desc: const u8[:]) -> Popover {
    Popover { description: desc, ..pop }
}

fn with_cancel(pop: Popover, label: const u8[:]) -> Popover {
    Popover { cancel_label: label, ..pop }
}

fn render(pop: Popover&, ui: kui_ui::Ui&) -> kui_ui::El, SurfaceEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(pop.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let panel_id = kui_ui::eid_child(base, "panel");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = SurfaceEvent.None;

    if ui.was_clicked(trig_id) {
        pop.open = !pop.open;
        ev = if pop.open { SurfaceEvent.Opened } else { SurfaceEvent.Closed };
    }
    if pop.open && ui.key_pressed_named("Escape") {
        pop.open = false;
        ev = SurfaceEvent.Closed;
    }

    let dismiss_id = str(pop.id_str, "-dismiss");
    let dismiss_btn, dismiss_hit = kui::button(dismiss_id).secondary().with_size(kui::Size.Sm).label(pop.cancel_label).render(ui);
    if pop.open && dismiss_hit {
        pop.open = false;
        ev = SurfaceEvent.Closed;
    }

    var t: f32 = if pop.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(t);
        }
        rs.primary_slide.duration(if pop.open { 1.0 } else { 0.0 }, if pop.open { 0.24 } else { 0.14 }, rm);
        let t_raw, active = rs.primary_slide.value(rm);
        t = kui_ui::clamp01(t_raw);
        anim_active = active;
    }
    if anim_active { ui.request_animation_frame(); }

    var trig = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(pop.trigger_label)
        .expanded(pop.open)
        .tab_index(0)
        .h(38.0).px_pad(14.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(if pop.open { p.faint } else { p.line })
        .flex_row().items_center().justify_center().gap(7.0)
        .cursor_pointer().focus_ring(p.focus);
    if pop.has_icon {
        trig = trig.child(kui::glyph_icon(ui, pop.icon_glyph, 15.0, p.secondary));
    }
    trig = trig.child(
        kui_ui::text_el(ui, pop.trigger_label).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap()
    );

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .flex_col().items_center()
        .child(trig);

    if pop.open || t > 0.01 {
        let card_w = min(304.0, max(240.0, ui.viewport_w - 48.0));
        let dy = (1.0 - t) * -6.0;
        let card = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.Dialog)
            .aria_label(pop.title)
            .w(card_w).p(16.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_lg()
            .opacity(t)
            .flex_col().gap(8.0)
            .child(kui_ui::text_el(ui, pop.title).text_size(15.0).font_semibold().text_color(p.ink))
            .child(kui_ui::text_el(ui, pop.description).text_size(13.0).line_height(19.0).text_color(p.secondary))
            .child(
                kui_ui::div(ui).w_full().pt(4.0).flex_row().justify_end()
                    .child(dismiss_btn)
            );

        root = root.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().top(46.0 + dy)
                .child(card)
        );
    }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:popover");

    var pop = new(
        "why",
        kui::tr(ui, "Why this status?", "为什么是这个状态？"),
        kui::tr(ui, "Ready for review", "可供评审"),
    )
    .with_icon(kui::Glyph.HelpCircle)
    .with_description(kui::tr(
        ui,
        "All required checks passed. Invite a teammate when you want a second pair of eyes.",
        "所有必需检查均已通过。可以邀请队友一起审阅。"
    ))
    .with_cancel(kui::tr(ui, "Got it", "知道了"));

    {
        let rs .= ui.state_of(sid);
        pop.open = rs.bool_val;
    }

    let pop_el, _ = pop.render(ui);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = pop.open;
    }

    kui_ui::div(ui)
        .h(240.0)
        .flex_col().items_center().justify_start().pt(16.0).gap(12.0)
        .child(pop_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Anchored context stays close to its trigger", "在按钮旁查看状态说明"))
                .text_size(12.0).text_color(p.faint).whitespace_nowrap()
        )
}
