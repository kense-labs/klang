// Drawer — Keyboard-contained side sheet with fixed right edge, dimmed scrim,
// spring slide transition, and Escape/scrim/Close dismissal.
// Source-to-source pure-K port of KUI registry/src/components/drawer.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_drawer;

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

enum DrawerEvent {
    None,
    Opened,
    Closed,
}

struct Drawer {
    id_str: const u8[:],
    trigger: const u8[:],
    title: const u8[:],
    open: bool = false,
}

fn new(
    id: const u8[:] = "drawer",
    trigger: const u8[:] = "Open details",
    title: const u8[:] = "Project details",
) -> Drawer {
    Drawer {
        id_str: id,
        trigger: trigger,
        title: title,
        open: false,
    }
}

fn render(dr: Drawer&, ui: kui_ui::Ui&, stage_w: f32, stage_h: f32, body: kui_ui::El) -> kui_ui::El, DrawerEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(dr.id_str);
    let launch_id = kui_ui::eid_child(base, "launch");
    let scrim_id = kui_ui::eid_child(base, "backdrop");
    let sheet_id = kui_ui::eid_child(base, "sheet");
    let close_id = kui_ui::eid_child(base, "close");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = DrawerEvent.None;

    if !dr.open && ui.was_clicked(launch_id) {
        dr.open = true;
        ev = DrawerEvent.Opened;
    } else if dr.open && (ui.was_clicked(close_id) || ui.was_clicked(scrim_id) || ui.key_pressed_named("Escape")) {
        dr.open = false;
        ev = DrawerEvent.Closed;
    }

    var slide_t: f32 = if dr.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(slide_t);
        }
        rs.primary_slide.duration(if dr.open { 1.0 } else { 0.0 }, if dr.open { 0.32 } else { 0.22 }, rm);
        let s_raw, sa = rs.primary_slide.value(rm);
        slide_t = kui_ui::clamp01(s_raw);
        anim_active = sa;
    }
    if anim_active { ui.request_animation_frame(); }

    let launch_btn = kui_ui::div(ui)
        .id_u64(launch_id)
        .role(kgpui::Role.Button)
        .aria_label(dr.trigger)
        .expanded(dr.open)
        .tab_index(0)
        .h(38.0).px_pad(16.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, dr.trigger).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    var stage = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w(stage_w).max_w(536.0).h(stage_h)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .overflow_hidden()
        .flex_col().items_center().justify_center();

    // Hide launch trigger while drawer is open so it never bleeds behind the sheet
    if !dr.open && slide_t <= 0.02 {
        stage = stage.child(launch_btn);
    }

    if dr.open || slide_t > 0.01 {
        let sheet_w = min(352.0, max(220.0, stage_w - 24.0));
        let right_off = if rm { 0.0 } else { -sheet_w * (1.0 - slide_t) };
        let close_lbl = kui::tr(ui, "Close", "关闭");

        let sheet = kui_ui::div(ui)
            .id_u64(sheet_id)
            .role(kgpui::Role.Dialog)
            .aria_label(dr.title)
            .absolute().top(0.0).bottom(0.0).right(right_off)
            .w(sheet_w).p(20.0)
            .rounded_tl(r).rounded_bl(r)
            .bg(p.panel).border_l_1().border_color(p.line).shadow_lg()
            .overflow_y_scroll()
            .opacity(if rm { slide_t } else { 1.0 })
            .flex_col().gap(16.0)
            .child(
                kui_ui::div(ui)
                    .w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, dr.title).text_size(18.0).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(close_id)
                            .role(kgpui::Role.Button)
                            .aria_label(close_lbl)
                            .tab_index(0)
                            .size(32.0).flex_none().rounded(r).hover_bg(p.hover)
                            .flex_row().items_center().justify_center()
                            .cursor_pointer().focus_ring(p.focus)
                            .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.secondary))
                    )
            )
            .child(body);

        let scrim_alpha: f32 = if ui.dark_mode { 0.44 } else { 0.20 };
        let shade = kui_ui::div(ui)
            .id_u64(scrim_id)
            .overlay()
            .absolute().inset_0()
            .rounded(r)
            .bg(kgpui::black().opacity(scrim_alpha * slide_t))
            .overflow_hidden()
            .child(sheet);

        stage = stage.child(shade);
    }

    return stage, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:drawer");

    var dr = new(
        "project-drawer",
        kui::tr(ui, "Open details", "查看详情"),
        kui::tr(ui, "Project details", "项目详情"),
    );
    {
        let rs .= ui.state_of(sid);
        dr.open = rs.bool_val;
    }

    let detail_rows: const u8[:][3] = [
        kui::tr(ui, "Owner · Maya Chen", "负责人 · 陈玛雅"),
        kui::tr(ui, "Stage · In review", "阶段 · 审核中"),
        kui::tr(ui, "Next review · October 4", "下次评审 · 10 月 4 日"),
    ];

    var body = kui_ui::div(ui)
        .w_full().flex_col().gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Launch workspace", "发布工作区")).text_size(16.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Review the owner, release stage, and next review from one place.",
                    "在这里查看负责人、发布阶段和下一次评审。"
                )
            ).text_size(14.0).line_height(20.0).text_color(p.secondary)
        );
    for row_txt in detail_rows {
        body = body.child(
            kui_ui::div(ui).w_full().py_pad(8.0).border_b_1().border_color(p.line)
                .child(kui_ui::text_el(ui, row_txt).text_size(13.0).text_color(p.ink))
        );
    }

    let stage_w = min(536.0, max(300.0, ui.viewport_w - 32.0));
    let el, _ = dr.render(ui, stage_w, 360.0, body);

    {
        let rs .= ui.state_of(sid);
        rs.bool_val = dr.open;
    }
    el
}
