// Collaborative and AI comment feed with filter pills, `/edit` commands, and `@mentions`.
// Direct pure-K port of upstream KUI `registry/src/components/comments_panel.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("comments-panel").

namespace kui_comments_panel;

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
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let SVG_SORT_LINES: const u8[:] = "<path d=\"M2.5 4.5h11M4.5 8h7M6.5 11.5h3\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\"></path>";
let SVG_SPIN_ARC: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.8\" stroke=\"currentColor\" stroke-opacity=\"0.22\" stroke-width=\"1.5\"></circle><path d=\"M8 2.2A5.8 5.8 0 0 1 13.8 8\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\"></path>";

enum CommentFilter {
    Open,
    Resolved,
    All,
}

enum CommentSort {
    Newest,
    Oldest,
    EditsFirst,
}

struct CommentReply {
    id: u8[..24],
    author: u8[..48],
    is_ai: bool,
    created_at: u8[..24],
    text: u8[..256],
    applied: bool,
}

fn reply(id: const u8[:], author: const u8[:], is_ai: bool, created_at: const u8[:], text: const u8[:], applied: bool = false) -> CommentReply {
    var rid: u8[..24] = [];
    rid.append(id);
    var a: u8[..48] = [];
    a.append(author);
    var ca: u8[..24] = [];
    ca.append(created_at);
    var t: u8[..256] = [];
    t.append(text);
    return CommentReply { id: rid, author: a, is_ai: is_ai, created_at: ca, text: t, applied: applied };
}

struct PanelComment {
    id: u8[..24],
    author: u8[..48],
    is_ai: bool,
    created_at: u8[..24],
    anchor: u8[..48],
    text: u8[..256],
    resolved: bool,
    applied: bool,
    replies: CommentReply[..6],
}

fn comment_item(
    id: const u8[:],
    author: const u8[:],
    is_ai: bool,
    created_at: const u8[:],
    anchor: const u8[:],
    text: const u8[:],
    resolved: bool,
    applied: bool,
    replies: CommentReply[..6],
) -> PanelComment {
    var cid: u8[..24] = [];
    cid.append(id);
    var a: u8[..48] = [];
    a.append(author);
    var ca: u8[..24] = [];
    ca.append(created_at);
    var an: u8[..48] = [];
    an.append(anchor);
    var t: u8[..256] = [];
    t.append(text);
    return PanelComment {
        id: cid,
        author: a,
        is_ai: is_ai,
        created_at: ca,
        anchor: an,
        text: t,
        resolved: resolved,
        applied: applied,
        replies: replies,
    };
}

fn is_ws(b: u8) -> bool {
    return b == 32 || b == 9 || b == 10 || b == 13;
}

fn is_blank(raw: const u8[:]) -> bool {
    for b in raw {
        if !is_ws(b) { return false; }
    }
    return true;
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 65 && b <= 90 { return b + 32; }
    return b;
}

fn starts_with_slash_edit(text: const u8[:]) -> bool {
    var s: i64 = 0;
    while s < text.len && is_ws(text[s]) { s = s + 1; }
    if text.len - s < 5 { return false; }
    if text[s] != 47 { return false; } // '/'
    if ascii_lower(text[s + 1]) != 101 { return false; } // 'e'
    if ascii_lower(text[s + 2]) != 100 { return false; } // 'd'
    if ascii_lower(text[s + 3]) != 105 { return false; } // 'i'
    if ascii_lower(text[s + 4]) != 116 { return false; } // 't'
    if text.len - s == 5 { return true; }
    return is_ws(text[s + 5]);
}

fn render_rich_body(ui: kui_ui::Ui&, text: const u8[:], resolved: bool, p: kui::ProPalette) -> kui_ui::El {
    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0);

    var pos: i64 = 0;
    while pos < text.len && is_ws(text[pos]) { pos = pos + 1; }

    if starts_with_slash_edit(text) {
        wrap = wrap.child(
            kui_ui::div(ui)
                .flex_none()
                .h(18.0)
                .px_pad(5.5)
                .rounded(4.0)
                .bg(p.purple.opacity(0.14))
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "/edit").text_size(11.0).font_semibold().text_color(p.purple).whitespace_nowrap())
        );
        pos = pos + 5;
        while pos < text.len && is_ws(text[pos]) { pos = pos + 1; }
    }

    // Group plain words between `@mention` tokens into readable runs
    var run_buf: u8[>..] = [];
    while pos < text.len {
        while pos < text.len && is_ws(text[pos]) { pos = pos + 1; }
        if pos >= text.len { break; }
        let tok_start = pos;
        while pos < text.len && !is_ws(text[pos]) { pos = pos + 1; }
        let tok_end = pos;

        if text[tok_start] == 64 && tok_end > tok_start + 1 { // '@'
            var h_end = tok_start + 1;
            while h_end < tok_end {
                let c = text[h_end];
                let alnum = (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 95 || c == 45;
                if !alnum { break; }
                h_end = h_end + 1;
            }
            if h_end > tok_start + 1 {
                if run_buf.len > 0 {
                    wrap = wrap.child(
                        kui_ui::text_el(ui, run_buf)
                            .text_size(13.0)
                            .text_color(if resolved { p.muted } else { p.ink })
                    );
                    run_buf = [];
                }
                var m_str: u8[..48] = [];
                for k in tok_start..h_end {
                    if m_str.len < 47 { m_str.push(text[k]); }
                }
                wrap = wrap.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.0)
                        .rounded(4.0)
                        .bg(p.accent_soft)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, m_str).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
                );
                if h_end < tok_end {
                    for k in h_end..tok_end { run_buf.push(text[k]); }
                }
                continue;
            }
        }

        if run_buf.len > 0 { run_buf.push(32); }
        for k in tok_start..tok_end { run_buf.push(text[k]); }
    }

    if run_buf.len > 0 {
        wrap = wrap.child(
            kui_ui::text_el(ui, run_buf)
                .text_size(13.0)
                .text_color(if resolved { p.muted } else { p.ink })
        );
    }

    return wrap;
}

fn render_slash_action_row(
    ui: kui_ui::Ui&,
    run_eid: u64,
    undo_eid: u64,
    is_running: bool,
    applied: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row_el = kui_ui::div(ui)
        .mt(7.0)
        .flex_row()
        .items_center()
        .gap(8.0);

    if is_running {
        row_el = row_el.child(
            kui_ui::div(ui)
                .h(26.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, SVG_SPIN_ARC, 13.0, 16.0, p.blue))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Applying edit…", "正在应用修改…"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    } else if applied {
        row_el = row_el
            .child(
                kui_ui::div(ui)
                    .h(26.0)
                    .px_pad(9.0)
                    .rounded(6.0)
                    .bg(p.green_soft)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green))
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Edit applied", "已应用修改"))
                            .text_size(12.0)
                            .font_medium()
                            .text_color(p.green_ink)
                            .whitespace_nowrap()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(undo_eid)
                    .flex_none()
                    .h(24.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(if ui.is_hovered(undo_eid) { p.hover } else { kui_ui::transparent_black() })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销"))
                            .text_size(12.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            );
    } else {
        row_el = row_el.child(
            kui_ui::div(ui)
                .id_u64(run_eid)
                .flex_none()
                .h(27.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .border_1()
                .border_color(p.line_strong)
                .bg(if ui.is_hovered(run_eid) { p.hover } else { p.card })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.blue))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Run edit", "执行 /edit"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                )
        );
    }
    return row_el;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion();

    let root_eid = kui_ui::eid_hash("comments-panel");
    let aux_eid = kui_ui::eid_child(root_eid, "aux");
    let close_eid = kui_ui::eid_child(root_eid, "close-btn");
    let sort_btn_eid = kui_ui::eid_child(root_eid, "sort-btn");
    let cancel_rep_eid = kui_ui::eid_child(root_eid, "cancel-reply");
    let quick_at_eid = kui_ui::eid_child(root_eid, "quick-at");
    let quick_edit_eid = kui_ui::eid_child(root_eid, "quick-slash-edit");
    let send_eid = kui_ui::eid_child(root_eid, "send-btn");
    let comp_id = "comments-panel-composer";
    let comp_eid = kui_ui::eid_hash(comp_id);

    let tab_base = kui_ui::eid_child(root_eid, "tab");
    let sort_opt_base = kui_ui::eid_child(root_eid, "sort-opt");
    let pick_m_base = kui_ui::eid_child(root_eid, "pick-m");
    let res_btn_base = kui_ui::eid_child(root_eid, "res-btn");
    let rep_btn_base = kui_ui::eid_child(root_eid, "rep-btn");
    let run_btn_base = kui_ui::eid_child(root_eid, "run-edit");
    let undo_btn_base = kui_ui::eid_child(root_eid, "undo-edit");
    let extra_c_base = kui_ui::eid_child(root_eid, "extra-c");

    // Bit-packed state on root_eid:
    // int_val:
    //   bits 0..1 = filter (0=Open, 1=Resolved, 2=All)
    //   bits 2..3 = sort (0=Newest, 1=Oldest, 2=EditsFirst)
    //   bit 4 = sort_menu_open
    //   bit 5 = mention_picker_open
    //   bits 8..15 = resolved_mask (init bit 3 = c4 resolved -> 8)
    //   bits 16..23 = applied_mask (init bit 2 = c3.r2 applied -> 4; keys: 0=c1.r1, 1=c2, 2=c3.r2, 3..7=extra)
    // float_val = replying_to_idx (-1 = none)
    // float_val2 = extra_comments_count (0..4)
    // aux_eid: int_val = running_edit_key (-1 = none), clock = running timer
    var filter_i: i64 = 0;
    var sort_i: i64 = 0;
    var sort_open = false;
    var mention_open = false;
    var resolved_mask: i64 = 8; // c4 resolved
    var applied_mask: i64 = 4;  // r2 applied
    var replying_idx: i64 = -1;
    var extra_cnt: i64 = 0;
    var running_key: i64 = -1;

    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = (resolved_mask << 8) | (applied_mask << 16);
            st.float_val = -1.0;
            st.float_val2 = 0.0;
        }
        filter_i = st.int_val & 3;
        sort_i = (st.int_val >> 2) & 3;
        sort_open = ((st.int_val >> 4) & 1) != 0;
        mention_open = ((st.int_val >> 5) & 1) != 0;
        resolved_mask = (st.int_val >> 8) & 0xff;
        applied_mask = (st.int_val >> 16) & 0xff;
        replying_idx = if st.float_val < -0.5 { -1 } else { (st.float_val + 0.5) as i64 };
        extra_cnt = (st.float_val2 + 0.5) as i64;
    }
    {
        let ax .= ui.state_of(aux_eid);
        if !ax.initialized {
            ax.initialized = true;
            ax.int_val = -1;
        }
        running_key = ax.int_val;
        if running_key >= 0 {
            if reduced || ax.clock.age(false) >= 0.68 {
                applied_mask = applied_mask | (1 << running_key);
                running_key = -1;
                ax.int_val = -1;
            } else {
                ui.request_animation_frame();
            }
        }
    }

    // Handle header / toolbar clicks
    for fi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(tab_base, fi)) {
            filter_i = fi;
        }
    }
    if ui.was_clicked(sort_btn_eid) {
        sort_open = !sort_open;
    }
    for si in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(sort_opt_base, si)) {
            sort_i = si;
            sort_open = false;
        }
    }
    if ui.was_clicked(cancel_rep_eid) {
        replying_idx = -1;
    }
    if ui.was_clicked(quick_at_eid) {
        mention_open = !mention_open;
    }

    // Composer text
    var draft = ui.read_text_state(comp_eid, "");
    let mention_handles: const u8[:][4] = ["@Mara", "@Jonas", "@Lena", "@KenseAI"];
    for hi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(pick_m_base, hi)) {
            var nd: u8[..256] = [];
            nd.append(mention_handles[hi]);
            nd.append(" ");
            nd.append(draft);
            draft = nd;
            mention_open = false;
            ui.write_text_state(comp_eid, draft);
        }
    }
    if ui.was_clicked(quick_edit_eid) {
        var nd: u8[..256] = [];
        nd.append("/edit ");
        nd.append(draft);
        draft = nd;
        ui.write_text_state(comp_eid, draft);
    }

    var ed = kui::editor_new(comp_id, kui::InputMode.Single, kui::tr(ui, "Add a comment or /edit…", "添加评论或 /edit 指令…"));
    kui::set_text(ed, draft);
    let ed_el, ed_ev = kui::render_editor(ed, ui);
    let ed_txt = kui::text_value(ed);
    let submitted = match ed_ev { Submitted => true, _ => false };
    let can_send = !is_blank(ed_txt);

    if can_send && (ui.was_clicked(send_eid) || submitted) && extra_cnt < 4 {
        let slot_eid = kui_ui::eid_index(extra_c_base, extra_cnt);
        ui.write_text_state(slot_eid, ed_txt);
        {
            let cs .= ui.state_of(slot_eid);
            cs.int_val = replying_idx; // -1 = top-level, >=0 = reply to comment index
        }
        extra_cnt = extra_cnt + 1;
        replying_idx = -1;
        ui.write_text_state(comp_eid, "");
    } else {
        ui.write_text_state(comp_eid, ed_txt);
    }

    // Assemble comments list (4 upstream default comments + up to 4 user-added)
    var comments: PanelComment[..8] = [];

    var r1_list: CommentReply[..6] = [];
    r1_list.push(reply("r1", "Jonas Weber", false, "1m ago", "/edit Rename every \"customers\" to \"members\" across the pricing cards.", ((applied_mask >> 0) & 1) != 0));
    comments.push(comment_item(
        "c1", "Mara Lindqvist", false, "2m ago", "Pricing hero",
        "Should we align the tier terminology for @Jonas before publishing?",
        ((resolved_mask >> 0) & 1) != 0, false, r1_list,
    ));

    var r2_empty: CommentReply[..6] = [];
    comments.push(comment_item(
        "c2", "Theo Brandt", false, "9m ago", "FAQ section",
        "/edit Shorten every FAQ answer to two crisp sentences for @Lena.",
        ((resolved_mask >> 1) & 1) != 0, ((applied_mask >> 1) & 1) != 0, r2_empty,
    ));

    var r3_list: CommentReply[..6] = [];
    r3_list.push(reply("r2", "Lena Hart", false, "11m ago", "/edit Upgrade secondary enterprise badge contrast to WCAG AA.", ((applied_mask >> 2) & 1) != 0));
    comments.push(comment_item(
        "c3", "Kense AI", true, "14m ago", "Comparison matrix",
        "Spotted 2 badge contrast issues in the comparison table for @Mara.",
        ((resolved_mask >> 2) & 1) != 0, false, r3_list,
    ));

    var r4_empty: CommentReply[..6] = [];
    comments.push(comment_item(
        "c4", "Sofia Marin", false, "26m ago", "",
        "The responsive illustrations look crisp on narrow viewports.",
        ((resolved_mask >> 3) & 1) != 0, false, r4_empty,
    ));

    // Attach user-added comments/replies
    for ei in 0..extra_cnt {
        let slot_eid = kui_ui::eid_index(extra_c_base, ei);
        let body = ui.read_text_state(slot_eid, "");
        var target_c: i64 = -1;
        {
            let cs .= ui.state_of(slot_eid);
            target_c = cs.int_val;
        }
        var eid_s: u8[..24] = [];
        format(eid_s, "u", ei);
        if target_c >= 0 && target_c < comments.len && comments[target_c].replies.len < 6 {
            comments[target_c].replies.push(reply(eid_s, "Lena Hart", false, kui::tr(ui, "Just now", "刚刚"), body, ((applied_mask >> (3 + ei)) & 1) != 0));
        } else if comments.len < 8 {
            var re_e: CommentReply[..6] = [];
            let ci_new = comments.len;
            comments.push(comment_item(
                eid_s, "Lena Hart", false, kui::tr(ui, "Just now", "刚刚"), "",
                body, ((resolved_mask >> ci_new) & 1) != 0, ((applied_mask >> (3 + ei)) & 1) != 0, re_e,
            ));
        }
    }

    // Handle per-comment resolve, reply, run/undo edit clicks
    for ci in 0..comments.len {
        if ui.was_clicked(kui_ui::eid_index(res_btn_base, ci)) {
            resolved_mask = resolved_mask ^ (1 << ci);
            comments[ci].resolved = ((resolved_mask >> ci) & 1) != 0;
        }
        if ui.was_clicked(kui_ui::eid_index(rep_btn_base, ci)) {
            replying_idx = ci;
        }
        let edit_key_c: i64 = if ci == 1 { 1 } else if ci >= 4 { 3 + (ci - 4) } else { -1 };
        if edit_key_c >= 0 {
            if ui.was_clicked(kui_ui::eid_index(run_btn_base, edit_key_c)) {
                running_key = edit_key_c;
                {
                    let ax .= ui.state_of(aux_eid);
                    ax.int_val = edit_key_c;
                    ax.clock.restart(false);
                }
            }
            if ui.was_clicked(kui_ui::eid_index(undo_btn_base, edit_key_c)) {
                applied_mask = applied_mask & ~(1 << edit_key_c);
                comments[ci].applied = false;
            }
        }
        for ri in 0..comments[ci].replies.len {
            let edit_key_r: i64 = if ci == 0 && ri == 0 { 0 } else if ci == 2 && ri == 0 { 2 } else { -1 };
            if edit_key_r >= 0 {
                if ui.was_clicked(kui_ui::eid_index(run_btn_base, edit_key_r)) {
                    running_key = edit_key_r;
                    {
                        let ax .= ui.state_of(aux_eid);
                        ax.int_val = edit_key_r;
                        ax.clock.restart(false);
                    }
                }
                if ui.was_clicked(kui_ui::eid_index(undo_btn_base, edit_key_r)) {
                    applied_mask = applied_mask & ~(1 << edit_key_r);
                    comments[ci].replies[ri].applied = false;
                }
            }
        }
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = (filter_i & 3)
            | ((sort_i & 3) << 2)
            | (if sort_open { 1 << 4 } else { 0 })
            | (if mention_open { 1 << 5 } else { 0 })
            | ((resolved_mask & 0xff) << 8)
            | ((applied_mask & 0xff) << 16);
        st.float_val = replying_idx;
        st.float_val2 = extra_cnt;
    }

    // Counts for filter tabs
    var open_cnt: i64 = 0;
    var res_cnt: i64 = 0;
    for ci in 0..comments.len {
        if comments[ci].resolved { res_cnt = res_cnt + 1; } else { open_cnt = open_cnt + 1; }
    }
    let all_cnt = comments.len;

    // Build visible index ordering according to filter + sort
    var vis_indices: i64[..8] = [];
    for ci in 0..comments.len {
        let ok = if filter_i == 0 { !comments[ci].resolved } else if filter_i == 1 { comments[ci].resolved } else { true };
        if ok { vis_indices.push(ci); }
    }
    if sort_i == 1 {
        // Oldest first: reverse
        var lo: i64 = 0;
        var hi: i64 = vis_indices.len - 1;
        while lo < hi {
            let tmp = vis_indices[lo];
            vis_indices[lo] = vis_indices[hi];
            vis_indices[hi] = tmp;
            lo = lo + 1;
            hi = hi - 1;
        }
    } else if sort_i == 2 {
        // EditsFirst: stable partition threads with `/edit` to front
        var edits_first: i64[..8] = [];
        for pass in 0..2 {
            for vi in 0..vis_indices.len {
                let ci = vis_indices[vi];
                var has_ed = starts_with_slash_edit(comments[ci].text);
                for ri in 0..comments[ci].replies.len {
                    if starts_with_slash_edit(comments[ci].replies[ri].text) { has_ed = true; }
                }
                if (pass == 0 && has_ed) || (pass == 1 && !has_ed) {
                    edits_first.push(ci);
                }
            }
        }
        vis_indices = edits_first;
    }

    // Filter tabs strip
    let tab_en: const u8[:][3] = ["Open", "Resolved", "All"];
    let tab_zh: const u8[:][3] = ["待处理", "已解决", "全部"];
    let tab_cnts: i64[3] = [open_cnt, res_cnt, all_cnt];

    var tab_strip = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0);
    for fi in 0..3 {
        let teid = kui_ui::eid_index(tab_base, fi);
        let sel = filter_i == fi;
        var cs: u8[>..] = [];
        format(cs, tab_cnts[fi]);
        tab_strip = tab_strip.child(
            kui_ui::div(ui)
                .id_u64(teid)
                .flex_none()
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if sel { p.hover } else if ui.is_hovered(teid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, tab_en[fi], tab_zh[fi]))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if sel { p.strong } else { p.muted })
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(4.0)
                        .rounded(4.0)
                        .bg(if sel { p.chip } else { kui_ui::transparent_black() })
                        .child(
                            kui_ui::text_el(ui, cs)
                                .text_size(10.5)
                                .font_medium()
                                .text_color(if sel { p.ink } else { p.faint })
                                .whitespace_nowrap()
                        )
                )
        );
    }

    // Feed list
    var feed_list = kui_ui::div(ui)
        .w_full()
        .max_h(296.0)
        .overflow_y_scroll()
        .flex_col();

    if vis_indices.len == 0 {
        let empty_msg = if filter_i == 0 {
            kui::tr(ui, "All threads resolved", "所有待处理评论均已解决")
        } else if filter_i == 1 {
            kui::tr(ui, "No resolved comments yet", "暂无已解决的评论")
        } else {
            kui::tr(ui, "No comments yet", "暂无评论")
        };
        feed_list = feed_list.child(
            kui_ui::div(ui)
                .py_pad(28.0)
                .px_pad(16.0)
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, empty_msg).text_size(12.5).text_color(p.muted))
        );
    } else {
        for vi in 0..vis_indices.len {
            let ci = vis_indices[vi];
            let item = comments[ci];
            let av = if item.is_ai {
                kui::pro_agent_avatar(ui, "claude", 22.0)
            } else {
                kui::pro_person_avatar(ui, item.author, 22.0)
            };

            let rep_eid = kui_ui::eid_index(rep_btn_base, ci);
            let res_eid = kui_ui::eid_index(res_btn_base, ci);

            var top_row = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(av)
                .child(
                    kui_ui::text_el(ui, item.author)
                        .text_size(12.5)
                        .font_semibold()
                        .text_color(p.strong)
                        .truncate()
                );
            if item.anchor.len > 0 {
                top_row = top_row.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .h(18.0)
                        .px_pad(5.5)
                        .rounded(4.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, item.anchor).text_size(10.5).text_color(p.text).whitespace_nowrap())
                );
            }
            top_row = top_row
                .child(kui_ui::div(ui).flex_1())
                .child(
                    kui_ui::div(ui)
                        .id_u64(rep_eid)
                        .flex_none()
                        .h(20.0)
                        .px_pad(5.0)
                        .rounded(4.0)
                        .bg(if ui.is_hovered(rep_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Reply", "回复")).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::text_el(ui, item.created_at)
                        .flex_none()
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(res_eid)
                        .flex_none()
                        .size(22.0)
                        .rounded(6.0)
                        .bg(if item.resolved { p.green_soft } else if ui.is_hovered(res_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, if item.resolved { p.green } else { p.muted }))
                );

            var body_col = kui_ui::div(ui)
                .pl(30.0)
                .mt(3.0)
                .flex_col()
                .child(render_rich_body(ui, item.text, item.resolved, p));

            if starts_with_slash_edit(item.text) {
                let edit_key_c: i64 = if ci == 1 { 1 } else if ci >= 4 { 3 + (ci - 4) } else { 7 };
                body_col = body_col.child(render_slash_action_row(
                    ui,
                    kui_ui::eid_index(run_btn_base, edit_key_c),
                    kui_ui::eid_index(undo_btn_base, edit_key_c),
                    running_key == edit_key_c,
                    item.applied,
                    p,
                ));
            }

            var tcard = kui_ui::div(ui)
                .w_full()
                .px_pad(15.0)
                .py_pad(10.0)
                .opacity(if item.resolved { 0.76 } else { 1.0 })
                .flex_col()
                .child(top_row)
                .child(body_col);
            if vi > 0 {
                tcard = tcard.border_t_1().border_color(p.line);
            }

            if item.replies.len > 0 {
                let rep_bdr = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.12) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.10) };
                var reps_col = kui_ui::div(ui)
                    .ml(11.0)
                    .mt(7.0)
                    .pl(19.0)
                    .border_l_1()
                    .border_color(rep_bdr)
                    .flex_col()
                    .gap(8.0);
                for ri in 0..item.replies.len {
                    let rep = item.replies[ri];
                    let rav = if rep.is_ai {
                        kui::pro_agent_avatar(ui, "claude", 18.0)
                    } else {
                        kui::pro_person_avatar(ui, rep.author, 18.0)
                    };
                    var rbody = kui_ui::div(ui)
                        .pl(24.0)
                        .mt(2.0)
                        .flex_col()
                        .child(render_rich_body(ui, rep.text, item.resolved, p));
                    if starts_with_slash_edit(rep.text) {
                        let edit_key_r: i64 = if ci == 0 && ri == 0 { 0 } else if ci == 2 && ri == 0 { 2 } else { 6 };
                        rbody = rbody.child(render_slash_action_row(
                            ui,
                            kui_ui::eid_index(run_btn_base, edit_key_r),
                            kui_ui::eid_index(undo_btn_base, edit_key_r),
                            running_key == edit_key_r,
                            rep.applied,
                            p,
                        ));
                    }
                    reps_col = reps_col.child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(
                                kui_ui::div(ui)
                                    .flex_row()
                                    .items_center()
                                    .gap(6.0)
                                    .child(rav)
                                    .child(kui_ui::text_el(ui, rep.author).text_size(12.0).font_semibold().text_color(p.strong))
                                    .child(kui_ui::div(ui).flex_1())
                                    .child(kui_ui::text_el(ui, rep.created_at).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                            )
                            .child(rbody)
                    );
                }
                tcard = tcard.child(reps_col);
            }
            feed_list = feed_list.child(tcard);
        }
    }

    // Build main card
    var card = kui_ui::div(ui)
        .w_full()
        .max_w(396.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        // Header
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(15.0)
                .pt(11.0)
                .pb(2.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Comments", "评论"))
                        .text_size(14.5)
                        .font_semibold()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(close_eid)
                        .flex_none()
                        .size(26.0)
                        .rounded(6.0)
                        .bg(if ui.is_hovered(close_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted))
                )
        )
        // Filter bar + Sort button
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(15.0)
                .py_pad(8.0)
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(tab_strip)
                .child(
                    kui_ui::div(ui)
                        .id_u64(sort_btn_eid)
                        .flex_none()
                        .size(26.0)
                        .rounded(6.0)
                        .bg(if sort_open || ui.is_hovered(sort_btn_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, SVG_SORT_LINES, 14.0, 16.0, p.muted))
                )
        );

    if sort_open {
        let sort_en: const u8[:][3] = ["Newest first", "Oldest first", "Runnable /edit first"];
        let sort_zh: const u8[:][3] = ["最新优先", "最早优先", "/edit 指令优先"];
        var menu = kui_ui::div(ui)
            .ml(14.0)
            .mr(14.0)
            .mt(6.0)
            .mb(6.0)
            .p(4.0)
            .rounded(8.0)
            .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(2.0);
        for si in 0..3 {
            let soid = kui_ui::eid_index(sort_opt_base, si);
            let act = sort_i == si;
            var opt_row = kui_ui::div(ui)
                .id_u64(soid)
                .w_full()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(soid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, sort_en[si], sort_zh[si])).text_size(12.5).text_color(p.ink));
            if act {
                opt_row = opt_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue));
            }
            menu = menu.child(opt_row);
        }
        card = card.child(menu);
    }

    card = card.child(feed_list);

    if replying_idx >= 0 && replying_idx < comments.len {
        var rban: u8[>..] = [];
        format(rban, kui::tr(ui, "Replying to", "回复"), " ", comments[replying_idx].author);
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(14.0)
                .py_pad(5.0)
                .bg(p.subtle)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, rban).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(cancel_rep_eid)
                        .flex_none()
                        .size(18.0)
                        .rounded(4.0)
                        .bg(if ui.is_hovered(cancel_rep_eid) { p.hover } else { kui_ui::transparent_black() })
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                )
        );
    }

    if mention_open {
        var mrow = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .py_pad(6.0)
            .bg(p.subtle)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(5.0);
        for hi in 0..4 {
            let heid = kui_ui::eid_index(pick_m_base, hi);
            mrow = mrow.child(
                kui_ui::div(ui)
                    .id_u64(heid)
                    .flex_none()
                    .h(22.0)
                    .px_pad(7.0)
                    .rounded(5.0)
                    .bg(if ui.is_hovered(heid) { p.blue.opacity(0.20) } else { p.accent_soft })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, mention_handles[hi]).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }
        card = card.child(mrow);
    }

    // Composer row
    let send_btn = kui_ui::div(ui)
        .id_u64(send_eid)
        .flex_none()
        .size(28.0)
        .rounded(6.0)
        .bg(if can_send { p.primary } else { p.chip })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, if can_send { p.on_primary } else { p.faint }));

    let composer = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_person_avatar(ui, "Lena Hart", 20.0))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
        .child(
            kui_ui::div(ui)
                .id_u64(quick_at_eid)
                .flex_none()
                .h(22.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(if mention_open { p.accent_soft } else if ui.is_hovered(quick_at_eid) { p.chip_hover } else { p.chip })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "@").text_size(11.0).font_medium().text_color(if mention_open { p.blue } else { p.muted }))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(quick_edit_eid)
                .flex_none()
                .h(22.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(if ui.is_hovered(quick_edit_eid) { p.chip_hover } else { p.chip })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "/edit").text_size(10.5).font_medium().text_color(p.purple).whitespace_nowrap())
        )
        .child(send_btn);

    card = card.child(composer);

    return kui_ui::div(ui)
        .id_u64(root_eid)
        .w_full()
        .flex_col()
        .items_center()
        .child(card);
}
