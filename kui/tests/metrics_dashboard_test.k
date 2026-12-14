// Reference data, period grouping, hover and chart controls in MetricsDashboardBlock.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.metrics_dashboard;

fn draw_metrics(st: kui_metrics_dashboard::MetricsDashboardBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, 1100.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_sales_ranges_weighted_totals_and_partial_data() {
    var st = kui_metrics_dashboard::new();
    assert(st.days.len == 180);
    let month = kui_metrics_dashboard::summarize_slice(st.days[150..180]);
    assert(month.revenue == 292444.0 && month.orders == 4438);
    assert(abs(month.aov-65.90) < 0.01 && abs(month.refund_rate-2.10) < 0.01);
    let quarter = kui_metrics_dashboard::summarize_slice(st.days[90..180]);
    assert(quarter.revenue == 828103.0 && quarter.orders == 12642);
    st.set_range(kui_metrics_dashboard::DashboardRange.Quarter);
    st.set_metric(kui_metrics_dashboard::DashboardMetric.Orders);
    let buckets = st.chart_buckets();
    assert(buckets.current.len == 30 && buckets.previous.len == 30);
    assert(buckets.dates[9] == "Oct 8" && buckets.current[9] == 368.0 && buckets.previous[9] == 354.0);
    st.set_range(kui_metrics_dashboard::DashboardRange.Week);
    st.set_metric(kui_metrics_dashboard::DashboardMetric.RefundRate);
    let week = st.chart_buckets();
    assert(week.current.len == 7 && week.dates[0] == "Nov 18" && week.dates[6] == "Nov 24");
    assert(kui_metrics_dashboard::nice_ceiling(week,st.metric,true) == 4.0);
    let days = kui_metrics_dashboard::default_sales_days();
    st.with_data(days[0..9]);
    let partial = st.chart_buckets();
    assert(partial.current.len == 7 && partial.previous.len == 2);
    st.with_default_metric(kui_metrics_dashboard::DashboardMetric.Conversion);
    assert(st.slots[3] == st.metric && st.chart_buckets().current[0] > 3.0);
}

fn test_sales_desktop_chart_quarter_scrubbing_and_mobile() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_metrics_dashboard::new();
    let base = kui_ui::eid_hash(st.id_str);
    let chart = kui_ui::eid_child(base,"chart");
    let products = kui_ui::eid_child(base,"products");
    let channels = kui_ui::eid_child(base,"channels");
    draw_metrics(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$292,444") && kui_ui::drawlist_has_text(dl,"4,438") && kui_ui::drawlist_has_text(dl,"$65.90"));
    assert(ui.bounds_of(chart).origin.y == 193.0 && ui.bounds_of(chart).size.width == 850.0);
    assert(ui.bounds_of(products).origin.y == 459.0 && ui.bounds_of(channels).origin.x == 452.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,21)));
    draw_metrics(st,ui,dl);
    assert(st.event == kui_metrics_dashboard::MetricsDashboardEvent.MetricChanged);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,31)));
    draw_metrics(st,ui,dl);
    assert(st.chart_kind == kui_metrics_dashboard::DashboardChartKind.Bars && st.event == kui_metrics_dashboard::MetricsDashboardEvent.ChartKindChanged);
    assert(kui_ui::click_id(ui,"metrics-dashboard:cmp-sw"));
    draw_metrics(st,ui,dl);
    assert(st.compare && st.event == kui_metrics_dashboard::MetricsDashboardEvent.CompareToggled);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,12)));
    draw_metrics(st,ui,dl);
    assert(st.event == kui_metrics_dashboard::MetricsDashboardEvent.RangeChanged && kui_ui::drawlist_has_text(dl,"12,642"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 326.0, y: 309.0, .. }, "");
    draw_metrics(st,ui,dl);
    assert(st.hover_bucket == 9 && kui_ui::drawlist_has_text(dl,"Oct 8") && kui_ui::drawlist_has_text(dl,"368") && kui_ui::drawlist_has_text(dl,"354"));
    assert(kui_ui::drawlist_has_text(dl,"2,781") && kui_ui::drawlist_has_text(dl,"5,815"));
    kui_ui::press_key(ui,"Escape");
    draw_metrics(st,ui,dl);
    assert(st.hover_bucket == -1);
    kui_ui::press_key(ui,"End");
    draw_metrics(st,ui,dl);
    assert(st.hover_bucket == 29 && st.event == kui_metrics_dashboard::MetricsDashboardEvent.DayInspected);
    draw_metrics(st,ui,dl,390.0);
    draw_metrics(st,ui,dl,390.0);
    assert(ui.bounds_of(chart).origin.y == 333.0 && ui.bounds_of(chart).size.height == 236.0);
    assert(ui.bounds_of(products).origin.y == 577.0 && ui.bounds_of(channels).origin.y == 779.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,10)));
    draw_metrics(st,ui,dl,390.0);
    assert(st.hover_bucket == -1 && kui_ui::drawlist_has_text(dl,"$69,442") && kui_ui::drawlist_has_text(dl,"1,052"));
    st.with_currency("eur");
    draw_metrics(st,ui,dl,390.0);
    assert(kui_ui::drawlist_has_text(dl,"€69,442"));
}

fn test_sales_intro_export_timer_and_empty() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,50.0);
    var st = kui_metrics_dashboard::new();
    let base = kui_ui::eid_hash(st.id_str);
    draw_metrics(st,ui,dl);
    let v = dl.vertices.len;
    kui_ui::advance_test_clock(0.7);
    draw_metrics(st,ui,dl);
    assert(dl.vertices.len > v);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"export")));
    draw_metrics(st,ui,dl);
    assert(st.event == kui_metrics_dashboard::MetricsDashboardEvent.Exported);
    kui_ui::advance_test_clock(0.3);
    draw_metrics(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Exported period summary"));
    // The button reverts at 1.8s with a 180ms outgoing label, before the toast expires.
    kui_ui::advance_test_clock(1.51);
    draw_metrics(st,ui,dl);
    kui_ui::advance_test_clock(0.21);
    draw_metrics(st,ui,dl);
    assert(ui.read_text_state(kui_ui::eid_child(base,"export-label"),"") == "Export");
    assert(kui_ui::drawlist_has_text(dl,"Exported period summary"));
    kui_ui::advance_test_clock(0.65);
    draw_metrics(st,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Exported") && kui_ui::drawlist_has_text(dl,"Export"));
    st.loading = true;
    draw_metrics(st,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Top products"));
    st.loading = false;
    st.with_data([]);
    draw_metrics(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"No sales data in this period"));
    kui_ui::set_test_clock(false);
}
