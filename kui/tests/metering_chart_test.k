// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `metering-chart`:
//   1. Port of Rust unit test 1: `whole_percentages_fold_remainder_and_sum_to_hundred`
//      + folding boundary, invalid/zero filtering, custom other_label
//   2. Port of Rust unit test 2: `live_burst_grows_today_bar_and_totals`
//      + repeated bursts past 4800 NEVER wrap to 0, GitHub breakdown update on Today, `LiveIncremented` event
//   3. Port of Rust unit test 3: `dock_proximity_slides_and_click_pinning_glide_smoothly`
//      + continuous `pointer_slot` dock proximity across measured plot width, gliding `tooltip_x`/`tooltip_presence`
//   4. Dynamic `nice_metering_ceiling`, `format_axis_short` (with `k` and `M` suffixes), and full builder API
//   5. Exact visual parity: static pink/magenta `Real-time` badge, top-right status swap & clickable blue
//      `Pinned` chip, dynamic rolling totals for pinned day's share, neutral `+320 calls` button,
//      4 dashed gridlines, vertical gradient bars, `4.4px` pin dot BELOW bar, 4 X-ticks (`Sep 5, Sep 11, Sep 17, Today`),
//      NO extra bottom `breakdown_tray`, compact chip vs `212px` breakdown tooltip
//   6. Staggered `0.52s` mount wave reveal, continuous live growth drift `(elapsed * 22).min(420)`, tooltip bar springs
//   7. Native keyboard navigation (`Left`/`Right`/`Home`/`End`/`Return`/`Space`/`Escape`, focus ring, persistence)
//   8. `loading` skeleton, `empty` card state, `"No usage yet"` plot overlay, and strict reduced-motion compliance
//      (both `ui.reduced_motion` and `kui::disabled_motion()`)
//   9. Responsive Desktop 1280px & Mobile 390px layout, Dark mode, ZH i18n, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.metering_chart;

fn mc_frame(
    mc: kui_metering_chart::MeteringChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = mc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn mc_boxed_frame(
    mc: kui_metering_chart::MeteringChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = mc.render(ui);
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
    let el = kui_metering_chart::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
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

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, .. }, "");
}

fn click_xy(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn press_key(ui: kui_ui::Ui&, key: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, key);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyUp, .. }, key);
}

// 1. Direct port of Rust unit test 1: `whole_percentages_fold_remainder_and_sum_to_hundred`
fn test_whole_percentages_fold_remainder_and_sum_to_hundred() {
    let parts: kui_metering_chart::MeteringBreakdownPart[6] = [
        kui_metering_chart::breakdown_part_new("GitHub", 362.0),
        kui_metering_chart::breakdown_part_new("Slack", 289.0),
        kui_metering_chart::breakdown_part_new("Notion", 141.0),
        kui_metering_chart::breakdown_part_new("Figma", 79.0),
        kui_metering_chart::breakdown_part_new("Stripe", 69.0),
        kui_metering_chart::breakdown_part_new("Drive", 60.0),
    ];
    let out = kui_metering_chart::compute_whole_percentages(parts, 4, "Other");
    assert(out.len == 5);
    assert(out[4].label == "Other");
    assert(!out[4].has_logo);
    var sum: u32 = 0;
    var idx: i64 = 0;
    while idx < out.len {
        sum += out[idx].pct;
        idx += 1;
    }
    assert(sum == 100);
    // Exact largest-remainder shares: 36, 29, 14, 8, 13
    assert(out[0].label == "GitHub" && out[0].pct == 36);
    assert(out[1].label == "Slack" && out[1].pct == 29);
    assert(out[2].label == "Notion" && out[2].pct == 14);
    assert(out[3].label == "Figma" && out[3].pct == 8);
    assert(out[4].pct == 13);

    // When valid.len <= limit + 1, entries are NOT folded into Other
    let five_parts: kui_metering_chart::MeteringBreakdownPart[5] = [
        kui_metering_chart::breakdown_part_new("A", 10.0),
        kui_metering_chart::breakdown_part_new("B", 10.0),
        kui_metering_chart::breakdown_part_new("C", 10.0),
        kui_metering_chart::breakdown_part_new("D", 10.0),
        kui_metering_chart::breakdown_part_new("E", 10.0),
    ];
    let out5 = kui_metering_chart::compute_whole_percentages(five_parts, 4, "Other");
    assert(out5.len == 5);
    assert(out5[4].label == "E");

    // Equal thirds still sum strictly to 100 (34 + 33 + 33)
    let thirds: kui_metering_chart::MeteringBreakdownPart[3] = [
        kui_metering_chart::breakdown_part_new("One", 1.0),
        kui_metering_chart::breakdown_part_new("Two", 1.0),
        kui_metering_chart::breakdown_part_new("Three", 1.0),
    ];
    let out3 = kui_metering_chart::compute_whole_percentages(thirds, 4, "Rest");
    assert(out3.len == 3);
    assert(out3[0].pct + out3[1].pct + out3[2].pct == 100);

    // Non-positive values are ignored
    let zero_parts: kui_metering_chart::MeteringBreakdownPart[2] = [
        kui_metering_chart::breakdown_part_new("Zero", 0.0),
        kui_metering_chart::breakdown_part_new("Neg", -5.0),
    ];
    let out0 = kui_metering_chart::compute_whole_percentages(zero_parts, 4, "Other");
    assert(out0.len == 0);
}

// 2. Direct port of Rust unit test 2: `live_burst_grows_today_bar_and_totals`
//    PLUS regression checks: NEVER wraps past 4800, updates GitHub breakdown on Today, emits typed event!
fn test_live_burst_grows_today_bar_and_totals() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var mc = kui_metering_chart::new("mtr-test");
    let last_idx = mc.data.len - 1;
    assert(last_idx == 20);
    let before = mc.data[last_idx].value;
    let gh_before = mc.data[last_idx].breakdown[0].value;
    let vol_before = mc.totals[0].value;
    let evt_before = mc.totals[1].value;

    mc.record_live_burst(500.0);
    let after = mc.data[last_idx].value;
    assert(abs(after - (before + 500.0)) < 0.000001);
    assert(abs(mc.data[last_idx].breakdown[0].value - (gh_before + 500.0)) < 0.000001);
    assert(abs(mc.totals[0].value - (vol_before + 500.0 * 0.00084)) < 0.000001);
    assert(abs(mc.totals[1].value - (evt_before + 0.5)) < 0.000001);

    let evs = mc.take_events();
    assert(evs.len == 1);
    let ev_ok = match evs[0] {
        LiveIncremented li => li.day_index == 20 && abs(li.value - after) < 0.000001,
        _ => false,
    };
    assert(ev_ok);

    // Repeated +320 bursts well past 4800 NEVER wrap back to 0 (fixes old K line 192 wrap bug!)
    var bi: i64 = 0;
    while bi < 20 {
        mc.record_live_burst(320.0);
        bi += 1;
    }
    let expected_val = before + 500.0 + 20.0 * 320.0; // 3240 + 6900 = 10140
    assert(abs(mc.data[last_idx].value - expected_val) < 0.0001);
    assert(mc.data[last_idx].value > 10000.0);
    // GitHub breakdown also accumulated all 20 bursts!
    assert(abs(mc.data[last_idx].breakdown[0].value - (gh_before + 6900.0)) < 0.0001);

    // Clamps safely at 999_999.0 without wrapping
    mc.record_live_burst(2000000.0);
    assert(abs(mc.data[last_idx].value - 999999.0) < 0.0001);
}

// 3. Direct port of Rust unit test 3: `dock_proximity_slides_and_click_pinning_glide_smoothly`
//    PLUS continuous `pointer_slot` dock proximity & gliding tooltip X/presence!
fn test_dock_proximity_slides_and_click_pinning_glide_smoothly() {
    assert(abs(kui_metering_chart::dock_proximity(0.0) - 1.0) < 0.00001);
    let p1 = kui_metering_chart::dock_proximity(1.0);
    assert(p1 > 0.5 && p1 < 0.9);
    assert(kui_metering_chart::dock_proximity(3.0) == 0.0);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var mc = kui_metering_chart::new("mtr-glide");
    let base = kui_ui::eid_hash("mtr-glide");
    mc_frame(mc, ui, dl, 520.0, 340.0);
    mc_frame(mc, ui, dl, 520.0, 340.0);

    mc.toggle_pin_day(10);
    let ad, has_ad = mc.active_day();
    assert(has_ad && ad == 10);
    mc_frame(mc, ui, dl, 520.0, 340.0);

    // Advance 45ms and verify `hover_slides[10] > hover_slides[11] > hover_slides[2]`
    kui_ui::advance_test_clock(0.045);
    mc_frame(mc, ui, dl, 520.0, 340.0);
    let center_h, _ = mc.hover_slides[10].value(false);
    let neighbor_h, _ = mc.hover_slides[11].value(false);
    let far_h, _ = mc.hover_slides[2].value(false);
    assert(center_h > neighbor_h && neighbor_h > far_h);
    let spot_v, _ = mc.spotlight_mix.value(false);
    assert(spot_v > 0.05 && spot_v < 1.0);

    // Continuous pointer_slot hover across measured plot bounds & gliding tooltip_x
    let pb = ui.bounds_of(kui_metering_chart::plot_eid(base));
    assert(pb.size.width > 200.0);
    // Hover near day 3 (left side)
    let x_left = pb.origin.x + pb.size.width * (3.3 / 21.0);
    let y_mid = pb.origin.y + pb.size.height * 0.5;
    move_mouse(ui, x_left, y_mid);
    mc_frame(mc, ui, dl, 520.0, 340.0);
    assert(mc.hovered_day == 3);
    assert(mc.has_pointer_slot);
    assert(abs(mc.pointer_slot - (3.3 - 0.5)) < 0.08);
    let tip_x_left, _ = mc.tooltip_x.value(false);

    // Move smoothly to day 17 (right side -> tooltip flips left and glides!)
    let x_right = pb.origin.x + pb.size.width * (17.7 / 21.0);
    move_mouse(ui, x_right, y_mid);
    mc_frame(mc, ui, dl, 520.0, 340.0);
    assert(mc.hovered_day == 17);
    kui_ui::advance_test_clock(0.04);
    mc_frame(mc, ui, dl, 520.0, 340.0);
    let tip_x_mid, tip_moving = mc.tooltip_x.value(false);
    assert(tip_moving || tip_x_mid != tip_x_left);

    // Mouse leave clears hovered_day & pointer_slot, returning active_day to pinned day 10
    move_mouse(ui, 2.0, 2.0);
    mc_frame(mc, ui, dl, 520.0, 340.0);
    assert(mc.hovered_day == -1);
    assert(!mc.has_pointer_slot);
    let ad2, has_ad2 = mc.active_day();
    assert(has_ad2 && ad2 == 10);
}

// 4. Dynamic `nice_metering_ceiling`, `format_axis_short` (`k` and `M`), and full builder API
fn test_ceiling_axis_formatter_and_builders() {
    assert(kui_metering_chart::nice_metering_ceiling(0.0) == 4500.0);
    assert(kui_metering_chart::nice_metering_ceiling(45.0) == 45.0);
    assert(kui_metering_chart::nice_metering_ceiling(4180.0) == 4500.0);
    assert(kui_metering_chart::nice_metering_ceiling(5000.0) == 6000.0);
    assert(kui_metering_chart::nice_metering_ceiling(9640.0) == 12000.0);
    assert(kui_metering_chart::nice_metering_ceiling(1500000.0) == 1500000.0);
    assert(kui_metering_chart::nice_metering_ceiling(1800000.0) == 3000000.0);

    assert(kui_metering_chart::format_axis_short(0.0) == "0");
    assert(kui_metering_chart::format_axis_short(500.0) == "500");
    assert(kui_metering_chart::format_axis_short(1500.0) == "1.5k");
    assert(kui_metering_chart::format_axis_short(3000.0) == "3k");
    assert(kui_metering_chart::format_axis_short(4500.0) == "4.5k");
    assert(kui_metering_chart::format_axis_short(1000000.0) == "1M");
    assert(kui_metering_chart::format_axis_short(1500000.0) == "1.5M");
    assert(kui_metering_chart::format_axis_short(3000000.0) == "3M");

    // Full builder chain
    let custom_days: kui_metering_chart::MeteringDay[4] = [
        kui_metering_chart::day_new("Mon", 1200000.0),
        kui_metering_chart::day_new("Tue", 1800000.0),
        kui_metering_chart::day_empty("Wed"),
        kui_metering_chart::day_new("Thu", 2400000.0),
    ];
    let custom_totals: kui_metering_chart::MeteringTotal[1] = [
        kui_metering_chart::total_new("req", "Requests", 5400000.0).with_format(1000000.0, 2, "", "M"),
    ];
    let custom_cols: kgpui::Hsla[2] = [kui_ui::rgb(0x38bdf8), kui_ui::rgb(0xa855f7)];

    var mc = kui_metering_chart::new("mtr-custom")
        .with_title("Edge requests")
        .with_data(custom_days)
        .with_totals(custom_totals)
        .with_period("Mon – Thu")
        .with_live(false)
        .with_badge("Beta")
        .with_colors(custom_cols)
        .with_accent(kui_ui::rgb(0xec4899))
        .with_height(200.0)
        .with_breakdown_limit(3)
        .with_other_label("Misc")
        .with_empty_text("Nothing logged")
        .with_loading(false)
        .with_empty(false);

    assert(mc.title == "Edge requests");
    assert(mc.data.len == 4 && !mc.data[2].has_value);
    assert(mc.totals.len == 1);
    assert(mc.period == "Mon – Thu" && !mc.live);
    assert(mc.badge == "Beta" && mc.has_badge);
    assert(mc.colors.len == 2);
    assert(abs(mc.height - 200.0) < 0.01);
    assert(mc.breakdown_limit == 3 && mc.other_label == "Misc");

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    mc_frame(mc, ui, dl);
    mc_frame(mc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Edge requests"));
    assert(kui_ui::drawlist_has_text(dl, "Beta"));
    assert(kui_ui::drawlist_has_text(dl, "Mon – Thu"));
    assert(kui_ui::drawlist_has_text(dl, "5.40M"));
    assert(kui_ui::drawlist_has_text(dl, "3M"));
    assert(kui_ui::drawlist_has_text(dl, "2M"));
    assert(kui_ui::drawlist_has_text(dl, "1M"));
    // Non-live hides +320 calls button
    assert(!kui_ui::drawlist_has_text(dl, "+320 calls"));

    // Pin day 1 (no breakdown parts -> renders compact single-line chip, NOT 212px breakdown card!)
    mc.toggle_pin_day(1);
    mc_frame(mc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "1800000"));
    assert(kui_ui::drawlist_has_text(dl, "Pinned · Tue"));
    assert(!kui_ui::drawlist_has_text(dl, "Misc"));
}

// 5. Visual parity: pink Real-time badge, header swap & clickable Pinned chip, dynamic pinned totals,
//    neutral +320 calls, 4 dashed gridlines, gradient bars, below-bar pin dot, 4 X-ticks, no bottom tray
fn test_visual_parity_badge_header_bars_pin_dot_and_tooltip() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var mc = kui_metering_chart::new("mtr-vis");
    let base = kui_ui::eid_hash("mtr-vis");
    mc_frame(mc, ui, dl, 1280.0, 760.0);
    mc_frame(mc, ui, dl, 1280.0, 760.0);

    // Header & Totals & 4 X-ticks (Sep 5, Sep 11, Sep 17, Today) & 4 Y-ticks (4.5k, 3k, 1.5k, 0)
    assert(kui_ui::drawlist_has_text(dl, "API calls"));
    assert(kui_ui::drawlist_has_text(dl, "Real-time"));
    assert(kui_ui::drawlist_has_text(dl, "Sep 1 – Sep 21"));
    assert(kui_ui::drawlist_has_text(dl, "+320 calls"));
    assert(kui_ui::drawlist_has_text(dl, "Total volume"));
    assert(kui_ui::drawlist_has_text(dl, "$52.05k"));
    assert(kui_ui::drawlist_has_text(dl, "Total events"));
    assert(kui_ui::drawlist_has_text(dl, "62.5k"));
    assert(kui_ui::drawlist_has_text(dl, "4.5k"));
    assert(kui_ui::drawlist_has_text(dl, "3k"));
    assert(kui_ui::drawlist_has_text(dl, "1.5k"));
    assert(kui_ui::drawlist_has_text(dl, "Sep 5"));
    assert(kui_ui::drawlist_has_text(dl, "Sep 11"));
    assert(kui_ui::drawlist_has_text(dl, "Sep 17"));
    assert(kui_ui::drawlist_has_text(dl, "Today"));
    // Must NOT contain old extra X-ticks or bottom breakdown tray labels!
    assert(!kui_ui::drawlist_has_text(dl, "Sep 6"));
    assert(!kui_ui::drawlist_has_text(dl, "Sep 16"));
    assert(!kui_ui::drawlist_has_text(dl, "Latest"));
    assert(!kui_ui::drawlist_has_text(dl, "Clear pin"));

    // Card height is compact (no bottom breakdown tray — ~270..310px, never > 340px!)
    let card_b = ui.bounds_of(kui_metering_chart::card_eid(base));
    assert(card_b.size.width <= 520.5 && card_b.size.width >= 518.0);
    assert(card_b.size.height >= 240.0 && card_b.size.height <= 330.0);

    // Verify pink/magenta Real-time badge color (#e0338f light) and that it is NOT a Button!
    var saw_pink_badge = false;
    var qi: i64 = 0;
    var grad_bars: i64 = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        // Pink badge background has hue near 327/360 (~0.908) and rounded(5.0)
        if abs(q.fill.h - (327.0 / 360.0)) < 0.02 && abs(q.corners.top_left - 5.0) < 0.5 && abs(q.rect.size.height - 20.0) < 1.0 {
            saw_pink_badge = true;
        }
        if q.has_gradient && abs(q.gradient_angle - (PI as f32) * 0.5) < 0.05 {
            grad_bars += 1;
        }
        qi += 1;
    }
    assert(saw_pink_badge);
    assert(grad_bars == 21); // All 21 bars rendered with true vertical linear gradient!

    // Verify grid canvas has dashed lines (all 4 dashed reference lines -> many triangles)
    let plot_idx = find_node_idx(ui, kui_metering_chart::plot_eid(base));
    assert(plot_idx >= 0);
    let grid_node = ui.nodes[plot_idx].first_child as i64;
    assert(grid_node >= 0 && ui.nodes[grid_node].tri_count > 100);

    // Click `+320 calls` button -> same-frame update on Today bar & totals
    let today_before = mc.data[20].value;
    click_eid(ui, kui_metering_chart::burst_btn_eid(base));
    mc_frame(mc, ui, dl, 1280.0, 760.0);
    assert(abs(mc.data[20].value - (today_before + 320.0)) < 0.001);
    assert(kui_ui::drawlist_has_text(dl, "$52.32k"));
    assert(kui_ui::drawlist_has_text(dl, "62.8k"));

    // Hover day 10 -> top-right swaps to "Inspecting · Sep 11", tooltip shows breakdown
    let pb = ui.bounds_of(kui_metering_chart::plot_eid(base));
    let x10 = pb.origin.x + pb.size.width * (10.5 / 21.0);
    let ym = pb.origin.y + pb.size.height * 0.5;
    move_mouse(ui, x10, ym);
    mc_frame(mc, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Inspecting · Sep 11"));
    assert(kui_ui::drawlist_has_text(dl, "GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(kui_ui::drawlist_has_text(dl, "Notion"));
    assert(kui_ui::drawlist_has_text(dl, "Figma"));
    assert(kui_ui::drawlist_has_text(dl, "Other"));

    // Click day 10 to pin -> clickable blue "Pinned · Sep 11" chip, Totals roll to "Total volume · Sep 11",
    // and 4.4px pin dot renders BELOW plot bottom (`plot_bottom + 2.5`)!
    click_xy(ui, x10, ym);
    mc_frame(mc, ui, dl, 1280.0, 760.0);
    assert(mc.pinned_day == 10);
    assert(find_node_idx(ui, kui_metering_chart::pin_chip_eid(base)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Pinned · Sep 11"));
    assert(kui_ui::drawlist_has_text(dl, "Total volume · Sep 11"));
    assert(kui_ui::drawlist_has_text(dl, "Total events · Sep 11"));
    // Exact pinned day share: 3420 / 62780 -> vol $2.85k, evt 3.4k
    assert(kui_ui::drawlist_has_text(dl, "$2.85k"));
    assert(kui_ui::drawlist_has_text(dl, "3.4k"));

    // Verify 212px breakdown tooltip card + border_t_1 divider + multicolor app artwork vertices + below-bar 4.4px pin dot
    let plot_bot = pb.origin.y + pb.size.height;
    var saw_below_pin_dot = false;
    var saw_tip_card_212 = false;
    var saw_tip_border_t = false;
    qi = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if abs(q.rect.size.width - 4.4) < 0.3 && abs(q.rect.size.height - 4.4) < 0.3
            && q.rect.origin.y >= plot_bot + 1.5 && q.rect.origin.y <= plot_bot + 4.0
        {
            saw_below_pin_dot = true;
        }
        if abs(q.rect.size.width - 212.0) < 1.0 && abs(q.corners.top_left - 8.0) < 0.5 {
            saw_tip_card_212 = true;
        }
        if q.border_widths.top >= 0.9 && q.border_widths.bottom < 0.1
            && q.rect.size.width >= 180.0 && q.rect.size.width <= 200.0
        {
            saw_tip_border_t = true;
        }
        qi += 1;
    }
    assert(saw_below_pin_dot);
    assert(saw_tip_card_212);
    assert(saw_tip_border_t);

    // Verify multicolor Slack/Figma SVG vertices emitted inside tooltip
    var saw_multicolor_art = false;
    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let v = dl.vertices[vi];
        // Figma cyan (#1ABCFE -> r~0.10, g~0.74, b~1.0) or Slack crimson (#E01E5A -> r~0.88, g~0.12, b~0.35)
        if (v.b > 0.9 && v.g > 0.65 && v.r < 0.2) || (v.r > 0.8 && v.g < 0.2 && v.b > 0.25) {
            saw_multicolor_art = true;
            break;
        }
        vi += 1;
    }
    assert(saw_multicolor_art);

    // Verify height boost (1 + 0.035 * boost): pinned bar 10 is taller than unpinned!
    var pinned_bar_h: f32 = 0.0;
    qi = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if q.has_gradient {
            let bar_cx = q.rect.origin.x + q.rect.size.width * 0.5;
            if abs(bar_cx - x10) < 8.0 { pinned_bar_h = q.rect.size.height; }
        }
        qi += 1;
    }
    assert(pinned_bar_h > 100.0);

    // Click blue Pinned chip -> unpins back cleanly and bar 10 returns to unboosted height
    click_eid(ui, kui_metering_chart::pin_chip_eid(base));
    mc_frame(mc, ui, dl, 1280.0, 760.0);
    assert(mc.pinned_day == -1);
    assert(find_node_idx(ui, kui_metering_chart::pin_chip_eid(base)) < 0);
    assert(kui_ui::drawlist_has_text(dl, "Sep 1 – Sep 21"));
    var rest_bar_h: f32 = 0.0;
    qi = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if q.has_gradient {
            let bar_cx = q.rect.origin.x + q.rect.size.width * 0.5;
            if abs(bar_cx - x10) < 8.0 { rest_bar_h = q.rect.size.height; }
        }
        qi += 1;
    }
    assert(pinned_bar_h > rest_bar_h + 2.0);
}

// 6. Mount wave reveal (`0.52s`), continuous live growth drift `(elapsed * 22).min(420)`, & tooltip springs
fn test_mount_wave_and_live_growth_drift() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var mc = kui_metering_chart::new("mtr-anim");
    // Frame 1 at t=0.05s: early wave reveal (first bars already emerging, last bars delayed -> shorter!)
    kui_ui::advance_test_clock(0.05);
    mc_frame(mc, ui, dl);
    assert(ui.needs_redraw);

    // Measure first vs last bar quad height at t=0.10s (delay for bar 20 is ~0.267s -> wave_reveal == 0!)
    kui_ui::advance_test_clock(0.05);
    mc_frame(mc, ui, dl);
    var grad_count_early: i64 = 0;
    var qi: i64 = 0;
    while qi < dl.quads.len {
        if dl.quads[qi].has_gradient { grad_count_early += 1; }
        qi += 1;
    }
    // At t=0.10s, bars with delay >= 0.10s haven't emerged yet, so fewer than 21 bars painted!
    assert(grad_count_early > 0 && grad_count_early < 21);

    // Advance to t=1.2s -> all 21 bars fully revealed!
    kui_ui::advance_test_clock(1.10);
    mc_frame(mc, ui, dl);
    var grad_count_full: i64 = 0;
    qi = 0;
    while qi < dl.quads.len {
        if dl.quads[qi].has_gradient { grad_count_full += 1; }
        qi += 1;
    }
    assert(grad_count_full == 21);

    // Advance to t=25.0s -> live_growth hits exact cap 420.0 (totals shift: 52.05 + 420*0.00084 = 52.4028 -> $52.40k, 62.46 + 0.42 = 62.88 -> 62.9k)
    kui_ui::advance_test_clock(24.0);
    mc_frame(mc, ui, dl);
    // Let rolling number finish 0.28s roll
    kui_ui::advance_test_clock(0.40);
    mc_frame(mc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$52.40k"));
    assert(kui_ui::drawlist_has_text(dl, "62.9k"));
    // Advance another 30s -> still capped at +420.0 (does NOT keep growing forever!)
    kui_ui::advance_test_clock(30.0);
    mc_frame(mc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$52.40k"));
    assert(kui_ui::drawlist_has_text(dl, "62.9k"));

    // Verify 0.22s tooltip breakdown bar springs animate smoothly when switching days!
    let base = kui_ui::eid_hash("mtr-anim");
    mc.record_live_burst(6000.0); // GitHub jumps to ~75% on Today vs ~36% on day 10
    mc.toggle_pin_day(10);
    mc_frame(mc, ui, dl);
    let b0_day10, _ = ui.state_of(kui_metering_chart::tip_bar_eid(base, 0)).primary_slide.value(false);

    mc.toggle_pin_day(20);
    mc_frame(mc, ui, dl);
    kui_ui::advance_test_clock(0.05);
    mc_frame(mc, ui, dl);
    let b0_mid, b0_moving = ui.state_of(kui_metering_chart::tip_bar_eid(base, 0)).primary_slide.value(false);
    assert(b0_moving);
    assert(b0_mid > b0_day10 && b0_mid < 0.72);
    kui_ui::advance_test_clock(0.50);
    mc_frame(mc, ui, dl);
    let b0_settled, _ = ui.state_of(kui_metering_chart::tip_bar_eid(base, 0)).primary_slide.value(false);
    assert(b0_settled > 0.72);
}

// 7. Keyboard navigation (`Left`/`Right`/`Home`/`End`/`Return`/`Space`/`Escape`) + focus ring
fn test_keyboard_navigation_and_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var mc = kui_metering_chart::new("mtr-kb");
    let base = kui_ui::eid_hash("mtr-kb");
    mc_frame(mc, ui, dl);
    mc_frame(mc, ui, dl);

    // Card is keyboard focusable with focus ring
    let card_idx = find_node_idx(ui, kui_metering_chart::card_eid(base));
    assert(card_idx >= 0);
    assert(ui.nodes[card_idx].style.tab_index == 0);
    assert(ui.nodes[card_idx].style.has_focus_ring);

    ui.set_focus(base, true);

    // Right from none -> day 0
    press_key(ui, "Right");
    mc_frame(mc, ui, dl);
    let d0, has0 = mc.active_day();
    assert(has0 && d0 == 0);
    assert(kui_ui::drawlist_has_text(dl, "Inspecting · Sep 1"));

    // Keyboard hover persists on next idle frame when mouse is outside plot!
    mc_frame(mc, ui, dl);
    let d0_persist, has0_p = mc.active_day();
    assert(has0_p && d0_persist == 0);

    // Right again -> day 1
    press_key(ui, "Right");
    mc_frame(mc, ui, dl);
    let d1, _ = mc.active_day();
    assert(d1 == 1);

    // End -> last day (20 = Today)
    press_key(ui, "End");
    mc_frame(mc, ui, dl);
    let d_end, _ = mc.active_day();
    assert(d_end == 20);
    assert(kui_ui::drawlist_has_text(dl, "Inspecting · Today"));

    // Left -> day 19
    press_key(ui, "Left");
    mc_frame(mc, ui, dl);
    let d_left, _ = mc.active_day();
    assert(d_left == 19);

    // Home -> day 0
    press_key(ui, "Home");
    mc_frame(mc, ui, dl);
    let d_home, _ = mc.active_day();
    assert(d_home == 0);

    // Return pins day 0
    press_key(ui, "Return");
    mc_frame(mc, ui, dl);
    assert(mc.pinned_day == 0);
    assert(kui_ui::drawlist_has_text(dl, "Pinned · Sep 1"));

    // Space unpins day 0
    press_key(ui, "Space");
    mc_frame(mc, ui, dl);
    assert(mc.pinned_day == -1);

    // Return re-pins day 0, then Escape clears both hovered & pinned & pointer_slot!
    press_key(ui, "Return");
    mc_frame(mc, ui, dl);
    assert(mc.pinned_day == 0);

    press_key(ui, "Escape");
    mc_frame(mc, ui, dl);
    let d_esc, has_esc = mc.active_day();
    assert(!has_esc && d_esc == -1);
    assert(mc.hovered_day == -1 && mc.pinned_day == -1 && !mc.has_pointer_slot);

    // Left from none starts at last day (20)
    press_key(ui, "Left");
    mc_frame(mc, ui, dl);
    let d_last, has_last = mc.active_day();
    assert(has_last && d_last == 20);

    // Return while `+320 calls` button is focused activates burst without toggling pin on day 20!
    let burst_id = kui_metering_chart::burst_btn_eid(base);
    let val_pre = mc.data[20].value;
    ui.set_focus(burst_id, true);
    press_key(ui, "Return");
    mc_frame(mc, ui, dl);
    assert(abs(mc.data[20].value - (val_pre + 320.0)) < 0.001);
    assert(mc.pinned_day == -1);
}

// 8. Loading skeleton, Empty card state, `"No usage yet"` plot overlay, and Reduced Motion
fn test_loading_empty_no_usage_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Loading state: busy card, zero RAF under reduced motion
    var mc_load = kui_metering_chart::new("mtr-load").with_loading(true);
    let load_base = kui_ui::eid_hash("mtr-load");
    mc_frame(mc_load, ui, dl);
    let lidx = find_node_idx(ui, kui_metering_chart::loading_eid(load_base));
    assert(lidx >= 0 && ui.nodes[lidx].style.busy);
    assert(!ui.needs_redraw);

    // Empty card state
    var mc_empty = kui_metering_chart::new("mtr-empty").with_empty(true);
    mc_frame(mc_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No usage recorded"));
    assert(!ui.needs_redraw);

    // Plot empty overlay ("No usage yet" default and custom with_empty_text)
    let empty_days: kui_metering_chart::MeteringDay[3] = [
        kui_metering_chart::day_empty("Sep 1"),
        kui_metering_chart::day_empty("Sep 2"),
        kui_metering_chart::day_empty("Sep 3"),
    ];
    var mc_zero = kui_metering_chart::new("mtr-zero").with_data(empty_days).with_live(false);
    mc_frame(mc_zero, ui, dl);
    mc_frame(mc_zero, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No usage yet"));

    var mc_zero_custom = kui_metering_chart::new("mtr-zero2")
        .with_data(empty_days)
        .with_live(false)
        .with_empty_text("Awaiting first call");
    mc_frame(mc_zero_custom, ui, dl);
    mc_frame(mc_zero_custom, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Awaiting first call"));

    // Reduced motion via global theme `kui::disabled_motion()` (even when `ui.reduced_motion == false`!)
    var ui_g = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui_g);
    ui_g.reduced_motion = false;
    assert(kui::disabled_motion());

    var mc_rm = kui_metering_chart::new("mtr-rm");
    mc_frame(mc_rm, ui_g, dl); // Frame 1 measures plot_w
    kui_ui::advance_test_clock(10.0);
    mc_frame(mc_rm, ui_g, dl); // Frame 2: zero RAF burn, zero live_growth drift, full 21 bars!
    assert(!ui_g.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "$52.05k")); // NO live_growth drift under disabled_motion!
    assert(kui_ui::drawlist_has_text(dl, "62.5k"));
    kui::reset_theme();
}

// 9. Responsive Desktop 1280px & Mobile 390px layout, Dark mode, ZH i18n, and `demo(ui)` session isolation
fn test_responsive_layout_dark_i18n_and_demo_isolation() {
    var ui_d = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_d);
    ui_d.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280px
    var mc_d = kui_metering_chart::new("mtr-desk");
    let desk_base = kui_ui::eid_hash("mtr-desk");
    mc_frame(mc_d, ui_d, dl, 1280.0, 800.0);
    mc_frame(mc_d, ui_d, dl, 1280.0, 800.0);
    let dc = ui_d.bounds_of(kui_metering_chart::card_eid(desk_base));
    let dp = ui_d.bounds_of(kui_metering_chart::plot_eid(desk_base));
    assert(dc.size.width <= 520.5 && dc.size.width >= 518.0);
    assert(dp.origin.x + dp.size.width <= dc.origin.x + dc.size.width + 0.5);
    assert(abs(dp.size.height - 168.0) < 0.5);

    // Mobile 390px (AffectProStage inner box = 358px, Dark mode)
    var ui_m = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_m);
    ui_m.dark_mode = true;
    ui_m.reduced_motion = true;
    var mc_m = kui_metering_chart::new("mtr-mob");
    let mob_base = kui_ui::eid_hash("mtr-mob");
    mc_boxed_frame(mc_m, ui_m, dl, 358.0, 390.0, 844.0);
    mc_boxed_frame(mc_m, ui_m, dl, 358.0, 390.0, 844.0);
    let mc_b = ui_m.bounds_of(kui_metering_chart::card_eid(mob_base));
    let mp_b = ui_m.bounds_of(kui_metering_chart::plot_eid(mob_base));
    assert(mc_b.size.width <= 358.5);
    assert(mp_b.size.width > 240.0 && mp_b.origin.x + mp_b.size.width <= mc_b.origin.x + mc_b.size.width + 0.5);

    // Dark mode visual checks: dark card bg (#1c1c1e) and dark live Today bar (#7472ff)
    let card_node = find_node_idx(ui_m, kui_metering_chart::card_eid(mob_base));
    assert(card_node >= 0);
    assert(kui_ui::to_hex_rgb(ui_m.nodes[card_node].style.bg) == 0x1c1c1e);
    var saw_dark_live_bar = false;
    var qi: i64 = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if q.has_gradient && kui_ui::to_hex_rgb(q.fill) == 0x7472ff {
            saw_dark_live_bar = true;
        }
        qi += 1;
    }
    assert(saw_dark_live_bar);

    // Chinese localization
    ui_m.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    mc_m.toggle_pin_day(10);
    mc_boxed_frame(mc_m, ui_m, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "实时计量"));
    assert(kui_ui::drawlist_has_text(dl, "+320 次调用"));
    assert(kui_ui::drawlist_has_text(dl, "已固定 · Sep 11"));

    // Session-isolated `demo(ui)` across preview slots 0 and 1
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;

    demo_frame(ui0, dl);
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    demo_frame(ui1, dl);

    // Mutate slot 0 via burst button click -> slot 0 updates, slot 1 stays untouched!
    let base0 = kui_ui::eid_hash("metering-chart");
    click_eid(ui0, kui_metering_chart::burst_btn_eid(base0));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "$52.32k"));

    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "$52.05k"));
    assert(!kui_ui::drawlist_has_text(dl, "$52.32k"));
}

fn main() {
    test_whole_percentages_fold_remainder_and_sum_to_hundred();
    test_live_burst_grows_today_bar_and_totals();
    test_dock_proximity_slides_and_click_pinning_glide_smoothly();
    test_ceiling_axis_formatter_and_builders();
    test_visual_parity_badge_header_bars_pin_dot_and_tooltip();
    test_mount_wave_and_live_growth_drift();
    test_keyboard_navigation_and_focus();
    test_loading_empty_no_usage_and_reduced_motion();
    test_responsive_layout_dark_i18n_and_demo_isolation();
}
