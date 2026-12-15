// Comprehensive parity tests for KUI Pro `prompt-explorer` (PromptExplorerScreen):
//   - Port of all 3 Rust unit tests:
//       1. `volume_formatter_and_sparkline_series_match_reference_numbers`
//       2. `suggestion_ranking_prioritizes_prefix_matches_and_blocks_url_mode`
//       3. `screen_switches_modes_and_analyses_bulk_prompts`
//   - Real bulk multi-line auto-growing LongEditor (24 queries, >256 bytes, Cmd/Ctrl+Return)
//   - Bulk last-line autocomplete replacement (preserves earlier lines & analyses all lines)
//   - Floating overlay autocomplete dropdown anchored to composer_bounds.bottom() - 1 (zero layout shift)
//   - Full keyboard navigation (/, Escape, Up/Down/Return, Cmd/Ctrl+Return, Left/Right radio groups)
//   - Inspector starts CLOSED on submit until row click, dynamic workspace subtitle, uncited check ring
//   - Live drifting 160x88 hero aurora RAF vs reduced_motion static freeze
//   - Loading 7-row skeletons, empty states ("No keywords yet", "Nothing rising/falling right now"), timed toast
//   - Full AppShell (Northwind, 5-item nav, Conversations active, side_cards, Flat/Inset, standalone, <680px drawer)
//   - Responsive breakpoints (<540 stack, <500 mobile, <760 tight, <620 sparkline cutoff), monochrome switch (zero duplicate labels)
//   - Dark mode, Chinese i18n, and preview_slot session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.prompt_explorer;

fn pex_frame(
    s: kui_prompt_explorer::PromptExplorerScreen&,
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
    let el = kui_prompt_explorer::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

fn count_exact_text(dl: const kui_ui::DrawList&, needle: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == needle { cnt += 1; }
    }
    cnt
}

// 1. Direct port of Rust `volume_formatter_and_sparkline_series_match_reference_numbers`
fn test_volume_formatter_and_sparkline_series_match_reference_numbers() {
    assert(kui_prompt_explorer::format_volume(205000) == "205k");
    assert(kui_prompt_explorer::format_volume(88100) == "88.1k");
    assert(kui_prompt_explorer::format_volume(2100) == "2.1k");
    assert(kui_prompt_explorer::format_volume(35000) == "35k");
    assert(kui_prompt_explorer::format_volume(1260000) == "1.3M");
    assert(kui_prompt_explorer::format_prompt_volume(1200000) == "1.2M");
    assert(kui_prompt_explorer::format_volume(999950) == "1M");
    assert(kui_prompt_explorer::format_volume(999950000) == "1B");
    assert(kui_prompt_explorer::format_volume(42) == "42");
    assert(kui_prompt_explorer::format_volume(0) == "0");
    assert(kui_prompt_explorer::format_volume(-2100) == "2.1k");

    assert(kui_prompt_explorer::format_signed_delta(2100) == "+2.1k");
    assert(kui_prompt_explorer::format_signed_delta(-2100) == "−2.1k");
    assert(kui_prompt_explorer::format_signed_delta(0) == "0");

    let trend = kui_prompt_explorer::deterministic_trend("generative ai tools", 135000, 2100);
    assert(trend.len == 12);
    // Exact bit-for-bit match against Rust UTF-16 hash + IEEE-754 f64 LCG + floor(val + 0.5)
    let expected: i64[12] = [122353, 121257, 129927, 131695, 131480, 123156, 131808, 131338, 137305, 131209, 135838, 127746];
    for i in 0..12 { assert(trend[i] == expected[i]); }
    var min_v = trend[0];
    var max_v = trend[0];
    for i in 1..12 {
        if trend[i] < min_v { min_v = trend[i]; }
        if trend[i] > max_v { max_v = trend[i]; }
    }
    assert(max_v > min_v);

    // Determinism + UTF-16 multi-byte & astral safety
    let trend2 = kui_prompt_explorer::deterministic_trend("generative ai tools", 135000, 2100);
    for i in 0..12 { assert(trend[i] == trend2[i]); }
    let cjk_trend = kui_prompt_explorer::deterministic_trend("生成式 AI 工具 🚀", 50000, 1200);
    assert(cjk_trend.len == 12);
}

// 2. Direct port of Rust `suggestion_ranking_prioritizes_prefix_matches_and_blocks_url_mode`
fn test_suggestion_ranking_prioritizes_prefix_matches_and_blocks_url_mode() {
    let catalog = kui_prompt_explorer::default_prompt_catalog();
    assert(catalog.len == 26);

    let hits = kui_prompt_explorer::rank_suggestions("aeo", kui_prompt_explorer::PromptAnalyseMode.Keyword, catalog);
    assert(hits.len == 3);
    assert(hits[0].text == "aeo");
    assert(hits[1].text == "aeo tools");
    assert(hits[2].text == "seo vs aeo");

    let url_hits = kui_prompt_explorer::rank_suggestions("aeo", kui_prompt_explorer::PromptAnalyseMode.Url, catalog);
    assert(url_hits.len == 0);

    let blank_hits = kui_prompt_explorer::rank_suggestions("   ", kui_prompt_explorer::PromptAnalyseMode.Keyword, catalog);
    assert(blank_hits.len == 0);

    // Cap at 5 suggestions even when more match
    let nw_hits = kui_prompt_explorer::rank_suggestions("northwind", kui_prompt_explorer::PromptAnalyseMode.Keyword, catalog);
    assert(nw_hits.len == 5);

    let result = kui_prompt_explorer::synthesize_prompt_result("northwind vs semrush", catalog);
    assert(result.volume == 195000);
    assert(result.change == 2100);
    assert(result.share >= 0.04 && result.share <= 0.75);
    assert(result.trend.len == 12);

    // Engine breakdown returns 4 clamped shares
    let eng = kui_prompt_explorer::synthesize_engine_breakdown("northwind vs semrush", result.share);
    for i in 0..4 {
        assert(eng[i] >= 0.01 && eng[i] <= 0.96);
    }
}

// 3. Direct port of Rust `screen_switches_modes_and_analyses_bulk_prompts`
fn test_screen_switches_modes_and_analyses_bulk_prompts() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("test-pex")
        .with_bulk_analysis(true)
        .with_trend_direction(kui_prompt_explorer::PromptTrendDirection.Falling);
    assert(s.is_bulk_analysis());
    assert(s.trend_direction() == kui_prompt_explorer::PromptTrendDirection.Falling);
    assert(!s.has_analysis());
    assert(s.selected_result_index() == -1);

    let qs: (const u8[:])[3] = ["Northwind ai", "geo", "  "];
    s.analyse_queries(qs);
    assert(s.has_analysis());
    let res = s.results();
    assert(res.len == 2);
    assert(res[0].text == "Northwind ai");
    assert(res[1].volume == 133000);
    // Inspector MUST stay closed on submit until user clicks a row
    assert(s.selected_result_index() == -1);

    s.set_mode(kui_prompt_explorer::PromptAnalyseMode.Url);
    assert(!s.is_bulk_analysis());
    assert(s.mode() == kui_prompt_explorer::PromptAnalyseMode.Url);

    // Bulk cannot be enabled while in URL mode
    s.set_bulk_analysis(true);
    assert(!s.is_bulk_analysis());

    s.clear_analysis();
    assert(!s.has_analysis());
    assert(s.results().len == 0);

    // Check emitted events
    let evs = s.events();
    assert(evs.len == 3);
    let ok0 = match evs[0] {
        Analyse a => a.count == 2 && a.mode == kui_prompt_explorer::PromptAnalyseMode.Keyword && a.first_prompt == "Northwind ai",
        _ => false,
    };
    let ok1 = match evs[1] {
        ModeChanged mc => mc.mode == kui_prompt_explorer::PromptAnalyseMode.Url,
        _ => false,
    };
    let ok2 = match evs[2] {
        ClearAnalysis => true,
        _ => false,
    };
    assert(ok0 && ok1 && ok2);
}

// 4. Real bulk multi-line auto-growing LongEditor (24 queries, >256 bytes, Cmd/Ctrl+Return)
fn test_bulk_multiline_long_editor_auto_grow_and_command_submit() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("pex-bulk").with_bulk_analysis(true);
    let base = kui_ui::eid_hash("pex-bulk");
    let wrap_id = kui_prompt_explorer::key(base, "composer-field-wrap");

    pex_frame(s, ui, dl);
    let h_initial = ui.bounds_of(wrap_id).size.height;
    assert(h_initial >= 67.0 && h_initial <= 69.0);

    // Focus editor and type 5 lines using Return (inserts newline in Bulk mode when dropdown closed/empty)
    ui.set_focus(s.editor.id, false);
    kui_ui::type_text(ui, "custom query alpha");
    pex_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    kui_ui::type_text(ui, "custom query beta");
    pex_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    kui_ui::type_text(ui, "custom query gamma");
    pex_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    kui_ui::type_text(ui, "custom query delta");
    pex_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    kui_ui::type_text(ui, "custom query epsilon");
    kui_ui::advance_test_clock(0.25);
    pex_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    pex_frame(s, ui, dl);

    // Auto-growing height: 5 rows -> 5*22 + 18 = 128px (between 68 and 148)
    let h_grown = ui.bounds_of(wrap_id).size.height;
    assert(h_grown > h_initial + 40.0 && h_grown <= 149.0);
    assert(kui_ui::drawlist_has_text(dl, "5 prompts"));
    assert(!s.has_analysis());

    // Cmd+Return triggers analysis via command_submit: true
    kui_ui::press_key(ui, "Return", false, false, true);
    pex_frame(s, ui, dl);
    assert(s.has_analysis());
    assert(s.results().len == 5);
    assert(s.results()[0].text == "custom query alpha");
    assert(s.results()[4].text == "custom query epsilon");

    // Verify 24 bulk queries (> 6, > 256 bytes total!) via LongEditor & Ctrl+Return
    var big_bulk: u8[>..] = [];
    for qi in 0..24 {
        if qi > 0 { big_bulk.push('\n'); }
        big_bulk.append(str("enterprise ai visibility prompt #", qi + 1));
    }
    assert(big_bulk.len > 600);
    kui::long_set_text(s.editor, big_bulk);
    pex_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    pex_frame(s, ui, dl);
    // Clamped at max auto-grow height 148px
    let h_max = ui.bounds_of(wrap_id).size.height;
    assert(h_max >= 147.0 && h_max <= 149.0);
    assert(kui_ui::drawlist_has_text(dl, "24 prompts"));

    kui_ui::press_key(ui, "Return", false, true, false);
    pex_frame(s, ui, dl);
    assert(s.has_analysis());
    assert(s.results().len == 24);
    assert(s.results()[0].text == "enterprise ai visibility prompt #1");
    assert(s.results()[23].text == "enterprise ai visibility prompt #24");
}

// 5. Bulk last-line suggestion replacement (preserves earlier lines & analyses ALL lines)
fn test_bulk_last_line_suggestion_replacement() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("pex-bulk-pick").with_bulk_analysis(true);
    pex_frame(s, ui, dl);

    ui.set_focus(s.editor.id, false);
    kui::long_set_text(s.editor, "northwind ai\naeo");
    pex_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    pex_frame(s, ui, dl);

    // Dropdown should open for last line "aeo" -> ["aeo", "aeo tools", "seo vs aeo"]
    // Highlighted completion splits "aeo tools" into highlighted "aeo" + muted " tools"
    assert(s.dropdown_open);
    assert(kui_ui::drawlist_has_text(dl, "Relevant searches"));
    assert(kui_ui::drawlist_has_text(dl, "aeo"));
    assert(kui_ui::drawlist_has_text(dl, " tools"));

    // Press Down to select index 1 ("aeo tools") and plain Return to pick
    kui_ui::press_key(ui, "Down");
    pex_frame(s, ui, dl);
    assert(s.active_suggestion == 1);

    kui_ui::press_key(ui, "Return");
    pex_frame(s, ui, dl);

    // MUST replace ONLY the last line, keeping "northwind ai" intact, and analyse BOTH lines!
    assert(s.editor.value == "northwind ai\naeo tools");
    assert(!s.dropdown_open);
    assert(s.has_analysis());
    assert(s.results().len == 2);
    assert(s.results()[0].text == "northwind ai");
    assert(s.results()[1].text == "aeo tools");
    assert(s.results()[1].volume == 22700);

    // Clicking a suggestion row in Bulk mode also replaces ONLY the last line & preserves earlier lines
    let base = kui_ui::eid_hash("pex-bulk-pick");
    kui::long_set_text(s.editor, "northwind ai\naeo tools\ngeo");
    s.dropdown_open = true;
    pex_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    pex_frame(s, ui, dl);
    // Option 1 for "geo" is "geo vs seo"
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 151)));
    pex_frame(s, ui, dl);
    assert(s.editor.value == "northwind ai\naeo tools\ngeo vs seo");
    assert(s.results().len == 3);
    assert(s.results()[0].text == "northwind ai");
    assert(s.results()[1].text == "aeo tools");
    assert(s.results()[2].text == "geo vs seo");
}

// 6. Floating overlay autocomplete dropdown anchored to composer_bounds.bottom() - 1 + keyboard shortcuts
fn test_floating_dropdown_overlay_and_keyboard_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("pex-drop");
    let base = kui_ui::eid_hash("pex-drop");
    let kw_card_id = kui_prompt_explorer::key(base, "keywords-card");
    let comp_box_id = kui_prompt_explorer::key(base, "composer-box");
    let overlay_id = kui_prompt_explorer::key(base, "relevant-overlay");

    pex_frame(s, ui, dl);
    pex_frame(s, ui, dl);
    let kw_y_closed = ui.bounds_of(kw_card_id).origin.y;
    assert(!has_node_eid(ui, overlay_id));

    // Unfocused "/" shortcut focuses editor
    kui_ui::press_key(ui, "/");
    pex_frame(s, ui, dl);
    assert(ui.is_focused(s.editor.id));

    // Type "aeo" to open floating dropdown
    kui_ui::type_text(ui, "aeo");
    pex_frame(s, ui, dl);
    pex_frame(s, ui, dl);

    assert(has_node_eid(ui, overlay_id));
    let cb = ui.bounds_of(comp_box_id);
    let ob = ui.bounds_of(overlay_id);
    let kw_y_open = ui.bounds_of(kw_card_id).origin.y;

    // Anchored directly to composer_bounds.bottom() - 1 (with zero page layout shift!)
    assert(abs(ob.origin.y - (cb.origin.y + cb.size.height - 1.0)) < 2.0);
    assert(abs(ob.size.width - cb.size.width) < 2.0);
    assert(abs(kw_y_open - kw_y_closed) < 0.5);

    // Verify Up/Down wrapping & hover active_suggestion highlight
    kui_ui::press_key(ui, "Down");
    pex_frame(s, ui, dl);
    assert(s.active_suggestion == 1);
    kui_ui::press_key(ui, "Up");
    pex_frame(s, ui, dl);
    assert(s.active_suggestion == 0);
    kui_ui::press_key(ui, "Up");
    pex_frame(s, ui, dl);
    assert(s.active_suggestion == 2);

    // Hover option 1 updates active_suggestion
    assert(kui_ui::hover_eid(ui, kui_ui::eid_index(base, 151)));
    pex_frame(s, ui, dl);
    assert(s.active_suggestion == 1);

    // Escape while focused closes dropdown (does not clear results)
    kui_ui::press_key(ui, "Escape");
    pex_frame(s, ui, dl);
    assert(!s.dropdown_open);
    assert(!has_node_eid(ui, overlay_id));

    // Down re-opens dropdown in single-line mode; Return picks active suggestion ("aeo")
    kui_ui::press_key(ui, "Down");
    pex_frame(s, ui, dl);
    assert(s.dropdown_open && s.active_suggestion == 0);
    kui_ui::press_key(ui, "Return");
    pex_frame(s, ui, dl);
    assert(s.has_analysis() && s.results().len == 1 && s.results()[0].text == "aeo");

    // Unfocused Escape clears results
    ui.clear_focus();
    pex_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    pex_frame(s, ui, dl);
    assert(!s.has_analysis());

    // RadioGroup Left/Right keyboard nav on Mode & Trend switchers
    ui.set_focus(kui_prompt_explorer::key(base, "mode-keyword"), true);
    kui_ui::press_key(ui, "Right");
    pex_frame(s, ui, dl);
    assert(s.mode() == kui_prompt_explorer::PromptAnalyseMode.Url);
    kui_ui::press_key(ui, "Left");
    pex_frame(s, ui, dl);
    assert(s.mode() == kui_prompt_explorer::PromptAnalyseMode.Keyword);

    ui.set_focus(kui_prompt_explorer::key(base, "trend-rising"), true);
    kui_ui::press_key(ui, "Right");
    pex_frame(s, ui, dl);
    assert(s.trend_direction() == kui_prompt_explorer::PromptTrendDirection.Falling);
}

// 7. Inspector starts CLOSED until row click, dynamic workspace subtitle, uncited check ring
fn test_inspector_closed_on_submit_and_opens_on_row_click() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("pex-insp")
        .with_workspace("Contoso");
    let base = kui_ui::eid_hash("pex-insp");
    let insp_id = kui_prompt_explorer::key(base, "res-inspector");

    // Pick a prompt with low share so at least one engine card is uncited (< 0.20)
    let qs: (const u8[:])[2] = ["northwind ai", "geo"];
    s.analyse_queries(qs);
    pex_frame(s, ui, dl);
    pex_frame(s, ui, dl);

    // Inspector MUST NOT be rendered right after submit
    assert(s.selected_result_index() == -1);
    assert(!has_node_eid(ui, insp_id));
    assert(!kui_ui::drawlist_has_text(dl, "Answer engine breakdown"));

    // Click result row 0 -> inspector opens with dynamic workspace ("Contoso")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 300)));
    pex_frame(s, ui, dl);
    pex_frame(s, ui, dl);

    assert(s.selected_result_index() == 0);
    assert(has_node_eid(ui, insp_id));
    assert(kui_ui::drawlist_has_text(dl, "Answer engine breakdown · Contoso"));
    assert(kui_ui::drawlist_has_text(dl, "ChatGPT"));
    assert(kui_ui::drawlist_has_text(dl, "Perplexity"));
    assert(kui_ui::drawlist_has_text(dl, "AI Overviews"));
    assert(kui_ui::drawlist_has_text(dl, "Claude"));

    // Clicking the same row toggles inspector closed
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 300)));
    pex_frame(s, ui, dl);
    assert(s.selected_result_index() == -1);
    assert(!has_node_eid(ui, insp_id));
}

// 8. Live drifting 160x88 hero aurora RAF vs reduced_motion static freeze
fn test_hero_aurora_raf_drift_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::standalone("pex-hero");
    ui.reduced_motion = false;

    pex_frame(s, ui, dl, 900.0, 720.0);
    assert(dl.rasters.len == 1);
    assert(dl.rasters[0].width == 160 && dl.rasters[0].height == 88);
    assert(ui.needs_redraw);
    // Capture sample pixels at t=100s
    let off0 = dl.rasters[0].offset;
    let sample_idx = (30 * 160 + 40) * 4;
    let r0 = dl.pixels[off0 + sample_idx];
    let g0 = dl.pixels[off0 + sample_idx + 1];
    let b0 = dl.pixels[off0 + sample_idx + 2];

    // Advance 3.0s -> drifting aurora changes pixels and keeps requesting RAF
    kui_ui::advance_test_clock(3.0);
    pex_frame(s, ui, dl, 900.0, 720.0);
    assert(ui.needs_redraw);
    let off1 = dl.rasters[0].offset;
    let r1 = dl.pixels[off1 + sample_idx];
    let g1 = dl.pixels[off1 + sample_idx + 1];
    let b1 = dl.pixels[off1 + sample_idx + 2];
    assert(r0 != r1 || g0 != g1 || b0 != b1);

    // Enable reduced_motion -> settles after layout and freezes hero pixels (no RAF)
    ui.reduced_motion = true;
    pex_frame(s, ui, dl, 900.0, 720.0);
    pex_frame(s, ui, dl, 900.0, 720.0);
    assert(!ui.needs_redraw);
    let off_rm0 = dl.rasters[0].offset;
    let rm_r0 = dl.pixels[off_rm0 + sample_idx];
    let rm_g0 = dl.pixels[off_rm0 + sample_idx + 1];
    let rm_b0 = dl.pixels[off_rm0 + sample_idx + 2];

    kui_ui::advance_test_clock(4.0);
    pex_frame(s, ui, dl, 900.0, 720.0);
    assert(!ui.needs_redraw);
    let off_rm1 = dl.rasters[0].offset;
    assert(dl.pixels[off_rm1 + sample_idx] == rm_r0);
    assert(dl.pixels[off_rm1 + sample_idx + 1] == rm_g0);
    assert(dl.pixels[off_rm1 + sample_idx + 2] == rm_b0);
}

// 9. Loading skeletons, empty states, and empty-submit timed toast
fn test_loading_empty_states_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // Loading state wins over empty & hides keyword text
    var s = kui_prompt_explorer::standalone("pex-states").with_loading(true).with_empty(true);
    assert(s.is_loading() && s.is_empty());
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Northwind ai"));
    assert(!kui_ui::drawlist_has_text(dl, "No keywords yet"));

    // Empty state renders "No keywords yet"
    s.set_loading(false);
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No keywords yet"));

    // Empty rising / falling custom columns render direction-specific empty captions
    s.set_empty(false);
    var empty_items: kui_prompt_explorer::PromptKeywordItem[..1] = [];
    s = s.with_rising(empty_items).with_falling(empty_items);
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Nothing rising right now"));

    s.set_trend_direction(kui_prompt_explorer::PromptTrendDirection.Falling);
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Nothing falling right now"));

    // Empty submit triggers timed toast ("Type a prompt first") and auto-dismisses after 2.65s
    assert(kui_ui::click_id(ui, "pex-states-analyse-btn"));
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Type a prompt first"));

    kui_ui::advance_test_clock(2.65);
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Type a prompt first"));

    // URL mode empty submit triggers "Paste a page's address first"
    s.set_mode(kui_prompt_explorer::PromptAnalyseMode.Url);
    assert(kui_ui::click_id(ui, "pex-states-analyse-btn"));
    pex_frame(s, ui, dl, 960.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Paste a page's address first"));
}

// 10. Full AppShell, monochrome Bulk switch (ZERO duplicate labels), responsive breakpoints & session isolation
fn test_app_shell_breakpoints_monochrome_switch_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_prompt_explorer::new("pex-shell")
        .with_title("Custom Explorer Title")
        .with_user("Jordan Lee", "jordan@northwind.ai");

    // Desktop inside full AppShell: Northwind, 5 nav items, side cards, Getting started 13% done, single Bulk label
    pex_frame(s, ui, dl, 1280.0, 820.0);
    pex_frame(s, ui, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Overview"));
    assert(kui_ui::drawlist_has_text(dl, "Answer Engine Insights"));
    assert(kui_ui::drawlist_has_text(dl, "My Website"));
    assert(kui_ui::drawlist_has_text(dl, "Conversations"));
    assert(kui_ui::drawlist_has_text(dl, "Actions"));
    assert(kui_ui::drawlist_has_text(dl, "New in Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "13% done ·"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
    assert(kui_ui::drawlist_has_text(dl, "Custom Explorer Title"));
    // ZERO duplicate "Bulk analysis" labels!
    assert(count_exact_text(dl, "Bulk analysis") == 1);

    // Click monochrome Bulk switch -> toggles cleanly on the click frame
    assert(kui_ui::click_id(ui, "pex-shell-bulk-sw"));
    pex_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.is_bulk_analysis());

    // Mobile (<680px AppShell drawer + <500px mobile hero + <540px stacked cols)
    pex_frame(s, ui, dl, 412.0, 820.0);
    pex_frame(s, ui, dl, 412.0, 820.0);
    assert(!kui_ui::drawlist_has_text(dl, "New in Northwind"));
    let shell_base = kui_prompt_explorer::key(kui_ui::eid_hash("pex-shell"), "shell");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    pex_frame(s, ui, dl, 412.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "New in Northwind"));

    // Verify sparkline cutoff breakpoint: show_spark = with_spark && !mobile && width >= 620
    var s_bp = kui_prompt_explorer::standalone("pex-bp");
    var dl_bp = kui_ui::DrawList { .. };
    pex_frame(s_bp, ui, dl_bp, 610.0, 820.0);
    pex_frame(s_bp, ui, dl_bp, 610.0, 820.0);
    let tris_narrow = dl_bp.tri_ranges.len;
    pex_frame(s_bp, ui, dl_bp, 640.0, 820.0);
    pex_frame(s_bp, ui, dl_bp, 640.0, 820.0);
    let tris_wide = dl_bp.tri_ranges.len;
    // Crossing 620px mounts all 7 trending sparklines
    assert(tris_wide >= tris_narrow + 7);

    // Flat layout & Dark + Chinese i18n
    var s_flat = kui_prompt_explorer::new("pex-flat").with_layout(kui::AppShellLayout.Flat);
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    pex_frame(s_flat, ui, dl, 1200.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "热门关键词"));
    assert(kui_ui::drawlist_has_text(dl, "趋势关键词"));
    assert(kui_ui::drawlist_has_text(dl, "批量分析"));
    kui::reset_theme();

    // Session isolation across preview_slot 0 vs preview_slot 1
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 820.0);
    demo_frame(ui1, dl1, 1280.0, 820.0);
    // Toggle Falling in slot 0 only
    let demo_base = kui_ui::eid_hash("prompt-explorer");
    assert(kui_ui::click_eid(ui0, kui_prompt_explorer::key(demo_base, "trend-falling")));
    demo_frame(ui0, dl0, 1280.0, 820.0);
    demo_frame(ui1, dl1, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl0, "best seo tools 2026"));
    assert(!kui_ui::drawlist_has_text(dl1, "best seo tools 2026"));
    assert(kui_ui::drawlist_has_text(dl1, "generative ai tools"));
}
