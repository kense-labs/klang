// DetailCard (ExpandableCard) — A summary card with smooth spring width expansion
// and in-place measured detail disclosure.
// Source-to-source pure-K port of KUI registry/src/components/expandable_card.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_expandable_card;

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

struct DetailsChanged {
    expanded: bool = false,
    changed: bool = false,
}

struct DetailCard {
    id_str: const u8[:],
    title: const u8[:],
    summary: const u8[:],
    expanded: bool = false,
}

fn new(
    id: const u8[:] = "detail-card",
    title: const u8[:] = "Launch checklist",
    summary: const u8[:] = "4 of 6 items complete",
) -> DetailCard {
    DetailCard {
        id_str: id,
        title: title,
        summary: summary,
        expanded: false,
    }
}

fn render(dc: DetailCard&, ui: kui_ui::Ui&, body: kui_ui::El) -> kui_ui::El, DetailsChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(dc.id_str);
    let summary_id = kui_ui::eid_child(base, "summary");
    let anim_id = kui_ui::eid_child(base, "fold");

    var ev = DetailsChanged { expanded: dc.expanded, changed: false };

    if ui.was_clicked(summary_id) {
        dc.expanded = !dc.expanded;
        ev = DetailsChanged { expanded: dc.expanded, changed: true };
    }

    var a: f32 = if dc.expanded { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(a);
        }
        rs.primary_slide.duration(if dc.expanded { 1.0 } else { 0.0 }, if dc.expanded { 0.36 } else { 0.24 }, rm);
        let a_raw, aa = rs.primary_slide.value(rm);
        a = kui_ui::clamp01(a_raw);
        anim_active = aa;
    }
    if anim_active { ui.request_animation_frame(); }

    let w_collapsed = min(390.0, max(280.0, ui.viewport_w - 32.0));
    let w_expanded = min(510.0, max(w_collapsed, ui.viewport_w - 32.0));
    let cur_w = w_collapsed + (w_expanded - w_collapsed) * a;

    let header = kui_ui::div(ui)
        .id_u64(summary_id)
        .role(kgpui::Role.Button)
        .aria_label(dc.title)
        .expanded(dc.expanded)
        .tab_index(0)
        .w_full().px_pad(16.0).py_pad(12.0)
        .hover_bg(p.hover.opacity(0.55))
        .flex_row().items_center().justify_between().gap(12.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, dc.title).text_size(15.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, dc.summary).text_size(12.0).text_color(p.secondary))
        )
        .child(kui::glyph_icon(ui, if a > 0.5 { kui::Glyph.Up } else { kui::Glyph.Down }, 16.0, p.secondary));

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w(cur_w)
        .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(header);

    if a > 0.01 {
        let content_op = kui_ui::clamp01((a - 0.30) / 0.70);
        let fold_h = 160.0 * a;
        card = card.child(
            kui_ui::div(ui)
                .w_full().h(fold_h).overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .w(max(260.0, w_expanded - 2.0))
                        .p(16.0)
                        .border_t_1().border_color(p.line)
                        .opacity(content_op)
                        .child(body)
                )
        );
    }

    return card, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:expandable-card");

    var dc = new(
        "launch-checklist",
        kui::tr(ui, "Launch checklist", "发布检查清单"),
        kui::tr(ui, "4 of 6 items complete", "已完成 4 / 6 项"),
    );
    {
        let rs .= ui.state_of(sid);
        dc.expanded = rs.bool_val;
    }

    let body = kui_ui::div(ui)
        .w_full().flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Two steps remain", "还有两项待完成")).text_size(15.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invite reviewers", "邀请评审人")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, "Maya Chen · Jonas Weber").text_size(12.0).text_color(p.secondary))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add release notes", "添加发布说明")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Draft saved on Tuesday", "草稿已于周二保存")).text_size(12.0).text_color(p.secondary))
        );

    let el, _ = dc.render(ui, body);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = dc.expanded;
    }
    el
}
