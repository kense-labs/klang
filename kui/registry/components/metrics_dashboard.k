// Sales and commerce metrics dashboard block with clickable KPI cards, area/bar trend chart, and ranked shares.
// Reference: KUI registry/src/components/metrics_dashboard.rs.

namespace kui_metrics_dashboard;

import std;
import math;
import engine.motion;
import components.pro_series;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;

let EXPORT_ARROW_SVG: const u8[:] = "<path d=\"M12 14.5V3.5m0 11c-.7 0-2.03-1.94-2.5-2.5M12 14.5c.7 0 2.03-1.94 2.5-2.5M20.5 16.5c0 2.48-.52 3-3 3h-11c-2.48 0-3-.52-3-3\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let KIND_AREA_SVG: const u8[:] = "<path d=\"M3.5 16.5 9 11l4 3.5 7.5-8\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path><circle cx=\"9\" cy=\"11\" r=\"1.6\" stroke=\"currentColor\" stroke-width=\"1.5\" fill=\"none\"></circle><circle cx=\"13\" cy=\"14.5\" r=\"1.6\" stroke=\"currentColor\" stroke-width=\"1.5\" fill=\"none\"></circle>";
let KIND_BARS_SVG: const u8[:] = "<path d=\"M5.5 19.5v-6M10 19.5V8M14.5 19.5v-9M19 19.5V5\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" fill=\"none\"></path>";
let DELTA_UP_SVG: const u8[:] = "<path d=\"M4 1.2 7.2 6.4H.8L4 1.2Z\" fill=\"currentColor\"></path>";
let DELTA_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8.8 1.6h6.4L4 6.8Z\" fill=\"currentColor\"></path>";

enum DashboardRange {
    Week,
    Month,
    Quarter,
}

enum DashboardMetric {
    Revenue,
    Orders,
    AvgOrder,
    RefundRate,
    Conversion,
}

enum DashboardChartKind {
    Area,
    Bars,
}

struct DailySalesPoint {
    date: u8[..32],
    revenue: f64,
    orders: i64,
    refunded: i64,
    conversion_pct: f64,
}

struct RankedShareItem {
    name: u8[..64],
    share: f64,
}

enum MetricsDashboardEvent {
    None,
    RangeChanged,
    MetricChanged,
    ChartKindChanged,
    CompareToggled,
    Exported,
    DayInspected,
}

struct PeriodRollup {
    revenue: f64,
    orders: i64,
    aov: f64,
    refund_rate: f64,
    conversion: f64,
}

struct MetricsDashboardBlock {
    id_str: const u8[:],
    title: const u8[:] = "Sales",
    site: const u8[:] = "Northwind Store",
    currency_sym: const u8[:] = "$",
    range: DashboardRange = DashboardRange.Month,
    metric: DashboardMetric = DashboardMetric.Revenue,
    chart_kind: DashboardChartKind = DashboardChartKind.Area,
    compare: bool = false,
    hover_bucket: i64 = -1,
    days: DailySalesPoint[..366] = [],
    products: RankedShareItem[..24] = [],
    channels: RankedShareItem[..24] = [],
    slots: DashboardMetric[4] = [DashboardMetric.Revenue,DashboardMetric.Orders,DashboardMetric.AvgOrder,DashboardMetric.RefundRate],
    curve: kui_series::PlotState = kui_series::PlotState {},
    previous: kui_series::PlotState = kui_series::PlotState {},
    mounted: f64 = -10.0,
    pointer_inside: bool = false,
    loading: bool = false,
    empty: bool = false,
    event: MetricsDashboardEvent = MetricsDashboardEvent.None,
    export_timer: kui::ProToastTimer = kui::ProToastTimer {},
}

fn metric_label(ui: const kui_ui::Ui&, m: DashboardMetric) -> const u8[:] {
    match m {
        Revenue => kui::tr(ui, "Revenue", "营业额"),
        Orders => kui::tr(ui, "Orders", "订单量"),
        AvgOrder => kui::tr(ui, "Avg. order", "客单价"),
        RefundRate => kui::tr(ui, "Refund rate", "退款率"),
        Conversion => kui::tr(ui, "Conversion", "转化率"),
    }
}

fn range_button_label(ui: const kui_ui::Ui&, r: DashboardRange) -> const u8[:] {
    match r {
        Week => kui::tr(ui, "Week", "周"),
        Month => kui::tr(ui, "Month", "月"),
        Quarter => kui::tr(ui, "Quarter", "季"),
    }
}

fn range_subtitle_label(ui: const kui_ui::Ui&, r: DashboardRange) -> const u8[:] {
    match r {
        Week => kui::tr(ui, "Last 7 days", "近 7 天"),
        Month => kui::tr(ui, "Last 30 days", "近 30 天"),
        Quarter => kui::tr(ui, "Last 90 days", "近 90 天"),
    }
}

fn default_products() -> RankedShareItem[5] {
    [
        RankedShareItem { name: "Linen overshirt", share: 0.22 },
        RankedShareItem { name: "Everyday tote", share: 0.16 },
        RankedShareItem { name: "Merino crew", share: 0.13 },
        RankedShareItem { name: "Canvas sneaker", share: 0.09 },
        RankedShareItem { name: "Wool beanie", share: 0.06 },
    ]
}

fn default_channels() -> RankedShareItem[5] {
    [
        RankedShareItem { name: "Online store", share: 0.46 },
        RankedShareItem { name: "Instagram", share: 0.21 },
        RankedShareItem { name: "Marketplace", share: 0.14 },
        RankedShareItem { name: "Wholesale", share: 0.11 },
        RankedShareItem { name: "Pop-up", share: 0.05 },
    ]
}

fn default_sales_days() -> DailySalesPoint[>..] {
    let cur30_rev: f64[30] = [
        7403.0, 8254.0, 9258.0, 10134.0, 10467.0, 11562.0, 12166.0, 7818.0, 7059.0, 9218.0,
        10246.0, 10482.0, 12827.0, 11267.0, 8443.0, 7822.0, 9579.0, 9523.0, 10323.0, 11200.0,
        13114.0, 7578.0, 7259.0, 8117.0, 9091.0, 11342.0, 11182.0, 11285.0, 8920.0, 9505.0,
    ];
    let cur30_ord: i64[30] = [
        114, 126, 141, 154, 159, 175, 184, 120, 108, 140,
        155, 159, 193, 170, 129, 120, 145, 144, 156, 169,
        198, 116, 111, 124, 138, 171, 169, 171, 134, 145,
    ];
    let dates30: (u8[..32])[30] = [
        "Oct 26", "Oct 27", "Oct 28", "Oct 29", "Oct 30", "Oct 31", "Nov 1", "Nov 2", "Nov 3", "Nov 4",
        "Nov 5", "Nov 6", "Nov 7", "Nov 8", "Nov 9", "Nov 10", "Nov 11", "Nov 12", "Nov 13", "Nov 14",
        "Nov 15", "Nov 16", "Nov 17", "Nov 18", "Nov 19", "Nov 20", "Nov 21", "Nov 22", "Nov 23", "Nov 24",
    ];

    var rows: DailySalesPoint[>..] = [];
    for i in 0..120 {
        let month = if i < 36 { "Jul" } else if i < 67 { "Aug" } else if i < 97 { "Sep" } else { "Oct" };
        var date: u8[..32] = [];
        date.append(str(month," ",i%28+1));
        let rev = round(8650.0 + sin(i*0.42)*1450.0 + cos(i*0.17)*680.0);
        rows.push(DailySalesPoint { date: date, revenue: rev, orders: max(80,round(rev/65.2) as i64),
            refunded: if i%3 == 0 { 4 } else { 2 }, conversion_pct: 3.18+(i%7)*0.06 });
    }
    for i in 0..30 {
        var date: u8[..32] = [];
        date.append(str("Oct ",i%25+1));
        rows.push(DailySalesPoint { date: date, revenue: round(cur30_rev[i]*0.93721), orders: max(95,round(cur30_ord[i]*0.9452) as i64),
            refunded: if i%3 == 0 { 4 } else { 2 }, conversion_pct: 3.28+(i%5)*0.05 });
    }
    for i in 0..30 {
        rows.push(DailySalesPoint { date: dates30[i], revenue: cur30_rev[i], orders: cur30_ord[i],
            refunded: if i < 3 { 4 } else { 3 }, conversion_pct: 3.42+(i%6)*0.06 });
    }
    rows
}

fn new(id: const u8[:] = "metrics-dashboard") -> MetricsDashboardBlock {
    var st = MetricsDashboardBlock { id_str: id };
    st.days.append(default_sales_days());
    st.products.append(default_products());
    st.channels.append(default_channels());
    st.curve.position = kui_ui::slide_snappy(0.0);
    st.curve.alpha = kui_ui::slide_snappy(0.0);
    st
}

fn with_data(st: MetricsDashboardBlock&, days: const DailySalesPoint[:]) {
    st.days.clear();
    st.days.append(days[max(0,days.len-366)..days.len]);
    st.hover_bucket = -1;
}

fn with_currency(st: MetricsDashboardBlock&, code: const u8[:]) {
    st.currency_sym = if kui::contains_ci(code,"eur") { "€" } else if kui::contains_ci(code,"gbp") { "£" }
        else if kui::contains_ci(code,"jpy") { "¥" } else { "$" };
}

fn with_default_metric(st: MetricsDashboardBlock&, metric: DashboardMetric) {
    st.metric = metric;
    for m in st.slots { if m == metric { return; } }
    st.slots[3] = metric;
}

fn with_products(st: MetricsDashboardBlock&, items: const RankedShareItem[:]) {
    st.products.clear();
    st.products.append(items[0..min(items.len,24)]);
}

fn with_channels(st: MetricsDashboardBlock&, items: const RankedShareItem[:]) {
    st.channels.clear();
    st.channels.append(items[0..min(items.len,24)]);
}

fn with_kpi_metrics(st: MetricsDashboardBlock&, slots: DashboardMetric[4]) {
    st.slots = slots;
    for m in slots { if st.metric == m { return; } }
    st.metric = slots[0];
}

fn summarize_slice(days: const DailySalesPoint[:]) -> PeriodRollup {
    var rev: f64 = 0.0;
    var count: i64 = 0;
    var refunded: i64 = 0;
    var conversion: f64 = 0.0;
    for point in days {
        if is_finite(point.revenue) { rev += max(0.0,point.revenue); }
        count += max(0,point.orders);
        refunded += max(0,point.refunded);
        if is_finite(point.conversion_pct) { conversion += max(0.0,point.conversion_pct); }
    }
    PeriodRollup { revenue: rev, orders: count, aov: if count > 0 { rev/count } else { 0.0 },
        refund_rate: if count > 0 { (refunded as f64)/count*100.0 } else { 0.0 }, conversion: conversion/max(1,days.len) }
}

fn metric_value(data: PeriodRollup, metric: DashboardMetric) -> f64 {
    match metric {
        Revenue => data.revenue,
        Orders => data.orders,
        AvgOrder => data.aov,
        RefundRate => data.refund_rate,
        Conversion => data.conversion,
    }
}

fn period_slices(st: const MetricsDashboardBlock&) -> i64, i64 {
    let len: i64 = match st.range { Week => 7, Month => 30, Quarter => 90 };
    let start = max(0,st.days.len-len);
    return start, max(0,start-len);
}

struct ChartBuckets {
    dates: (u8[..32])[..30] = [],
    current: f64[..30] = [],
    previous: f64[..30] = [],
}

fn chart_buckets(st: const MetricsDashboardBlock&) -> ChartBuckets {
    let start, prev = st.period_slices();
    let step = max(1,(st.days.len-start+29)/30);
    var data = ChartBuckets {};
    var i = start;
    while i < st.days.len {
        let end = min(st.days.len,i+step);
        data.current.push(metric_value(summarize_slice(st.days[i..end]),st.metric));
        data.dates.push(st.days[end-1].date);
        i = end;
    }
    i = prev;
    while i < start {
        let end = min(start,i+step);
        data.previous.push(metric_value(summarize_slice(st.days[i..end]),st.metric));
        i = end;
    }
    data
}

fn nice_ceiling(values: const ChartBuckets&, m: DashboardMetric, compare: bool) -> f64 {
    var peak: f64 = 1.0;
    for v in values.current { peak = max(peak,v); }
    if compare { for v in values.previous { peak = max(peak,v); } }
    match m {
        Revenue => if peak <= 8000.0 { 8000.0 } else if peak <= 16000.0 { 16000.0 } else { max(40000.0,ceil(peak/20000.0)*20000.0) },
        Orders => if peak <= 200.0 { 200.0 } else if peak <= 300.0 { 300.0 } else { ceil(peak/200.0)*200.0 },
        AvgOrder => max(80.0,ceil(peak/20.0)*20.0),
        _ => max(4.0,ceil(peak/2.0)*2.0),
    }
}

fn set_range(st: MetricsDashboardBlock&, range: DashboardRange) {
    if st.range != range {
        st.range = range;
        st.hover_bucket = -1;
        st.event = MetricsDashboardEvent.RangeChanged;
    }
}

fn set_metric(st: MetricsDashboardBlock&, metric: DashboardMetric) {
    if st.metric != metric {
        st.metric = metric;
        st.event = MetricsDashboardEvent.MetricChanged;
    }
}

fn update(st: MetricsDashboardBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = MetricsDashboardEvent.None;
    let ranges = [DashboardRange.Week,DashboardRange.Month,DashboardRange.Quarter];
    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base,10+i)) { st.set_range(ranges[i]); return; }
    }
    if ui.was_clicked(kui_ui::eid_child(base,"export")) {
        st.export_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
        st.event = MetricsDashboardEvent.Exported;
    }
    if st.loading || st.empty || st.days.len == 0 { return; }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,20+i)) { st.set_metric(st.slots[i]); }
    }
    for i in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(base,30+i)) {
            let next = if i == 0 { DashboardChartKind.Area } else { DashboardChartKind.Bars };
            if next != st.chart_kind { st.chart_kind = next; st.event = MetricsDashboardEvent.ChartKindChanged; }
        }
    }
    let id = kui_ui::eid_child(base,"plot");
    let start, _ = st.period_slices();
    let count = st.days.len-start;
    let step = max(1,(count+29)/30);
    let n = (count+step-1)/step;
    if ui.has_mouse_move() || ui.clicked_eid != 0 || (st.pointer_inside && !ui.is_hovered(id)) {
        let inside = ui.is_hovered(id) || ui.was_clicked(id);
        if inside {
            let rect = ui.bounds_of(id);
            let frac = kui_ui::clamp01((ui.mouse_pos.x-rect.origin.x)/max(1.0,rect.size.width));
            st.hover_bucket = min(n-1,(frac*n) as i64);
            if ui.was_clicked(id) { st.event = MetricsDashboardEvent.DayInspected; }
        } else if st.pointer_inside { st.hover_bucket = -1; }
        st.pointer_inside = inside;
    }
    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown || ev.ctrl || ev.meta { continue; }
        let key = ui.event_key_name(ev);
        if key == "Left" { st.hover_bucket = if st.hover_bucket < 0 { n-1 } else { max(0,st.hover_bucket-1) }; }
        else if key == "Right" { st.hover_bucket = min(n-1,st.hover_bucket+1); }
        else if key == "Home" { st.hover_bucket = 0; }
        else if key == "End" { st.hover_bucket = n-1; }
        else if key == "Escape" { st.hover_bucket = -1; }
        else { continue; }
        st.event = MetricsDashboardEvent.DayInspected;
    }
}

fn indicator(ui: kui_ui::Ui&, id: u64, anchor: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).relative().p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui,id,anchor,6.0,if p.dark { kui_ui::rgb(0x2c2c2e) } else { kgpui::white() },p.line,true))
}

fn header(st: const MetricsDashboardBlock&, ui: kui_ui::Ui&, base: u64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let title = if st.title == "Sales" { kui::tr(ui,"Sales","销售总览") } else { st.title };
    let sub = str(st.site," · ",range_subtitle_label(ui,st.range));
    let info = kui_ui::div(ui).h(43.0).flex_none().flex_col().justify_center()
        .child(kui_ui::text_el(ui,title).text_size(15.0).line_height(23.0).font_medium().text_color(p.strong))
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"subtitle"),sub,12.0,p.muted));
    let ranges = [DashboardRange.Week,DashboardRange.Month,DashboardRange.Quarter];
    let selected: i64 = match st.range { Week => 0, Month => 1, Quarter => 2 };
    var tabs = indicator(ui,kui_ui::eid_child(base,"range"),kui_ui::eid_index(base,10+selected));
    if compact { tabs = tabs.flex_1().min_w_0(); } else { tabs = tabs.flex_none(); }
    for i in 0..3 {
        let active = selected == i;
        var tab = kui_ui::div(ui).id_u64(kui_ui::eid_index(base,10+i)).role(kgpui::Role.Tab).tab_index(0)
            .selected(active).cursor_pointer().focus_ring(p.focus).h(24.0).rounded(6.0).flex_row().items_center().justify_center()
            .hover_bg(if active { kgpui::transparent_black() } else { p.hover });
        if compact { tab = tab.flex_1(); } else { tab = tab.w(62.0).flex_none(); }
        tabs = tabs.child(tab.child(kui_ui::text_el(ui,range_button_label(ui,ranges[i])).text_size(13.0)
            .font_medium().text_color(if active { p.strong } else { p.text }).whitespace_nowrap()));
    }
    let confirmed = kui_ui::now_secs()-st.export_timer.started < 1.8;
    let label = if confirmed { kui::tr(ui,"Exported","已导出") } else { kui::tr(ui,"Export","导出") };
    let export_btn = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"export")).role(kgpui::Role.Button).tab_index(0)
        .cursor_pointer().focus_ring(p.focus).flex_none().h(28.0).px_pad(9.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong)
        .hover_bg(p.chip_hover).shadow_sm().flex_row().items_center().gap(6.0)
        .child(if confirmed { kui::pro_icon(ui,kui::ProIcon.Check,14.0,p.green) } else { kui_ui::svg_el(ui,EXPORT_ARROW_SVG,14.0,24.0,p.muted) })
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"export-label"),label,13.0,p.ink,true));
    var controls = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0).child(tabs).child(export_btn);
    if compact { controls = controls.w_full(); }
    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().flex_wrap().gap(10.0)
        .child(info).child(controls)
}

fn is_percent(m: DashboardMetric) -> bool { m == DashboardMetric.RefundRate || m == DashboardMetric.Conversion }

fn delta(ui: kui_ui::Ui&, m: DashboardMetric, v: f64, old: f64) -> kui_ui::El {
    let p = kui::pro_palette();
    if !is_percent(m) && old <= 0.0 { return kui_ui::div(ui).h(19.0); }
    let change = if is_percent(m) { v-old } else { (v-old)/old*100.0 };
    let up = if m == DashboardMetric.RefundRate { change > 0.05 } else { change >= 0.0 };
    let good = if m == DashboardMetric.RefundRate { !up } else { up };
    let fg = if good { p.green_ink } else { p.red_ink };
    let decimals: i64 = if m == DashboardMetric.AvgOrder || m == DashboardMetric.Conversion { 2 } else { 1 };
    let txt = str(kui_series::number(abs(change),decimals),if is_percent(m) { " pts" } else { "%" });
    kui_ui::div(ui).h(19.0).px_pad(5.5).rounded(5.0).bg(if good { p.green_soft } else { p.red_soft })
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::svg_el(ui,if up { DELTA_UP_SVG } else { DELTA_DOWN_SVG },6.0,8.0,fg))
        .child(kui_ui::text_el(ui,txt).text_size(11.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn metric_card(st: const MetricsDashboardBlock&, ui: kui_ui::Ui&, id: u64, slot: i64, cur: PeriodRollup, prev: PeriodRollup, has_prev: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let m = st.slots[slot];
    let selected = m == st.metric;
    let t = kui::pro_phase(ui,kui_ui::eid_child(id,"active"),selected,0.22,0.22);
    let value = metric_value(cur,m);
    let prefix = if m == DashboardMetric.Revenue || m == DashboardMetric.AvgOrder { st.currency_sym } else { "" };
    let suffix = if is_percent(m) { "%" } else { "" };
    let precision: i64 = if m == DashboardMetric.RefundRate { 1 } else if m == DashboardMetric.AvgOrder || m == DashboardMetric.Conversion { 2 } else { 0 };
    let inner = kui_ui::div(ui).w_full().flex_col().gap(3.0).opacity(0.56+0.44*t)
        .child(kui_ui::text_el(ui,metric_label(ui,m)).text_size(12.5).line_height(20.0).text_color(p.text).truncate())
        .child(kui_series::roll(ui,kui_ui::eid_child(id,"value"),value,precision,prefix,suffix,21.0,32.0).font_semibold())
        .child(kui_ui::div(ui).mt(1.0).flex_row().child(if has_prev { delta(ui,m,value,metric_value(prev,m)) } else { kui_ui::div(ui).h(19.0) }));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().focus_ring(p.focus)
        .selected(selected).flex_1().min_w_0().rounded(8.0).px_pad(13.0).py_pad(11.0).h(102.0)
        .bg(p.card).border_1().border_color(kui::pro_mix_color(p.line,p.line_strong,t))
        .hover_bg(if selected { p.card } else { p.chip_hover }).shadow_sm().flex_col().child(inner)
}

fn render_ranked_card(st: const MetricsDashboardBlock&, ui: kui_ui::Ui&, id: u64, heading: const u8[:],
    items: const RankedShareItem[:], cur: PeriodRollup, stacked: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let orders = st.metric == DashboardMetric.Orders;
    let cap = if orders { kui::tr(ui,"ORDERS","订单量") } else { kui::tr(ui,"REVENUE","营业额") };
    let title = kui_ui::div(ui).w_full().h(23.0).px_pad(8.0).flex_row().items_center().justify_between().gap(12.0)
        .child(kui_ui::text_el(ui,heading).text_size(13.0).font_medium().text_color(p.strong))
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(id,"caption"),cap,10.5,p.muted,true));
    var max_share: f64 = 0.01;
    for item in items { if is_finite(item.share) { max_share = max(max_share,item.share); } }
    var list = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    for i in 0..items.len {
        let item = items[i];
        let row_id = kui_ui::eid_index(id,i);
        let share = if is_finite(item.share) { max(0.0,item.share) } else { 0.0 };
        let value = round((if orders { cur.orders as f64 } else { cur.revenue })*share);
        let ratio = kui_ui::clamp01((share/max_share) as f32);
        let motion .= ui.state_of(kui_ui::eid_child(row_id,"bar"));
        if !motion.initialized { motion.initialized = true; motion.primary_slide = kui_ui::slide_new(ratio); }
        let rm = kui::disabled_motion() || ui.reduced_motion;
        motion.primary_slide.duration(ratio,0.36,rm);
        let amount, moving = motion.primary_slide.value(rm);
        if moving { ui.request_animation_frame(); }
        let color = if p.dark { p.blue.opacity(0.11) } else { kgpui::hsla(209.0/360.0,1.0,0.45,0.065) };
        list = list.child(kui_ui::div(ui).id_u64(row_id).w_full().h(26.0).relative().rounded(6.0).px_pad(8.0)
            .flex_row().items_center().justify_between().gap(10.0).hover_bg(p.hover)
            .child(kui_ui::div(ui).absolute().left(0.0).top(0.0).bottom(0.0).w_pct(kui_ui::clamp01(amount)).rounded(6.0).bg(color))
            .child(kui_ui::text_el(ui,item.name).flex_1().min_w_0().text_size(12.5).text_color(p.ink).truncate())
            .child(kui_series::roll(ui,kui_ui::eid_child(row_id,"value"),value,0,if orders { "" } else { st.currency_sym },"",12.5,19.0).text_color(p.text)));
    }
    var card = kui_ui::div(ui).id_u64(id).min_w_0().rounded(8.0).bg(p.card).border_1().border_color(p.line)
        .px_pad(12.0).pt(12.0).pb(10.0).shadow_sm().flex_col().gap(5.0).child(title);
    if stacked { card = card.w_full().flex_none(); } else { card = card.flex_1(); }
    if items.len == 0 { return card.child(kui_ui::text_el(ui,kui::tr(ui,"No data","暂无数据")).text_size(12.5).text_color(p.muted)); }
    card.child(list)
}

fn tick(v: f64, m: DashboardMetric, sym: const u8[:]) -> u8[>..] {
    if m == DashboardMetric.Revenue && v >= 1000.0 { return str(sym,round(v/1000.0) as i64,"K"); }
    if m == DashboardMetric.Revenue || m == DashboardMetric.AvgOrder { return str(sym,round(v) as i64); }
    str(round(v) as i64,if is_percent(m) { "%" } else { "" })
}

fn tip_row(st: const MetricsDashboardBlock&, ui: kui_ui::Ui&, v: f64, current: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let value = match st.metric {
        Revenue => str(st.currency_sym,kui_series::number(round(v),0)),
        Orders => str(kui_series::number(round(v),0)),
        AvgOrder => str(st.currency_sym,kui_series::number(v,2)),
        _ => str(kui_series::number(v,2),"%"),
    };
    let label = if current { metric_label(ui,st.metric) } else { kui::tr(ui,"Previous","上周期") };
    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(kui_ui::div(ui).w(7.0).h(if current { 7.0 } else { 2.0 }).rounded(2.0).bg(p.blue.opacity(if current { 1.0 } else { 0.45 })))
            .child(kui_ui::text_el(ui,label).text_size(12.0).line_height(19.0).text_color(p.text)))
        .child(kui_ui::text_el(ui,value).text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap())
}

fn bars(ui: kui_ui::Ui&, w: f32, h: f32, cur: const f64[:], prev: const f64[:], ceiling: f64, reveal: f32, ratio: f32, alpha: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let floor_y = h-2.0;
    let height = h-6.0;
    let slot = w/max(1,cur.len);
    let gap = min(6.0,max(2.0,slot*0.24));
    let group = max(2.0,slot-gap);
    let pos = ratio*(cur.len-1);
    var plot = kui_ui::div(ui).absolute().inset_0().overflow_hidden();
    for i in 0..3 {
        plot = plot.child(kui_ui::div(ui).absolute().left(0.0).right(0.0).top(4.0+height*i*0.5).h(1.0).bg(p.line_soft));
    }
    if alpha > 0.01 {
        plot = plot.child(kui_ui::div(ui).absolute().left((pos+0.5)*slot).top(4.0).w(1.0).h(height).bg(p.line_strong).opacity(0.65*alpha));
    }
    for i in 0..cur.len {
        let x = i*slot+gap*0.5;
        let opacity = alpha*min(1.0,abs(i-pos));
        let pair = i < prev.len;
        let width = if pair { max(1.5,(group-2.0)*0.5) } else { group };
        for k in 0..(if pair { 2 } else { 1 }) {
            let earlier = pair && k == 0;
            let value = if earlier { prev[i] } else { cur[i] };
            let bh = max(1.5,kui_ui::clamp01((value/ceiling) as f32)*height*reveal);
            let strength = if earlier { 0.32-0.18*opacity } else { 0.90-0.50*opacity };
            plot = plot.child(kui_ui::div(ui).absolute().left(x+k*(width+2.0)).top(floor_y-bh).w(width).h(bh)
                .rounded(1.0).rounded_tl(3.0).rounded_tr(3.0).bg(p.blue.opacity(strength)));
        }
    }
    plot
}

fn trend(st: MetricsDashboardBlock&, ui: kui_ui::Ui&, base: u64, data: const ChartBuckets&, ceiling: f64, h: f32, fallback: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = kui_ui::eid_child(base,"plot");
    let measured = ui.bounds_of(id).size.width;
    let width = if measured > 1.0 { measured } else { max(1.0,fallback) };
    let cur = kui_series::morph(st.curve,ui,data.current);
    let previous = kui_series::morph(st.previous,ui,data.previous);
    let n = if st.compare { previous.len } else { 0 };
    let ratio, alpha = kui_series::scrub(st.curve,ui,st.hover_bucket,cur.len);
    let t = if ui.reduced_motion || kui::disabled_motion() { 1.0 }
        else { kui::pro_ease(((kui_ui::now_secs()-st.mounted)/0.55) as f32) };
    if t < 0.999 || measured <= 1.0 { ui.request_animation_frame(); }
    var plot = kui_ui::div(ui).id_u64(id).w_full().h(h).relative().cursor_pointer();
    if st.chart_kind == DashboardChartKind.Area {
        plot = plot.child(kui_series::series_canvas(ui,width,h,cur,previous[0..n],true,t,ratio,alpha,ceiling)
            .absolute().top(0.0).left(0.0));
    } else { plot = plot.child(bars(ui,width,h,cur,previous[0..n],ceiling,t,ratio,alpha)); }
    let index = min(data.current.len-1,st.curve.last);
    if alpha > 0.01 && index >= 0 {
        let x = max(4.0,min(width-172.0,ratio*width-84.0));
        var tip = kui_ui::div(ui).absolute().left(x).top(4.0+4.0*(1.0-alpha)).opacity(alpha)
            .min_w(156.0).px_pad(10.0).py_pad(7.0).rounded(8.0).border_1().border_color(p.line_strong)
            .bg(kui_ui::rgb(if p.dark { 0x252528 } else { 0xffffff })).shadow_md().flex_col().gap(4.0)
            .child(kui_ui::text_el(ui,data.dates[index]).text_size(12.5).line_height(19.0).font_medium().text_color(p.strong).pb(3.0).border_b_1().border_color(p.line))
            .child(st.tip_row(ui,data.current[index],true));
        if st.compare && index < data.previous.len { tip = tip.child(st.tip_row(ui,data.previous[index],false)); }
        plot = plot.child(tip);
    }
    plot
}

fn chart_controls(st: MetricsDashboardBlock&, ui: kui_ui::Ui&, base: u64, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let area = st.chart_kind == DashboardChartKind.Area;
    var kind = indicator(ui,kui_ui::eid_child(base,"kind"),kui_ui::eid_index(base,if area { 30 } else { 31 }));
    for i in 0..2 {
        let on = area == (i == 0);
        kind = kind.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base,30+i)).role(kgpui::Role.Tab).selected(on).tab_index(0)
            .aria_label(if i == 0 { kui::tr(ui,"Area chart","面积折线图") } else { kui::tr(ui,"Bar chart","柱状图") })
            .w(26.0).h(22.0).rounded(6.0).focus_ring(p.focus).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui,if i == 0 { KIND_AREA_SVG } else { KIND_BARS_SVG },14.0,24.0,if on { p.ink } else { p.muted })));
    }
    let label = if narrow { kui::tr(ui,"Compare","同比对比") } else { kui::tr(ui,"Compare to previous period","与上一周期对比") };
    let caption = kui_ui::eid_child(base,"compare-label");
    if ui.was_clicked(caption) { st.compare = !st.compare; st.event = MetricsDashboardEvent.CompareToggled; }
    let toggle,changed = kui::pro_switch(ui,str(st.id_str,":cmp-sw"),st.compare);
    if changed { st.event = MetricsDashboardEvent.CompareToggled; }
    let compare = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
        .child(toggle.aria_label(label))
        .child(kui_ui::div(ui).id_u64(caption).cursor_pointer().flex_row()
            .child(kui_ui::text_el(ui,label).text_size(12.5).text_color(p.text).whitespace_nowrap()));
    kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(10.0).items_center().justify_between()
        .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
            .child(kui_ui::div(ui).size(8.0).rounded_full().border_2().border_color(p.blue))
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"metric-label"),metric_label(ui,st.metric),13.0,p.strong,true)))
        .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(12.0).child(kind).child(compare))
}

fn chart_card(st: MetricsDashboardBlock&, ui: kui_ui::Ui&, base: u64, compact: bool, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let controls = st.chart_controls(ui,base,narrow);
    let data = st.chart_buckets();
    let ceiling = nice_ceiling(data,st.metric,st.compare);
    let h: f32 = if compact { 148.0 } else { 164.0 };
    let inset: f32 = if compact { 12.0 } else { 14.0 };
    let width = ui.viewport_w-(if compact { 54.0 } else { 74.0 })-46.0;
    var axis = kui_ui::div(ui).w(36.0).flex_none().h(h).flex_col().justify_between().items_end();
    var dates = kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().justify_between();
    for i in 0..3 {
        let index = if i == 0 { 0 } else if i == 1 { data.dates.len/2 } else { data.dates.len-1 };
        dates = dates.child(kui_ui::text_el(ui,data.dates[index]).text_size(11.0).text_color(p.muted));
        axis = axis.child(kui_ui::text_el(ui,tick(ceiling*(1.0-i*0.5),st.metric,st.currency_sym)).text_size(11.0).line_height(17.0).text_color(p.muted));
    }
    let chart = st.trend(ui,base,data,ceiling,h,width);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"chart")).w_full().flex_none().rounded(8.0)
        .p(inset).bg(p.card).border_1().border_color(p.line).shadow_sm().flex_col().gap(12.0)
        .child(controls)
        .child(kui_ui::div(ui).w_full().flex_row().gap(10.0).items_start().child(axis)
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(6.0).child(chart).child(dates)))
}

fn render(st: MetricsDashboardBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 640.0;
    let compact = ui.viewport_w < 460.0;
    let gap: f32 = if narrow { 8.0 } else { 10.0 };
    st.update(ui,base);
    if st.loading {
        st.mounted = -10.0;
        let rm = kui::disabled_motion() || ui.reduced_motion;
        if !rm { ui.request_animation_frame(); }
        let phase = if rm { 0.0 } else { ((kui_ui::now_secs()*0.9)%1.0) as f32 };
        var cards = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(10.0);
        for i in 0..4 {
            cards = cards.child(kui_ui::div(ui).flex_1().min_w(140.0).h(86.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                .opacity(0.8+0.2*cos((phase+0.1*i)*6.2831853)).p(14.0).flex_col().justify_between()
                .child(kui::pro_skeleton_bar(ui,74.0,12.0)).child(kui::pro_skeleton_bar(ui,98.0,22.0)));
        }
        return kui_ui::div(ui).w_full().p(16.0).flex_col().gap(10.0).child(st.header(ui,base,compact)).child(cards)
            .child(kui_ui::div(ui).w_full().h(212.0).rounded(8.0).bg(p.card).p(14.0).flex_col().justify_between()
                .child(kui::pro_skeleton_bar(ui,90.0,14.0)).child(kui::pro_skeleton_bar(ui,140.0,142.0).w_full()));
    }
    if st.empty || st.days.len == 0 {
        st.mounted = -10.0;
        return kui_ui::div(ui).w_full().p(16.0).flex_col().gap(10.0).child(st.header(ui,base,compact))
            .child(kui::pro_empty_state(ui,kui::ProIcon.UsageChart,kui::tr(ui,"No sales data in this period","当前周期暂无销售数据"),
                kui::tr(ui,"Orders, revenue trends, top products, and channels will appear once checkout events arrive.",
                    "接入订单与结账流水后，此处将展示收入趋势、热销商品与渠道占比。")).bg(p.card).rounded(8.0));
    }
    if st.mounted < 0.0 { st.mounted = kui_ui::now_secs(); }
    let start, prior = st.period_slices();
    let cur = summarize_slice(st.days[start..st.days.len]);
    let prev = summarize_slice(st.days[prior..start]);
    let columns: i64 = if narrow { 2 } else { 4 };
    var grid = kui_ui::div(ui).w_full().flex_col().gap(gap);
    for r in 0..(4/columns) {
        var row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(gap);
        for c in 0..columns {
            let index = r*columns+c;
            row = row.child(st.metric_card(ui,kui_ui::eid_index(base,20+index),index,cur,prev,start > prior));
        }
        grid = grid.child(row);
    }
    let chart = st.chart_card(ui,base,compact,narrow);
    var lists = kui_ui::div(ui).w_full().gap(gap);
    if narrow { lists = lists.flex_col(); } else { lists = lists.flex_row().items_stretch(); }
    lists = lists.child(st.render_ranked_card(ui,kui_ui::eid_child(base,"products"),kui::tr(ui,"Top products","热销商品"),st.products,cur,narrow))
        .child(st.render_ranked_card(ui,kui_ui::eid_child(base,"channels"),kui::tr(ui,"Channels","销售渠道"),st.channels,cur,narrow));
    let body = kui_ui::div(ui).w_full().flex_col().gap(gap).child(grid).child(chart).child(lists);
    var root = kui_ui::div(ui).id_u64(base).w_full().min_w_0().flex_none().relative().flex_col().gap(gap)
        .px_pad(if compact { 14.0 } else { 22.0 }).py_pad(if compact { 16.0 } else { 18.0 })
        .child(kui_ui::div(ui).w_full().h(0.0)).child(st.header(ui,base,compact))
        .child(kui::pro_view_transition(ui,kui_ui::eid_child(base,"ready"),0,body))
        .child(kui_ui::div(ui).w_full().h(0.0));
    if st.export_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.export_timer,
            kui::tr(ui,"Exported period summary","已导出当前周期报表")));
    }
    root
}

var previews: MetricsDashboardBlock[24] = [MetricsDashboardBlock { id_str: "metrics-dashboard" }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:metrics-dashboard:session") { st = new(); }
    st.render(ui)
}
