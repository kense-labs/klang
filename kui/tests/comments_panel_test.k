import std;
import math;
import kgpui from "../vendor/kgpui";
import kui from "../registry";
import kui.components.comments_panel;

fn panel_frame(
    cp: kui_comments_panel::CommentsPanel&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = cp.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_comments_panel::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn drawlist_concat_has(dl: const kui_ui::DrawList&, needle: const u8[:]) -> bool {
    var all: u8[>..] = [];
    var idx: i64 = 0;
    while idx < dl.texts.len {
        all.append(dl.text_slice(dl.texts[idx]));
        idx += 1;
    }
    find(all, needle) >= 0
}

fn find_node_idx(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn spans_contain_mention(spans: const kui_comments_panel::RichSpan[:], target: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < spans.len {
        let hit = match spans[idx] {
            Mention m => m.handle == target,
            _ => false,
        };
        if hit { return true; }
        idx += 1;
    }
    false
}

fn spans_contain_word(spans: const kui_comments_panel::RichSpan[:], target: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < spans.len {
        let hit = match spans[idx] {
            Word w => w.text == target,
            _ => false,
        };
        if hit { return true; }
        idx += 1;
    }
    false
}

// --- 1. Port of Rust Unit Test #1: `parses_slash_edit_commands_and_mention_pills` ---

fn test_parses_slash_edit_commands_and_mention_pills() {
    let instr, ok = kui_comments_panel::extract_slash_edit("  /Edit Rename customers to members for @Mara. ");
    assert(ok);
    assert(instr == "Rename customers to members for @Mara.");

    let _, not_edit = kui_comments_panel::extract_slash_edit("/editorial note");
    assert(!not_edit);

    let fallback_instr, fallback_ok = kui_comments_panel::extract_slash_edit("   /edit   ");
    assert(fallback_ok);
    assert(fallback_instr == "Apply suggested edit");

    let spans = kui_comments_panel::tokenize_comment_body("/edit Shorten FAQ for @Lena, please.");
    assert(spans.len >= 6);
    let first_is_slash = match spans[0] {
        SlashEdit => true,
        _ => false,
    };
    assert(first_is_slash);
    assert(spans_contain_mention(spans, "@Lena"));
    assert(spans_contain_word(spans, ","));
    assert(spans_contain_word(spans, "please."));
}

// --- 2. Port of Rust Unit Test #2: `default_threads_cover_open_resolved_and_nested_slash_edits` ---

fn test_default_threads_cover_open_resolved_and_nested_slash_edits() {
    let comments = kui_comments_panel::default_comments();
    assert(comments.len == 4);

    var open_n: i64 = 0;
    var resolved_n: i64 = 0;
    var idx: i64 = 0;
    while idx < comments.len {
        if comments[idx].resolved { resolved_n += 1; } else { open_n += 1; }
        idx += 1;
    }
    assert(open_n == 3);
    assert(resolved_n == 1);
    assert(comments[0].has_slash_edit());
    assert(comments[1].has_slash_edit());
    assert(comments[2].is_ai);
    assert(comments[2].replies.len == 1 && comments[2].replies[0].applied);
    assert(comments[3].resolved);
}

// --- 3. Public API Builders, Queries, Capacity (>= 32), & Typed Events ---

fn test_public_builders_domain_api_capacity_and_events() {
    kui_ui::set_test_clock(true, 10.0);

    let rep = kui_comments_panel::reply_new("r-a", "Kense AI", "1m ago", "/edit Fix spacing")
        .with_ai(true)
        .with_applied(false);
    let reps: kui_comments_panel::CommentReply[1] = [rep];
    let custom: kui_comments_panel::PanelComment[2] = [
        kui_comments_panel::comment_new("cm1", "Ada", "3m ago", "Check hero copy for @Jonas")
            .with_anchor("Hero")
            .with_replies(reps),
        kui_comments_panel::comment_new("cm2", "Grace", "5m ago", "/edit Trim footer links")
            .with_resolved(true)
            .with_applied(true),
    ];

    var cp = kui_comments_panel::new("custom-comments")
        .with_title("Review notes")
        .with_current_user("Ada Lovelace")
        .with_comments(custom)
        .with_filter(kui_comments_panel::CommentFilter.All)
        .with_sort(kui_comments_panel::CommentSort.Oldest)
        .with_close_button(false)
        .with_loading(false)
        .with_empty(false);

    assert(cp.has_custom_title && cp.title_buf == "Review notes");
    assert(cp.current_user == "Ada Lovelace");
    assert(cp.filter == kui_comments_panel::CommentFilter.All);
    assert(cp.sort == kui_comments_panel::CommentSort.Oldest);
    assert(!cp.show_close);

    let o0, r0, t0 = cp.counts();
    assert(o0 == 1 && r0 == 1 && t0 == 2);

    cp.set_filter(kui_comments_panel::CommentFilter.Open);
    assert(cp.events.len == 1);
    let f_ev_ok = match cp.events[0] {
        FilterChanged ev => ev.filter == kui_comments_panel::CommentFilter.Open,
        _ => false,
    };
    assert(f_ev_ok);

    cp.set_sort(kui_comments_panel::CommentSort.EditsFirst);
    assert(cp.events.len == 2);
    let s_ev_ok = match cp.events[1] {
        SortChanged ev => ev.sort == kui_comments_panel::CommentSort.EditsFirst,
        _ => false,
    };
    assert(s_ev_ok);

    cp.toggle_resolve("cm1", true, false);
    assert(cp.comments[0].resolved);
    let res_ev_ok = match cp.events[2] {
        ResolveChanged ev => ev.id == "cm1" && ev.resolved,
        _ => false,
    };
    assert(res_ev_ok);

    // Generous capacity: add 32+ comments cleanly, each inserting at index 0!
    var k: i64 = 0;
    while k < 32 {
        let added_id, added_ok = cp.add_comment(str("Comment #", k), true, false);
        assert(added_ok && added_id.len > 0);
        assert(cp.comments[0].id == added_id);
        k += 1;
    }
    assert(cp.comments.len >= 32);
    assert(cp.comments[0].text == "Comment #31");

    kui_ui::set_test_clock(false);
}

// --- 4. Persistent Frameless `input_line` Mid-String Edit, Select All, & Submit-to-Top ---

fn test_persistent_input_line_mid_string_edit_and_submit_to_top() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);

    var cp = kui_comments_panel::new("editor-parity");
    let base = kui_comments_panel::root_eid("editor-parity");
    let ed_id = kui_comments_panel::editor_eid(base);
    let send_id = kui_comments_panel::send_btn_eid(base);
    let tab_resolved = kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.Resolved);

    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);

    // Frameless 22px `input_line` (NOT 40px bordered `render_editor`)
    let ed_ni = find_node_idx(ui, ed_id);
    assert(ed_ni >= 0);
    assert(ui.nodes[ed_ni].style.border_widths.top == 0.0);
    assert(ui.nodes[ed_ni].style.border_widths.left == 0.0);
    assert(ui.nodes[ed_ni].style.role == kgpui::Role.TextInput);
    let ed_b = ui.bounds_of(ed_id);
    assert(ed_b.size.height >= 21.0 && ed_b.size.height <= 23.0);
    assert(kui_ui::drawlist_has_text(dl, "Add a comment, @mention, or /edit…"));

    // Send button disabled & non-pointer when empty
    let send_ni = find_node_idx(ui, send_id);
    assert(send_ni >= 0);
    assert(ui.nodes[send_ni].style.disabled);
    assert(ui.nodes[send_ni].style.tab_index == -1);
    assert(ui.nodes[send_ni].style.cursor != kgpui::CursorStyle.PointingHand);

    // Focus editor & type `"Hello world"`
    assert(kui_ui::click_eid(ui, ed_id));
    panel_frame(cp, ui, dl);
    assert(ui.is_focused(ed_id));

    kui_ui::type_text(ui, "Hello world");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "Hello world");

    // Move caret Left 5 times across frames — cursor MUST NOT reset to end!
    var step: i64 = 0;
    while step < 5 {
        kui_ui::press_key(ui, "Left");
        panel_frame(cp, ui, dl);
        step += 1;
    }
    assert(cp.editor.cursor == 6);

    // Mid-string insertion
    kui_ui::type_text(ui, "KUI ");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "Hello KUI world");

    // Home + End navigation
    kui_ui::press_key(ui, "Home");
    panel_frame(cp, ui, dl);
    assert(cp.editor.cursor == 0);
    kui_ui::type_text(ui, "> ");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "> Hello KUI world");

    kui_ui::press_key(ui, "End");
    panel_frame(cp, ui, dl);
    kui_ui::type_text(ui, "!");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "> Hello KUI world!");

    // Ctrl+A Select All + replace
    kui_ui::press_key(ui, "a", false, true, false);
    panel_frame(cp, ui, dl);
    assert(cp.editor.select_all);
    kui_ui::type_text(ui, "Top priority note");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "Top priority note");
    assert(!cp.editor.select_all);

    // Return submits and inserts at index 0 (TOP!)
    cp.clear_events();
    kui_ui::press_key(ui, "Return");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor).len == 0);
    assert(cp.comments.len == 5);
    assert(cp.comments[0].text == "Top priority note");
    assert(cp.comments[0].author == "Lena Hart");
    assert(cp.events.len == 1);
    let added_ok = match cp.events[0] {
        CommentAdded ev => ev.text == "Top priority note",
        _ => false,
    };
    assert(added_ok);

    // Switch to Resolved tab, compose & click Send -> switches filter to Open and inserts at top!
    assert(kui_ui::click_eid(ui, tab_resolved));
    panel_frame(cp, ui, dl);
    assert(cp.filter == kui_comments_panel::CommentFilter.Resolved);

    ui.set_focus(ed_id, false);
    kui_ui::type_text(ui, "New comment from resolved view");
    panel_frame(cp, ui, dl);
    assert(kui_ui::click_eid(ui, send_id));
    panel_frame(cp, ui, dl);
    assert(cp.filter == kui_comments_panel::CommentFilter.Open);
    assert(cp.comments.len == 6);
    assert(cp.comments[0].text == "New comment from resolved view");

    kui_ui::set_test_clock(false);
}

// --- 5. User-Added Reply `/edit` Execution, Concurrent Runs, & Undo (No Bitmask Shift!) ---

fn test_user_reply_slash_edit_concurrent_runs_and_undo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);

    var cp = kui_comments_panel::new("slash-edit-parity");
    let base = kui_comments_panel::root_eid("slash-edit-parity");

    // Add a new top-level comment with `/edit` (at index 0) AND a user reply with `/edit` on it,
    // plus another user reply with `/edit` on `c1` — proves zero bitmask shift and full concurrent execution!
    let cid_new, cok = cp.add_comment("/edit Emphasize annual billing discount", true, false);
    assert(cok);
    let rid, rok = cp.add_reply(cid_new, "/edit Tighten spacing in pricing tier header", true, false);
    assert(rok);
    let rid_c1, rok_c1 = cp.add_reply("c1", "/edit Clarify seat billing note", true, false);
    assert(rok_c1);

    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);

    let rep_suffix = kui_comments_panel::buf64(str(cid_new, "-", rid));
    let run_rep_eid = kui_comments_panel::run_edit_eid(base, rep_suffix);
    let run_new_eid = kui_comments_panel::run_edit_eid(base, cid_new);
    let undo_rep_eid = kui_comments_panel::undo_edit_eid(base, rep_suffix);

    // Trigger BOTH `/edit` commands concurrently via clicks!
    cp.clear_events();
    assert(kui_ui::click_eid(ui, run_rep_eid));
    panel_frame(cp, ui, dl);
    assert(kui_ui::click_eid(ui, run_new_eid));
    panel_frame(cp, ui, dl);

    let new_idx = cp.find_comment_idx(cid_new);
    assert(new_idx == 0);
    let rep_idx = kui_comments_panel::find_reply_idx(cp.comments[new_idx], rid);
    assert(rep_idx >= 0);

    assert(cp.comments[new_idx].replies[rep_idx].running);
    assert(!cp.comments[new_idx].replies[rep_idx].applied);
    assert(cp.comments[new_idx].running);
    assert(!cp.comments[new_idx].applied);
    // `pro_shimmer_text` splits characters into individual shimmering glyph spans (space is a spacer div)
    assert(drawlist_concat_has(dl, "Applyingedit…"));
    assert(ui.state_of(kui_comments_panel::edit_shim_eid(base, rep_suffix)).initialized);
    assert(ui.state_of(kui_comments_panel::edit_shim_eid(base, cid_new)).initialized);
    assert(ui.needs_redraw);

    // Mid-flight at +0.35s: still running
    kui_ui::set_test_clock(true, 30.35);
    panel_frame(cp, ui, dl);
    assert(cp.comments[new_idx].replies[rep_idx].running);
    assert(cp.comments[new_idx].running);

    // Past 0.68s (+0.75s): BOTH settle to applied with toast!
    kui_ui::set_test_clock(true, 30.75);
    panel_frame(cp, ui, dl);
    assert(!cp.comments[new_idx].replies[rep_idx].running);
    assert(cp.comments[new_idx].replies[rep_idx].applied);
    assert(!cp.comments[new_idx].running);
    assert(cp.comments[new_idx].applied);
    assert(cp.toast_msg == "Applied /edit change");
    assert(kui_ui::drawlist_has_text(dl, "Edit applied"));

    // Undo ONLY the user-added reply — new top-level comment, `c1`'s user reply, & seeded `c3.r2` MUST stay untouched!
    cp.clear_events();
    assert(kui_ui::click_eid(ui, undo_rep_eid));
    panel_frame(cp, ui, dl);
    assert(!cp.comments[new_idx].replies[rep_idx].applied);
    assert(cp.comments[new_idx].applied);
    let c1_idx = cp.find_comment_idx("c1");
    assert(c1_idx >= 0 && !cp.comments[c1_idx].replies[kui_comments_panel::find_reply_idx(cp.comments[c1_idx], rid_c1)].applied);
    let c3_idx = cp.find_comment_idx("c3");
    assert(c3_idx >= 0 && cp.comments[c3_idx].replies[0].applied);
    let undo_ev_ok = match cp.events[0] {
        UndoEdit ev => ev.comment_id == cid_new && ev.has_reply_id && ev.reply_id == rid,
        _ => false,
    };
    assert(undo_ev_ok);

    kui_ui::set_test_clock(false);
}

// --- 6. Replying to Resolved Thread Reopens It, Strikethrough Line, & Fold-Out Motion ---

fn test_reply_reopens_resolved_strikethrough_and_fold_out() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);

    var cp = kui_comments_panel::new("resolve-reopen");
    let base = kui_comments_panel::root_eid("resolve-reopen");
    let ed_id = kui_comments_panel::editor_eid(base);
    let tab_resolved = kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.Resolved);
    let tab_open = kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.Open);

    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);

    // Switch to Resolved tab -> c4 is rendered with strikethrough line on its words
    assert(kui_ui::click_eid(ui, tab_resolved));
    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);
    assert(find_node_idx(ui, kui_comments_panel::strike_line_eid(base, "c4", 0)) >= 0);

    // Click Reply on resolved c4 -> banner opens via `pro_fold` AND editor is focused!
    assert(kui_ui::click_eid(ui, kui_comments_panel::reply_btn_eid(base, "c4")));
    panel_frame(cp, ui, dl);
    assert(cp.has_replying_to && cp.replying_to_id == "c4");
    assert(ui.is_focused(ed_id));
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 40.25);
    panel_frame(cp, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Replying to Sofia Marin"));

    // Submit reply -> c4 is REOPENED (`resolved == false`)!
    cp.clear_events();
    kui_ui::type_text(ui, "Let us double-check dark mode contrast too");
    panel_frame(cp, ui, dl);
    kui_ui::press_key(ui, "Return");
    panel_frame(cp, ui, dl);

    let c4_idx = cp.find_comment_idx("c4");
    assert(c4_idx >= 0);
    assert(!cp.comments[c4_idx].resolved);
    assert(cp.comments[c4_idx].replies.len == 1);
    let o1, r1, t1 = cp.counts();
    assert(o1 == 4 && r1 == 0 && t1 == 4);
    let rep_ev_ok = match cp.events[0] {
        ReplyAdded ev => ev.comment_id == "c4" && ev.text == "Let us double-check dark mode contrast too",
        _ => false,
    };
    assert(rep_ev_ok);

    // Switch to Open tab and resolve `c1` with motion enabled -> stays folding out for 0.28s!
    assert(kui_ui::click_eid(ui, tab_open));
    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);

    kui_ui::set_test_clock(true, 41.0);
    assert(kui_ui::click_eid(ui, kui_comments_panel::resolve_btn_eid(base, "c1")));
    panel_frame(cp, ui, dl);
    assert(cp.comments[cp.find_comment_idx("c1")].resolved);
    assert(cp.folding_out.len == 1 && cp.folding_out[0].id == "c1");
    assert(cp.toast_msg == "Marked thread resolved");

    // At +0.12s: still present while folding out
    kui_ui::set_test_clock(true, 41.12);
    panel_frame(cp, ui, dl);
    assert(cp.folding_out.len == 1);
    assert(find_node_idx(ui, kui_comments_panel::cmt_fold_eid(base, "c1")) >= 0);
    assert(ui.needs_redraw);

    // At +0.32s: finished folding out and removed from Open feed
    kui_ui::set_test_clock(true, 41.32);
    panel_frame(cp, ui, dl);
    assert(cp.folding_out.len == 0);
    assert(find_node_idx(ui, kui_comments_panel::cmt_fold_eid(base, "c1")) < 0);

    kui_ui::set_test_clock(false);
}

// --- 7. `@mention` Append, `/edit` Dedup, Floating Popovers, Escape Chain, Keyboard Tabs, & Close ---

fn test_mention_append_slash_dedup_floating_popovers_escape_and_close() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);

    var cp = kui_comments_panel::new("popovers-parity");
    let base = kui_comments_panel::root_eid("popovers-parity");
    let ed_id = kui_comments_panel::editor_eid(base);
    let at_id = kui_comments_panel::quick_at_eid(base);
    let edit_chip_id = kui_comments_panel::quick_edit_eid(base);
    let sort_btn = kui_comments_panel::sort_btn_eid(base);
    let sort_pop = kui_comments_panel::sort_pop_eid(base);
    let mention_pop = kui_comments_panel::mention_pop_eid(base);
    let close_btn = kui_comments_panel::close_btn_eid(base);

    panel_frame(cp, ui, dl);
    panel_frame(cp, ui, dl);

    // Sort button dimensions: 28x28
    let sb = ui.bounds_of(sort_btn);
    assert(sb.size.width >= 27.5 && sb.size.width <= 28.5);
    assert(sb.size.height >= 27.5 && sb.size.height <= 28.5);

    // Type initial draft, then open floating `@mention` popover
    ui.set_focus(ed_id, false);
    kui_ui::type_text(ui, "Please review");
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "Please review");

    assert(kui_ui::click_eid(ui, at_id));
    panel_frame(cp, ui, dl);
    kui_ui::set_test_clock(true, 50.25);
    panel_frame(cp, ui, dl);
    assert(cp.mention_picker_open);
    let mp_ni = find_node_idx(ui, mention_pop);
    assert(mp_ni >= 0);
    assert(ui.nodes[mp_ni].style.overlay_layer);
    assert(ui.nodes[mp_ni].style.position == kui_ui::Position.Absolute);
    assert(ui.nodes[mp_ni].style.has_shadow);

    // Pick `@Jonas` (index 1) -> APPENDS `" @Jonas "` cleanly and focuses editor!
    assert(kui_ui::click_eid(ui, kui_comments_panel::pick_mention_eid(base, 1)));
    panel_frame(cp, ui, dl);
    assert(!cp.mention_picker_open);
    assert(ui.is_focused(ed_id));
    assert(kui::text_value(cp.editor) == "Please review @Jonas ");

    // Click `/edit` chip -> prepends `"/edit "` and focuses editor
    assert(kui_ui::click_eid(ui, edit_chip_id));
    panel_frame(cp, ui, dl);
    assert(ui.is_focused(ed_id));
    assert(kui::text_value(cp.editor) == "/edit Please review @Jonas ");

    // Click `/edit` chip AGAIN -> MUST NOT duplicate `"/edit /edit "`!
    assert(kui_ui::click_eid(ui, edit_chip_id));
    panel_frame(cp, ui, dl);
    assert(kui::text_value(cp.editor) == "/edit Please review @Jonas ");

    // Open floating Sort popover -> verify `.overlay().absolute()` + shadow + select `EditsFirst`
    assert(kui_ui::click_eid(ui, sort_btn));
    panel_frame(cp, ui, dl);
    kui_ui::set_test_clock(true, 50.55);
    panel_frame(cp, ui, dl);
    assert(cp.sort_menu_open);
    let sp_ni = find_node_idx(ui, sort_pop);
    assert(sp_ni >= 0);
    assert(ui.nodes[sp_ni].style.overlay_layer);
    assert(ui.nodes[sp_ni].style.position == kui_ui::Position.Absolute);
    assert(ui.nodes[sp_ni].style.has_shadow);

    cp.clear_events();
    assert(kui_ui::click_eid(ui, kui_comments_panel::sort_opt_eid(base, 2)));
    panel_frame(cp, ui, dl);
    assert(!cp.sort_menu_open);
    assert(cp.sort == kui_comments_panel::CommentSort.EditsFirst);
    let sort_ev_ok = match cp.events[0] {
        SortChanged ev => ev.sort == kui_comments_panel::CommentSort.EditsFirst,
        _ => false,
    };
    assert(sort_ev_ok);

    // Escape chain while editor focused:
    // Set reply target AND open mention popover, focus editor
    assert(kui_ui::click_eid(ui, kui_comments_panel::reply_btn_eid(base, "c1")));
    panel_frame(cp, ui, dl);
    assert(kui_ui::click_eid(ui, at_id));
    panel_frame(cp, ui, dl);
    ui.set_focus(ed_id, false);
    panel_frame(cp, ui, dl);
    assert(cp.mention_picker_open && cp.has_replying_to && ui.is_focused(ed_id));

    // 1st Escape: closes mention picker
    kui_ui::press_key(ui, "Escape");
    panel_frame(cp, ui, dl);
    assert(!cp.mention_picker_open);
    assert(cp.has_replying_to);
    assert(ui.is_focused(ed_id));

    // 2nd Escape: clears reply target
    kui_ui::press_key(ui, "Escape");
    panel_frame(cp, ui, dl);
    assert(!cp.has_replying_to);
    assert(ui.is_focused(ed_id));

    // 3rd Escape: blurs editor cleanly
    kui_ui::press_key(ui, "Escape");
    panel_frame(cp, ui, dl);
    assert(!ui.is_focused(ed_id));

    // Keyboard tab arrow navigation (`Right` / `End` / `Home`)
    ui.set_focus(kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.Open), true);
    kui_ui::press_key(ui, "ArrowRight");
    panel_frame(cp, ui, dl);
    assert(cp.filter == kui_comments_panel::CommentFilter.Resolved);
    kui_ui::press_key(ui, "End");
    panel_frame(cp, ui, dl);
    assert(cp.filter == kui_comments_panel::CommentFilter.All);
    kui_ui::press_key(ui, "Home");
    panel_frame(cp, ui, dl);
    assert(cp.filter == kui_comments_panel::CommentFilter.Open);

    // Header close button emits `CloseRequested` + floating `pro_timed_toast`
    cp.clear_events();
    assert(kui_ui::click_eid(ui, close_btn));
    panel_frame(cp, ui, dl);
    assert(cp.events.len == 1);
    let close_ok = match cp.events[0] {
        CloseRequested => true,
        _ => false,
    };
    assert(close_ok);
    assert(cp.toast_msg == "Close requested");
    let toast_ni = find_node_idx(ui, kui_comments_panel::toast_eid(base));
    assert(toast_ni >= 0);
    assert(ui.nodes[toast_ni].style.overlay_layer);

    kui_ui::set_test_clock(false);
}

// --- 8. Loading Skeleton, Empty State CTA Restore, & Reduced Motion ---

fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);

    // Loading state
    var cp_load = kui_comments_panel::new("load-panel").with_loading(true);
    let base_l = kui_comments_panel::root_eid("load-panel");
    panel_frame(cp_load, ui, dl);
    assert(find_node_idx(ui, kui_comments_panel::loading_card_eid(base_l)) >= 0);
    let root_l_ni = find_node_idx(ui, base_l);
    assert(root_l_ni >= 0 && ui.nodes[root_l_ni].style.busy);
    assert(ui.needs_redraw);

    // Reduced motion disables loading shimmer RAF
    ui.reduced_motion = true;
    panel_frame(cp_load, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Empty state & restore CTA
    var cp_empty = kui_comments_panel::new("empty-panel").with_empty(true);
    let base_e = kui_comments_panel::root_eid("empty-panel");
    panel_frame(cp_empty, ui, dl);
    assert(find_node_idx(ui, kui_comments_panel::empty_card_eid(base_e)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No comments yet"));
    assert(kui_ui::click_eid(ui, kui_comments_panel::restore_comments_eid(base_e)));
    panel_frame(cp_empty, ui, dl);
    assert(!cp_empty.empty);
    assert(find_node_idx(ui, kui_comments_panel::card_eid(base_e)) >= 0);

    // Reduced motion: `/edit` applies immediately & resolve skips fold-out delay
    ui.reduced_motion = true;
    var cp_rm = kui_comments_panel::new("rm-panel");
    let base_rm = kui_comments_panel::root_eid("rm-panel");
    panel_frame(cp_rm, ui, dl);
    panel_frame(cp_rm, ui, dl);

    assert(kui_ui::click_eid(ui, kui_comments_panel::run_edit_eid(base_rm, "c2")));
    panel_frame(cp_rm, ui, dl);
    let c2_idx = cp_rm.find_comment_idx("c2");
    assert(c2_idx >= 0);
    assert(cp_rm.comments[c2_idx].applied);
    assert(!cp_rm.comments[c2_idx].running);

    assert(kui_ui::click_eid(ui, kui_comments_panel::resolve_btn_eid(base_rm, "c1")));
    panel_frame(cp_rm, ui, dl);
    assert(cp_rm.folding_out.len == 0);
    assert(find_node_idx(ui, kui_comments_panel::cmt_fold_eid(base_rm, "c1")) < 0);

    ui.reduced_motion = false;
    kui_ui::set_test_clock(false);
}

// --- 9. Desktop 1280 & Mobile 390 Layout + Shadow + Pill Container Verification ---

fn test_desktop_1280_and_mobile_390_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);

    var cp = kui_comments_panel::new("layout-panel");
    let base = kui_comments_panel::root_eid("layout-panel");
    let card_id = kui_comments_panel::card_eid(base);
    let strip_id = kui_comments_panel::tab_strip_eid(base);

    // Desktop 1280x760
    panel_frame(cp, ui, dl, 1280.0, 760.0);
    panel_frame(cp, ui, dl, 1280.0, 760.0);
    assert(cp.measured_width >= 380.0);

    let card_ni = find_node_idx(ui, card_id);
    assert(card_ni >= 0);
    assert(ui.nodes[card_ni].style.has_shadow);

    let desk_card = ui.bounds_of(card_id);
    assert(desk_card.size.width >= 390.0 && desk_card.size.width <= 396.5);
    assert(desk_card.origin.x > 400.0 && desk_card.origin.x + desk_card.size.width < 900.0);

    // Outer filter pill container encloses all 3 tabs
    let strip_b = ui.bounds_of(strip_id);
    let t0_b = ui.bounds_of(kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.Open));
    let t2_b = ui.bounds_of(kui_comments_panel::tab_eid(base, kui_comments_panel::CommentFilter.All));
    assert(strip_b.size.width > 120.0);
    assert(t0_b.origin.x >= strip_b.origin.x && t2_b.origin.x + t2_b.size.width <= strip_b.origin.x + strip_b.size.width + 0.5);

    // Mobile 390x844 (compact < 380px)
    panel_frame(cp, ui, dl, 390.0, 844.0);
    panel_frame(cp, ui, dl, 390.0, 844.0);
    assert(cp.measured_width < 380.0);

    let mob_card = ui.bounds_of(card_id);
    assert(mob_card.origin.x >= 0.0);
    assert(mob_card.origin.x + mob_card.size.width <= 390.5);
    assert(mob_card.size.width >= 340.0 && mob_card.size.width <= 368.0);

    // Right-side controls & send button stay inside mobile card bounds
    let mob_res = ui.bounds_of(kui_comments_panel::resolve_btn_eid(base, "c1"));
    let mob_send = ui.bounds_of(kui_comments_panel::send_btn_eid(base));
    assert(mob_res.size.width > 0.0 && mob_res.origin.x + mob_res.size.width <= mob_card.origin.x + mob_card.size.width + 0.5);
    assert(mob_send.size.width > 0.0 && mob_send.origin.x + mob_send.size.width <= mob_card.origin.x + mob_card.size.width + 0.5);

    // Floating sort popover fits inside 390px mobile viewport
    assert(kui_ui::click_eid(ui, kui_comments_panel::sort_btn_eid(base)));
    panel_frame(cp, ui, dl, 390.0, 844.0);
    kui_ui::set_test_clock(true, 70.25);
    panel_frame(cp, ui, dl, 390.0, 844.0);
    let mob_pop = ui.bounds_of(kui_comments_panel::sort_pop_eid(base));
    assert(mob_pop.size.width > 120.0);
    assert(mob_pop.origin.x >= 0.0 && mob_pop.origin.x + mob_pop.size.width <= 390.5);

    kui_ui::set_test_clock(false);
}

// --- 10. Demo Session Isolation (`previews[16]` + per-slot unique editor ID) ---

fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui_ui::set_test_clock(true, 80.0);

    demo_frame(ui0, dl0);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    demo_frame(ui1, dl1);

    let base0 = kui_comments_panel::root_eid("comments-panel");
    let base1 = kui_comments_panel::root_eid("comments-panel-1");
    let ed0 = kui_comments_panel::editor_eid(base0);
    let ed1 = kui_comments_panel::editor_eid(base1);
    assert(ed0 != ed1);

    // Mutate slot 0: switch to All, type & submit a new comment
    assert(kui_ui::click_eid(ui0, kui_comments_panel::tab_eid(base0, kui_comments_panel::CommentFilter.All)));
    demo_frame(ui0, dl0);
    ui0.set_focus(ed0, false);
    kui_ui::type_text(ui0, "Slot zero exclusive note");
    demo_frame(ui0, dl0);
    kui_ui::press_key(ui0, "Return");
    demo_frame(ui0, dl0);
    // Let entering `pro_fold` unfold the newly inserted comment
    demo_frame(ui0, dl0);
    kui_ui::set_test_clock(true, 80.35);
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "exclusive"));

    // Slot 1 MUST remain completely untouched!
    demo_frame(ui1, dl1);
    assert(!kui_ui::drawlist_has_text(dl1, "exclusive"));
    assert(kui_comments_panel::previews[0].comments.len == 5);
    assert(kui_comments_panel::previews[1].comments.len == 4);
    assert(kui_comments_panel::previews[0].filter == kui_comments_panel::CommentFilter.All);
    assert(kui_comments_panel::previews[1].filter == kui_comments_panel::CommentFilter.Open);

    // Dark mode + bilingual smoke check
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui1);
    ui1.chinese = true;
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "评论"));
    assert(kui_ui::drawlist_has_text(dl1, "待处理"));
    ui1.chinese = false;
    kui::reset_theme();
    kui_ui::set_test_clock(false);
}
