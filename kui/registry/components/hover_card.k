// PreviewCard (HoverCard) — Hoverable and click/focus-accessible identity preview card.
// Source-to-source pure-K port of KUI registry/src/components/hover_card.rs,
// primitives/nav.rs (Hint), and apps/story/src/family_story/navigation.rs.

namespace kui_hover_card;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;

struct Hint {
    id_str: const u8[:],
    name: const u8[:],
    badge: const u8[:],
    pinned: bool = false,
}

struct PreviewCard {
    hint: Hint,
    role_text: const u8[:],
    bio_text: const u8[:],
}

fn new(
    id: const u8[:] = "hover-card",
    name: const u8[:] = "Jasmine Brooks",
    badge: const u8[:] = "JB",
    role_text: const u8[:] = "Product designer · Design systems",
    bio_text: const u8[:] = "Working on the next generation of workspace tools.",
) -> PreviewCard {
    PreviewCard {
        hint: Hint { id_str: id, name: name, badge: badge, pinned: false },
        role_text: role_text,
        bio_text: bio_text,
    }
}

fn render(pc: PreviewCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(pc.hint.id_str);
    let trig_id = kui_ui::eid_child(base, "hint");
    let panel_id = kui_ui::eid_child(base, "hint-panel");
    let anim_id = kui_ui::eid_child(base, "anim");

    if ui.was_clicked(trig_id) {
        pc.hint.pinned = !pc.hint.pinned;
    }
    if ui.key_pressed_named("Escape") {
        pc.hint.pinned = false;
    }

    let open = pc.hint.pinned || ui.is_hovered(trig_id) || ui.is_hovered(panel_id) || ui.is_focus_visible(trig_id);

    var t: f32 = if open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(t);
        }
        rs.primary_slide.duration(if open { 1.0 } else { 0.0 }, if open { 0.16 } else { 0.12 }, rm);
        let t_raw, active = rs.primary_slide.value(rm);
        t = kui_ui::clamp01(t_raw);
        anim_active = active;
    }
    if anim_active { ui.request_animation_frame(); }

    let avatar_col = kui_ui::rgb(0x547260);
    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(pc.hint.name)
        .expanded(open)
        .tab_index(0)
        .h(36.0).px_pad(12.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(
            kui_ui::div(ui).size(22.0).flex_none().rounded_full().bg(avatar_col)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, pc.hint.badge).text_size(9.5).font_medium().text_color(kgpui::white()).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, pc.hint.name).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .flex_col().items_center()
        .child(trigger);

    if open || t > 0.01 {
        let card_w = min(280.0, max(230.0, ui.viewport_w - 48.0));
        let dy = (1.0 - t) * -6.0;
        let card = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.Group)
            .aria_label(pc.hint.name)
            .w(card_w).p(16.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .opacity(t)
            .flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).size(26.0).flex_none().rounded_full().bg(avatar_col)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, pc.hint.badge).text_size(10.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, pc.hint.name).text_size(15.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, pc.role_text).text_size(13.0).text_color(p.secondary))
            .child(kui_ui::text_el(ui, pc.bio_text).text_size(13.0).line_height(19.0).text_color(p.ink));

        root = root.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().top(44.0 + dy)
                .child(card)
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:hover-card");

    var pc = new(
        "preview-jasmine",
        "Jasmine Brooks",
        "JB",
        kui::tr(ui, "Product designer · Design systems", "产品设计师 · 设计系统"),
        kui::tr(ui, "Working on the next generation of workspace tools.", "正在设计下一代工作区工具。"),
    );
    {
        let rs .= ui.state_of(sid);
        pc.hint.pinned = rs.bool_val;
    }

    let card_el = pc.render(ui);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = pc.hint.pinned;
    }

    kui_ui::div(ui)
        .h(220.0)
        .flex_col().items_center().justify_start().pt(14.0)
        .child(card_el)
}
