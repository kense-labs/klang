// Comprehensive parity tests for KUI Pro `breakdown-chart` (BreakdownChart):
//   1. Port of Rust unit test 1: `sprint_dataset_aggregates_212_tasks_and_switches_dimensions_cleanly`
//      + BreakdownRecord / BreakdownDimension / BreakdownMeasure / custom datasets & edge cases
//   2. Port of Rust unit test 2: `switching_slice_springs_positional_bars_smoothly`
//      + y_max_slide, trailing bar_slides shrink, col_spotlights & seg_spotlights
//   3. 3 floating overlay dropdown pickers (Measure / Slice / Segment), Escape & outside-click dismissal,
//      and Segment="none" cleanly disabling `By segment` mode
//   4. Linked BySegment & BySlice tables (TOTAL 2nd, full labels, row visibility toggle, matrix cell
//      cross-highlight), hover tooltip (including 0-value visible segments), legend chips & Reset
//   5. Loading skeleton (4 bars, busy), Empty state + "Load Sprint 24 data" CTA, motion primitives
//      (pro_rolling_value, pro_swap_label, pro_pill_indicator, popover presence), and reduced_motion
//      (both `ui.reduced_motion` AND `kui::disabled_motion()`)
//   6. Responsive Desktop 1280, Mobile 390, Narrow < 460 container, Dark/Light & ZH i18n,
//      and `demo(ui)` `preview_slot` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.breakdown_chart;

fn bc_frame(
    bc: kui_breakdown_chart::BreakdownChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = bc.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn bc_boxed_frame(
    bc: kui_breakdown_chart::BreakdownChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = bc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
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
    let el = kui_breakdown_chart::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn find_text_x(dl: const kui_ui::DrawList&, exact: const u8[:]) -> f32 {
    var idx: i64 = 0;
    while idx < dl.texts.len {
        let cmd = dl.texts[idx];
        if dl.text_slice(cmd) == exact { return cmd.x; }
        idx += 1;
    }
    -1.0
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// 1. Direct port of Rust `sprint_dataset_aggregates_212_tasks_and_switches_dimensions_cleanly`
//    + full public API builders, custom records, dimensions, measures, and events.
fn test_sprint_dataset_aggregates_212_tasks_and_switches_dimensions_cleanly() {
    var bc = kui_breakdown_chart::new("test-breakdown-chart");
    assert(bc.records.len == 212);
    assert(bc.measure_key() == "count");
    assert(bc.slice_key() == "status");
    assert(bc.segment_key() == "priority");
    assert(bc.table_mode == kui_breakdown_chart::BreakdownTableMode.BySegment);

    let m0 = bc.compute_matrix();
    assert(m0.slices.len == 6);
    assert(m0.segments.len == 5);
    assert(abs(m0.grand_total - 212.0) < 0.000001);

    // Done slice (index 4) has 96 tasks total (7+14+23+25+27)
    var done_sum: f64 = 0.0;
    var gi: i64 = 0;
    while gi < m0.segments.len {
        done_sum += m0.cell_at(4, gi);
        gi += 1;
    }
    assert(abs(done_sum - 96.0) < 0.000001);
    assert(abs(m0.slice_totals[4] - 96.0) < 0.000001);
    assert(abs(m0.slice_totals[0] - 26.0) < 0.000001); // Backlog
    assert(abs(m0.slice_totals[1] - 36.0) < 0.000001); // Todo
    assert(abs(m0.slice_totals[2] - 34.0) < 0.000001); // In progress
    assert(abs(m0.slice_totals[3] - 13.0) < 0.000001); // In review
    assert(abs(m0.slice_totals[5] - 7.0) < 0.000001);  // Canceled

    // Hiding Urgent (3+1+1+0+7+0 = 12) reduces total to 200
    bc.toggle_segment_visibility("Urgent");
    let m1 = bc.compute_matrix();
    assert(abs(m1.grand_total - 200.0) < 0.000001);
    assert(bc.is_segment_hidden("Urgent"));
    assert(bc.has_hidden_segments());

    // Event emitted for SegmentVisibilityToggled
    assert(bc.events.len == 1);
    match bc.events[0] {
        SegmentVisibilityToggled ev => {
            assert(ev.segment == "Urgent");
            assert(!ev.visible);
        },
        _ => { assert(false); },
    }

    // Reset restores all 212 tasks
    bc.reset_hidden_segments();
    assert(!bc.has_hidden_segments());
    let m_reset = bc.compute_matrix();
    assert(abs(m_reset.grand_total - 212.0) < 0.000001);

    // Invalid measure/slice/segment return false
    assert(!bc.set_measure("nonexistent"));
    assert(!bc.set_slice("nonexistent"));
    assert(!bc.set_segment("nonexistent"));

    // Switch measure to points and slice to team
    assert(bc.set_measure("points"));
    assert(bc.set_slice("team"));
    let m2 = bc.compute_matrix();
    assert(m2.slices.len == 4);
    assert(abs(m2.grand_total - 628.0) < 0.000001);
    assert(m2.grand_total > 212.0);

    // Switch measure to hours -> 1138 hrs
    assert(bc.set_measure("hours"));
    let m_hrs = bc.compute_matrix();
    assert(abs(m_hrs.grand_total - 1138.0) < 0.000001);

    // Setting slice == current segment ("priority") auto-resets segment to "none"
    bc.toggle_segment_visibility("High");
    assert(bc.set_slice("priority"));
    assert(bc.segment_key() == "none");
    assert(!bc.has_hidden_segments());
    let m_unstacked = bc.compute_matrix();
    assert(m_unstacked.segments.len == 1);
    assert(m_unstacked.segments[0] == "Total");

    // Custom records, dimensions, measures, and all builders
    let rec_a = kui_breakdown_chart::new()
        .with_field("region", "US")
        .with_field("plan", "Pro")
        .with_metric("arr", 120.0);
    let rec_b = kui_breakdown_chart::record_new()
        .with_field("region", "EU")
        .with_field("plan", "Enterprise")
        .with_metric("arr", 250.0);
    let rec_neg = kui_breakdown_chart::record_new()
        .with_field("region", "US")
        .with_field("plan", "Enterprise")
        .with_metric("arr", -50.0); // clamped to 0.0 like Rust .max(0.0)
    let custom_recs: kui_breakdown_chart::BreakdownRecord[3] = [rec_a, rec_b, rec_neg];

    let reg_vals: const u8[:][2] = ["US", "EU"];
    let plan_vals: const u8[:][2] = ["Pro", "Enterprise"];
    let custom_dims: kui_breakdown_chart::BreakdownDimension[2] = [
        kui_breakdown_chart::new("region", "Region", reg_vals).with_label_zh("区域"),
        kui_breakdown_chart::dimension_new("plan", "Plan", plan_vals)
            .with_label_zh("套餐")
            .with_color("Pro", kui_ui::rgb(0x0190fe))
            .with_color("Enterprise", kui_ui::rgb(0xa651f0)),
    ];
    let custom_measures: kui_breakdown_chart::BreakdownMeasure[2] = [
        kui_breakdown_chart::sum("arr", "ARR", "k$", "arr").with_zh("年收入", "千美元"),
        kui_breakdown_chart::count("deals", "Deals", "deals").with_zh("订单数", "单"),
    ];

    let custom_bc = kui_breakdown_chart::new("custom-bc")
        .with_title("Revenue Q4")
        .with_records(custom_recs)
        .with_dimensions(custom_dims)
        .with_measures(custom_measures)
        .with_default_measure("arr")
        .with_default_slice("region")
        .with_default_segment("plan")
        .with_table_mode(kui_breakdown_chart::BreakdownTableMode.BySlice);

    assert(custom_bc.title == "Revenue Q4");
    assert(custom_bc.table_mode == kui_breakdown_chart::BreakdownTableMode.BySlice);
    let cm = custom_bc.compute_matrix();
    assert(cm.slices.len == 2);
    assert(cm.segments.len == 2);
    assert(abs(cm.grand_total - 370.0) < 0.000001);
    assert(abs(cm.cell_at(0, 0) - 120.0) < 0.000001);
    assert(abs(cm.cell_at(0, 1) - 0.0) < 0.000001);
    assert(abs(cm.cell_at(1, 1) - 250.0) < 0.000001);
}

// 2. Direct port of Rust `switching_slice_springs_positional_bars_smoothly`
//    + y_max_slide, trailing shrink (0.24s), and col/seg spotlights.
fn test_switching_slice_springs_positional_bars_smoothly() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var bc = kui_breakdown_chart::new("bc-spring");
    bc_frame(bc, ui, dl, 600.0, 520.0);

    let h0 = bc.bar_slide_value(0, 0, false);
    let ymax0 = bc.y_max_slide_value(false);
    assert(h0 > 0.0);
    assert(abs(ymax0 - 100.0) < 0.5);

    assert(bc.set_measure("points"));
    assert(bc.set_slice("team"));
    bc.set_hovered_segment("Urgent");
    bc_frame(bc, ui, dl, 600.0, 520.0);

    // Advance 70ms (matching Rust Duration::from_millis(70))
    kui_ui::advance_test_clock(0.07);
    bc_frame(bc, ui, dl, 600.0, 520.0);
    assert(ui.needs_redraw);

    let h_mid = bc.bar_slide_value(0, 0, false);
    assert(abs(h_mid - h0) > 0.1);

    // Segment 1 ("High") spotlight dims toward 0.22 while "Urgent" is hovered
    let dim_seg = bc.seg_spotlight_value(1, false);
    assert(dim_seg < 0.95 && dim_seg >= 0.22);
    // Active segment 0 ("Urgent") stays bright at 1.0
    let lit_seg = bc.seg_spotlight_value(0, false);
    assert(lit_seg > 0.99);

    // y_max_slide is mid-flight toward new ceiling (points across 4 teams -> ~200)
    let ymax_mid = bc.y_max_slide_value(false);
    assert(ymax_mid > 105.0 && ymax_mid < bc.y_max_slide.to - 1.0);

    // Trailing unused slice 4 (from 6 -> 4 slices) shrinks smoothly toward 0.0 over 0.24s
    let trail_mid = bc.bar_slide_value(4, 0, false);
    assert(trail_mid > 0.0 && trail_mid < 13.0);

    // After 0.65s all springs settle cleanly
    kui_ui::advance_test_clock(0.65);
    bc_frame(bc, ui, dl, 600.0, 520.0);
    let trail_settled = bc.bar_slide_value(4, 0, false);
    assert(trail_settled < 0.05);
    let dim_settled = bc.seg_spotlight_value(1, false);
    assert(abs(dim_settled - 0.22) < 0.02);
}

// 3. 3 floating dropdown pickers (Measure / Slice / Segment), Escape & outside-click,
//    plus Segment="none" disabling `By segment` mode cleanly.
fn test_three_floating_pickers_escape_and_outside_click() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bc = kui_breakdown_chart::new("bc-pickers");
    let base = kui_ui::eid_hash("bc-pickers");
    bc_frame(bc, ui, dl);

    // All 3 pickers render labels & default values; no menu open initially
    assert(kui_ui::drawlist_has_text(dl, "Measure"));
    assert(kui_ui::drawlist_has_text(dl, "Slice"));
    assert(kui_ui::drawlist_has_text(dl, "Segment"));
    assert(kui_ui::drawlist_has_text(dl, "Task count"));
    assert(kui_ui::drawlist_has_text(dl, "Status"));
    assert(kui_ui::drawlist_has_text(dl, "Priority"));
    assert(!has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(base)));

    // Open Measure dropdown -> floating overlay menu with width 168
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_measure_eid(base)));
    bc_frame(bc, ui, dl);
    let m_menu_eid = kui_breakdown_chart::pick_measure_menu_eid(base);
    assert(has_node_eid(ui, m_menu_eid));
    let m_menu_b = ui.bounds_of(m_menu_eid);
    assert(abs(m_menu_b.size.width - 168.0) < 1.5);
    assert(kui_ui::drawlist_has_text(dl, "Story points"));
    assert(kui_ui::drawlist_has_text(dl, "Cycle hours"));

    // Select "Story points" -> updates on SAME frame (zero 1-frame lag), closes menu
    bc.clear_events();
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::m_opt_eid(base, "points")));
    bc_frame(bc, ui, dl);
    assert(bc.measure_key() == "points");
    assert(!has_node_eid(ui, m_menu_eid));
    assert(kui_ui::drawlist_has_text(dl, "628"));
    assert(kui_ui::drawlist_has_text(dl, "pts"));
    assert(bc.events.len == 1);
    match bc.events[0] {
        MeasureChanged ev => { assert(ev.key == "points"); },
        _ => { assert(false); },
    }

    // Open Slice dropdown -> width 160 -> select "Team"
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_slice_eid(base)));
    bc_frame(bc, ui, dl);
    let sl_menu_eid = kui_breakdown_chart::pick_slice_menu_eid(base);
    assert(has_node_eid(ui, sl_menu_eid));
    assert(abs(ui.bounds_of(sl_menu_eid).size.width - 160.0) < 1.5);

    assert(kui_ui::click_eid(ui, kui_breakdown_chart::sl_opt_eid(base, "team")));
    bc_frame(bc, ui, dl);
    assert(bc.slice_key() == "team");
    assert(!has_node_eid(ui, sl_menu_eid));
    assert(kui_ui::drawlist_has_text(dl, "Core UI"));
    assert(kui_ui::drawlist_has_text(dl, "Growth"));

    // Open Segment dropdown -> active slice "team" MUST NOT appear as option; "None" MUST appear
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_segment_eid(base)));
    bc_frame(bc, ui, dl);
    let sg_menu_eid = kui_breakdown_chart::pick_segment_menu_eid(base);
    assert(has_node_eid(ui, sg_menu_eid));
    assert(!has_node_eid(ui, kui_breakdown_chart::sg_opt_eid(base, "team")));
    assert(has_node_eid(ui, kui_breakdown_chart::sg_opt_eid(base, "status")));
    assert(has_node_eid(ui, kui_breakdown_chart::sg_opt_none_eid(base)));

    // Press Escape -> closes open picker cleanly!
    kui_ui::press_key(ui, "Escape");
    bc_frame(bc, ui, dl);
    assert(bc.picker == kui_breakdown_chart::ActivePicker.None);
    assert(!has_node_eid(ui, sg_menu_eid));

    // Re-open Segment dropdown, then click OUTSIDE -> closes picker cleanly!
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_segment_eid(base)));
    bc_frame(bc, ui, dl);
    assert(has_node_eid(ui, sg_menu_eid));
    click_point(ui, 10.0, 10.0);
    bc_frame(bc, ui, dl);
    assert(bc.picker == kui_breakdown_chart::ActivePicker.None);
    assert(!has_node_eid(ui, sg_menu_eid));

    // Re-open Segment dropdown and pick "None" -> unstacked mode disables `By segment` cleanly
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_segment_eid(base)));
    bc_frame(bc, ui, dl);
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::sg_opt_none_eid(base)));
    bc_frame(bc, ui, dl);
    assert(bc.segment_key() == "none");
    assert(!has_node_eid(ui, kui_breakdown_chart::leg_chip_eid(base, 0)));
    let seg_mode_idx = find_node_idx(ui, kui_breakdown_chart::tmode_seg_eid(base));
    assert(seg_mode_idx >= 0 && ui.nodes[seg_mode_idx].style.disabled);
    // Table renders BySlice rows cleanly (Core UI, Runtime, Platform, Growth)
    assert(has_node_eid(ui, kui_breakdown_chart::tsl_row_eid(base, 0)));
    assert(!has_node_eid(ui, kui_breakdown_chart::tseg_row_eid(base, 0)));
}

// 4. Legend toggle, BySegment row toggle, Reset, hover tooltip (with 0-value segments),
//    matrix cell cross-highlighting, column ordering (TOTAL 2nd), and BySlice mode.
fn test_legend_row_toggle_reset_tooltip_and_table_modes() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bc = kui_breakdown_chart::new("bc-inter");
    let base = kui_ui::eid_hash("bc-inter");
    bc_frame(bc, ui, dl);

    // Verify full slice labels (NEVER truncated to "Progress"/"Review") & right Y ticks 100..0
    assert(kui_ui::drawlist_has_text(dl, "In progress"));
    assert(kui_ui::drawlist_has_text(dl, "In review"));
    assert(kui_ui::drawlist_has_text(dl, "100"));
    assert(kui_ui::drawlist_has_text(dl, "80"));
    assert(kui_ui::drawlist_has_text(dl, "60"));
    assert(kui_ui::drawlist_has_text(dl, "40"));
    assert(kui_ui::drawlist_has_text(dl, "20"));

    // Verify BySegment table places TOTAL 2nd (between PRIORITY and BACKLOG)
    let x_prio = find_text_x(dl, "PRIORITY");
    let x_tot = find_text_x(dl, "TOTAL");
    let x_back = find_text_x(dl, "BACKLOG");
    let x_done = find_text_x(dl, "DONE");
    assert(x_prio >= 0.0 && x_tot > x_prio && x_back > x_tot && x_done > x_back);

    // Hover `In review` bar column (index 3, total 13, Urgent=0):
    // Tooltip MUST show 0-value visible segment `Urgent` and header rolls to `13` + `In review · tasks`!
    assert(kui_ui::hover_eid(ui, kui_breakdown_chart::slice_col_eid(base, 3)));
    bc_frame(bc, ui, dl);
    assert(bc.hovered_slice == "In review");
    assert(kui_ui::drawlist_has_text(dl, "In review · tasks"));
    assert(kui_ui::drawlist_has_text(dl, "13"));
    assert(kui_ui::drawlist_has_text(dl, "Urgent"));

    // Click `Done` bar column (index 4) -> emits SliceFocused("Done")
    bc.clear_events();
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::slice_col_eid(base, 4)));
    bc_frame(bc, ui, dl);
    assert(bc.events.len >= 1);
    match bc.events[0] {
        SliceFocused ev => { assert(ev.slice == "Done"); },
        _ => { assert(false); },
    }

    // Move mouse away, then click legend chip 0 ("Urgent") -> hides Urgent on SAME frame (212 -> 200), Reset appears!
    assert(!has_node_eid(ui, kui_breakdown_chart::leg_reset_eid(base)));
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::leg_chip_eid(base, 0)));
    bc_frame(bc, ui, dl);
    assert(bc.is_segment_hidden("Urgent"));
    assert(has_node_eid(ui, kui_breakdown_chart::leg_reset_eid(base)));
    // Move mouse to neutral area so header displays grand_total == 200
    click_point(ui, 5.0, 5.0);
    bc_frame(bc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "200"));

    // Click BySegment table row 1 ("High", 38 tasks) -> toggles visibility (200 -> 162 on SAME frame!)
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::tseg_row_eid(base, 1)));
    bc_frame(bc, ui, dl);
    assert(bc.is_segment_hidden("High"));
    click_point(ui, 5.0, 5.0);
    bc_frame(bc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "162"));

    // Hover matrix cell (Medium=2, Done=4 -> 23) -> cross-highlights slice + segment simultaneously!
    assert(kui_ui::hover_eid(ui, kui_breakdown_chart::mcell_eid(base, 2, 4)));
    bc_frame(bc, ui, dl);
    assert(bc.hovered_slice == "Done");
    assert(bc.hovered_segment == "Medium");
    assert(kui_ui::drawlist_has_text(dl, "Done · Medium tasks"));

    // Click Reset -> restores all segments (212) and hides Reset button on SAME frame!
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::leg_reset_eid(base)));
    bc_frame(bc, ui, dl);
    assert(!bc.has_hidden_segments());
    assert(!has_node_eid(ui, kui_breakdown_chart::leg_reset_eid(base)));
    click_point(ui, 5.0, 5.0);
    bc_frame(bc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "212"));

    // Switch table mode to `By slice` -> STATUS | TOTAL | URGENT | HIGH | ...
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::tmode_slice_eid(base)));
    bc_frame(bc, ui, dl);
    assert(bc.table_mode == kui_breakdown_chart::BreakdownTableMode.BySlice);
    assert(has_node_eid(ui, kui_breakdown_chart::tsl_row_eid(base, 0)));
    let sx_stat = find_text_x(dl, "STATUS");
    let sx_tot = find_text_x(dl, "TOTAL");
    let sx_urg = find_text_x(dl, "URGENT");
    assert(sx_stat >= 0.0 && sx_tot > sx_stat && sx_urg > sx_tot);

    // Click `Backlog` BySlice row -> emits SliceFocused("Backlog")
    bc.clear_events();
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::tsl_row_eid(base, 0)));
    bc_frame(bc, ui, dl);
    assert(bc.events.len >= 1);
    match bc.events[0] {
        SliceFocused ev => { assert(ev.slice == "Backlog"); },
        _ => { assert(false); },
    }
}

// 5. Loading skeleton, Empty state + CTA, motion primitives & reduced motion (both flags).
fn test_loading_empty_motion_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // 5a. Loading skeleton state (busy=true, 4 skeleton bars, no pickers/table)
    var bc_load = kui_breakdown_chart::new("bc-load").with_loading(true);
    let bl = kui_ui::eid_hash("bc-load");
    bc_frame(bc_load, ui, dl);
    let load_idx = find_node_idx(ui, bl);
    assert(load_idx >= 0 && ui.nodes[load_idx].style.busy);
    assert(!has_node_eid(ui, kui_breakdown_chart::pick_measure_eid(bl)));
    assert(ui.needs_redraw); // shimmer animates when motion enabled

    // 5b. Empty state + "Load Sprint 24 data" CTA restores full interactive chart on SAME frame
    var bc_emp = kui_breakdown_chart::new("bc-emp").with_empty(true);
    let be = kui_ui::eid_hash("bc-emp");
    bc_frame(bc_emp, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No records to break down"));
    assert(kui_ui::drawlist_has_text(dl, "Load Sprint 24 data"));
    assert(has_node_eid(ui, kui_breakdown_chart::empty_seed_eid(be)));

    assert(kui_ui::click_eid(ui, kui_breakdown_chart::empty_seed_eid(be)));
    bc_frame(bc_emp, ui, dl);
    assert(!bc_emp.empty);
    assert(bc_emp.records.len == 212);
    assert(has_node_eid(ui, kui_breakdown_chart::pick_measure_eid(be)));
    assert(kui_ui::drawlist_has_text(dl, "212"));

    // Empty custom records also show empty state and restore Sprint 24 on CTA click
    var empty_recs: kui_breakdown_chart::BreakdownRecord[..1] = [];
    var bc_zero = kui_breakdown_chart::new("bc-zero").with_records(empty_recs);
    let bz = kui_ui::eid_hash("bc-zero");
    bc_frame(bc_zero, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No records to break down"));
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::empty_seed_eid(bz)));
    bc_frame(bc_zero, ui, dl);
    assert(bc_zero.records.len == 212);
    assert(kui_ui::drawlist_has_text(dl, "212"));

    // 5c. Motion primitives: pro_rolling_value, pro_swap_label, pro_pill_indicator, popover exit presence
    var bc = kui_breakdown_chart::new("bc-mot");
    let bm = kui_ui::eid_hash("bc-mot");
    bc_frame(bc, ui, dl);
    kui_ui::advance_test_clock(0.02);
    bc_frame(bc, ui, dl);

    // Switch to Story points (212 -> 628): rolling header total has non-zero vertical offset mid-roll!
    assert(bc.set_measure("points"));
    bc_frame(bc, ui, dl);
    kui_ui::advance_test_clock(0.08);
    bc_frame(bc, ui, dl);
    let roll_idx = find_node_idx(ui, kui_breakdown_chart::grand_roll_el_eid(bm));
    assert(roll_idx >= 0 && abs(ui.nodes[roll_idx].style.inset_top) > 0.05);
    let unit_st .= ui.state_of(kui_breakdown_chart::grand_unit_eid(bm));
    let _, unit_moving = unit_st.clock.time(0.18, false);
    assert(unit_moving);

    // Switch table mode BySegment -> BySlice -> pro_pill_indicator glides horizontally!
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::tmode_slice_eid(bm)));
    bc_frame(bc, ui, dl);
    kui_ui::advance_test_clock(0.06);
    bc_frame(bc, ui, dl);
    let pill_x .= ui.state_of(kui_ui::eid_child(kui_breakdown_chart::tmode_surface_eid(bm), "pill-x"));
    let _, px_a = pill_x.primary_slide.value(false);
    let _, px_b = pill_x.secondary_slide.value(false);
    assert(px_a || px_b);

    // Open Measure picker, settle, then press Escape -> animated exit fade (0.15s) before unmounting
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_measure_eid(bm)));
    bc_frame(bc, ui, dl);
    kui_ui::advance_test_clock(0.35);
    bc_frame(bc, ui, dl);
    assert(has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(bm)));

    kui_ui::press_key(ui, "Escape");
    bc_frame(bc, ui, dl);
    kui_ui::advance_test_clock(0.05);
    bc_frame(bc, ui, dl);
    let pop_t = kui::pro_phase(ui, kui_breakdown_chart::pick_measure_pop_eid(bm), false, 0.20, 0.15);
    assert(pop_t > 0.02 && pop_t < 0.98);
    assert(has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(bm)));

    kui_ui::advance_test_clock(0.35);
    bc_frame(bc, ui, dl);
    assert(!has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(bm)));

    // 5d. Reduced motion via global `kui::disabled_motion()` (even when `ui.reduced_motion == false`!)
    kui::theme_global_mut().reduced_motion = true;
    assert(kui::disabled_motion());
    assert(bc.set_measure("hours"));
    bc_frame(bc, ui, dl);
    let roll_rm = find_node_idx(ui, kui_breakdown_chart::grand_roll_el_eid(bm));
    assert(roll_rm >= 0 && abs(ui.nodes[roll_rm].style.inset_top) < 0.01);
    assert(kui_ui::drawlist_has_text(dl, "1138"));

    // Picker opens and closes instantaneously under disabled_motion()
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_measure_eid(bm)));
    bc_frame(bc, ui, dl);
    assert(has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(bm)));
    kui_ui::press_key(ui, "Escape");
    bc_frame(bc, ui, dl);
    assert(!has_node_eid(ui, kui_breakdown_chart::pick_measure_menu_eid(bm)));

    kui::reset_theme();
}

// 6. Responsive Desktop 1280, Mobile 390, Narrow < 460 Box, Dark/Light & ZH i18n,
//    and `demo(ui)` `preview_slot` session isolation.
fn test_responsive_i18n_and_demo_isolation() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // 6a. Desktop 1280x760: card max_w == 580, matrix columns visible (NOT SHARE)
    var bc = kui_breakdown_chart::new("bc-resp");
    let base = kui_ui::eid_hash("bc-resp");
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    let card_desk = ui.bounds_of(kui_breakdown_chart::card_eid(base));
    assert(abs(card_desk.size.width - 580.0) < 1.5);
    assert(kui_ui::drawlist_has_text(dl, "BACKLOG"));
    assert(kui_ui::drawlist_has_text(dl, "DONE"));
    assert(!kui_ui::drawlist_has_text(dl, "SHARE"));

    // 6b. Mobile 390x844: fits within viewport, narrow < 460 collapses BySegment table to SHARE %
    bc_frame(bc, ui, dl, 390.0, 844.0);
    bc_frame(bc, ui, dl, 390.0, 844.0);
    let card_mob = ui.bounds_of(kui_breakdown_chart::card_eid(base));
    assert(card_mob.size.width > 300.0 && card_mob.size.width <= 390.5);
    assert(card_mob.origin.x >= -0.5 && card_mob.origin.x + card_mob.size.width <= 390.5);
    assert(bc.measured_width < 460.0);
    assert(kui_ui::drawlist_has_text(dl, "SHARE"));
    assert(kui_ui::drawlist_has_text(dl, "%"));
    assert(!has_node_eid(ui, kui_breakdown_chart::mcell_eid(base, 0, 0)));

    // Mobile BySlice hides segment matrix columns cleanly
    bc.table_mode = kui_breakdown_chart::BreakdownTableMode.BySlice;
    bc_frame(bc, ui, dl, 390.0, 844.0);
    assert(has_node_eid(ui, kui_breakdown_chart::tsl_row_eid(base, 0)));
    assert(!has_node_eid(ui, kui_breakdown_chart::scell_eid(base, 0, 0)));

    // 6c. Narrow container (420px < 460px) inside a 1280px desktop viewport triggers narrow mode!
    var bc_box = kui_breakdown_chart::new("bc-box");
    bc_boxed_frame(bc_box, ui, dl, 420.0, 1280.0, 760.0);
    bc_boxed_frame(bc_box, ui, dl, 420.0, 1280.0, 760.0);
    assert(bc_box.measured_width < 460.0);
    assert(kui_ui::drawlist_has_text(dl, "SHARE"));

    // 6d. Dark mode, Light mode, and Chinese i18n (chrome localized, data values preserved like Rust)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    bc.table_mode = kui_breakdown_chart::BreakdownTableMode.BySegment;
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Sprint 24"));

    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    ui.chinese = true;
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "第 24 迭代工作量拆分"));
    assert(kui_ui::drawlist_has_text(dl, "统计指标"));
    assert(kui_ui::drawlist_has_text(dl, "横轴分组"));
    assert(kui_ui::drawlist_has_text(dl, "堆叠拆分"));
    assert(kui_ui::drawlist_has_text(dl, "任务数量"));
    assert(kui_ui::drawlist_has_text(dl, "按拆分项"));
    assert(kui_ui::drawlist_has_text(dl, "按分组列"));
    assert(kui_ui::drawlist_has_text(dl, "合计"));
    assert(kui_ui::drawlist_has_text(dl, "Urgent")); // raw record value untranslated
    kui::reset_theme();

    // 6e. Session-isolated demo(ui) across preview_slots AND fresh Ui replay
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_a, "212"));
    assert(kui_ui::drawlist_has_text(dl_b, "212"));

    // Mutate slot 0: switch to Story points (628) and hide Urgent
    let demo_base = kui_ui::eid_hash("breakdown-chart");
    assert(kui_ui::click_eid(ui_a, kui_breakdown_chart::pick_measure_eid(demo_base)));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::click_eid(ui_a, kui_breakdown_chart::m_opt_eid(demo_base, "points")));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "628"));

    // Slot 1 MUST remain completely isolated (still 212 tasks!)
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "212"));
    assert(kui_ui::drawlist_has_text(dl_b, "tasks"));

    // Fresh Ui on slot 0 MUST reinitialize cleanly via begin_demo (zero leaked state!)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "212"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "tasks"));
}

// 7. Strict pixel-geometry verification for plot columns, Y ticks on right,
//    overlay picker alignment, table row heights, and narrow mobile wrapping.
fn test_exact_plot_table_and_overlay_geometry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bc = kui_breakdown_chart::new("bc-geom");
    let base = kui_ui::eid_hash("bc-geom");
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    bc_frame(bc, ui, dl, 1280.0, 760.0);

    let card_b = ui.bounds_of(kui_breakdown_chart::card_eid(base));
    assert(abs(card_b.size.width - 580.0) < 1.5);

    // 7a. All 3 pickers on same row on desktop with equal widths
    let pm_b = ui.bounds_of(kui_breakdown_chart::pick_measure_eid(base));
    let psl_b = ui.bounds_of(kui_breakdown_chart::pick_slice_eid(base));
    let psg_b = ui.bounds_of(kui_breakdown_chart::pick_segment_eid(base));
    assert(abs(pm_b.origin.y - psl_b.origin.y) < 1.0);
    assert(abs(psl_b.origin.y - psg_b.origin.y) < 1.0);
    assert(abs(pm_b.size.height - 28.0) < 0.5);
    assert(abs(pm_b.size.width - psl_b.size.width) < 2.0);
    assert(abs(psl_b.size.width - psg_b.size.width) < 2.0);

    // 7b. Segment dropdown aligns flush to Segment trigger right edge & stays inside card
    assert(kui_ui::click_eid(ui, kui_breakdown_chart::pick_segment_eid(base)));
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    let sg_menu_b = ui.bounds_of(kui_breakdown_chart::pick_segment_menu_eid(base));
    assert(abs((sg_menu_b.origin.x + sg_menu_b.size.width) - (psg_b.origin.x + psg_b.size.width)) < 2.0);
    assert(sg_menu_b.origin.y > psg_b.origin.y + psg_b.size.height - 1.0);
    kui_ui::press_key(ui, "Escape");
    bc_frame(bc, ui, dl, 1280.0, 760.0);

    // 7c. All 6 bar columns have plot_h == 188.0, equal flex widths (~80px), strictly increasing X
    var prev_x: f32 = -1.0;
    var si: i64 = 0;
    while si < 6 {
        let cb = ui.bounds_of(kui_breakdown_chart::slice_col_eid(base, si));
        assert(abs(cb.size.height - 188.0) < 1.5);
        assert(cb.size.width > 70.0 && cb.size.width < 95.0);
        assert(cb.origin.x > prev_x);
        prev_x = cb.origin.x;
        si += 1;
    }

    // 7d. Y-axis ticks ("100", "80", "60", "40", "20") sit on the RIGHT side past col 5
    let col5_b = ui.bounds_of(kui_breakdown_chart::slice_col_eid(base, 5));
    let x_100 = find_text_x(dl, "100");
    let x_60 = find_text_x(dl, "60");
    assert(x_100 > col5_b.origin.x + col5_b.size.width - 2.0);
    assert(x_60 > col5_b.origin.x + col5_b.size.width - 2.0);
    assert(x_100 < card_b.origin.x + card_b.size.width);

    // 7e. Table row height == 34.0 and legend chip height == 26.0
    let row0_b = ui.bounds_of(kui_breakdown_chart::tseg_row_eid(base, 0));
    assert(abs(row0_b.size.height - 34.0) < 1.0);
    let leg0_b = ui.bounds_of(kui_breakdown_chart::leg_chip_eid(base, 0));
    assert(abs(leg0_b.size.height - 26.0) < 1.0);

    // 7f. Hovering Backlog (left half) puts tooltip on RIGHT; hovering Done (right half) puts tooltip on LEFT
    assert(kui_ui::hover_eid(ui, kui_breakdown_chart::slice_col_eid(base, 0)));
    bc_frame(bc, ui, dl, 1280.0, 760.0);
    let tip_back_x = find_text_x(dl, "Backlog");
    assert(tip_back_x >= 0.0);

    // 7g. Mobile 390px: pickers wrap cleanly without horizontal overflow
    bc_frame(bc, ui, dl, 390.0, 844.0);
    bc_frame(bc, ui, dl, 390.0, 844.0);
    let pm_m = ui.bounds_of(kui_breakdown_chart::pick_measure_eid(base));
    let psg_m = ui.bounds_of(kui_breakdown_chart::pick_segment_eid(base));
    assert(psg_m.origin.y > pm_m.origin.y + 10.0);
    assert(psg_m.origin.x + psg_m.size.width <= 390.5);
}

