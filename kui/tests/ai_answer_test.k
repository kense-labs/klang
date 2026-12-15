// Comprehensive unit, layout, motion, and interaction parity tests for `kui_ai_answer`.
// Ports both Rust unit tests from registry/src/components/ai_answer.rs plus full
// streaming, citation hover/click/Escape, feedback fold, real clipboard copy,
// dynamic versions/reasons/follow-ups, loading/empty/unframed modes, reduced motion,
// desktop 1280px / mobile 390px / container-width layout, and demo session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.primitives.clipboard;
import kui.components.ai_answer;

fn draw_answer(
    s: kui_ai_answer::AiAnswer&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 900.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).w_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn draw_answer_in_container(
    s: kui_ai_answer::AiAnswer&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    vp_w: f32,
    container_w: f32,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, 900.0);
    let el = s.render(ui);
    let box = kui_ui::div(ui).w(container_w).flex_col().child(el);
    let root = kui_ui::div(ui).w_full().flex_col().child(box);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn draw_demo(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 900.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_ai_answer::demo(ui);
    let root = kui_ui::div(ui).w_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_eid(ui: const kui_ui::Ui&, target: u64) -> bool {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return true; }
        i += 1;
    }
    false
}

fn find_node_eid(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i; }
        i += 1;
    }
    -1
}

fn move_mouse_away(ui: kui_ui::Ui&) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 2.0, y: 2.0, .. }, "");
}

fn drawlist_has_exact_text(dl: const kui_ui::DrawList&, target: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < dl.texts.len {
        if dl.text_slice(dl.texts[i]) == target { return true; }
        i += 1;
    }
    false
}

// 1. Direct port of Rust unit test `parses_bold_paragraphs_lists_and_filters_invalid_citations`
//    plus multi-line paragraph joining and Unicode `• ` / indented bullet grouping.
fn test_parses_bold_paragraphs_lists_and_filters_invalid_citations() {
    let raw: const u8[:] = "Book **LX Factory** now [1,2] and skip broken [9].\n\n- First item [1]\n- **Second** item";
    let blocks = kui_ai_answer::parse_answer_blocks(raw, 3);
    assert(blocks.len == 2);

    // Block 0: Paragraph with [1, 2], bold "LX", and NO "[9]" literal token.
    assert(blocks[0].kind == kui_ai_answer::AnswerBlockKind.Paragraph);
    var cite_count: i64 = 0;
    var found_bold_lx = false;
    var found_broken_9 = false;
    var ti: i64 = 0;
    while ti < blocks[0].tokens.len {
        let tok .= blocks[0].tokens[ti];
        if tok.is_cite {
            cite_count += 1;
            assert(tok.cites.len == 2);
            assert(tok.cites[0] == 1 && tok.cites[1] == 2);
        } else {
            if tok.bold && tok.text == "LX" { found_bold_lx = true; }
            if find(tok.text, "[9]") >= 0 || tok.text == "9" { found_broken_9 = true; }
        }
        ti += 1;
    }
    assert(cite_count == 1);
    assert(found_bold_lx);
    assert(!found_broken_9);

    // Block 1: Single grouped Bullets block containing 2 items.
    assert(blocks[1].kind == kui_ai_answer::AnswerBlockKind.Bullets);
    assert(blocks[1].block_bullet_count() == 2);
    let b0 = blocks[1].block_bullet_tokens(0);
    let b1 = blocks[1].block_bullet_tokens(1);
    assert(b0.len == 3 && b0[0].text == "First" && b0[2].is_cite && b0[2].cites[0] == 1);
    assert(b1.len == 2 && b1[0].bold && b1[0].text == "Second" && !b1[1].bold && b1[1].text == "item");

    // Multi-line paragraph joining + trimmed `- ` and `• ` bullets + non-numeric `[note]` preserved + `[0]` dropped.
    let raw2: const u8[:] = "Line one\nLine two [note] [0].\n  - Dash bullet\n  • Unicode bullet [2]";
    let blocks2 = kui_ai_answer::parse_answer_blocks(raw2, 2);
    assert(blocks2.len == 2);
    assert(blocks2[0].kind == kui_ai_answer::AnswerBlockKind.Paragraph);
    assert(blocks2[0].tokens.len == 6); // Line, one, Line, two, [note], .
    assert(blocks2[0].tokens[4].text == "[note]");
    assert(blocks2[1].kind == kui_ai_answer::AnswerBlockKind.Bullets);
    assert(blocks2[1].block_bullet_count() == 2);
    let u_item = blocks2[1].block_bullet_tokens(1);
    assert(u_item[0].text == "Unicode" && u_item[2].is_cite && u_item[2].cites[0] == 2);
}

// 2. Direct port of Rust unit test `plain_copy_strips_markup_and_appends_numbered_bibliography`
//    plus `AnswerSource::brand_key()` fallback.
fn test_plain_copy_strips_markup_and_appends_numbered_bibliography() {
    let s0 = kui_ai_answer::new("Notion", "Offsite plan").with_href("https://notion.so/plan");
    let s1 = kui_ai_answer::new("Slack", "#team-offsite");
    let s2 = kui_ai_answer::new("Linear", "OPS-142").with_icon("linear-custom");
    assert(s0.brand_key() == "Notion");
    assert(s1.brand_key() == "Slack");
    assert(s2.brand_key() == "linear-custom");

    let sources: kui_ai_answer::AnswerSource[2] = [s0, s1];
    let copied = kui_ai_answer::format_plain_answer("Hold it at **LX Factory** [1,2].", sources);
    assert(find(copied, "Hold it at LX Factory.") == 0);
    assert(find(copied, "[1] Notion — Offsite plan (https://notion.so/plan)") >= 0);
    assert(find(copied, "[2] Slack — #team-offsite") >= 0);
    assert(find(copied, "**") < 0);
    assert(find(copied, "[1,2]") < 0);

    // Verify bullet formatting in plain copy too.
    let copied_bullets = kui_ai_answer::format_plain_answer("Summary [1].\n\n- **First** point [1]\n- Second point [2]", sources);
    assert(find(copied_bullets, "Summary.\n\n- First point\n- Second point\n\nSources:\n") == 0);
}

// 3. Streaming lifecycle: Reading -> Writing -> Stop -> Replay -> Done, with shimmer & follow-up fold.
fn test_streaming_stop_replay_and_motion() {
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var s = kui_ai_answer::new("ans-stream")
        .with_speed(20.0)
        .with_streaming(true);
    let base = kui_ui::eid_hash("ans-stream");
    let stop_eid = kui_ui::eid_child(base, "stop-stream-btn");
    let replay_eid = kui_ui::eid_child(base, "act-replay");

    // Frame 0 (elapsed = 0.0s < 0.55s): Reading phase, shimmer active, Stop button visible.
    draw_answer(s, ui, dl);
    assert(s.phase == kui_ai_answer::AiAnswerPhase.Reading);
    assert(s.is_streaming());
    assert(has_eid(ui, stop_eid));
    assert(kui_ui::drawlist_has_text(dl, "0/"));
    assert(ui.needs_redraw);

    // Advance into Writing phase (elapsed = 0.92s -> write_elapsed = 0.37s -> 7 tokens at 20 wps).
    kui_ui::advance_test_clock(0.92);
    draw_answer(s, ui, dl);
    assert(s.phase == kui_ai_answer::AiAnswerPhase.Writing);
    assert(s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "7/"));
    assert(ui.needs_redraw);

    // Click Stop -> halts at visible boundary, emits Stop event, shows Stopped & Replay.
    assert(kui_ui::click_eid(ui, stop_eid));
    draw_answer(s, ui, dl);
    assert(s.phase == kui_ai_answer::AiAnswerPhase.Stopped);
    assert(!s.is_streaming());
    assert(s.has_stopped_tokens && s.stopped_tokens == 7);
    assert(s.events().len == 1);
    let stopped_ev = match s.events()[0] { Stop => true, _ => false };
    assert(stopped_ev);
    assert(kui_ui::drawlist_has_text(dl, "Stopped"));
    assert(has_eid(ui, replay_eid));

    // Click Replay -> restarts Reading phase & emits Replay event.
    assert(kui_ui::click_eid(ui, replay_eid));
    draw_answer(s, ui, dl);
    assert(s.phase == kui_ai_answer::AiAnswerPhase.Reading);
    assert(s.is_streaming());
    assert(s.events().len == 1);
    let replay_ev = match s.events()[0] { Replay => true, _ => false };
    assert(replay_ev);

    // Advance past completion (5.0s > 0.55s + total_tokens/20) -> settles to Done.
    kui_ui::advance_test_clock(5.0);
    draw_answer(s, ui, dl);
    assert(s.phase == kui_ai_answer::AiAnswerPhase.Done);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Answer"));

    // Follow-up fold animates smoothly on Done -> advances mid-flight then settles.
    kui_ui::advance_test_clock(0.08);
    draw_answer(s, ui, dl);
    let f_mid, f_moving = ui.state_of(kui_ui::eid_child(base, "follow-fold-phase")).primary_slide.value(false);
    assert(f_moving && f_mid > 0.0 && f_mid < 1.0);
    kui_ui::advance_test_clock(0.50);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "RELATED"));
}

// 4. Dynamic version switching (`1/3`), `Regenerate` auto-synthesizing 2nd pass when `versions.len < 2`,
//    and `pro_view_transition` motion on version change.
fn test_dynamic_versions_and_regenerate() {
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    // Single-version answer hides `1/N`, then Regenerate auto-synthesizes pass 2.
    var s1 = kui_ai_answer::new("ans-single")
        .with_animate(false)
        .with_answer("Initial single answer [1].");
    let base1 = kui_ui::eid_hash("ans-single");
    let regen1 = kui_ui::eid_child(base1, "act-regen");
    let next1 = kui_ui::eid_child(base1, "ver-next");

    draw_answer(s1, ui, dl);
    assert(s1.version_count() == 1);
    assert(s1.active_version() == 1);
    assert(!has_eid(ui, next1));

    assert(kui_ui::click_eid(ui, regen1));
    draw_answer(s1, ui, dl);
    assert(s1.version_count() == 2);
    assert(s1.active_version() == 2);
    assert(has_eid(ui, next1));
    assert(kui_ui::drawlist_has_text(dl, "2/2"));
    assert(kui_ui::drawlist_has_text(dl, "Updated"));
    assert(s1.events().len == 1);
    let regen_ok = match s1.events()[0] { Regenerate ev => ev.version == 2, _ => false };
    assert(regen_ok);

    // Three custom versions verify dynamic `1/3`, wrap-around Prev/Next, and `pro_view_transition`.
    let three: (const u8[:])[3] = [
        "Alpha pass [1].",
        "Beta pass [2].",
        "Gamma pass [3].",
    ];
    var s3 = kui_ai_answer::new("ans-three").with_versions(three);
    let base3 = kui_ui::eid_hash("ans-three");
    let prev3 = kui_ui::eid_child(base3, "ver-prev");
    let next3 = kui_ui::eid_child(base3, "ver-next");
    let vtx3 = kui_ui::eid_child(base3, "answer-vtx");

    draw_answer(s3, ui, dl);
    assert(s3.version_count() == 3 && s3.active_version() == 1);
    assert(kui_ui::drawlist_has_text(dl, "1/3"));
    assert(kui_ui::drawlist_has_text(dl, "Alpha"));

    // Click Next -> 2/3, both `pro_view_transition` and `pro_swap_label` animate smoothly.
    assert(kui_ui::click_eid(ui, next3));
    draw_answer(s3, ui, dl);
    assert(s3.active_version() == 2);
    assert(kui_ui::drawlist_has_text(dl, "Beta"));
    let sw_ok = match s3.events()[0] { SwitchVersion ev => ev.version == 2, _ => false };
    assert(sw_ok);
    kui_ui::advance_test_clock(0.05);
    draw_answer(s3, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "2/3"));
    let _, vtx_active = ui.state_of(vtx3).clock.time(0.20, false);
    assert(vtx_active);
    let _, lbl_active = ui.state_of(kui_ui::eid_child(base3, "ver-lbl")).clock.time(0.18, false);
    assert(lbl_active);

    // Click Next -> 3/3, then Next -> wraps to 1/3, then Prev -> wraps back to 3/3.
    kui_ui::advance_test_clock(0.30);
    draw_answer(s3, ui, dl);
    assert(kui_ui::click_eid(ui, next3));
    draw_answer(s3, ui, dl);
    kui_ui::advance_test_clock(0.25);
    draw_answer(s3, ui, dl);
    assert(s3.active_version() == 3 && kui_ui::drawlist_has_text(dl, "3/3") && kui_ui::drawlist_has_text(dl, "Gamma"));

    assert(kui_ui::click_eid(ui, next3));
    draw_answer(s3, ui, dl);
    kui_ui::advance_test_clock(0.25);
    draw_answer(s3, ui, dl);
    assert(s3.active_version() == 1 && kui_ui::drawlist_has_text(dl, "1/3"));

    assert(kui_ui::click_eid(ui, prev3));
    draw_answer(s3, ui, dl);
    kui_ui::advance_test_clock(0.25);
    draw_answer(s3, ui, dl);
    assert(s3.active_version() == 3 && kui_ui::drawlist_has_text(dl, "3/3"));
}

// 5. Citation hover preview, click toggle, Escape dismissal, two-way source cross-lighting,
//    and OpenSource toast with title fallback when href is empty.
fn test_citation_hover_click_escape_and_source_open() {
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let srcs: kui_ai_answer::AnswerSource[2] = [
        kui_ai_answer::new("Notion", "Budget Sheet")
            .with_href("https://notion.so/budget")
            .with_snippet("Total cap is 18k EUR."),
        kui_ai_answer::new("Wiki", "Internal Notes")
            .with_snippet("No external URL attached."),
    ];
    var s = kui_ai_answer::new("ans-cite")
        .with_sources(srcs)
        .with_answer("Review budget [1,2] now.");
    let base = kui_ui::eid_hash("ans-cite");
    // Tokens in block 0: "Review" (0), "budget" (1), [1,2] (2), "now." (3)
    let chip_eid = kui_ai_answer::cite_chip_eid(base, 0, 0, 2);
    let src1_eid = kui_ai_answer::src_card_eid(base, 1);
    let src2_eid = kui_ai_answer::src_card_eid(base, 2);
    let pop_phase_eid = kui_ui::eid_child(base, "cite-popover");

    draw_answer(s, ui, dl);
    assert(has_eid(ui, chip_eid));
    assert(!kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR."));

    // Hover chip -> opens citation popover, cross-lights source cards 1 & 2, animates enter.
    assert(kui_ui::hover_eid(ui, chip_eid));
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip >= 0 && !s.active_cite_pinned);
    kui_ui::advance_test_clock(0.06);
    draw_answer(s, ui, dl);
    let p_mid, p_moving = ui.state_of(pop_phase_eid).primary_slide.value(false);
    assert(p_moving && p_mid > 0.0 && p_mid < 1.0);
    assert(kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR."));
    assert(kui_ui::drawlist_has_text(dl, "No external URL attached."));
    // Source cards 1 & 2 should be selected/cross-lit.
    let s1_node = find_node_eid(ui, src1_eid);
    let s2_node = find_node_eid(ui, src2_eid);
    assert(s1_node >= 0 && ui.nodes[s1_node].style.selected);
    assert(s2_node >= 0 && ui.nodes[s2_node].style.selected);

    // Move mouse away -> hover popover closes and animates exit.
    move_mouse_away(ui);
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip < 0);
    kui_ui::advance_test_clock(0.05);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR.")); // still visible mid-exit via last_cite_nums!
    kui_ui::advance_test_clock(0.50);
    draw_answer(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR."));

    // Click chip directly -> opens and pins popover; moving mouse away keeps it open!
    assert(kui_ui::click_eid(ui, chip_eid));
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip >= 0 && s.active_cite_pinned);
    kui_ui::advance_test_clock(0.25);
    move_mouse_away(ui);
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip >= 0 && kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR."));

    // Press Escape -> closes active citation popover immediately!
    kui_ui::press_key(ui, "Escape");
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip < 0);
    kui_ui::advance_test_clock(0.40);
    draw_answer(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Total cap is 18k EUR."));

    // Click chip twice -> opens then toggles off.
    assert(kui_ui::click_eid(ui, chip_eid));
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip >= 0);
    assert(kui_ui::click_eid(ui, chip_eid));
    draw_answer(s, ui, dl);
    assert(s.active_cite_chip < 0);

    // Hover source card 1 -> cross-lights inline citation chip referencing source 1!
    assert(kui_ui::hover_eid(ui, src1_eid));
    draw_answer(s, ui, dl);
    assert(s.hovered_source == 1);
    let chip_node = find_node_eid(ui, chip_eid);
    assert(chip_node >= 0 && ui.nodes[chip_node].style.border_color.a > 0.35);

    // Click source card 2 (empty href) -> emits OpenSource and falls back to title in floating toast!
    assert(kui_ui::click_eid(ui, src2_eid));
    draw_answer(s, ui, dl);
    assert(s.events().len == 1);
    let src_ev_ok = match s.events()[0] {
        OpenSource os => os.index == 2 && os.source.name == "Wiki",
        _ => false,
    };
    assert(src_ev_ok);
    assert(s.toast_msg == "Wiki · Internal Notes");
    kui_ui::advance_test_clock(0.10);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Wiki · Internal Notes"));
}

// 6. Real clipboard copy + Copy check draw / Copied label + 2.0s reset + floating toast non-layout-shifting.
fn test_real_clipboard_copy_and_floating_toast() {
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var s = kui_ai_answer::new("ans-copy");
    let base = kui_ui::eid_hash("ans-copy");
    let copy_eid = kui_ui::eid_child(base, "act-copy");

    draw_answer(s, ui, dl);
    let h_before = ui.bounds_of(base).size.height;
    assert(kui::clipboard_read(ui).len == 0);

    // Click Copy -> writes real plain text + numbered bibliography to clipboard!
    assert(kui_ui::click_eid(ui, copy_eid));
    draw_answer(s, ui, dl);
    let clip = kui::clipboard_read(ui);
    assert(ui.clipboard_pending);
    assert(find(clip, "Book LX Factory Loft") == 0);
    assert(find(clip, "Sources:\n[1] Notion — Q4 Offsite plan") >= 0);
    assert(find(clip, "[5] GitHub — kense-handbook/offsite-playbook.md") >= 0);
    assert(find(clip, "**") < 0);
    assert(drawlist_has_exact_text(dl, "Copied"));
    assert(s.events().len == 1);
    let copy_ev_ok = match s.events()[0] { Copy ev => find(ev.text, "Book LX Factory Loft") == 0, _ => false };
    assert(copy_ev_ok);

    // Floating toast must NOT change root layout height, and Copy button shows green active border!
    kui_ui::advance_test_clock(0.25);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copied answer with sources"));
    let copy_node = find_node_eid(ui, copy_eid);
    assert(copy_node >= 0 && ui.nodes[copy_node].style.border_widths.top == 1.0 && abs(ui.nodes[copy_node].style.border_color.a - 0.35) < 0.05);
    let h_with_toast = ui.bounds_of(base).size.height;
    assert(abs(h_with_toast - h_before) < 1.0);

    // After 2.10s from click: Copy reverts from "Copied" back to Copy icon; toast still alive until 2.60s.
    kui_ui::advance_test_clock(1.85);
    draw_answer(s, ui, dl);
    assert(!drawlist_has_exact_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Copied answer with sources"));

    // After 2.70s total: floating toast expires cleanly.
    kui_ui::advance_test_clock(0.70);
    draw_answer(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Copied answer with sources"));
}

// 7. Thumbs Up / Down feedback, custom dynamic reason chips, `pro_fold` animation, and status note.
fn test_feedback_and_reasons_fold() {
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let custom_reasons: (const u8[:])[2] = ["Too brief", "Hallucinated"];
    var s = kui_ai_answer::new("ans-fb").with_feedback_reasons(custom_reasons);
    let base = kui_ui::eid_hash("ans-fb");
    let up_eid = kui_ui::eid_child(base, "act-thumb-up");
    let down_eid = kui_ui::eid_child(base, "act-thumb-down");
    let r1_eid = kui_ai_answer::reason_eid(base, 1);
    let fold_phase = kui_ui::eid_child(base, "reasons-fold-phase");

    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Answered in 3.4s"));

    // Click Thumbs Up -> shows "Helpful" with active green border and emits Up feedback.
    assert(kui_ui::click_eid(ui, up_eid));
    draw_answer(s, ui, dl);
    assert(s.has_feedback && s.feedback == kui_ai_answer::AiAnswerFeedback.Up);
    assert(kui_ui::drawlist_has_text(dl, "Helpful"));
    let up_ev = match s.events()[0] { Feedback fb => fb.value == kui_ai_answer::AiAnswerFeedback.Up && !fb.has_reason, _ => false };
    assert(up_ev);
    kui_ui::advance_test_clock(0.25);
    draw_answer(s, ui, dl);
    let up_node = find_node_eid(ui, up_eid);
    assert(up_node >= 0 && ui.nodes[up_node].style.border_widths.top == 1.0 && abs(ui.nodes[up_node].style.border_color.a - 0.35) < 0.05);

    // Click Thumbs Down -> switches to Down, unfolds custom reason chips via `pro_fold`.
    assert(kui_ui::click_eid(ui, down_eid));
    draw_answer(s, ui, dl);
    assert(s.has_feedback && s.feedback == kui_ai_answer::AiAnswerFeedback.Down);
    kui_ui::advance_test_clock(0.08);
    draw_answer(s, ui, dl);
    let mid, moving = ui.state_of(fold_phase).primary_slide.value(false);
    assert(moving && mid > 0.0 && mid < 1.0);
    kui_ui::advance_test_clock(0.40);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Too brief"));
    assert(kui_ui::drawlist_has_text(dl, "Hallucinated"));
    assert(!kui_ui::drawlist_has_text(dl, "Not accurate"));

    // Pick custom reason "Hallucinated" -> emits Feedback with reason & swaps status note.
    assert(kui_ui::click_eid(ui, r1_eid));
    draw_answer(s, ui, dl);
    assert(s.has_picked_reason && s.picked_reason == "Hallucinated");
    let reason_ev = match s.events()[0] {
        Feedback fb => fb.value == kui_ai_answer::AiAnswerFeedback.Down && fb.has_reason && fb.reason == "Hallucinated",
        _ => false,
    };
    assert(reason_ev);
    kui_ui::advance_test_clock(0.30);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Feedback noted: Hallucinated"));

    // Toggle Thumbs Down off -> collapses fold & restores "Answered in 3.4s".
    assert(kui_ui::click_eid(ui, down_eid));
    draw_answer(s, ui, dl);
    assert(!s.has_feedback && !s.has_picked_reason);
    kui_ui::advance_test_clock(0.40);
    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Answered in 3.4s"));
    assert(!kui_ui::drawlist_has_text(dl, "Hallucinated"));
}

// 8. Follow-ups (custom + GlideArrow hover + Back to main answer).
fn test_follow_ups_glide_arrow_and_back_to_main() {
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let qs: (const u8[:])[2] = ["What is the shuttle schedule?", "Can we extend by one day?"];
    var s = kui_ai_answer::new("ans-fu")
        .with_animate(false)
        .with_follow_ups(qs);
    let base = kui_ui::eid_hash("ans-fu");
    let fu0_eid = kui_ai_answer::follow_up_eid(base, 0);
    let arr0_eid = kui_ui::eid_index(kui_ui::eid_child(base, "follow-arr"), 0);
    let back_eid = kui_ui::eid_child(base, "back-main-q");

    draw_answer(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "What is the shuttle schedule?"));

    // Hover follow-up row 0 -> GlideArrow snappy slide advances toward 1.0!
    assert(kui_ui::hover_eid(ui, fu0_eid));
    draw_answer(s, ui, dl);
    kui_ui::advance_test_clock(0.05);
    draw_answer(s, ui, dl);
    let arr_t, _ = ui.state_of(arr0_eid).primary_slide.value(false);
    assert(arr_t > 0.1);

    // Click follow-up row 0 -> switches question, shows Back to main answer, emits FollowUp.
    assert(kui_ui::click_eid(ui, fu0_eid));
    draw_answer(s, ui, dl);
    assert(s.has_follow_up_override);
    assert(s.active_question == "What is the shuttle schedule?");
    assert(has_eid(ui, back_eid));
    assert(kui_ui::drawlist_has_text(dl, "Follow-up answer"));
    assert(kui_ui::drawlist_has_text(dl, "Back to main answer"));
    let fu_ev = match s.events()[0] { FollowUp ev => ev.question == "What is the shuttle schedule?", _ => false };
    assert(fu_ev);

    // Click Back to main answer -> restores base question & emits SwitchVersion.
    assert(kui_ui::click_eid(ui, back_eid));
    draw_answer(s, ui, dl);
    assert(!s.has_follow_up_override);
    assert(s.active_question == "Where should we hold the team offsite in Lisbon?");
    assert(kui_ui::drawlist_has_text(dl, "1/2"));
}

// 9. Loading skeleton, Empty state + CTA, Framed=false chromeless mode, and Reduced Motion.
fn test_loading_empty_unframed_and_reduced_motion() {
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    // Loading skeleton renders 3x 170x66 source cards + bars without answer text.
    var s_load = kui_ai_answer::new("ans-load").with_loading(true);
    draw_answer(s_load, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Where should we hold"));
    var card_skel_count: i64 = 0;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        let b = ui.nodes[ni].layout_bounds.size;
        if abs(b.width - 170.0) < 0.5 && abs(b.height - 66.0) < 0.5 {
            card_skel_count += 1;
        }
        ni += 1;
    }
    assert(card_skel_count == 3);

    // Empty state renders prompt + CTA; clicking CTA exits empty state and replays!
    var s_empty = kui_ai_answer::new("ans-empty").with_empty(true);
    let empty_base = kui_ui::eid_hash("ans-empty");
    let gen_eid = kui_ui::eid_child(empty_base, "empty-generate");
    draw_answer(s_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No answer generated yet"));
    assert(kui_ui::drawlist_has_text(dl, "Generate sample answer"));
    assert(kui_ui::click_eid(ui, gen_eid));
    draw_answer(s_empty, ui, dl);
    assert(!s_empty.empty);
    assert(s_empty.phase == kui_ai_answer::AiAnswerPhase.Reading);
    let rep_ev = match s_empty.events()[0] { Replay => true, _ => false };
    assert(rep_ev);

    // Framed=false omits outer card border & uses 0px body padding.
    var s_plain = kui_ai_answer::new("ans-unframed").with_framed(false);
    draw_answer(s_plain, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Where should we hold"));
    let plain_base = kui_ui::eid_hash("ans-unframed");
    let root_idx = find_node_eid(ui, plain_base);
    assert(root_idx >= 0);
    let shell_idx = ui.nodes[root_idx].first_child;
    assert(shell_idx >= 0 && ui.nodes[shell_idx].style.border_widths.top == 0.0);

    // Reduced motion skips Reading/Writing on Replay & snaps folds immediately.
    ui.reduced_motion = true;
    var s_rm = kui_ai_answer::new("ans-rm");
    let rm_base = kui_ui::eid_hash("ans-rm");
    draw_answer(s_rm, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(rm_base, "act-replay")));
    draw_answer(s_rm, ui, dl);
    assert(s_rm.phase == kui_ai_answer::AiAnswerPhase.Done && !s_rm.is_streaming());
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(rm_base, "act-thumb-down")));
    draw_answer(s_rm, ui, dl);
    let r_val, r_mov = ui.state_of(kui_ui::eid_child(rm_base, "reasons-fold-phase")).primary_slide.value(true);
    assert(!r_mov && r_val == 1.0);
}

// 10. Desktop 1280px, Mobile 390px, container-measured `< 480px`, and uniform expanded source card widths.
fn test_responsive_desktop_mobile_and_expanded_sources() {
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);

    var s = kui_ai_answer::new("ans-resp");
    let base = kui_ui::eid_hash("ans-resp");
    let more_eid = kui_ui::eid_child(base, "src-more-tile");

    // Desktop 1280px: 3 collapsed source cards + `+2 more` (w=58px), outer padding 20px.
    draw_answer(s, ui, dl, 1280.0, 900.0);
    draw_answer(s, ui, dl, 1280.0, 900.0);
    let desk_root = find_node_eid(ui, base);
    assert(desk_root >= 0 && ui.nodes[desk_root].style.padding.left == 20.0);
    assert(has_eid(ui, kui_ai_answer::src_card_eid(base, 3)));
    assert(!has_eid(ui, kui_ai_answer::src_card_eid(base, 4)));
    assert(kui_ui::drawlist_has_text(dl, "+2"));
    assert(abs(ui.bounds_of(more_eid).size.width - 58.0) < 0.6);

    // Hovering citation `[4]` (source 4 is hidden behind `+2 more`) cross-lights the `+2 more` tile!
    // In default version 0, bullet 0 (block 1, item 0) ends with `[4]` before `.`:
    let blocks_def = kui_ai_answer::parse_answer_blocks(s.current_raw_answer(), s.sources.len);
    var cite4_ti: i64 = -1;
    let b1_0 = blocks_def[1].block_bullet_tokens(0);
    var k4: i64 = 0;
    while k4 < b1_0.len {
        if b1_0[k4].is_cite && b1_0[k4].cites.len > 0 && b1_0[k4].cites[0] == 4 { cite4_ti = k4; }
        k4 += 1;
    }
    assert(cite4_ti >= 0);
    let cite4_eid = kui_ai_answer::cite_chip_eid(base, 1, 0, cite4_ti);
    assert(kui_ui::hover_eid(ui, cite4_eid));
    draw_answer(s, ui, dl, 1280.0, 900.0);
    let more_node = find_node_eid(ui, more_eid);
    assert(more_node >= 0 && ui.nodes[more_node].style.selected);
    move_mouse_away(ui);
    draw_answer(s, ui, dl, 1280.0, 900.0);

    // Click `+2 more` on Desktop -> all 5 cards visible with uniform 182px width!
    assert(kui_ui::click_eid(ui, more_eid));
    draw_answer(s, ui, dl, 1280.0, 900.0);
    assert(s.expand_all_sources);
    assert(!has_eid(ui, more_eid));
    var ci: i64 = 1;
    while ci <= 5 {
        let cb = ui.bounds_of(kui_ai_answer::src_card_eid(base, ci));
        assert(abs(cb.size.width - 182.0) < 1.0);
        ci += 1;
    }

    // Mobile 390px (collapsed): 2 source cards + `+3 more` (w=58px), outer padding 12px.
    var s_mob = kui_ai_answer::new("ans-mob").with_question("Custom mobile question?");
    let mob_base = kui_ui::eid_hash("ans-mob");
    let mob_more = kui_ui::eid_child(mob_base, "src-more-tile");
    draw_answer(s_mob, ui, dl, 390.0, 844.0);
    let mob_root = find_node_eid(ui, mob_base);
    assert(mob_root >= 0 && ui.nodes[mob_root].style.padding.left == 12.0);
    assert(kui_ui::drawlist_has_text(dl, "Custom mobile question?"));
    assert(has_eid(ui, kui_ai_answer::src_card_eid(mob_base, 2)));
    assert(!has_eid(ui, kui_ai_answer::src_card_eid(mob_base, 3)));
    assert(kui_ui::drawlist_has_text(dl, "+3"));
    assert(abs(ui.bounds_of(mob_more).size.width - 58.0) < 0.6);

    // Click `+3 more` on Mobile -> all 5 cards visible with uniform 160px width!
    assert(kui_ui::click_eid(ui, mob_more));
    draw_answer(s_mob, ui, dl, 390.0, 844.0);
    var mi: i64 = 1;
    while mi <= 5 {
        let mb = ui.bounds_of(kui_ai_answer::src_card_eid(mob_base, mi));
        assert(abs(mb.size.width - 160.0) < 1.0);
        mi += 1;
    }

    // Embedded 420px container inside 1280px viewport measures container width (< 480 -> compact!).
    var s_emb = kui_ai_answer::new("ans-emb");
    let emb_base = kui_ui::eid_hash("ans-emb");
    draw_answer_in_container(s_emb, ui, dl, 1280.0, 420.0);
    draw_answer_in_container(s_emb, ui, dl, 1280.0, 420.0);
    assert(abs(s_emb.measured_width - 420.0) < 1.0);
    assert(has_eid(ui, kui_ai_answer::src_card_eid(emb_base, 2)));
    assert(!has_eid(ui, kui_ai_answer::src_card_eid(emb_base, 3)));
}

// 11. Demo session isolation via `previews[16]` indexed by `ui.preview_slot` + `begin_demo`.
fn test_demo_session_isolation() {
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    let base = kui_ui::eid_hash("ai-answer");
    let next_eid = kui_ui::eid_child(base, "ver-next");
    let more_eid = kui_ui::eid_child(base, "src-more-tile");

    // Mount both slots.
    draw_demo(ui0, dl);
    draw_demo(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "1/2"));

    // Mutate slot 0: switch to version 2/2 and expand all sources.
    assert(kui_ui::click_eid(ui0, next_eid));
    draw_demo(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "2/2"));
    assert(kui_ui::click_eid(ui0, more_eid));
    draw_demo(ui0, dl);
    assert(!has_eid(ui0, more_eid));

    // Slot 1 MUST remain completely unaffected (still 1/2 with collapsed `+2 more`)!
    draw_demo(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "1/2"));
    assert(has_eid(ui1, more_eid));

    // A brand-new Ui session reusing slot 0 resets cleanly via `begin_demo`!
    var ui0_fresh = kui_ui::Ui { .. };
    kui::init(ui0_fresh);
    ui0_fresh.preview_slot = 0;
    draw_demo(ui0_fresh, dl);
    assert(kui_ui::drawlist_has_text(dl, "1/2"));
    assert(has_eid(ui0_fresh, more_eid));

    // Chinese localization sanity check.
    ui0_fresh.chinese = true;
    draw_demo(ui0_fresh, dl);
    assert(kui_ui::drawlist_has_text(dl, "回答"));
    assert(kui_ui::drawlist_has_text(dl, "更多"));
    assert(kui_ui::drawlist_has_text(dl, "相关追问"));
    assert(kui_ui::drawlist_has_text(dl, "重播"));
}
