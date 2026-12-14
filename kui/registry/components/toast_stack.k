// ToastStack — Host-controlled notification stack with collapsed depth tucking, hover fan-out, and release desk demo.
// Source-to-source pure-K port of KUI registry/src/components/toast_stack.rs & extra_story/media.rs.

namespace kui_toast_stack;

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

struct ToastId {
    value: u64,
}

struct StackEntry {
    id: u64,
    kind: i64, // 0=release, 1=upload, 2=invite
    seq: i64,  // release minor version when kind==0
}

struct ToastStack {
    id_str: const u8[:],
    label: const u8[:],
    count: i64 = 1,
    entries: StackEntry[3],
    next_id: u64 = 2,
    release_seq: i64 = 1,
    pinned_open: bool = false,
}

fn new(id: const u8[:] = "toast-stack", label: const u8[:] = "Notifications") -> ToastStack {
    ToastStack {
        id_str: id,
        label: label,
        count: 1,
        entries: [
            StackEntry { id: 1, kind: 0, seq: 0 },
            StackEntry { id: 0, kind: 0, seq: 0 },
            StackEntry { id: 0, kind: 0, seq: 0 },
        ],
        next_id: 2,
        release_seq: 1,
        pinned_open: false,
    }
}

fn stack_span(count: i64, expanded: f32) -> f32 {
    if count <= 0 { return 0.0; }
    let n: f32 = count;
    let collapsed = 76.0 + 14.0 * (n - 1.0);
    let open = 76.0 * n + 12.0 * (n - 1.0);
    collapsed + (open - collapsed) * expanded
}

fn push_entry(st: ToastStack&, kind: i64, seq: i64) {
    let nid = st.next_id;
    st.next_id += 1;
    let entry = StackEntry { id: nid, kind: kind, seq: seq };
    if st.count < 3 {
        st.entries[st.count] = entry;
        st.count += 1;
    } else {
        st.entries[0] = st.entries[1];
        st.entries[1] = st.entries[2];
        st.entries[2] = entry;
    }
}

fn remove_at(st: ToastStack&, idx: i64) {
    if idx < 0 || idx >= st.count { return; }
    var j = idx;
    while j + 1 < st.count {
        st.entries[j] = st.entries[j + 1];
        j += 1;
    }
    st.count -= 1;
}

fn entry_message(ui: kui_ui::Ui&, e: StackEntry) -> u8[>..] {
    if e.kind == 0 {
        if ui.chinese {
            return str("版本 v2.4.", e.seq, " 已发布至生产环境");
        }
        return str("Release v2.4.", e.seq, " published to production");
    }
    if e.kind == 1 {
        return str(kui::tr(ui, "14 brand assets uploaded to CDN", "14 个品牌素材已上传至 CDN"));
    }
    str(kui::tr(ui, "Invitation sent to Maya Chen", "已向 Maya Chen 发送工作区邀请"))
}

fn entry_action(ui: kui_ui::Ui&, e: StackEntry) -> const u8[:] {
    if e.kind == 0 { return kui::tr(ui, "View", "查看"); }
    if e.kind == 1 { return kui::tr(ui, "Open", "打开"); }
    kui::tr(ui, "Undo", "撤销")
}

fn render_stack(st: ToastStack&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(st.id_str);
    let stack_id = kui_ui::eid_child(base, "stack");

    // Check clicks on per-depth action/dismiss buttons (from top depth=0..count)
    var to_remove: i64 = -1;
    for depth in 0..st.count {
        let act_id = kui_ui::eid_index(base, 100 + depth);
        let close_id = kui_ui::eid_index(base, 200 + depth);
        if ui.was_clicked(act_id) || ui.was_clicked(close_id) {
            to_remove = st.count - 1 - depth;
        }
    }
    if to_remove >= 0 {
        st.remove_at(to_remove);
    }

    var hovered = ui.is_hovered(stack_id);
    for depth in 0..st.count {
        if ui.is_hovered(kui_ui::eid_index(base, 50 + depth))
            || ui.is_hovered(kui_ui::eid_index(base, 100 + depth))
            || ui.is_hovered(kui_ui::eid_index(base, 200 + depth))
        {
            hovered = true;
        }
    }
    let is_open = st.pinned_open || hovered;

    var expanded: f32 = if is_open { 1.0 } else { 0.0 };
    var anim = false;
    {
        let rs .= ui.state_of(stack_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(expanded);
        }
        rs.primary_slide.duration(if is_open { 1.0 } else { 0.0 }, 0.42, rm);
        let ev, ea = rs.primary_slide.value(rm);
        expanded = kui_ui::clamp01(ev);
        anim = ea;
    }
    if anim && !rm { ui.request_animation_frame(); }

    let n = min(st.count, 3);
    let height = stack_span(n, expanded);

    var stack = kui_ui::div(ui)
        .id_u64(stack_id)
        .role(kgpui::Role.Region)
        .aria_label(st.label)
        .relative().w(360.0).max_w(360.0).h(max(76.0, height));

    // Render back-to-front (depth = n-1 down to 0)
    var rev: i64 = n - 1;
    while rev >= 0 {
        let depth = rev;
        let entry = st.entries[st.count - 1 - depth];
        let front = depth == 0 || expanded > 0.5;
        let tuck: f32 = 1.0 - expanded;
        let scale: f32 = 1.0 - 0.05 * depth * tuck;
        let bottom_px: f32 = depth * (14.0 * tuck + (76.0 + 12.0) * expanded);
        let inset_px: f32 = (1.0 - scale) * 0.5 * 360.0;
        let card_id = kui_ui::eid_index(base, 50 + depth);
        let act_id = kui_ui::eid_index(base, 100 + depth);
        let close_id = kui_ui::eid_index(base, 200 + depth);

        let content_op: f32 = if depth == 0 { 1.0 } else { kui_ui::clamp01((expanded - 0.30) / 0.50) };

        var card = kui_ui::div(ui)
            .id_u64(card_id)
            .role(kgpui::Role.Status)
            .absolute().bottom(bottom_px).left(inset_px).right(inset_px)
            .min_h(76.0).pt(12.0).pr(12.0).pb(12.0).pl(16.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line)
            .flex_row().items_center().gap(10.0);

        if front {
            card = card.shadow_lg();
        } else {
            card = card.shadow_sm();
        }

        if content_op > 0.02 {
            let msg = entry_message(ui, entry);
            let act_lbl = entry_action(ui, entry);
            let dismiss_lbl = kui::tr(ui, "Dismiss", "关闭");
            card = card
                .child(
                    kui_ui::div(ui)
                        .size(28.0).flex_none().rounded_full()
                        .bg(p.success.opacity(0.12 * content_op))
                        .flex_row().items_center().justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.success.opacity(content_op)))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(kui_ui::text_el(ui, msg).text_size(13.5).font_medium().text_color(p.ink.opacity(content_op)))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(act_id)
                        .role(kgpui::Role.Button)
                        .aria_label(act_lbl)
                        .tab_index(0)
                        .flex_none().h(28.0).px_pad(10.0).rounded(r)
                        .bg(p.panel).hover_bg(p.hover)
                        .border_1().border_color(p.line.opacity(content_op))
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, act_lbl).text_size(12.0).font_medium().text_color(p.ink.opacity(content_op)).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(close_id)
                        .role(kgpui::Role.Button)
                        .aria_label(dismiss_lbl)
                        .tab_index(0)
                        .flex_none().size(28.0).rounded(8.0).hover_bg(p.tray)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary.opacity(content_op)))
                );
        }

        stack = stack.child(card);
        rev -= 1;
    }

    stack
}

// Pack 3 entries + count + seq cleanly into RetainedState int_val (fits easily in i64!).
fn encode_state(st: const ToastStack&) -> i64 {
    var v: i64 = (st.count & 3) | ((st.release_seq & 255) << 2);
    for i in 0..3 {
        let shift = 10 + i * 10;
        let packed = (st.entries[i].kind & 3) | ((st.entries[i].seq & 255) << 2);
        v |= packed << shift;
    }
    v
}

fn decode_state(st: ToastStack&, v: i64) {
    st.count = clamp(v & 3, 0, 3);
    st.release_seq = (v >> 2) & 255;
    for i in 0..3 {
        let shift = 10 + i * 10;
        let packed = (v >> shift) & 1023;
        st.entries[i] = StackEntry {
            id: (i + 1) as u64,
            kind: packed & 3,
            seq: (packed >> 2) & 255,
        };
    }
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:toast-stack");
    let pub_id = kui_ui::eid_child(sid, "publish");
    let up_id = kui_ui::eid_child(sid, "upload");
    let inv_id = kui_ui::eid_child(sid, "invite");
    let clr_id = kui_ui::eid_child(sid, "dismiss-all");

    var st = new("toast-stack", kui::tr(ui, "Notifications", "通知"));
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            decode_state(st, rs.int_val);
        } else {
            rs.initialized = true;
            rs.int_val = encode_state(st);
        }
    }

    if ui.was_clicked(pub_id) {
        st.release_seq = (st.release_seq + 1) & 255;
        st.push_entry(0, st.release_seq);
    } else if ui.was_clicked(up_id) {
        st.push_entry(1, 0);
    } else if ui.was_clicked(inv_id) {
        st.push_entry(2, 0);
    } else if ui.was_clicked(clr_id) {
        st.count = 0;
    }

    let stack_el = st.render_stack(ui);

    {
        let rw .= ui.state_of(sid);
        rw.int_val = encode_state(st);
    }

    let badge_txt: u8[>..] = if ui.chinese {
        str(st.count, " 条活动通知")
    } else {
        str(st.count, " active")
    };

    let pub_lbl = kui::tr(ui, "Publish release", "发布版本");
    let up_lbl = kui::tr(ui, "Upload assets", "上传素材");
    let inv_lbl = kui::tr(ui, "Invite teammate", "邀请成员");
    let clr_lbl = kui::tr(ui, "Dismiss all", "全部关闭");

    let desk_card = kui_ui::div(ui)
        .w_full().max_w(468.0).p(18.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex_col().gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Release desk", "发布工作台")).text_size(15.0).font_semibold().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Hover the stack below to expand and pause timers.", "悬停下方通知堆叠以展开并暂停自动关闭。")).text_size(12.5).text_color(p.secondary))
                )
                .child(
                    kui_ui::div(ui).flex_none().px_pad(8.0).py_pad(2.0).rounded_full().bg(p.stage)
                        .child(kui_ui::text_el(ui, badge_txt).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full().flex_row().flex_wrap().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(pub_id).role(kgpui::Role.Button).aria_label(pub_lbl).tab_index(0)
                        .h(32.0).px_pad(12.0).rounded(r)
                        .bg(p.bright).hover_bg(kui::primary_hover(p, 0.12))
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, pub_lbl).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(up_id).role(kgpui::Role.Button).aria_label(up_lbl).tab_index(0)
                        .h(32.0).px_pad(11.0).rounded(r)
                        .bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, up_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(inv_id).role(kgpui::Role.Button).aria_label(inv_lbl).tab_index(0)
                        .h(32.0).px_pad(11.0).rounded(r)
                        .bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, inv_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(clr_id).role(kgpui::Role.Button).aria_label(clr_lbl).tab_index(0)
                        .h(32.0).px_pad(10.0).rounded(r).hover_bg(p.hover)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, clr_lbl).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
                )
        );

    kui_ui::div(ui)
        .w_full().max_w(480.0)
        .flex_col().items_center().gap(22.0)
        .child(desk_card)
        .child(
            kui_ui::div(ui)
                .w_full().min_h(108.0)
                .flex_row().items_end().justify_center()
                .child(stack_el)
        )
}
