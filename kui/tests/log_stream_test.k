import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.log_stream;

fn ls_frame(
    ls: kui_log_stream::LogStream&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ls.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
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
    let el = kui_log_stream::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx_by_eid(ui: const kui_ui::Ui&, eid: u64) -> i32 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == eid { return i as i32; }
        i += 1;
    }
    -1
}

// Port of Rust unit test #1: `format_bytes_scales_units` + rounding parity checks.
fn test_format_bytes_scales_units() {
    assert(kui_log_stream::format_bytes(0) == "0 B");
    assert(kui_log_stream::format_bytes(512) == "512 B");
    assert(kui_log_stream::format_bytes(890) == "890 B");
    assert(kui_log_stream::format_bytes(1023) == "1023 B");
    assert(kui_log_stream::format_bytes(1024) == "1.0 KB");
    assert(kui_log_stream::format_bytes(1420) == "1.4 KB");
    assert(kui_log_stream::format_bytes(2048) == "2.0 KB");
    assert(kui_log_stream::format_bytes(3840) == "3.8 KB");
    assert(kui_log_stream::format_bytes(3 * 1024 * 1024) == "3.0 MB");
    assert(kui_log_stream::format_bytes(1536 * 1024) == "1.5 MB");
}

// Port of Rust unit test #2: `filters_entries_by_level_and_source` + full domain API.
fn test_filters_entries_by_level_and_source() {
    var entries: kui_log_stream::LogEntry[..8] = [];
    entries.push(
        kui_log_stream::log_entry_new("1", "10:00:01", kui_log_stream::LogLevel.Info, "api", "request ok")
            .with_tag("http")
            .with_field("status", "200")
            .with_field("method", "GET")
            .with_field("path", "/health")
            .with_field("region", "us-east-1")
            .with_field("trace_id", "tr-9041")
    );
    entries.push(
        kui_log_stream::log_entry_new("2", "10:00:02", kui_log_stream::LogLevel.Error, "db", "timeout")
            .with_tag("pool")
    );
    entries.push(
        kui_log_stream::log_entry_new("3", "10:00:03", kui_log_stream::LogLevel.Warn, "api", "retry")
    );

    var ls = kui_log_stream::new("logs-test", "Logs", entries);
    assert(ls.selected_entry_id().len == 0);
    assert(ls.is_follow_tail());
    assert(ls.entries[0].fields.len == 5);
    assert(ls.entries[0].fields[4].key == "trace_id");
    assert(ls.entries[0].fields[4].value == "tr-9041");

    // Exact Rust test assertions
    assert(ls.filtered_count() == 3);
    ls.set_level_filter(kui_log_stream::LevelFilter.Only { level: kui_log_stream::LogLevel.Error });
    assert(ls.filtered_count() == 1);
    ls.set_level_filter(kui_log_stream::LevelFilter.All);
    ls.set_source_filter("api");
    assert(ls.filtered_count() == 2);

    // Clear source filter and verify trimmed case-insensitive query on message, source, and tag
    ls.set_source_filter("");
    ls.set_query("   POOL  ");
    assert(ls.filtered_count() == 1);
    ls.set_query("  ReTrY \t");
    assert(ls.filtered_count() == 1);
    ls.set_query("   ");
    assert(ls.filtered_count() == 3);

    // push_entry, set_entries, set_sources, with_sources
    ls.set_query("");
    ls.push_entry(
        kui_log_stream::log_entry_new("4", "10:00:04", kui_log_stream::LogLevel.Debug, "cache", "miss")
    );
    assert(ls.filtered_count() == 4);

    var srcs: kui_log_stream::LogSource[..4] = [];
    srcs.push(kui_log_stream::log_source_new("api", "api", "edge").with_count(2).with_bytes(1420));
    ls.set_sources(srcs);
    assert(ls.sources.len == 1);
    assert(ls.sources[0].count == 2 && ls.sources[0].bytes == 1420);

    var single: kui_log_stream::LogEntry[..2] = [];
    single.push(kui_log_stream::log_entry_new("only", "10:00:05", kui_log_stream::LogLevel.Info, "api", "fresh"));
    ls.set_entries(single);
    assert(ls.filtered_count() == 1);
}

// Verify initial state hides detail pane, empty sources hides sidebar,
// and clicking rows opens / switches / toggles closed / close-button closes detail pane with >2 fields.
fn test_initial_no_detail_empty_sources_and_row_selection() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);

    var entries: kui_log_stream::LogEntry[..4] = [];
    entries.push(
        kui_log_stream::log_entry_new("r1", "10:15:01.120", kui_log_stream::LogLevel.Info, "gateway", "accepted session from 127.0.0.1")
            .with_tag("http")
            .with_field("status", "200")
            .with_field("latency", "4.2ms")
            .with_field("protocol", "h2")
            .with_field("peer", "127.0.0.1")
            .with_field("bytes_out", "1842")
    );
    entries.push(
        kui_log_stream::log_entry_new("r2", "10:15:02.640", kui_log_stream::LogLevel.Error, "storage", "retryable lock timeout on index flush")
            .with_tag("wal")
            .with_field("attempt", "2")
            .with_field("shard", "s-04")
            .with_field("wait_ms", "240")
    );

    var ls = kui_log_stream::new("ls-empty-src", "Live logs", entries);
    let base = kui_ui::eid_hash("ls-empty-src");

    // 1. Empty sources: sidebar MUST be hidden; initial selection MUST be empty (detail pane hidden).
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id().len == 0);
    assert(find_node_idx_by_eid(ui, kui_log_stream::source_sidebar_eid(base)) < 0);
    assert(find_node_idx_by_eid(ui, kui_log_stream::detail_pane_eid(base)) < 0);
    assert(!kui_ui::drawlist_has_text(dl, "All sources"));
    assert(!kui_ui::drawlist_has_text(dl, "Entry details"));
    assert(kui_ui::drawlist_has_text(dl, "Live logs (2/2)"));

    let rows_no_src = ui.bounds_of(kui_log_stream::rows_eid(base));
    assert(rows_no_src.size.width > 800.0);
    assert(rows_no_src.size.height >= 240.0 && rows_no_src.size.height <= 360.0);

    // 2. Click row "r1" -> opens detail pane on the VERY SAME frame, emits LogEntrySelected, shows all 5 fields!
    assert(kui_ui::click_eid(ui, kui_log_stream::row_eid(base, "r1")));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id() == "r1");
    assert(ls.events.len == 1 && ls.events[0].id == "r1");
    assert(find_node_idx_by_eid(ui, kui_log_stream::detail_pane_eid(base)) >= 0);
    let det_b = ui.bounds_of(kui_log_stream::detail_pane_eid(base));
    assert(abs(det_b.size.width - 240.0) < 1.0);
    assert(kui_ui::drawlist_has_text(dl, "Entry details"));
    assert(kui_ui::drawlist_has_text(dl, "10:15:01.120 · INFO · gateway"));
    assert(kui_ui::drawlist_has_text(dl, "status"));
    assert(kui_ui::drawlist_has_text(dl, "200"));
    assert(kui_ui::drawlist_has_text(dl, "latency"));
    assert(kui_ui::drawlist_has_text(dl, "4.2ms"));
    assert(kui_ui::drawlist_has_text(dl, "protocol"));
    assert(kui_ui::drawlist_has_text(dl, "h2"));
    assert(kui_ui::drawlist_has_text(dl, "peer"));
    assert(kui_ui::drawlist_has_text(dl, "bytes_out"));
    assert(kui_ui::drawlist_has_text(dl, "1842"));

    // 3. Click row "r2" -> switches detail pane immediately and emits LogEntrySelected("r2").
    assert(kui_ui::click_eid(ui, kui_log_stream::row_eid(base, "r2")));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id() == "r2");
    assert(ls.events.len == 1 && ls.events[0].id == "r2");
    assert(kui_ui::drawlist_has_text(dl, "10:15:02.640 · ERROR · storage"));
    assert(kui_ui::drawlist_has_text(dl, "shard"));
    assert(kui_ui::drawlist_has_text(dl, "s-04"));
    assert(kui_ui::drawlist_has_text(dl, "wait_ms"));
    assert(kui_ui::drawlist_has_text(dl, "240"));
    assert(!kui_ui::drawlist_has_text(dl, "bytes_out"));

    // 4. Click already-selected row "r2" again -> closes detail pane immediately.
    assert(kui_ui::click_eid(ui, kui_log_stream::row_eid(base, "r2")));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id().len == 0);
    assert(ls.events.len == 0);
    assert(find_node_idx_by_eid(ui, kui_log_stream::detail_pane_eid(base)) < 0);
    assert(!kui_ui::drawlist_has_text(dl, "Entry details"));

    // 5. Re-open "r1", then close via close button -> closes immediately.
    assert(kui_ui::click_eid(ui, kui_log_stream::row_eid(base, "r1")));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id() == "r1");
    assert(kui_ui::click_eid(ui, kui_log_stream::detail_close_eid(base)));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.selected_entry_id().len == 0);
    assert(find_node_idx_by_eid(ui, kui_log_stream::detail_pane_eid(base)) < 0);
    assert(!kui_ui::drawlist_has_text(dl, "Entry details"));

    // 6. Adding sources makes sidebar appear at exact w(192.0).
    let srcs = kui_log_stream::default_demo_sources();
    ls.set_sources(srcs);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    let sb_b = ui.bounds_of(kui_log_stream::source_sidebar_eid(base));
    assert(abs(sb_b.size.width - 192.0) < 1.0);
    assert(kui_ui::drawlist_has_text(dl, "All sources"));
    assert(kui_ui::drawlist_has_text(dl, "edge · 1.4 KB"));
    assert(kui_ui::drawlist_has_text(dl, "runtime · 3.8 KB"));
    assert(kui_ui::drawlist_has_text(dl, "data · 890 B"));
}

// Verify real search box (`kui::input_line`): no leading icon, w(260), caret blink,
// trimmed typing, Ctrl+A selection highlight, horizontal scroll, Escape clear, and reduced motion.
fn test_search_input_line_caret_blink_trim_and_scroll() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    let demo_entries = kui_log_stream::default_demo_entries();
    let demo_sources = kui_log_stream::default_demo_sources();
    var ls = kui_log_stream::new("ls-search", "Live logs", demo_entries).with_sources(demo_sources);
    let base = kui_ui::eid_hash("ls-search");
    let q_id = kui_log_stream::query_editor_eid(base);
    let q_wrap_id = kui_log_stream::search_wrap_eid(base);

    ls_frame(ls, ui, dl, 1280.0, 820.0);

    // Search box must be w(260.0) with NO leading magnifying glass SVG icon inside q_wrap.
    let qb = ui.bounds_of(q_wrap_id);
    assert(abs(qb.size.width - 260.0) < 1.0);
    let q_wrap_idx = find_node_idx_by_eid(ui, q_wrap_id);
    assert(q_wrap_idx >= 0);
    assert(ui.nodes[q_wrap_idx].child_count == 1);
    let only_child = ui.nodes[q_wrap_idx].first_child;
    assert(only_child >= 0 && ui.nodes[only_child].eid == q_id);
    assert(ui.nodes[only_child].style.role == kgpui::Role.SearchInput);

    // Unfocused initial frame should settle with no RAF requested.
    assert(!ui.needs_redraw);

    // Focus search box via click -> caret renders visible (opacity 1.0) and schedules blink RAF.
    assert(kui_ui::click_eid(ui, q_id));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ui.is_focused(q_id));
    assert(ui.needs_redraw);
    let line_idx0 = find_node_idx_by_eid(ui, q_id);
    assert(line_idx0 >= 0 && ui.nodes[line_idx0].child_count == 2); // text + caret
    let caret0 = ui.nodes[line_idx0].last_child;
    assert(caret0 >= 0 && abs(ui.nodes[caret0].style.opacity - 1.0) < 0.01);

    // Advance 0.55s (> 530ms blink half-period) -> caret blinks off (opacity 0.0).
    kui_ui::advance_test_clock(0.55);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    let line_idx1 = find_node_idx_by_eid(ui, q_id);
    let caret1 = ui.nodes[line_idx1].last_child;
    assert(caret1 >= 0 && abs(ui.nodes[caret1].style.opacity - 0.0) < 0.01);

    // Advance another 0.55s -> caret blinks back on (opacity 1.0).
    kui_ui::advance_test_clock(0.55);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    let line_idx2 = find_node_idx_by_eid(ui, q_id);
    let caret2 = ui.nodes[line_idx2].last_child;
    assert(caret2 >= 0 && abs(ui.nodes[caret2].style.opacity - 1.0) < 0.01);

    // Type padded uppercase query "   WAL   " -> trims whitespace & filters to entry e4 on same frame!
    kui_ui::type_text(ui, "   WAL   ");
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.query_text() == "   WAL   ");
    assert(ls.filtered_count() == 1);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (1/5)"));
    assert(kui_ui::drawlist_has_text(dl, "retryable lock timeout on index flush"));
    assert(!kui_ui::drawlist_has_text(dl, "health check passed"));

    // Ctrl+A activates selection highlight inside `input_line`.
    kui_ui::press_key(ui, "a", false, true, false);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.query_editor.select_all);
    let sel_line = find_node_idx_by_eid(ui, q_id);
    assert(sel_line >= 0 && ui.nodes[sel_line].child_count == 2); // selection overlay + text

    // Escape clears search query and restores all 5 entries immediately.
    kui_ui::press_key(ui, "Escape");
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.query_text().len == 0);
    assert(ls.filtered_count() == 5);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (5/5)"));

    // Type a very long string (> 260px) -> `input_line` shifts text horizontally (left < 0).
    kui_ui::type_text(ui, "abcdefghijklmnopqrstuvwxyz-0123456789-overflow-horizontal-scroll-check");
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.filtered_count() == 0);
    assert(kui_ui::drawlist_has_text(dl, "No matching log entries."));
    let long_line = find_node_idx_by_eid(ui, q_id);
    let text_child = ui.nodes[long_line].first_child;
    assert(text_child >= 0 && ui.nodes[text_child].style.inset_left < -10.0);

    // Under reduced_motion: focused caret stays steady (opacity 1.0) and does NOT request blink RAF.
    kui_ui::press_key(ui, "Escape");
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    kui_ui::advance_test_clock(0.55);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(!ui.needs_redraw);
    let rm_line = find_node_idx_by_eid(ui, q_id);
    let rm_caret = ui.nodes[rm_line].last_child;
    assert(rm_caret >= 0 && abs(ui.nodes[rm_caret].style.opacity - 1.0) < 0.01);
}

// Verify official `components.switch` (42x24 capsule) toggle, spring motion, settling, and reduced motion.
fn test_follow_tail_switch_motion_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let demo_entries = kui_log_stream::default_demo_entries();
    var ls = kui_log_stream::new("ls-sw", "Live logs", demo_entries);
    let sw_eid = kui_log_stream::follow_switch_eid("ls-sw");

    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.is_follow_tail());
    assert(!ui.needs_redraw);

    // Verify official `components.switch` dimensions: outer h(44), Role.Switch, inner 42x24 capsule track.
    let sw_idx = find_node_idx_by_eid(ui, sw_eid);
    assert(sw_idx >= 0);
    assert(ui.nodes[sw_idx].style.role == kgpui::Role.Switch);
    assert(ui.nodes[sw_idx].style.checked);
    let sw_b = ui.bounds_of(sw_eid);
    assert(abs(sw_b.size.height - 44.0) < 1.0);
    let track_idx = ui.nodes[sw_idx].first_child;
    assert(track_idx >= 0);
    assert(abs(ui.nodes[track_idx].layout_bounds.size.width - 42.0) < 0.5);
    assert(abs(ui.nodes[track_idx].layout_bounds.size.height - 24.0) < 0.5);
    let thumb_idx0 = ui.nodes[track_idx].first_child;
    assert(thumb_idx0 >= 0);
    let thumb_left_on = ui.nodes[thumb_idx0].style.inset_left;
    assert(abs(thumb_left_on - 21.0) < 0.5); // 3.0 + 1.0 * 18.0

    // Click switch -> toggles to false immediately and begins 0.30s spring slide + 0.24s tint fade.
    assert(kui_ui::click_eid(ui, sw_eid));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(!ls.is_follow_tail());
    assert(ui.needs_redraw);

    // Mid-flight at +0.08s: thumb is strictly between 3.0 (off) and 21.0 (on).
    kui_ui::advance_test_clock(0.08);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ui.needs_redraw);
    let sw_mid = find_node_idx_by_eid(ui, sw_eid);
    let thumb_mid = ui.nodes[ui.nodes[sw_mid].first_child].first_child;
    let thumb_left_mid = ui.nodes[thumb_mid].style.inset_left;
    assert(thumb_left_mid > 3.5 && thumb_left_mid < 20.5);

    // Settled after +0.90s: thumb rests at left = 3.0 and animation stops (needs_redraw == false).
    kui_ui::advance_test_clock(0.90);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(!ui.needs_redraw);
    let sw_end = find_node_idx_by_eid(ui, sw_eid);
    let thumb_end = ui.nodes[ui.nodes[sw_end].first_child].first_child;
    assert(abs(ui.nodes[thumb_end].style.inset_left - 3.0) < 0.5);

    // Under reduced_motion: toggling switch snaps immediately to left = 21.0 with no animation frames.
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    assert(kui_ui::click_eid(ui, sw_eid));
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    assert(ls.is_follow_tail());
    assert(!ui.needs_redraw);
    let sw_rm = find_node_idx_by_eid(ui, sw_eid);
    let thumb_rm = ui.nodes[ui.nodes[sw_rm].first_child].first_child;
    assert(abs(ui.nodes[thumb_rm].style.inset_left - 21.0) < 0.5);
}

// Verify desktop 1280 layout, multi-line row wrap (NOT truncated), level/source click filters,
// mobile 390 responsive wrapping without overflow, dark+ZH localization, and demo session isolation.
fn test_desktop_mobile_layout_multiline_wrap_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);

    // 1. Multi-line wrap test on desktop 1280: long message row MUST be taller than single-line row.
    var wrap_entries: kui_log_stream::LogEntry[..4] = [];
    wrap_entries.push(
        kui_log_stream::log_entry_new("short", "10:00:01.000", kui_log_stream::LogLevel.Info, "gateway", "ok")
            .with_tag("http")
    );
    wrap_entries.push(
        kui_log_stream::log_entry_new(
            "long",
            "10:00:02.000",
            kui_log_stream::LogLevel.Warn,
            "worker",
            "upstream connection pool exhausted while draining shard replication batch across primary and secondary replicas after retry window expired",
        )
            .with_tag("pool")
    );
    var wrap_ls = kui_log_stream::new("ls-wrap", "Wrap check", wrap_entries)
        .with_sources(kui_log_stream::default_demo_sources());
    let wrap_base = kui_ui::eid_hash("ls-wrap");
    ls_frame(wrap_ls, ui, dl, 1280.0, 820.0);

    let short_h = ui.bounds_of(kui_log_stream::row_eid(wrap_base, "short")).size.height;
    let long_h = ui.bounds_of(kui_log_stream::row_eid(wrap_base, "long")).size.height;
    assert(short_h > 16.0);
    assert(long_h > short_h + 10.0);

    // 2. Demo desktop 1280 layout: p(24.0) wrapper, card max_w(940) centered, no initial detail pane.
    var ui_a = kui_ui::Ui { preview_slot: 0, .. };
    var ui_b = kui_ui::Ui { preview_slot: 1, .. };
    kui::init(ui_a);
    kui::init(ui_b);
    let dbase = kui_ui::eid_hash("story-log-stream");

    demo_frame(ui_a, dl, 1280.0, 820.0);
    let card_desk = ui_a.bounds_of(dbase);
    assert(abs(card_desk.size.width - 940.0) < 1.0);
    assert(abs(card_desk.origin.x - 170.0) < 1.5);
    assert(abs(card_desk.origin.y - 24.0) < 1.0);
    assert(find_node_idx_by_eid(ui_a, kui_log_stream::detail_pane_eid(dbase)) < 0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (5/5)"));
    assert(kui_ui::drawlist_has_text(dl, "edge · 1.4 KB"));
    assert(kui_ui::drawlist_has_text(dl, "runtime · 3.8 KB"));
    assert(kui_ui::drawlist_has_text(dl, "data · 890 B"));

    let sb_desk = ui_a.bounds_of(kui_log_stream::source_sidebar_eid(dbase));
    let rows_desk = ui_a.bounds_of(kui_log_stream::rows_eid(dbase));
    assert(abs(sb_desk.size.width - 192.0) < 1.0);
    assert(rows_desk.size.width >= 320.0);
    assert(rows_desk.origin.x >= sb_desk.origin.x + sb_desk.size.width);

    // Click level chip ERROR (idx 1) -> filters to 1/5 immediately; click All (idx 0) -> back to 5/5.
    assert(kui_ui::click_eid(ui_a, kui_log_stream::level_chip_eid(dbase, 1)));
    demo_frame(ui_a, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (1/5)"));
    assert(kui_ui::drawlist_has_text(dl, "retryable lock timeout on index flush"));

    assert(kui_ui::click_eid(ui_a, kui_log_stream::level_chip_eid(dbase, 0)));
    demo_frame(ui_a, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (5/5)"));

    // Click source item 1 ("worker") -> filters to 2/5 immediately.
    assert(kui_ui::click_eid(ui_a, kui_log_stream::source_item_eid(dbase, 1)));
    demo_frame(ui_a, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (2/5)"));
    assert(kui_ui::drawlist_has_text(dl, "slow query threshold exceeded (86ms)"));
    assert(!kui_ui::drawlist_has_text(dl, "health check passed"));

    // Select row "e3" in slot 0 so detail pane opens side-by-side at 1280.
    assert(kui_ui::click_eid(ui_a, kui_log_stream::row_eid(dbase, "e3")));
    demo_frame(ui_a, dl, 1280.0, 820.0);
    let det_desk = ui_a.bounds_of(kui_log_stream::detail_pane_eid(dbase));
    let rows_with_det = ui_a.bounds_of(kui_log_stream::rows_eid(dbase));
    assert(abs(det_desk.size.width - 240.0) < 1.0);
    assert(rows_with_det.size.width >= 320.0);
    assert(det_desk.origin.x >= rows_with_det.origin.x + rows_with_det.size.width);

    // 3. Session isolation: slot 1 MUST remain completely unaffected (5/5 rows, no detail pane).
    demo_frame(ui_b, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (5/5)"));
    assert(kui_ui::drawlist_has_text(dl, "health check passed"));
    assert(find_node_idx_by_eid(ui_b, kui_log_stream::detail_pane_eid(dbase)) < 0);
    assert(!kui_ui::drawlist_has_text(dl, "Entry details"));

    // 4. Mobile 390x780 layout with sidebar + rows + detail pane open: ZERO horizontal overflow!
    demo_frame(ui_a, dl, 390.0, 780.0);
    let card_mob = ui_a.bounds_of(dbase);
    assert(card_mob.origin.x >= 23.0 && card_mob.origin.x + card_mob.size.width <= 390.5);
    assert(abs(card_mob.size.width - 342.0) < 1.5);

    let sb_mob = ui_a.bounds_of(kui_log_stream::source_sidebar_eid(dbase));
    let rows_mob = ui_a.bounds_of(kui_log_stream::rows_eid(dbase));
    let det_mob = ui_a.bounds_of(kui_log_stream::detail_pane_eid(dbase));
    let q_mob = ui_a.bounds_of(kui_log_stream::search_wrap_eid(dbase));
    let card_right = card_mob.origin.x + card_mob.size.width;

    assert(q_mob.origin.x + q_mob.size.width <= card_right + 0.5);
    assert(sb_mob.origin.x + sb_mob.size.width <= card_right + 0.5);
    assert(rows_mob.origin.x + rows_mob.size.width <= card_right + 0.5);
    assert(det_mob.origin.x + det_mob.size.width <= card_right + 0.5);
    // Stacked vertically on mobile (rows below sidebar, detail pane below rows)
    assert(rows_mob.origin.y >= sb_mob.origin.y + sb_mob.size.height - 0.5);
    assert(det_mob.origin.y >= rows_mob.origin.y + rows_mob.size.height - 0.5);
    // Check EVERY node in the rendered mobile tree stays within 390px viewport width.
    var ni: i64 = 0;
    while ni < ui_a.nodes.len {
        let nb = ui_a.nodes[ni].layout_bounds;
        if nb.size.width > 0.0 && nb.size.height > 0.0 {
            assert(nb.origin.x >= -0.5);
            assert(nb.origin.x + nb.size.width <= 390.5);
        }
        ni += 1;
    }

    // Clicking "All sources" clears source filter back to 5/5 immediately.
    assert(kui_ui::click_eid(ui_a, kui_log_stream::source_all_eid(dbase)));
    demo_frame(ui_a, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Live logs (5/5)"));

    // 5. Dark mode + ZH localization
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui_a);
    ui_a.chinese = true;
    demo_frame(ui_a, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "实时日志 (5/5)"));
    assert(kui_ui::drawlist_has_text(dl, "跟随末尾"));
    assert(kui_ui::drawlist_has_text(dl, "全部来源"));
    assert(kui_ui::drawlist_has_text(dl, "日志详情"));
    kui::reset_theme();
}

// Verify explicit scroll container clamps to max_h(360.0) with >12 rows and preserves scroll state.
fn test_rows_scroll_container_bounds_and_id() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);

    var many: kui_log_stream::LogEntry[..24] = [];
    var idx: i64 = 0;
    while idx < 20 {
        let eid_s = str("log-", idx);
        let msg_s = str("streaming diagnostic event #", idx, " processed successfully");
        many.push(
            kui_log_stream::log_entry_new(eid_s, "10:20:00.000", kui_log_stream::LogLevel.Info, "worker", msg_s)
                .with_tag("stream")
                .with_field("seq", str(idx))
        );
        idx += 1;
    }

    var ls = kui_log_stream::new("ls-scroll", "Stream", many);
    let base = kui_ui::eid_hash("ls-scroll");
    ls_frame(ls, ui, dl, 1280.0, 820.0);

    let rb = ui.bounds_of(kui_log_stream::rows_eid(base));
    assert(rb.size.width >= 320.0);
    assert(abs(rb.size.height - 360.0) < 1.0);

    // Wheel-scroll down inside rows container (negative dy pans down in KGPUI)
    let rc = kui_ui::center(rb);
    kui_ui::wheel_at(ui, rc.x, rc.y, -4.0);
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    let scrolled_y = ui.state_of(kui_log_stream::rows_eid(base)).scroll_y;
    assert(scrolled_y > 0.0);

    // Adding sources shifts rows sibling rank 0 -> 1; explicit id_u64 must preserve scroll_y!
    ls.set_sources(kui_log_stream::default_demo_sources());
    ls_frame(ls, ui, dl, 1280.0, 820.0);
    let after_y = ui.state_of(kui_log_stream::rows_eid(base)).scroll_y;
    assert(abs(after_y - scrolled_y) < 1.0);
}
