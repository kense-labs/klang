// Dialog — A modal decision surface with dimmed scrim, spring elevation,
// Escape/scrim dismissal, and primary/cancel actions.
// Source-to-source pure-K port of KUI registry/src/components/dialog.rs,
// primitives/disclosure.rs, and apps/story/src/family_story/workspace.rs.

namespace kui_dialog;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import components.button.style;
import components.button.button;

struct DialogStyle {}

enum SurfaceEvent {
    None,
    Opened,
    Closed,
    Confirmed,
}

struct Dialog {
    id_str: const u8[:],
    trigger_label: const u8[:],
    title: const u8[:],
    description: const u8[:] = "",
    body_text: const u8[:] = "",
    cancel_label: const u8[:] = "Keep editing",
    confirm_label: const u8[:] = "Publish now",
    destructive: bool = false,
    open: bool = false,
}

fn new(
    id: const u8[:] = "review",
    trigger_label: const u8[:] = "Review changes",
    title: const u8[:] = "Publish workspace",
) -> Dialog {
    Dialog {
        id_str: id,
        trigger_label: trigger_label,
        title: title,
        description: "",
        body_text: "",
        cancel_label: "Keep editing",
        confirm_label: "Publish now",
        destructive: false,
        open: false,
    }
}

fn with_description(d: Dialog, desc: const u8[:]) -> Dialog {
    Dialog { description: desc, ..d }
}

fn with_body_text(d: Dialog, body: const u8[:]) -> Dialog {
    Dialog { body_text: body, ..d }
}

fn with_cancel(d: Dialog, label: const u8[:]) -> Dialog {
    Dialog { cancel_label: label, ..d }
}

fn with_confirm(d: Dialog, label: const u8[:]) -> Dialog {
    Dialog { confirm_label: label, ..d }
}

fn render(d: Dialog&, ui: kui_ui::Ui&) -> kui_ui::El, SurfaceEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(d.id_str);
    let scrim_id = kui_ui::eid_child(base, "scrim");
    let card_id = kui_ui::eid_child(base, "card");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = SurfaceEvent.None;
    if d.open && ui.key_pressed_named("Escape") {
        d.open = false;
        ev = SurfaceEvent.Closed;
    }

    let cancel_id = str(d.id_str, "-cancel");
    let confirm_id = str(d.id_str, "-confirm");
    let cancel_btn, cancel_hit = kui::button(cancel_id).secondary().with_size(kui::Size.Sm).label(d.cancel_label).render(ui);
    var confirm_b = kui::button(confirm_id).with_size(kui::Size.Sm).label(d.confirm_label);
    if d.destructive { confirm_b = confirm_b.danger(); }
    else { confirm_b = confirm_b.primary(); }
    let confirm_btn, confirm_hit = confirm_b.render(ui);

    if d.open {
        if cancel_hit || ui.was_clicked(scrim_id) {
            d.open = false;
            ev = SurfaceEvent.Closed;
        } else if confirm_hit {
            d.open = false;
            ev = SurfaceEvent.Confirmed;
        }
    }

    var t: f32 = if d.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(t);
        }
        rs.primary_slide.duration(if d.open { 1.0 } else { 0.0 }, if d.open { 0.32 } else { 0.16 }, rm);
        let t_raw, active = rs.primary_slide.value(rm);
        t = kui_ui::clamp01(t_raw);
        anim_active = active;
    }
    if anim_active { ui.request_animation_frame(); }

    if !d.open && t <= 0.01 {
        return kui_ui::div(ui).hidden(), ev;
    }

    let lift = (1.0 - t) * 14.0;
    let card_w = min(380.0, max(260.0, ui.viewport_w - 64.0));

    var card = kui_ui::div(ui)
        .id_u64(card_id)
        .role(kgpui::Role.Dialog)
        .aria_label(d.title)
        .w(card_w).p(20.0).mt(lift)
        .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_lg()
        .opacity(t)
        .flex_col().gap(10.0)
        .child(kui_ui::text_el(ui, d.title).text_size(16.0).font_semibold().text_color(p.ink));

    if d.description.len > 0 {
        card = card.child(
            kui_ui::text_el(ui, d.description).text_size(14.0).line_height(20.0).text_color(p.secondary)
        );
    }
    if d.body_text.len > 0 {
        card = card.child(
            kui_ui::div(ui).pt(2.0)
                .child(kui_ui::text_el(ui, d.body_text).text_size(13.0).line_height(19.0).text_color(p.ink))
        );
    }
    card = card.child(
        kui_ui::div(ui)
            .w_full().pt(10.0)
            .flex_row().items_center().justify_end().gap(8.0)
            .child(cancel_btn)
            .child(confirm_btn)
    );

    let scrim_alpha: f32 = if ui.dark_mode { 0.56 } else { 0.38 };
    let modal = kui_ui::div(ui)
        .id_u64(scrim_id)
        .overlay()
        .absolute().inset_0()
        .bg(kgpui::black().opacity(scrim_alpha * t))
        .flex_row().items_center().justify_center()
        .child(card);

    return modal, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:dialog");

    let launch_lbl = kui::tr(ui, "Review changes", "审阅更改");
    let open_btn, open_hit = kui::button("dialog-review-launch").secondary().label(launch_lbl).render(ui);

    var is_open = false;
    var published = false;
    {
        let rs .= ui.state_of(sid);
        is_open = rs.bool_val;
        published = rs.int_val != 0;
    }
    if open_hit { is_open = true; }

    var dlg = new("review", launch_lbl, kui::tr(ui, "Publish workspace", "发布工作区"))
        .with_description(kui::tr(ui, "Your team will see these changes immediately.", "团队成员会立即看到这些更改。"))
        .with_body_text(kui::tr(ui, "Three files are ready to publish. You can still revise them later.", "有三个文件待发布，之后仍可继续修改。"))
        .with_cancel(kui::tr(ui, "Keep editing", "继续编辑"))
        .with_confirm(kui::tr(ui, "Publish now", "立即发布"));
    dlg.open = is_open;

    let modal, ev = dlg.render(ui);
    if ev == SurfaceEvent.Confirmed {
        published = true;
    }

    {
        let rs .= ui.state_of(sid);
        rs.bool_val = dlg.open;
        rs.int_val = if published { 1 } else { 0 };
    }

    let notice_txt = if published {
        kui::tr(ui, "Workspace published", "工作区已发布")
    } else {
        kui::tr(ui, "Opens a focused decision surface", "在对话框中确认发布")
    };

    let stage_w = min(520.0, max(300.0, ui.viewport_w - 32.0));
    var stage = kui_ui::div(ui)
        .relative()
        .w(stage_w).max_w(520.0).h(340.0)
        .rounded(r + 2.0).bg(p.stage).border_1().border_color(p.line).overflow_hidden()
        .flex_col().items_center().justify_center().gap(12.0);

    // Prevent launch trigger from bleeding through behind the open modal dialog
    if !dlg.open {
        stage = stage
            .child(open_btn)
            .child(kui_ui::text_el(ui, notice_txt).text_size(12.0).text_color(p.faint).whitespace_nowrap());
    }
    stage.child(modal)
}
