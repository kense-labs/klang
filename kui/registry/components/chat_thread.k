// Read a conversation and append a new message in sequence.
// Direct pure-K port of upstream KUI `registry/src/components/chat_thread.rs`
// and `apps/story/src/family_story/operations.rs` ("chat-thread").

namespace kui_chat_thread;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.editor;

struct Message {
    author: u8[..48],
    time: u8[..32],
    text: u8[..256],
    own: bool,
    attachment: u8[..96],
    reactions: i64,
}

fn msg(author: const u8[:], time: const u8[:], text: const u8[:], own: bool, attachment: const u8[:], reactions: i64) -> Message {
    var a: u8[..48] = [];
    a.append(author);
    var tm: u8[..32] = [];
    tm.append(time);
    var tx: u8[..256] = [];
    tx.append(text);
    var at: u8[..96] = [];
    at.append(attachment);
    return Message { author: a, time: tm, text: tx, own: own, attachment: at, reactions: reactions };
}

fn is_blank(raw: const u8[:]) -> bool {
    for b in raw {
        if b != 32 && b != 9 && b != 10 && b != 13 { return false; }
    }
    return true;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();

    let root_eid = kui_ui::eid_hash("chat-thread");
    let pres_eid = kui_ui::eid_child(root_eid, "presence");
    let attach_eid = kui_ui::eid_child(root_eid, "attach");
    let send_eid = kui_ui::eid_child(root_eid, "send");
    let comp_id = "chat-thread-composer";
    let comp_eid = kui_ui::eid_hash(comp_id);
    let like_base = kui_ui::eid_child(root_eid, "like");
    let file_base = kui_ui::eid_child(root_eid, "file");
    let extra_msg_base = kui_ui::eid_child(root_eid, "extra-msg");

    // State in root_eid:
    // bool_val = online (true initially)
    // int_val = bitmask of toggled reactions (bits 0..15) | (extra_count << 16)
    // float_val = last downloaded attachment index (-1 none)
    var online = true;
    var react_mask: i64 = 0;
    var extra_count: i64 = 0;
    var dl_idx: i64 = -1;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
            st.int_val = 0;
            st.float_val = -1.0;
        }
        online = st.bool_val;
        react_mask = st.int_val & 0xffff;
        extra_count = (st.int_val >> 16) & 0xff;
        dl_idx = if st.float_val < -0.5 { -1 } else { (st.float_val + 0.5) as i64 };
    }

    if ui.was_clicked(pres_eid) {
        online = !online;
    }

    // Composer editor
    let draft_cur = ui.read_text_state(comp_eid, "");
    var ed = kui::editor_new(comp_id, kui::InputMode.Single, kui::tr(ui, "Write a message…", "输入消息…"));
    kui::set_text(ed, draft_cur);
    let ed_el, ed_ev = kui::render_editor(ed, ui);
    let ed_txt = kui::text_value(ed);
    let submitted = match ed_ev { Submitted => true, _ => false };

    if online && (ui.was_clicked(send_eid) || submitted) && !is_blank(ed_txt) && extra_count < 8 {
        let slot_eid = kui_ui::eid_index(extra_msg_base, extra_count);
        ui.write_text_state(slot_eid, ed_txt);
        {
            let ms .= ui.state_of(slot_eid);
            ms.bool_val = false; // not attachment
        }
        extra_count = extra_count + 1;
        ui.write_text_state(comp_eid, "");
    } else {
        ui.write_text_state(comp_eid, ed_txt);
    }

    if online && ui.was_clicked(attach_eid) && extra_count < 8 {
        let slot_eid = kui_ui::eid_index(extra_msg_base, extra_count);
        ui.write_text_state(slot_eid, kui::tr(ui, "Attached the sample export.", "已添加样例导出。"));
        {
            let ms .= ui.state_of(slot_eid);
            ms.bool_val = true; // has revenue-sample.csv attachment
        }
        extra_count = extra_count + 1;
    }

    // Build message list (3 upstream messages + user-sent/attached messages)
    var msgs: Message[..16] = [];
    msgs.push(msg(
        "Maya",
        "16:12",
        kui::tr(ui, "Yesterday’s export stopped at 10,000 rows. Is that expected?", "昨天的导出在一万行时停止了，这是预期的吗？"),
        false,
        "",
        0,
    ));
    msgs.push(msg(
        kui::tr(ui, "You", "你"),
        "16:20",
        kui::tr(ui, "I’ll check the export job with our backend team.", "我来和后端一起检查导出任务。"),
        true,
        "",
        0,
    ));
    msgs.push(msg(
        "Daniel",
        "09:18",
        kui::tr(ui, "Fixed. The export now streams every row.", "已修复，现在会流式导出所有记录。"),
        false,
        "export-check.csv",
        2,
    ));

    for ei in 0..extra_count {
        let slot_eid = kui_ui::eid_index(extra_msg_base, ei);
        let body = ui.read_text_state(slot_eid, "");
        var has_att = false;
        {
            let ms .= ui.state_of(slot_eid);
            has_att = ms.bool_val;
        }
        msgs.push(msg(
            kui::tr(ui, "You", "你"),
            kui::tr(ui, "Now", "刚刚"),
            body,
            true,
            if has_att { "revenue-sample.csv" } else { "" },
            0,
        ));
    }

    // Process reaction and download clicks
    for i in 0..msgs.len {
        let bit: i64 = 1 << i;
        if ui.was_clicked(kui_ui::eid_index(like_base, i)) {
            react_mask = react_mask ^ bit;
        }
        if msgs[i].attachment.len > 0 && ui.was_clicked(kui_ui::eid_index(file_base, i)) {
            dl_idx = i;
        }
    }

    {
        let st .= ui.state_of(root_eid);
        st.bool_val = online;
        st.int_val = (react_mask & 0xffff) | ((extra_count & 0xff) << 16);
        st.float_val = dl_idx;
    }

    // Build message log
    var log_el = kui_ui::div(ui)
        .w_full()
        .max_h(300.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(12.0);

    for i in 0..msgs.len {
        let m = msgs[i];
        let same_author = i > 0 && msgs[i - 1].author == m.author;
        let reacted = ((react_mask >> i) & 1) != 0;
        let r_cnt = m.reactions + (if reacted { 1 } else { 0 });

        var bubble_col = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(4.0);
        if m.own {
            bubble_col = bubble_col.items_end();
        } else {
            bubble_col = bubble_col.items_start();
        }

        if !same_author {
            bubble_col = bubble_col.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, m.author).text_size(13.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, m.time).text_size(12.0).text_color(p.secondary))
            );
        }

        bubble_col = bubble_col.child(
            kui_ui::div(ui)
                .max_w(420.0)
                .py_pad(7.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .bg(if m.own { p.bright } else { p.stage })
                .child(
                    kui_ui::text_el(ui, m.text)
                        .text_size(13.5)
                        .text_color(if m.own { p.inverse } else { p.ink })
                )
        );

        if m.attachment.len > 0 {
            let feid = kui_ui::eid_index(file_base, i);
            bubble_col = bubble_col.child(
                kui_ui::div(ui)
                    .id_u64(feid)
                    .flex_none()
                    .h(30.0)
                    .px_pad(10.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(feid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.Download, 13.0, p.secondary))
                    .child(kui_ui::text_el(ui, m.attachment).text_size(12.5).text_color(p.ink).whitespace_nowrap())
            );
        }

        let leid = kui_ui::eid_index(like_base, i);
        var cnt_s: u8[>..] = [];
        format(cnt_s, r_cnt);
        bubble_col = bubble_col.child(
            kui_ui::div(ui)
                .id_u64(leid)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(r_surf)
                .bg(if ui.is_hovered(leid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Heart, 13.0, if reacted { p.danger } else { p.secondary }))
                .child(kui_ui::text_el(ui, cnt_s).text_size(12.0).text_color(if reacted { p.ink } else { p.secondary }))
        );

        log_el = log_el.child(bubble_col);
    }

    let pres_lbl = if online { kui::tr(ui, "Go offline", "离线") } else { kui::tr(ui, "Go online", "上线") };
    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "CSV export limit", "CSV 导出上限"))
                        .text_size(15.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, "Maya, Daniel")
                        .text_size(12.5)
                        .text_color(p.secondary)
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(pres_eid)
                .flex_none()
                .h(32.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(pres_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, pres_lbl)
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );

    let composer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .opacity(if online { 1.0 } else { 0.5 })
        .child(
            kui_ui::div(ui)
                .id_u64(attach_eid)
                .flex_none()
                .size(34.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if online && ui.is_hovered(attach_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Plus, 15.0, p.ink))
        )
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
        .child(
            kui_ui::div(ui)
                .id_u64(send_eid)
                .flex_none()
                .size(34.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if online && ui.is_hovered(send_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Send, 15.0, p.ink))
        );

    var panel = kui_ui::div(ui)
        .id_u64(root_eid)
        .w_full()
        .max_w(522.0)
        .p(16.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
        .child(log_el)
        .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
        .child(composer);

    if dl_idx >= 0 && dl_idx < msgs.len && msgs[dl_idx].attachment.len > 0 {
        var note_s: u8[>..] = [];
        format(note_s, kui::tr(ui, "Downloaded", "已下载"), " ", msgs[dl_idx].attachment);
        panel = panel.child(
            kui_ui::text_el(ui, note_s)
                .text_size(12.0)
                .text_color(p.secondary)
        );
    }

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(panel);
}
