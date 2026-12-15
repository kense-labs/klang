import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.analytics;

fn analytics_frame(
    s: kui_analytics::AnalyticsScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// Port of Rust unit test `stat_good_direction_evaluates_refund_and_revenue_deltas` (analytics.rs:2593-2617)
fn test_stat_good_direction_evaluates_refund_and_revenue_deltas() {
    let rev_bars: f32[2] = [0.5, 1.0];
    let ref_bars: f32[2] = [0.8, 0.4];
    let revenue = kui_analytics::make_stat(
        "Gross revenue",
        "$96,412",
        "12.5%",
        rev_bars,
        kui_analytics::AnalyticsGoodDir.Up,
        true,
    );
    let refund = kui_analytics::make_stat(
        "Refund rate",
        "1.8%",
        "0.3%",
        ref_bars,
        kui_analytics::AnalyticsGoodDir.Down,
        false,
    );
    var refund_spike = refund;
    refund_spike.up = true;
    var revenue_drop = revenue;
    revenue_drop.up = false;

    assert(revenue.is_good());
    assert(refund.is_good());
    assert(!refund_spike.is_good());
    assert(!revenue_drop.is_good());
}

// Port of Rust unit test `period_and_filter_scaling_formats_currency_cleanly` (analytics.rs:2620-2629)
// plus nonlinear power scaling, metric magnitude parsing, 7-date x-axes, and tooltip formatting.
fn test_period_and_filter_scaling_formats_currency_cleanly() {
    assert(kui_analytics::format_dollars(96412.0) == "$96,412");
    assert(kui_analytics::format_dollars(-4180.0) == "−$4,180");
    assert(kui_analytics::format_dollars(0.0) == "$0");
    assert(kui_analytics::format_int(2847) == "2,847");
    assert(kui_analytics::format_int(1234567) == "1,234,567");

    let scaled = 96412.0
        * kui_analytics::scale_factor(kui_analytics::AnalyticsPeriod.Last30Days)
        * kui_analytics::channel_filter_scale("Online store")
        * kui_analytics::product_filter_scale("Annual plan");
    assert(scaled > 70000.0 && scaled < 85000.0);
    assert(kui_analytics::format_dollars(scaled) == "$76,821");

    // Chinese channel/product filter labels map identically to English
    assert(abs(kui_analytics::channel_filter_scale("在线商店") - 0.48) < 0.0001);
    assert(abs(kui_analytics::channel_filter_scale("应用市场") - 0.29) < 0.0001);
    assert(abs(kui_analytics::channel_filter_scale("企业批发") - 0.14) < 0.0001);
    assert(abs(kui_analytics::channel_filter_scale("订阅续费") - 0.09) < 0.0001);
    assert(abs(kui_analytics::product_filter_scale("年度订阅") - 0.40) < 0.0001);
    assert(abs(kui_analytics::product_filter_scale("团队席位") - 0.25) < 0.0001);

    // Period catalog & 7-tick x_labels
    let periods = kui_analytics::all();
    assert(periods.len == 4);
    assert(periods[0] == kui_analytics::AnalyticsPeriod.Last24Hours);
    assert(periods[1] == kui_analytics::AnalyticsPeriod.Last7Days);
    assert(periods[2] == kui_analytics::AnalyticsPeriod.Last30Days);
    assert(periods[3] == kui_analytics::AnalyticsPeriod.Last90Days);

    let x24 = kui_analytics::x_labels(kui_analytics::AnalyticsPeriod.Last24Hours);
    assert(x24[0] == "00:00" && x24[3] == "12:00" && x24[6] == "Now");
    let x7 = kui_analytics::x_labels(kui_analytics::AnalyticsPeriod.Last7Days);
    assert(x7[0] == "Mar 3" && x7[2] == "Mar 5" && x7[3] == "Mar 6" && x7[6] == "Mar 9");
    let x30 = kui_analytics::x_labels(kui_analytics::AnalyticsPeriod.Last30Days);
    assert(x30[0] == "Feb 8" && x30[3] == "Feb 23" && x30[6] == "Mar 9");
    let x90 = kui_analytics::x_labels(kui_analytics::AnalyticsPeriod.Last90Days);
    assert(x90[0] == "Dec 10" && x90[3] == "Jan 24" && x90[6] == "Mar 9");

    // parse_metric_magnitude strips currency, commas, and Unicode minus
    assert(abs(kui_analytics::parse_metric_magnitude("$104,210") - 104210.0) < 0.5);
    assert(abs(kui_analytics::parse_metric_magnitude("−$4,180") - 4180.0) < 0.5);
    assert(abs(kui_analytics::parse_metric_magnitude("3.24%") - 3.24) < 0.01);

    // Tooltip value formatting (2 decimals for k suffix, integer otherwise)
    assert(kui_analytics::format_tooltip_value(4.2, "$", "k") == "$4.20k");
    assert(kui_analytics::format_tooltip_value(1.82, "", "k") == "1.82k");
    assert(kui_analytics::format_tooltip_value(141.0, "$", "") == "$141");

    // Active customers scale with pow(s, 0.82) & sessions scale with pow(s, 0.85)
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_analytics::standalone("pow-check").with_period(kui_analytics::AnalyticsPeriod.Last30Days);
    analytics_frame(s, ui, dl, 1000.0, 760.0);
    // 2847 * 4.15^0.82 = 9136.6 -> "9,137" (linear would be 11,815!)
    let expected_cust = kui_analytics::format_int(floor(2847.0 * pow(4.15, 0.82) + 0.5) as u64);
    assert(kui_ui::drawlist_has_text(dl, expected_cust));
    // 16.4 * 4.15^0.85 = 54.9k (linear would be 68.1k!)
    let expected_sess = kui_analytics::format_k_one_dec((16.4 * pow(4.15, 0.85)) as f32, "");
    assert(kui_ui::drawlist_has_text(dl, expected_sess));
}

fn test_interactive_chart_hover_scrub_and_keyboard_stepping() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_analytics::new("analytics");
    let base = kui_ui::eid_hash(s.id_str);
    let plot_ch = kui_analytics::key(base, "plot-channels");
    let plot_sess = kui_analytics::key(base, "plot-sessions");
    let plot_aov = kui_analytics::key(base, "plot-aov");

    // Two frames so container & plot bounds settle to exact measured widths
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    analytics_frame(s, ui, dl, 1280.0, 960.0);

    let ch_b = ui.bounds_of(plot_ch);
    let sess_b = ui.bounds_of(plot_sess);
    let aov_b = ui.bounds_of(plot_aov);
    assert(ch_b.size.width > 300.0 && abs(ch_b.size.height - 172.0) < 1.0);
    assert(sess_b.size.width > 120.0 && abs(sess_b.size.height - 108.0) < 1.0);
    assert(aov_b.size.width > 120.0 && abs(aov_b.size.height - 108.0) < 1.0);

    // 1. Hover day 4 (Mar 7) on Revenue by channel -> shows floating multi-series tooltip
    let x_day4 = ch_b.origin.x + ch_b.size.width * (4.0 / 6.0);
    let y_ch = ch_b.origin.y + ch_b.size.height * 0.5;
    move_mouse(ui, x_day4, y_ch);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_channel_day == 4);
    assert(kui_ui::drawlist_has_text(dl, "Mar 7"));
    assert(kui_ui::drawlist_has_text(dl, "$5.40k"));
    assert(kui_ui::drawlist_has_text(dl, "$4.00k"));
    assert(kui_ui::drawlist_has_text(dl, "$2.40k"));
    assert(kui_ui::drawlist_has_text(dl, "$1.60k"));

    // Filter to "Online store" -> dimmed series are omitted from tooltip!
    s.toggle_channel_filter("Online store");
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "$5.40k"));
    assert(!kui_ui::drawlist_has_text(dl, "$4.00k"));
    s.clear_filters();

    // Moving cursor away from channel chart clears hover tooltip
    move_mouse(ui, 10.0, 10.0);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_channel_day == -1);
    assert(!kui_ui::drawlist_has_text(dl, "Mar 7"));

    // 2. Click on channel chart day 2 (Mar 5) focuses it, then Left/Right/Escape keyboard scrub
    let x_day2 = ch_b.origin.x + ch_b.size.width * (2.0 / 6.0);
    click_at(ui, x_day2, y_ch);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(ui.is_focused(plot_ch) && s.hover_channel_day == 2);
    assert(kui_ui::drawlist_has_text(dl, "Mar 5"));
    assert(kui_ui::drawlist_has_text(dl, "$3.90k"));

    kui_ui::press_key(ui, "Right");
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_channel_day == 3);
    assert(kui_ui::drawlist_has_text(dl, "$4.60k"));

    kui_ui::press_key(ui, "Left");
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_channel_day == 2);

    kui_ui::press_key(ui, "Escape");
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_channel_day == -1);

    // 3. Hover & keyboard scrub on Sessions over time (day 1 = Mar 4: 2.14k / 1.72k)
    let x_sess1 = sess_b.origin.x + sess_b.size.width * (1.0 / 6.0);
    let y_sess = sess_b.origin.y + sess_b.size.height * 0.5;
    move_mouse(ui, x_sess1, y_sess);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_sessions_day == 1);
    assert(kui_ui::drawlist_has_text(dl, "Mar 4"));
    assert(kui_ui::drawlist_has_text(dl, "2.14k"));
    assert(kui_ui::drawlist_has_text(dl, "1.72k"));

    // 4. Hover & keyboard scrub on Average order value (day 6 = Mar 9: $141 / $124)
    let x_aov6 = aov_b.origin.x + aov_b.size.width * 0.99;
    let y_aov = aov_b.origin.y + aov_b.size.height * 0.5;
    click_at(ui, x_aov6, y_aov);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(ui.is_focused(plot_aov) && s.hover_aov_day == 6);
    assert(kui_ui::drawlist_has_text(dl, "$124"));

    kui_ui::press_key(ui, "Left");
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.hover_aov_day == 5);
    assert(kui_ui::drawlist_has_text(dl, "Mar 8"));
    assert(kui_ui::drawlist_has_text(dl, "$137"));
    assert(kui_ui::drawlist_has_text(dl, "$120"));
}

fn test_period_dropdown_scrim_shortcuts_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_analytics::new("analytics");
    let base = kui_ui::eid_hash(s.id_str);
    let per_btn = kui_analytics::key(base, "period-btn");
    let per_menu = kui_analytics::key(base, "period-menu");
    let opt_base = kui_analytics::key(base, "period-opt");

    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last7Days);
    assert(!s.period_menu_open);

    // Click trigger -> opens period menu below button
    assert(kui_ui::click_eid(ui, per_btn));
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.period_menu_open);
    assert(kui_ui::drawlist_has_text(dl, "Last 24 hours"));
    assert(kui_ui::drawlist_has_text(dl, "Last 30 days"));
    assert(kui_ui::drawlist_has_text(dl, "Last 90 days"));
    let trig_b = ui.bounds_of(per_btn);
    let menu_b = ui.bounds_of(per_menu);
    assert(menu_b.size.width >= 170.0 && menu_b.origin.y >= trig_b.origin.y + trig_b.size.height);

    // Click outside scrim closes menu without changing period
    click_at(ui, 400.0, 500.0);
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.period_menu_open);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last7Days);

    // Reopen and pick "Last 30 days" (index 2)
    s.clear_events();
    assert(kui_ui::click_eid(ui, per_btn));
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(opt_base, 2)));
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.period_menu_open);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last30Days);
    assert(s.events.len == 1);
    var got_30d = false;
    match s.events[0] {
        PeriodChanged pc => { got_30d = pc.period == kui_analytics::AnalyticsPeriod.Last30Days; },
        _ => {},
    }
    assert(got_30d);
    assert(kui_ui::drawlist_has_text(dl, "Feb 8"));

    // Keyboard shortcuts 1 / 2 / 3 / 4 switch periods directly
    s.clear_events();
    kui_ui::press_key(ui, "1");
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last24Hours);
    assert(kui_ui::drawlist_has_text(dl, "00:00"));

    kui_ui::press_key(ui, "4");
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last90Days);
    assert(kui_ui::drawlist_has_text(dl, "Dec 10"));

    kui_ui::press_key(ui, "2");
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.period() == kui_analytics::AnalyticsPeriod.Last7Days);

    // Activate filters + stat + menu + toast, then press Escape -> clears everything!
    s.toggle_channel_filter("Online store");
    s.toggle_product_filter("Annual plan");
    s.selected_stat = 0;
    s.period_menu_open = true;
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.channel_filter() == "Online store" && s.product_filter() == "Annual plan");

    kui_ui::press_key(ui, "Escape");
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.period_menu_open);
    assert(s.channel_filter().len == 0);
    assert(s.product_filter().len == 0);
    assert(s.selected_stat == -1);
    assert(s.shell.active_nav == 1);
}

fn test_filters_sidebar_toggle_stat_selection_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);
    ui.reduced_motion = true;

    var s = kui_analytics::new("analytics");
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = kui_analytics::key(base, "shell");

    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "$96,412"));
    assert(kui_ui::drawlist_has_text(dl, "Channels"));
    assert(kui_ui::drawlist_has_text(dl, "New in Acme"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Click sidebar channel "Online store" (nav index 5) -> applies channel filter
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 105)));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.channel_filter() == "Online store");
    assert(s.shell.active_nav == 5);
    assert(kui_ui::drawlist_has_text(dl, "$46,278"));

    // Clicking the ALREADY ACTIVE channel "Online store" again clears the filter back to Revenue!
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 105)));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.channel_filter().len == 0);
    assert(s.shell.active_nav == 1);
    assert(kui_ui::drawlist_has_text(dl, "$96,412"));

    // Click channel legend chip "Marketplace", then clear via header pill
    let mkt_chip = kui_ui::eid_child(kui_analytics::key(base, "ch-leg"), "marketplace");
    assert(kui_ui::click_eid(ui, mkt_chip));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.channel_filter() == "Marketplace");
    assert(kui_ui::click_eid(ui, kui_analytics::key(base, "clear-channel-pill")));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.channel_filter().len == 0);

    // Click Top Product row 0 ("Annual plan") -> sets product filter, click again clears
    let prod0 = kui_ui::eid_index(kui_analytics::key(base, "product"), 0);
    assert(kui_ui::click_eid(ui, prod0));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.product_filter() == "Annual plan");
    assert(kui_ui::click_eid(ui, kui_analytics::key(base, "clear-product-pill")));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.product_filter().len == 0);

    // Click KPI stat card 3 ("Refund rate") -> toggles selected_stat and emits SelectStat
    s.clear_events();
    let stat3 = kui_ui::eid_index(kui_analytics::key(base, "stat"), 3);
    assert(kui_ui::click_eid(ui, stat3));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.selected_stat == 3);
    var got_sel = false;
    for ev in s.events {
        match ev {
            SelectStat ss => { if ss.has_stat && ss.index == 3 { got_sel = true; } },
            _ => {},
        }
    }
    assert(got_sel);

    // Click Export -> emits Export and shows bottom-right timed toast "Exported revenue-7d.csv"
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_analytics::key(base, "export-btn")));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "Exported revenue-7d.csv"));
    var got_export = false;
    for ev in s.events {
        match ev { Export => { got_export = true; }, _ => {} }
    }
    assert(got_export);

    // Hovering toast pauses auto-dismiss past 2.60s!
    let toast_eid = kui_analytics::key(base, "toast");
    assert(kui_ui::hover_eid(ui, toast_eid));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    kui_ui::advance_test_clock(3.0);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "Exported revenue-7d.csv"));

    // Unhover and advance past 2.60s -> toast auto-dismisses cleanly
    move_mouse(ui, 10.0, 10.0);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    kui_ui::advance_test_clock(2.70);
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(!kui_ui::drawlist_has_text(dl, "Exported revenue-7d.csv"));

    // Click Save as report -> updates button label to "Saved report", emits SaveReport & toasts
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_analytics::key(base, "save-report-btn")));
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.saved_report);
    assert(kui_ui::drawlist_has_text(dl, "Saved report"));
    assert(kui_ui::drawlist_has_text(dl, "Saved to workspace reports"));
    var got_save = false;
    for ev in s.events {
        match ev { SaveReport => { got_save = true; }, _ => {} }
    }
    assert(got_save);
}

fn test_loading_empty_custom_builders_responsive_and_sessions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // 1. Loading skeleton animates when motion enabled, freezes under reduced_motion
    var s = kui_analytics::new("analytics").with_loading(true);
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = kui_analytics::key(base, "shell");

    ui.reduced_motion = false;
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Gross revenue"));
    assert(!kui_ui::drawlist_has_text(dl, "$96,412"));

    ui.reduced_motion = true;
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // 2. Empty state shows "No revenue yet" + clicking "Connect store" clears empty & emits ConnectStore
    s.set_loading(false);
    s.set_empty(true);
    s.clear_events();
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No revenue yet"));
    assert(kui_ui::drawlist_has_text(dl, "Connect store"));
    assert(kui_ui::click_eid(ui, kui_analytics::key(base, "connect-store-btn")));
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.empty);
    assert(kui_ui::drawlist_has_text(dl, "$96,412"));
    var got_connect = false;
    for ev in s.events {
        match ev { ConnectStore => { got_connect = true; }, _ => {} }
    }
    assert(got_connect);

    // 3. Settled idle dashboard frame under reduced_motion never schedules infinite redraws
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    analytics_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // 4. Mobile 390x760 breakpoint: mobile drawer button visible, header clears left 48px,
    //    2x2 KPI cards, stacked charts have non-zero heights and zero horizontal overflow!
    analytics_frame(s, ui, dl, 390.0, 760.0);
    analytics_frame(s, ui, dl, 390.0, 760.0);
    let mob_btn = ui.bounds_of(kui_ui::eid_child(shell_base, "mobile-open"));
    assert(mob_btn.size.width > 20.0);
    let stat0_b = ui.bounds_of(kui_ui::eid_index(kui_analytics::key(base, "stat"), 0));
    let stat2_b = ui.bounds_of(kui_ui::eid_index(kui_analytics::key(base, "stat"), 2));
    assert(stat0_b.size.height > 70.0 && stat2_b.origin.y > stat0_b.origin.y + 50.0);
    let plot_ch_mob = ui.bounds_of(kui_analytics::key(base, "plot-channels"));
    assert(plot_ch_mob.size.width > 180.0 && plot_ch_mob.origin.x + plot_ch_mob.size.width <= 390.5);
    assert(abs(plot_ch_mob.size.height - 172.0) < 1.0);

    // 5. Custom workspace, user, stats, breakdown, products, channels & standalone mode
    let c_bars: f32[3] = [0.2, 0.6, 1.0];
    let c_stats: kui_analytics::AnalyticsStat[1] = [
        kui_analytics::make_stat("Custom MRR", "$12,345", "9.9%", c_bars, kui_analytics::AnalyticsGoodDir.Up, true),
    ];
    let c_spark: f32[3] = [0.1, 0.5, 0.9];
    let c_bd: kui_analytics::AnalyticsBreakdownRow[1] = [
        kui_analytics::make_breakdown_row("Enterprise", "$12,345", c_spark, kui_analytics::AnalyticsSparkTone.Up),
    ];
    let c_prod: kui_analytics::AnalyticsProduct[1] = [
        kui_analytics::make_product("Pro Plan", "$12,345", 100.0),
    ];
    let c_ch_vals: f32[7] = [1.0, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5];
    let c_ch: kui_analytics::AnalyticsChannelSeries[1] = [
        kui_analytics::make_channel_series("direct", "Direct", c_ch_vals),
    ];
    var custom = kui_analytics::new("custom-analytics")
        .with_workspace("Northwind")
        .with_user("Dana Park", "dana@northwind.io")
        .with_stats(c_stats)
        .with_breakdown(c_bd)
        .with_products(c_prod)
        .with_channels(c_ch);
    analytics_frame(custom, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Dana Park"));
    assert(kui_ui::drawlist_has_text(dl, "Custom MRR"));
    assert(kui_ui::drawlist_has_text(dl, "Enterprise"));
    assert(kui_ui::drawlist_has_text(dl, "Pro Plan"));
    assert(kui_ui::drawlist_has_text(dl, "Direct"));

    var solo = kui_analytics::standalone("solo-analytics").with_standalone(true);
    analytics_frame(solo, ui, dl, 900.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Gross revenue"));
    assert(!kui_ui::drawlist_has_text(dl, "New in Acme"));

    // 6. Dark mode + Chinese localization parity
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    analytics_frame(s, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "数据分析"));
    assert(kui_ui::drawlist_has_text(dl, "总营收"));
    assert(kui_ui::drawlist_has_text(dl, "各渠道营收"));
    assert(kui_ui::drawlist_has_text(dl, "营收构成"));
    assert(kui_ui::drawlist_has_text(dl, "热门产品"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);
    ui.chinese = false;

    // 7. Session-isolated demo(ui) across independent preview slots
    var ui_a = kui_ui::Ui { reduced_motion: true, preview_slot: 2, .. };
    var ui_b = kui_ui::Ui { reduced_motion: true, preview_slot: 5, .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_a);
    kui::init(ui_b);

    ui_a.begin_frame(1280.0, 760.0);
    let root_a = kui_analytics::demo(ui_a);
    kui_ui::finish_frame(ui_a, dl_a, root_a.idx);
    ui_a.clear_events();
    assert(kui_ui::drawlist_has_text(dl_a, "$96,412"));

    // Mutate slot 2 to Last 90 days via keyboard '4'
    kui_ui::press_key(ui_a, "4");
    kui_ui::dispatch_events(ui_a);
    ui_a.begin_frame(1280.0, 760.0);
    let root_a2 = kui_analytics::demo(ui_a);
    kui_ui::finish_frame(ui_a, dl_a, root_a2.idx);
    ui_a.clear_events();
    assert(kui_ui::drawlist_has_text(dl_a, "Dec 10"));

    // Slot 5 remains completely isolated at Last 7 days!
    ui_b.begin_frame(1280.0, 760.0);
    let root_b = kui_analytics::demo(ui_b);
    kui_ui::finish_frame(ui_b, dl_b, root_b.idx);
    ui_b.clear_events();
    assert(kui_ui::drawlist_has_text(dl_b, "Mar 3"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Dec 10"));
}

fn test_breakpoints_motion_and_dynamic_breakdown() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);
    ui.reduced_motion = true;

    // 1. Verify exact 3-tier bd_card_w (340 / 286 / 258) and stack_main / stack_bottom / stats_cols_2
    var s = kui_analytics::standalone("bp-analytics");
    let base = kui_ui::eid_hash(s.id_str);
    let bd_eid = kui_analytics::key(base, "breakdown-card");
    let mc_eid = kui_analytics::key(base, "main-chart-card");
    let pr_eid = kui_analytics::key(base, "products-card");
    let se_eid = kui_analytics::key(base, "sessions-card");
    let ao_eid = kui_analytics::key(base, "aov-card");

    // Tier 1: main_w >= 840 -> bd_card_w == 340, side-by-side main & 3-col bottom
    analytics_frame(s, ui, dl, 920.0, 960.0);
    analytics_frame(s, ui, dl, 920.0, 960.0);
    assert(abs(ui.bounds_of(bd_eid).size.width - 340.0) < 1.0);
    assert(ui.bounds_of(bd_eid).origin.x > ui.bounds_of(mc_eid).origin.x + 100.0);
    assert(abs(ui.bounds_of(se_eid).origin.y - ui.bounds_of(pr_eid).origin.y) < 1.0);

    // Tier 2: 640 <= main_w < 840 -> bd_card_w == 286
    analytics_frame(s, ui, dl, 720.0, 960.0);
    analytics_frame(s, ui, dl, 720.0, 960.0);
    assert(abs(ui.bounds_of(bd_eid).size.width - 286.0) < 1.0);
    assert(ui.bounds_of(bd_eid).origin.x > ui.bounds_of(mc_eid).origin.x + 100.0);

    // Tier 3: 600 <= main_w < 640 -> bd_card_w == 258
    analytics_frame(s, ui, dl, 620.0, 960.0);
    analytics_frame(s, ui, dl, 620.0, 960.0);
    assert(abs(ui.bounds_of(bd_eid).size.width - 258.0) < 1.0);

    // 580 <= main_w < 600 -> stack_main == true (breakdown stacks under main chart), stack_bottom == false (3-col bottom)
    analytics_frame(s, ui, dl, 590.0, 1400.0);
    analytics_frame(s, ui, dl, 590.0, 1400.0);
    assert(ui.bounds_of(bd_eid).origin.y > ui.bounds_of(mc_eid).origin.y + 150.0);
    assert(ui.bounds_of(bd_eid).size.width > 500.0);
    assert(abs(ui.bounds_of(se_eid).origin.y - ui.bounds_of(pr_eid).origin.y) < 1.0);

    // main_w < 540 -> stack_main, stack_bottom, stats_cols_2 all true; stacked cards keep full heights (never collapse!)
    analytics_frame(s, ui, dl, 420.0, 2200.0);
    analytics_frame(s, ui, dl, 420.0, 2200.0);
    assert(ui.bounds_of(mc_eid).size.height > 200.0);
    assert(ui.bounds_of(bd_eid).size.height > 200.0);
    assert(ui.bounds_of(pr_eid).size.height > 150.0);
    assert(ui.bounds_of(se_eid).size.height > 180.0);
    assert(ui.bounds_of(ao_eid).size.height > 180.0);
    assert(ui.bounds_of(se_eid).origin.y > ui.bounds_of(pr_eid).origin.y + 120.0);
    assert(ui.bounds_of(ao_eid).origin.y > ui.bounds_of(se_eid).origin.y + 150.0);

    // 2. Motion enabled: period menu pro_phase enter/leave, KPI pro_spring_f32, view transition
    ui.reduced_motion = false;
    var sm = kui_analytics::standalone("motion-analytics");
    let mbase = kui_ui::eid_hash(sm.id_str);
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    analytics_frame(sm, ui, dl, 1000.0, 900.0);

    // Open period menu -> enters over 0.18s and requests animation frames
    assert(kui_ui::click_eid(ui, kui_analytics::key(mbase, "period-btn")));
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(sm.period_menu_open && ui.needs_redraw);
    kui_ui::advance_test_clock(0.25);
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Last 90 days"));

    // Close via Escape -> still visible briefly during 0.12s exit fade, gone after 0.20s
    kui_ui::press_key(ui, "Escape");
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(!sm.period_menu_open);
    kui_ui::advance_test_clock(0.04);
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Last 90 days"));
    kui_ui::advance_test_clock(0.20);
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(!kui_ui::drawlist_has_text(dl, "Last 90 days"));

    // Selecting stat 0 triggers pro_spring_f32 animation on KPI mini-bars & view transition
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_analytics::key(mbase, "stat"), 0)));
    analytics_frame(sm, ui, dl, 1000.0, 900.0);
    assert(sm.selected_stat == 0 && ui.needs_redraw);
}
