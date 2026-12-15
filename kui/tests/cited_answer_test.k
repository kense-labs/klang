import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.cited_answer;

fn answer_frame(
    s: kui_cited_answer::CitedAnswer&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_cited_answer::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i as i32; }
        i += 1;
    }
    -1
}

// Port of Rust unit test #1: `marks_explicit_phrases_and_auto_shared_five_letter_words`
fn test_marks_explicit_phrases_and_auto_shared_five_letter_words() {
    let explicit_phrases: (const u8[:])[1] = ["up to 80%"];
    let empty_citing: (const u8[:])[0] = [];
    let explicit = kui_cited_answer::compute_quote_runs(
        "A cached prefix cuts latency by up to 80% on 10K tokens.",
        explicit_phrases,
        empty_citing,
    );
    var marked_count: i64 = 0;
    var i: i64 = 0;
    while i < explicit.len {
        if explicit[i].highlighted {
            marked_count += 1;
            assert(explicit[i].text == "up to 80%");
        }
        i += 1;
    }
    assert(marked_count == 1);

    let empty_phrases: (const u8[:])[0] = [];
    let citing_one: (const u8[:])[1] = ["Add a semantic cache in front of the model for 40 ms hits."];
    let auto_runs = kui_cited_answer::compute_quote_runs(
        "Vector semantic cache answers queries in 40 ms.",
        empty_phrases,
        citing_one,
    );
    var joined: u8[>..] = [];
    var j: i64 = 0;
    while j < auto_runs.len {
        if auto_runs[j].highlighted {
            if joined.len > 0 { joined.push('|'); }
            joined.append(auto_runs[j].text);
        }
        j += 1;
    }
    assert(find(joined, "semantic") >= 0);
    assert(find(joined, "cache") >= 0);
    assert(find(joined, "40") >= 0);
    assert(find(joined, "Vector") < 0);
    assert(find(joined, "ms") < 0);

    // Long unhighlighted span (>96 bytes) must NEVER be sliced mid-word at 96 bytes!
    let long_quote = "This is a deliberately long verbatim passage exceeding ninety six bytes without any explicit highlight phrase in the middle so we verify zero mid-word splitting at byte ninety six and beyond.";
    let end_phrase: (const u8[:])[1] = ["beyond."];
    let long_runs = kui_cited_answer::compute_quote_runs(long_quote, end_phrase, empty_citing);
    assert(long_runs.len == 2);
    assert(!long_runs[0].highlighted && long_runs[0].text.len > 150);
    assert(long_runs[1].highlighted && long_runs[1].text == "beyond.");
}

// Port of Rust unit test #2: `default_dataset_backs_five_of_six_sentences`
fn test_default_dataset_backs_five_of_six_sentences() {
    let sources = kui_cited_answer::default_sources();
    let segments = kui_cited_answer::default_segments();
    assert(sources.len == 3);
    assert(segments.len == 6);

    let ans = kui_cited_answer::new("cited-default");
    let backed, total = ans.backed_sentence_counts();
    assert(backed == 5);
    assert(total == 6);
    assert(ans.open_source_id() == "layout");

    // Unknown citation IDs must be safely filtered out
    let ghost_only: (const u8[:])[2] = ["unknown-a", "unknown-b"];
    let mixed_cites: (const u8[:])[2] = ["ghost-id", "layout"];
    let custom_segs: kui_cited_answer::CitedSegment[3] = [
        kui_cited_answer::cited_segment("Claim with unknown citations.").with_citations(ghost_only),
        kui_cited_answer::cited_segment("Claim with mixed ghost and valid citation.").with_citations(mixed_cites),
        kui_cited_answer::cited_segment("Plain uncited claim."),
    ];
    let custom_ans = kui_cited_answer::new("cited-filter").with_segments(custom_segs);
    let b2, t2 = custom_ans.backed_sentence_counts();
    assert(b2 == 1);
    assert(t2 == 3);
}

fn test_source_builders_and_domain_hint() {
    let hl: (const u8[:])[2] = ["first phrase", "second phrase"];
    let s1 = kui_cited_answer::cited_source("s1", "Tokenwise", "Caching guide")
        .with_url("https://www.tokenwise.dev/blog/prompt-caching")
        .with_date("Sep 18, 2026")
        .with_quote("A quote with first phrase and second phrase.")
        .with_highlights(hl)
        .with_icon("notion");
    assert(s1.domain_hint() == "tokenwise.dev");
    assert(s1.highlight.len == 2);
    assert(s1.has_icon && s1.icon == "notion");

    let s2 = kui_cited_answer::cited_source("s2", "Docs Hub", "HTTP doc")
        .with_url("http://docs.acme.io/v2/api");
    assert(s2.domain_hint() == "docs.acme.io");

    let s3 = kui_cited_answer::cited_source("s3", "Internal Memo", "No URL");
    assert(s3.domain_hint() == "Internal Memo");

    // Verify rendering a source with `icon` uses `pro_app_tile` cleanly
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let srcs: kui_cited_answer::CitedSource[1] = [s1];
    let c1: (const u8[:])[1] = ["s1"];
    let segs: kui_cited_answer::CitedSegment[1] = [
        kui_cited_answer::cited_segment("Notion spec covers prompt caching.").with_citations(c1),
    ];
    var ans = kui_cited_answer::new("icon-test")
        .with_sources(srcs)
        .with_segments(segs)
        .with_default_open("s1");
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Tokenwise"));
    assert(kui_ui::drawlist_has_text(dl, "tokenwise.dev"));
}

fn test_dynamic_paragraphs_pages_read_and_computed_counts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let srcs: kui_cited_answer::CitedSource[4] = [
        kui_cited_answer::cited_source("a", "Alpha Docs", "Alpha guide").with_url("https://alpha.dev/a").with_quote("Alpha vector search cuts retrieval latency by 45%."),
        kui_cited_answer::cited_source("b", "Beta Notes", "Beta guide").with_url("https://beta.io/b").with_quote("Beta reranking boosts precision across benchmarks."),
        kui_cited_answer::cited_source("c", "Gamma Lab", "Gamma guide").with_url("https://gamma.ai/c").with_quote("Gamma chunking keeps sections coherent."),
        kui_cited_answer::cited_source("d", "Delta Press", "Delta guide").with_url("https://delta.org/d").with_quote("Delta indexing runs incrementally."),
    ];
    let ca: (const u8[:])[1] = ["a"];
    let cb: (const u8[:])[1] = ["b"];
    let cc: (const u8[:])[1] = ["c"];
    let segs: kui_cited_answer::CitedSegment[5] = [
        kui_cited_answer::cited_segment("Paragraph one sentence alpha.").with_citations(ca),
        kui_cited_answer::cited_segment("Paragraph two sentence beta.").with_citations(cb).with_paragraph(true),
        kui_cited_answer::cited_segment("Paragraph two uncited tail."),
        kui_cited_answer::cited_segment("Paragraph three sentence gamma.").with_citations(cc).with_paragraph(true),
        kui_cited_answer::cited_segment("Paragraph three uncited tail."),
    ];

    var ans = kui_cited_answer::new("dyn-cited")
        .with_sources(srcs)
        .with_segments(segs)
        .with_pages_read(27)
        .with_default_open("")
        .with_action("Ask deeper");
    let base = kui_ui::eid_hash("dyn-cited");

    answer_frame(ans, ui, dl);

    // Real pages_read (27, NOT literal 12) and real source count (4)
    assert(kui_ui::drawlist_has_text(dl, "4 sources · 27 pages read"));
    assert(!kui_ui::drawlist_has_text(dl, "12 pages read"));

    // Real computed backed_sentence_counts (3 of 5, NOT literal 5 of 6)
    let bn, tn = ans.backed_sentence_counts();
    assert(bn == 3 && tn == 5);
    assert(kui_ui::drawlist_has_text(dl, "3 of 5 sentences backed by a source"));
    assert(!kui_ui::drawlist_has_text(dl, "5 of 6"));

    // Custom trailing action label
    assert(kui_ui::drawlist_has_text(dl, "Ask deeper"));

    // Real dynamic paragraph count == 3 (NOT hardcoded 2!)
    let prose_idx = find_node_by_eid(ui, kui_cited_answer::key(base, "prose-col"));
    assert(prose_idx >= 0);
    assert(ui.nodes[prose_idx].child_count == 3);

    // Verify paragraph vertical separation
    let p0_y = ui.bounds_of(kui_cited_answer::seg_word_eid(base, 0, 0)).origin.y;
    let p1_y = ui.bounds_of(kui_cited_answer::seg_word_eid(base, 1, 0)).origin.y;
    let p2_y = ui.bounds_of(kui_cited_answer::seg_word_eid(base, 3, 0)).origin.y;
    assert(p1_y > p0_y + 20.0);
    assert(p2_y > p1_y + 20.0);

    // Test without_pages_read() and with_action("")
    var ans2 = ans.without_pages_read().with_action("");
    answer_frame(ans2, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4 sources"));
    assert(!kui_ui::drawlist_has_text(dl, "pages read"));
    assert(!kui_ui::drawlist_has_text(dl, "Ask deeper"));
    assert(!kui_ui::drawlist_has_text(dl, "Follow up"));
}

fn test_interactive_prose_hover_click_and_continuous_highlight() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ans = kui_cited_answer::new("cited-interact");
    let base = kui_ui::eid_hash("cited-interact");

    // Frame 1 & 2 settle container measurement
    answer_frame(ans, ui, dl);
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "layout");
    assert(kui_ui::drawlist_has_text(dl, "Quote from Latency Notes"));
    assert(kui_ui::drawlist_has_text(dl, "Designing cache-friendly prompts for production agents"));

    // Verify quote card has a real 2px left accent border in DrawList
    var found_left_2px = false;
    var qi: i64 = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if abs(q.border_widths.left - 2.0) < 0.05 && q.border_widths.top < 0.1 && q.border_widths.right < 0.1 {
            found_left_2px = true;
            break;
        }
        qi += 1;
    }
    assert(found_left_2px);

    // Record unhighlighted word bounds of seg 0 word 3 ("is") before spotlighting seg 0
    let w0_before = ui.bounds_of(kui_cited_answer::seg_word_eid(base, 0, 3));
    assert(w0_before.size.width > 5.0);

    // Hover prose word in seg 0 ("biggest", word_idx=1) -> spotlights seg 0 + shows Tokenwise hover preview popover!
    assert(kui_ui::hover_eid(ui, kui_cited_answer::seg_word_eid(base, 0, 1)));
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.22);
    answer_frame(ans, ui, dl);

    assert(kui_ui::drawlist_has_text(dl, "[1] Tokenwise · 3 sentences cited"));
    assert(kui_ui::drawlist_has_text(dl, "tokenwise.dev"));
    assert(kui_ui::drawlist_has_text(dl, "[1]"));
    let pop_b = ui.bounds_of(kui_cited_answer::key(base, "hover-cite-pop-box"));
    assert(pop_b.size.height > 20.0);

    // Verify continuous highlight geometry: highlighting seg 0 did NOT shift word 3's right edge!
    let w0_lit = ui.bounds_of(kui_cited_answer::seg_word_eid(base, 0, 3));
    let before_right = w0_before.origin.x + w0_before.size.width;
    let lit_right = w0_lit.origin.x + w0_lit.size.width;
    assert(abs(lit_right - before_right) < 0.5);

    // Move mouse away -> hover popover preserves last_hovered_marker during 0.15s exit animation, then unmounts!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.05);
    answer_frame(ans, ui, dl);
    assert(find_node_by_eid(ui, kui_cited_answer::key(base, "hover-cite-pop-box")) >= 0);

    kui_ui::advance_test_clock(0.20);
    answer_frame(ans, ui, dl);
    assert(find_node_by_eid(ui, kui_cited_answer::key(base, "hover-cite-pop-box")) < 0);

    // Click a prose word in seg 0 -> switches open source from "layout" to "caching" & emits PreviewChanged
    assert(kui_ui::click_eid(ui, kui_cited_answer::seg_word_eid(base, 0, 2)));
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "caching");
    assert(ans.events.len == 1);
    let saw_caching = match ans.events[0] {
        PreviewChanged ev => ev.has_source && ev.source_id == "caching",
        _ => false,
    };
    assert(saw_caching);
    assert(kui_ui::drawlist_has_text(dl, "Prompt caching, explained: what gets stored and for how long"));

    // Click a prose word in seg 0 again -> folds quote card closed (animated pro_fold over 0.24s)
    assert(kui_ui::click_eid(ui, kui_cited_answer::seg_word_eid(base, 0, 2)));
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "");
    assert(ui.needs_redraw);
    let saw_closed = match ans.events[0] {
        PreviewChanged ev => !ev.has_source,
        _ => false,
    };
    assert(saw_closed);

    // Mid-fold at +0.08s: still animating down
    kui_ui::advance_test_clock(0.08);
    answer_frame(ans, ui, dl);
    assert(ui.needs_redraw);

    // After +0.42s (total 0.50s, past critically-damped 0.24s spring settle): quote card fully folded & unmounted
    kui_ui::advance_test_clock(0.42);
    answer_frame(ans, ui, dl);
    assert(find_node_by_eid(ui, kui_cited_answer::key(base, "quote-fold-active")) < 0);
    // Pointer is still hovering over seg 0 word 2, so tray spotlights Tokenwise until pointer moves off
    assert(kui_ui::drawlist_has_text(dl, "[1] Tokenwise · 3 sentences cited"));

    // Move pointer away -> tray settles to computed "5 of 6 sentences backed by a source"
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.22);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "5 of 6 sentences backed by a source"));

    // Click inline [3] marker on segment 3 -> opens "semantic"
    assert(kui_ui::click_eid(ui, kui_cited_answer::marker_eid(base, 3, 0)));
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.30);
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "semantic");
    assert(kui_ui::drawlist_has_text(dl, "Semantic caching for LLM apps in production"));

    // Hover source pill 2 ("Inference Weekly") -> spotlights count in tray
    assert(kui_ui::hover_eid(ui, kui_cited_answer::source_pill_eid(base, 2)));
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "[3] Inference Weekly · 2 sentences cited"));

    // Click close button inside quote card -> closes "semantic"
    assert(kui_ui::click_eid(ui, kui_cited_answer::close_quote_eid(base, 2)));
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "");
}

fn test_real_clipboard_copy_quote_copy_all_and_floating_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var ans = kui_cited_answer::new("cited-clip");
    let base = kui_ui::eid_hash("cited-clip");

    answer_frame(ans, ui, dl);
    answer_frame(ans, ui, dl);
    let card_h_before = ui.bounds_of(kui_cited_answer::key(base, "card")).size.height;

    // Click "Copy quote" for open source #1 ("layout") -> real clipboard write + event + 2.0s feedback + active green border
    assert(kui_ui::click_eid(ui, kui_cited_answer::copy_quote_eid(base, 1)));
    answer_frame(ans, ui, dl);
    assert(ui.clipboard_pending);
    assert(kui::clipboard_read(ui) == ans.sources[1].quote);
    assert(ans.events.len == 1);
    let saw_copy_q = match ans.events[0] {
        CopyQuote ev => ev.source_id == "layout" && ev.quote == ans.sources[1].quote,
        _ => false,
    };
    assert(saw_copy_q);
    kui_ui::advance_test_clock(0.25);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Quote copied"));
    assert(kui_ui::drawlist_has_text(dl, "Quote copied to clipboard"));
    let cq_node = find_node_by_eid(ui, kui_cited_answer::copy_quote_eid(base, 1));
    assert(cq_node >= 0 && ui.nodes[cq_node].style.border_color.a > 0.25);

    // Advance past 2.0s -> pro_swap_label glides back to "Copy quote" over 0.18s
    kui_ui::advance_test_clock(2.15);
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.20);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copy quote"));
    assert(kui_ui::drawlist_has_text(dl, "Quote from Latency Notes"));

    // Click "Copy" (copy all) -> real clipboard write with all 6 segments joined by spaces
    assert(kui_ui::click_eid(ui, kui_cited_answer::key(base, "tray-copy-btn")));
    answer_frame(ans, ui, dl);
    let clip_all = kui::clipboard_read(ui);
    assert(find(clip_all, "The biggest win is prompt caching:") == 0);
    assert(find(clip_all, "Stream the rest, so people see the first words while the answer is still being written.") > 100);
    kui_ui::advance_test_clock(0.25);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Copied answer & citations"));
    let ca_node = find_node_by_eid(ui, kui_cited_answer::key(base, "tray-copy-btn"));
    assert(ca_node >= 0 && ui.nodes[ca_node].style.border_color.a > 0.25);

    kui_ui::advance_test_clock(2.15);
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.20);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copy"));

    // Hover "Follow up" -> CiteGlideArrow animates right
    assert(kui_ui::hover_eid(ui, kui_cited_answer::key(base, "tray-action")));
    answer_frame(ans, ui, dl);
    assert(ans.hovered_action);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.25);
    answer_frame(ans, ui, dl);
    let arr_st = ui.state_of(kui_cited_answer::key(base, "tray-act-arr"));
    let arr_v, _ = arr_st.primary_slide.value(false);
    assert(arr_v > 0.85);

    // Click "Open source" -> emits OpenSource + shows floating timed toast WITHOUT shifting card height!
    assert(kui_ui::click_eid(ui, kui_cited_answer::open_src_eid(base, 1)));
    answer_frame(ans, ui, dl);
    assert(ans.events.len == 1);
    let saw_open = match ans.events[0] {
        OpenSource ev => ev.source.id == "layout",
        _ => false,
    };
    assert(saw_open);
    kui_ui::advance_test_clock(0.15);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Latency Notes · latencynotes.io"));
    let card_h_toast = ui.bounds_of(kui_cited_answer::key(base, "card")).size.height;
    assert(abs(card_h_toast - card_h_before) < 0.5);

    // Floating toast auto-dismisses after 2.60s
    kui_ui::advance_test_clock(2.65);
    answer_frame(ans, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Latency Notes · latencynotes.io"));

    // Click "Follow up" -> emits ActionClicked + shows floating toast
    assert(kui_ui::click_eid(ui, kui_cited_answer::key(base, "tray-action")));
    answer_frame(ans, ui, dl);
    assert(ans.events.len == 1);
    let saw_act = match ans.events[0] {
        ActionClicked ev => ev.label == "Follow up",
        _ => false,
    };
    assert(saw_act);
    kui_ui::advance_test_clock(0.15);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Follow up: 3"));

    // Copying an unknown source ID is a safe no-op
    ans.clear_events();
    let prev_clip: u8[>..] = str(kui::clipboard_read(ui));
    ans.copy_quote(ui, "does-not-exist");
    assert(ans.events.len == 0);
    assert(kui::clipboard_read(ui) == prev_clip);
}

fn test_keyboard_navigation_and_focus_scoping() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var ans = kui_cited_answer::new("cited-kbd");
    let base = kui_ui::eid_hash("cited-kbd");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "layout");

    // ArrowRight -> "semantic"
    kui_ui::press_key(ui, "ArrowRight");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "semantic");

    // Down -> wraps to "caching"
    kui_ui::press_key(ui, "Down");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "caching");

    // ArrowLeft -> wraps back to "semantic"
    kui_ui::press_key(ui, "ArrowLeft");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "semantic");

    // Up -> "layout"
    kui_ui::press_key(ui, "Up");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "layout");

    // Escape -> closes open source & emits PreviewChanged(None)
    kui_ui::press_key(ui, "Escape");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "");
    assert(ans.events.len == 1);
    let closed_ev = match ans.events[0] {
        PreviewChanged ev => !ev.has_source,
        _ => false,
    };
    assert(closed_ev);

    // Escape again when closed -> no-op
    kui_ui::press_key(ui, "Escape");
    answer_frame(ans, ui, dl);
    assert(ans.events.len == 0);

    // Right when closed -> opens first source ("caching")
    kui_ui::press_key(ui, "Right");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "caching");

    // Escape then Left when closed -> opens last source ("semantic")
    kui_ui::press_key(ui, "Escape");
    answer_frame(ans, ui, dl);
    kui_ui::press_key(ui, "Left");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "semantic");

    // Unrelated focused sibling widget must not have its keys stolen
    ui.begin_frame(1280.0, 820.0);
    let el_s1 = ans.render(ui);
    let ext_btn = kui_ui::div(ui).id("unrelated-widget").role(kgpui::Role.Button).tab_index(0).size(40.0);
    let root_s1 = kui_ui::div(ui).size_full().flex_col().child(ext_btn).child(el_s1);
    kui_ui::finish_frame(ui, dl, root_s1.idx);
    ui.clear_events();

    assert(kui_ui::click_id(ui, "unrelated-widget"));
    kui_ui::press_key(ui, "Escape");
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(1280.0, 820.0);
    let el_s2 = ans.render(ui);
    let ext_btn2 = kui_ui::div(ui).id("unrelated-widget").role(kgpui::Role.Button).tab_index(0).size(40.0);
    let root_s2 = kui_ui::div(ui).size_full().flex_col().child(ext_btn2).child(el_s2);
    kui_ui::finish_frame(ui, dl, root_s2.idx);
    ui.clear_events();
    assert(ans.open_source_id() == "semantic");

    // Focused child of CitedAnswer receives keyboard navigation
    ui.set_focus(kui_cited_answer::source_pill_eid(base, 2), true);
    kui_ui::press_key(ui, "Escape");
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "");
}

fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    // Loading state
    var ans = kui_cited_answer::new("cited-states").with_loading(true);
    let base = kui_ui::eid_hash("cited-states");
    answer_frame(ans, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "3 sources"));
    assert(ui.needs_redraw);

    // Loading under reduced motion stops spinning frames
    ui.reduced_motion = true;
    answer_frame(ans, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state + "Load sample answer" CTA restores content
    ans.set_loading(false);
    ans.set_empty(true);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No cited claims to inspect"));
    assert(kui_ui::drawlist_has_text(dl, "Load sample answer"));

    assert(kui_ui::click_eid(ui, kui_cited_answer::key(base, "restore-cited")));
    answer_frame(ans, ui, dl);
    assert(!ans.empty);
    assert(kui_ui::drawlist_has_text(dl, "3 sources · 12 pages read"));

    // Reduced motion: quote fold & hover preview snap immediately without lingering animation frames
    assert(kui_ui::click_eid(ui, kui_cited_answer::source_pill_eid(base, 1)));
    answer_frame(ans, ui, dl);
    assert(ans.open_source_id() == "");
    assert(find_node_by_eid(ui, kui_cited_answer::key(base, "quote-fold-active")) < 0);

    // Reduced motion toast still displays immediately
    assert(kui_ui::click_eid(ui, kui_cited_answer::key(base, "tray-action")));
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Follow up: 3"));
}

fn test_desktop_1280_mobile_390_and_container_breakpoint() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var ans = kui_cited_answer::new("cited-resp");
    let base = kui_ui::eid_hash("cited-resp");

    // Desktop 1280x800: card caps at 540px, non-compact (measured_width >= 420)
    answer_frame(ans, ui, dl, 1280.0, 800.0);
    answer_frame(ans, ui, dl, 1280.0, 800.0);
    let desk_card = ui.bounds_of(kui_cited_answer::key(base, "card"));
    assert(abs(desk_card.size.width - 540.0) < 1.0);
    assert(ans.measured_width >= 420.0);
    assert(desk_card.origin.x > 0.0 && desk_card.origin.x + desk_card.size.width <= 1280.0);

    // Mobile 390x844: compact mode (<420), outer padding 12px each side -> card width <= 366px
    answer_frame(ans, ui, dl, 390.0, 844.0);
    answer_frame(ans, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(kui_cited_answer::key(base, "card"));
    assert(ans.measured_width < 420.0);
    assert(mob_card.size.width > 300.0 && mob_card.size.width <= 366.5);
    assert(mob_card.origin.x >= 11.5 && mob_card.origin.x + mob_card.size.width <= 390.0);

    // Container-measured breakpoint: 380px parent inside a 1280px desktop viewport must measure ~380px (<420)!
    var ui_narrow = kui_ui::Ui { .. };
    var dl_narrow = kui_ui::DrawList { .. };
    kui::init(ui_narrow);
    var ans_n = kui_cited_answer::new("cited-narrow-box");
    let base_n = kui_ui::eid_hash("cited-narrow-box");
    for _ in 0..2 {
        ui_narrow.begin_frame(1280.0, 800.0);
        let el = ans_n.render(ui_narrow);
        let box_380 = kui_ui::div(ui_narrow).w(380.0).h(800.0).flex_col().child(el);
        let root = kui_ui::div(ui_narrow).size_full().flex_col().child(box_380);
        kui_ui::finish_frame(ui_narrow, dl_narrow, root.idx);
        ui_narrow.clear_events();
    }
    assert(ans_n.measured_width > 370.0 && ans_n.measured_width < 390.0);
    let narrow_card = ui_narrow.bounds_of(kui_cited_answer::key(base_n, "card"));
    assert(narrow_card.size.width <= 356.5);
}

fn test_demo_session_isolation() {
    var ui_a = kui_ui::Ui { .. };
    ui_a.preview_slot = 0;
    var dl_a = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_a);

    var ui_b = kui_ui::Ui { .. };
    ui_b.preview_slot = 1;
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_a, "Quote from Latency Notes"));
    assert(kui_ui::drawlist_has_text(dl_b, "Quote from Latency Notes"));

    // Close quote in Session A (slot 0) via Escape
    kui_ui::press_key(ui_a, "Escape");
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "5 of 6 sentences backed by a source"));

    // Session B (slot 1) must be completely unaffected
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "Quote from Latency Notes"));

    // Fresh Session C reusing slot 0 must reset cleanly via `begin_demo`
    var ui_c = kui_ui::Ui { .. };
    ui_c.preview_slot = 0;
    var dl_c = kui_ui::DrawList { .. };
    kui::init(ui_c);
    demo_frame(ui_c, dl_c);
    assert(kui_ui::drawlist_has_text(dl_c, "Quote from Latency Notes"));
}

fn test_live_auto_highlight_dark_mode_chinese_and_glyph_stack() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    defer kui::reset_theme();

    // Source with empty explicit highlights must trigger automatic fallback in live quote card
    let srcs: kui_cited_answer::CitedSource[5] = [
        kui_cited_answer::cited_source("auto1", "Vector Lab", "Semantic retrieval benchmarks")
            .with_url("https://vectorlab.dev/bench")
            .with_quote("Vector semantic cache answers queries in 40 ms."),
        kui_cited_answer::cited_source("s2", "Beta", "B"),
        kui_cited_answer::cited_source("s3", "Gamma", "G"),
        kui_cited_answer::cited_source("s4", "Delta", "D"),
        kui_cited_answer::cited_source("s5", "Epsilon", "E"),
    ];
    let c_auto: (const u8[:])[1] = ["auto1"];
    let segs: kui_cited_answer::CitedSegment[1] = [
        kui_cited_answer::cited_segment("Add a semantic cache in front of the model for 40 ms hits.")
            .with_citations(c_auto),
    ];
    var ans = kui_cited_answer::new("cited-auto-dark")
        .with_sources(srcs)
        .with_segments(segs)
        .with_pages_read(9)
        .with_default_open("auto1");
    answer_frame(ans, ui, dl);

    // Header shows 5 sources · 9 pages read; glyph stack caps at 4 overlapping glyphs (ml(-4.0))
    assert(kui_ui::drawlist_has_text(dl, "5 sources · 9 pages read"));
    var overlap_glyphs: i64 = 0;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        if abs(ui.nodes[ni].style.margin.left - (-4.0)) < 0.05 {
            overlap_glyphs += 1;
        }
        ni += 1;
    }
    assert(overlap_glyphs == 3); // 4 glyphs -> indices 1, 2, 3 have ml(-4.0)

    // Verify auto-highlighted quote words ("semantic", "cache", "40") received mark_bg (ml(-2.5), rounded(3.0))
    var auto_mark_boxes: i64 = 0;
    var mi: i64 = 0;
    while mi < ui.nodes.len {
        if abs(ui.nodes[mi].style.margin.left - (-2.5)) < 0.05 && abs(ui.nodes[mi].style.padding.left - 2.5) < 0.05 {
            auto_mark_boxes += 1;
        }
        mi += 1;
    }
    assert(auto_mark_boxes == 3);

    // Chinese localization check
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    ui.chinese = true;
    answer_frame(ans, ui, dl);
    kui_ui::advance_test_clock(0.22);
    answer_frame(ans, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "5 个来源 · 9 页已读"));
    assert(kui_ui::drawlist_has_text(dl, "引自 Vector Lab"));
    assert(kui_ui::drawlist_has_text(dl, "打开原文"));
    assert(kui_ui::drawlist_has_text(dl, "复制引文"));
    assert(kui_ui::drawlist_has_text(dl, "继续追问"));
}
