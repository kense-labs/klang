// Analytics — Revenue analytics workspace screen with period picker, KPI stat cards with
// spring-animated inline mini-bar histograms & semantic delta pills, measured-width
// interactive hover/scrub multi-series charts with floating tooltips, dynamic breakdown
// sparklines, top-product share bars, loading shimmer skeletons, and store-connection
// empty state inside full AppShell (or standalone mode).
// 1:1 source-level pure-K port of KUI registry/src/components/analytics.rs.

namespace kui_analytics;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const TRIANGLE_UP_SVG: const u8[:] = "<path d=\"M4 1.2 7.2 6.4H.8L4 1.2Z\" fill=\"currentColor\"/>";
const TRIANGLE_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8 7.2 1.6H.8L4 6.8Z\" fill=\"currentColor\"/>";

// --- Public Data Types & Events (1:1 Rust Parity) ---

// Time range window for AnalyticsScreen.
enum AnalyticsPeriod {
    Last24Hours,
    Last7Days,
    Last30Days,
    Last90Days,
}

// Direction of change considered positive news for an AnalyticsStat.
enum AnalyticsGoodDir {
    Up,
    Down,
}

// Semantic color tone for a breakdown row sparkline.
enum AnalyticsSparkTone {
    Up,
    Down,
    Flat,
}

// Summary KPI card model at the top of AnalyticsScreen.
struct AnalyticsStat {
    label: u8[..64] = [],
    value: u8[..32] = [],
    delta: u8[..24] = [],
    bars: f32[..12] = [],
    good: AnalyticsGoodDir = AnalyticsGoodDir.Up,
    up: bool = true,
}

// One row of the revenue breakdown list with a 7-point mini sparkline.
struct AnalyticsBreakdownRow {
    label: u8[..64] = [],
    value: u8[..32] = [],
    spark: f32[..12] = [],
    tone: AnalyticsSparkTone = AnalyticsSparkTone.Up,
}

// One product entry in the top-products share card.
struct AnalyticsProduct {
    label: u8[..64] = [],
    value: u8[..32] = [],
    // Relative share percentage (0.0..=100.0) against the leading product.
    share: f32 = 0.0,
}

// Daily values for one revenue channel line on the main chart.
struct AnalyticsChannelSeries {
    id: u8[..32] = [],
    label: u8[..64] = [],
    values: f32[..12] = [],
}

// Events emitted by AnalyticsScreen.
enum AnalyticsEvent {
    Navigate { label: u8[..64] },
    PeriodChanged { period: AnalyticsPeriod },
    SelectStat { has_stat: bool, index: i64 },
    FilterChannel { has_channel: bool, label: u8[..64] },
    FilterProduct { has_product: bool, label: u8[..64] },
    ConnectStore,
    Export,
    SaveReport,
}

enum HoveredChart {
    Channels,
    Sessions,
    Aov,
}

struct ChartSeriesItem {
    name: u8[..64] = [],
    color: kgpui::Hsla = kgpui::Hsla { .. },
    values: f32[..12] = [],
    dimmed: bool = false,
}

struct MultiLineSpec {
    chart: HoveredChart = HoveredChart.Channels,
    aria: const u8[:] = "",
    y_ticks: const u8[:][3] = ["", "", ""],
    x_labels: const u8[:][7] = ["", "", "", "", "", "", ""],
    max_y: f32 = 1.0,
    height: f32 = 108.0,
    series: ChartSeriesItem[..8] = [],
    hover_idx: i64 = -1,
    plot_w: f32 = 240.0,
    unit_prefix: const u8[:] = "",
    unit_suffix: const u8[:] = "",
}

// Revenue and channel telemetry screen hosted inside AppShell (or standalone).
struct AnalyticsScreen {
    id_str: const u8[:] = "analytics",
    standalone: bool = false,
    shell: kui::AppShell = kui::AppShell {
        id_str: "analytics-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        workspace_idx: 0,
        active_nav: 1,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace: u8[..64] = [],
    user_name: u8[..64] = [],
    user_email: u8[..96] = [],
    period: AnalyticsPeriod = AnalyticsPeriod.Last7Days,
    period_menu_open: bool = false,
    loading: bool = false,
    empty: bool = false,
    has_custom_stats: bool = false,
    custom_stats: AnalyticsStat[..8] = [],
    has_custom_breakdown: bool = false,
    custom_breakdown: AnalyticsBreakdownRow[..12] = [],
    has_custom_products: bool = false,
    custom_products: AnalyticsProduct[..8] = [],
    has_custom_channels: bool = false,
    custom_channels: AnalyticsChannelSeries[..8] = [],
    selected_stat: i64 = -1,
    channel_filter: u8[..64] = [],
    product_filter: u8[..64] = [],
    hover_channel_day: i64 = -1,
    hover_sessions_day: i64 = -1,
    hover_aov_day: i64 = -1,
    measured_width: f32 = 684.0,
    last_viewport_w: f32 = 0.0,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    saved_report: bool = false,
    anim_start: f64 = -1.0,
    events: AnalyticsEvent[..12] = [],
}

// --- Fixed-Buffer & ElementId Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    var n = min(src.len, 24);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(src.len, 32);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    var n = min(src.len, 96);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

fn set96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 96);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

fn set128(dst: u8[..128]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

fn copy_f32_12(src: const f32[:]) -> f32[..12] {
    var out: f32[..12] = [];
    let n = min(src.len, 12);
    for i in 0..n { out.push(src[i]); }
    out
}

// --- Data Constructors & Domain Methods ---

fn make_stat(
    label: const u8[:],
    value: const u8[:],
    delta: const u8[:],
    bars: const f32[:],
    good: AnalyticsGoodDir,
    up: bool,
) -> AnalyticsStat {
    AnalyticsStat {
        label: buf64(label),
        value: buf32(value),
        delta: buf24(delta),
        bars: copy_f32_12(bars),
        good: good,
        up: up,
    }
}

fn is_good(stat: const AnalyticsStat&) -> bool {
    (stat.good == AnalyticsGoodDir.Up && stat.up)
        || (stat.good == AnalyticsGoodDir.Down && !stat.up)
}

fn make_breakdown_row(
    label: const u8[:],
    value: const u8[:],
    spark: const f32[:],
    tone: AnalyticsSparkTone,
) -> AnalyticsBreakdownRow {
    AnalyticsBreakdownRow {
        label: buf64(label),
        value: buf32(value),
        spark: copy_f32_12(spark),
        tone: tone,
    }
}

fn make_product(label: const u8[:], value: const u8[:], share: f32) -> AnalyticsProduct {
    AnalyticsProduct {
        label: buf64(label),
        value: buf32(value),
        share: share,
    }
}

fn make_channel_series(
    id: const u8[:],
    label: const u8[:],
    values: const f32[:],
) -> AnalyticsChannelSeries {
    AnalyticsChannelSeries {
        id: buf32(id),
        label: buf64(label),
        values: copy_f32_12(values),
    }
}

fn all() -> AnalyticsPeriod[4] {
    [
        AnalyticsPeriod.Last24Hours,
        AnalyticsPeriod.Last7Days,
        AnalyticsPeriod.Last30Days,
        AnalyticsPeriod.Last90Days,
    ]
}

fn period_all() -> AnalyticsPeriod[4] {
    all()
}

fn period_from_i64(v: i64) -> AnalyticsPeriod {
    if v == 0 { return AnalyticsPeriod.Last24Hours; }
    if v == 2 { return AnalyticsPeriod.Last30Days; }
    if v == 3 { return AnalyticsPeriod.Last90Days; }
    AnalyticsPeriod.Last7Days
}

fn period_to_i64(pr: AnalyticsPeriod) -> i64 {
    match pr {
        Last24Hours => 0,
        Last7Days => 1,
        Last30Days => 2,
        Last90Days => 3,
    }
}

fn label(pr: AnalyticsPeriod, ui: const kui_ui::Ui&) -> const u8[:] {
    match pr {
        Last24Hours => kui::tr(ui, "Last 24 hours", "过去 24 小时"),
        Last7Days => kui::tr(ui, "Last 7 days", "过去 7 天"),
        Last30Days => kui::tr(ui, "Last 30 days", "过去 30 天"),
        Last90Days => kui::tr(ui, "Last 90 days", "过去 90 天"),
    }
}

fn period_label(ui: const kui_ui::Ui&, pr: AnalyticsPeriod) -> const u8[:] {
    pr.label(ui)
}

fn slug(pr: AnalyticsPeriod) -> const u8[:] {
    match pr {
        Last24Hours => "24h",
        Last7Days => "7d",
        Last30Days => "30d",
        Last90Days => "90d",
    }
}

fn period_slug(pr: AnalyticsPeriod) -> const u8[:] {
    pr.slug()
}

fn scale_factor(pr: AnalyticsPeriod) -> f32 {
    match pr {
        Last24Hours => 0.16,
        Last7Days => 1.0,
        Last30Days => 4.15,
        Last90Days => 11.8,
    }
}

fn period_scale(pr: AnalyticsPeriod) -> f32 {
    pr.scale_factor()
}

fn x_labels(pr: AnalyticsPeriod) -> const u8[:][7] {
    match pr {
        Last24Hours => ["00:00", "04:00", "08:00", "12:00", "16:00", "20:00", "Now"],
        Last7Days => ["Mar 3", "Mar 4", "Mar 5", "Mar 6", "Mar 7", "Mar 8", "Mar 9"],
        Last30Days => ["Feb 8", "Feb 13", "Feb 18", "Feb 23", "Feb 28", "Mar 4", "Mar 9"],
        Last90Days => ["Dec 10", "Dec 25", "Jan 9", "Jan 24", "Feb 8", "Feb 23", "Mar 9"],
    }
}

fn period_x_axis(pr: AnalyticsPeriod) -> const u8[:][7] {
    pr.x_labels()
}

// --- Math, Scaling & Currency Formatting ---

fn push_grouped_digits(out: u8[..24]&, n: u64) {
    var raw: u8[..24] = [];
    format(raw, n);
    let len = raw.len;
    for i in 0..len {
        let rem = len - i;
        if i > 0 && (rem % 3) == 0 && out.len < 24 {
            out.push(',');
        }
        if out.len < 24 {
            out.push(raw[i]);
        }
    }
}

fn format_int(n: u64) -> u8[..24] {
    var out: u8[..24] = [];
    push_grouped_digits(out, n);
    out
}

fn format_dollars(amount: f32) -> u8[..24] {
    let neg = amount < 0.0;
    let mag = if neg { -amount } else { amount };
    let n: u64 = floor(mag + 0.5) as u64;
    var out: u8[..24] = [];
    if neg {
        // Unicode minus sign U+2212 ("−") matching analytics.rs:215
        out.append("−");
    }
    out.push('$');
    push_grouped_digits(out, n);
    out
}

fn format_k_one_dec(val_k: f32, prefix: const u8[:]) -> u8[..24] {
    let mag = max(0.0, val_k);
    let tenths: u64 = floor(mag * 10.0 + 0.5) as u64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    var out: u8[..24] = [];
    if prefix.len > 0 { out.append(prefix); }
    var tmp: u8[..24] = [];
    format(tmp, whole, ".", dec, "k");
    let n = min(tmp.len, 24 - out.len);
    if n > 0 { out.append(tmp[0..n]); }
    out
}

fn format_tooltip_value(val: f32, unit_prefix: const u8[:], unit_suffix: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let mag = max(0.0, val);
    if unit_prefix.len > 0 {
        let n = min(unit_prefix.len, 32);
        out.append(unit_prefix[0..n]);
    }
    if unit_suffix == "k" {
        let hundredths: u64 = floor(mag * 100.0 + 0.5) as u64;
        let whole = hundredths / 100;
        let frac = hundredths % 100;
        var tmp: u8[..32] = [];
        if frac < 10 {
            format(tmp, whole, ".0", frac, "k");
        } else {
            format(tmp, whole, ".", frac, "k");
        }
        let n = min(tmp.len, 32 - out.len);
        if n > 0 { out.append(tmp[0..n]); }
        return out;
    }
    let rounded: u64 = floor(mag + 0.5) as u64;
    var tmp: u8[..32] = [];
    format(tmp, rounded);
    let n = min(tmp.len, 32 - out.len);
    if n > 0 { out.append(tmp[0..n]); }
    if unit_suffix.len > 0 {
        let ns = min(unit_suffix.len, 32 - out.len);
        if ns > 0 { out.append(unit_suffix[0..ns]); }
    }
    out
}

fn parse_metric_magnitude(txt: const u8[:]) -> f32 {
    var whole: f64 = 0.0;
    var frac: f64 = 0.0;
    var frac_div: f64 = 1.0;
    var seen_dot = false;
    var any_digit = false;
    for ch in txt {
        if ch >= '0' && ch <= '9' {
            any_digit = true;
            let d = (ch - '0') as f64;
            if !seen_dot {
                whole = whole * 10.0 + d;
            } else {
                frac = frac * 10.0 + d;
                frac_div *= 10.0;
            }
        } else if ch == '.' && !seen_dot {
            seen_dot = true;
        }
    }
    if !any_digit { return 0.0; }
    (whole + frac / frac_div) as f32
}

fn channel_filter_scale(channel: const u8[:]) -> f32 {
    if channel == "Online store" || channel == "在线商店" { return 0.48; }
    if channel == "Marketplace" || channel == "应用市场" { return 0.29; }
    if channel == "Wholesale" || channel == "企业批发" { return 0.14; }
    if channel == "Subscriptions" || channel == "订阅续费" { return 0.09; }
    1.0
}

fn product_filter_scale(product: const u8[:]) -> f32 {
    if product == "Annual plan" || product == "年度订阅" { return 0.40; }
    if product == "Team seats" || product == "团队席位" { return 0.25; }
    if product == "Monthly plan" || product == "月度订阅" { return 0.20; }
    if product == "Add-ons" || product == "增值扩展" { return 0.10; }
    1.0
}

fn is_channel_nav_label(lbl: const u8[:]) -> bool {
    lbl == "Online store"
        || lbl == "Marketplace"
        || lbl == "Wholesale"
        || lbl == "Subscriptions"
        || lbl == "在线商店"
        || lbl == "应用市场"
        || lbl == "企业批发"
        || lbl == "订阅续费"
}

fn is_revenue_nav_label(lbl: const u8[:]) -> bool {
    lbl == "Revenue" || lbl == "营收"
}

fn index_for_position(b: kui_ui::Bounds, pos_x: f32, count: i64) -> i64 {
    let w = b.size.width;
    if w <= 4.0 || count < 2 { return -1; }
    let rel = kui_ui::clamp01((pos_x - b.origin.x) / w);
    let idx: i64 = floor(rel * (count - 1) + 0.5) as i64;
    max(0, min(count - 1, idx))
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && pt.x >= b.origin.x && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y && pt.y <= b.origin.y + b.size.height
}

// --- Screen Lifecycle, Builders, Accessors & Mutators ---

fn init_screen(s: AnalyticsScreen&, id: const u8[:], is_standalone: bool = false) {
    s.id_str = id;
    s.standalone = is_standalone;
    s.shell = kui::app_shell_new("analytics-shell", kui::AppShellLayout.Inset)
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_workspace("Acme")
        .app_shell_with_active(1)
        .app_shell_with_side_cards(true)
        .app_shell_with_work_area(false, false);
    set64(s.workspace, "Acme");
    set64(s.user_name, "Alex Morgan");
    set96(s.user_email, "alex@acme.ai");
    s.period = AnalyticsPeriod.Last7Days;
    s.period_menu_open = false;
    s.loading = false;
    s.empty = false;
    s.has_custom_stats = false;
    s.custom_stats.resize(0);
    s.has_custom_breakdown = false;
    s.custom_breakdown.resize(0);
    s.has_custom_products = false;
    s.custom_products.resize(0);
    s.has_custom_channels = false;
    s.custom_channels.resize(0);
    s.selected_stat = -1;
    s.channel_filter.resize(0);
    s.product_filter.resize(0);
    s.hover_channel_day = -1;
    s.hover_sessions_day = -1;
    s.hover_aov_day = -1;
    s.measured_width = 684.0;
    s.last_viewport_w = 0.0;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.saved_report = false;
    s.anim_start = -1.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "analytics") -> AnalyticsScreen {
    var s = AnalyticsScreen {};
    init_screen(s, id, false);
    s
}

fn standalone(id: const u8[:] = "analytics") -> AnalyticsScreen {
    var s = AnalyticsScreen {};
    init_screen(s, id, true);
    s
}

fn with_standalone(s: AnalyticsScreen, is_standalone: bool) -> AnalyticsScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_workspace(s: AnalyticsScreen, workspace: const u8[:]) -> AnalyticsScreen {
    var out = s;
    set64(out.workspace, workspace);
    out.shell = out.shell.app_shell_with_workspace(workspace);
    out
}

fn with_user(s: AnalyticsScreen, name: const u8[:], email: const u8[:]) -> AnalyticsScreen {
    var out = s;
    set64(out.user_name, name);
    set96(out.user_email, email);
    out
}

fn with_period(s: AnalyticsScreen, pr: AnalyticsPeriod) -> AnalyticsScreen {
    var out = s;
    out.period = pr;
    out
}

fn with_loading(s: AnalyticsScreen, loading: bool) -> AnalyticsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AnalyticsScreen, empty: bool) -> AnalyticsScreen {
    var out = s;
    out.empty = empty;
    out
}

fn with_stats(s: AnalyticsScreen, stats: const AnalyticsStat[:]) -> AnalyticsScreen {
    var out = s;
    out.has_custom_stats = true;
    out.custom_stats.resize(0);
    let n = min(stats.len, 8);
    for i in 0..n { out.custom_stats.push(stats[i]); }
    out
}

fn with_breakdown(s: AnalyticsScreen, rows: const AnalyticsBreakdownRow[:]) -> AnalyticsScreen {
    var out = s;
    out.has_custom_breakdown = true;
    out.custom_breakdown.resize(0);
    let n = min(rows.len, 12);
    for i in 0..n { out.custom_breakdown.push(rows[i]); }
    out
}

fn with_products(s: AnalyticsScreen, products: const AnalyticsProduct[:]) -> AnalyticsScreen {
    var out = s;
    out.has_custom_products = true;
    out.custom_products.resize(0);
    let n = min(products.len, 8);
    for i in 0..n { out.custom_products.push(products[i]); }
    out
}

fn with_channels(s: AnalyticsScreen, channels: const AnalyticsChannelSeries[:]) -> AnalyticsScreen {
    var out = s;
    out.has_custom_channels = true;
    out.custom_channels.resize(0);
    let n = min(channels.len, 8);
    for i in 0..n { out.custom_channels.push(channels[i]); }
    out
}

fn clear_events(s: AnalyticsScreen&) {
    s.events.resize(0);
}

fn emit(s: AnalyticsScreen&, ev: AnalyticsEvent) {
    if s.events.len >= 12 {
        var next: AnalyticsEvent[..12] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn period(s: const AnalyticsScreen&) -> AnalyticsPeriod {
    s.period
}

fn channel_filter(s: const AnalyticsScreen&) -> const u8[:] {
    s.channel_filter
}

fn product_filter(s: const AnalyticsScreen&) -> const u8[:] {
    s.product_filter
}

fn set_loading(s: AnalyticsScreen&, loading: bool) {
    s.loading = loading;
    s.anim_start = kui_ui::now_secs();
}

fn set_empty(s: AnalyticsScreen&, empty: bool) {
    s.empty = empty;
}

fn set_period(s: AnalyticsScreen&, pr: AnalyticsPeriod) {
    s.period_menu_open = false;
    if s.period != pr {
        s.period = pr;
        s.emit(AnalyticsEvent.PeriodChanged { period: pr });
    }
}

fn toggle_channel_filter(s: AnalyticsScreen&, ch_label: const u8[:]) {
    if s.channel_filter.len > 0 && s.channel_filter == ch_label {
        s.channel_filter.resize(0);
        if s.shell.active_nav >= 5 {
            s.shell.active_nav = 1;
        }
        s.emit(AnalyticsEvent.FilterChannel { has_channel: false, label: [] });
    } else {
        set64(s.channel_filter, ch_label);
        s.emit(AnalyticsEvent.FilterChannel { has_channel: s.channel_filter.len > 0, label: s.channel_filter });
    }
}

fn toggle_product_filter(s: AnalyticsScreen&, prod_label: const u8[:]) {
    if s.product_filter.len > 0 && s.product_filter == prod_label {
        s.product_filter.resize(0);
        s.emit(AnalyticsEvent.FilterProduct { has_product: false, label: [] });
    } else {
        set64(s.product_filter, prod_label);
        s.emit(AnalyticsEvent.FilterProduct { has_product: s.product_filter.len > 0, label: s.product_filter });
    }
}

fn clear_filters(s: AnalyticsScreen&) {
    s.channel_filter.resize(0);
    s.product_filter.resize(0);
    s.selected_stat = -1;
    s.shell.active_nav = 1;
    s.emit(AnalyticsEvent.FilterChannel { has_channel: false, label: [] });
    s.emit(AnalyticsEvent.FilterProduct { has_product: false, label: [] });
}

fn trigger_toast(s: AnalyticsScreen&, msg: const u8[:]) {
    set128(s.toast_msg, msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn combined_scale(s: const AnalyticsScreen&) -> f32 {
    s.period.scale_factor()
        * channel_filter_scale(s.channel_filter)
        * product_filter_scale(s.product_filter)
}

// --- Effective Data Generators (1:1 Rust Parity) ---

fn effective_stats(s: const AnalyticsScreen&, ui: const kui_ui::Ui&) -> AnalyticsStat[..8] {
    if s.has_custom_stats { return s.custom_stats; }
    let sc = s.combined_scale();
    let gross: u8[..24] = if abs(sc - 1.0) < 0.001 {
        buf24("$96,412")
    } else {
        format_dollars(96412.0 * sc)
    };
    let customers: u8[..24] = if abs(sc - 1.0) < 0.001 {
        buf24("2,847")
    } else {
        let cust_f = max(12.0, floor(2847.0 * pow(sc as f64, 0.82) + 0.5));
        format_int(cust_f as u64)
    };
    let conv: const u8[:] = match s.period {
        Last24Hours => "3.41%",
        Last7Days => "3.24%",
        Last30Days => "3.18%",
        Last90Days => "3.09%",
    };
    let refund: const u8[:] = match s.period {
        Last24Hours => "1.5%",
        Last7Days => "1.8%",
        Last30Days => "1.9%",
        Last90Days => "2.1%",
    };
    let b0: f32[7] = [0.42, 0.56, 0.48, 0.68, 0.62, 0.84, 1.0];
    let b1: f32[7] = [0.50, 0.58, 0.55, 0.66, 0.72, 0.80, 0.94];
    let b2: f32[7] = [0.65, 0.52, 0.70, 0.60, 0.78, 0.74, 0.90];
    let b3: f32[7] = [0.88, 0.78, 0.82, 0.68, 0.64, 0.54, 0.44];
    var out: AnalyticsStat[..8] = [];
    out.push(make_stat(kui::tr(ui, "Gross revenue", "总营收"), gross, "12.5%", b0, AnalyticsGoodDir.Up, true));
    out.push(make_stat(kui::tr(ui, "Active customers", "活跃客户"), customers, "8.2%", b1, AnalyticsGoodDir.Up, true));
    out.push(make_stat(kui::tr(ui, "Conversion", "转化率"), conv, "0.4%", b2, AnalyticsGoodDir.Up, true));
    out.push(make_stat(kui::tr(ui, "Refund rate", "退款率"), refund, "0.3%", b3, AnalyticsGoodDir.Down, false));
    out
}

fn scaled_dollar_label(sc: f32, exact_7d: const u8[:], raw: f32) -> u8[..24] {
    if abs(sc - 1.0) < 0.001 {
        return buf24(exact_7d);
    }
    format_dollars(raw * sc)
}

fn effective_breakdown(s: const AnalyticsScreen&, ui: const kui_ui::Ui&) -> AnalyticsBreakdownRow[..12] {
    if s.has_custom_breakdown { return s.custom_breakdown; }
    let sc = s.combined_scale();
    let sp0: f32[7] = [0.0, 0.4, 0.2, 0.6, 0.4, 0.8, 1.0];
    let sp1: f32[7] = [0.5, 0.0, 1.0, 0.5, 0.0, 0.5, 0.0];
    let sp2: f32[7] = [1.0, 0.67, 0.67, 0.33, 0.33, 0.0, 0.0];
    let sp3: f32[7] = [0.0, 0.33, 0.33, 0.67, 0.33, 0.67, 1.0];
    let sp4: f32[7] = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    let sp5: f32[7] = [0.0, 0.2, 0.2, 0.4, 0.6, 0.6, 1.0];
    var out: AnalyticsBreakdownRow[..12] = [];
    out.push(make_breakdown_row(kui::tr(ui, "Gross sales", "商品总营收额"), scaled_dollar_label(sc, "$104,210", 104210.0), sp0, AnalyticsSparkTone.Up));
    out.push(make_breakdown_row(kui::tr(ui, "Discounts", "折扣减免"), scaled_dollar_label(sc, "−$4,180", -4180.0), sp1, AnalyticsSparkTone.Down));
    out.push(make_breakdown_row(kui::tr(ui, "Refunds", "退款冲销"), scaled_dollar_label(sc, "−$1,734", -1734.0), sp2, AnalyticsSparkTone.Down));
    out.push(make_breakdown_row(kui::tr(ui, "Shipping", "运费收入"), scaled_dollar_label(sc, "$2,940", 2940.0), sp3, AnalyticsSparkTone.Up));
    out.push(make_breakdown_row(kui::tr(ui, "Taxes", "税费代收"), scaled_dollar_label(sc, "$8,316", 8316.0), sp4, AnalyticsSparkTone.Flat));
    out.push(make_breakdown_row(kui::tr(ui, "Net revenue", "净营收"), scaled_dollar_label(sc, "$96,412", 96412.0), sp5, AnalyticsSparkTone.Up));
    out
}

fn effective_products(s: const AnalyticsScreen&, ui: const kui_ui::Ui&) -> AnalyticsProduct[..8] {
    if s.has_custom_products { return s.custom_products; }
    let sc = s.period.scale_factor() * channel_filter_scale(s.channel_filter);
    var out: AnalyticsProduct[..8] = [];
    out.push(make_product(kui::tr(ui, "Annual plan", "年度订阅"), scaled_dollar_label(sc, "$38,400", 38400.0), 100.0));
    out.push(make_product(kui::tr(ui, "Team seats", "团队席位"), scaled_dollar_label(sc, "$24,150", 24150.0), 62.9));
    out.push(make_product(kui::tr(ui, "Monthly plan", "月度订阅"), scaled_dollar_label(sc, "$18,920", 18920.0), 49.3));
    out.push(make_product(kui::tr(ui, "Add-ons", "增值扩展"), scaled_dollar_label(sc, "$9,640", 9640.0), 25.1));
    out
}

fn scaled_series_7(vals: const f32[:], prod_scale: f32) -> f32[..12] {
    var out: f32[..12] = [];
    let n = min(vals.len, 12);
    for i in 0..n { out.push(vals[i] * prod_scale); }
    out
}

fn effective_channels(s: const AnalyticsScreen&, ui: const kui_ui::Ui&) -> AnalyticsChannelSeries[..8] {
    if s.has_custom_channels { return s.custom_channels; }
    let prod_scale = product_filter_scale(s.product_filter);
    let s0: f32[7] = [4.20, 4.70, 3.90, 4.60, 5.40, 5.10, 5.90];
    let s1: f32[7] = [3.60, 3.30, 4.40, 4.80, 4.00, 4.50, 4.20];
    let s2: f32[7] = [1.80, 2.30, 2.00, 1.50, 2.40, 2.20, 2.70];
    let s3: f32[7] = [1.20, 1.10, 1.70, 2.10, 1.60, 1.30, 1.50];
    var out: AnalyticsChannelSeries[..8] = [];
    out.push(make_channel_series("online-store", kui::tr(ui, "Online store", "在线商店"), scaled_series_7(s0, prod_scale)));
    out.push(make_channel_series("marketplace", kui::tr(ui, "Marketplace", "应用市场"), scaled_series_7(s1, prod_scale)));
    out.push(make_channel_series("wholesale", kui::tr(ui, "Wholesale", "企业批发"), scaled_series_7(s2, prod_scale)));
    out.push(make_channel_series("subscriptions", kui::tr(ui, "Subscriptions", "订阅续费"), scaled_series_7(s3, prod_scale)));
    out
}

// --- Sidebar Navigation Items & Groups ---

fn build_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "revenue", label: kui::tr(ui, "Revenue", "营收"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "invoices", label: kui::tr(ui, "Invoices", "账单发票"), icon: kui::ProIcon.PageDoc, badge: "12" },
        kui::ShellNavItem { id: "payouts", label: kui::tr(ui, "Payouts", "结算打款"), icon: kui::ProIcon.CreditCard, badge: "" },
        kui::ShellNavItem { id: "customers", label: kui::tr(ui, "Customers", "客户"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "online-store", label: kui::tr(ui, "Online store", "在线商店"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "marketplace", label: kui::tr(ui, "Marketplace", "应用市场"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "wholesale", label: kui::tr(ui, "Wholesale", "企业批发"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "subscriptions", label: kui::tr(ui, "Subscriptions", "订阅续费"), icon: kui::ProIcon.Refresh, badge: "" },
    ]
}

fn build_nav_groups(ui: const kui_ui::Ui&) -> kui::ShellNavGroup[2] {
    [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Channels", "渠道"), start_idx: 5, count: 4 },
    ]
}

// Handle sidebar/command navigation label (clicking active channel again clears filter -> Revenue).
// Returns true if the channel filter was cleared so caller can keep shell.active_nav synced to 1.
fn apply_nav_label(s: AnalyticsScreen&, nav_label: const u8[:]) -> bool {
    var reset_to_revenue = false;
    if is_channel_nav_label(nav_label) {
        if s.channel_filter.len > 0 && s.channel_filter == nav_label {
            s.channel_filter.resize(0);
            s.shell.active_nav = 1;
            reset_to_revenue = true;
            s.emit(AnalyticsEvent.FilterChannel { has_channel: false, label: [] });
        } else {
            set64(s.channel_filter, nav_label);
            s.emit(AnalyticsEvent.FilterChannel { has_channel: true, label: s.channel_filter });
        }
    } else if is_revenue_nav_label(nav_label) {
        s.channel_filter.resize(0);
        s.emit(AnalyticsEvent.FilterChannel { has_channel: false, label: [] });
    }
    s.emit(AnalyticsEvent.Navigate { label: buf64(nav_label) });
    reset_to_revenue
}

// --- Input & Interaction Update (runs before render_page) ---

fn update(
    s: AnalyticsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    shell_base: u64,
    nav_items: const kui::ShellNavItem[:],
) -> bool, bool {
    if s.anim_start < 0.0 {
        s.anim_start = kui_ui::now_secs();
    }

    // Expire finished toast so stale messages never linger
    if s.toast_msg.len > 0 {
        let now = kui_ui::now_secs();
        let hover = ui.is_hovered(key(base, "toast"));
        let ref_t = if hover && s.toast_timer.hover_start >= 0.0 { s.toast_timer.hover_start } else { now };
        let age = max(0.0, (ref_t - s.toast_timer.started - s.toast_timer.paused) as f32);
        if age >= 2.60 {
            s.toast_msg.resize(0);
        }
    }

    var nav_handled_pre = false;
    var force_revenue_nav = false;
    if !s.standalone {
        for ni in 0..nav_items.len {
            let sid = kui_ui::eid_index(shell_base, 100 + ni);
            let cid = kui_ui::eid_index(shell_base, 350 + ni);
            if ui.was_clicked(sid) || ui.was_clicked(cid) {
                force_revenue_nav = s.apply_nav_label(nav_items[ni].label);
                nav_handled_pre = true;
                break;
            }
        }
    }

    let shell_overlay_open = !s.standalone
        && (s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open);

    // 1. Period dropdown menu clicks & outside-click scrim
    let period_btn_eid = key(base, "period-btn");
    let period_scrim_eid = key(base, "period-scrim");
    let period_opt_base = key(base, "period-opt");
    var period_handled = false;
    if s.period_menu_open {
        let periods = period_all();
        for oi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(period_opt_base, oi)) {
                s.set_period(periods[oi]);
                period_handled = true;
                break;
            }
        }
        if !period_handled && ui.was_clicked(period_scrim_eid) {
            s.period_menu_open = false;
            period_handled = true;
        }
    }
    if !period_handled && ui.was_clicked(period_btn_eid) {
        s.period_menu_open = !s.period_menu_open;
    }

    // 2. Header filter clear pills & Export / Save report buttons
    if s.channel_filter.len > 0 && ui.was_clicked(key(base, "clear-channel-pill")) {
        s.channel_filter.resize(0);
        s.shell.active_nav = 1;
        s.emit(AnalyticsEvent.FilterChannel { has_channel: false, label: [] });
    }
    if s.product_filter.len > 0 && ui.was_clicked(key(base, "clear-product-pill")) {
        s.product_filter.resize(0);
        s.emit(AnalyticsEvent.FilterProduct { has_product: false, label: [] });
    }
    if ui.was_clicked(key(base, "export-btn")) {
        let msg = str(kui::tr(ui, "Exported", "已导出"), " revenue-", s.period.slug(), ".csv");
        s.trigger_toast(msg);
        s.emit(AnalyticsEvent.Export);
    }
    if ui.was_clicked(key(base, "save-report-btn")) {
        s.saved_report = true;
        s.trigger_toast(kui::tr(ui, "Saved to workspace reports", "已保存至工作区报表"));
        s.emit(AnalyticsEvent.SaveReport);
    }

    // 3. Empty state "Connect store" CTA
    if s.empty {
        if ui.was_clicked(key(base, "connect-store-btn")) {
            s.empty = false;
            s.emit(AnalyticsEvent.ConnectStore);
        }
    } else if !s.loading {
        // 4. KPI stat cards selection toggle
        let stats = s.effective_stats(ui);
        let stat_base = key(base, "stat");
        for si in 0..stats.len {
            if ui.was_clicked(kui_ui::eid_index(stat_base, si)) {
                if s.selected_stat == si {
                    s.selected_stat = -1;
                    s.emit(AnalyticsEvent.SelectStat { has_stat: false, index: -1 });
                } else {
                    s.selected_stat = si;
                    s.emit(AnalyticsEvent.SelectStat { has_stat: true, index: si });
                }
                break;
            }
        }

        // 5. Channel legend chip clicks
        let channels = s.effective_channels(ui);
        let ch_leg_base = key(base, "ch-leg");
        for ci in 0..channels.len {
            let chip_eid = kui_ui::eid_child(ch_leg_base, channels[ci].id);
            if ui.was_clicked(chip_eid) {
                s.toggle_channel_filter(channels[ci].label);
                break;
            }
        }

        // 6. Top product bar clicks
        let products = s.effective_products(ui);
        let prod_base = key(base, "product");
        for pi in 0..products.len {
            if ui.was_clicked(kui_ui::eid_index(prod_base, pi)) {
                s.toggle_product_filter(products[pi].label);
                break;
            }
        }

        // 7. Interactive hover & click-focus scrubbing across all 3 charts
        let plot_ch_eid = key(base, "plot-channels");
        let plot_sess_eid = key(base, "plot-sessions");
        let plot_aov_eid = key(base, "plot-aov");
        let ch_b = ui.bounds_of(plot_ch_eid);
        let sess_b = ui.bounds_of(plot_sess_eid);
        let aov_b = ui.bounds_of(plot_aov_eid);

        if !s.period_menu_open && !shell_overlay_open {
            if ui.was_clicked(plot_ch_eid) {
                ui.set_focus(plot_ch_eid, false);
                let idx = index_for_position(ch_b, ui.mouse_pos.x, 7);
                if idx >= 0 { s.hover_channel_day = idx; }
            } else if ui.was_clicked(plot_sess_eid) {
                ui.set_focus(plot_sess_eid, false);
                let idx = index_for_position(sess_b, ui.mouse_pos.x, 7);
                if idx >= 0 { s.hover_sessions_day = idx; }
            } else if ui.was_clicked(plot_aov_eid) {
                ui.set_focus(plot_aov_eid, false);
                let idx = index_for_position(aov_b, ui.mouse_pos.x, 7);
                if idx >= 0 { s.hover_aov_day = idx; }
            }

            if ui.has_mouse_move() {
                if ui.is_hovered(plot_ch_eid) || (ui.hovered_eid == 0 && point_in_bounds(ch_b, ui.mouse_pos)) {
                    s.hover_channel_day = index_for_position(ch_b, ui.mouse_pos.x, 7);
                } else {
                    s.hover_channel_day = -1;
                }
                if ui.is_hovered(plot_sess_eid) || (ui.hovered_eid == 0 && point_in_bounds(sess_b, ui.mouse_pos)) {
                    s.hover_sessions_day = index_for_position(sess_b, ui.mouse_pos.x, 7);
                } else {
                    s.hover_sessions_day = -1;
                }
                if ui.is_hovered(plot_aov_eid) || (ui.hovered_eid == 0 && point_in_bounds(aov_b, ui.mouse_pos)) {
                    s.hover_aov_day = index_for_position(aov_b, ui.mouse_pos.x, 7);
                } else {
                    s.hover_aov_day = -1;
                }
            }
        }
    }

    // 8. Keyboard shortcuts (1/2/3/4 period switch, Escape dismiss/clear, Left/Right chart scrub)
    if !shell_overlay_open {
        let plot_ch_eid = key(base, "plot-channels");
        let plot_sess_eid = key(base, "plot-sessions");
        let plot_aov_eid = key(base, "plot-aov");
        for i in 0..ui.events.len {
            let ev = ui.events[i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if !ev.ctrl && !ev.meta && !ev.alt {
                    if k == "1" {
                        s.set_period(AnalyticsPeriod.Last24Hours);
                    } else if k == "2" {
                        s.set_period(AnalyticsPeriod.Last7Days);
                    } else if k == "3" {
                        s.set_period(AnalyticsPeriod.Last30Days);
                    } else if k == "4" {
                        s.set_period(AnalyticsPeriod.Last90Days);
                    } else if k == "Left" || k == "ArrowLeft" || k == "left" {
                        if ui.is_focused(plot_ch_eid) || (!ui.is_focused(plot_sess_eid) && !ui.is_focused(plot_aov_eid) && s.hover_channel_day >= 0) {
                            let cur = if s.hover_channel_day >= 0 { s.hover_channel_day } else { 0 };
                            s.hover_channel_day = max(0, cur - 1);
                        } else if ui.is_focused(plot_sess_eid) || (!ui.is_focused(plot_aov_eid) && s.hover_sessions_day >= 0) {
                            let cur = if s.hover_sessions_day >= 0 { s.hover_sessions_day } else { 0 };
                            s.hover_sessions_day = max(0, cur - 1);
                        } else if ui.is_focused(plot_aov_eid) || s.hover_aov_day >= 0 {
                            let cur = if s.hover_aov_day >= 0 { s.hover_aov_day } else { 0 };
                            s.hover_aov_day = max(0, cur - 1);
                        }
                    } else if k == "Right" || k == "ArrowRight" || k == "right" {
                        if ui.is_focused(plot_ch_eid) || (!ui.is_focused(plot_sess_eid) && !ui.is_focused(plot_aov_eid) && s.hover_channel_day >= 0) {
                            let cur = if s.hover_channel_day >= 0 { s.hover_channel_day } else { 0 };
                            s.hover_channel_day = min(6, cur + 1);
                        } else if ui.is_focused(plot_sess_eid) || (!ui.is_focused(plot_aov_eid) && s.hover_sessions_day >= 0) {
                            let cur = if s.hover_sessions_day >= 0 { s.hover_sessions_day } else { 0 };
                            s.hover_sessions_day = min(6, cur + 1);
                        } else if ui.is_focused(plot_aov_eid) || s.hover_aov_day >= 0 {
                            let cur = if s.hover_aov_day >= 0 { s.hover_aov_day } else { 0 };
                            s.hover_aov_day = min(6, cur + 1);
                        }
                    } else if k == "Escape" || k == "escape" {
                        s.period_menu_open = false;
                        s.toast_msg.resize(0);
                        s.toast_timer.started = -10.0;
                        s.hover_channel_day = -1;
                        s.hover_sessions_day = -1;
                        s.hover_aov_day = -1;
                        if s.channel_filter.len > 0 || s.product_filter.len > 0 || s.selected_stat >= 0 {
                            s.clear_filters();
                        }
                    }
                }
            } else if ev.kind == kui_ui::UiEventKind.TextInput {
                if ev.codepoint == '1' {
                    s.set_period(AnalyticsPeriod.Last24Hours);
                } else if ev.codepoint == '2' {
                    s.set_period(AnalyticsPeriod.Last7Days);
                } else if ev.codepoint == '3' {
                    s.set_period(AnalyticsPeriod.Last30Days);
                } else if ev.codepoint == '4' {
                    s.set_period(AnalyticsPeriod.Last90Days);
                }
            }
        }
    }

    return nav_handled_pre, force_revenue_nav;
}

// --- Extracted Visual & Chart Builders (Compiler-Safe) ---

fn analytics_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    height_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let small = height_px <= 29.0;
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label_txt)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    if has_icon {
        el = el.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    el.child(
        kui_ui::text_el(ui, label_txt)
            .text_size(fs)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    )
}

fn render_delta_pill(
    ui: kui_ui::Ui&,
    delta: const u8[:],
    up: bool,
    good_outcome: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bg_c = if good_outcome { p.green_soft } else { p.red_soft };
    let fg_c = if good_outcome { p.green_ink } else { p.red_ink };
    let tri = if up { TRIANGLE_UP_SVG } else { TRIANGLE_DOWN_SVG };
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(5.5)
        .rounded(5.0)
        .bg(bg_c)
        .flex_none()
        .flex_shrink_0()
        .flex_row()
        .items_center()
        .gap(3.5)
        .child(kui::pro_svg(ui, tri, 7.0, 8.0, fg_c))
        .child(
            kui_ui::text_el(ui, delta)
                .text_size(11.5)
                .font_medium()
                .text_color(fg_c)
                .whitespace_nowrap(),
        )
}

fn render_mini_bars(
    ui: kui_ui::Ui&,
    card_eid: u64,
    bars: const f32[:],
    active: bool,
    compact: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bar_color = if active {
        p.blue
    } else if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.26)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.22)
    };
    let max_bar_h: f32 = if compact { 16.0 } else { 20.0 };
    let bar_w: f32 = if compact { 3.5 } else { 4.5 };
    let bar_base = kui_ui::eid_child(card_eid, "bar");
    var row = kui_ui::div(ui)
        .w(if compact { 44.0 } else { 62.0 })
        .h(if compact { 18.0 } else { 22.0 })
        .flex_none()
        .flex_shrink_0()
        .flex_row()
        .items_end()
        .justify_between()
        .gap(if compact { 2.5 } else { 4.0 });
    for bi in 0..bars.len {
        let raw_v = bars[bi];
        let target: f32 = if active {
            max(0.14, min(1.0, raw_v * 1.08))
        } else {
            max(0.12, min(1.0, raw_v))
        };
        let anim_v = kui::pro_spring_f32(ui, kui_ui::eid_index(bar_base, bi), target, 0.28);
        let h_px = max(3.0, floor(anim_v * max_bar_h + 0.5));
        row = row.child(kui_ui::div(ui).w(bar_w).h(h_px).rounded(2.0).bg(bar_color));
    }
    row
}

fn render_stat_card(
    ui: kui_ui::Ui&,
    card_eid: u64,
    stat: AnalyticsStat,
    is_sel: bool,
    is_dim: bool,
    stats_cols_2: bool,
    compact_kpi: bool,
    kpi_font: f32,
    kpi_lh: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = ui.is_hovered(card_eid);
    let mini_bars = render_mini_bars(ui, card_eid, stat.bars, is_sel, compact_kpi, p);
    let aria = str(stat.label, ": ", stat.value);
    var card = kui_ui::div(ui)
        .id_u64(card_eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .flex_1()
        .min_w(if stats_cols_2 { 140.0 } else { 128.0 })
        .overflow_hidden()
        .p(if compact_kpi { 12.0 } else { 16.0 })
        .pt(if compact_kpi { 11.0 } else { 14.0 })
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(if is_sel { p.blue } else if hov { p.line_strong } else { p.line })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .justify_between()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, stat.label)
                        .text_size(if compact_kpi { 12.5 } else { 13.0 })
                        .line_height(18.0)
                        .text_color(p.text)
                        .truncate(),
                )
                .child(
                    kui_ui::text_el(ui, stat.value)
                        .mt(2.0)
                        .text_size(kpi_font)
                        .line_height(kpi_lh)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(2.0)
                .w_full()
                .flex_row()
                .items_end()
                .justify_between()
                .gap(6.0)
                .child(render_delta_pill(ui, stat.delta, stat.up, stat.is_good(), p))
                .child(mini_bars),
        );
    if is_dim && !hov {
        card = card.opacity(0.52);
    }
    card
}

fn render_sparkline(
    ui: kui_ui::Ui&,
    pts: const f32[:],
    tone: AnalyticsSparkTone,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w: f32 = 40.0;
    let h: f32 = 14.0;
    let ypad: f32 = 1.5;
    let stroke = match tone {
        Up => if p.dark { p.green } else { p.green_ink },
        Down => p.red,
        Flat => p.faint,
    };
    if pts.len >= 2 {
        let denom: f32 = max(1.0, (pts.len - 1) as f32);
        pb.reset();
        for i in 0..pts.len {
            let tx: f32 = i / denom;
            let ty: f32 = 1.0 - kui_ui::clamp01(pts[i]);
            let pt = kui_ui::point(tx * w, ypad + ty * (h - 2.0 * ypad));
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.5, stroke, false);
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_breakdown_row(
    ui: kui_ui::Ui&,
    bar_eid: u64,
    idx: i64,
    item: AnalyticsBreakdownRow,
    bd_frac: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bd_bar_color = match item.tone {
        Up => if p.dark { p.green } else { p.green_ink },
        Down => p.red,
        Flat => p.blue,
    };
    var row = kui_ui::div(ui)
        .h(38.0)
        .px_pad(6.0)
        .rounded(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, item.label)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::div(ui)
                .w(30.0)
                .flex_none()
                .child(kui::pro_spring_bar_keyed(ui, bar_eid, bd_frac, bd_bar_color, p.chip, 4.0, 2.0)),
        )
        .child(
            kui_ui::text_el(ui, item.value)
                .flex_none()
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(render_sparkline(ui, item.spark, item.tone, p));
    if (idx % 2) == 1 {
        row = row.bg(p.hover);
    }
    row
}

fn render_product_row(
    ui: kui_ui::Ui&,
    row_eid: u64,
    bar_eid: u64,
    prod: AnalyticsProduct,
    is_filtered: bool,
    is_dimmed: bool,
    bar_fill: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let frac = max(0.04, min(1.0, prod.share / 100.0));
    let bar_frac = if is_dimmed { max(0.04, min(1.0, frac * 0.65)) } else { frac };
    var lbl_el = kui_ui::text_el(ui, prod.label)
        .min_w_0()
        .truncate()
        .text_size(13.0)
        .text_color(if is_filtered { p.ink } else { p.muted });
    if is_filtered {
        lbl_el = lbl_el.font_medium();
    }
    var row = kui_ui::div(ui)
        .id_u64(row_eid)
        .role(kgpui::Role.Button)
        .aria_label(prod.label)
        .tab_index(0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .gap(7.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(lbl_el)
                .child(
                    kui_ui::text_el(ui, prod.value)
                        .flex_none()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        )
        .child(kui::pro_spring_bar_keyed(ui, bar_eid, bar_frac, bar_fill, p.chip, 6.0, 3.0));
    let hov = ui.is_hovered(row_eid);
    if is_dimmed && !hov {
        row = row.opacity(0.45);
    }
    row
}

fn render_legend_chip(
    ui: kui_ui::Ui&,
    chip_eid: u64,
    lbl: const u8[:],
    dot_c: kgpui::Hsla,
    is_active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var chip = kui_ui::div(ui)
        .id_u64(chip_eid)
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(0)
        .relative()
        .px_pad(5.0)
        .py_pad(2.0)
        .rounded(5.0)
        .bg(if is_active && !pill_ready { p.chip_hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot_c))
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .text_color(if is_active { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );
    if !is_active {
        chip = chip.hover_bg(p.hover);
    }
    chip
}

fn render_channel_legend_strip(
    ui: kui_ui::Ui&,
    strip_eid: u64,
    leg_base: u64,
    active_leg_eid: u64,
    leg_pill_ready: bool,
    channel_filter: const u8[:],
    channels: const AnalyticsChannelSeries[:],
    channel_colors: const kgpui::Hsla[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var legend_chips = kui_ui::div(ui)
        .id_u64(strip_eid)
        .relative()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0);
    if active_leg_eid != 0 {
        legend_chips = legend_chips.child(kui::pro_pill_indicator(
            ui,
            strip_eid,
            active_leg_eid,
            5.0,
            p.chip_hover,
            kgpui::transparent_black(),
            false,
        ));
    }
    var ci: i64 = 0;
    while ci < channels.len {
        let ch = channels[ci];
        let chip_eid = kui_ui::eid_child(leg_base, ch.id);
        let is_act = channel_filter.len > 0 && channel_filter == ch.label;
        legend_chips = legend_chips.child(render_legend_chip(
            ui,
            chip_eid,
            ch.label,
            channel_colors[ci % 4],
            is_act,
            leg_pill_ready,
            p,
        ));
        ci += 1;
    }
    legend_chips
}

fn render_tooltip_series_row(
    ui: kui_ui::Ui&,
    name: const u8[:],
    swatch: kgpui::Hsla,
    formatted: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(swatch).flex_none())
                .child(kui_ui::text_el(ui, name).text_size(11.5).text_color(p.text).whitespace_nowrap()),
        )
        .child(
            kui_ui::text_el(ui, formatted)
                .text_size(11.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
}

fn render_multiline_chart(
    ui: kui_ui::Ui&,
    base: u64,
    spec: MultiLineSpec,
    p: kui::ProPalette,
) -> kui_ui::El {
    let plot_eid = match spec.chart {
        Channels => key(base, "plot-channels"),
        Sessions => key(base, "plot-sessions"),
        Aov => key(base, "plot-aov"),
    };
    let count: i64 = 7;
    let pw = max(40.0, spec.plot_w);
    let ph = max(40.0, spec.height);
    let max_y = max(0.001, spec.max_y);

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 3 horizontal grid hairlines (top, middle, bottom)
    for gi in 0..3 {
        let step: f32 = gi * 0.5;
        let gy = 0.5 + step * (ph - 1.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(pw, gy));
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    // Series polylines
    for si in 0..spec.series.len {
        let ser = spec.series[si];
        if ser.values.len < 2 { continue; }
        let denom: f32 = max(1.0, (ser.values.len - 1) as f32);
        let col = if ser.dimmed { ser.color.opacity(0.22) } else { ser.color };
        pb.reset();
        for i in 0..ser.values.len {
            let tx: f32 = i / denom;
            let ty: f32 = 1.0 - max(0.02, min(0.985, ser.values[i] / max_y));
            let pt = kui_ui::point(tx * pw, ty * ph);
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.6, col, false);
    }

    // Hover vertical guide & ring dots
    if spec.hover_idx >= 0 && spec.hover_idx < count {
        let tx: f32 = spec.hover_idx / max(1.0, (count - 1) as f32);
        let gx = max(1.0, min(pw - 1.0, tx * pw));
        pb.reset();
        pb.move_to(kui_ui::point(gx, 0.0));
        pb.line_to(kui_ui::point(gx, ph));
        pb.stroke_into(dl, 1.0, p.line_strong, false);

        for si in 0..spec.series.len {
            let ser = spec.series[si];
            if ser.dimmed { continue; }
            if spec.hover_idx < ser.values.len {
                let v = ser.values[spec.hover_idx];
                let ty: f32 = 1.0 - max(0.02, min(0.985, v / max_y));
                let gy = ty * ph;
                pb.reset();
                pb.add_circle(gx, gy, 5.0, 16);
                pb.fill_into(dl, p.card);
                pb.reset();
                pb.add_circle(gx, gy, 3.5, 16);
                pb.fill_into(dl, ser.color);
            }
        }
    }

    let plot_canvas = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, pw, ph, dl.vertices));

    var plot_box = kui_ui::div(ui)
        .id_u64(plot_eid)
        .role(kgpui::Role.Region)
        .aria_label(spec.aria)
        .tab_index(0)
        .relative()
        .flex_1()
        .min_w_0()
        .h(ph)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(plot_canvas);

    // Floating multi-series tooltip overlay when hovering/scrubbing
    if spec.hover_idx >= 0 && spec.hover_idx < count {
        let date_lbl = spec.x_labels[spec.hover_idx];
        let on_right = (spec.hover_idx * 2) < count;
        var list = kui_ui::div(ui)
            .mt(4.0)
            .pt(4.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(2.0);
        for si in 0..spec.series.len {
            let ser = spec.series[si];
            if ser.dimmed { continue; }
            if spec.hover_idx < ser.values.len {
                let val_txt = format_tooltip_value(ser.values[spec.hover_idx], spec.unit_prefix, spec.unit_suffix);
                list = list.child(render_tooltip_series_row(ui, ser.name, ser.color, val_txt, p));
            }
        }
        let pop_bg = if p.dark { kui_ui::rgb(0x252527) } else { kui_ui::rgb(0xffffff) };
        var pop = kui_ui::div(ui)
            .absolute()
            .top(2.0)
            .min_w(154.0)
            .px_pad(10.0)
            .py_pad(6.0)
            .rounded(10.0)
            .bg(pop_bg)
            .border_1()
            .border_color(p.line_strong)
            .shadow_sm()
            .flex_col()
            .child(
                kui_ui::text_el(ui, date_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap(),
            )
            .child(list);
        if on_right {
            pop = pop.right(8.0);
        } else {
            pop = pop.left(8.0);
        }
        plot_box = plot_box.child(pop);
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .h(ph)
                        .flex_none()
                        .flex_col()
                        .justify_between()
                        .items_end()
                        .child(kui_ui::text_el(ui, spec.y_ticks[0]).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, spec.y_ticks[1]).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, spec.y_ticks[2]).text_size(11.0).line_height(14.0).text_color(p.muted).whitespace_nowrap()),
                )
                .child(plot_box),
        )
        .child(
            kui_ui::div(ui)
                .pl(30.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, spec.x_labels[0]).text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, spec.x_labels[3]).text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, spec.x_labels[6]).text_size(11.0).line_height(16.0).text_color(p.muted).whitespace_nowrap()),
        )
}

// --- Loading Skeleton Content (1:1 Rust Parity) ---

fn render_loading_stat_card(
    ui: kui_ui::Ui&,
    label_txt: const u8[:],
    phase: f32,
    stats_cols_2: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w(if stats_cols_2 { 140.0 } else { 128.0 })
        .p(16.0)
        .pt(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_end()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, label_txt).text_size(13.0).text_color(p.text).truncate())
                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 24.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 58.0, 20.0, 5.0, phase)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 66.0, 22.0, 4.0, phase))
}

fn render_loading_bd_row(ui: kui_ui::Ui&, idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .h(38.0)
        .px_pad(8.0)
        .rounded(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 13.0, 4.0, phase))
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 13.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 40.0, 12.0, 4.0, phase)),
        );
    if (idx % 2) == 1 {
        row = row.bg(p.hover);
    }
    row
}

fn render_loading_prod_row(ui: kui_ui::Ui&, bar_w: f32, phase: f32) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(7.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 13.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 13.0, 4.0, phase)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 6.0, 3.0, phase))
}

fn render_mini_chart_skel(
    ui: kui_ui::Ui&,
    title: const u8[:],
    phase: f32,
    stack_bottom: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(16.0)
                .pt(14.0)
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, title).text_size(13.0).text_color(p.text).truncate())
                .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 24.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 20.0, 5.0, phase))
                .child(
                    kui_ui::div(ui)
                        .mt(8.0)
                        .w_full()
                        .h(116.0)
                        .rounded(6.0)
                        .bg(p.chip_hover.opacity(0.45)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 13.0, 4.0, phase)),
        );
    if stack_bottom {
        card = card.w_full().flex_none();
    } else {
        card = card.flex_1().min_w_0();
    }
    card
}

fn render_loading_content(
    s: const AnalyticsScreen&,
    ui: kui_ui::Ui&,
    phase: f32,
    main_w: f32,
    stats_cols_2: bool,
    stack_main: bool,
    stack_bottom: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let stats = s.effective_stats(ui);
    var stats_grid = kui_ui::div(ui).w_full();
    if stats_cols_2 {
        var col = kui_ui::div(ui).w_full().flex_col().gap(12.0);
        var r1 = kui_ui::div(ui).w_full().flex_row().gap(12.0);
        var r2 = kui_ui::div(ui).w_full().flex_row().gap(12.0);
        for si in 0..stats.len {
            let c = render_loading_stat_card(ui, stats[si].label, phase, true, p);
            if si < 2 { r1 = r1.child(c); } else { r2 = r2.child(c); }
        }
        col = col.child(r1);
        if stats.len > 2 { col = col.child(r2); }
        stats_grid = col;
    } else {
        var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
        for si in 0..stats.len {
            row = row.child(render_loading_stat_card(ui, stats[si].label, phase, false, p));
        }
        stats_grid = row;
    }

    var main_chart_skel = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(16.0)
                .pt(14.0)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue by channel", "各渠道营收")).text_size(13.0).text_color(p.text))
                .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 26.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 64.0, 20.0, 5.0, phase))
                .child(
                    kui_ui::div(ui)
                        .mt(8.0)
                        .w_full()
                        .h(184.0)
                        .rounded(6.0)
                        .bg(p.chip_hover.opacity(0.45)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(10.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 14.0, 4.0, phase)),
        );
    if stack_main {
        main_chart_skel = main_chart_skel.w_full().flex_none();
    } else {
        main_chart_skel = main_chart_skel.flex_1().min_w_0();
    }

    var bd_rows = kui_ui::div(ui).mt(12.0).flex_col().gap(4.0);
    for idx in 0..6 {
        bd_rows = bd_rows.child(render_loading_bd_row(ui, idx, phase, p));
    }

    let bd_skel_w: f32 = if main_w >= 840.0 { 340.0 } else if main_w >= 640.0 { 286.0 } else { 258.0 };
    var breakdown_skel = kui_ui::div(ui)
        .p(16.0)
        .pt(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue breakdown", "营收构成")).text_size(12.5).text_color(p.muted))
        .child(bd_rows);
    if stack_main {
        breakdown_skel = breakdown_skel.w_full().flex_none();
    } else {
        breakdown_skel = breakdown_skel.w(bd_skel_w).flex_none();
    }

    let prod_ws: f32[4] = [180.0, 130.0, 98.0, 56.0];
    let prod_max_w: f32 = if stack_bottom {
        max(60.0, main_w - 64.0)
    } else {
        max(60.0, (main_w - 56.0) / 3.0 - 36.0)
    };
    var products_skel = kui_ui::div(ui)
        .p(16.0)
        .pt(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .gap(14.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Top products", "热门产品")).text_size(12.5).text_color(p.muted));
    for pi in 0..4 {
        products_skel = products_skel.child(render_loading_prod_row(ui, min(prod_ws[pi], prod_max_w), phase));
    }
    if stack_bottom {
        products_skel = products_skel.w_full().flex_none();
    } else {
        products_skel = products_skel.flex_1().min_w_0();
    }

    let mid_row = if stack_main {
        kui_ui::div(ui).w_full().flex_col().gap(12.0).child(main_chart_skel).child(breakdown_skel)
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(12.0).child(main_chart_skel).child(breakdown_skel)
    };

    let sess_skel = render_mini_chart_skel(ui, kui::tr(ui, "Sessions over time", "会话趋势"), phase, stack_bottom, p);
    let aov_skel = render_mini_chart_skel(ui, kui::tr(ui, "Average order value", "客单价趋势"), phase, stack_bottom, p);
    let bot_row = if stack_bottom {
        kui_ui::div(ui).w_full().flex_col().gap(12.0).child(products_skel).child(sess_skel).child(aov_skel)
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(12.0).child(products_skel).child(sess_skel).child(aov_skel)
    };

    kui_ui::div(ui)
        .w_full()
        .flex_none()
        .px_pad(16.0)
        .pb(16.0)
        .flex_col()
        .gap(12.0)
        .child(stats_grid)
        .child(mid_row)
        .child(bot_row)
}

// --- Period Popover Menu Item Builder ---

fn render_period_menu_item(
    ui: kui_ui::Ui&,
    opt_eid: u64,
    interactive: bool,
    pr: AnalyticsPeriod,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = pr.label(ui);
    var txt_el = kui_ui::text_el(ui, lbl)
        .text_size(13.0)
        .text_color(if active { p.ink } else { p.text })
        .whitespace_nowrap();
    if active {
        txt_el = txt_el.font_medium();
    }
    var item = kui_ui::div(ui)
        .role(kgpui::Role.MenuItem)
        .aria_label(lbl)
        .tab_index(0)
        .relative()
        .h(32.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(txt_el);
    if interactive {
        item = item.id_u64(opt_eid);
    }
    if !active {
        item = item.hover_bg(p.hover);
    }
    if active {
        item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
    }
    item
}

// --- Main Page Render ---

fn render_page(
    s: AnalyticsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    fallback_w: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion() || ui.reduced_motion;

    // Shimmer phase when loading (frozen when reduced_motion)
    var phase: f32 = 0.35;
    if s.loading && !reduced {
        ui.request_animation_frame();
        let dt = max(0.0, (kui_ui::now_secs() - s.anim_start) as f32) * 0.9;
        phase = dt - floor(dt);
    }

    // Container-measured width with viewport-change reset so responsive tests adapt in 1 frame
    let page_eid = key(base, "page");
    let measured_b = ui.bounds_of(page_eid);
    let viewport_changed = abs(ui.viewport_w - s.last_viewport_w) > 0.5;
    let main_w: f32 = if !viewport_changed && measured_b.size.width > 10.0 {
        measured_b.size.width
    } else {
        fallback_w
    };
    if abs(s.measured_width - main_w) > 1.0 && !viewport_changed && measured_b.size.width > 10.0 {
        ui.request_animation_frame();
    }
    s.measured_width = main_w;
    s.last_viewport_w = ui.viewport_w;

    // Exact 6 container-measured breakpoints from analytics.rs
    let compact_head = main_w < 460.0;
    let compact_kpi = main_w < 820.0;
    let stats_cols_2 = main_w < 540.0;
    let stack_main = main_w < 600.0;
    let stack_bottom = main_w < 580.0;
    let kpi_font: f32 = if main_w < 760.0 { 21.0 } else { 24.0 };
    let kpi_lh: f32 = if main_w < 760.0 { 27.0 } else { 32.0 };
    let bd_card_w: f32 = if main_w >= 840.0 { 340.0 } else if main_w >= 640.0 { 286.0 } else { 258.0 };

    // Sticky top header (48px)
    var filter_pills = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if s.channel_filter.len > 0 {
        filter_pills = filter_pills.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-channel-pill"))
                .role(kgpui::Role.Button)
                .aria_label(s.channel_filter)
                .tab_index(0)
                .h(22.0)
                .px_pad(8.0)
                .rounded_full()
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, s.channel_filter)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.blue)
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.blue)),
        );
    }
    if s.product_filter.len > 0 {
        filter_pills = filter_pills.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-product-pill"))
                .role(kgpui::Role.Button)
                .aria_label(s.product_filter)
                .tab_index(0)
                .h(22.0)
                .px_pad(8.0)
                .rounded_full()
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, s.product_filter)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.blue)
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.blue)),
        );
    }

    let period_btn_eid = key(base, "period-btn");
    let per_lbl = s.period.label(ui);
    let period_btn = kui_ui::div(ui)
        .id_u64(period_btn_eid)
        .role(kgpui::Role.Button)
        .aria_label(per_lbl)
        .expanded(s.period_menu_open)
        .tab_index(0)
        .flex_none()
        .h(28.0)
        .px_pad(10.0)
        .rounded(9.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted))
        .child(kui_ui::text_el(ui, per_lbl).text_size(12.5).text_color(p.text).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let export_btn = analytics_btn(
        ui,
        key(base, "export-btn"),
        kui::tr(ui, "Export", "导出"),
        true,
        kui::ProIcon.Download,
        kui::ProBtnStyle.Secondary,
        28.0,
        p,
    );
    let save_label = if s.saved_report {
        kui::tr(ui, "Saved report", "已保存报表")
    } else {
        kui::tr(ui, "Save as report", "存为报表")
    };
    let save_btn = analytics_btn(
        ui,
        key(base, "save-report-btn"),
        save_label,
        s.saved_report,
        kui::ProIcon.Check,
        kui::ProBtnStyle.Primary,
        28.0,
        p,
    );

    let mobile_clearance = !s.standalone && (compact_head || ui.viewport_w < 680.0);
    let header = kui_ui::div(ui)
        .id_u64(key(base, "header"))
        .min_h(48.0)
        .pl(if mobile_clearance { 48.0 } else { 20.0 })
        .pr(12.0)
        .py_pad(8.0)
        .flex_none()
        .bg(p.panel)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Analytics", "数据分析")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue", "营收")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(filter_pills),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(period_btn)
                .child(export_btn)
                .child(save_btn),
        );

    // Main body: Empty vs Loading vs Dashboard
    var body = kui_ui::div(ui);
    if s.empty {
        let connect_btn = analytics_btn(
            ui,
            key(base, "connect-store-btn"),
            kui::tr(ui, "Connect store", "连接店铺"),
            false,
            kui::ProIcon.Plus,
            kui::ProBtnStyle.Primary,
            32.0,
            p,
        );
        body = kui_ui::div(ui)
            .id_u64(key(base, "empty-body"))
            .flex_1()
            .min_h_0()
            .w_full()
            .flex_col()
            .items_center()
            .justify_center()
            .p(28.0)
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .gap(10.0)
                    .max_w(360.0)
                    .child(
                        kui_ui::div(ui)
                            .size(40.0)
                            .rounded(10.0)
                            .bg(p.chip)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 18.0, p.muted)),
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "No revenue yet", "暂无营收数据"))
                            .text_size(14.0)
                            .font_medium()
                            .text_color(p.ink)
                            .text_center(),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Once orders come in, key figures, channels, breakdown, and top products show up here.",
                                "接入订单后，关键营收指标、渠道趋势、构成明细与热门产品将在此展示。",
                            ),
                        )
                        .max_w(320.0)
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(p.muted)
                        .text_center(),
                    )
                    .child(kui_ui::div(ui).pt(4.0).child(connect_btn)),
            );
    } else if s.loading {
        body = kui_ui::div(ui)
            .id_u64(key(base, "loading-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .child(s.render_loading_content(ui, phase, main_w, stats_cols_2, stack_main, stack_bottom, p));
    } else {
        // 1. KPI stat cards
        let stats = s.effective_stats(ui);
        let kpi_gap: f32 = if compact_kpi { 10.0 } else { 12.0 };
        let stat_base = key(base, "stat");
        var stats_grid = kui_ui::div(ui).w_full();
        if stats_cols_2 {
            var col = kui_ui::div(ui).w_full().flex_col().gap(kpi_gap);
            var r1 = kui_ui::div(ui).w_full().flex_row().gap(kpi_gap);
            var r2 = kui_ui::div(ui).w_full().flex_row().gap(kpi_gap);
            for si in 0..stats.len {
                let is_sel = s.selected_stat == si;
                let is_dim = s.selected_stat >= 0 && !is_sel;
                let card = render_stat_card(
                    ui,
                    kui_ui::eid_index(stat_base, si),
                    stats[si],
                    is_sel,
                    is_dim,
                    true,
                    compact_kpi,
                    kpi_font,
                    kpi_lh,
                    p,
                );
                if si < 2 { r1 = r1.child(card); } else { r2 = r2.child(card); }
            }
            col = col.child(r1);
            if stats.len > 2 { col = col.child(r2); }
            stats_grid = col;
        } else {
            var row = kui_ui::div(ui).w_full().flex_row().gap(kpi_gap);
            for si in 0..stats.len {
                let is_sel = s.selected_stat == si;
                let is_dim = s.selected_stat >= 0 && !is_sel;
                row = row.child(render_stat_card(
                    ui,
                    kui_ui::eid_index(stat_base, si),
                    stats[si],
                    is_sel,
                    is_dim,
                    false,
                    compact_kpi,
                    kpi_font,
                    kpi_lh,
                    p,
                ));
            }
            stats_grid = row;
        }

        // 2. Middle Row: Revenue by channel + Revenue breakdown
        let channels = s.effective_channels(ui);
        let channel_colors: kgpui::Hsla[4] = [
            kui_ui::rgb(0x4fb0fe),
            kui_ui::rgb(0xee3e9e),
            kui_ui::rgb(0xa651f0),
            kui_ui::rgb(0x13b3a0),
        ];
        let x_lbls = s.period.x_labels();
        var ch_series: ChartSeriesItem[..8] = [];
        for ci in 0..channels.len {
            let ch = channels[ci];
            let col = channel_colors[ci % 4];
            let dimmed = s.channel_filter.len > 0 && s.channel_filter != ch.label;
            ch_series.push(ChartSeriesItem {
                name: ch.label,
                color: col,
                values: ch.values,
                dimmed: dimmed,
            });
        }

        let sc = s.combined_scale();
        let channel_headline: u8[..24] = if abs(sc - 1.0) < 0.001 {
            buf24("$96.4k")
        } else {
            format_k_one_dec(96.4 * sc, "$")
        };
        let channel_delta: u8[..24] = if abs(sc - 1.0) < 0.001 {
            buf24("$7.9k")
        } else {
            format_k_one_dec(7.9 * sc, "$")
        };

        let ch_fallback_w: f32 = if stack_main {
            max(120.0, main_w - 104.0)
        } else {
            max(120.0, main_w - bd_card_w - 116.0)
        };
        let ch_measured_w = ui.bounds_of(key(base, "plot-channels")).size.width;
        let ch_plot_w: f32 = if !viewport_changed && ch_measured_w > 10.0 { ch_measured_w } else { ch_fallback_w };
        if viewport_changed || ch_measured_w <= 10.0 {
            ui.request_animation_frame();
        }

        let channel_chart = render_multiline_chart(
            ui,
            base,
            MultiLineSpec {
                chart: HoveredChart.Channels,
                aria: kui::tr(ui, "Revenue by channel", "各渠道营收趋势"),
                y_ticks: ["$6k", "$3k", "$0"],
                x_labels: x_lbls,
                max_y: 6.0,
                height: 172.0,
                series: ch_series,
                hover_idx: s.hover_channel_day,
                plot_w: ch_plot_w,
                unit_prefix: "$",
                unit_suffix: "k",
            },
            p,
        );

        // Channel legend chips with sliding pro_pill_indicator
        let ch_leg_strip_eid = key(base, "ch-leg-strip");
        let ch_leg_base = key(base, "ch-leg");
        var active_leg_eid: u64 = 0;
        for ci in 0..channels.len {
            if s.channel_filter.len > 0 && s.channel_filter == channels[ci].label {
                active_leg_eid = kui_ui::eid_child(ch_leg_base, channels[ci].id);
                break;
            }
        }
        let leg_pill_ready = active_leg_eid != 0
            && ui.bounds_of(ch_leg_strip_eid).size.width >= 1.0
            && ui.bounds_of(active_leg_eid).size.height >= 1.0;

        let legend_chips = render_channel_legend_strip(
            ui,
            ch_leg_strip_eid,
            ch_leg_base,
            active_leg_eid,
            leg_pill_ready,
            s.channel_filter,
            channels,
            channel_colors,
            p,
        );

        var main_chart_card = kui_ui::div(ui)
            .id_u64(key(base, "main-chart-card"))
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .p(16.0)
                    .pt(14.0)
                    .flex_col()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue by channel", "各渠道营收")).text_size(13.0).line_height(20.0).text_color(p.text))
                            .child(kui_ui::text_el(ui, channel_headline).mt(2.0).text_size(kpi_font).line_height(kpi_lh).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, channel_delta, true, true, p))),
                    )
                    .child(channel_chart),
            )
            .child(
                kui_ui::div(ui)
                    .px_pad(16.0)
                    .py_pad(9.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Top 4 channels", "前 4 大渠道")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    .child(legend_chips),
            );
        if stack_main {
            main_chart_card = main_chart_card.w_full().flex_none();
        } else {
            main_chart_card = main_chart_card.flex_1().min_w_0();
        }

        // Right Revenue breakdown card (3-tier 340 / 286 / 258 or full width when stacked)
        let breakdown = s.effective_breakdown(ui);
        var max_bd: f32 = 1.0;
        for bi in 0..breakdown.len {
            let m = parse_metric_magnitude(breakdown[bi].value);
            if m > max_bd { max_bd = m; }
        }
        let bd_bar_base = key(base, "bd-bar");
        var bd_list = kui_ui::div(ui).mt(12.0).mx_neg_6().flex_col();
        for bi in 0..breakdown.len {
            let item = breakdown[bi];
            let bd_mag = parse_metric_magnitude(item.value);
            let bd_frac = max(0.05, min(1.0, (bd_mag / max_bd) * (0.72 + 0.28 * min(sc, 1.35))));
            bd_list = bd_list.child(render_breakdown_row(
                ui,
                kui_ui::eid_index(bd_bar_base, bi),
                bi,
                item,
                bd_frac,
                p,
            ));
        }

        var breakdown_card = kui_ui::div(ui)
            .id_u64(key(base, "breakdown-card"))
            .p(if compact_kpi { 14.0 } else { 16.0 })
            .pt(14.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue breakdown", "营收构成")).text_size(12.5).line_height(18.0).text_color(p.muted))
            .child(bd_list);
        if stack_main {
            breakdown_card = breakdown_card.w_full().flex_none();
        } else {
            breakdown_card = breakdown_card.w(bd_card_w).flex_none();
        }

        let mid_row = if stack_main {
            kui_ui::div(ui).w_full().flex_col().gap(12.0).child(main_chart_card).child(breakdown_card)
        } else {
            kui_ui::div(ui).w_full().flex_row().gap(12.0).child(main_chart_card).child(breakdown_card)
        };

        // 3. Bottom Row Col 1: Top products
        let products = s.effective_products(ui);
        let bar_fill = kui_ui::rgb(0x4fb0fe);
        let prod_base = key(base, "product");
        let prod_bar_base = key(base, "prod-bar");
        var prod_list = kui_ui::div(ui).flex_col().gap(14.0);
        for pi in 0..products.len {
            let prod = products[pi];
            let is_flt = s.product_filter.len > 0 && s.product_filter == prod.label;
            let is_dim = s.product_filter.len > 0 && !is_flt;
            prod_list = prod_list.child(render_product_row(
                ui,
                kui_ui::eid_index(prod_base, pi),
                kui_ui::eid_index(prod_bar_base, pi),
                prod,
                is_flt,
                is_dim,
                bar_fill,
                p,
            ));
        }

        var products_card = kui_ui::div(ui)
            .id_u64(key(base, "products-card"))
            .p(if compact_kpi { 14.0 } else { 16.0 })
            .pt(14.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .gap(14.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Top products", "热门产品")).text_size(12.5).line_height(18.0).text_color(p.muted))
            .child(prod_list);
        if stack_bottom {
            products_card = products_card.w_full().flex_none();
        } else {
            products_card = products_card.flex_1().min_w_0();
        }

        // 3. Bottom Row Col 2: Sessions over time
        let cmp_color = if p.dark { kui_ui::rgb(0x4fb0fe).opacity(0.45) } else { kui_ui::rgb(0xa6d7fe) };
        let mini_fallback_w: f32 = if stack_bottom {
            max(120.0, main_w - 104.0)
        } else {
            max(96.0, (main_w - 56.0) / 3.0 - 70.0)
        };
        let sess_measured_w = ui.bounds_of(key(base, "plot-sessions")).size.width;
        let sess_plot_w: f32 = if !viewport_changed && sess_measured_w > 10.0 { sess_measured_w } else { mini_fallback_w };

        let sess_cur: f32[7] = [1.82, 2.14, 1.96, 2.48, 2.71, 2.39, 2.95];
        let sess_prev: f32[7] = [1.65, 1.72, 1.88, 1.79, 2.01, 1.94, 2.10];
        var sess_series: ChartSeriesItem[..8] = [];
        sess_series.push(ChartSeriesItem {
            name: buf64(kui::tr(ui, "This week", "本周")),
            color: kui_ui::rgb(0x4fb0fe),
            values: copy_f32_12(sess_cur),
            dimmed: false,
        });
        sess_series.push(ChartSeriesItem {
            name: buf64(kui::tr(ui, "Last week", "上周")),
            color: cmp_color,
            values: copy_f32_12(sess_prev),
            dimmed: false,
        });

        let sessions_chart = render_multiline_chart(
            ui,
            base,
            MultiLineSpec {
                chart: HoveredChart.Sessions,
                aria: kui::tr(ui, "Sessions over time", "会话趋势"),
                y_ticks: ["3k", "1.5k", "0"],
                x_labels: x_lbls,
                max_y: 3.0,
                height: 108.0,
                series: sess_series,
                hover_idx: s.hover_sessions_day,
                plot_w: sess_plot_w,
                unit_prefix: "",
                unit_suffix: "k",
            },
            p,
        );

        let sessions_val: u8[..24] = if abs(sc - 1.0) < 0.001 {
            buf24("16.4k")
        } else {
            format_k_one_dec((16.4 * pow(sc as f64, 0.85)) as f32, "")
        };

        var sessions_card = kui_ui::div(ui)
            .id_u64(key(base, "sessions-card"))
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .p(if compact_kpi { 14.0 } else { 16.0 })
                    .pt(14.0)
                    .flex_col()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Sessions over time", "会话趋势")).text_size(13.0).line_height(20.0).text_color(p.text).truncate())
                            .child(kui_ui::text_el(ui, sessions_val).mt(2.0).text_size(kpi_font).line_height(kpi_lh).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, "2.3k", true, true, p))),
                    )
                    .child(sessions_chart),
            )
            .child(
                kui_ui::div(ui)
                    .px_pad(if compact_kpi { 14.0 } else { 16.0 })
                    .py_pad(10.0)
                    .border_t_1()
                    .border_color(p.line)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "This week vs. last week", "本周对比上周")).text_size(12.0).text_color(p.muted).truncate()),
            );
        if stack_bottom {
            sessions_card = sessions_card.w_full().flex_none();
        } else {
            sessions_card = sessions_card.flex_1().min_w_0();
        }

        // 3. Bottom Row Col 3: Average order value
        let aov_measured_w = ui.bounds_of(key(base, "plot-aov")).size.width;
        let aov_plot_w: f32 = if !viewport_changed && aov_measured_w > 10.0 { aov_measured_w } else { mini_fallback_w };

        let aov_cur: f32[7] = [118.0, 124.0, 121.0, 132.0, 129.0, 137.0, 141.0];
        let aov_prev: f32[7] = [112.0, 115.0, 119.0, 117.0, 121.0, 120.0, 124.0];
        var aov_series: ChartSeriesItem[..8] = [];
        aov_series.push(ChartSeriesItem {
            name: buf64(kui::tr(ui, "This week", "本周")),
            color: kui_ui::rgb(0x4fb0fe),
            values: copy_f32_12(aov_cur),
            dimmed: false,
        });
        aov_series.push(ChartSeriesItem {
            name: buf64(kui::tr(ui, "Last week", "上周")),
            color: cmp_color,
            values: copy_f32_12(aov_prev),
            dimmed: false,
        });

        let aov_chart = render_multiline_chart(
            ui,
            base,
            MultiLineSpec {
                chart: HoveredChart.Aov,
                aria: kui::tr(ui, "Average order value", "平均客单价"),
                y_ticks: ["$160", "$80", "$0"],
                x_labels: x_lbls,
                max_y: 160.0,
                height: 108.0,
                series: aov_series,
                hover_idx: s.hover_aov_day,
                plot_w: aov_plot_w,
                unit_prefix: "$",
                unit_suffix: "",
            },
            p,
        );

        var aov_card = kui_ui::div(ui)
            .id_u64(key(base, "aov-card"))
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .p(if compact_kpi { 14.0 } else { 16.0 })
                    .pt(14.0)
                    .flex_col()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Average order value", "平均客单价")).text_size(13.0).line_height(20.0).text_color(p.text).truncate())
                            .child(kui_ui::text_el(ui, "$141").mt(2.0).text_size(kpi_font).line_height(kpi_lh).font_medium().text_color(p.strong).whitespace_nowrap())
                            .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, "$17", true, true, p))),
                    )
                    .child(aov_chart),
            )
            .child(
                kui_ui::div(ui)
                    .px_pad(if compact_kpi { 14.0 } else { 16.0 })
                    .py_pad(10.0)
                    .border_t_1()
                    .border_color(p.line)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "This week vs. last week", "本周对比上周")).text_size(12.0).text_color(p.muted).truncate()),
            );
        if stack_bottom {
            aov_card = aov_card.w_full().flex_none();
        } else {
            aov_card = aov_card.flex_1().min_w_0();
        }

        let bot_row = if stack_bottom {
            kui_ui::div(ui).w_full().flex_col().gap(12.0).child(products_card).child(sessions_card).child(aov_card)
        } else {
            kui_ui::div(ui).w_full().flex_row().gap(12.0).child(products_card).child(sessions_card).child(aov_card)
        };

        let dash_content = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pb(16.0)
            .flex_col()
            .gap(12.0)
            .child(stats_grid)
            .child(mid_row)
            .child(bot_row);

        let dash_hash = kui_ui::eid_child(
            kui_ui::eid_child(
                kui_ui::eid_index(kui_ui::eid_index(base, period_to_i64(s.period)), s.selected_stat + 10),
                s.channel_filter,
            ),
            s.product_filter,
        );
        let dash_vtx = kui::pro_view_transition(ui, key(base, "dashboard-vtx"), dash_hash as i64, dash_content);

        body = kui_ui::div(ui)
            .id_u64(key(base, "body-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .child(dash_vtx.flex_none());
    }

    var page = kui_ui::div(ui)
        .id_u64(page_eid)
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(body);

    // Animated period dropdown menu overlay with measured trigger positioning & outside-click scrim
    let menu_amt = kui::pro_phase(ui, key(base, "period-menu-pres"), s.period_menu_open, 0.18, 0.12);
    if s.period_menu_open || menu_amt > 0.005 {
        let menu_open = s.period_menu_open;
        if menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "period-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }

        let pop_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };
        let trig_b = ui.bounds_of(period_btn_eid);
        let menu_w: f32 = max(172.0, trig_b.size.width);
        let top_y: f32 = if !viewport_changed && trig_b.size.height > 1.0 && measured_b.size.height > 1.0 {
            (trig_b.origin.y + trig_b.size.height + 4.0) - measured_b.origin.y
        } else {
            44.0
        };
        let left_x: f32 = if !viewport_changed && trig_b.size.width > 1.0 && measured_b.size.width > 1.0 {
            let desired = trig_b.origin.x - measured_b.origin.x;
            max(8.0, min(max(8.0, measured_b.size.width - menu_w - 8.0), desired))
        } else {
            max(8.0, main_w - 148.0 - menu_w)
        };

        let menu_surface_eid = key(base, "period-menu-surface");
        let opt_base = key(base, "period-opt");
        let active_opt_eid = kui_ui::eid_index(opt_base, period_to_i64(s.period));
        let menu_pill_ready = ui.bounds_of(menu_surface_eid).size.width >= 1.0
            && ui.bounds_of(active_opt_eid).size.height >= 1.0;

        var menu_inner = kui_ui::div(ui)
            .id_u64(menu_surface_eid)
            .relative()
            .w_full()
            .flex_col()
            .gap(1.0)
            .child(kui::pro_pill_indicator(
                ui,
                menu_surface_eid,
                active_opt_eid,
                8.0,
                p.select,
                kgpui::transparent_black(),
                false,
            ));

        let periods = period_all();
        for oi in 0..4 {
            let pr = periods[oi];
            let active = s.period == pr;
            menu_inner = menu_inner.child(render_period_menu_item(
                ui,
                kui_ui::eid_index(opt_base, oi),
                menu_open,
                pr,
                active,
                menu_pill_ready,
                p,
            ));
        }

        var menu_el = kui_ui::div(ui)
            .role(kgpui::Role.Menu)
            .absolute()
            .overlay()
            .z_index(21)
            .top(top_y - 5.0 * (1.0 - menu_amt))
            .left(left_x)
            .w(menu_w)
            .p(4.0)
            .rounded(12.0)
            .bg(pop_bg)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .opacity(menu_amt)
            .flex_col()
            .child(menu_inner);
        if menu_open {
            menu_el = menu_el.id_u64(key(base, "period-menu"));
        }
        page = page.child(menu_el);
    }

    // Bottom-right hover-pausable auto-dismiss toast banner
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

fn mx_neg_6(el: kui_ui::El) -> kui_ui::El {
    el.ml(-6.0).mr(-6.0)
}

// --- Top-Level Screen Render (Full AppShell + Standalone Mode) ---

fn render(s: AnalyticsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");
    let nav_items = build_nav_items(ui);
    let nav_groups = build_nav_groups(ui);

    let nav_handled_pre, force_revenue_nav = s.update(ui, base, shell_base, nav_items);

    if s.standalone {
        return s.render_page(ui, base, max(1.0, ui.viewport_w));
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - inset);
    let page = s.render_page(ui, base, fallback_w);

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let user_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let email_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        user_str,
        email_str,
        nav_items,
        nav_groups,
    );

    if force_revenue_nav {
        s.shell.active_nav = 1;
        ui.request_animation_frame();
    } else if !nav_handled_pre && s.shell.last_event == kui::AppShellEvent.Navigate {
        let should_reset = s.apply_nav_label(s.shell.last_event_arg);
        if should_reset {
            s.shell.active_nav = 1;
            ui.request_animation_frame();
        }
    }

    root
}

// --- Session-Isolated Demo Preview (16 Independent Slots) ---

var previews: AnalyticsScreen[16] = [AnalyticsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("analytics:preview") {
        init_screen(s, "analytics", false);
    }
    s.render(ui)
}
