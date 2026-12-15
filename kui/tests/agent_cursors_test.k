// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `agent-cursors`:
//   1. Port of Rust test 1: `accept_suggestion_splices_text_and_shifts_later_offsets` (+ UTF-8 & unknown id)
//   2. Port of Rust test 2: `follow_accept_and_resolve_update_collaborative_state` (+ typed event payloads)
//   3. Comment reply-then-collapse fix (dynamic replies list + independent open/resolved booleans)
//   4. Dynamic `accept_all` count toast (`"N suggestions accepted"`) + Coder pointer fallback to `s-date`
//   5. Data-driven document blocks (no 10 hardcoded blocks), full untruncated copy, `writer_dimmed` on `"brief"`,
//      strikethrough + `border_b(2.0)` underline, dynamic `DocBlockKind.Table` rows, same-frame uncapped `+ Add deliverable`
//   6. Real gliding pointer springs (`GlidingPointerState` intermediate x/y/alpha frames), letter-by-letter `"Nov 10"` typing,
//      `pro_spring_f32` on `hero_w`, header avatar tooltips (`face-tip-{aid}`), `"All accepted"` `pro_check_draw`,
//      floating `pro_timed_toast` auto-dismissal even when `live_demo == false`
//   7. Keyboard (`Escape`, `Return`/`Space`, `ArrowRight`/`ArrowLeft`) & ARIA roles
//   8. `loading` skeleton, `empty` state + restore, reduced motion (`ui.reduced_motion` + `kui::disabled_motion()`)
//   9. Responsive Desktop 1280px & Mobile 390px layout (transparent root `w_full().max_w(700.0)`, zero overflow), Dark mode, ZH i18n
//  10. Session-isolated `demo(ui)` (`previews[16]` indexed by `ui.preview_slot` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_cursors;

fn ac_frame(
    ac: kui_agent_cursors::AgentCursors&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 900.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ac.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 900.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_cursors::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_idx(ui, id) >= 0
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

// 1. Direct port of Rust `accept_suggestion_splices_text_and_shifts_later_offsets`
fn test_accept_suggestion_splices_text_and_shifts_later_offsets() {
    var blocks: kui_agent_cursors::DocBlock[..16] = [];
    blocks.push(kui_agent_cursors::doc_block_new(
        "b1",
        kui_agent_cursors::DocBlockKind.Paragraph,
        "Teams lose about 40% of their week to long meetings.",
    ).with_text_zh("静态中文备份"));

    var sugs: kui_agent_cursors::DocSuggestion[..16] = [];
    sugs.push(kui_agent_cursors::doc_suggestion_new("s1", "researcher", "b1", 11, "about 40%", "38%"));
    sugs.push(kui_agent_cursors::doc_suggestion_new("s2", "writer", "b1", 38, "long", "status"));

    let next_blocks, next_sugs = kui_agent_cursors::accept_suggestion(blocks, sugs, "s1");
    assert(next_blocks.len == 1);
    assert(next_blocks[0].text == "Teams lose 38% of their week to long meetings.");
    // Static translation cleared once spliced, matching Rust
    assert(!next_blocks[0].has_text_zh);
    assert(next_sugs.len == 1);
    // "about 40%" (9 chars) -> "38%" (3 chars), delta = -6, so 38 -> 32
    assert(next_sugs[0].at == 32);

    let final_blocks, final_sugs = kui_agent_cursors::accept_suggestion(next_blocks, next_sugs, "s2");
    assert(final_blocks[0].text == "Teams lose 38% of their week to status meetings.");
    assert(final_sugs.len == 0);

    // Unknown suggestion id is a clean no-op
    let noop_b, noop_s = kui_agent_cursors::accept_suggestion(blocks, sugs, "missing-id");
    assert(noop_b[0].text == blocks[0].text);
    assert(noop_s.len == 2);
}

// 2. Direct port of Rust `follow_accept_and_resolve_update_collaborative_state`
fn test_follow_accept_and_resolve_update_collaborative_state() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("test-agent-cursors");
    assert(ac.suggestions().len == 2);
    assert(ac.comments().len == 1);
    let _, has_fol0 = ac.following();
    assert(!has_fol0);

    ac.toggle_follow("coder");
    let fol1, has_fol1 = ac.following();
    assert(has_fol1 && fol1 == "coder");
    assert(ac.events().len == 1);
    match ac.events()[0] {
        FollowChanged ev => { assert(ev.has_agent && ev.agent_id == "coder"); },
        _ => { assert(false); },
    }

    assert(ac.accept_one("s-num"));
    assert(ac.suggestions().len == 1);
    assert(find(ac.blocks()[1].text, "38%") >= 0);
    assert(find(ac.blocks()[1].text, "about 40%") < 0);
    assert(ac.toast_message() == "Suggestion accepted");
    match ac.events()[1] {
        AcceptSuggestion ev => { assert(ev.suggestion.id == "s-num"); },
        _ => { assert(false); },
    }

    assert(ac.resolve_comment("c-date"));
    assert(ac.comments().len == 0);
    assert(ac.toast_message() == "Comment resolved");
    match ac.events()[2] {
        ResolveComment ev => { assert(ev.comment.id == "c-date" && ev.comment.resolved); },
        _ => { assert(false); },
    }

    // Dynamic count toast when 1 remaining suggestion is accepted via accept_all!
    let remaining = ac.accept_all();
    assert(remaining == 1);
    assert(ac.suggestions().len == 0);
    assert(find(ac.blocks()[5].text, "Nov 10") >= 0);
    assert(ac.toast_message() == "1 suggestions accepted");
    match ac.events()[3] {
        AcceptAll ev => { assert(ev.count == 1); },
        _ => { assert(false); },
    }
}

// 3. Comment reply-then-collapse bug fix + dynamic multi-reply list + resolve
fn test_comment_reply_then_collapse_and_resolve() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-cmt").with_live_demo(false);
    let base = kui_ui::eid_hash("ac-cmt");
    let pin_id = kui_agent_cursors::cmt_pin_eid(base, "c-date");
    let fold_id = kui_agent_cursors::cmt_fold_eid(base, "c-date");
    let reply_id = kui_agent_cursors::cmt_reply_eid(base, "c-date");
    let res_id = kui_agent_cursors::cmt_res_eid(base, "c-date");
    let open_id = kui_agent_cursors::cmt_open_eid(base, "c-date");

    ac_frame(ac, ui, dl);
    assert(!ac.comments()[0].open);
    assert(has_node_eid(ui, pin_id));
    assert(!has_node_eid(ui, open_id));

    // Open comment card by clicking pin
    click_eid(ui, pin_id);
    ac_frame(ac, ui, dl);
    assert(ac.comments()[0].open);
    assert(has_node_eid(ui, open_id));

    // Post 2 replies via Reply button -> dynamic replies list grows, stays open
    click_eid(ui, reply_id);
    ac_frame(ac, ui, dl);
    assert(ac.comments()[0].open);
    assert(ac.comments()[0].replies.len == 1);
    assert(kui_ui::drawlist_has_text(dl, "You: Use \"Nov 3\" everywhere"));

    click_eid(ui, reply_id);
    ac_frame(ac, ui, dl);
    assert(ac.comments()[0].replies.len == 2);

    // CRITICAL AUDIT FIX: Clicking Collapse AFTER replying must collapse and STAY collapsed!
    click_eid(ui, fold_id);
    ac_frame(ac, ui, dl);
    assert(!ac.comments()[0].open);
    assert(ac.comments()[0].replies.len == 2);
    assert(!has_node_eid(ui, open_id));
    assert(has_node_eid(ui, pin_id));

    // Render another frame to confirm it never re-opens on its own
    ac_frame(ac, ui, dl);
    assert(!ac.comments()[0].open);
    assert(!has_node_eid(ui, open_id));

    // Re-open pin -> replies remain intact, then resolve
    click_eid(ui, pin_id);
    ac_frame(ac, ui, dl);
    assert(ac.comments()[0].open);
    assert(ac.comments()[0].replies.len == 2);

    click_eid(ui, res_id);
    ac_frame(ac, ui, dl);
    assert(ac.comments().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Comment resolved"));
}

// 4. Dynamic accept_all count toast (2, 1, 3) + Coder pointer fallback to s-date suggestion
fn test_dynamic_accept_all_toast_and_coder_pointer_fallback() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Case A: Default 2 suggestions -> Accept all shows "2 suggestions accepted" + "All accepted" + check draw
    var ac2 = kui_agent_cursors::new("ac-all2").with_live_demo(false);
    let b2 = kui_ui::eid_hash("ac-all2");
    ac_frame(ac2, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "2 suggestions"));
    click_eid(ui, kui_agent_cursors::accept_all_eid(b2));
    ac_frame(ac2, ui, dl);
    assert(ac2.suggestions().len == 0);
    assert(ac2.toast_message() == "2 suggestions accepted");
    assert(kui_ui::drawlist_has_text(dl, "2 suggestions accepted"));
    assert(kui_ui::drawlist_has_text(dl, "All accepted"));
    assert(has_node_eid(ui, kui_agent_cursors::accept_all_chk_eid(b2)));

    // Case B: Custom 3 suggestions -> Accept all shows "3 suggestions accepted"
    var ac3 = kui_agent_cursors::new("ac-all3").with_live_demo(false);
    var s3: kui_agent_cursors::DocSuggestion[..16] = [];
    s3.push(kui_agent_cursors::doc_suggestion_new("sa", "researcher", "why", 11, "about 40%", "38%"));
    s3.push(kui_agent_cursors::doc_suggestion_new("sb", "writer", "launch-week", 0, "Launch", "Ship"));
    s3.push(kui_agent_cursors::doc_suggestion_new("sc", "coder", "rollout-code", 52, "second week of November", "Nov 10"));
    ac3 = ac3.with_suggestions(s3);
    let cnt3 = ac3.accept_all();
    assert(cnt3 == 3);
    assert(ac3.toast_message() == "3 suggestions accepted");

    // Case C: Clicking Coder pointer pill: comment -> fallback to s-date suggestion -> fallback to follow
    var ui2 = kui_ui::Ui { .. };
    var dl2 = kui_ui::DrawList { .. };
    kui::init(ui2);
    ui2.reduced_motion = true;
    var ac_ptr = kui_agent_cursors::new("ac-ptr").with_live_demo(false);
    let bp = kui_ui::eid_hash("ac-ptr");
    let coder_pill = kui_agent_cursors::ptr_pill_eid(bp, "coder");

    ac_frame(ac_ptr, ui2, dl2);
    // 1st click on Coder pill opens c-date comment
    click_eid(ui2, coder_pill);
    ac_frame(ac_ptr, ui2, dl2);
    assert(ac_ptr.comments()[0].open);

    // Resolve c-date comment
    assert(ac_ptr.resolve_comment("c-date"));
    ac_frame(ac_ptr, ui2, dl2);
    assert(ac_ptr.comments().len == 0);

    // 2nd click on Coder pill MUST fall back to opening s-date suggestion popover!
    click_eid(ui2, coder_pill);
    ac_frame(ac_ptr, ui2, dl2);
    assert(has_node_eid(ui2, kui_agent_cursors::sug_popover_eid(bp)));
    assert(kui_ui::drawlist_has_text(dl2, "Matches the launch calendar date format."));

    // Accept s-date through popover Accept button
    click_eid(ui2, kui_agent_cursors::sug_accept_eid(bp));
    ac_frame(ac_ptr, ui2, dl2);
    assert(ac_ptr.suggestions().len == 1);
    assert(find(ac_ptr.blocks()[5].text, "Nov 10") >= 0);

    // 3rd click on Coder pill (no comment, no coder suggestion left) toggles follow on "coder"
    click_eid(ui2, coder_pill);
    ac_frame(ac_ptr, ui2, dl2);
    let fol_id, has_fol = ac_ptr.following();
    assert(has_fol && fol_id == "coder");
}

// 5. Data-driven blocks, untruncated copy, writer_dimmed, border_b(2.0), uncapped same-frame + Add deliverable
fn test_data_driven_blocks_copy_styling_and_table() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-data").with_live_demo(false);
    let base = kui_ui::eid_hash("ac-data");

    ac_frame(ac, ui, dl);
    // Full untruncated copy ("work", "nobody", "write", "one.")
    assert(kui_ui::drawlist_has_text(dl, "work"));
    assert(kui_ui::drawlist_has_text(dl, "nobody"));
    assert(kui_ui::drawlist_has_text(dl, "write"));
    assert(kui_ui::drawlist_has_text(dl, "one."));

    // Writer NOT dimmed initially -> "brief" wrapper has tinted highlight bg and strikethrough child
    let t_idx0 = find_node_idx(ui, kui_agent_cursors::title_target_eid(base, 0));
    assert(t_idx0 >= 0);
    assert(!ui.nodes[t_idx0].style.bg.is_transparent());

    // Suggestion chip inserted span uses exact border_b(2.0)
    let sug0_idx = find_node_idx(ui, kui_agent_cursors::sug_eid(base, "s-num"));
    assert(sug0_idx >= 0);
    var found_b2 = false;
    var c_idx = ui.nodes[sug0_idx].first_child;
    while c_idx >= 0 {
        if abs(ui.nodes[c_idx].style.border_widths.bottom - 2.0) < 0.01 {
            found_b2 = true;
        }
        c_idx = ui.nodes[c_idx].next_sibling;
    }
    assert(found_b2);

    // Follow "coder" -> writer_dimmed == true -> "brief" highlight bg & strikethrough cleared!
    ac.toggle_follow("coder");
    ac_frame(ac, ui, dl);
    let t_idx1 = find_node_idx(ui, kui_agent_cursors::title_target_eid(base, 0));
    assert(t_idx1 >= 0);
    assert(ui.nodes[t_idx1].style.bg.is_transparent());

    // Real data-driven custom blocks (heading + paragraph + dynamic DocBlockKind.Table)
    var custom_blks: kui_agent_cursors::DocBlock[..16] = [];
    custom_blks.push(kui_agent_cursors::doc_block_new("h1", kui_agent_cursors::DocBlockKind.Heading, "Custom Spec"));
    custom_blks.push(kui_agent_cursors::doc_block_new("p1", kui_agent_cursors::DocBlockKind.Paragraph, "Totally data-driven prose block."));
    var tbl_rows: kui_agent_cursors::TableRow[..8] = [];
    var hdr_cells: kui_agent_cursors::TableCell[..6] = [];
    hdr_cells.push(kui_agent_cursors::table_cell_new("Metric"));
    hdr_cells.push(kui_agent_cursors::table_cell_new("Value"));
    hdr_cells.push(kui_agent_cursors::table_cell_new("Owner"));
    tbl_rows.push(kui_agent_cursors::table_row_new(hdr_cells));
    var r1_cells: kui_agent_cursors::TableCell[..6] = [];
    r1_cells.push(kui_agent_cursors::table_cell_new("Latency"));
    r1_cells.push(kui_agent_cursors::table_cell_new("18ms").with_tone(kui_agent_cursors::CellTone.Green));
    r1_cells.push(kui_agent_cursors::table_cell_new("Ops"));
    tbl_rows.push(kui_agent_cursors::table_row_new(r1_cells));
    custom_blks.push(
        kui_agent_cursors::doc_block_new("t1", kui_agent_cursors::DocBlockKind.Table, "")
            .with_rows(tbl_rows),
    );

    var empty_sugs: kui_agent_cursors::DocSuggestion[..16] = [];
    var ac_custom = kui_agent_cursors::new("ac-custom")
        .with_title("Custom / Spec")
        .with_blocks(custom_blks)
        .with_suggestions(empty_sugs)
        .with_live_demo(false);
    ac_frame(ac_custom, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Custom Spec"));
    assert(kui_ui::drawlist_has_text(dl, "Totally data-driven prose block."));
    assert(kui_ui::drawlist_has_text(dl, "Latency"));
    assert(kui_ui::drawlist_has_text(dl, "18ms"));
    assert(!kui_ui::drawlist_has_text(dl, "Pulse 2.0"));

    // Table tab: same-frame `+ Add deliverable` & NOT capped at 3 rows!
    var ac_tbl = kui_agent_cursors::new("ac-tbl").with_active_tab("table").with_live_demo(false);
    let bt = kui_ui::eid_hash("ac-tbl");
    ac_frame(ac_tbl, ui, dl);
    assert(ac_tbl.table_rows().len == 4);

    // Click `+ Add deliverable` 5 times -> must render immediately on the same frame and reach 9 rows!
    var add_i: i64 = 0;
    while add_i < 5 {
        click_eid(ui, kui_agent_cursors::add_table_row_eid(bt));
        ac_frame(ac_tbl, ui, dl);
        let expected_idx = 4 + add_i;
        assert(ac_tbl.table_rows().len == expected_idx + 1);
        assert(kui_ui::drawlist_has_text(dl, str("Launch checklist #", expected_idx)));
        add_i += 1;
    }
    assert(ac_tbl.table_rows().len == 9);
}

// 6. Real gliding pointer springs (intermediate x/y/alpha), letter-by-letter typing, tooltips & timed toast
fn test_gliding_pointers_typing_tooltips_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-motion");
    let base = kui_ui::eid_hash("ac-motion");
    let writer_ptr = kui_agent_cursors::ptr_eid(base, "writer");
    let designer_ptr = kui_agent_cursors::ptr_eid(base, "designer");

    // Frame 0 (elapsed = 0.0): phase_slot = 0, typed_step = 0 -> "No"
    ac_frame(ac, ui, dl);
    assert(ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "No"));
    let w_idx0 = find_node_idx(ui, writer_ptr);
    let d_idx0 = find_node_idx(ui, designer_ptr);
    assert(w_idx0 >= 0 && d_idx0 >= 0);
    let wx0 = ui.nodes[w_idx0].style.inset_left;
    let dy0 = ui.nodes[d_idx0].style.inset_top;
    assert(abs(wx0 - 258.0) < 0.5);

    // Letter-by-letter typing on "Nov 10": elapsed = 0.9s -> typed_step = 3 -> "Nov"
    kui_ui::set_test_clock(true, 100.9);
    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Nov"));

    // elapsed = 1.7s -> typed_step = 6 -> full "Nov 10"
    kui_ui::set_test_clock(true, 101.7);
    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Nov 10"));

    // Cross phase_slot 0 -> 1 at elapsed = 2.85s: Writer target jumps 258 -> 272, Designer x/y changes
    kui_ui::set_test_clock(true, 102.85);
    ac_frame(ac, ui, dl);
    let wx_start = ui.nodes[find_node_idx(ui, writer_ptr)].style.inset_left;
    assert(wx_start < 260.0);

    // 140ms into the 560ms glide: MUST be strictly intermediate (gliding, NOT teleporting!)
    kui_ui::set_test_clock(true, 102.99);
    ac_frame(ac, ui, dl);
    let wx_mid = ui.nodes[find_node_idx(ui, writer_ptr)].style.inset_left;
    let dy_mid = ui.nodes[find_node_idx(ui, designer_ptr)].style.inset_top;
    assert(wx_mid > 259.5 && wx_mid < 270.5);
    assert(dy_mid > dy0 + 0.3);

    // 1.0s later: settles cleanly near 272.0
    kui_ui::set_test_clock(true, 103.99);
    ac_frame(ac, ui, dl);
    let wx_end = ui.nodes[find_node_idx(ui, writer_ptr)].style.inset_left;
    assert(abs(wx_end - 272.0) < 0.6);

    // Follow "coder" -> writer pointer alpha glides smoothly toward 0.22 (intermediate frame < 0.95 && > 0.25)
    ac.toggle_follow("coder");
    ac_frame(ac, ui, dl);
    kui_ui::set_test_clock(true, 104.05);
    ac_frame(ac, ui, dl);
    let w_alpha_mid = ui.nodes[find_node_idx(ui, writer_ptr)].style.opacity;
    assert(w_alpha_mid < 0.95 && w_alpha_mid > 0.25);

    // Header avatar hover tooltip (`face-tip-writer`) with animated spring presence
    let writer_face = kui_agent_cursors::face_eid(base, "writer");
    hover_eid(ui, writer_face);
    kui_ui::set_test_clock(true, 104.10);
    ac_frame(ac, ui, dl);
    assert(has_node_eid(ui, kui_agent_cursors::face_tip_eid(base, "writer")));
    kui_ui::set_test_clock(true, 104.18);
    ac_frame(ac, ui, dl);
    let tip_idx = find_node_idx(ui, kui_agent_cursors::face_tip_eid(base, "writer"));
    assert(tip_idx >= 0);
    assert(ui.nodes[tip_idx].style.opacity > 0.15);
    assert(kui_ui::drawlist_has_text(dl, "Renaming"));

    // Move mouse away -> tooltip fades out and unmounts
    move_mouse(ui, 5.0, 5.0);
    kui_ui::set_test_clock(true, 104.22);
    ac_frame(ac, ui, dl);
    kui_ui::set_test_clock(true, 104.60);
    ac_frame(ac, ui, dl);
    assert(!has_node_eid(ui, kui_agent_cursors::face_tip_eid(base, "writer")));

    // Floating timed toast MUST auto-dismiss even when `live_demo == false`!
    var ui_t = kui_ui::Ui { .. };
    var dl_t = kui_ui::DrawList { .. };
    kui::init(ui_t);
    ui_t.reduced_motion = false;
    kui_ui::set_test_clock(true, 200.0);
    var ac_t = kui_agent_cursors::new("ac-toast").with_live_demo(false);
    let bt = kui_ui::eid_hash("ac-toast");
    ac_frame(ac_t, ui_t, dl_t);
    assert(ac_t.accept_one("s-num"));
    kui_ui::set_test_clock(true, 200.5);
    ac_frame(ac_t, ui_t, dl_t);
    assert(has_node_eid(ui_t, kui_agent_cursors::toast_eid(bt)));
    assert(ui_t.needs_redraw); // pro_timed_toast drives RAF even with live_demo == false!

    kui_ui::set_test_clock(true, 203.0); // past 2.60s auto-dismiss window
    ac_frame(ac_t, ui_t, dl_t);
    assert(!has_node_eid(ui_t, kui_agent_cursors::toast_eid(bt)));
}

// 7. Keyboard navigation (`Escape`, `Return`/`Space`, `ArrowRight`/`ArrowLeft`) & ARIA roles
fn test_keyboard_and_a11y() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-kbd").with_live_demo(false);
    let base = kui_ui::eid_hash("ac-kbd");
    let sug0_id = kui_agent_cursors::sug_eid(base, "s-num");
    let doc_tab_id = kui_agent_cursors::tab_eid(base, "doc");

    ac_frame(ac, ui, dl);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.TabList) == 1);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Tab) == 2);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Heading) >= 3);

    // Focus suggestion chip + Return opens popover; Escape closes it
    ui.set_focus(sug0_id, true);
    press_key(ui, "Return");
    ac_frame(ac, ui, dl);
    assert(has_node_eid(ui, kui_agent_cursors::sug_popover_eid(base)));

    press_key(ui, "Escape");
    ac_frame(ac, ui, dl);
    assert(!has_node_eid(ui, kui_agent_cursors::sug_popover_eid(base)));

    // Focus Doc tab + ArrowRight switches to Table tab; ArrowLeft switches back
    ui.set_focus(doc_tab_id, true);
    press_key(ui, "ArrowRight");
    ac_frame(ac, ui, dl);
    assert(ac.active_tab() == "table");
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Table) == 1);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Row) == 4);

    press_key(ui, "ArrowLeft");
    ac_frame(ac, ui, dl);
    assert(ac.active_tab() == "doc");
}

// 8. Loading skeleton, empty state + restore, and reduced motion (`ui.reduced_motion` & `disabled_motion()`)
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Loading state
    var ac_load = kui_agent_cursors::new("ac-load").with_loading(true);
    let bl = kui_ui::eid_hash("ac-load");
    assert(ac_load.loading());
    ac_frame(ac_load, ui, dl);
    assert(has_node_eid(ui, kui_agent_cursors::loading_eid(bl)));
    assert(ui.needs_redraw);

    // Global `disabled_motion()` stops RAF during loading & snaps pointers
    kui::theme_global_mut().reduced_motion = true;
    defer { kui::theme_global_mut().reduced_motion = false; }
    ac_frame(ac_load, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state + "Load launch brief" restore button
    var ac_empty = kui_agent_cursors::new("ac-empty").with_empty(true);
    let be = kui_ui::eid_hash("ac-empty");
    assert(ac_empty.empty());
    ac_frame(ac_empty, ui, dl);
    assert(has_node_eid(ui, kui_agent_cursors::empty_eid(be)));
    assert(kui_ui::drawlist_has_text(dl, "Empty document"));
    assert(kui_ui::drawlist_has_text(dl, "Load launch brief"));

    click_eid(ui, kui_agent_cursors::restore_doc_eid(be));
    ac_frame(ac_empty, ui, dl);
    assert(!ac_empty.empty());
    assert(!has_node_eid(ui, kui_agent_cursors::empty_eid(be)));
    assert(kui_ui::drawlist_has_text(dl, "Rollout"));
}

// 9. Responsive Desktop 1280px & Mobile 390px layout, Dark mode, and ZH i18n
fn test_responsive_dark_and_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-resp").with_live_demo(false);
    let base = kui_ui::eid_hash("ac-resp");

    // Desktop 1280px: transparent root, sheet width == 700.0
    ac_frame(ac, ui, dl, 1280.0, 900.0);
    let root_idx = find_node_idx(ui, base);
    assert(root_idx >= 0);
    assert(ui.nodes[root_idx].style.bg.is_transparent());
    let desk_sheet = ui.bounds_of(kui_agent_cursors::sheet_eid(base));
    assert(abs(desk_sheet.size.width - 700.0) < 1.0);

    // Mobile 390px: sheet fits within 390px with ZERO horizontal overflow and Accept all stays inside!
    ac_frame(ac, ui, dl, 390.0, 844.0);
    let mob_sheet = ui.bounds_of(kui_agent_cursors::sheet_eid(base));
    assert(mob_sheet.size.width > 300.0 && mob_sheet.size.width <= 390.5);
    assert(mob_sheet.origin.x >= -0.5 && (mob_sheet.origin.x + mob_sheet.size.width) <= 390.5);
    let mob_accept = ui.bounds_of(kui_agent_cursors::accept_all_eid(base));
    assert(mob_accept.size.width > 30.0 && (mob_accept.origin.x + mob_accept.size.width) <= 390.5);

    // Dark mode renders hero dark radial glow cleanly
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    ac_frame(ac, ui, dl, 1280.0, 900.0);
    let hero_idx = find_node_idx(ui, kui_agent_cursors::hero_card_eid(base, 2));
    assert(hero_idx >= 0);
    // In dark mode with reduced motion, hero card has radial glow child + play icon child (>= 2 children)
    assert(ui.nodes[hero_idx].child_count >= 2);

    // Chinese i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    ui.dark_mode = false;
    ui.chinese = true;
    ac_frame(ac, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "产品 / 发布简报"));
    assert(kui_ui::drawlist_has_text(dl, "文档"));
    assert(kui_ui::drawlist_has_text(dl, "表格"));
    assert(kui_ui::drawlist_has_text(dl, "全部采纳"));
    assert(kui_ui::drawlist_has_text(dl, "上线排期"));
    assert(kui_ui::drawlist_has_text(dl, "本次交付"));
}

// 10. Session-isolated `demo(ui)` (`previews[16]` indexed by `ui.preview_slot` + `begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    let base0 = kui_ui::eid_hash("agent-cursors");
    let base1 = kui_ui::eid_hash("agent-cursors-1");

    // Mutate slot 0: accept all & switch to Table tab
    click_eid(ui0, kui_agent_cursors::accept_all_eid(base0));
    demo_frame(ui0, dl0);
    click_eid(ui0, kui_agent_cursors::tab_eid(base0, "table"));
    demo_frame(ui0, dl0);

    // Slot 1 remains completely untouched (Doc view + 2 suggestions pending)
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "All accepted"));
    assert(has_node_eid(ui0, kui_agent_cursors::tbl_root_eid(base0)));
    assert(kui_ui::drawlist_has_text(dl1, "2 suggestions"));
    assert(!has_node_eid(ui1, kui_agent_cursors::tbl_root_eid(base1)));
}

// 11. Direct chip clicks (zero pill occlusion), animated first popover open, reject flow, table pointer glide & builders
fn test_suggestion_chip_clicks_reject_table_glide_and_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 300.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_cursors::new("ac-pop").with_live_demo(false);
    let base = kui_ui::eid_hash("ac-pop");

    // Frame 0 initializes popover presence closed at 0.0
    ac_frame(ac, ui, dl);
    assert(!has_node_eid(ui, kui_agent_cursors::sug_popover_eid(base)));

    // Direct click on s-num chip opens popover with smooth animated opacity (0 < alpha < 1)
    click_eid(ui, kui_agent_cursors::sug_eid(base, "s-num"));
    kui_ui::set_test_clock(true, 300.0);
    ac_frame(ac, ui, dl);
    kui_ui::set_test_clock(true, 300.06);
    ac_frame(ac, ui, dl);
    let pop_idx = find_node_idx(ui, kui_agent_cursors::sug_popover_eid(base));
    assert(pop_idx >= 0);
    assert(ui.nodes[pop_idx].style.opacity > 0.1 && ui.nodes[pop_idx].style.opacity < 0.99);

    // Let popover settle, then click Reject -> preserves "about 40%", removes suggestion, emits RejectSuggestion
    kui_ui::set_test_clock(true, 300.40);
    ac_frame(ac, ui, dl);
    click_eid(ui, kui_agent_cursors::sug_reject_eid(base));
    ac_frame(ac, ui, dl);
    assert(ac.suggestions().len == 1);
    assert(find(ac.blocks()[1].text, "about 40%") >= 0);
    assert(ac.events().len == 1);
    match ac.events()[0] {
        RejectSuggestion ev => { assert(ev.suggestion.id == "s-num"); },
        _ => { assert(false); },
    }

    // Direct click on s-date code suggestion chip opens its popover cleanly
    kui_ui::set_test_clock(true, 300.80);
    ac_frame(ac, ui, dl);
    click_eid(ui, kui_agent_cursors::sug_eid(base, "s-date"));
    kui_ui::set_test_clock(true, 301.20);
    ac_frame(ac, ui, dl);
    assert(has_node_eid(ui, kui_agent_cursors::sug_popover_eid(base)));
    kui_ui::set_test_clock(true, 301.32);
    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Matches the launch calendar date format."));

    // Table stage gliding pointers glide smoothly between slot 0 and slot 1
    var ui_tbl = kui_ui::Ui { .. };
    var dl_tbl = kui_ui::DrawList { .. };
    kui::init(ui_tbl);
    ui_tbl.reduced_motion = false;
    kui_ui::set_test_clock(true, 400.0);
    var ac_t = kui_agent_cursors::new("ac-tbl-glide").with_active_tab("table");
    let bt = kui_ui::eid_hash("ac-tbl-glide");
    let ptr_r = kui_agent_cursors::tbl_ptr_r_eid(bt);
    ac_frame(ac_t, ui_tbl, dl_tbl);
    let rx0 = ui_tbl.nodes[find_node_idx(ui_tbl, ptr_r)].style.inset_left;
    let ry0 = ui_tbl.nodes[find_node_idx(ui_tbl, ptr_r)].style.inset_top;
    assert(abs(rx0 - 418.0) < 0.5 && abs(ry0 - 92.0) < 0.5);

    kui_ui::set_test_clock(true, 402.65);
    ac_frame(ac_t, ui_tbl, dl_tbl);
    kui_ui::set_test_clock(true, 402.80);
    ac_frame(ac_t, ui_tbl, dl_tbl);
    let rx_mid = ui_tbl.nodes[find_node_idx(ui_tbl, ptr_r)].style.inset_left;
    let ry_mid = ui_tbl.nodes[find_node_idx(ui_tbl, ptr_r)].style.inset_top;
    assert(rx_mid > 420.0 && rx_mid < 440.0);
    assert(ry_mid > 95.0 && ry_mid < 129.0);

    // Builders: with_cursors (disables live_demo, dims absent agent to 0.42) & with_height
    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.reduced_motion = true;
    var cur_only: kui_agent_cursors::AgentCursor[..12] = [];
    cur_only.push(kui_agent_cursors::agent_cursor_new(
        "writer",
        kui_agent_cursors::live_cursor_new("title", 0.30, 30.0).with_doing("Editing", "编辑中"),
    ));
    var ac_b = kui_agent_cursors::new("ac-b")
        .with_cursors(cur_only)
        .with_height(460.0);
    let bb = kui_ui::eid_hash("ac-b");
    ac_frame(ac_b, ui_b, dl_b);
    let sheet_b = ui_b.bounds_of(kui_agent_cursors::sheet_eid(bb));
    assert(abs(sheet_b.size.height - 460.0) < 1.0);
    // Researcher has no cursor while live_demo == false -> face avatar dimmed to 0.42
    let r_face_idx = find_node_idx(ui_b, kui_agent_cursors::face_eid(bb, "researcher"));
    assert(r_face_idx >= 0);
    assert(abs(ui_b.nodes[r_face_idx].style.opacity - 0.42) < 0.02);
}

fn main() {
    test_accept_suggestion_splices_text_and_shifts_later_offsets();
    test_follow_accept_and_resolve_update_collaborative_state();
    test_comment_reply_then_collapse_and_resolve();
    test_dynamic_accept_all_toast_and_coder_pointer_fallback();
    test_data_driven_blocks_copy_styling_and_table();
    test_gliding_pointers_typing_tooltips_and_toast();
    test_keyboard_and_a11y();
    test_loading_empty_and_reduced_motion();
    test_responsive_dark_and_zh();
    test_demo_session_isolation();
    test_suggestion_chip_clicks_reject_table_glide_and_builders();
    print("agent_cursors_test: all 11 tests passed\n");
}
