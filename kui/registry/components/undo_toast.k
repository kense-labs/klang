// UndoToast — Deferred batch removal with countdown ring, undo, and explicit host commit acknowledgement.
// Source-to-source pure-K port of KUI registry/src/components/undo_toast.rs & extra_story/inputs.rs.

namespace kui_undo_toast;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import components.avatar;

enum RemovalKind {
    Archive,
    Delete,
}

struct UndoItem {
    key: const u8[:],
    sender: const u8[:],
    title: const u8[:],
    description: const u8[:],
    meta: const u8[:],
    unread: bool = false,
}

fn item(
    key: const u8[:],
    sender: const u8[:],
    title: const u8[:],
    description: const u8[:],
    meta: const u8[:],
    unread: bool = false,
) -> UndoItem {
    UndoItem {
        key: key,
        sender: sender,
        title: title,
        description: description,
        meta: meta,
        unread: unread,
    }
}

struct UndoToast {
    id_str: const u8[:],
    label: const u8[:],
    committed_mask: i64 = 0,
    pending_mask: i64 = 0,
    delete_mask: i64 = 0,
    fail_next: bool = false,
    error_flag: bool = false,
    restored_count: i64 = 0,
    duration_secs: f32 = 6.0,
}

fn new(id: const u8[:] = "undo-toast", label: const u8[:] = "Inbox") -> UndoToast {
    UndoToast {
        id_str: id,
        label: label,
        committed_mask: 0,
        pending_mask: 0,
        delete_mask: 0,
        fail_next: false,
        error_flag: false,
        restored_count: 0,
        duration_secs: 6.0,
    }
}

fn is_depleted(u: const UndoToast&) -> bool {
    u.committed_mask != 0 || u.pending_mask != 0
}

fn refill(u: UndoToast&) {
    u.committed_mask = 0;
    u.pending_mask = 0;
    u.delete_mask = 0;
    u.error_flag = false;
    u.restored_count = 0;
}

fn popcount_low(mask: i64, n: i64) -> i64 {
    var c: i64 = 0;
    for i in 0..n {
        if (mask & (1 << i)) != 0 { c += 1; }
    }
    c
}

fn sender_person(name: const u8[:], idx: i64) -> kui_avatar::Person {
    let slot = idx % 4;
    if slot == 0 {
        return kui_avatar::person_with_art(name, 0x7c53b1, 0xe26094, 0xffc46a);
    }
    if slot == 1 {
        return kui_avatar::person_with_art(name, 0x62b39c, 0x65d1c2, 0xf281ba);
    }
    if slot == 2 {
        return kui_avatar::person_with_art(name, 0xfa9d6b, 0xe8c956, 0xb8d686);
    }
    kui_avatar::person_with_art(name, 0xa6c0c9, 0xd1cbae, 0xa8b8ae)
}

fn render(u: UndoToast&, ui: kui_ui::Ui&, items: const UndoItem[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(u.id_str);
    let notice_id = kui_ui::eid_child(base, "notice");
    let undo_btn_id = kui_ui::eid_child(base, "undo");

    let n = min(items.len, 6);
    var reset_timer = false;
    var restored_now = false;

    for i in 0..n {
        let bit = 1 << i;
        if (u.committed_mask & bit) != 0 || (u.pending_mask & bit) != 0 { continue; }
        let arch_id = kui_ui::eid_index(base, 100 + i);
        let del_id = kui_ui::eid_index(base, 200 + i);
        if ui.was_clicked(arch_id) {
            u.pending_mask |= bit;
            u.delete_mask &= ~bit;
            u.error_flag = false;
            u.restored_count = 0;
            reset_timer = true;
        } else if ui.was_clicked(del_id) {
            u.pending_mask |= bit;
            u.delete_mask |= bit;
            u.error_flag = false;
            u.restored_count = 0;
            reset_timer = true;
        }
    }

    if u.pending_mask != 0 && ui.was_clicked(undo_btn_id) {
        u.restored_count = popcount_low(u.pending_mask, n);
        u.pending_mask = 0;
        u.delete_mask = 0;
        u.error_flag = false;
        restored_now = true;
    }

    let now_s: f32 = kui_ui::now_secs() as f32;
    let notice_hovered = ui.is_hovered(notice_id) || ui.is_hovered(undo_btn_id);

    var remaining: f32 = u.duration_secs;
    var show_t: f32 = 0.0;
    var anim = false;

    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.float_val = u.duration_secs;
            st.float_val2 = now_s;
            st.primary_slide.reset(0.0);
        }
        let dt = clamp(now_s - st.float_val2, 0.0, 0.1);
        st.float_val2 = now_s;

        if reset_timer {
            st.float_val = u.duration_secs;
        }
        if restored_now {
            st.float_val = 1.8;
        }

        if u.pending_mask != 0 {
            if !notice_hovered {
                st.float_val = max(0.0, st.float_val - dt);
                if st.float_val <= 0.0 {
                    // Deferred host commit acknowledgement
                    if u.fail_next {
                        u.fail_next = false;
                        u.pending_mask = 0;
                        u.delete_mask = 0;
                        u.error_flag = true;
                    } else {
                        u.committed_mask |= u.pending_mask;
                        u.pending_mask = 0;
                        u.delete_mask = 0;
                        u.error_flag = false;
                    }
                } else {
                    anim = true;
                }
            }
        } else if u.restored_count > 0 {
            if !restored_now {
                st.float_val = max(0.0, st.float_val - dt);
                if st.float_val <= 0.0 {
                    u.restored_count = 0;
                } else {
                    anim = true;
                }
            } else {
                anim = true;
            }
        }

        remaining = st.float_val;
        let want_notice = u.pending_mask != 0 || u.restored_count > 0 || u.error_flag;
        st.primary_slide.duration(if want_notice { 1.0 } else { 0.0 }, if want_notice { 0.42 } else { 0.18 }, rm);
        let sv, sa = st.primary_slide.value(rm);
        show_t = kui_ui::clamp01(sv);
        if sa { anim = true; }
    }
    if anim && !rm { ui.request_animation_frame(); }

    let archive_lbl = kui::tr(ui, "Archive", "归档");
    let delete_lbl = kui::tr(ui, "Delete", "删除");

    var rows = kui_ui::div(ui)
        .w_full().flex_col()
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .overflow_hidden();

    var any_visible = false;
    var visible_idx: i64 = 0;
    for i in 0..n {
        let bit = 1 << i;
        let hidden = (u.committed_mask & bit) != 0 || (u.pending_mask & bit) != 0;
        let row_id = kui_ui::eid_index(base, 300 + i);
        var amount: f32 = if hidden { 0.0 } else { 1.0 };
        var row_anim = false;
        {
            let rs .= ui.state_of(row_id);
            if !rs.initialized {
                rs.initialized = true;
                rs.primary_slide.reset(amount);
            }
            rs.primary_slide.duration(if hidden { 0.0 } else { 1.0 }, 0.36, rm);
            let rv, ra = rs.primary_slide.value(rm);
            amount = kui_ui::clamp01(rv);
            row_anim = ra;
        }
        if row_anim && !rm { ui.request_animation_frame(); }
        if amount <= 0.01 { continue; }

        any_visible = true;
        let it = items[i];
        let arch_id = kui_ui::eid_index(base, 100 + i);
        let del_id = kui_ui::eid_index(base, 200 + i);
        let row_hovered = ui.is_hovered(row_id) || ui.is_hovered(arch_id) || ui.is_hovered(del_id);

        var title_line = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0);
        if it.sender.len > 0 {
            title_line = title_line.child(
                kui_ui::text_el(ui, it.sender)
                    .text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap()
            );
        }
        var subj = kui_ui::text_el(ui, it.title)
            .text_size(13.0)
            .text_color(if it.sender.len == 0 { p.ink } else { p.secondary })
            .whitespace_nowrap();
        if it.sender.len == 0 || it.unread {
            subj = subj.font_medium();
        }
        title_line = title_line.child(
            kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().child(subj)
        );

        var content = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0).child(title_line);
        if it.description.len > 0 {
            content = content.child(
                kui_ui::div(ui).w_full().overflow_hidden().child(
                    kui_ui::text_el(ui, it.description).text_size(12.0).text_color(p.secondary).whitespace_nowrap()
                )
            );
        }

        let act_op: f32 = if row_hovered { 1.0 } else { 0.42 };
        var right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
        if it.meta.len > 0 && !row_hovered {
            right = right.child(
                kui_ui::text_el(ui, it.meta).text_size(12.0).text_color(p.faint).whitespace_nowrap().mr(4.0)
            );
        }
        right = right
            .child(
                kui_ui::div(ui)
                    .id_u64(arch_id)
                    .role(kgpui::Role.Button)
                    .aria_label(archive_lbl)
                    .tab_index(0)
                    .size(30.0).rounded_full().opacity(act_op)
                    .hover_bg(p.ink.opacity(0.07))
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Archive, 14.0, p.secondary))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(del_id)
                    .role(kgpui::Role.Button)
                    .aria_label(delete_lbl)
                    .tab_index(0)
                    .size(30.0).rounded_full().opacity(act_op)
                    .hover_bg(p.ink.opacity(0.07))
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Trash, 14.0, p.secondary))
            );

        var row_el = kui_ui::div(ui)
            .id_u64(row_id)
            .w_full().h(60.0 * amount).overflow_hidden().opacity(amount)
            .px_pad(12.0).hover_bg(p.tray)
            .flex_row().items_center().gap(12.0);
        if visible_idx > 0 {
            row_el = row_el.border_t_1().border_color(p.line);
        }
        row_el = row_el
            .child(kui_avatar::portrait(ui, sender_person(it.sender, i), 32.0, it.key))
            .child(content)
            .child(right);
        rows = rows.child(row_el);
        visible_idx += 1;
    }

    if !any_visible {
        rows = rows.child(
            kui_ui::div(ui)
                .w_full().min_h(120.0)
                .flex_row().items_center().justify_center().gap(8.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Check, 18.0, p.success))
                .child(kui_ui::text_el(ui, kui::tr(ui, "All caught up", "已全部处理")).text_size(13.5).text_color(p.secondary))
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.List)
        .aria_label(u.label)
        .w_full().flex_col()
        .child(rows);

    if show_t > 0.01 {
        let count = popcount_low(u.pending_mask, n);
        let all_delete = u.pending_mask != 0 && (u.delete_mask & u.pending_mask) == u.pending_mask;
        let secs_ceil = max(1, ceil(remaining) as i64);

        let notice_txt: u8[>..] = if u.error_flag {
            str(kui::tr(ui, "Could not complete the action; items restored.", "操作失败，项目已恢复。"))
        } else if u.restored_count > 0 {
            str(u.restored_count, " ", kui::tr(ui, "restored", "项已恢复"))
        } else if ui.chinese {
            str(count, " 条会话 ", if all_delete { "已删除" } else { "已归档" }, " · ", secs_ceil, "s")
        } else {
            str(
                count,
                if count == 1 { " conversation " } else { " conversations " },
                if all_delete { "deleted" } else { "archived" },
                " · ",
                secs_ceil,
                "s",
            )
        };

        var left = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(12.0);
        if u.restored_count > 0 {
            left = left.child(kui::glyph_icon(ui, kui::Glyph.Check, 16.0, p.success));
        } else if !u.error_flag && u.pending_mask != 0 {
            let ring_frac = kui_ui::clamp01(remaining / max(0.1, u.duration_secs));
            left = left.child(kui::glyph_countdown_ring(ui, 24.0, ring_frac, p.line, p.bright));
        }
        left = left.child(kui_ui::text_el(ui, notice_txt).text_size(13.0).text_color(p.ink));

        var toast = kui_ui::div(ui)
            .id_u64(notice_id)
            .role(kgpui::Role.Status)
            .mt(12.0).w_full().max_w(372.0).min_h(54.0)
            .py_pad(8.0).pl(12.0).pr(8.0)
            .rounded(r).border_1().border_color(p.line).bg(p.panel).shadow_lg()
            .opacity(show_t)
            .flex_row().items_center().justify_between().gap(12.0)
            .child(left);

        if !u.error_flag && u.pending_mask != 0 {
            let undo_lbl = kui::tr(ui, "Undo", "撤销");
            toast = toast.child(
                kui_ui::div(ui)
                    .id_u64(undo_btn_id)
                    .role(kgpui::Role.Button)
                    .aria_label(undo_lbl)
                    .tab_index(0)
                    .flex_none().h(36.0).pl(14.0).pr(12.0).rounded(r)
                    .bg(p.tray).hover_bg(p.tray.blend(p.ink.opacity(0.09)))
                    .flex_row().items_center().gap(8.0)
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, undo_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "⌘Z").text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
        }
        root = root.child(toast);
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:undo-toast");
    let refill_id = kui_ui::eid_child(sid, "refill");
    let fail_id = kui_ui::eid_child(sid, "fail-next");

    var u = new("undo-toast", kui::tr(ui, "Inbox", "收件箱"));
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            let v = st.int_val;
            u.committed_mask = v & 63;
            u.pending_mask = (v >> 6) & 63;
            u.delete_mask = (v >> 12) & 63;
            u.fail_next = ((v >> 18) & 1) != 0;
            u.error_flag = ((v >> 19) & 1) != 0;
            u.restored_count = (v >> 20) & 15;
        } else {
            st.initialized = true;
            st.int_val = 0;
        }
    }

    if u.is_depleted() && ui.was_clicked(refill_id) {
        u.refill();
    }
    if ui.was_clicked(fail_id) {
        u.fail_next = !u.fail_next;
    }

    let items: UndoItem[6] = [
        item(
            "one",
            "Emma Collins",
            kui::tr(ui, "Design systems deep dive", "设计系统深入探讨"),
            kui::tr(ui, "Shared the slides and recording from Thursday.", "已分享周四的演示文稿与录像。"),
            "2m",
            true,
        ),
        item(
            "two",
            "Marcus Johnson",
            kui::tr(ui, "Q4 roadmap sign-off", "Q4 路线图确认"),
            kui::tr(ui, "Added the timeline for mobile offline sync.", "补充了移动端离线同步的时间表。"),
            "18m",
            true,
        ),
        item(
            "three",
            "Sofia Rossi",
            kui::tr(ui, "Checkout button stalls on Safari", "Safari 结账按钮卡顿"),
            kui::tr(ui, "Reproduced on iOS 17.4, patch is in review.", "已在 iOS 17.4 复现，补丁正在审核。"),
            "1h",
            false,
        ),
        item(
            "four",
            "Daniel Kim",
            kui::tr(ui, "Updated invoice for October", "十月更新账单"),
            kui::tr(ui, "Attached the PDF with the new VAT number.", "已附上包含新税号的 PDF。"),
            "Yesterday",
            false,
        ),
        item(
            "five",
            "Olivia Bennett",
            kui::tr(ui, "Agreement signed", "协议已签署"),
            kui::tr(ui, "Both copies are ready in the project folder.", "两份文件都已放在项目文件夹。"),
            kui::tr(ui, "Sun", "周日"),
            false,
        ),
        item(
            "six",
            "Nathan Cole",
            kui::tr(ui, "Access to the design workspace", "设计工作区权限"),
            kui::tr(ui, "Your read access is ready for the next review.", "下次评审需要的读取权限已开通。"),
            kui::tr(ui, "Sat", "周六"),
            false,
        ),
    ];

    let list_el = u.render(ui, items);
    let depleted = u.is_depleted();

    {
        let rw .= ui.state_of(sid);
        rw.int_val = (u.committed_mask & 63)
            | ((u.pending_mask & 63) << 6)
            | ((u.delete_mask & 63) << 12)
            | (if u.fail_next { 1 << 18 } else { 0 })
            | (if u.error_flag { 1 << 19 } else { 0 })
            | ((u.restored_count & 15) << 20);
    }

    var header = kui_ui::div(ui)
        .w_full().px_pad(10.0)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Inbox", "收件箱")).text_size(15.0).font_medium().text_color(p.ink));

    if depleted {
        let refill_lbl = kui::tr(ui, "Refill inbox", "重置收件箱");
        header = header.child(
            kui_ui::div(ui)
                .id_u64(refill_id)
                .role(kgpui::Role.Button)
                .aria_label(refill_lbl)
                .tab_index(0)
                .flex_none().h(30.0).px_pad(8.0).rounded(r).hover_bg(p.hover)
                .flex_row().items_center().gap(5.0)
                .cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, refill_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    let fail_lbl: const u8[:] = if u.fail_next {
        kui::tr(ui, "Next commit will fail", "下次提交将失败")
    } else {
        kui::tr(ui, "Simulate a failed commit", "模拟一次提交失败")
    };

    let footer = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Archive a few in a row, then undo with the button or ⌘Z",
                    "连续归档几条，然后点击撤销或按 ⌘Z",
                ),
            ).text_size(12.0).text_color(p.faint)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(fail_id)
                .role(kgpui::Role.Button)
                .aria_label(fail_lbl)
                .tab_index(0)
                .cursor_pointer().px_pad(6.0).py_pad(2.0).rounded(4.0).hover_bg(p.hover)
                .child(kui_ui::text_el(ui, fail_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .w_full().max_w(720.0).p(16.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex_col().gap(10.0)
        .child(header)
        .child(list_el)
        .child(footer)
}
