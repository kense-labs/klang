// Tooltip — A compact description exposed by hover, keyboard focus, or touch/click.
// Source-to-source pure-K port of KUI registry/src/components/tooltip.rs,
// primitives/nav.rs (Hint), and apps/story/src/family_story/navigation.rs.

namespace kui_tooltip;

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

struct Hint {
    id_str: const u8[:],
    name: const u8[:],
    text: const u8[:],
    marker: kui::Glyph = kui::Glyph.HelpCircle,
    pinned: bool = false,
}

struct Tooltip {
    hint: Hint,
}

fn new(id: const u8[:], name: const u8[:], text: const u8[:]) -> Tooltip {
    Tooltip {
        hint: Hint {
            id_str: id,
            name: name,
            text: text,
            marker: kui::Glyph.HelpCircle,
            pinned: false,
        },
    }
}

fn render(tt: Tooltip&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(tt.hint.id_str);
    let trig_id = kui_ui::eid_child(base, "hint");
    let panel_id = kui_ui::eid_child(base, "hint-panel");
    let anim_id = kui_ui::eid_child(base, "anim");

    if ui.was_clicked(trig_id) {
        tt.hint.pinned = !tt.hint.pinned;
    }
    if ui.key_pressed_named("Escape") {
        tt.hint.pinned = false;
    }

    let open = tt.hint.pinned || ui.is_hovered(trig_id) || ui.is_focus_visible(trig_id);

    var t: f32 = if open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(t);
        }
        rs.primary_slide.duration(if open { 1.0 } else { 0.0 }, if open { 0.15 } else { 0.09 }, rm);
        let t_raw, active = rs.primary_slide.value(rm);
        t = kui_ui::clamp01(t_raw);
        anim_active = active;
    }
    if anim_active { ui.request_animation_frame(); }

    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(tt.hint.name)
        .expanded(open)
        .tab_index(0)
        .size(32.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus)
        .child(kui::glyph_icon(ui, tt.hint.marker, 16.0, p.secondary));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .flex_col().items_center()
        .child(trigger);

    if open || t > 0.01 {
        let tip_w = min(245.0, max(180.0, ui.viewport_w - 48.0));
        let lift = (1.0 - t) * 4.0;
        let bubble = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.Status)
            .aria_label(tt.hint.text)
            .w(tip_w).p(9.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .opacity(t)
            .child(
                kui_ui::text_el(ui, tt.hint.text)
                    .text_size(12.0).line_height(17.0).text_color(p.ink)
            );
        root = root.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().top(-58.0 + lift)
                .child(bubble)
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:tooltip");

    var tt = new(
        "visibility-tip",
        kui::tr(ui, "Project visibility information", "项目可见性说明"),
        kui::tr(ui, "Only workspace members can view this project.", "只有工作区成员能查看此项目。"),
    );
    {
        let rs .= ui.state_of(sid);
        tt.hint.pinned = rs.bool_val;
    }

    let tip_el = tt.render(ui);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = tt.hint.pinned;
    }

    kui_ui::div(ui)
        .h(180.0)
        .flex_col().items_center().justify_center().gap(12.0)
        .child(tip_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Hover or focus the icon", "悬停或聚焦图标"))
                .text_size(12.0).text_color(p.secondary).whitespace_nowrap()
        )
}
