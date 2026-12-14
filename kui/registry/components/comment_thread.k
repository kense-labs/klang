// Read, reply to and resolve a discussion in context.
// Direct pure-K port of upstream KUI `registry/src/components/comment_thread.rs`
// and `apps/story/src/family_story/operations.rs` ("comment-thread").

namespace kui_comment_thread;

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

struct Comment {
    key: i64,
    parent: i64, // 0 = top-level
    author: u8[..48],
    text: u8[..256],
    age: u8[..24],
    likes: i64,
    mine: bool,
}

fn make_comment(key: i64, parent: i64, author: const u8[:], text: const u8[:], age: const u8[:], likes: i64, mine: bool) -> Comment {
    var a: u8[..48] = [];
    a.append(author);
    var t: u8[..256] = [];
    t.append(text);
    var ag: u8[..24] = [];
    ag.append(age);
    return Comment { key: key, parent: parent, author: a, text: t, age: ag, likes: likes, mine: mine };
}

fn is_blank(raw: const u8[:]) -> bool {
    for b in raw {
        if b != 32 && b != 9 && b != 10 && b != 13 { return false; }
    }
    return true;
}

fn avatar_pill(ui: kui_ui::Ui&, author: const u8[:], idx: i64, p: kui::Paint) -> kui_ui::El {
    let hues: u32[5] = [0x6572e4, 0x5da37f, 0xeb992e, 0xd96b8a, 0x4b93d6];
    let col = kui_ui::rgb(hues[idx % 5]);
    var init_s: u8[..4] = [];
    if author.len > 0 { init_s.push(author[0]); }
    return kui_ui::div(ui)
        .flex_none()
        .size(22.0)
        .rounded_full()
        .bg(col.opacity(0.18))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, init_s).text_size(11.0).font_semibold().text_color(col));
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();

    let root_eid = kui_ui::eid_hash("comment-thread");
    let aux_eid = kui_ui::eid_child(root_eid, "aux");
    let resolve_eid = kui_ui::eid_child(root_eid, "resolve");
    let cancel_eid = kui_ui::eid_child(root_eid, "cancel");
    let send_eid = kui_ui::eid_child(root_eid, "send");
    let draft_id = "comment-thread-draft";
    let draft_eid = kui_ui::eid_hash(draft_id);

    let like_base = kui_ui::eid_child(root_eid, "like");
    let reply_base = kui_ui::eid_child(root_eid, "reply");
    let tog_rep_base = kui_ui::eid_child(root_eid, "replies");
    let edit_base = kui_ui::eid_child(root_eid, "edit");
    let del_base = kui_ui::eid_child(root_eid, "delete");
    let slot_base = kui_ui::eid_child(root_eid, "slot");

    // State:
    // root_eid: bool_val = resolved, int_val = reply_key (0 none), float_val = editing_key (0 none), float_val2 = extra_count
    // aux_eid: int_val = hidden_parent_mask (bits 0..15) | (deleted_mask << 16)
    var resolved = false;
    var reply_key: i64 = 0;
    var editing_key: i64 = 0;
    var extra_count: i64 = 0;
    var hidden_mask: i64 = 0;
    var deleted_mask: i64 = 0;

    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = false;
            st.int_val = 0;
            st.float_val = 0.0;
            st.float_val2 = 0.0;
        }
        resolved = st.bool_val;
        reply_key = st.int_val;
        editing_key = (st.float_val + 0.5) as i64;
        extra_count = (st.float_val2 + 0.5) as i64;
    }
    {
        let ax .= ui.state_of(aux_eid);
        if !ax.initialized {
            ax.initialized = true;
            ax.int_val = 0;
        }
        hidden_mask = ax.int_val & 0xffff;
        deleted_mask = (ax.int_val >> 16) & 0xffff;
    }

    if ui.was_clicked(resolve_eid) {
        resolved = !resolved;
    }
    if ui.was_clicked(cancel_eid) {
        reply_key = 0;
        editing_key = 0;
        ui.write_text_state(draft_eid, "");
    }

    // Build full comments list (4 base + up to 8 user-posted)
    var comments: Comment[..12] = [];
    let base_keys: i64[4] = [1, 2, 3, 4];
    let base_parents: i64[4] = [0, 1, 1, 0];
    let base_authors: const u8[:][4] = ["Jasmine", "Emma", "Marcus", "Daniel"];
    let base_en: const u8[:][4] = [
        "Can the headline fit on one line on mobile?",
        "Yes. The shorter version is in the draft.",
        "That reads better at small sizes.",
        "I’ll update the social image after approval.",
    ];
    let base_zh: const u8[:][4] = [
        "标题能在移动端放进一行吗？",
        "可以，草稿里已有较短的版本。",
        "这个在小尺寸下更易读。",
        "批准后我会更新分享图片。",
    ];
    let base_mine: bool[4] = [false, true, false, false];
    let base_likes: i64[4] = [2, 0, 0, 0];

    for bi in 0..4 {
        let k = base_keys[bi];
        let par = base_parents[bi];
        let is_del = ((deleted_mask >> k) & 1) != 0 || (par > 0 && ((deleted_mask >> par) & 1) != 0);
        if is_del { continue; }
        let se = kui_ui::eid_index(slot_base, k);
        var extra_likes: i64 = 0;
        var has_edited = false;
        {
            let ss .= ui.state_of(se);
            extra_likes = ss.int_val;
            has_edited = ss.bool_val;
        }
        let default_txt = kui::tr(ui, base_en[bi], base_zh[bi]);
        let txt_val = if has_edited { ui.read_text_state(se, default_txt) } else {
            var tmp: u8[..256] = [];
            tmp.append(default_txt);
            tmp
        };
        comments.push(make_comment(k, par, base_authors[bi], txt_val, "1h", base_likes[bi] + extra_likes, base_mine[bi]));
    }

    for ei in 0..extra_count {
        let k = 5 + ei;
        let se = kui_ui::eid_index(slot_base, k);
        var par: i64 = 0;
        var extra_likes: i64 = 0;
        {
            let ss .= ui.state_of(se);
            par = (ss.float_val + 0.5) as i64;
            extra_likes = ss.int_val;
        }
        let is_del = ((deleted_mask >> k) & 1) != 0 || (par > 0 && ((deleted_mask >> par) & 1) != 0);
        if is_del { continue; }
        let body = ui.read_text_state(se, "");
        comments.push(make_comment(k, par, "Emma", body, kui::tr(ui, "Now", "刚刚"), extra_likes, true));
    }

    // Handle per-comment clicks (like, reply, toggle replies, edit, delete)
    for i in 0..comments.len {
        let k = comments[i].key;
        if ui.was_clicked(kui_ui::eid_index(like_base, k)) {
            let se = kui_ui::eid_index(slot_base, k);
            {
                let ss .= ui.state_of(se);
                ss.int_val = ss.int_val + 1;
            }
            comments[i].likes = comments[i].likes + 1;
        }
        if !resolved && ui.was_clicked(kui_ui::eid_index(reply_base, k)) {
            editing_key = 0;
            reply_key = k;
        }
        if ui.was_clicked(kui_ui::eid_index(tog_rep_base, k)) {
            hidden_mask = hidden_mask ^ (1 << k);
        }
        if comments[i].mine && !resolved && ui.was_clicked(kui_ui::eid_index(edit_base, k)) {
            editing_key = k;
            reply_key = 0;
            ui.write_text_state(draft_eid, comments[i].text);
        }
        if comments[i].mine && !resolved && ui.was_clicked(kui_ui::eid_index(del_base, k)) {
            deleted_mask = deleted_mask | (1 << k);
            if editing_key == k { editing_key = 0; }
            if reply_key == k { reply_key = 0; }
        }
    }

    // Render composer editor if not resolved
    let draft_cur = ui.read_text_state(draft_eid, "");
    var ed = kui::editor_new(draft_id, kui::InputMode.Single, kui::tr(ui, "Write a comment…", "写一条评论…"));
    kui::set_text(ed, draft_cur);
    let ed_el, ed_ev = kui::render_editor(ed, ui);
    let ed_txt = kui::text_value(ed);
    let submitted = match ed_ev { Submitted => true, _ => false };

    if !resolved && (ui.was_clicked(send_eid) || submitted) && !is_blank(ed_txt) {
        if editing_key > 0 {
            let se = kui_ui::eid_index(slot_base, editing_key);
            ui.write_text_state(se, ed_txt);
            {
                let ss .= ui.state_of(se);
                ss.bool_val = true;
            }
            editing_key = 0;
            ui.write_text_state(draft_eid, "");
        } else if extra_count < 8 {
            let new_k = 5 + extra_count;
            let se = kui_ui::eid_index(slot_base, new_k);
            ui.write_text_state(se, ed_txt);
            {
                let ss .= ui.state_of(se);
                ss.float_val = reply_key;
                ss.int_val = 0;
            }
            extra_count = extra_count + 1;
            reply_key = 0;
            ui.write_text_state(draft_eid, "");
        }
    } else {
        ui.write_text_state(draft_eid, ed_txt);
    }

    {
        let st .= ui.state_of(root_eid);
        st.bool_val = resolved;
        st.int_val = reply_key;
        st.float_val = editing_key;
        st.float_val2 = extra_count;
    }
    {
        let ax .= ui.state_of(aux_eid);
        ax.int_val = (hidden_mask & 0xffff) | ((deleted_mask & 0xffff) << 16);
    }

    // Build thread list
    var list_el = kui_ui::div(ui)
        .w_full()
        .max_h(360.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(10.0);

    for i in 0..comments.len {
        let c = comments[i];
        let k = c.key;
        if ((deleted_mask >> k) & 1) != 0 { continue; }
        if c.parent > 0 && ((hidden_mask >> c.parent) & 1) != 0 { continue; }

        var has_replies = false;
        for j in 0..comments.len {
            if comments[j].parent == k { has_replies = true; }
        }
        let replies_hidden = ((hidden_mask >> k) & 1) != 0;

        let leid = kui_ui::eid_index(like_base, k);
        let reid = kui_ui::eid_index(reply_base, k);
        let teid = kui_ui::eid_index(tog_rep_base, k);
        let eeid = kui_ui::eid_index(edit_base, k);
        let deid = kui_ui::eid_index(del_base, k);

        var like_txt: u8[>..] = [];
        format(like_txt, "♡ ", c.likes);

        var acts = kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(leid)
                    .flex_none()
                    .h(26.0)
                    .px_pad(8.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(leid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, like_txt).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            );

        if !resolved {
            acts = acts.child(
                kui_ui::div(ui)
                    .id_u64(reid)
                    .flex_none()
                    .h(26.0)
                    .px_pad(8.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(reid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reply", "回复")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            );
        }

        if has_replies {
            let tog_lbl = if replies_hidden {
                kui::tr(ui, "Show replies", "展开回复")
            } else {
                kui::tr(ui, "Hide replies", "收起回复")
            };
            acts = acts.child(
                kui_ui::div(ui)
                    .id_u64(teid)
                    .flex_none()
                    .h(26.0)
                    .px_pad(8.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(teid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, tog_lbl).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            );
        }

        if c.mine && !resolved {
            acts = acts
                .child(
                    kui_ui::div(ui)
                        .id_u64(eeid)
                        .flex_none()
                        .size(26.0)
                        .rounded(r_surf)
                        .border_1()
                        .border_color(p.line)
                        .bg(if ui.is_hovered(eeid) { p.hover } else { p.panel })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Edit, 12.5, p.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(deid)
                        .flex_none()
                        .size(26.0)
                        .rounded(r_surf)
                        .border_1()
                        .border_color(p.line)
                        .bg(if ui.is_hovered(deid) { p.hover } else { p.panel })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Trash, 12.5, p.ink))
                );
        }

        var row_col = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(4.0);
        if c.parent > 0 {
            row_col = row_col.ml(22.0).pl(10.0).border_l_1().border_color(p.line);
        }
        row_col = row_col
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(avatar_pill(ui, c.author, i, p))
                    .child(kui_ui::text_el(ui, c.author).text_size(13.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, c.age).text_size(12.0).text_color(p.secondary))
            )
            .child(kui_ui::text_el(ui, c.text).text_size(13.5).text_color(p.ink))
            .child(acts);

        list_el = list_el.child(row_col);
    }

    var cnt_str: u8[>..] = [];
    format(cnt_str, comments.len);
    let res_lbl = if resolved { kui::tr(ui, "Reopen", "重新打开") } else { kui::tr(ui, "Resolve", "标为已解决") };

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Hero headline", "首页标题"))
                .flex_1()
                .min_w(0.0)
                .text_size(15.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .h(22.0)
                .px_pad(7.0)
                .rounded_full()
                .bg(p.tray)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, cnt_str).text_size(11.5).font_medium().text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(resolve_eid)
                .flex_none()
                .h(32.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(resolve_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, res_lbl).text_size(13.0).text_color(p.ink).whitespace_nowrap())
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
        .child(list_el);

    if !resolved {
        if reply_key > 0 || editing_key > 0 {
            panel = panel.child(
                kui_ui::div(ui)
                    .id_u64(cancel_eid)
                    .flex_none()
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(r_surf)
                    .border_1()
                    .border_color(p.line)
                    .bg(if ui.is_hovered(cancel_eid) { p.hover } else { p.panel })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Cancel reply or edit", "取消回复或编辑"))
                            .text_size(12.0)
                            .text_color(p.secondary)
                            .whitespace_nowrap()
                    )
            );
        }
        let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
        panel = panel.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
                .child(
                    kui_ui::div(ui)
                        .id_u64(send_eid)
                        .flex_none()
                        .h(34.0)
                        .px_pad(14.0)
                        .rounded(r_surf)
                        .bg(if ui.is_hovered(send_eid) { kui::primary_hover(p, 0.1) } else { prim_bg })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Send", "发送"))
                                .text_size(13.0)
                                .font_medium()
                                .text_color(prim_fg)
                                .whitespace_nowrap()
                        )
                )
        );
    }

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(panel);
}
