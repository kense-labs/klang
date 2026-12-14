// Toaster — Calm Pro stacked notification toaster with trigger deck, hover/F8 fan-out, vector status morphs, and undo.
// Source-to-source pure-K port of KUI registry/src/components/toaster.rs.

namespace kui_toaster;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let ICON_DOC: const u8[:] = "<path d=\"M7 3.5h7l4.5 4.5v11a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 19V5A1.5 1.5 0 0 1 7 3.5zM14 3.5V8h4.5M8.5 12.5h7M8.5 16h5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_FLOPPY: const u8[:] = "<path d=\"M6 4h9.5L20 8.5V18a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM8 4v4.5h7V4M8 20v-6h8v6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_SYNC_ARROWS: const u8[:] = "<path d=\"M19.5 12a7.5 7.5 0 0 1-13.3 4.8M4.5 12a7.5 7.5 0 0 1 13.3-4.8M18 3.5v4h-4M6 20.5v-4h4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let CARD_WIDTH: f32 = 356.0;
let CARD_HEIGHT: f32 = 68.0;
let FAN_GAP: f32 = 10.0;

enum ToasterPosition {
    TopLeft,
    TopCenter,
    TopRight,
    BottomLeft,
    BottomCenter,
    BottomRight,
}

enum ToastKind {
    Default,
    Success,
    Action,
    Error,
    PromisePending,
    PromiseResolved,
}

// Preset codes stored compactly in the 3-slot queue:
// 0=SeedPromisePending, 1=SeedPromiseResolved, 2=SeedTrashAction, 3=SeedDraftSuccess,
// 4=DefaultLink, 5=SuccessDraft, 6=ActionTrash, 7=ErrorSync,
// 8=PromiseSaving, 9=PromiseSaved, 10=RestoredFile
struct ToastSlot {
    preset: i64,
    id: i64,
}

struct Toaster {
    id_str: const u8[:],
    position: ToasterPosition = ToasterPosition.BottomRight,
    count: i64 = 3,
    slots: ToastSlot[3],
    next_id: i64 = 4,
    pinned_expand: bool = false,
    show_hairline: bool = true,
    show_triggers: bool = true,
}

fn new(id: const u8[:] = "app-toaster") -> Toaster {
    Toaster {
        id_str: id,
        position: ToasterPosition.BottomRight,
        count: 3,
        slots: [
            ToastSlot { preset: 0, id: 3 },
            ToastSlot { preset: 2, id: 2 },
            ToastSlot { preset: 3, id: 1 },
        ],
        next_id: 4,
        pinned_expand: false,
        show_hairline: true,
        show_triggers: true,
    }
}

fn slot_kind(preset: i64) -> ToastKind {
    if preset == 0 || preset == 8 { return ToastKind.PromisePending; }
    if preset == 1 || preset == 9 { return ToastKind.PromiseResolved; }
    if preset == 3 || preset == 5 || preset == 10 { return ToastKind.Success; }
    if preset == 2 || preset == 6 { return ToastKind.Action; }
    if preset == 7 { return ToastKind.Error; }
    ToastKind.Default
}

fn slot_title(ui: kui_ui::Ui&, preset: i64) -> const u8[:] {
    if preset == 0 { return kui::tr(ui, "Saving report…", "正在保存报告…"); }
    if preset == 1 { return kui::tr(ui, "Saved & synced", "报告已保存"); }
    if preset == 2 { return kui::tr(ui, "Moved to trash", "已移至废纸篓"); }
    if preset == 3 { return kui::tr(ui, "Draft saved", "草稿已自动保存"); }
    if preset == 4 { return kui::tr(ui, "Link copied to clipboard", "分享链接已复制"); }
    if preset == 5 { return kui::tr(ui, "Draft saved", "草稿已保存"); }
    if preset == 6 { return kui::tr(ui, "File moved to trash", "文件已移至废纸篓"); }
    if preset == 7 { return kui::tr(ui, "Cloud sync failed", "云端同步失败"); }
    if preset == 8 { return kui::tr(ui, "Saving changes…", "正在保存并发布…"); }
    if preset == 9 { return kui::tr(ui, "Saved", "保存成功"); }
    kui::tr(ui, "File restored", "已撤销删除并恢复文件")
}

fn slot_desc(ui: kui_ui::Ui&, preset: i64) -> const u8[:] {
    if preset == 0 { return "Q3-Board-Report.pdf · 4.2 MB"; }
    if preset == 1 { return kui::tr(ui, "Shared with 8 workspace reviewers", "已自动同步给 8 位协作成员"); }
    if preset == 2 { return "Q2-Forecast-Archive.xlsx"; }
    if preset == 3 { return kui::tr(ui, "Q3 Board Report · all changes kept", "财务季报 · 保留全部修订记录"); }
    if preset == 4 { return kui::tr(ui, "Q3 Board Report · workspace view access", "Q3 财务季报 · 团队成员只读权限"); }
    if preset == 5 { return kui::tr(ui, "Q3 Board Report · all changes kept", "Q3 财务季报 · 所有更改均已保留"); }
    if preset == 6 { return "Q3-Board-Report.pdf"; }
    if preset == 7 { return kui::tr(ui, "Upstream connection timed out — retry shortly", "连接上游存储超时，请稍后重试"); }
    if preset == 8 { return "Q3-Board-Report.pdf · 4.2 MB"; }
    if preset == 9 { return kui::tr(ui, "Shared with 8 workspace reviewers", "Q3 财务季报已同步给 8 位审阅人"); }
    kui::tr(ui, "Q3-Board-Report.pdf returned to Finance", "Q3-Board-Report.pdf 已回到原目录")
}

fn slot_action(ui: kui_ui::Ui&, preset: i64) -> const u8[:] {
    if preset == 2 || preset == 6 { return kui::tr(ui, "Undo", "撤销"); }
    ""
}

fn push_front(t: Toaster&, preset: i64) {
    let nid = t.next_id;
    t.next_id = (t.next_id + 1) & 127;
    if t.next_id == 0 { t.next_id = 1; }
    t.slots[2] = t.slots[1];
    t.slots[1] = t.slots[0];
    t.slots[0] = ToastSlot { preset: preset, id: nid };
    t.count = min(3, t.count + 1);
}

fn remove_slot(t: Toaster&, idx: i64) {
    if idx < 0 || idx >= t.count { return; }
    var j = idx;
    while j + 1 < t.count {
        t.slots[j] = t.slots[j + 1];
        j += 1;
    }
    t.count -= 1;
}

// Vector 18x18 status icon matching upstream `render_toast_status_icon`:
// spinner arc for PromisePending, ring + check for Success/PromiseResolved,
// ring + cross for Error, ring + info 'i' for Default/Action.
fn status_icon_canvas(
    ui: kui_ui::Ui&,
    eid: u64,
    kind: ToastKind,
    spin_secs: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let is_loading = kind == ToastKind.PromisePending;
    let is_success = kind == ToastKind.Success || kind == ToastKind.PromiseResolved;
    let is_error = kind == ToastKind.Error;

    var ring_sweep: f32 = if is_loading { 0.28 } else { 1.0 };
    var mark_draw: f32 = if is_loading { 0.0 } else { 1.0 };
    var anim = false;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(ring_sweep);
            st.secondary_slide.reset(mark_draw);
        }
        st.primary_slide.duration(if is_loading { 0.28 } else { 1.0 }, 0.38, rm);
        st.secondary_slide.duration(if is_loading { 0.0 } else { 1.0 }, 0.32, rm);
        let rv, ra = st.primary_slide.value(rm);
        let mv, ma = st.secondary_slide.value(rm);
        ring_sweep = clamp(rv, 0.08, 1.0);
        mark_draw = kui_ui::clamp01(mv);
        if ra || ma || is_loading { anim = true; }
    }
    if anim && !rm { ui.request_animation_frame(); }

    let stroke_col = if is_loading {
        p.muted
    } else if is_success {
        if p.dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) }
    } else if is_error {
        if p.dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) }
    } else if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgba(0x0060e2c4)
    };

    let side: f32 = 18.0;
    let cx = side * 0.5;
    let cy = side * 0.5;
    let rad = side * 0.40;
    let half_pi: f32 = PI * 0.5;
    let frac_spin: f32 = (spin_secs / 0.76) - floor(spin_secs / 0.76);
    let base_rot: f32 = if is_loading { frac_spin * TAU - half_pi } else { -half_pi };
    let ring_alpha: f32 = if is_loading { 0.92 } else { 0.24 + 0.68 * (1.0 - mark_draw) };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let steps: i64 = 24;
    for i in 0..(steps + 1) {
        let u: f32 = i / 24.0;
        let a: f32 = base_rot + u * ring_sweep * TAU;
        let pt = kui_ui::point(cx + rad * cos(a), cy + rad * sin(a));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.65, stroke_col.opacity(ring_alpha), true);

    if mark_draw > 0.02 {
        if is_success {
            let p0x = side * 0.31; let p0y = side * 0.52;
            let p1x = side * 0.45; let p1y = side * 0.65;
            let p2x = side * 0.70; let p2y = side * 0.37;
            pb.reset();
            pb.move_to(kui_ui::point(p0x, p0y));
            let knee: f32 = 0.38;
            if mark_draw <= knee {
                let u = mark_draw / knee;
                pb.line_to(kui_ui::point(p0x + (p1x - p0x) * u, p0y + (p1y - p0y) * u));
            } else {
                pb.line_to(kui_ui::point(p1x, p1y));
                let u = (mark_draw - knee) / (1.0 - knee);
                pb.line_to(kui_ui::point(p1x + (p2x - p1x) * u, p1y + (p2y - p1y) * u));
            }
            pb.stroke_into(dl, 1.65, stroke_col.opacity(mark_draw), true);
        } else if is_error {
            let a0x = side * 0.35; let a0y = side * 0.35;
            let a1x = side * 0.65; let a1y = side * 0.65;
            let u1 = kui_ui::clamp01(mark_draw * 1.6);
            pb.reset();
            pb.move_to(kui_ui::point(a0x, a0y));
            pb.line_to(kui_ui::point(a0x + (a1x - a0x) * u1, a0y + (a1y - a0y) * u1));
            pb.stroke_into(dl, 1.65, stroke_col, true);
            if mark_draw > 0.35 {
                let u2 = kui_ui::clamp01((mark_draw - 0.35) / 0.65);
                pb.reset();
                pb.move_to(kui_ui::point(a1x, a0y));
                pb.line_to(kui_ui::point(a1x + (a0x - a1x) * u2, a0y + (a1y - a0y) * u2));
                pb.stroke_into(dl, 1.65, stroke_col, true);
            }
        } else {
            pb.reset();
            pb.move_to(kui_ui::point(cx, side * 0.45));
            pb.line_to(kui_ui::point(cx, side * 0.68));
            pb.stroke_into(dl, 1.65, stroke_col.opacity(mark_draw), true);
            pb.reset();
            pb.add_circle(cx, side * 0.32, 1.1, 10);
            pb.fill_into(dl, stroke_col.opacity(mark_draw));
        }
    }

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn trigger_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon_el: kui_ui::El,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .flex_1().min_w(0.0).h(32.0).px_pad(10.0).rounded(6.0)
        .bg(card_bg).hover_bg(p.hover)
        .border_1().border_color(p.line_strong)
        .flex_row().items_center().gap(7.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(icon_el)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
        )
}

fn render(t: Toaster&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(t.id_str);
    let trig_def = kui_ui::eid_child(base, "trig-default");
    let trig_ok = kui_ui::eid_child(base, "trig-success");
    let trig_act = kui_ui::eid_child(base, "trig-action");
    let trig_err = kui_ui::eid_child(base, "trig-error");
    let trig_prom = kui_ui::eid_child(base, "trig-promise");
    let f8_btn = kui_ui::eid_child(base, "f8-toggle");
    let stack_id = kui_ui::eid_child(base, "toast-stack-region");

    var pushed_promise = false;
    if ui.was_clicked(trig_def) { t.push_front(4); }
    else if ui.was_clicked(trig_ok) { t.push_front(5); }
    else if ui.was_clicked(trig_act) { t.push_front(6); }
    else if ui.was_clicked(trig_err) { t.push_front(7); }
    else if ui.was_clicked(trig_prom) {
        t.push_front(8);
        pushed_promise = true;
    }
    if ui.was_clicked(f8_btn) {
        t.pinned_expand = !t.pinned_expand;
    }

    // Handle per-slot action (Undo) or close clicks
    var undo_clicked = false;
    var remove_idx: i64 = -1;
    for slot in 0..t.count {
        let act_id = kui_ui::eid_index(base, 300 + slot);
        let close_id = kui_ui::eid_index(base, 400 + slot);
        if ui.was_clicked(act_id) {
            remove_idx = slot;
            undo_clicked = true;
        } else if ui.was_clicked(close_id) {
            remove_idx = slot;
        }
    }
    if remove_idx >= 0 {
        t.remove_slot(remove_idx);
        if undo_clicked {
            t.push_front(10);
        }
    }

    // Check promise auto-resolution (1.7s for seeded, 1.45s for triggered)
    let now_s: f32 = kui_ui::now_secs() as f32;
    var has_pending_promise = false;
    for s in 0..t.count {
        if t.slots[s].preset == 0 || t.slots[s].preset == 8 { has_pending_promise = true; }
    }

    var stack_hovered = ui.is_hovered(stack_id);
    for slot in 0..t.count {
        if ui.is_hovered(kui_ui::eid_index(base, 200 + slot))
            || ui.is_hovered(kui_ui::eid_index(base, 300 + slot))
            || ui.is_hovered(kui_ui::eid_index(base, 400 + slot))
        {
            stack_hovered = true;
        }
    }
    let fanned = t.pinned_expand || stack_hovered;

    var fan_t: f32 = if fanned { 1.0 } else { 0.0 };
    var spin_secs: f32 = now_s;
    var anim = false;
    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.float_val = now_s;
            st.float_val2 = now_s;
            st.primary_slide.reset(fan_t);
        }
        if pushed_promise {
            st.float_val = now_s;
        }
        if has_pending_promise {
            let elapsed = now_s - st.float_val;
            if elapsed >= 1.7 {
                for s in 0..t.count {
                    if t.slots[s].preset == 0 { t.slots[s].preset = 1; }
                    else if t.slots[s].preset == 8 { t.slots[s].preset = 9; }
                }
            } else {
                anim = true;
            }
        }
        spin_secs = now_s - st.float_val2;
        st.primary_slide.duration(if fanned { 1.0 } else { 0.0 }, 0.28, rm);
        let fv, fa = st.primary_slide.value(rm);
        fan_t = kui_ui::clamp01(fv);
        if fa { anim = true; }
    }
    if anim && !rm { ui.request_animation_frame(); }

    let card_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let hairline_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) };

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(CARD_WIDTH)
        .flex_col().items_center().gap(14.0);

    if t.show_triggers {
        let btn_default = trigger_btn(
            ui, trig_def, kui::tr(ui, "Default", "默认通知"),
            kui::pro_icon(ui, kui::ProIcon.Link, 15.0, p.muted), card_bg, p,
        );
        let btn_success = trigger_btn(
            ui, trig_ok, kui::tr(ui, "Success", "成功保存"),
            kui::pro_svg(ui, ICON_FLOPPY, 15.0, 24.0, p.muted), card_bg, p,
        );
        let btn_action = trigger_btn(
            ui, trig_act, kui::tr(ui, "Action / Undo", "带撤销动作"),
            kui::pro_icon(ui, kui::ProIcon.Trash, 15.0, p.muted), card_bg, p,
        );
        let btn_error = trigger_btn(
            ui, trig_err, kui::tr(ui, "Error", "异常告警"),
            kui::pro_svg(ui, ICON_SYNC_ARROWS, 15.0, 24.0, p.muted), card_bg, p,
        );
        let btn_promise = trigger_btn(
            ui, trig_prom,
            kui::tr(ui, "Promise (Saving → Saved)", "异步状态流转 (保存中 → 已保存)"),
            kui::pro_icon(ui, kui::ProIcon.Upload, 15.0, p.blue), card_bg, p,
        );

        let trigger_card = kui_ui::div(ui)
            .w_full().p(13.0).rounded(10.0)
            .bg(card_bg).border_1().border_color(card_border).shadow_md()
            .flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .size(35.0).flex_none().rounded(7.0)
                            .bg(p.subtle).border_1().border_color(p.line)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_svg(ui, ICON_DOC, 17.0, 24.0, p.muted))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Q3 Board Report", "Q3 财务董事会报告")).text_size(13.0).line_height(19.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Finance · edited 2 min ago", "财务部 · 2 分钟前编辑")).text_size(12.0).line_height(16.0).text_color(p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(7.0)
                    .child(kui_ui::div(ui).w_full().flex_row().gap(7.0).child(btn_default).child(btn_success))
                    .child(kui_ui::div(ui).w_full().flex_row().gap(7.0).child(btn_action).child(btn_error))
                    .child(kui_ui::div(ui).w_full().flex_row().child(btn_promise))
            );

        let hint_row = kui_ui::div(ui)
            .w_full().flex_row().flex_wrap().items_center().justify_center().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Press", "按")).text_size(12.0).text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .id_u64(f8_btn)
                    .role(kgpui::Role.Button)
                    .aria_label("F8")
                    .tab_index(0)
                    .h(18.0).px_pad(5.0).rounded(4.0)
                    .bg(if t.pinned_expand { p.hover } else { card_bg })
                    .border_1().border_color(p.line_strong)
                    .flex_row().items_center().justify_center()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, "F8").text_size(11.0).font_mono().text_color(p.ink))
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "or hover stack to fan out · drag to dismiss",
                        "或悬停展开通知栈 · 拖拽滑动关闭",
                    ),
                ).text_size(12.0).text_color(p.muted)
            );

        root = root.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(trigger_card)
                .child(hint_row)
        );
    }

    let n = min(t.count, 3);
    let collapsed_h: f32 = if n == 0 { 72.0 } else { CARD_HEIGHT + (n - 1) * 14.0 + 12.0 };
    let open_h: f32 = if n == 0 { 72.0 } else { n * CARD_HEIGHT + (n - 1) * FAN_GAP + 8.0 };
    let stack_h = max(124.0, collapsed_h + (open_h - collapsed_h) * fan_t);

    var stack_box = kui_ui::div(ui)
        .id_u64(stack_id)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Notifications (F8)", "通知提醒 (F8)"))
        .relative().w(CARD_WIDTH).max_w(CARD_WIDTH).h(stack_h);

    if n == 0 {
        stack_box = stack_box.child(
            kui::pro_empty_state(
                ui,
                kui::ProIcon.Bell,
                kui::tr(ui, "No notifications", "暂无通知提醒"),
                kui::tr(
                    ui,
                    "Action confirmations and background sync updates will stack quietly here.",
                    "操作回执与后台异步进度将在此安静堆叠展示。",
                ),
            )
        );
    } else {
        // Render back-to-front (slot = n-1 down to 0 so slot 0 paints on top)
        var rev: i64 = n - 1;
        while rev >= 0 {
            let slot = rev;
            let entry = t.slots[slot];
            let kind = slot_kind(entry.preset);

            let top_collapsed: f32 = slot * 13.0;
            let top_open: f32 = slot * (CARD_HEIGHT + FAN_GAP);
            let anim_top = top_collapsed + (top_open - top_collapsed) * fan_t;

            let scale_collapsed: f32 = max(0.84, 1.0 - slot * 0.06);
            let anim_scale = scale_collapsed + (1.0 - scale_collapsed) * fan_t;
            let content_op: f32 = if slot == 0 { 1.0 } else { fan_t };

            let inset_x: f32 = max(0.0, (1.0 - anim_scale) * CARD_WIDTH * 0.5);
            let card_h: f32 = CARD_HEIGHT * (0.90 + 0.10 * anim_scale);

            let slot_bg = if p.dark {
                if fanned || slot == 0 { kui_ui::rgb(0x222226) }
                else if slot == 1 { kui_ui::rgb(0x1c1c20) }
                else { kui_ui::rgb(0x17171b) }
            } else {
                if fanned || slot == 0 { kui_ui::rgb(0xffffff) }
                else if slot == 1 { kui_ui::rgb(0xfafafb) }
                else { kui_ui::rgb(0xf3f3f5) }
            };

            let card_eid = kui_ui::eid_index(base, 200 + slot);
            let icon_eid = kui_ui::eid_index(base, 500 + slot * 16 + entry.preset);
            let act_eid = kui_ui::eid_index(base, 300 + slot);
            let close_eid = kui_ui::eid_index(base, 400 + slot);

            var inner = kui_ui::div(ui)
                .w_full().h(card_h).px_pad(12.0).py_pad(11.0)
                .opacity(content_op)
                .flex_row().items_center().gap(9.0)
                .child(status_icon_canvas(ui, icon_eid, kind, spin_secs, p, rm))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(
                            kui_ui::div(ui).w_full().overflow_hidden()
                                .child(kui_ui::text_el(ui, slot_title(ui, entry.preset)).text_size(13.0).line_height(19.0).font_medium().text_color(p.strong).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).w_full().overflow_hidden()
                                .child(kui_ui::text_el(ui, slot_desc(ui, entry.preset)).text_size(12.0).line_height(17.0).text_color(p.text).whitespace_nowrap())
                        )
                );

            let act_lbl = slot_action(ui, entry.preset);
            if act_lbl.len > 0 && content_op > 0.25 {
                inner = inner.child(
                    kui_ui::div(ui)
                        .id_u64(act_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(act_lbl)
                        .tab_index(0)
                        .flex_none().h(26.0).px_pad(9.0).rounded(6.0)
                        .bg(p.subtle).hover_bg(p.hover)
                        .border_1().border_color(p.line_strong)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, act_lbl).text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap())
                );
            }

            if content_op > 0.25 {
                inner = inner.child(
                    kui_ui::div(ui)
                        .id_u64(close_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Dismiss", "关闭"))
                        .tab_index(0)
                        .flex_none().size(24.0).rounded(6.0).hover_bg(p.hover)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                );
            }

            var card = kui_ui::div(ui)
                .id_u64(card_eid)
                .role(kgpui::Role.Status)
                .absolute().top(anim_top).left(inset_x).w(max(160.0, CARD_WIDTH - 2.0 * inset_x)).h(card_h)
                .rounded(10.0).bg(slot_bg).border_1().border_color(card_border)
                .shadow_md().overflow_hidden()
                .child(inner);

            if t.show_hairline && kind != ToastKind.PromisePending && entry.preset >= 4 && slot == 0 {
                card = card.child(
                    kui_ui::div(ui)
                        .absolute().left(0.0).bottom(0.0).w_pct(0.68).h(1.5)
                        .bg(hairline_col)
                );
            }

            stack_box = stack_box.child(card);
            rev -= 1;
        }
    }

    root.child(stack_box)
}

fn encode_toaster(t: const Toaster&) -> i64 {
    var v: i64 = (t.count & 3) | ((t.next_id & 127) << 2) | (if t.pinned_expand { 1 << 9 } else { 0 });
    for i in 0..3 {
        let shift = 10 + i * 11;
        let packed = (t.slots[i].preset & 15) | ((t.slots[i].id & 127) << 4);
        v |= packed << shift;
    }
    v
}

fn decode_toaster(t: Toaster&, v: i64) {
    t.count = clamp(v & 3, 0, 3);
    t.next_id = max(1, (v >> 2) & 127);
    t.pinned_expand = ((v >> 9) & 1) != 0;
    for i in 0..3 {
        let shift = 10 + i * 11;
        let packed = (v >> shift) & 2047;
        t.slots[i] = ToastSlot {
            preset: packed & 15,
            id: (packed >> 4) & 127,
        };
    }
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:toaster");
    var t = new("app-toaster");
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            decode_toaster(t, st.int_val);
        } else {
            st.initialized = true;
            st.int_val = encode_toaster(t);
        }
    }

    let el = t.render(ui);

    {
        let rw .= ui.state_of(sid);
        rw.int_val = encode_toaster(t);
    }

    el
}
