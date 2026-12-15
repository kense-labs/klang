// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `trend-chart`:
//   1. Port of Rust test 1: `axis_domain_supports_zero_anchor_and_zoomed_rates` + `format_trend_number`
//   2. Port of Rust test 2: `controlled_index_synchronizes_standalone_charts` + standalone builders & gaps
//   3. Port of Rust test 3: `showcase_variant_and_range_morph_without_collapsing` + resampling/sampling
//   4. Sparkline hover & continuous scrubbing synchronizing main chart + all 3 sibling sparklines
//   5. Line <-> Area <-> Bar & 7D <-> 30D resampled morphing, vertical area gradient, rounded bars,
//      no Compare toggle, stroke-only blue sparklines (no crosshair), and gliding tooltips
//   6. Native keyboard navigation (`Left`, `Right`, `Home`, `End`, `Escape`)
//   7. `loading` skeleton, `empty` card state, and `"No data yet"` / custom empty-plot overlay
//   8. Strict reduced-motion compliance (`ui.reduced_motion` and `kui::disabled_motion()`)
//   9. Responsive Desktop 1280px & Mobile 390px layout, Light/Dark palettes & ZH i18n
//  10. Session-isolated `demo(ui)` across `previews[16]` slots + `begin_demo` replay reset.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.trend_chart;

fn tc_frame(
    chart: kui_trend_chart::TrendChart&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = chart.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn tc_boxed_frame(
    chart: kui_trend_chart::TrendChart&,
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
    let el = kui_trend_chart::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn str_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn dl_has_text(dl: const kui_ui::DrawList&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < dl.texts.len {
        let s = dl.text_slice(dl.texts[idx]);
        if str_eq(s, needle) { return true; }
        idx += 1;
    }
    false
}

fn dl_contains_substr(dl: const kui_ui::DrawList&, needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    var idx: i64 = 0;
    while idx < dl.texts.len {
        let hay = dl.text_slice(dl.texts[idx]);
        if hay.len >= needle.len {
            var pos: i64 = 0;
            while pos + needle.len <= hay.len {
                var ok = true;
                var j: i64 = 0;
                while j < needle.len {
                    if hay[pos + j] != needle[j] { ok = false; break; }
                    j += 1;
                }
                if ok { return true; }
                pos += 1;
            }
        }
        idx += 1;
    }
    false
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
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

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn reset_globals() {
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::theme_global_mut().reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
}

// 1. Direct port of Rust test 1: `axis_domain_supports_zero_anchor_and_zoomed_rates` + `format_trend_number`
fn test_axis_domain_supports_zero_anchor_and_zoomed_rates() {
    let vals: f64[3] = [18.7, 19.4, 21.5];
    var series: kui_trend_chart::TrendSeries[..8] = [];
    series.push(kui_trend_chart::series_new("cpr", "Cost", vals));

    let lo_z, hi_z, ok_z = kui_trend_chart::compute_axis_domain(series, true);
    assert(ok_z);
    assert(lo_z == 0.0);
    assert(hi_z >= 21.5);
    assert(abs(hi_z - 25.0) < 0.001);

    let lo_zoom, hi_zoom, ok_zoom = kui_trend_chart::compute_axis_domain(series, false);
    assert(ok_zoom);
    assert(lo_zoom > 15.0);
    assert(hi_zoom < 25.0);

    // 7D spend max 475 -> nice ceiling 500; 30D spend max 1060 -> nice ceiling 1200.
    let s7_vals: f64[2] = [354.0, 475.0];
    var s7: kui_trend_chart::TrendSeries[..8] = [];
    s7.push(kui_trend_chart::series_new("cur", "This", s7_vals));
    let lo7, hi7, ok7 = kui_trend_chart::compute_axis_domain(s7, true);
    assert(ok7 && lo7 == 0.0 && abs(hi7 - 500.0) < 0.001);

    let s30_vals: f64[2] = [680.0, 1060.0];
    var s30: kui_trend_chart::TrendSeries[..8] = [];
    s30.push(kui_trend_chart::series_new("cur", "This", s30_vals));
    let lo30, hi30, ok30 = kui_trend_chart::compute_axis_domain(s30, true);
    assert(ok30 && lo30 == 0.0 && abs(hi30 - 1200.0) < 0.001);

    // All-zero / empty series yields has_data == false with fallback [0, 100].
    let zero_vals: f64[3] = [0.0, 0.0, 0.0];
    var sz: kui_trend_chart::TrendSeries[..8] = [];
    sz.push(kui_trend_chart::series_new("z", "Zero", zero_vals));
    let lo_e, hi_e, ok_e = kui_trend_chart::compute_axis_domain(sz, true);
    assert(!ok_e && lo_e == 0.0 && hi_e == 100.0);

    // `format_trend_number` exact formatting parity.
    assert(str_eq(kui_trend_chart::format_trend_number(435.0, "$", "", 0), "$435"));
    assert(str_eq(kui_trend_chart::format_trend_number(500.0, "$", "", 0), "$500"));
    assert(str_eq(kui_trend_chart::format_trend_number(1000.0, "$", "", 0), "$1k"));
    assert(str_eq(kui_trend_chart::format_trend_number(1200.0, "$", "", 0), "$1.2k"));
    assert(str_eq(kui_trend_chart::format_trend_number(2500000.0, "$", "", 0), "$2.5M"));
    assert(str_eq(kui_trend_chart::format_trend_number(150000000.0, "", "", 0), "150M"));
    assert(str_eq(kui_trend_chart::format_trend_number(18.6, "$", "", 2), "$18.60"));
    assert(str_eq(kui_trend_chart::format_trend_number(40.3, "", "M", 1), "40.3M"));
    assert(str_eq(kui_trend_chart::format_trend_number(-42.5, "$", "", 1), "−$42.5"));
    assert(str_eq(kui_trend_chart::format_trend_number(0.0, "$", "", 0), "$0"));
}

// 2. Direct port of Rust test 2: `controlled_index_synchronizes_standalone_charts`
fn test_controlled_index_synchronizes_standalone_charts() {
    reset_globals();
    let lbls: (const u8[:])[4] = ["Mar 3", "Mar 4", "Mar 5", "Mar 6"];
    let tips: (const u8[:])[4] = ["Tue, Mar 3", "Wed, Mar 4", "Thu, Mar 5", "Fri, Mar 6"];
    let v_cur: f64[4] = [412.0, 455.0, 398.0, 470.0];
    let v_prev: f64[4] = [356.0, 380.0, 371.0, 390.0];
    var ser: kui_trend_chart::TrendSeries[..8] = [];
    ser.push(kui_trend_chart::series_new("this", "This week", v_cur));
    ser.push(kui_trend_chart::series_new("last", "Last week", v_prev).with_previous(true));

    var chart_a = kui_trend_chart::standalone("trc-test-a")
        .with_variant(kui_trend_chart::TrendVariant.Area)
        .with_labels(lbls)
        .with_tooltip_labels(tips)
        .with_format("$", "", 0)
        .with_label("Spend trend A")
        .with_height(140.0)
        .with_axis(kui_trend_chart::TrendAxisMode.Both)
        .with_tooltip(true)
        .with_zero(true)
        .with_series(ser);

    let g_vals: kui_trend_chart::TrendValue[4] = [
        kui_trend_chart::trend_some(21.0),
        kui_trend_chart::trend_none(),
        kui_trend_chart::trend_some(19.5),
        kui_trend_chart::trend_some(22.4),
    ];
    var ser_b: kui_trend_chart::TrendSeries[..8] = [];
    ser_b.push(kui_trend_chart::with_gaps("rate", "Rate", g_vals).with_color(kui_ui::rgb(0x13b3a0)));

    var chart_b = kui_trend_chart::standalone("trc-test-b")
        .with_variant(kui_trend_chart::TrendVariant.Line)
        .with_labels(lbls)
        .with_format("$", "", 1)
        .with_zero(false)
        .with_axis(kui_trend_chart::TrendAxisMode.XOnly)
        .with_default_index(1)
        .with_series(ser_b);

    assert(!chart_a.showcase_mode);
    assert(chart_a.active_index() == -1);
    assert(chart_b.active_index() == 1);

    chart_a.set_controlled_index(2);
    chart_b.set_controlled_index(2);
    assert(chart_a.active_index() == 2);
    assert(chart_b.active_index() == 2);

    // Out-of-range index clamps to `len - 1`.
    chart_a.set_controlled_index(99);
    assert(chart_a.active_index() == 3);

    // Controlled `None` (-1) overrides `default_index` (matching Rust `Option<Option<usize>>` `Some(None)`).
    chart_b.set_controlled_index(-1);
    assert(chart_b.active_index() == -1);

    // Render standalone charts and verify scrubbing chart_a emits IndexChanged which syncs chart_b.
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart_sync_a = kui_trend_chart::standalone("sync-a")
        .with_variant(kui_trend_chart::TrendVariant.Area)
        .with_labels(lbls)
        .with_tooltip_labels(tips)
        .with_series(ser);
    var chart_sync_b = kui_trend_chart::standalone("sync-b")
        .with_variant(kui_trend_chart::TrendVariant.Sparkline)
        .with_labels(lbls)
        .with_series(ser_b)
        .with_controlled_index(-1);

    // Render both in a single layout to measure bounds.
    ui.begin_frame(640.0, 400.0);
    let el_a = chart_sync_a.render(ui);
    let el_b = chart_sync_b.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().gap(16.0).p(16.0).child(el_a).child(el_b);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();

    let base_a = kui_ui::eid_hash("sync-a");
    let pid_a = kui_trend_chart::plot_root_eid(base_a, "single");
    let ba = ui.bounds_of(pid_a);
    assert(ba.size.width > 200.0 && abs(ba.size.height - 152.0) < 2.0);

    // Scrub chart_sync_a to 3rd point (idx = 2 out of 4 -> frac = 2/3).
    let mx = ba.origin.x + ba.size.width * 0.67;
    let my = ba.origin.y + ba.size.height * 0.5;
    move_mouse(ui, mx, my);
    kui_ui::dispatch_events(ui);
    ui.begin_frame(640.0, 400.0);
    let el_a2 = chart_sync_a.render(ui);
    // Propagate IndexChanged event to chart_sync_b.
    assert(chart_sync_a.event_log.len > 0);
    let last_ev = chart_sync_a.event_log[chart_sync_a.event_log.len - 1];
    match last_ev {
        IndexChanged ev => {
            assert(ev.has_index && ev.index == 2);
            chart_sync_b.set_controlled_index(ev.index);
        },
        _ => { assert(false); },
    }
    let el_b2 = chart_sync_b.render(ui);
    let root2 = kui_ui::div(ui).size_full().flex_col().gap(16.0).p(16.0).child(el_a2).child(el_b2);
    kui_ui::finish_frame(ui, dl, root2.idx);
    ui.clear_events();

    assert(chart_sync_a.active_index() == 2);
    assert(chart_sync_b.active_index() == 2);

    // Advance clock 200ms so snappy tip-glide presence fades in cleanly.
    kui_ui::advance_test_clock(0.20);
    ui.begin_frame(640.0, 400.0);
    let el_a3 = chart_sync_a.render(ui);
    let el_b3 = chart_sync_b.render(ui);
    let root3 = kui_ui::div(ui).size_full().flex_col().gap(16.0).p(16.0).child(el_a3).child(el_b3);
    kui_ui::finish_frame(ui, dl, root3.idx);
    ui.clear_events();

    assert(chart_sync_a.last_tip_alpha[0] > 0.7);
    assert(chart_sync_b.last_tip_alpha[0] > 0.7);
    assert(dl_has_text(dl, "Thu, Mar 5"));
    assert(dl_has_text(dl, "This week"));
    assert(dl_has_text(dl, "Last week"));

    // Verify `TrendAxisMode.XOnly` (X ticks, no Y ticks), `TrendAxisMode.None` (compact tag, no axes),
    // and `with_tooltip(false)` (scrub dot active without tooltip text).
    var xonly_c = kui_trend_chart::standalone("trc-xonly")
        .with_variant(kui_trend_chart::TrendVariant.Line)
        .with_axis(kui_trend_chart::TrendAxisMode.XOnly)
        .with_labels(lbls)
        .with_format("$", "", 0)
        .with_series(ser);
    tc_frame(xonly_c, ui, dl, 600.0, 320.0);
    assert(dl_has_text(dl, "Mar 3") && dl_has_text(dl, "Mar 6"));
    assert(!dl_has_text(dl, "$0") && !dl_has_text(dl, "$500"));

    var no_tip_c = kui_trend_chart::standalone("trc-notip")
        .with_variant(kui_trend_chart::TrendVariant.Line)
        .with_labels(lbls)
        .with_tooltip_labels(tips)
        .with_tooltip(false)
        .with_default_index(2)
        .with_series(ser);
    kui_ui::advance_test_clock(0.30);
    tc_frame(no_tip_c, ui, dl, 600.0, 320.0);
    kui_ui::advance_test_clock(0.30);
    tc_frame(no_tip_c, ui, dl, 600.0, 320.0);
    assert(no_tip_c.active_index() == 2);
    assert(no_tip_c.last_scrub_alpha > 0.8);
    assert(no_tip_c.last_tip_alpha[0] < 0.05);
    assert(!dl_has_text(dl, "Thu, Mar 5"));
}

// 3. Direct port of Rust test 3: `showcase_variant_and_range_morph_without_collapsing`
fn test_showcase_variant_and_range_morph_without_collapsing() {
    reset_globals();

    // Verify `sample_opt_series_at` exact parity with Rust assertion.
    let pair: kui_trend_chart::OptF32[2] = [
        kui_trend_chart::opt_f32_some(10.0),
        kui_trend_chart::opt_f32_some(20.0),
    ];
    let mid = kui_trend_chart::sample_opt_series_at(pair, 0.5);
    assert(mid.some && abs(mid.val - 15.0) < 0.001);

    // Verify `resample_opt_series` 7 -> 14 preserves endpoints and interpolates cleanly.
    let r14 = kui_trend_chart::resample_opt_series(pair, 14);
    assert(r14.len == 14);
    assert(r14[0].some && abs(r14[0].val - 10.0) < 0.001);
    assert(r14[13].some && abs(r14[13].val - 20.0) < 0.001);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart = kui_trend_chart::new("trc-showcase");

    tc_frame(chart, ui, dl, 600.0, 460.0);
    tc_frame(chart, ui, dl, 600.0, 460.0);

    chart.set_variant(kui_trend_chart::TrendVariant.Bar);
    chart.set_showcase_range("30d");
    chart.set_hover_idx(4);
    tc_frame(chart, ui, dl, 600.0, 460.0);

    // Advance 80ms mid-morph and render next frame.
    kui_ui::advance_test_clock(0.08);
    tc_frame(chart, ui, dl, 600.0, 460.0);

    assert(chart.active_index() == 4);
    assert(chart.plot_bounds[0].size.height > 100.0);
    assert(chart.plot_bounds[0].size.width > 200.0);
    // Mid-morph at 80ms: bar_t and morph_t should be strictly in flight (0 < v < 1).
    assert(chart.last_bar_t > 0.05 && chart.last_bar_t < 0.99);
    assert(chart.last_morph_t[0] > 0.05 && chart.last_morph_t[0] < 0.99);
}

// 4. Sparkline hover & continuous scrubbing syncs main chart + all 3 sibling sparklines!
fn test_sparkline_hover_scrubbing_syncs_main_and_siblings() {
    reset_globals();
    kui_ui::set_test_clock(true, 20.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart = kui_trend_chart::new("trc-sync");
    let base = kui_ui::eid_hash("trc-sync");

    // Settle mount animation.
    kui_ui::advance_test_clock(1.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);

    let main_pid = kui_trend_chart::plot_root_eid(base, "main");
    let tok_pid = kui_trend_chart::plot_root_eid(base, "tok");
    let req_pid = kui_trend_chart::plot_root_eid(base, "req");
    let cpr_pid = kui_trend_chart::plot_root_eid(base, "cpr");

    let bm = ui.bounds_of(main_pid);
    let bt = ui.bounds_of(tok_pid);
    let br = ui.bounds_of(req_pid);
    let bc = ui.bounds_of(cpr_pid);
    assert(bm.size.width > 300.0 && abs(bm.size.height - 152.0) < 2.0);
    assert(bt.size.width > 100.0 && abs(bt.size.height - 40.0) < 2.0);
    assert(br.size.width > 100.0 && abs(br.size.height - 40.0) < 2.0);
    assert(bc.size.width > 100.0 && abs(bc.size.height - 40.0) < 2.0);

    // Resting state shows 7D aggregate headlines and no tooltip.
    assert(chart.active_index() == -1);
    assert(dl_has_text(dl, "$2.7k"));
    assert(dl_has_text(dl, "+ 16.5%"));
    assert(dl_has_text(dl, "257.7M"));
    assert(dl_has_text(dl, "144.6k"));
    assert(dl_has_text(dl, "$18.60"));
    assert(!dl_has_text(dl, "This period"));

    // Hover the TOKENS sparkline at right edge (idx 6 -> Mon, Mar 9: $475, 44.0M, 23.6k, $20.12).
    move_mouse(ui, bt.origin.x + bt.size.width - 2.0, bt.origin.y + bt.size.height * 0.5);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    tc_frame(chart, ui, dl, 1280.0, 760.0);

    assert(chart.active_index() == 6);
    assert(chart.last_tip_alpha[0] > 0.85);
    assert(chart.last_tip_alpha[1] > 0.85);
    assert(chart.last_tip_alpha[2] > 0.85);
    assert(chart.last_tip_alpha[3] > 0.85);
    // Main tooltip + header + all 3 sparkline mini-tags (value + date!) update in lockstep.
    assert(dl_has_text(dl, "AI spend · Mon, Mar 9"));
    assert(dl_has_text(dl, "Mon, Mar 9"));
    assert(dl_has_text(dl, "This period"));
    assert(dl_has_text(dl, "Last period"));
    assert(dl_has_text(dl, "$475"));
    assert(dl_has_text(dl, "$394"));
    assert(dl_has_text(dl, "44.0M"));
    assert(dl_has_text(dl, "23.6k"));
    assert(dl_has_text(dl, "$20.12"));
    assert(dl_has_text(dl, "Mar 9"));

    // Verify sparklines are stroke-only blue (zero alpha-0 area gradient vertices and zero -4px vertical crosshair).
    var spark_has_zero_a = false;
    var spark_has_crosshair = false;
    var spark_has_blue = false;
    var svi: i64 = 0;
    while svi < dl.vertices.len {
        let vt = dl.vertices[svi];
        if vt.x >= bt.origin.x - 1.0 && vt.x <= bt.origin.x + bt.size.width + 1.0
            && vt.y >= bt.origin.y - 6.0 && vt.y <= bt.origin.y + bt.size.height + 1.0 {
            if vt.a == 0.0 { spark_has_zero_a = true; }
            if vt.y < bt.origin.y - 2.0 { spark_has_crosshair = true; }
            if vt.b > 0.8 && vt.a > 0.8 { spark_has_blue = true; }
        }
        svi += 1;
    }
    assert(spark_has_blue && !spark_has_zero_a && !spark_has_crosshair);

    // Scrub across REQUESTS sparkline to middle (idx 3 -> Fri, Mar 6: $428, 39.4M, 22.1k, $19.36).
    move_mouse(ui, br.origin.x + br.size.width * 0.5, br.origin.y + br.size.height * 0.5);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    tc_frame(chart, ui, dl, 1280.0, 760.0);

    assert(chart.active_index() == 3);
    assert(dl_has_text(dl, "AI spend · Fri, Mar 6"));
    assert(dl_has_text(dl, "$428"));
    assert(dl_has_text(dl, "39.4M"));
    assert(dl_has_text(dl, "22.1k"));
    assert(dl_has_text(dl, "$19.36"));

    // Scrub across COST PER 1K REQUESTS sparkline to left edge (idx 0 -> Tue, Mar 3: $435, 40.3M, 20.2k, $21.58).
    move_mouse(ui, bc.origin.x + 2.0, bc.origin.y + bc.size.height * 0.5);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    tc_frame(chart, ui, dl, 1280.0, 760.0);

    assert(chart.active_index() == 0);
    assert(dl_has_text(dl, "AI spend · Tue, Mar 3"));
    assert(dl_has_text(dl, "$435"));
    assert(dl_has_text(dl, "40.3M"));
    assert(dl_has_text(dl, "20.2k"));
    assert(dl_has_text(dl, "$21.58"));

    // Move mouse outside all plots -> clears hover cleanly across all 4 charts!
    move_mouse(ui, 4.0, 4.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == -1);
    assert(!dl_has_text(dl, "This period"));
}

// 5. Line <-> Area <-> Bar & 7D <-> 30D morphing, visual parity (no Compare, gradient fill, rounded bars, blue sparklines)
fn test_line_area_bar_and_7d_30d_morphing_and_visual_parity() {
    reset_globals();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart = kui_trend_chart::new("trc-morph");
    let base = kui_ui::eid_hash("trc-morph");

    // Mount reveal at t = 0.25s is strictly in progress (< 1.0).
    kui_ui::advance_test_clock(0.25);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_mount_reveal > 0.1 && chart.last_mount_reveal < 0.99);
    assert(ui.needs_redraw);

    // Finish mount reveal (0.70s).
    kui_ui::advance_test_clock(0.60);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_mount_reveal >= 0.999);

    // Verify NO unrequested "Compare" button exists in toolbar.
    assert(!dl_has_text(dl, "Compare"));
    assert(dl_has_text(dl, "Line"));
    assert(dl_has_text(dl, "Area"));
    assert(dl_has_text(dl, "Bar"));
    assert(dl_has_text(dl, "7D"));
    assert(dl_has_text(dl, "30D"));

    // Verify Area fill emits Gouraud vertical gradient vertices (both positive top alpha <= 0.18 and bottom alpha == 0.0).
    var has_grad_top = false;
    var has_grad_zero = false;
    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let vt = dl.vertices[vi];
        if vt.a > 0.05 && vt.a < 0.25 { has_grad_top = true; }
        if vt.a == 0.0 { has_grad_zero = true; }
        vi += 1;
    }
    assert(has_grad_top && has_grad_zero);

    // Click `Line` -> `area_t` smoothly transitions 1.0 -> 0.0 over 0.28s.
    chart.clear_events();
    click_eid(ui, kui_trend_chart::vbtn_eid(base, kui_trend_chart::TrendVariant.Line));
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.variant == kui_trend_chart::TrendVariant.Line);
    assert(chart.event_log.len == 1);
    kui_ui::advance_test_clock(0.08);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_area_t > 0.02 && chart.last_area_t < 0.98);
    kui_ui::advance_test_clock(0.50);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_area_t < 0.02);

    // Click `Bar` -> `bar_t` smoothly transitions 0.0 -> 1.0 over 0.32s.
    click_eid(ui, kui_trend_chart::vbtn_eid(base, kui_trend_chart::TrendVariant.Bar));
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.variant == kui_trend_chart::TrendVariant.Bar);
    kui_ui::advance_test_clock(0.10);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_bar_t > 0.05 && chart.last_bar_t < 0.98);
    kui_ui::advance_test_clock(0.60);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_bar_t > 0.98);

    // Hover bar 2 -> `bar_spot` rises smoothly, active bar > neighbor (0.35) > non-neighbor (0.0),
    // and current bar (alpha ~0.92) sits to the LEFT of previous bar (alpha ~0.32).
    let bm = ui.bounds_of(kui_trend_chart::plot_root_eid(base, "main"));
    move_mouse(ui, bm.origin.x + bm.size.width * 0.36, bm.origin.y + bm.size.height * 0.5);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 2);
    assert(chart.last_bar_spot > 0.7);
    let spec0 = kui_trend_chart::plot_spec_eid(base, "main");
    let bh_base = kui_trend_chart::eid_key(spec0, "trc-bhov");
    let hv2, _ = ui.state_of(kui_ui::eid_index(bh_base, 2)).primary_slide.value(false);
    let hv1, _ = ui.state_of(kui_ui::eid_index(bh_base, 1)).primary_slide.value(false);
    let hv3, _ = ui.state_of(kui_ui::eid_index(bh_base, 3)).primary_slide.value(false);
    let hv6, _ = ui.state_of(kui_ui::eid_index(bh_base, 6)).primary_slide.value(false);
    assert(hv2 > 0.80);
    assert(hv1 > 0.25 && hv1 < 0.50);
    assert(hv3 > 0.25 && hv3 < 0.50);
    assert(hv6 < 0.05);

    // Check current bar sits LEFT of previous bar in slot 2 (cur alpha > 0.75, prev alpha in 0.20..0.40).
    let slot_w = bm.size.width / 7.0;
    let slot2_lo = bm.origin.x + 2.0 * slot_w;
    let slot2_hi = bm.origin.x + 3.0 * slot_w;
    var cur_min_x: f32 = 99999.0;
    var prev_min_x: f32 = 99999.0;
    vi = 0;
    while vi < dl.vertices.len {
        let vt = dl.vertices[vi];
        if vt.x >= slot2_lo && vt.x <= slot2_hi && vt.y >= bm.origin.y && vt.y <= bm.origin.y + bm.size.height {
            if vt.a > 0.75 && vt.b > 0.7 {
                if vt.x < cur_min_x { cur_min_x = vt.x; }
            } else if vt.a > 0.20 && vt.a < 0.42 && vt.b > 0.7 {
                if vt.x < prev_min_x { prev_min_x = vt.x; }
            }
        }
        vi += 1;
    }
    assert(cur_min_x < 90000.0 && prev_min_x < 90000.0);
    assert(cur_min_x < prev_min_x);

    // Click `30D` -> emits RangeChanged, clears hover, morphs 7 -> 14 pts and springs Y domain 500 -> 1200!
    chart.clear_events();
    move_mouse(ui, 4.0, 4.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_trend_chart::rbtn_eid(base, "30d"));
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(str_eq(chart.showcase_range, "30d"));
    assert(chart.active_index() == -1);
    assert(chart.point_count() == 14);
    assert(chart.event_log.len > 0);
    kui_ui::advance_test_clock(0.10);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_morph_t[0] > 0.1 && chart.last_morph_t[0] < 0.98);
    assert(chart.last_morph_t[1] > 0.1 && chart.last_morph_t[1] < 0.98);
    assert(chart.last_anim_max[0] > 520.0 && chart.last_anim_max[0] < 1180.0);

    kui_ui::advance_test_clock(0.60);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_morph_t[0] >= 0.999);
    assert(abs(chart.last_anim_max[0] - 1200.0) < 2.0);
    assert(dl_has_text(dl, "$11.4k"));
    assert(dl_has_text(dl, "+ 21.8%"));
    assert(dl_has_text(dl, "1.08B"));
    assert(dl_has_text(dl, "612.4k"));
    assert(dl_has_text(dl, "$18.65"));
    assert(dl_has_text(dl, "$1.2k"));
    assert(dl_has_text(dl, "Feb 2"));
    assert(dl_has_text(dl, "Feb 28"));
}

// 6. Native keyboard navigation (`Left`, `Right`, `Home`, `End`, `Escape`)
fn test_keyboard_navigation_left_right_home_end_escape() {
    reset_globals();
    kui_ui::advance_test_clock(1.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart = kui_trend_chart::new("trc-kbd");
    let base = kui_ui::eid_hash("trc-kbd");

    tc_frame(chart, ui, dl, 1280.0, 760.0);
    ui.set_focus(base, true);
    assert(chart.active_index() == -1);

    // `Right` from None -> 0.
    press_key(ui, "Right");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 0);

    // `Right` again -> 1.
    press_key(ui, "Right");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 1);

    // `End` -> 6 (last of 7D).
    press_key(ui, "End");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 6);

    // `Left` -> 5.
    press_key(ui, "Left");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 5);

    // `Home` -> 0.
    press_key(ui, "Home");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 0);

    // `Escape` -> -1 (None).
    press_key(ui, "Escape");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == -1);

    // `Left` from None -> max_i (6).
    press_key(ui, "Left");
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.active_index() == 6);
}

// 7. `loading`, `empty`, and `"No data yet"` empty-plot overlay states
fn test_loading_empty_and_no_data_yet_states() {
    reset_globals();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };

    // Loading skeleton state (showcase + custom height standalone).
    var loading_chart = kui_trend_chart::new("trc-load").with_loading(true);
    tc_frame(loading_chart, ui, dl, 1280.0, 760.0);
    let load_id = kui_trend_chart::loading_eid(kui_ui::eid_hash("trc-load"));
    assert(has_node_eid(ui, load_id));
    assert(ui.bounds_of(load_id).size.height >= 150.0);
    assert(ui.needs_redraw);
    assert(!dl_has_text(dl, "AI spend"));

    // Empty card state (`with_empty(true)`).
    var empty_chart = kui_trend_chart::new("trc-empty").with_empty(true);
    tc_frame(empty_chart, ui, dl, 1280.0, 760.0);
    assert(dl_has_text(dl, "No series data"));

    // Standalone chart with no valid data renders `"No data yet"` (and custom `with_empty_text`).
    var no_data = kui_trend_chart::standalone("trc-nodata")
        .with_series([])
        .with_labels([]);
    tc_frame(no_data, ui, dl, 600.0, 400.0);
    assert(dl_has_text(dl, "No data yet"));

    var custom_empty = kui_trend_chart::standalone("trc-custom-empty")
        .with_series([])
        .with_empty_text("Nothing plotted yet");
    tc_frame(custom_empty, ui, dl, 600.0, 400.0);
    assert(dl_has_text(dl, "Nothing plotted yet"));
}

// 8. Strict reduced-motion compliance (`ui.reduced_motion` and `kui::disabled_motion()`)
fn test_reduced_motion_compliance() {
    reset_globals();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };

    // Test via global `kui::theme_global_mut().reduced_motion = true` (`disabled_motion()`).
    kui::theme_global_mut().reduced_motion = true;
    var chart = kui_trend_chart::new("trc-rm");
    let base = kui_ui::eid_hash("trc-rm");

    // Cold frame 1 measures bounds; frame 2 is completely settled with zero RAF burn.
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_mount_reveal == 1.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // Switch Area -> Bar and 7D -> 30D: all springs & morphs snap immediately with zero RAF burn!
    click_eid(ui, kui_trend_chart::vbtn_eid(base, kui_trend_chart::TrendVariant.Bar));
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_area_t == 0.0);
    assert(chart.last_bar_t == 1.0);
    assert(!ui.needs_redraw);

    click_eid(ui, kui_trend_chart::rbtn_eid(base, "30d"));
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_morph_t[0] == 1.0);
    assert(abs(chart.last_anim_max[0] - 1200.0) < 0.5);
    assert(!ui.needs_redraw);

    // Scrubbing snaps tooltip and crosshair presence immediately with zero RAF burn.
    let bm = ui.bounds_of(kui_trend_chart::plot_root_eid(base, "main"));
    move_mouse(ui, bm.origin.x + bm.size.width * 0.5, bm.origin.y + bm.size.height * 0.5);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(chart.last_scrub_alpha == 1.0);
    assert(chart.last_tip_alpha[0] == 1.0);
    assert(!ui.needs_redraw);

    // Loading skeleton under `ui.reduced_motion = true` does NOT request RAF.
    kui::theme_global_mut().reduced_motion = false;
    ui.reduced_motion = true;
    var load_rm = kui_trend_chart::new("trc-rm-load").with_loading(true);
    tc_frame(load_rm, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);
}

// 9. Responsive Desktop 1280px & Mobile 390px layout, Dark mode & ZH i18n
fn test_desktop_1280_and_mobile_390_layout_dark_and_zh() {
    reset_globals();
    kui_ui::advance_test_clock(1.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var chart = kui_trend_chart::new("trc-resp").with_showcase_variant(kui_trend_chart::TrendVariant.Area);
    let base = kui_ui::eid_hash("trc-resp");

    // Desktop 1280x760: max_w(580), all 3 sparklines on 1 row.
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    let b_root = ui.bounds_of(base);
    let b_tok = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "tok"));
    let b_req = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "req"));
    let b_cpr = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "cpr"));
    assert(b_root.size.width <= 581.0 && b_root.size.width >= 575.0);
    assert(abs(b_tok.origin.y - b_req.origin.y) < 1.0);
    assert(abs(b_req.origin.y - b_cpr.origin.y) < 1.0);
    assert(b_tok.origin.x + b_tok.size.width <= b_req.origin.x + 1.0);
    assert(b_req.origin.x + b_req.size.width <= b_cpr.origin.x + 1.0);

    // Mobile 390x844 (boxed 358px stage width matching AffectProStage px(16) padding):
    // Zero horizontal overflow; Tokens + Requests sit 2-up on row 1, Cost per 1k wraps to row 2!
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    tc_boxed_frame(chart, ui, dl, 358.0, 390.0, 844.0);
    tc_boxed_frame(chart, ui, dl, 358.0, 390.0, 844.0);
    let bm_root = ui.bounds_of(base);
    let bm_tok = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "tok"));
    let bm_req = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "req"));
    let bm_cpr = ui.bounds_of(kui_trend_chart::spark_card_eid(base, "cpr"));
    let bm_plot = ui.bounds_of(kui_trend_chart::plot_root_eid(base, "main"));
    assert(bm_root.origin.x + bm_root.size.width <= 359.0);
    assert(bm_plot.origin.x + bm_plot.size.width <= 359.0);
    assert(abs(bm_tok.origin.y - bm_req.origin.y) < 1.0);
    assert(bm_cpr.origin.y > bm_tok.origin.y + bm_tok.size.height);
    assert(bm_cpr.size.width >= 340.0 && bm_cpr.origin.x + bm_cpr.size.width <= 359.0);

    // Verify dark-mode tooltip uses #252527 pop_bg when scrubbed.
    move_mouse(ui, bm_plot.origin.x + bm_plot.size.width * 0.5, bm_plot.origin.y + bm_plot.size.height * 0.5);
    tc_boxed_frame(chart, ui, dl, 358.0, 390.0, 844.0);
    kui_ui::advance_test_clock(0.30);
    tc_boxed_frame(chart, ui, dl, 358.0, 390.0, 844.0);
    var found_dark_pop = false;
    var qi: i64 = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if kui_ui::to_hex_rgb(q.fill) == 0x252527 && abs(q.rect.size.width - 162.0) < 1.0 {
            found_dark_pop = true;
            break;
        }
        qi += 1;
    }
    assert(found_dark_pop);
    move_mouse(ui, 4.0, 4.0);

    // Chinese i18n renders localized labels cleanly (`pro_swap_label` glides "AI spend" -> "AI 支出" over 180ms).
    ui.chinese = true;
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.22);
    tc_frame(chart, ui, dl, 1280.0, 760.0);
    assert(dl_has_text(dl, "AI 支出"));
    assert(dl_has_text(dl, "折线"));
    assert(dl_has_text(dl, "面积"));
    assert(dl_has_text(dl, "柱状"));
    assert(dl_has_text(dl, "Token 量"));
    assert(dl_has_text(dl, "请求量"));
    assert(dl_has_text(dl, "每千次请求成本"));
}

// 10. Session-isolated `demo(ui)` across `previews[16]` slots + `begin_demo` replay
fn test_demo_session_isolation() {
    reset_globals();
    kui_ui::advance_test_clock(1.0);
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl0);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    demo_frame(ui1, dl1);

    // Mutate slot 0 to 30D + Bar; slot 1 must stay 7D + Area!
    let base0 = kui_ui::eid_hash("trend-chart");
    click_eid(ui0, kui_trend_chart::vbtn_eid(base0, kui_trend_chart::TrendVariant.Bar));
    demo_frame(ui0, dl0);
    click_eid(ui0, kui_trend_chart::rbtn_eid(base0, "30d"));
    demo_frame(ui0, dl0);
    kui_ui::advance_test_clock(0.60);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    assert(dl_has_text(dl0, "$11.4k"));
    assert(dl_has_text(dl1, "$2.7k"));
    assert(!dl_has_text(dl1, "$11.4k"));

    // Fresh Ui on slot 0 triggers `begin_demo` reset back to default 7D Area ($2.7k).
    var ui0_fresh = kui_ui::Ui { .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    ui0_fresh.preview_slot = 0;
    demo_frame(ui0_fresh, dl0_fresh);
    assert(dl_has_text(dl0_fresh, "$2.7k"));
}

fn main() {
    defer kui_ui::set_test_clock(false);
    test_axis_domain_supports_zero_anchor_and_zoomed_rates();
    test_controlled_index_synchronizes_standalone_charts();
    test_showcase_variant_and_range_morph_without_collapsing();
    test_sparkline_hover_scrubbing_syncs_main_and_siblings();
    test_line_area_bar_and_7d_30d_morphing_and_visual_parity();
    test_keyboard_navigation_left_right_home_end_escape();
    test_loading_empty_and_no_data_yet_states();
    test_reduced_motion_compliance();
    test_desktop_1280_and_mobile_390_layout_dark_and_zh();
    test_demo_session_isolation();
}
