// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `kpi-chart`:
//   1. Port of Rust unit test 1: `compact_kpi_formatter_formats_thousands_and_negatives`
//      + M/k/sub-1k formatting, real Unicode minus U+2212, nice_axis_ceiling, Catmull-Rom clamp & polyline sampling
//   2. Port of Rust unit test 2: `toggling_series_updates_visible_total_and_keeps_at_least_one`
//      + SeriesToggled events, >= 1 visible guard, solo-clear on hide, KpiSeries.sum & with_visible
//   3. Port of Rust unit test 3: `scrub_x_glides_between_buckets_and_solo_series_dims_others`
//      + 45ms mid-flight Slide::snappy scrub_x glide & series_opacities dim toward 0.22
//   4. Day-0 NO delta badge check (no bogus fabrication), positive/negative bucket deltas (`+ ` / `− ` spacing),
//      inline context caption beside delta badge, and footer preservation ("Top 5 channels")
//   5. Line <-> Area 0.26s morph, single compact h=24 style toggle, mount reveal (0.72s), Y-ceiling spring (0.34s),
//      and dual-pass AA stroke + vertical gradient area fill geometry
//   6. Continuous pointer mouse-move scrubbing across plot width, tooltip left-flip, legend click/right-click/hover,
//      and native keyboard navigation (`Left`, `Right`, `Escape`)
//   7. Full builder API + `loading` skeleton, `empty` card state, and `"No data yet"` / custom `empty_text` plot overlay
//   8. Strict reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`) with zero RAF burn
//   9. Responsive Desktop 1280px & Mobile 390px layout, 3 aligned Y ticks & 3 gridlines, Dark mode (`#1c1c1e`/`#252527`), ZH i18n
//  10. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.kpi_chart;

fn kpi_frame(
    chart: kui_kpi_chart::KpiChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = chart.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn kpi_boxed_frame(
    chart: kui_kpi_chart::KpiChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = chart.render(ui);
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
    let el = kui_kpi_chart::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().justify_center().child(el);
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

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, .. }, "");
}

fn right_click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 3, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 3, .. }, "");
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, key_name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, key_name);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyUp, .. }, key_name);
}

// 1. Direct port of Rust `compact_kpi_formatter_formats_thousands_and_negatives` + axis/spline math
fn test_compact_kpi_formatter_formats_thousands_and_negatives() {
    assert(kui_kpi_chart::format_kpi_value(6000.0, "$", "") == "$6k");
    assert(kui_kpi_chart::format_kpi_value(7900.0, "$", "") == "$7.9k");
    let neg = kui_kpi_chart::format_kpi_value(-2400.0, "$", "");
    assert(neg == "−$2.4k");
    // Verify real Unicode minus U+2212 (UTF-8 bytes E2 88 92), NOT ASCII '-' (0x2D).
    assert(neg.len >= 3 && neg[0] == 0xE2 && neg[1] == 0x88 && neg[2] == 0x92);

    // Millions, sub-thousands, suffixes, zero, and non-finite fallback
    assert(kui_kpi_chart::format_kpi_value(1000000.0, "$", "") == "$1M");
    assert(kui_kpi_chart::format_kpi_value(2500000.0, "$", "") == "$2.5M");
    assert(kui_kpi_chart::format_kpi_value(-1400000.0, "€", "/mo") == "−€1.4M/mo");
    assert(kui_kpi_chart::format_kpi_value(850.0, "$", "") == "$850");
    assert(kui_kpi_chart::format_kpi_value(12.4, "", "%") == "12.4%");
    assert(kui_kpi_chart::format_kpi_value(0.0, "$", "") == "$0");
    let inf_v: f64 = 1.0 / 0.0;
    let nan_v: f64 = inf_v - inf_v;
    assert(kui_kpi_chart::format_kpi_value(inf_v, "$", "") == "$0");
    assert(kui_kpi_chart::format_kpi_value(nan_v, "$", " req") == "$0 req");

    // Nice axis ceiling steps matching Rust nice_axis_ceiling
    assert(abs(kui_kpi_chart::nice_axis_ceiling(5900.0) - 6000.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(2700.0) - 3000.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(1700.0) - 2000.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(110.0) - 120.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(8500.0) - 10000.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(0.0) - 100.0) < 0.01);
    assert(abs(kui_kpi_chart::nice_axis_ceiling(nan_v) - 100.0) < 0.01);

    // Clamped Catmull-Rom never overshoots segment min/max Y, and sample_polyline_y interpolates cleanly
    let raw: kgpui::Point[4] = [
        kgpui::Point { x: 0.0, y: 100.0 },
        kgpui::Point { x: 100.0, y: 20.0 },
        kgpui::Point { x: 200.0, y: 20.0 },
        kgpui::Point { x: 300.0, y: 90.0 },
    ];
    var smooth: kgpui::Point[>..] = [];
    kui_kpi_chart::build_smooth_points(raw, smooth);
    assert(smooth.len == (4 - 1) * 6 + 1);
    var idx: i64 = 0;
    while idx < smooth.len {
        assert(smooth[idx].y >= 20.0 - 0.001 && smooth[idx].y <= 100.0 + 0.001);
        idx += 1;
    }
    let y_mid, ok_mid = kui_kpi_chart::sample_polyline_y(smooth, 150.0);
    assert(ok_mid && abs(y_mid - 20.0) < 0.05);
}

// 2. Direct port of Rust `toggling_series_updates_visible_total_and_keeps_at_least_one`
fn test_toggling_series_updates_visible_total_and_keeps_at_least_one() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var chart = kui_kpi_chart::new("kpi-test");
    let full = chart.visible_total();
    assert(abs(full - 96400.0) < 1.0);

    // Toggle organic off -> total drops and SeriesToggled event emitted
    assert(chart.toggle_series("organic"));
    assert(chart.visible_total() < full);
    assert(!chart.series[0].visible);
    let evs1 = chart.take_events();
    assert(evs1.len == 1);
    var saw_org_off = false;
    match evs1[0] {
        SeriesToggled st => { if st.id == "organic" && !st.visible { saw_org_off = true; } },
        _ => {},
    }
    assert(saw_org_off);

    // Toggle remaining series; last visible ("partners") MUST stay visible
    assert(chart.toggle_series("paid"));
    assert(chart.toggle_series("referral"));
    assert(chart.toggle_series("direct"));
    chart.clear_events();
    assert(!chart.toggle_series("partners"));
    assert(chart.series[4].visible);
    assert(chart.visible_total() > 0.0);
    assert(chart.take_events().len == 0);

    // Re-enabling organic restores it; toggling a soloed series off clears solo state
    assert(chart.toggle_series("organic"));
    assert(chart.series[0].visible);
    chart.toggle_solo_series("organic");
    assert(chart.has_solo_series && chart.solo_series == "organic");
    assert(chart.toggle_series("organic"));
    assert(!chart.has_solo_series);

    // KpiSeries.sum skips non-finite values, and with_visible configures initial visibility
    let inf_v: f64 = 1.0 / 0.0;
    let nan_v: f64 = inf_v - inf_v;
    let vals: f64[4] = [100.0, nan_v, 250.0, inf_v];
    let s = kui_kpi_chart::series_new("s1", "Series 1", kui_ui::rgb(0x4fb0fe), vals).with_visible(false);
    assert(!s.visible);
    assert(abs(s.sum() - 350.0) < 0.001);
}

// 3. Direct port of Rust `scrub_x_glides_between_buckets_and_solo_series_dims_others`
fn test_scrub_x_glides_between_buckets_and_solo_series_dims_others() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var chart = kui_kpi_chart::new("kpi-scrub");
    // Advance past 0.72s mount reveal and settle initial bounds
    kui_ui::advance_test_clock(1.0);
    kpi_frame(chart, ui, dl, 500.0, 400.0);
    kpi_frame(chart, ui, dl, 500.0, 400.0);

    // Enter scrub at bucket 1, verify bucket total == 12,500, then scrub to bucket 5 and solo organic
    chart.set_scrub_index(1, false);
    assert(abs(chart.bucket_or_period_total(1) - 12500.0) < 1.0);
    chart.set_scrub_index(5, false);
    chart.toggle_solo_series("organic");
    kpi_frame(chart, ui, dl, 500.0, 400.0);
    assert(ui.needs_redraw);

    // Advance clock 45ms -> scrub_x must be mid-glide between 1/6 and 5/6, and Paid ads dimming toward 0.22
    kui_ui::advance_test_clock(0.045);
    kpi_frame(chart, ui, dl, 500.0, 400.0);

    let gx, _ = chart.scrub_x.value(false);
    assert(gx > (1.0 / 6.0) && gx < (5.0 / 6.0));
    let dimmed, _ = chart.series_opacities[1].value(false);
    assert(dimmed < 0.95 && dimmed > 0.22);
    let org_a, _ = chart.series_opacities[0].value(false);
    assert(org_a > 0.99);

    // Settle after 600ms -> reaches exact targets
    kui_ui::advance_test_clock(0.60);
    kpi_frame(chart, ui, dl, 500.0, 400.0);
    let gx_done, _ = chart.scrub_x.value(false);
    let dim_done, _ = chart.series_opacities[1].value(false);
    assert(abs(gx_done - (5.0 / 6.0)) < 0.01);
    assert(abs(dim_done - 0.22) < 0.01);
}

// 4. Day-0 No-Delta Check, Positive/Negative Bucket Deltas, Inline Context Caption & Intact Footer
fn test_day0_no_delta_inline_context_and_footer_intact() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var chart = kui_kpi_chart::new("kpi-delta");
    let base = kui_ui::eid_hash("kpi-delta");

    // Idle state: $96.4k, "+ $7.9k" (with space!), footer "Top 5 channels", NO tooltip
    kpi_frame(chart, ui, dl);
    kpi_frame(chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Revenue"));
    assert(kui_ui::drawlist_has_text(dl, "$96.4k"));
    assert(kui_ui::drawlist_has_text(dl, "+ $7.9k"));
    assert(kui_ui::drawlist_has_text(dl, "Top 5 channels"));
    assert(has_node_eid(ui, kui_kpi_chart::delta_badge_eid(base)));
    assert(!has_node_eid(ui, kui_kpi_chart::tooltip_eid(base)));

    // Scrub to idx == 0 ("Mon, Mar 3"): delta badge MUST BE OMITTED (no bogus 8% fabrication!)
    chart.set_scrub_index(0, true);
    kpi_frame(chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$11.6k"));
    assert(kui_ui::drawlist_has_text(dl, "Mon, Mar 3"));
    assert(kui_ui::drawlist_has_text(dl, "Top 5 channels"));
    assert(!has_node_eid(ui, kui_kpi_chart::delta_badge_eid(base)));
    assert(has_node_eid(ui, kui_kpi_chart::tooltip_eid(base)));

    // Scrub to idx == 1 ("Tue, Mar 4"): 12500 - 11600 = +900 -> "+ $900", footer STILL "Top 5 channels"
    chart.set_scrub_index(1, true);
    kpi_frame(chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$12.5k"));
    assert(kui_ui::drawlist_has_text(dl, "+ $900"));
    assert(kui_ui::drawlist_has_text(dl, "Tue, Mar 4"));
    assert(kui_ui::drawlist_has_text(dl, "Top 5 channels"));
    assert(has_node_eid(ui, kui_kpi_chart::delta_badge_eid(base)));

    // Negative bucket delta check with custom series dropping from 5000 to 3000 -> "− $2k"
    let drop_vals: f64[3] = [5000.0, 3000.0, 4500.0];
    let drop_lbls: (const u8[:])[3] = ["D1", "D2", "D3"];
    let drop_s: kui_kpi_chart::KpiSeries[1] = [
        kui_kpi_chart::series_new("mrr", "MRR", kui_ui::rgb(0x4fb0fe), drop_vals),
    ];
    var neg_chart = kui_kpi_chart::new("kpi-neg")
        .with_labels(drop_lbls)
        .with_series(drop_s)
        .with_default_index(1);
    kpi_frame(neg_chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "− $2k"));
}

// 5. Line <-> Area Morph (0.26s), Mount Reveal (0.72s), Y-Ceiling Spring (0.34s) & Gradient Area Geometry
fn test_line_area_morph_mount_reveal_and_y_ceiling_spring() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var chart = kui_kpi_chart::new("kpi-morph");
    let base = kui_ui::eid_hash("kpi-morph");

    // Mount reveal at t = +0.05s: partial curve drawn, RAF requested
    kui_ui::advance_test_clock(0.05);
    kpi_frame(chart, ui, dl);
    kpi_frame(chart, ui, dl);
    assert(ui.needs_redraw);
    let plot_node_early = find_node_idx(ui, kui_kpi_chart::plot_eid(base));
    assert(plot_node_early >= 0);
    let canvas_early = ui.nodes[plot_node_early].first_child as i64;
    assert(canvas_early >= 0);
    let early_tris = ui.nodes[canvas_early].tri_count;

    // Advance past 0.72s mount reveal -> more curve vertices drawn!
    kui_ui::advance_test_clock(0.80);
    kpi_frame(chart, ui, dl);
    let plot_node_full = find_node_idx(ui, kui_kpi_chart::plot_eid(base));
    let canvas_full = ui.nodes[plot_node_full].first_child as i64;
    let line_tris = ui.nodes[canvas_full].tri_count;
    assert(line_tris > early_tris);

    // Single compact h=24 style toggle button showing "Line"
    let st_b = ui.bounds_of(kui_kpi_chart::style_toggle_eid(base));
    assert(abs(st_b.size.height - 24.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Line"));
    assert(!kui_ui::drawlist_has_text(dl, "Area"));

    // Click style toggle -> flips to Area, emits StyleChanged, morphs smoothly over 0.26s
    chart.clear_events();
    click_eid(ui, kui_kpi_chart::style_toggle_eid(base));
    kpi_frame(chart, ui, dl);
    assert(chart.style == kui_kpi_chart::KpiChartStyle.Area);
    assert(ui.needs_redraw);
    let evs = chart.take_events();
    assert(evs.len == 1);
    var saw_area_ev = false;
    match evs[0] {
        StyleChanged sc => { if sc.style == kui_kpi_chart::KpiChartStyle.Area { saw_area_ev = true; } },
        _ => {},
    }
    assert(saw_area_ev);

    // Mid-morph at +0.06s: pro_swap_label reveals "Area" & area_mix strictly in (0.05, 0.95)
    kui_ui::advance_test_clock(0.06);
    kpi_frame(chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Area"));
    let am_mid, _ = chart.area_mix.value(false);
    assert(am_mid > 0.05 && am_mid < 0.95);
    assert(ui.needs_redraw);

    // Settled Area mode (+0.45s): area_mix ~ 1.0, swap finished ("Area" only), extra Gouraud gradient triangles emitted
    kui_ui::advance_test_clock(0.45);
    kpi_frame(chart, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Area"));
    assert(!kui_ui::drawlist_has_text(dl, "Line"));
    let am_done, _ = chart.area_mix.value(false);
    assert(am_done > 0.98);
    let plot_node_area = find_node_idx(ui, kui_kpi_chart::plot_eid(base));
    let canvas_area = ui.nodes[plot_node_area].first_child as i64;
    let area_tris = ui.nodes[canvas_area].tri_count;
    assert(area_tris > line_tris + 200);
    // Verify gradient area contains both positive-alpha top vertices and zero-alpha bottom vertices
    let t_start = ui.nodes[canvas_area].tri_start as i64;
    var has_zero_alpha = false;
    var has_soft_top = false;
    var vi: i64 = 0;
    while vi < area_tris {
        let va = ui.custom_verts[t_start + vi].a;
        if va <= 0.001 { has_zero_alpha = true; }
        if va > 0.05 && va < 0.25 { has_soft_top = true; }
        vi += 1;
    }
    assert(has_zero_alpha && has_soft_top);

    // Toggle Organic & Paid ads off -> Y-ceiling springs from 6000 toward 3000 (0.34s)
    assert(chart.toggle_series("organic"));
    assert(chart.toggle_series("paid"));
    kpi_frame(chart, ui, dl);
    kui_ui::advance_test_clock(0.08);
    kpi_frame(chart, ui, dl);
    let ceil_mid = kui::pro_spring_f32(ui, kui_kpi_chart::y_ceil_eid(base), 3000.0, 0.34, false);
    assert(ceil_mid < 5900.0 && ceil_mid > 3100.0);
    assert(kui_ui::drawlist_has_text(dl, "$3k"));
    assert(kui_ui::drawlist_has_text(dl, "$1.5k"));
}

// 6. Continuous Pointer Scrubbing, Tooltip Flip, Legend Click/Right-Click/Hover & Native Keyboard
fn test_continuous_scrubbing_legend_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var chart = kui_kpi_chart::new("kpi-int");
    let base = kui_ui::eid_hash("kpi-int");
    let plot_id = kui_kpi_chart::plot_eid(base);
    let tip_id = kui_kpi_chart::tooltip_eid(base);

    kpi_frame(chart, ui, dl);
    kpi_frame(chart, ui, dl);
    let pb = ui.bounds_of(plot_id);
    assert(pb.size.width > 200.0 && abs(pb.size.height - 128.0) < 0.5);

    // Move mouse to left edge (bucket 0) -> continuous scrub activates bucket 0
    chart.clear_events();
    move_mouse(ui, pb.origin.x + 2.0, pb.origin.y + pb.size.height * 0.5);
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == 0);
    assert(has_node_eid(ui, tip_id));
    let tip_left_b = ui.bounds_of(tip_id);

    // Move mouse continuously to right edge (bucket 6) -> scrubs to 6 & tooltip flips to LEFT of crosshair!
    move_mouse(ui, pb.origin.x + pb.size.width - 2.0, pb.origin.y + pb.size.height * 0.5);
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == 6);
    assert(kui_ui::drawlist_has_text(dl, "Sun, Mar 9"));
    let tip_right_b = ui.bounds_of(tip_id);
    assert(tip_right_b.origin.x + tip_right_b.size.width <= pb.origin.x + pb.size.width + 0.5);
    assert(tip_right_b.origin.x > tip_left_b.origin.x);

    // Move mouse outside plot -> clears scrub cleanly
    move_mouse(ui, 4.0, 4.0);
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == -1);
    assert(!has_node_eid(ui, tip_id));

    // Focus card -> Right scrubs 0 -> 1, Left scrubs back to 0, Escape clears both scrub and solo!
    ui.set_focus(base, true);
    press_key(ui, "Right");
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == 0);
    press_key(ui, "Right");
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == 1);
    press_key(ui, "Left");
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == 0);

    // Click legend pill "Organic" -> solos Organic; hover pill "Direct" -> spotlights Direct
    click_eid(ui, kui_kpi_chart::legend_eid(base, "organic"));
    kpi_frame(chart, ui, dl);
    assert(chart.has_solo_series && chart.solo_series == "organic");
    assert(chart.spotlight_series_index() == 0);

    hover_eid(ui, kui_kpi_chart::legend_eid(base, "direct"));
    kpi_frame(chart, ui, dl);
    assert(chart.spotlight_series_index() == 3);
    move_mouse(ui, 4.0, 4.0);
    kpi_frame(chart, ui, dl);
    assert(chart.spotlight_series_index() == 0); // returns to solo Organic

    // Escape clears BOTH scrub index AND solo series
    ui.set_focus(base, true);
    press_key(ui, "Escape");
    kpi_frame(chart, ui, dl);
    assert(chart.active_index() == -1);
    assert(!chart.has_solo_series);
    assert(chart.spotlight_series_index() == -1);

    // Right-click legend pill toggles individual series visibility (with >= 1 guard)
    right_click_eid(ui, kui_kpi_chart::legend_eid(base, "partners"));
    kpi_frame(chart, ui, dl);
    assert(!chart.series[4].visible);
}

// 7. Full Builders + `loading`, `empty`, and `"No data yet"` / Custom `empty_text` States
fn test_builders_loading_empty_and_no_data_yet() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Custom builders: title, headline, delta, format, labels, tooltip_labels, footer, default_index, style
    let lbls: (const u8[:])[4] = ["Q1", "Q2", "Q3", "Q4"];
    let tlbls: (const u8[:])[4] = ["Quarter 1", "Quarter 2", "Quarter 3", "Quarter 4"];
    let vals: f64[4] = [1000.0, 2000.0, 3000.0, 4000.0];
    let ser: kui_kpi_chart::KpiSeries[1] = [
        kui_kpi_chart::series_new("arr", "ARR", kui_ui::rgb(0x13b3a0), vals),
    ];
    var custom = kui_kpi_chart::new("kpi-custom")
        .with_title("Net ARR")
        .with_labels(lbls)
        .with_tooltip_labels(tlbls)
        .with_series(ser)
        .with_headline(12000.0)
        .with_delta(1500.0)
        .with_format("€", "", 1000.0, 2, "k")
        .with_footer("Enterprise cohort")
        .with_style(kui_kpi_chart::KpiChartStyle.Area)
        .with_default_index(2);

    kpi_frame(custom, ui, dl);
    assert(custom.style == kui_kpi_chart::KpiChartStyle.Area);
    assert(custom.active_index() == 2);
    assert(kui_ui::drawlist_has_text(dl, "Net ARR"));
    assert(kui_ui::drawlist_has_text(dl, "€3.00k"));
    assert(kui_ui::drawlist_has_text(dl, "+ €1k"));
    assert(kui_ui::drawlist_has_text(dl, "Quarter 3"));
    assert(kui_ui::drawlist_has_text(dl, "Enterprise cohort"));

    // Loading skeleton state (reduced motion -> zero RAF; normal motion -> animates shimmer)
    var loading_c = kui_kpi_chart::new("kpi-load").with_loading(true);
    let load_base = kui_ui::eid_hash("kpi-load");
    kpi_frame(loading_c, ui, dl);
    assert(has_node_eid(ui, kui_kpi_chart::loading_eid(load_base)));
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;
    kpi_frame(loading_c, ui, dl);
    assert(ui.needs_redraw);
    ui.reduced_motion = true;

    // Empty card state (EN & ZH)
    var empty_c = kui_kpi_chart::new("kpi-empty").with_empty(true);
    let emp_base = kui_ui::eid_hash("kpi-empty");
    kpi_frame(empty_c, ui, dl);
    assert(has_node_eid(ui, kui_kpi_chart::empty_card_eid(emp_base)));
    assert(kui_ui::drawlist_has_text(dl, "No KPI series"));
    ui.chinese = true;
    kpi_frame(empty_c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无指标序列"));
    ui.chinese = false;

    // Zero-data plot overlay ("No data yet" default + custom `with_empty_text`)
    let zeros: f64[3] = [0.0, 0.0, 0.0];
    let zser: kui_kpi_chart::KpiSeries[1] = [
        kui_kpi_chart::series_new("z", "Zero", kui_ui::rgb(0x4fb0fe), zeros),
    ];
    var nodata = kui_kpi_chart::new("kpi-nodata").with_series(zser);
    let nd_base = kui_ui::eid_hash("kpi-nodata");
    kpi_frame(nodata, ui, dl);
    assert(has_node_eid(ui, kui_kpi_chart::empty_plot_eid(nd_base)));
    assert(kui_ui::drawlist_has_text(dl, "No data yet"));

    var custom_nd = nodata.with_empty_text("Awaiting telemetry");
    kpi_frame(custom_nd, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Awaiting telemetry"));
}

// 8. Strict Reduced-Motion Compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
fn test_reduced_motion_and_disabled_motion_zero_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    // Test global theme `disabled_motion()` even when `ui.reduced_motion == false`!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    kui_ui::set_test_clock(true, 70.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    var chart = kui_kpi_chart::new("kpi-rm");
    let base = kui_ui::eid_hash("kpi-rm");

    // Frame 1 measures bounds; Frame 2 has exact bounds -> ZERO RAF burn!
    kpi_frame(chart, ui, dl);
    kpi_frame(chart, ui, dl);
    assert(!ui.needs_redraw);

    // Style toggle snaps area_mix immediately to 1.0 with ZERO RAF!
    click_eid(ui, kui_kpi_chart::style_toggle_eid(base));
    kpi_frame(chart, ui, dl);
    let am, am_mov = chart.area_mix.value(true);
    assert(abs(am - 1.0) < 0.001 && !am_mov);
    assert(!ui.needs_redraw);

    // Scrub & solo snap immediately with ZERO RAF!
    chart.set_scrub_index(1, true);
    chart.set_scrub_index(5, true);
    chart.toggle_solo_series("organic");
    kpi_frame(chart, ui, dl);
    let gx, gx_mov = chart.scrub_x.value(true);
    let dim_a, dim_mov = chart.series_opacities[1].value(true);
    assert(abs(gx - (5.0 / 6.0)) < 0.001 && !gx_mov);
    assert(abs(dim_a - 0.22) < 0.001 && !dim_mov);
    assert(!ui.needs_redraw);
}

// 9. Responsive Desktop 1280px & Mobile 390px Layout, 3 Aligned Ticks/Gridlines, Dark Mode & ZH i18n
fn test_desktop_1280_mobile_390_dark_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 80.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    // Desktop 1280px light mode
    var chart = kui_kpi_chart::new("kpi-desk");
    let base = kui_ui::eid_hash("kpi-desk");
    kpi_frame(chart, ui, dl, 1280.0, 800.0);
    kpi_frame(chart, ui, dl, 1280.0, 800.0);

    let desk_card = ui.bounds_of(base);
    let desk_plot = ui.bounds_of(kui_kpi_chart::plot_eid(base));
    let desk_foot = ui.bounds_of(kui_kpi_chart::footer_eid(base));
    assert(desk_card.size.width <= 460.5 && desk_card.size.width >= 459.0);
    assert(abs(desk_plot.size.height - 128.0) < 0.5);
    assert(desk_plot.origin.x + desk_plot.size.width <= desk_card.origin.x + desk_card.size.width);
    assert(desk_foot.origin.x + desk_foot.size.width <= desk_card.origin.x + desk_card.size.width + 0.5);

    // Exact 3 Y ticks ($6k, $3k, $0) aligned with exact 3 horizontal gridlines (y = 0, 64, 127)
    assert(kui_ui::drawlist_has_text(dl, "$6k"));
    assert(kui_ui::drawlist_has_text(dl, "$3k"));
    assert(kui_ui::drawlist_has_text(dl, "$0"));
    let desk_plot_n = find_node_idx(ui, kui_kpi_chart::plot_eid(base));
    assert(desk_plot_n >= 0);
    let desk_canvas_n = ui.nodes[desk_plot_n].first_child as i64;
    assert(desk_canvas_n >= 0 && ui.nodes[desk_canvas_n].tri_count >= 18);
    let g_off = ui.nodes[desk_canvas_n].tri_start as i64;
    // Gridline 0 top at y=0, Gridline 1 top at y=64, Gridline 2 top at y=127
    var g0_min: f32 = 999.0;
    var g1_min: f32 = 999.0;
    var g2_min: f32 = 999.0;
    var gk: i64 = 0;
    while gk < 6 {
        if ui.custom_verts[g_off + gk].y < g0_min { g0_min = ui.custom_verts[g_off + gk].y; }
        if ui.custom_verts[g_off + 6 + gk].y < g1_min { g1_min = ui.custom_verts[g_off + 6 + gk].y; }
        if ui.custom_verts[g_off + 12 + gk].y < g2_min { g2_min = ui.custom_verts[g_off + 12 + gk].y; }
        gk += 1;
    }
    assert(abs(g0_min - 0.0) < 0.5);
    assert(abs(g1_min - 64.0) < 0.5);
    assert(abs(g2_min - 127.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Mar 3"));
    assert(kui_ui::drawlist_has_text(dl, "Mar 6"));
    assert(kui_ui::drawlist_has_text(dl, "Mar 9"));

    // Mobile 390px dark mode (AffectProStage inner box = 358px with 16px horizontal padding)
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;
    var mob_chart = kui_kpi_chart::new("kpi-mob").with_default_index(4);
    let mob_base = kui_ui::eid_hash("kpi-mob");

    kpi_boxed_frame(mob_chart, ui_mob, dl, 358.0, 390.0, 844.0);
    kpi_boxed_frame(mob_chart, ui_mob, dl, 358.0, 390.0, 844.0);

    let mob_card = ui_mob.bounds_of(mob_base);
    let mob_plot = ui_mob.bounds_of(kui_kpi_chart::plot_eid(mob_base));
    let mob_foot = ui_mob.bounds_of(kui_kpi_chart::footer_eid(mob_base));
    let mob_tip = ui_mob.bounds_of(kui_kpi_chart::tooltip_eid(mob_base));
    assert(mob_card.size.width <= 358.5 && mob_card.size.width >= 357.0);
    assert(mob_plot.origin.x + mob_plot.size.width <= mob_card.origin.x + mob_card.size.width);
    assert(mob_foot.origin.x + mob_foot.size.width <= mob_card.origin.x + mob_card.size.width + 0.5);
    assert(mob_tip.origin.x >= mob_plot.origin.x - 0.5);
    assert(mob_tip.origin.x + mob_tip.size.width <= mob_plot.origin.x + mob_plot.size.width + 0.5);

    // Verify dark card bg (#1c1c1e) and dark tooltip pop_bg (#252527)
    let mob_card_n = find_node_idx(ui_mob, mob_base);
    assert(mob_card_n >= 0 && kui_ui::to_hex_rgb(ui_mob.nodes[mob_card_n].style.bg) == 0x1c1c1e);
    let mob_tip_wrap = find_node_idx(ui_mob, kui_kpi_chart::tooltip_eid(mob_base));
    assert(mob_tip_wrap >= 0);
    let mob_tip_box = ui_mob.nodes[mob_tip_wrap].first_child as i64;
    assert(mob_tip_box >= 0 && kui_ui::to_hex_rgb(ui_mob.nodes[mob_tip_box].style.bg) == 0x252527);

    // Chinese localization
    ui_mob.chinese = true;
    kpi_boxed_frame(mob_chart, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "折线"));
    mob_chart.toggle_style();
    kpi_boxed_frame(mob_chart, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "面积"));
}

// 10. Session-Isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("kpi-chart");
    let base1 = kui_ui::eid_hash("kpi-chart-1");
    assert(has_node_eid(ui0, kui_kpi_chart::style_toggle_eid(base0)));
    assert(has_node_eid(ui1, kui_kpi_chart::style_toggle_eid(base1)));

    // Mutate slot 0 (Area style + solo Organic) -> slot 1 stays untouched (Line, full $96.4k)
    click_eid(ui0, kui_kpi_chart::style_toggle_eid(base0));
    demo_frame(ui0, dl);
    click_eid(ui0, kui_kpi_chart::legend_eid(base0, "organic"));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "Area"));
    assert(!kui_ui::drawlist_has_text(dl, "$96.4k"));

    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "Line"));
    assert(kui_ui::drawlist_has_text(dl, "$96.4k"));
    assert(kui_ui::drawlist_has_text(dl, "+ $7.9k"));
}

fn main() {
    test_compact_kpi_formatter_formats_thousands_and_negatives();
    test_toggling_series_updates_visible_total_and_keeps_at_least_one();
    test_scrub_x_glides_between_buckets_and_solo_series_dims_others();
    test_day0_no_delta_inline_context_and_footer_intact();
    test_line_area_morph_mount_reveal_and_y_ceiling_spring();
    test_continuous_scrubbing_legend_and_keyboard();
    test_builders_loading_empty_and_no_data_yet();
    test_reduced_motion_and_disabled_motion_zero_raf();
    test_desktop_1280_mobile_390_dark_and_i18n();
    test_demo_session_isolation();
}
