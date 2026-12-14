// SheetStack — A stack of navigable sheets using stacked bottom sheets or centered
// dialogs (Auto / Sheets / Dialogs) with depth scaling, Back pop, Close all, and Reset.
// Source-to-source pure-K port of KUI registry/src/components/sheet_stack.rs
// and apps/story/src/extra_story/media.rs.

namespace kui_sheet_stack;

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

enum SheetStackPresentation {
    Auto,
    Sheet,
    Dialog,
}

struct SheetLink {
    target_idx: i64,
    id: const u8[:],
    label: const u8[:],
}

struct SheetPage {
    id: const u8[:],
    title: const u8[:],
    description: const u8[:],
}

struct SheetStackChanged {
    depth: i64 = 0,
    changed: bool = false,
}

struct Drag {
    active: bool = false,
    start_y: f32 = 0.0,
    offset_y: f32 = 0.0,
}

struct SheetStack {
    id_str: const u8[:],
    trigger: const u8[:],
    back_label: const u8[:],
    close_label: const u8[:],
    presentation: SheetStackPresentation = SheetStackPresentation.Auto,
    depth: i64 = 0,       // 0 = closed, 1 = [0], 2 = [0, sub_page]
    sub_page: i64 = 1,    // 1 = notifications, 2 = privacy
}

fn pres_to_i64(pr: SheetStackPresentation) -> i64 {
    match pr {
        Auto => 0,
        Sheet => 1,
        Dialog => 2,
    }
}

fn pres_from_i64(v: i64) -> SheetStackPresentation {
    if v == 1 { return SheetStackPresentation.Sheet; }
    if v == 2 { return SheetStackPresentation.Dialog; }
    SheetStackPresentation.Auto
}

fn is_dialog_mode(pr: SheetStackPresentation, stage_w: f32) -> bool {
    pr == SheetStackPresentation.Dialog || (pr == SheetStackPresentation.Auto && stage_w >= 480.0)
}

fn new(
    id: const u8[:] = "sheet-stack",
    trigger: const u8[:] = "Open settings",
    back_label: const u8[:] = "Back",
    close_label: const u8[:] = "Close all",
) -> SheetStack {
    SheetStack {
        id_str: id,
        trigger: trigger,
        back_label: back_label,
        close_label: close_label,
        presentation: SheetStackPresentation.Auto,
        depth: 0,
        sub_page: 1,
    }
}

fn render(ss: SheetStack&, ui: kui_ui::Ui&, stage_w: f32, stage_h: f32) -> kui_ui::El, SheetStackChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ss.id_str);
    let open_id = kui_ui::eid_child(base, "stack-open");
    let scrim_id = kui_ui::eid_child(base, "sheet-stack-layer");
    let back_id = kui_ui::eid_child(base, "stack-back");
    let close_id = kui_ui::eid_child(base, "stack-close");
    let link_notif_id = kui_ui::eid_child(base, "stack-link-0");
    let link_priv_id = kui_ui::eid_child(base, "stack-link-1");
    let anim_id = kui_ui::eid_child(base, "anim");

    let pages: SheetPage[3] = [
        SheetPage {
            id: "account",
            title: kui::tr(ui, "Settings", "设置"),
            description: kui::tr(ui, "Manage your workspace settings", "管理工作区设置"),
        },
        SheetPage {
            id: "notifications",
            title: kui::tr(ui, "Notifications", "通知设置"),
            description: kui::tr(ui, "Choose how to receive updates", "选择接收更新的方式"),
        },
        SheetPage {
            id: "privacy",
            title: kui::tr(ui, "Privacy", "隐私设置"),
            description: kui::tr(ui, "Manage account visibility", "管理账户可见性"),
        },
    ];

    var ev = SheetStackChanged { depth: ss.depth, changed: false };

    if ss.depth == 0 && ui.was_clicked(open_id) {
        ss.depth = 1;
        ev = SheetStackChanged { depth: 1, changed: true };
    } else if ss.depth > 0 {
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            ss.depth = 0;
            ev = SheetStackChanged { depth: 0, changed: true };
        } else if ui.key_pressed_named("Escape") || (ss.depth > 1 && ui.was_clicked(back_id)) {
            ss.depth -= 1;
            ev = SheetStackChanged { depth: ss.depth, changed: true };
        } else if ss.depth == 1 && ui.was_clicked(link_notif_id) {
            ss.sub_page = 1;
            ss.depth = 2;
            ev = SheetStackChanged { depth: 2, changed: true };
        } else if ss.depth == 1 && ui.was_clicked(link_priv_id) {
            ss.sub_page = 2;
            ss.depth = 2;
            ev = SheetStackChanged { depth: 2, changed: true };
        }
    }

    var active_t: f32 = if ss.depth > 0 { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(active_t);
        }
        rs.primary_slide.duration(if ss.depth > 0 { 1.0 } else { 0.0 }, if ss.depth > 0 { 0.26 } else { 0.20 }, rm);
        let a_raw, aa = rs.primary_slide.value(rm);
        active_t = kui_ui::clamp01(a_raw);
        anim_active = aa;
    }
    if anim_active { ui.request_animation_frame(); }

    let launch_btn = kui_ui::div(ui)
        .id_u64(open_id)
        .role(kgpui::Role.Button)
        .aria_label(ss.trigger)
        .tab_index(0)
        .h(38.0).px_pad(16.0).flex_none()
        .rounded(r).bg(p.bright).hover_bg(p.primary_hover(0.14))
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, ss.trigger).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap());

    let launcher = kui_ui::div(ui)
        .flex_col().items_center().gap(10.0)
        .child(
            kui_ui::div(ui).size(64.0).flex_none().rounded_full().bg(kui_ui::rgb(0x725784))
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, "EC").text_size(22.0).font_semibold().text_color(kgpui::white()).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, "Emma Collins").text_size(16.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Product designer · Studio team", "产品设计师 · 工作室团队"))
                .text_size(12.0).text_color(p.secondary)
        )
        .child(kui_ui::div(ui).pt(4.0).child(launch_btn));

    var stage = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w(stage_w).max_w(522.0).h(stage_h)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .overflow_hidden()
        .flex_col().items_center().justify_center();

    // Prevent launcher profile & button from bleeding behind open stack sheets
    if ss.depth == 0 && active_t <= 0.02 {
        stage = stage.child(launcher);
    }

    if ss.depth > 0 {
        let as_dialog = is_dialog_mode(ss.presentation, stage_w);
        let veil: f32 = if ui.dark_mode { 0.56 } else { 0.32 };
        let dim: f32 = if ui.dark_mode { 0.34 } else { 0.16 };

        var layers = kui_ui::div(ui)
            .id_u64(scrim_id)
            .overlay()
            .absolute().inset_0()
            .rounded(r)
            .bg(kgpui::black().opacity(active_t * veil))
            .overflow_hidden();

        // Render from deepest layer (index 0) up to front layer (ss.depth - 1)
        for pos in 0..ss.depth {
            let depth_from_front = ss.depth - 1 - pos;
            let page_idx = if pos == 0 { 0 } else { ss.sub_page };
            let page = pages[page_idx];
            let is_front = depth_from_front == 0;
            let d_f: f32 = depth_from_front;

            var pw: f32 = 0.0;
            var ph: f32 = 0.0;
            var px_left: f32 = 0.0;
            var py_top: f32 = 0.0;
            if as_dialog {
                pw = kui_ui::clampf(stage_w - 32.0, 220.0, 420.0);
                ph = max(210.0, stage_h - 80.0 - 14.0 * d_f);
                px_left = (stage_w - pw) * 0.5;
                py_top = (stage_h - ph) * 0.5 - 14.0 * d_f;
            } else {
                pw = kui_ui::clampf(stage_w - 16.0, 240.0, 500.0);
                ph = max(220.0, stage_h - 32.0 - 10.0 * d_f);
                px_left = (stage_w - pw) * 0.5;
                py_top = stage_h - ph - 10.0 * d_f;
            }

            let scale: f32 = if rm { 1.0 } else { 1.0 - 0.05 * d_f };
            px_left += pw * (1.0 - scale) * 0.5;
            py_top += ph * (1.0 - scale) * 0.5;
            if is_front {
                py_top += (1.0 - active_t) * (if as_dialog { 18.0 } else { 44.0 });
            }
            pw = max(120.0, pw * scale);
            ph = max(120.0, ph * scale);

            let card_id = kui_ui::eid_index(kui_ui::eid_child(base, "stack-sheet"), pos);
            var sheet = kui_ui::div(ui)
                .id_u64(card_id)
                .absolute().left(px_left).top(py_top).w(pw).h(ph)
                .bg(p.panel).border_1().border_color(p.line).shadow_lg()
                .overflow_hidden()
                .flex_col();
            if as_dialog {
                sheet = sheet.rounded(r);
            } else {
                sheet = sheet.rounded_tl(r + 2.0).rounded_tr(r + 2.0);
            }

            if is_front {
                sheet = sheet.role(kgpui::Role.Dialog).aria_label(page.title);
                // Drag handle pill
                sheet = sheet.child(
                    kui_ui::div(ui).w_full().pt(8.0).flex_row().items_center().justify_center()
                        .child(kui_ui::div(ui).w(36.0).h(5.0).rounded_full().bg(p.faint))
                );

                var lead = kui_ui::div(ui).flex_row().items_center().min_w(64.0);
                if ss.depth > 1 {
                    let parent_title = pages[0].title;
                    let back_aria = str(ss.back_label, " ", parent_title);
                    lead = lead.child(
                        kui_ui::div(ui)
                            .id_u64(back_id)
                            .role(kgpui::Role.Button)
                            .aria_label(back_aria)
                            .tab_index(0)
                            .h(32.0).px_pad(8.0).flex_none().rounded_full().hover_bg(p.hover)
                            .flex_row().items_center().gap(4.0).cursor_pointer().focus_ring(p.focus)
                            .child(kui_ui::text_el(ui, "‹").text_size(16.0).text_color(p.secondary).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, parent_title).text_size(13.0).font_medium().text_color(p.secondary).whitespace_nowrap())
                    );
                }

                let close_btn = kui_ui::div(ui)
                    .id_u64(close_id)
                    .role(kgpui::Role.Button)
                    .aria_label(ss.close_label)
                    .tab_index(0)
                    .size(34.0).flex_none().rounded_full().bg(p.tray).hover_bg(p.hover)
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary));

                let header = kui_ui::div(ui)
                    .w_full().min_h(48.0).px_pad(12.0).pt(4.0).pb(2.0)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(lead)
                    .child(
                        kui_ui::text_el(ui, page.title)
                            .text_size(16.0).font_medium().text_color(p.ink)
                            .flex_1().text_center().whitespace_nowrap()
                    )
                    .child(
                        kui_ui::div(ui).min_w(64.0).flex_row().items_center().justify_end()
                            .child(close_btn)
                    );

                sheet = sheet
                    .child(header)
                    .child(
                        kui_ui::div(ui).w_full().px_pad(24.0).pb(8.0).flex_row().justify_center()
                            .child(kui_ui::text_el(ui, page.description).text_size(13.0).text_color(p.secondary).text_center())
                    );

                if page_idx == 0 {
                    let link0_lbl = pages[1].title;
                    let link1_lbl = pages[2].title;
                    let links_col = kui_ui::div(ui)
                        .w_full().px_pad(16.0).py_pad(10.0)
                        .flex_col().gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(link_notif_id).role(kgpui::Role.Button).aria_label(link0_lbl).tab_index(0)
                                .w_full().h(44.0).px_pad(12.0).rounded(r).bg(p.panel).hover_bg(p.hover)
                                .border_1().border_color(p.line)
                                .flex_row().items_center().justify_between().gap(12.0)
                                .cursor_pointer().focus_ring(p.focus)
                                .child(kui_ui::text_el(ui, link0_lbl).text_size(14.0).font_medium().text_color(p.ink).flex_1().min_w(0.0).truncate())
                                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 15.0, p.secondary))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(link_priv_id).role(kgpui::Role.Button).aria_label(link1_lbl).tab_index(0)
                                .w_full().h(44.0).px_pad(12.0).rounded(r).bg(p.panel).hover_bg(p.hover)
                                .border_1().border_color(p.line)
                                .flex_row().items_center().justify_between().gap(12.0)
                                .cursor_pointer().focus_ring(p.focus)
                                .child(kui_ui::text_el(ui, link1_lbl).text_size(14.0).font_medium().text_color(p.ink).flex_1().min_w(0.0).truncate())
                                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 15.0, p.secondary))
                        );
                    sheet = sheet.child(links_col);
                } else {
                    let sub_rows: const u8[:][2] = if page_idx == 1 {
                        [
                            kui::tr(ui, "Release reminders · Enabled", "发布提醒 · 已开启"),
                            kui::tr(ui, "Weekly digest · Mondays 09:00", "每周摘要 · 周一 09:00"),
                        ]
                    } else {
                        [
                            kui::tr(ui, "Profile visibility · Workspace members", "资料可见性 · 工作区成员"),
                            kui::tr(ui, "Activity status · Visible", "在线状态 · 可见"),
                        ]
                    };
                    var detail = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(10.0).flex_col().gap(8.0);
                    for srow in sub_rows {
                        detail = detail.child(
                            kui_ui::div(ui).w_full().p(12.0).rounded(r).bg(p.stage).border_1().border_color(p.line)
                                .child(kui_ui::text_el(ui, srow).text_size(13.0).text_color(p.ink))
                        );
                    }
                    sheet = sheet.child(detail);
                }
            } else {
                // Background layer preview peeks above front layer
                sheet = sheet
                    .child(
                        kui_ui::div(ui).w_full().p(14.0)
                            .child(kui_ui::text_el(ui, page.title).text_size(15.0).font_medium().text_color(p.secondary))
                    )
                    .child(
                        kui_ui::div(ui).absolute().inset_0().bg(kgpui::black().opacity(min(2.0, d_f) * 0.5 * dim))
                    );
            }

            layers = layers.child(sheet);
        }

        stage = stage.child(layers);
    }

    return stage, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:sheet-stack");
    let reset_id = kui_ui::eid_child(sid, "sheet-reset");

    var ss = new(
        "settings-stack",
        kui::tr(ui, "Open settings", "打开设置"),
        kui::tr(ui, "Back", "返回"),
        kui::tr(ui, "Close all", "全部关闭"),
    );

    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            ss.depth = rs.int_val & 0x3;
            ss.sub_page = ((rs.int_val >> 2) & 0x3);
            if ss.sub_page < 1 || ss.sub_page > 2 { ss.sub_page = 1; }
            ss.presentation = pres_from_i64((rs.int_val >> 4) & 0x3);
        } else {
            rs.initialized = true;
        }
    }

    // Mode buttons: Auto / Sheets / Dialogs / Reset
    let mode_lbls: const u8[:][3] = [
        kui::tr(ui, "Auto", "自动"),
        kui::tr(ui, "Sheets", "面板"),
        kui::tr(ui, "Dialogs", "对话框"),
    ];
    for m in 0..3 {
        let mid = kui_ui::eid_index(kui_ui::eid_child(sid, "sheet-mode"), m);
        if ui.was_clicked(mid) {
            ss.presentation = pres_from_i64(m);
        }
    }
    if ui.was_clicked(reset_id) {
        ss.depth = 0;
        ss.presentation = SheetStackPresentation.Auto;
    }

    let stage_w = min(522.0, max(300.0, ui.viewport_w - 32.0));
    let stage_el, _ = ss.render(ui, stage_w, 400.0);

    {
        let rs .= ui.state_of(sid);
        rs.int_val = (ss.depth & 0x3)
            | ((ss.sub_page & 0x3) << 2)
            | ((pres_to_i64(ss.presentation) & 0x3) << 4);
    }

    var modes = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    let cur_m = pres_to_i64(ss.presentation);
    for m in 0..3 {
        let mid = kui_ui::eid_index(kui_ui::eid_child(sid, "sheet-mode"), m);
        let sel = m == cur_m;
        modes = modes.child(
            kui_ui::div(ui)
                .id_u64(mid).role(kgpui::Role.Button).aria_label(mode_lbls[m]).checked(sel).tab_index(0)
                .h(32.0).px_pad(12.0).flex_none().rounded(r)
                .bg(if sel { p.panel } else { p.stage }).hover_bg(p.hover)
                .border_1().border_color(if sel { p.faint } else { p.line })
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, mode_lbls[m]).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }
    let reset_lbl = kui::tr(ui, "Reset", "重置");
    modes = modes.child(
        kui_ui::div(ui)
            .id_u64(reset_id).role(kgpui::Role.Button).aria_label(reset_lbl).tab_index(0)
            .h(32.0).px_pad(12.0).flex_none().rounded(r).bg(p.stage).hover_bg(p.hover)
            .border_1().border_color(p.line)
            .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
            .child(kui_ui::text_el(ui, reset_lbl).text_size(12.0).font_medium().text_color(p.secondary).whitespace_nowrap())
    );

    kui_ui::div(ui)
        .w(stage_w).max_w(522.0)
        .flex_col().gap(12.0)
        .child(stage_el)
        .child(modes)
}
