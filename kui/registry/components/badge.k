// Badge — Small semantic labels, optional status mark, and animated content changes.
// Source-to-source pure-K port of KUI registry/src/components/badge.rs & family_story/insights.rs.

namespace kui_badge;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum BadgeTone {
    Neutral,
    Info,
    Success,
    Warning,
    Danger,
}

struct Badge {
    label_str: const u8[:],
    tone: BadgeTone = BadgeTone.Neutral,
    glyph: kui::Glyph = kui::Glyph.Check,
    has_icon: bool = false,
}

fn new(label: const u8[:], tone: BadgeTone = BadgeTone.Neutral) -> Badge {
    Badge { label_str: label, tone: tone, glyph: kui::Glyph.Check, has_icon: false }
}

fn with_icon(b: Badge, g: kui::Glyph) -> Badge {
    Badge { glyph: g, has_icon: true, ..b }
}

fn tone_color(p: kui::Paint, tone: BadgeTone) -> kgpui::Hsla {
    match tone {
        Neutral => p.secondary,
        Info => kui_ui::rgb(0x658fc9),
        Success => p.success,
        Warning => kui_ui::rgb(0xbe9145),
        Danger => p.danger,
    }
}

fn render(b: Badge, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let c = tone_color(p, b.tone);

    var el = kui_ui::div(ui)
        .role(kgpui::Role.Status)
        .flex_none()
        .h(24.0).px_pad(8.0)
        .rounded(r)
        .bg(p.panel.blend(c.opacity(0.12)))
        .flex_row().items_center().justify_center().gap(4.0);
    if b.has_icon {
        el = el.child(kui::glyph_icon(ui, b.glyph, 14.0, c));
    }
    el.child(
        kui_ui::text_el(ui, b.label_str)
            .text_size(12.0).font_medium().text_color(c).whitespace_nowrap()
    )
}

fn render_animated(
    ui: kui_ui::Ui&,
    id_str: const u8[:],
    label: const u8[:],
    tone: BadgeTone,
    prior_tone: BadgeTone,
    glyph: kui::Glyph,
    has_icon: bool,
    t_blend: f32,
) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let c0 = tone_color(p, prior_tone);
    let c1 = tone_color(p, tone);
    let c = c0.blend(c1.opacity(kui_ui::clamp01(t_blend)));

    var el = kui_ui::div(ui)
        .id(id_str)
        .role(kgpui::Role.Status)
        .flex_none()
        .h(24.0).px_pad(8.0)
        .rounded(r)
        .bg(p.panel.blend(c.opacity(0.12)))
        .flex_row().items_center().justify_center().gap(4.0);
    if has_icon {
        el = el.child(kui::glyph_icon(ui, glyph, 14.0, c));
    }
    el.child(
        kui_ui::text_el(ui, label)
            .text_size(12.0).font_medium().text_color(c).whitespace_nowrap()
    )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let sid = kui_ui::eid_hash("demo:badge");
    let btn_id = kui_ui::eid_child(sid, "toggle-review");

    var approved = false;
    var blend_t: f32 = 1.0;
    {
        let st .= ui.state_of(sid);
        if ui.was_clicked(btn_id) {
            st.bool_val = !st.bool_val;
            st.clock.restart(rm);
            ui.request_animation_frame();
        }
        approved = st.bool_val;
        let age, anim = st.clock.time(0.24, rm);
        blend_t = kui_ui::ease(kui_ui::clamp01(age / 0.24));
        if anim { ui.request_animation_frame(); }
    }

    let row0 = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(new(kui::tr(ui, "Design system", "设计系统"), BadgeTone.Neutral).render(ui))
        .child(new(kui::tr(ui, "Beta", "测试版"), BadgeTone.Info).render(ui))
        .child(new(kui::tr(ui, "Paid", "已付款"), BadgeTone.Success).render(ui))
        .child(new(kui::tr(ui, "Trial ends soon", "试用将结束"), BadgeTone.Warning).render(ui))
        .child(new(kui::tr(ui, "Overdue", "已逾期"), BadgeTone.Danger).render(ui));

    let review_badge = render_animated(
        ui,
        "badge-review-live",
        if approved { kui::tr(ui, "Approved", "已通过") } else { kui::tr(ui, "In review", "审阅中") },
        if approved { BadgeTone.Success } else { BadgeTone.Info },
        if approved { BadgeTone.Info } else { BadgeTone.Success },
        if approved { kui::Glyph.Check } else { kui::Glyph.Clock },
        true,
        blend_t,
    );

    let row1 = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(new(kui::tr(ui, "Draft", "草稿"), BadgeTone.Neutral).with_icon(kui::Glyph.Edit).render(ui))
        .child(review_badge)
        .child(new(kui::tr(ui, "Ready", "就绪"), BadgeTone.Success).with_icon(kui::Glyph.Check).render(ui))
        .child(new(kui::tr(ui, "Needs attention", "需关注"), BadgeTone.Warning).with_icon(kui::Glyph.Alert).render(ui))
        .child(new(kui::tr(ui, "Failed", "失败"), BadgeTone.Danger).with_icon(kui::Glyph.Close).render(ui));

    let row2 = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(new(kui::tr(ui, "Archived", "已归档"), BadgeTone.Neutral).render(ui))
        .child(new(kui::tr(ui, "Syncing", "同步中"), BadgeTone.Info).render(ui))
        .child(new(kui::tr(ui, "Live", "在线"), BadgeTone.Success).render(ui))
        .child(new(kui::tr(ui, "Delayed", "延迟"), BadgeTone.Warning).render(ui))
        .child(new(kui::tr(ui, "Down", "离线"), BadgeTone.Danger).render(ui));

    let row3 = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(new("GET", BadgeTone.Info).render(ui))
        .child(new("POST", BadgeTone.Success).render(ui))
        .child(new("PUT", BadgeTone.Warning).render(ui))
        .child(new("PATCH", BadgeTone.Neutral).render(ui))
        .child(new("DELETE", BadgeTone.Danger).render(ui));

    let btn_lbl = if approved {
        kui::tr(ui, "Reopen review", "重新审阅")
    } else {
        kui::tr(ui, "Approve review", "通过审阅")
    };
    let toggle_btn = kui_ui::div(ui)
        .id_u64(btn_id).role(kgpui::Role.Button).aria_label(btn_lbl).tab_index(0)
        .flex_none().h(34.0).px_pad(12.0).rounded(r)
        .bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
        .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, btn_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full().max_w(540.0)
        .flex_col().items_center().gap(12.0)
        .child(row0)
        .child(row1)
        .child(row2)
        .child(row3)
        .child(kui_ui::div(ui).pt(6.0).child(toggle_btn))
}
