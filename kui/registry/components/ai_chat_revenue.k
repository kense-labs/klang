// Conversational revenue analyst screen with KPI cards, interactive charts, and source sheets.
// Exact pure-K source-to-source port of KUI registry/src/components/ai_chat_revenue.rs.
// Renders `AiChatRevenueScreen` inside `AppShell` (`AppShellLayout.Inset`, `AppShellPreset.Chat`,
// collapsed 48px icon rail, optional 360px right-hand revenue sheet inspector), pairing a centered
// analyst thread (KPI cards, 13-week YoY gradient area/line charts, regional/plan stacked-bar
// splits with segment breakdown footers, Q4 forecast curves, week-range brush-to-ask popovers,
// SQL & methodology fold, source pills, and follow-up suggestions) with a persistent multiline
// composer (`InputMode.InlineMulti`), floating popover menus, and voice dictation.

namespace kui_ai_chat_revenue;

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
import engine.text;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.clipboard;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let COPY_OVERLAP_SVG: const u8[:] = "<path d=\"M7.5 14.5C7.5 11.2002 7.5 9.55025 8.52513 8.52513C9.55025 7.5 11.2002 7.5 14.5 7.5C17.7998 7.5 19.4497 7.5 20.4749 8.52513C21.5 9.55025 21.5 11.2002 21.5 14.5C21.5 17.7998 21.5 19.4497 20.4749 20.4749C19.4497 21.5 17.7998 21.5 14.5 21.5C11.2002 21.5 9.55025 21.5 8.52513 20.4749C7.5 19.4497 7.5 17.7998 7.5 14.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.5 16.5C6.10355 16.5 5.40533 16.5 4.84402 16.3036C3.83866 15.9518 3.0482 15.1613 2.69641 14.156C2.5 13.5947 2.5 12.8964 2.5 11.5V9.5C2.5 6.20017 2.5 4.55025 3.52513 3.52513C4.55025 2.5 6.20017 2.5 9.5 2.5H11.5C12.8964 2.5 13.5947 2.5 14.156 2.69641C15.1613 3.0482 15.9518 3.83866 16.3036 4.84402C16.5 5.40533 16.5 6.10355 16.5 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let DOWNLOAD_ARROW_SVG: const u8[:] = "<path d=\"M16.9504 12.1817C17.1981 12.814 16.5076 13.5726 15.1267 15.0899C13.6702 16.6902 12.9201 17.4904 12 17.5C11.0799 17.4904 10.3298 16.6902 8.87331 15.0899C7.49239 13.5726 6.80193 12.814 7.04964 12.1817C7.05868 12.1586 7.06851 12.1359 7.0791 12.1135C7.34928 11.542 8.24477 11.5029 10 11.5002V4.99998C10 4.53501 10 4.30253 10.0511 4.11179C10.1898 3.59414 10.5941 3.1898 11.1118 3.05111C11.3025 3 11.535 3 12 3C12.4649 3 12.6974 3 12.8882 3.05111C13.4058 3.1898 13.8102 3.59414 13.9489 4.11179C14 4.30253 14 4.53501 14 4.99998V11.5002C15.7552 11.5029 16.6507 11.542 16.9209 12.1135C16.9315 12.1359 16.9413 12.1586 16.9504 12.1817Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.00006 21H19.0001\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let THUMBS_UP_SVG: const u8[:] = "<path d=\"M2 12.5C2 11.3954 2.89543 10.5 4 10.5C5.65685 10.5 7 11.8431 7 13.5V17.5C7 19.1569 5.65685 20.5 4 20.5C2.89543 20.5 2 19.6046 2 18.5V12.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.4787 7.80626L15.2124 8.66634C14.9942 9.37111 14.8851 9.72349 14.969 10.0018C15.0369 10.2269 15.1859 10.421 15.389 10.5487C15.64 10.7065 16.0197 10.7065 16.7791 10.7065H17.1831C19.7532 10.7065 21.0382 10.7065 21.6452 11.4673C21.7145 11.5542 21.7762 11.6467 21.8296 11.7437C22.2965 12.5921 21.7657 13.7351 20.704 16.0211C19.7297 18.1189 19.2425 19.1678 18.338 19.7852C18.2505 19.8449 18.1605 19.9013 18.0683 19.9541C17.116 20.5 15.9362 20.5 13.5764 20.5H13.0646C10.2057 20.5 8.77628 20.5 7.88814 19.6395C7 18.7789 7 17.3939 7 14.6239V13.6503C7 12.1946 7 11.4668 7.25834 10.8006C7.51668 10.1344 8.01135 9.58664 9.00069 8.49112L13.0921 3.96056C13.1947 3.84694 13.246 3.79012 13.2913 3.75075C13.7135 3.38328 14.3652 3.42464 14.7344 3.84235C14.774 3.8871 14.8172 3.94991 14.9036 4.07554C15.0388 4.27205 15.1064 4.37031 15.1654 4.46765C15.6928 5.33913 15.8524 6.37436 15.6108 7.35715C15.5838 7.46692 15.5488 7.5801 15.4787 7.80626Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHECK_LINE_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SAMPLE_CSV: const u8[:] = "week,this_year_k,last_year_k\nW33,93,81\nW34,97,80\nW35,134,84\nW36,104,86\nW39,109,90";

// Action approval policy selectable from the bottom composer toolbar.
enum RevenueApprovalMode {
    RequestApproval,
    AutoReads,
    FullAutonomy,
}

// Time granularity toggle for revenue trend charts.
enum RevenueChartPeriod {
    Weekly,
    Monthly,
}

// Grouping dimension for stacked-bar revenue split charts.
enum RevenueSplitGrouping {
    ByRegion,
    ByPlan,
}

// Artifact tab shown in the optional right-hand revenue sheet inspector.
enum RevenueArtifactKind {
    StripeLedger,
    HubSpotDeals,
    WeeklyCsv,
}

// Inline chart payload variant attached to an assistant turn.
enum RevenueChartKind {
    None,
    Trend,
    Split,
    Forecast,
}

// Active popover menu above the composer.
enum ComposerMenu {
    None,
    Add,
    Approval,
    Model,
}

// Events emitted by `AiChatRevenueScreen`.
enum AiChatRevenueEventKind {
    None,
    Navigate,
    Ask,
    SelectRange,
    CopyAnswer,
    OpenSource,
    ExportSheet,
    Feedback,
    Regenerate,
}

// Summary KPI card rendered above an analyst chart.
struct RevenueKpi {
    label: u8[..64] = [],
    value: u8[..64] = [],
    change: u8[..96] = [],
    has_change: bool = false,
    good: bool = true,
}

// One segment inside a stacked revenue column (`value` in dollars).
struct RevenueSplitSegment {
    name: u8[..64] = [],
    value: f64 = 0.0,
}

// One stacked column inside `RevenueChart` (`Split`).
struct RevenueSplitGroup {
    name: u8[..64] = [],
    color_idx: i64 = 0,
    parts: RevenueSplitSegment[..4] = [],
}

// Inline chart payload attached to an assistant turn.
struct RevenueChart {
    kind: RevenueChartKind = RevenueChartKind.None,
    // Trend & Forecast series
    labels: (u8[..16])[..16] = [],
    current: f64[..16] = [],
    previous: f64[..16] = [],
    has_mark: bool = false,
    mark: i64 = 0,
    // Forecast optional actual / forecast points & target
    has_actual: bool[..16] = [],
    actual: f64[..16] = [],
    has_forecast: bool[..16] = [],
    forecast: f64[..16] = [],
    has_target: bool = false,
    target: f64 = 0.0,
    // Split chart
    title: u8[..64] = [],
    has_previous_total: bool = false,
    previous_total: f64 = 0.0,
    since_label: u8[..32] = [],
    has_since_label: bool = false,
    groups: RevenueSplitGroup[..4] = [],
    alt_groups: RevenueSplitGroup[..4] = [],
}

// Focused chart stretch or bar picked by the user to ask a targeted follow-up question.
struct RevenueChartFocus {
    valid: bool = false,
    turn_id: u8[..24] = [],
    from: i64 = 0,
    to: i64 = 0,
    label: u8[..64] = [],
    detail: u8[..96] = [],
}

// One turn in the `AiChatRevenueScreen` conversation thread.
struct RevenueTurn {
    is_user: bool = false,
    id: u8[..24] = [],
    quote: u8[..128] = [],
    has_quote: bool = false,
    text: u8[..384] = [],
    kpis: RevenueKpi[..3] = [],
    chart: RevenueChart = RevenueChart {},
    caption: u8[..128] = [],
    has_caption: bool = false,
    sources: (u8[..24])[..4] = [],
    next: (u8[..48])[..4] = [],
    liked: bool = false,
    streaming: bool = false,
    stream_started: f64 = -10.0,
    sql_expanded: bool = false,
}

// Emitted event record on `AiChatRevenueScreen`.
struct AiChatRevenueEvent {
    kind: AiChatRevenueEventKind = AiChatRevenueEventKind.None,
    arg: u8[..128] = [],
    liked: bool = false,
    focus: RevenueChartFocus = RevenueChartFocus {},
}

struct ActivePick {
    active: bool = false,
    turn_idx: i64 = -1,
    turn_id: u8[..24] = [],
    anchor: i64 = 0,
    from: i64 = 0,
    to: i64 = 0,
    is_bar: bool = false,
    ask_open: bool = false,
}

// Interactive AI Chat / Revenue Analyst Pro screen (`ai-chat-revenue`).
struct AiChatRevenueScreen {
    id_str: const u8[:] = "ai-chat-revenue",
    shell: kui::AppShell = kui::AppShell { id_str: "ai-chat-revenue-shell", .. },
    standalone: bool = false,
    turns: RevenueTurn[..20] = [],
    period: RevenueChartPeriod = RevenueChartPeriod.Weekly,
    split_grouping: RevenueSplitGrouping = RevenueSplitGrouping.ByRegion,
    has_hover: bool = false,
    hover_turn_idx: i64 = -1,
    hover_point: i64 = 0,
    has_last_hover: bool = false,
    last_hover_turn_idx: i64 = -1,
    last_hover_point: i64 = 8,
    keyboard_point: i64 = 8,
    active_pick: ActivePick = ActivePick {},
    last_pick_turn_idx: i64 = -1,
    last_pick_is_bar: bool = false,
    last_pick_focus: RevenueChartFocus = RevenueChartFocus {},
    dragging_pick: bool = false,
    has_artifact: bool = false,
    artifact_kind: RevenueArtifactKind = RevenueArtifactKind.StripeLedger,
    copied_turn_idx: i64 = -1,
    copied_at: f64 = -10.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    approval_mode: RevenueApprovalMode = RevenueApprovalMode.RequestApproval,
    selected_model: i64 = 0,
    open_menu: ComposerMenu = ComposerMenu.None,
    last_menu: ComposerMenu = ComposerMenu.Add,
    attachments: (u8[..24])[..4] = [],
    last_attachments: (u8[..24])[..4] = [],
    recording: bool = false,
    recording_started: f64 = -10.0,
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    pick_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    editor_focused: bool = false,
    loading: bool = false,
    empty: bool = false,
    boot_at: f64 = -10.0,
    scroll_to_bottom: bool = false,
    last_event: AiChatRevenueEvent = AiChatRevenueEvent {},
    custom_nav_items: kui::ShellNavItem[..16] = [],
    custom_nav_groups: kui::ShellNavGroup[..6] = [],
    has_custom_nav: bool = false,
}

// --- Safe UTF-8 fixed-buffer helpers ---

fn utf8_prefix_len(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_prefix_len(s, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_prefix_len(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_prefix_len(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_prefix_len(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_prefix_len(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_prefix_len(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_prefix_len(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf384(s: const u8[:]) -> u8[..384] {
    var out: u8[..384] = [];
    let n = utf8_prefix_len(s, 384);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn trimmed_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && s[lo] <= 32 { lo += 1; }
    while hi > lo && s[hi - 1] <= 32 { hi -= 1; }
    s[lo..hi]
}

fn key(base: u64, name: const u8[:]) -> u64 {
    kui_ui::eid_child(base, name)
}

fn turn_key(base: u64, ti: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "turn"), ti)
}

fn in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

// --- Data constructors & domain helpers ---

fn approval_label(ui: const kui_ui::Ui&, m: RevenueApprovalMode) -> const u8[:] {
    match m {
        RequestApproval => kui::tr(ui, "Request approval", "需审批"),
        AutoReads => kui::tr(ui, "Auto-approve reads", "只读自动批准"),
        FullAutonomy => kui::tr(ui, "Full autonomy", "全自动执行"),
    }
}

fn model_name(idx: i64) -> const u8[:] {
    if idx == 1 { return "Claude Sonnet 4.6"; }
    if idx == 2 { return "Claude Opus 4.7"; }
    if idx == 3 { return "GPT-5"; }
    "Auto"
}

fn kpi_new(label: const u8[:], value: const u8[:], change: const u8[:] = "", good: bool = true) -> RevenueKpi {
    RevenueKpi {
        label: buf64(label),
        value: buf64(value),
        change: buf96(change),
        has_change: change.len > 0,
        good: good,
    }
}

fn split_segment_new(name: const u8[:], value: f64) -> RevenueSplitSegment {
    RevenueSplitSegment { name: buf64(name), value: value }
}

fn total(g: const RevenueSplitGroup&) -> f64 {
    var sum: f64 = 0.0;
    for p in g.parts { sum += p.value; }
    sum
}

// --- Formatting helpers (exact parity with ai_chat_revenue.rs:4625-4704) ---

fn format_fixed_1(v: f64) -> u8[..32] {
    let neg = v < 0.0;
    let tenths = round(abs(v) * 10.0) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    if neg && tenths > 0 { return buf32(str("-", whole, ".", frac)); }
    buf32(str(whole, ".", frac))
}

fn format_fixed_2(v: f64) -> u8[..32] {
    let neg = v < 0.0;
    let hundredths = round(abs(v) * 100.0) as i64;
    let whole = hundredths / 100;
    let frac = hundredths % 100;
    let zpad: const u8[:] = if frac < 10 { "0" } else { "" };
    if neg && hundredths > 0 { return buf32(str("-", whole, ".", zpad, frac)); }
    buf32(str(whole, ".", zpad, frac))
}

fn format_dollars_comma(dollars: f64) -> u8[..32] {
    let whole = round(max(0.0, dollars)) as i64;
    let raw = str(whole);
    var out: u8[..32] = [];
    out.push('$');
    let n = raw.len;
    for i in 0..n {
        if i > 0 && ((n - i) % 3) == 0 {
            if out.len < 32 { out.push(','); }
        }
        if out.len < 32 { out.push(raw[i]); }
    }
    out
}

fn format_k_dollars(val_k: f64) -> u8[..32] {
    if val_k >= 1000.0 {
        return buf32(str("$", format_fixed_2(val_k / 1000.0), "M"));
    }
    buf32(str("$", round(val_k) as i64, "K"))
}

fn format_k_dollars_comma(val_k: f64) -> u8[..32] {
    format_dollars_comma(val_k * 1000.0)
}

fn format_dollars_compact(dollars: f64) -> u8[..32] {
    if dollars >= 1000000.0 {
        return buf32(str("$", format_fixed_2(dollars / 1000000.0), "M"));
    }
    if dollars >= 10000.0 {
        return buf32(str("$", round(dollars / 1000.0) as i64, "K"));
    }
    if dollars >= 1000.0 {
        return buf32(str("$", format_fixed_1(dollars / 1000.0), "K"));
    }
    buf32(str("$", round(dollars) as i64))
}

fn format_dollars_axis(dollars: f64) -> u8[..32] {
    if dollars >= 1000000.0 {
        return buf32(str("$", format_fixed_1(dollars / 1000000.0), "M"));
    }
    if dollars >= 10000.0 {
        return buf32(str("$", round(dollars / 1000.0) as i64, "K"));
    }
    if dollars >= 1000.0 {
        return buf32(str("$", format_fixed_1(dollars / 1000.0), "K"));
    }
    buf32(str("$", round(dollars) as i64))
}

fn compute_trend_focus(
    labels: const (u8[..16])[:],
    current: const f64[:],
    previous: const f64[:],
    from: i64,
    to: i64,
) -> u8[..64], u8[..96] {
    if labels.len == 0 || current.len == 0 {
        return buf64("Selection"), buf96("$0");
    }
    let last_i = min(labels.len, current.len) - 1;
    let lo = max(0, min(min(from, to), last_i));
    let hi = max(0, min(max(from, to), last_i));
    var sum_cur: f64 = 0.0;
    var sum_prev: f64 = 0.0;
    for i in lo..(hi + 1) {
        sum_cur += current[i];
        if i < previous.len { sum_prev += previous[i]; }
    }
    let lbl = if lo == hi {
        buf64(labels[lo])
    } else {
        buf64(str(labels[lo], " – ", labels[hi]))
    };
    let det = if sum_prev > 0.0 {
        let pct = (sum_cur - sum_prev) / sum_prev * 100.0;
        let sign: const u8[:] = if pct >= 0.0 { "+" } else { "" };
        buf96(str(format_k_dollars(sum_cur), " · ", sign, format_fixed_1(pct), "% on last year"))
    } else {
        buf96(format_k_dollars(sum_cur))
    };
    return lbl, det;
}

// --- Sample data & domain responder (exact parity with ai_chat_revenue.rs:4706-5025) ---

fn sample_revenue_turns() -> RevenueTurn[>..] {
    var u1 = RevenueTurn {
        is_user: true,
        id: buf24("u-1"),
        text: buf384("How did revenue develop last quarter?"),
        ..
    };

    var ch = RevenueChart { kind: RevenueChartKind.Trend, has_mark: true, mark: 8, .. };
    let w_lbls: (const u8[:])[13] = ["W27", "W28", "W29", "W30", "W31", "W32", "W33", "W34", "W35", "W36", "W37", "W38", "W39"];
    let w_cur: f64[13] = [82.0, 86.0, 84.0, 89.0, 91.0, 94.0, 93.0, 97.0, 134.0, 104.0, 102.0, 106.0, 109.0];
    let w_prv: f64[13] = [74.0, 75.0, 73.0, 77.0, 78.0, 79.0, 81.0, 80.0, 84.0, 86.0, 85.0, 88.0, 90.0];
    for i in 0..13 {
        ch.labels.push(buf16(w_lbls[i]));
        ch.current.push(w_cur[i]);
        ch.previous.push(w_prv[i]);
    }

    var a1 = RevenueTurn {
        is_user: false,
        id: buf24("a-1"),
        text: buf384("Q3 closed at $1.24M – 18% more than a year ago. Growth was steady through August and jumped in the back-to-school week, then settled about 12% higher than before."),
        chart: ch,
        caption: buf128("Weekly revenue · Q3 2026 against Q3 2025 · back to school in W35"),
        has_caption: true,
        ..
    };
    a1.kpis.push(kpi_new("Revenue", "$1.24M", "+18.2% vs. last year", true));
    a1.kpis.push(kpi_new("New MRR", "$86K", "+9.4% vs. last year", true));
    a1.kpis.push(kpi_new("Churn", "2.1%", "-0.6% vs. last year", true));
    a1.sources.push(buf24("Stripe"));
    a1.sources.push(buf24("HubSpot"));
    a1.next.push(buf48("Split it by region"));
    a1.next.push(buf48("Forecast Q4"));
    a1.next.push(buf48("Why did week 35 jump?"));

    [u1, a1]
}

fn make_split_group3(name: const u8[:], cidx: i64, n0: const u8[:], v0: f64, n1: const u8[:], v1: f64, n2: const u8[:], v2: f64) -> RevenueSplitGroup {
    var g = RevenueSplitGroup { name: buf64(name), color_idx: cidx, .. };
    g.parts.push(split_segment_new(n0, v0));
    g.parts.push(split_segment_new(n1, v1));
    g.parts.push(split_segment_new(n2, v2));
    g
}

fn make_split_group2(name: const u8[:], cidx: i64, n0: const u8[:], v0: f64, n1: const u8[:], v1: f64) -> RevenueSplitGroup {
    var g = RevenueSplitGroup { name: buf64(name), color_idx: cidx, .. };
    g.parts.push(split_segment_new(n0, v0));
    g.parts.push(split_segment_new(n1, v1));
    g
}

fn build_revenue_answer(
    question: const u8[:],
    focus: RevenueChartFocus = RevenueChartFocus {},
    turns: const RevenueTurn[:] = [],
) -> RevenueTurn {
    let _ = turns.len;

    if focus.valid {
        var t = RevenueTurn {
            is_user: false,
            id: buf24("a-focus"),
            text: buf384(str("Across ", focus.label, " (", focus.detail, "), enterprise renewals and annual plan upgrades accounted for 64% of volume, while involuntary churn stayed below 0.4%.")),
            ..
        };
        t.kpis.push(kpi_new("Selected slice", focus.label, focus.detail, true));
        t.kpis.push(kpi_new("Annual share", "64%", "+7.1% vs. Q2", true));
        t.kpis.push(kpi_new("Net retention", "114%", "+2.4 pts YoY", true));
        t.sources.push(buf24("Stripe"));
        t.sources.push(buf24("HubSpot"));
        t.next.push(buf48("Split it by region"));
        t.next.push(buf48("Forecast Q4"));
        return t;
    }

    if kui::contains_ci(question, "region") || kui::contains_ci(question, "split") {
        var ch = RevenueChart {
            kind: RevenueChartKind.Split,
            title: buf64("Q3 revenue by region"),
            has_previous_total: true,
            previous_total: 1049000.0,
            since_label: buf32("Q3 2025"),
            has_since_label: true,
            ..
        };
        ch.groups.push(make_split_group3("North America", 0, "Enterprise", 390000.0, "Pro", 212000.0, "Starter", 80000.0));
        ch.groups.push(make_split_group3("Europe", 1, "Enterprise", 184000.0, "Pro", 116000.0, "Starter", 48000.0));
        ch.groups.push(make_split_group3("APAC", 2, "Enterprise", 72000.0, "Pro", 48000.0, "Starter", 22000.0));
        ch.groups.push(make_split_group3("LATAM", 3, "Enterprise", 24000.0, "Pro", 28000.0, "Starter", 16000.0));

        ch.alt_groups.push(make_split_group3("Enterprise", 0, "North America", 390000.0, "Europe", 184000.0, "APAC & LATAM", 96000.0));
        ch.alt_groups.push(make_split_group3("Pro", 1, "North America", 212000.0, "Europe", 116000.0, "APAC & LATAM", 76000.0));
        ch.alt_groups.push(make_split_group3("Starter", 2, "North America", 80000.0, "Europe", 48000.0, "APAC & LATAM", 38000.0));

        var t = RevenueTurn {
            is_user: false,
            id: buf24("a-split"),
            text: buf384("North America brought in 55% of Q3 revenue ($682K), led by annual Enterprise seats. Europe grew fastest at +24% YoY after localized EUR billing launched."),
            chart: ch,
            ..
        };
        t.kpis.push(kpi_new("North America", "$682K", "+16.4% vs. last year", true));
        t.kpis.push(kpi_new("Europe", "$348K", "+24.1% vs. last year", true));
        t.kpis.push(kpi_new("APAC & LATAM", "$210K", "+15.0% vs. last year", true));
        t.sources.push(buf24("Stripe"));
        t.sources.push(buf24("HubSpot"));
        t.next.push(buf48("Forecast Q4"));
        t.next.push(buf48("Why did week 35 jump?"));
        return t;
    }

    if kui::contains_ci(question, "forecast") || kui::contains_ci(question, "q4") {
        var ch = RevenueChart {
            kind: RevenueChartKind.Forecast,
            has_target: true,
            target: 115.0,
            ..
        };
        let flbls: (const u8[:])[13] = ["W36", "W37", "W38", "W39", "W40", "W41", "W42", "W43", "W44", "W45", "W46", "W47", "W48"];
        let has_a: bool[13] = [true, true, true, true, false, false, false, false, false, false, false, false, false];
        let act_v: f64[13] = [104.0, 102.0, 106.0, 109.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        let has_f: bool[13] = [false, false, false, true, true, true, true, true, true, true, true, true, true];
        let fc_v: f64[13] = [0.0, 0.0, 0.0, 109.0, 111.0, 113.0, 115.0, 118.0, 121.0, 126.0, 132.0, 129.0, 134.0];
        for i in 0..13 {
            ch.labels.push(buf16(flbls[i]));
            ch.has_actual.push(has_a[i]);
            ch.actual.push(act_v[i]);
            ch.has_forecast.push(has_f[i]);
            ch.forecast.push(fc_v[i]);
        }

        var t = RevenueTurn {
            is_user: false,
            id: buf24("a-forecast"),
            text: buf384("Carrying September's 12% baseline lift into Q4 puts revenue on pace for $1.48M ($1.41M – $1.55M likely range), clearing the $1.40M Q4 plan by week 50."),
            chart: ch,
            caption: buf128("Weekly Q4 projection ($K) · dashed target at $115K/wk"),
            has_caption: true,
            ..
        };
        t.kpis.push(kpi_new("Q4 forecast", "$1.48M", "+19.4% vs. Q3", true));
        t.kpis.push(kpi_new("Likely range", "$1.41M–$1.55M", "80% confidence", true));
        t.kpis.push(kpi_new("Plan coverage", "105.7%", "+$80K above target", true));
        t.sources.push(buf24("Stripe"));
        t.sources.push(buf24("HubSpot"));
        t.next.push(buf48("Split it by region"));
        t.next.push(buf48("Why did week 35 jump?"));
        return t;
    }

    var ch = RevenueChart {
        kind: RevenueChartKind.Split,
        title: buf64("Week 35 revenue drivers"),
        has_previous_total: true,
        previous_total: 84000.0,
        since_label: buf32("W35 2025"),
        has_since_label: true,
        ..
    };
    ch.groups.push(make_split_group2("EDU Annual", 0, "Renewals", 38000.0, "Seat expansion", 14000.0));
    ch.groups.push(make_split_group2("Self-serve Pro", 1, "New annual", 29000.0, "Monthly", 15000.0));
    ch.groups.push(make_split_group2("Enterprise", 2, "New logos", 24000.0, "Add-ons", 14000.0));

    var t = RevenueTurn {
        is_user: false,
        id: buf24("a-w35"),
        text: buf384("Week 35 jumped +38% ($134K vs. $97K in W34) when 14 annual education workspaces renewed together and the back-to-school Pro campaign converted 410 trial teams."),
        chart: ch,
        ..
    };
    t.kpis.push(kpi_new("W35 total", "$134K", "+59.5% vs. W35 last year", true));
    t.kpis.push(kpi_new("EDU renewals", "$52K", "14 annual contracts", true));
    t.kpis.push(kpi_new("Trial conversions", "410", "+2.1x weekly average", true));
    t.sources.push(buf24("Stripe"));
    t.sources.push(buf24("HubSpot"));
    t.next.push(buf48("Split it by region"));
    t.next.push(buf48("Forecast Q4"));
    t
}

// --- Screen construction, builders & runtime methods ---

fn new(id: const u8[:] = "ai-chat-revenue") -> AiChatRevenueScreen {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new("ai-chat-revenue-shell", kui::AppShellLayout.Inset)
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_active(5)
        .app_shell_with_side_cards(false)
        .app_shell_with_sidebar_collapsed(true)
        .app_shell_with_work_area(true, false)
        .app_shell_with_panel_width(360.0);

    var s = AiChatRevenueScreen {
        id_str: id,
        shell: sh,
        composer_editor: kui::Editor {
            id: key(base, "rva-composer-ed"),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask about revenue, customers or plans…",
            ..
        },
        pick_editor: kui::Editor {
            id: key(base, "rva-pick-ed"),
            mode: kui::InputMode.Single,
            placeholder: "Ask about this selection…",
            ..
        },
        boot_at: kui_ui::now_secs(),
        ..
    };
    let sample = sample_revenue_turns();
    for t in sample { s.turns.push(t); }
    s
}

fn with_standalone(s: AiChatRevenueScreen, standalone: bool) -> AiChatRevenueScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_turns(s: AiChatRevenueScreen, turns: const RevenueTurn[:]) -> AiChatRevenueScreen {
    var out = s;
    out.turns.clear();
    let n = min(turns.len, 20);
    for i in 0..n { out.turns.push(turns[i]); }
    out.active_pick = ActivePick {};
    out.dragging_pick = false;
    out.has_hover = false;
    out.hover_turn_idx = -1;
    out
}

fn with_chats(
    s: AiChatRevenueScreen,
    items: const kui::ShellNavItem[:],
    groups: const kui::ShellNavGroup[:],
) -> AiChatRevenueScreen {
    var out = s;
    out.custom_nav_items.clear();
    out.custom_nav_groups.clear();
    let ni = min(items.len, 16);
    for i in 0..ni { out.custom_nav_items.push(items[i]); }
    let ng = min(groups.len, 6);
    for i in 0..ng { out.custom_nav_groups.push(groups[i]); }
    out.has_custom_nav = ni > 0 && ng > 0;
    out
}

fn with_panel_open(s: AiChatRevenueScreen, open: bool) -> AiChatRevenueScreen {
    var out = s;
    if open && !out.has_artifact {
        out.has_artifact = true;
        out.artifact_kind = RevenueArtifactKind.StripeLedger;
    }
    out.shell.panel_open = open;
    out
}

fn with_loading(s: AiChatRevenueScreen, loading: bool) -> AiChatRevenueScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AiChatRevenueScreen, empty: bool) -> AiChatRevenueScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: AiChatRevenueScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AiChatRevenueScreen&, empty: bool) {
    s.empty = empty;
}

fn open_artifact(s: AiChatRevenueScreen&, kind: RevenueArtifactKind) {
    s.has_artifact = true;
    s.artifact_kind = kind;
    s.shell.panel_open = true;
}

fn emit(
    s: AiChatRevenueScreen&,
    kind: AiChatRevenueEventKind,
    arg: const u8[:] = "",
    liked: bool = false,
    focus: RevenueChartFocus = RevenueChartFocus {},
) {
    s.last_event = AiChatRevenueEvent {
        kind: kind,
        arg: buf128(arg),
        liked: liked,
        focus: focus,
    };
}

fn push_toast(s: AiChatRevenueScreen&, msg: const u8[:]) {
    s.toast_msg = buf96(msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
}

fn current_focus_for_pick(s: const AiChatRevenueScreen&, pick: ActivePick) -> RevenueChartFocus {
    if !pick.active || pick.turn_idx < 0 || pick.turn_idx >= s.turns.len {
        return RevenueChartFocus {};
    }
    let turn .= s.turns[pick.turn_idx];
    if turn.is_user || turn.chart.kind == RevenueChartKind.None {
        return RevenueChartFocus {};
    }
    match turn.chart.kind {
        Trend => {
            let lbl, det = compute_trend_focus(turn.chart.labels, turn.chart.current, turn.chart.previous, pick.from, pick.to);
            let last_i = max(0, min(turn.chart.labels.len, turn.chart.current.len) - 1);
            let lo = max(0, min(min(pick.from, pick.to), last_i));
            let hi = max(0, min(max(pick.from, pick.to), last_i));
            return RevenueChartFocus {
                valid: true,
                turn_id: turn.id,
                from: lo,
                to: hi,
                label: lbl,
                detail: det,
            };
        },
        Forecast => {
            let n = turn.chart.labels.len;
            if n == 0 { return RevenueChartFocus {}; }
            let lo = max(0, min(min(pick.from, pick.to), n - 1));
            let hi = max(0, min(max(pick.from, pick.to), n - 1));
            var sum_k: f64 = 0.0;
            for i in lo..(hi + 1) {
                if i < turn.chart.has_actual.len && turn.chart.has_actual[i] {
                    sum_k += turn.chart.actual[i];
                } else if i < turn.chart.has_forecast.len && turn.chart.has_forecast[i] {
                    sum_k += turn.chart.forecast[i];
                }
            }
            let lbl = if lo == hi {
                buf64(turn.chart.labels[lo])
            } else {
                buf64(str(turn.chart.labels[lo], " – ", turn.chart.labels[hi]))
            };
            let det = buf96(str(format_k_dollars(sum_k), " projected"));
            return RevenueChartFocus {
                valid: true,
                turn_id: turn.id,
                from: lo,
                to: hi,
                label: lbl,
                detail: det,
            };
        },
        Split => {
            let using_plans = s.split_grouping == RevenueSplitGrouping.ByPlan && turn.chart.alt_groups.len > 0;
            let n = if using_plans { turn.chart.alt_groups.len } else { turn.chart.groups.len };
            if n == 0 { return RevenueChartFocus {}; }
            let idx = max(0, min(pick.from, n - 1));
            var grand: f64 = 0.0;
            for i in 0..n {
                grand += if using_plans { turn.chart.alt_groups[i].total() } else { turn.chart.groups[i].total() };
            }
            let tot = if using_plans { turn.chart.alt_groups[idx].total() } else { turn.chart.groups[idx].total() };
            let gname = if using_plans { turn.chart.alt_groups[idx].name } else { turn.chart.groups[idx].name };
            let share = if grand > 0.0 { round(tot / grand * 100.0) as i64 } else { 0 };
            return RevenueChartFocus {
                valid: true,
                turn_id: turn.id,
                from: idx,
                to: idx,
                label: gname,
                detail: buf96(str(format_dollars_compact(tot), " · ", share, "% of total")),
            };
        },
        None => { return RevenueChartFocus {}; },
    }
}

fn ask(
    s: AiChatRevenueScreen&,
    question: const u8[:],
    focus: RevenueChartFocus = RevenueChartFocus {},
    reduced: bool = false,
) -> bool {
    if s.loading { return false; }
    let trimmed = trimmed_slice(question);
    if trimmed.len == 0 || s.turns.len >= 19 { return false; }

    s.empty = false;
    s.active_pick = ActivePick {};
    s.dragging_pick = false;
    s.attachments.clear();

    var user_turn = RevenueTurn {
        is_user: true,
        id: buf24(str("u-", s.turns.len + 1)),
        text: buf384(trimmed),
        ..
    };
    if focus.valid {
        user_turn.has_quote = true;
        user_turn.quote = buf128(str(focus.label, " · ", focus.detail));
    }
    s.turns.push(user_turn);

    var built = build_revenue_answer(trimmed, focus, s.turns);
    built.id = buf24(str("a-", s.turns.len + 1));
    let rm = reduced || kui::disabled_motion();
    if !rm {
        built.streaming = true;
        built.stream_started = kui_ui::now_secs();
    } else {
        built.streaming = false;
    }
    s.turns.push(built);
    s.scroll_to_bottom = true;
    s.emit(AiChatRevenueEventKind.Ask, trimmed, false, focus);
    true
}

fn stream_visible_bytes(turn: const RevenueTurn&, now: f64) -> i64 {
    if !turn.streaming { return turn.text.len; }
    let elapsed_ms = (now - turn.stream_started) * 1000.0;
    if elapsed_ms <= 260.0 { return 0; }
    if elapsed_ms >= 1150.0 { return turn.text.len; }
    let frac = kui_ui::clamp01(((elapsed_ms - 260.0) / 890.0) as f32);
    var total_chars: i64 = 0;
    for b in turn.text {
        if (b & 0xc0) != 0x80 { total_chars += 1; }
    }
    let vis_chars = min(total_chars, ceil(total_chars * frac) as i64);
    var pos: i64 = 0;
    for _ in 0..vis_chars {
        pos = kui::following_char(turn.text, pos);
    }
    pos
}

fn chart_point_count(s: const AiChatRevenueScreen&, ti: i64) -> i64 {
    if ti < 0 || ti >= s.turns.len { return 0; }
    let turn .= s.turns[ti];
    if turn.is_user || turn.streaming { return 0; }
    match turn.chart.kind {
        Trend => {
            if s.period == RevenueChartPeriod.Monthly && turn.chart.current.len >= 9 { return 3; }
            turn.chart.current.len
        },
        Forecast => turn.chart.labels.len,
        Split => {
            if s.split_grouping == RevenueSplitGrouping.ByPlan && turn.chart.alt_groups.len > 0 {
                return turn.chart.alt_groups.len;
            }
            turn.chart.groups.len
        },
        None => 0,
    }
}

fn sql_for_turn(turn: const RevenueTurn&) -> const u8[:] {
    if turn.chart.kind == RevenueChartKind.Split || kui::contains_ci(turn.id, "split") {
        return "SELECT region, plan_tier, SUM(net_amount_cents) / 100.0 AS rev_usd\nFROM stripe.settled_invoices JOIN hubspot.accounts USING (org_id)\nWHERE quarter = '2026-Q3' GROUP BY 1, 2 ORDER BY rev_usd DESC;";
    }
    if turn.chart.kind == RevenueChartKind.Forecast || kui::contains_ci(turn.id, "forecast") {
        return "SELECT week_bucket, actual_mrr_k, p50_forecast_k, p80_band_k\nFROM finance.revenue_forecast_v4 WHERE horizon_quarter = '2026-Q4';";
    }
    "SELECT date_trunc('week', paid_at) AS wk, SUM(net_cents) / 100000.0 AS rev_k\nFROM stripe.invoices WHERE status = 'paid' AND paid_at >= '2025-07-01'\nGROUP BY 1 ORDER BY 1;"
}

// --- Frame state & interaction update ---

fn finish_drag_pick(s: AiChatRevenueScreen&, ui: kui_ui::Ui&) {
    s.dragging_pick = false;
    if !s.active_pick.active { return; }
    s.active_pick.ask_open = true;
    let f = s.current_focus_for_pick(s.active_pick);
    if f.valid {
        s.last_pick_turn_idx = s.active_pick.turn_idx;
        s.last_pick_is_bar = s.active_pick.is_bar;
        s.last_pick_focus = f;
        s.emit(AiChatRevenueEventKind.SelectRange, f.label, false, f);
    }
    s.pick_editor.set_text("");
    ui.set_focus(s.pick_editor.id, false);
}

fn handle_keyboard(s: AiChatRevenueScreen&, ui: kui_ui::Ui&) {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == 47 {
            if !s.editor_focused {
                ui.set_focus(s.composer_editor.id, false);
                s.open_menu = ComposerMenu.None;
                return;
            }
        }
        if ev.kind != kui_ui::UiEventKind.KeyDown || ev.ctrl || ev.meta { continue; }
        let k = ui.event_key_name(ev);
        if k == "Escape" {
            if s.recording {
                s.recording = false;
                s.recording_started = -10.0;
                return;
            }
            if s.active_pick.active || s.open_menu != ComposerMenu.None {
                s.active_pick = ActivePick {};
                s.dragging_pick = false;
                s.open_menu = ComposerMenu.None;
                if ui.is_focused(s.pick_editor.id) { ui.clear_focus(); }
                return;
            }
            continue;
        }
        if s.editor_focused { continue; }
        if k == "/" {
            ui.set_focus(s.composer_editor.id, false);
            s.open_menu = ComposerMenu.None;
            return;
        }
        if k != "Left" && k != "Right" && k != "h" && k != "l" && k != "Home" && k != "End" && k != "Return" && k != " " && k != "Space" {
            continue;
        }
        if (k == "Return" || k == " " || k == "Space") && ui.clicked_eid != 0 { continue; }

        // Latest non-streaming assistant chart turn
        var last_ti: i64 = -1;
        var pt_cnt: i64 = 0;
        var is_split = false;
        for rev in 0..s.turns.len {
            let ti = s.turns.len - 1 - rev;
            let cnt = s.chart_point_count(ti);
            if cnt > 0 {
                last_ti = ti;
                pt_cnt = cnt;
                is_split = s.turns[ti].chart.kind == RevenueChartKind.Split;
                break;
            }
        }
        if last_ti < 0 || pt_cnt <= 0 { continue; }

        if k == "Left" || k == "h" {
            s.keyboard_point = max(0, min(s.keyboard_point, pt_cnt - 1) - 1);
            s.has_hover = true;
            s.hover_turn_idx = last_ti;
            s.hover_point = s.keyboard_point;
            if s.active_pick.active && s.active_pick.turn_idx == last_ti && !s.active_pick.is_bar && !s.active_pick.ask_open {
                s.active_pick.from = min(s.active_pick.anchor, s.keyboard_point);
                s.active_pick.to = max(s.active_pick.anchor, s.keyboard_point);
            }
        } else if k == "Right" || k == "l" {
            s.keyboard_point = min(pt_cnt - 1, s.keyboard_point + 1);
            s.has_hover = true;
            s.hover_turn_idx = last_ti;
            s.hover_point = s.keyboard_point;
            if s.active_pick.active && s.active_pick.turn_idx == last_ti && !s.active_pick.is_bar && !s.active_pick.ask_open {
                s.active_pick.from = min(s.active_pick.anchor, s.keyboard_point);
                s.active_pick.to = max(s.active_pick.anchor, s.keyboard_point);
            }
        } else if k == "Home" {
            s.keyboard_point = 0;
            s.has_hover = true;
            s.hover_turn_idx = last_ti;
            s.hover_point = 0;
        } else if k == "End" {
            s.keyboard_point = pt_cnt - 1;
            s.has_hover = true;
            s.hover_turn_idx = last_ti;
            s.hover_point = pt_cnt - 1;
        } else if k == "Return" || k == " " || k == "Space" {
            let pt = max(0, min(s.keyboard_point, pt_cnt - 1));
            if is_split {
                s.active_pick = ActivePick {
                    active: true,
                    turn_idx: last_ti,
                    turn_id: s.turns[last_ti].id,
                    anchor: pt,
                    from: pt,
                    to: pt,
                    is_bar: true,
                    ask_open: true,
                };
                s.finish_drag_pick(ui);
            } else if s.active_pick.active && s.active_pick.turn_idx == last_ti && !s.active_pick.ask_open {
                s.finish_drag_pick(ui);
            } else {
                let is_monthly_trend = s.turns[last_ti].chart.kind == RevenueChartKind.Trend
                    && s.period == RevenueChartPeriod.Monthly
                    && s.turns[last_ti].chart.current.len >= 9;
                if !is_monthly_trend {
                    s.active_pick = ActivePick {
                        active: true,
                        turn_idx: last_ti,
                        turn_id: s.turns[last_ti].id,
                        anchor: pt,
                        from: pt,
                        to: pt,
                        is_bar: false,
                        ask_open: false,
                    };
                }
            }
        }
    }
}

fn handle_plot_pointer(s: AiChatRevenueScreen&, ui: kui_ui::Ui&, base: u64) {
    let view = ui.bounds_of(key(base, "thread-scroll"));
    let has_view = view.size.width > 1.0 && view.size.height > 1.0;

    for ev in ui.events {
        let is_down = ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1;
        let is_up = ev.kind == kui_ui::UiEventKind.MouseUp && ev.button == 1;
        let is_move = ev.kind == kui_ui::UiEventKind.MouseMove;
        if !is_down && !is_up && !is_move { continue; }

        // If dragging a brush, update active_pick even if cursor moved outside vertical bounds
        if s.dragging_pick && s.active_pick.active && s.active_pick.turn_idx >= 0 && s.active_pick.turn_idx < s.turns.len {
            let dti = s.active_pick.turn_idx;
            let tk = turn_key(base, dti);
            let is_fc = s.turns[dti].chart.kind == RevenueChartKind.Forecast;
            let pb = ui.bounds_of(key(tk, if is_fc { "fc-plot" } else { "trend-plot" }));
            let cnt = s.chart_point_count(dti);
            if pb.size.width > 4.0 && cnt >= 2 {
                let frac = kui_ui::clamp01((ev.x - pb.origin.x) / pb.size.width);
                let pi = max(0, min(cnt - 1, round(frac * (cnt - 1)) as i64));
                s.active_pick.from = min(s.active_pick.anchor, pi);
                s.active_pick.to = max(s.active_pick.anchor, pi);
                s.keyboard_point = pi;
                s.has_hover = true;
                s.hover_turn_idx = dti;
                s.hover_point = pi;
            }
            if is_up {
                s.finish_drag_pick(ui);
            }
            continue;
        }

        if is_up { continue; }

        var found_hover = false;
        for ti in 0..s.turns.len {
            if s.turns[ti].is_user || s.turns[ti].streaming { continue; }
            let tk = turn_key(base, ti);
            let ck = s.turns[ti].chart.kind;
            if ck == RevenueChartKind.Trend || ck == RevenueChartKind.Forecast {
                let pb = ui.bounds_of(key(tk, if ck == RevenueChartKind.Forecast { "fc-plot" } else { "trend-plot" }));
                if pb.size.width < 4.0 { continue; }
                let clip_ok = !has_view || (ev.y >= view.origin.y && ev.y <= view.origin.y + view.size.height);
                if clip_ok && in_bounds(pb, ev.x, ev.y) {
                    let cnt = s.chart_point_count(ti);
                    if cnt >= 2 {
                        let frac = kui_ui::clamp01((ev.x - pb.origin.x) / pb.size.width);
                        let pi = max(0, min(cnt - 1, round(frac * (cnt - 1)) as i64));
                        s.has_hover = true;
                        s.hover_turn_idx = ti;
                        s.hover_point = pi;
                        s.keyboard_point = pi;
                        found_hover = true;
                        if is_down {
                            let is_monthly_trend = ck == RevenueChartKind.Trend
                                && s.period == RevenueChartPeriod.Monthly
                                && s.turns[ti].chart.current.len >= 9;
                            if !is_monthly_trend {
                                s.dragging_pick = true;
                                s.active_pick = ActivePick {
                                    active: true,
                                    turn_idx: ti,
                                    turn_id: s.turns[ti].id,
                                    anchor: pi,
                                    from: pi,
                                    to: pi,
                                    is_bar: false,
                                    ask_open: false,
                                };
                            }
                        }
                        break;
                    }
                }
            } else if ck == RevenueChartKind.Split {
                let cnt = s.chart_point_count(ti);
                for gi in 0..cnt {
                    let bb = ui.bounds_of(kui_ui::eid_index(key(tk, "sbar"), gi));
                    if in_bounds(bb, ev.x, ev.y) {
                        s.has_hover = true;
                        s.hover_turn_idx = ti;
                        s.hover_point = gi;
                        found_hover = true;
                        break;
                    }
                }
                if found_hover { break; }
            }
        }
        if is_move && !found_hover && !s.dragging_pick {
            s.has_hover = false;
            s.hover_turn_idx = -1;
        }
    }
}

fn update(s: AiChatRevenueScreen&, ui: kui_ui::Ui&, base: u64) {
    s.last_event = AiChatRevenueEvent {};
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    if s.boot_at < 0.0 { s.boot_at = now; }

    // Ensure stable editor IDs & modes
    let comp_ed_id = key(base, "rva-composer-ed");
    if s.composer_editor.id != comp_ed_id {
        s.composer_editor.id = comp_ed_id;
        s.composer_editor.mode = kui::InputMode.InlineMulti;
    }
    let pick_ed_id = key(base, "rva-pick-ed");
    if s.pick_editor.id != pick_ed_id {
        s.pick_editor.id = pick_ed_id;
        s.pick_editor.mode = kui::InputMode.Single;
    }

    // Advance streaming turns & timed states
    for ti in 0..s.turns.len {
        if s.turns[ti].streaming {
            let elapsed_ms = (now - s.turns[ti].stream_started) * 1000.0;
            if rm || elapsed_ms >= 1150.0 {
                s.turns[ti].streaming = false;
            } else {
                ui.request_animation_frame();
            }
            if ti + 1 == s.turns.len { s.scroll_to_bottom = true; }
        }
    }
    if s.copied_turn_idx >= 0 {
        if now - s.copied_at >= 2.45 {
            s.copied_turn_idx = -1;
        } else if !rm {
            ui.request_animation_frame();
        }
    }
    if (s.loading || s.recording) && !rm {
        ui.request_animation_frame();
    }
    if !rm && (now - s.boot_at) < 0.90 {
        ui.request_animation_frame();
    }

    // Track composer focus & auto-close menu on focus
    let comp_focused = ui.is_focused(s.composer_editor.id);
    let pick_focused = ui.is_focused(s.pick_editor.id);
    if comp_focused && !s.editor_focused {
        s.open_menu = ComposerMenu.None;
    }
    s.editor_focused = comp_focused || pick_focused;

    // If AppShell command palette is open, defer keyboard to shell
    if s.shell.cmd_open { return; }

    // Process composer & pick editors
    let comp_ev = kui::edit_input(s.composer_editor, ui);
    if comp_ev == kui::EditEvent.Submitted {
        let draft = str(s.composer_editor.value);
        if s.ask(draft, RevenueChartFocus {}, rm) {
            s.composer_editor.set_text("");
        }
    } else if comp_ev == kui::EditEvent.Cancelled && s.recording {
        s.recording = false;
        s.recording_started = -10.0;
    }

    let pick_ev = kui::edit_input(s.pick_editor, ui);
    if pick_ev == kui::EditEvent.Submitted && s.active_pick.active {
        let foc = s.current_focus_for_pick(s.active_pick);
        let raw = trimmed_slice(s.pick_editor.value);
        let q = if raw.len == 0 && foc.valid {
            str("What drove ", foc.label, "?")
        } else {
            str(s.pick_editor.value)
        };
        if s.ask(q, foc, rm) {
            s.pick_editor.set_text("");
            ui.clear_focus();
        }
    } else if pick_ev == kui::EditEvent.Cancelled {
        s.active_pick = ActivePick {};
        s.dragging_pick = false;
        ui.clear_focus();
    }

    // Inline pick ask box buttons
    let pick_sub_id = kui_ui::eid_hash(str(s.id_str, ":pick-ask-submit"));
    let pick_cls_id = kui_ui::eid_hash(str(s.id_str, ":pick-ask-close"));
    if ui.was_clicked(pick_sub_id) && s.active_pick.active {
        let foc = s.current_focus_for_pick(s.active_pick);
        let raw = trimmed_slice(s.pick_editor.value);
        let q = if raw.len == 0 && foc.valid {
            str("What drove ", foc.label, "?")
        } else {
            str(s.pick_editor.value)
        };
        if s.ask(q, foc, rm) {
            s.pick_editor.set_text("");
            ui.clear_focus();
        }
    }
    if ui.was_clicked(pick_cls_id) {
        s.active_pick = ActivePick {};
        s.dragging_pick = false;
        if ui.is_focused(s.pick_editor.id) { ui.clear_focus(); }
    }

    // Composer toolbar buttons & popover options
    let plus_id = kui_ui::eid_hash(str(s.id_str, ":rva-plus-btn"));
    let appr_id = key(base, "rva-approval-btn");
    let mdl_id = key(base, "rva-model-btn");
    let mic_id = kui_ui::eid_hash(str(s.id_str, ":rva-mic-btn"));
    let send_id = key(base, "rva-send-btn");
    let rec_cancel_id = kui_ui::eid_hash(str(s.id_str, ":rva-rec-cancel"));
    let rec_done_id = key(base, "rva-rec-done");

    if ui.was_clicked(plus_id) {
        s.open_menu = if s.open_menu == ComposerMenu.Add { ComposerMenu.None } else { ComposerMenu.Add };
    }
    if ui.was_clicked(appr_id) {
        s.open_menu = if s.open_menu == ComposerMenu.Approval { ComposerMenu.None } else { ComposerMenu.Approval };
    }
    if ui.was_clicked(mdl_id) {
        s.open_menu = if s.open_menu == ComposerMenu.Model { ComposerMenu.None } else { ComposerMenu.Model };
    }
    if ui.was_clicked(mic_id) {
        s.recording = true;
        s.recording_started = now;
        s.open_menu = ComposerMenu.None;
    }
    if ui.was_clicked(rec_cancel_id) {
        s.recording = false;
        s.recording_started = -10.0;
    }
    if ui.was_clicked(rec_done_id) {
        s.recording = false;
        s.recording_started = -10.0;
        s.composer_editor.set_text("Split Q3 revenue by region");
    }
    if ui.was_clicked(send_id) {
        let draft = str(s.composer_editor.value);
        if s.ask(draft, RevenueChartFocus {}, rm) {
            s.composer_editor.set_text("");
        }
    }

    // Click outside open composer popover menu dismisses it
    if s.open_menu != ComposerMenu.None {
        let menu_eid = match s.open_menu {
            Add => key(base, "rva-add-menu"),
            Approval => key(base, "rva-approval-menu"),
            Model => key(base, "rva-mdl-pill"),
            None => 0,
        };
        let mb = ui.bounds_of(menu_eid);
        let b_plus = ui.bounds_of(plus_id);
        let b_appr = ui.bounds_of(appr_id);
        let b_mdl = ui.bounds_of(mdl_id);
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                if !in_bounds(mb, ev.x, ev.y)
                    && !in_bounds(b_plus, ev.x, ev.y)
                    && !in_bounds(b_appr, ev.x, ev.y)
                    && !in_bounds(b_mdl, ev.x, ev.y)
                {
                    s.open_menu = ComposerMenu.None;
                    break;
                }
            }
        }
    }

    // Popover menu selections (Add, Approval, Model)
    let add_apps: (const u8[:])[4] = ["Stripe", "HubSpot", "Google Drive", "Slack"];
    for ai in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rva-add"), ai)) {
            var exists = false;
            for att in s.attachments {
                if att[..] == add_apps[ai] { exists = true; break; }
            }
            if !exists && s.attachments.len < 4 {
                s.attachments.push(buf24(add_apps[ai]));
            }
            s.open_menu = ComposerMenu.None;
        }
    }
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rva-att-rm"), ai)) {
            var next_atts: (u8[..24])[..4] = [];
            for k in 0..s.attachments.len {
                if k != ai { next_atts.push(s.attachments[k]); }
            }
            s.attachments = next_atts;
            break;
        }
    }
    let appr_modes: RevenueApprovalMode[3] = [
        RevenueApprovalMode.RequestApproval,
        RevenueApprovalMode.AutoReads,
        RevenueApprovalMode.FullAutonomy,
    ];
    for mi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rva-pol"), mi)) {
            s.approval_mode = appr_modes[mi];
            s.open_menu = ComposerMenu.None;
        }
    }
    for mi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rva-mdl"), mi)) {
            s.selected_model = mi;
            s.open_menu = ComposerMenu.None;
        }
    }

    // Work panel artifact tabs & Copy CSV
    let art_kinds: RevenueArtifactKind[3] = [
        RevenueArtifactKind.StripeLedger,
        RevenueArtifactKind.HubSpotDeals,
        RevenueArtifactKind.WeeklyCsv,
    ];
    for ki in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "art-tab"), ki)) {
            s.artifact_kind = art_kinds[ki];
            s.has_artifact = true;
        }
    }
    let art_copy_id = kui_ui::eid_hash(str(s.id_str, ":art-copy-csv"));
    if ui.was_clicked(art_copy_id) {
        let _ = kui::clipboard_write(ui, SAMPLE_CSV);
        s.push_toast(kui::tr(ui, "Copied CSV to clipboard", "已复制 CSV 到剪贴板"));
    }

    // Empty starter chips
    if s.empty || s.turns.len == 0 {
        let starters: (const u8[:])[4] = [
            "How did revenue develop last quarter?",
            "Split it by region",
            "Forecast Q4",
            "Why did week 35 jump?",
        ];
        for si in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(key(base, "starter"), si)) {
                let _ = s.ask(starters[si], RevenueChartFocus {}, rm);
                break;
            }
        }
    }

    // Per-turn controls (period toggle, split grouping, bar clicks, sources, SQL, copy/export/like/regen, follow-up chips)
    if !s.loading && !s.empty {
        let n_turns = s.turns.len;
        for ti in 0..n_turns {
            if s.turns[ti].is_user || s.turns[ti].streaming { continue; }
            let tk = turn_key(base, ti);

            // Trend Weekly/Monthly toggle
            if ui.was_clicked(key(tk, "per-weekly")) {
                s.period = RevenueChartPeriod.Weekly;
                s.active_pick = ActivePick {};
                s.dragging_pick = false;
            }
            if ui.was_clicked(key(tk, "per-monthly")) {
                s.period = RevenueChartPeriod.Monthly;
                s.active_pick = ActivePick {};
                s.dragging_pick = false;
            }

            // Split Regions/Plans toggle
            if ui.was_clicked(key(tk, "sgrp-reg")) {
                s.split_grouping = RevenueSplitGrouping.ByRegion;
                s.active_pick = ActivePick {};
                s.dragging_pick = false;
            }
            if ui.was_clicked(key(tk, "sgrp-pln")) {
                s.split_grouping = RevenueSplitGrouping.ByPlan;
                s.active_pick = ActivePick {};
                s.dragging_pick = false;
            }

            // Split bar clicks -> open pick ask box
            if s.turns[ti].chart.kind == RevenueChartKind.Split {
                let gcnt = s.chart_point_count(ti);
                for gi in 0..gcnt {
                    if ui.was_clicked(kui_ui::eid_index(key(tk, "sbar"), gi)) {
                        s.active_pick = ActivePick {
                            active: true,
                            turn_idx: ti,
                            turn_id: s.turns[ti].id,
                            anchor: gi,
                            from: gi,
                            to: gi,
                            is_bar: true,
                            ask_open: true,
                        };
                        s.finish_drag_pick(ui);
                        break;
                    }
                }
            }

            // Source pills
            let src_len = s.turns[ti].sources.len;
            for si in 0..src_len {
                if ui.was_clicked(kui_ui::eid_index(key(tk, "src"), si)) {
                    let src_name = s.turns[ti].sources[si];
                    let kind = if kui::contains_ci(src_name, "hubspot") {
                        RevenueArtifactKind.HubSpotDeals
                    } else {
                        RevenueArtifactKind.StripeLedger
                    };
                    s.open_artifact(kind);
                    s.emit(AiChatRevenueEventKind.OpenSource, src_name);
                }
            }

            // SQL toggle & Copy SQL
            if ui.was_clicked(key(tk, "sql-btn")) {
                s.turns[ti].sql_expanded = !s.turns[ti].sql_expanded;
            }
            let cp_sql_id = kui_ui::eid_hash(str(s.id_str, ":copy-sql:", ti));
            if ui.was_clicked(cp_sql_id) {
                let snippet = sql_for_turn(s.turns[ti]);
                let _ = kui::clipboard_write(ui, snippet);
                s.push_toast(kui::tr(ui, "Copied SQL query", "已复制 SQL 查询"));
            }

            // Footer action buttons: Copy, Export, Like, Regenerate
            if ui.was_clicked(key(tk, "act-copy")) {
                let txt = s.turns[ti].text;
                let tid = s.turns[ti].id;
                let _ = kui::clipboard_write(ui, txt);
                s.copied_turn_idx = ti;
                s.copied_at = now;
                s.push_toast(kui::tr(ui, "Copied summary to clipboard", "已复制分析摘要"));
                s.emit(AiChatRevenueEventKind.CopyAnswer, tid);
            }
            if ui.was_clicked(key(tk, "act-dl")) {
                let tid = s.turns[ti].id;
                s.open_artifact(RevenueArtifactKind.WeeklyCsv);
                s.push_toast(kui::tr(ui, "Opened Q3 weekly revenue sheet", "已打开 Q3 周度营收表"));
                s.emit(AiChatRevenueEventKind.ExportSheet, tid);
            }
            if ui.was_clicked(key(tk, "act-like")) {
                s.turns[ti].liked = !s.turns[ti].liked;
                let liked_now = s.turns[ti].liked;
                let tid = s.turns[ti].id;
                s.emit(AiChatRevenueEventKind.Feedback, tid, liked_now);
            }
            let regen_id = kui_ui::eid_hash(str(s.id_str, ":act-regen:", ti));
            if ui.was_clicked(regen_id) {
                let tid = s.turns[ti].id;
                if !rm {
                    s.turns[ti].streaming = true;
                    s.turns[ti].stream_started = now;
                    ui.request_animation_frame();
                }
                s.emit(AiChatRevenueEventKind.Regenerate, tid);
            }

            // Follow-up chips
            let next_len = s.turns[ti].next.len;
            var asked_chip = false;
            for ni in 0..next_len {
                if ui.was_clicked(kui_ui::eid_index(key(tk, "next"), ni)) {
                    let prompt_copy = s.turns[ti].next[ni];
                    let _ = s.ask(prompt_copy, RevenueChartFocus {}, rm);
                    asked_chip = true;
                    break;
                }
            }
            if asked_chip { break; }
        }

        // Pointer hover & week-range brush dragging
        s.handle_plot_pointer(ui, base);
    }

    // Screen-level keyboard shortcuts
    s.handle_keyboard(ui);

    // Cache last states for exit animations
    if s.open_menu != ComposerMenu.None { s.last_menu = s.open_menu; }
    if s.attachments.len > 0 { s.last_attachments = s.attachments; }
    if s.has_hover {
        s.has_last_hover = true;
        s.last_hover_turn_idx = s.hover_turn_idx;
        s.last_hover_point = s.hover_point;
    }
    if s.active_pick.active && s.active_pick.ask_open {
        let f = s.current_focus_for_pick(s.active_pick);
        if f.valid {
            s.last_pick_turn_idx = s.active_pick.turn_idx;
            s.last_pick_is_bar = s.active_pick.is_bar;
            s.last_pick_focus = f;
        }
    }
}

// --- Vector chart drawing primitives ---

fn paint_dashed_segment(
    dl: kui_ui::DrawList&,
    p0: kgpui::Point,
    p1: kgpui::Point,
    color: kgpui::Hsla,
    stroke_w: f32,
    dash: f32,
    gap: f32,
) {
    let dx = p1.x - p0.x;
    let dy = p1.y - p0.y;
    let dist = sqrt(dx * dx + dy * dy);
    if dist <= 0.5 { return; }
    let step = dash + gap;
    var d: f32 = 0.0;
    var pb = kui_ui::PathBuilder { .. };
    while d < dist {
        let t0 = d / dist;
        let t1 = min(1.0, (d + dash) / dist);
        pb.move_to(kui_ui::point(p0.x + dx * t0, p0.y + dy * t0));
        pb.line_to(kui_ui::point(p0.x + dx * t1, p0.y + dy * t1));
        d += step;
    }
    pb.stroke_into(dl, stroke_w, color, false);
}

fn paint_ringed_dot(
    dl: kui_ui::DrawList&,
    center: kgpui::Point,
    inner_r: f32,
    ring_w: f32,
    fill_c: kgpui::Hsla,
    ring_c: kgpui::Hsla,
) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(center.x, center.y, inner_r + ring_w, 20);
    pb.fill_into(dl, ring_c);
    pb.reset();
    pb.add_circle(center.x, center.y, inner_r, 20);
    pb.fill_into(dl, fill_c);
}

// --- Visual sub-components ---

fn analyst_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla, busy: bool, elapsed_ms: f32, reduced: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("RevenueAnalyst");
    var grid = kui_ui::div(ui)
        .size(16.0).flex_none()
        .flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let i = r * 3 + c;
            let on = cells[i];
            let alpha: f32 = if busy && !reduced {
                let phase = ((elapsed_ms + kui::AGENT_WAVE_MS[i]) / 1200.0) * TAU;
                let wave = 0.58 + 0.42 * cos(phase);
                if on { wave } else { 0.16 * wave }
            } else if on {
                1.0
            } else {
                0.0
            };
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.75).bg(color.opacity(alpha)));
        }
        grid = grid.child(row);
    }
    grid
}

fn render_kpi_card(
    ui: kui_ui::Ui&,
    kpi: const RevenueKpi&,
    edge: kgpui::Hsla,
    good_c: kgpui::Hsla,
    bad_c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .w_full().min_w_0()
        .px_pad(14.0).py_pad(12.0)
        .rounded(12.0).bg(p.card).border_1().border_color(edge)
        .flex_col().gap(2.0)
        .child(kui_ui::text_el(ui, kpi.label).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
        .child(kui_ui::text_el(ui, kpi.value).text_size(20.0).line_height(28.0).font_medium().text_color(p.ink).truncate());
    if kpi.has_change {
        card = card.child(
            kui_ui::text_el(ui, kpi.change)
                .text_size(12.0).line_height(16.0)
                .text_color(if kpi.good { good_c } else { bad_c })
                .truncate()
        );
    }
    card
}

fn render_action_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    svg_markup: const u8[:],
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let act_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(eid, "act-t"), if active { 1.0 } else { 0.0 }, 0.18));
    let fg = kui::pro_mix_color(p.muted, p.blue, act_t);
    let bg = kui::pro_mix_color(kgpui::transparent_black(), p.accent_soft, act_t);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row().items_center().justify_center()
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, svg_markup, 14.0, 24.0, fg))
}

fn render_pick_ask_box(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    focus: const RevenueChartFocus&,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ph = kui::tr(ui, "Ask about this selection…", "针对所选区间提问…");
    let ask_btn, _ = kui::pro_btn(
        ui,
        str(s.id_str, ":pick-ask-submit"),
        kui::tr(ui, "Ask", "提问"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    let close_btn, _ = kui::pro_icon_btn(
        ui,
        str(s.id_str, ":pick-ask-close"),
        kui::ProIcon.Close,
        kui::tr(ui, "Cancel selection", "取消选择"),
        24.0,
        false,
    );
    kui_ui::div(ui)
        .w_full()
        .px_pad(12.0).py_pad(8.0)
        .rounded(11.0)
        .bg(if p.dark { kui_ui::rgb(0x232327) } else { p.subtle })
        .border_1().border_color(rva_edge)
        .flex_row().flex_wrap().items_center().gap(10.0)
        .child(
            kui_ui::div(ui)
                .px_pad(8.0).py_pad(2.0).rounded(6.0).bg(rva_blue.opacity(0.12))
                .flex_row().items_center()
                .child(
                    kui_ui::text_el(ui, str(focus.label, " · ", focus.detail))
                        .text_size(12.0).font_medium().text_color(rva_blue).whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_1().min_w(140.0).h(22.0).flex_row().items_center()
                .child(kui::input_line(ui, s.pick_editor, ph, 13.0, 22.0, p.ink, p.muted, p.accent_soft))
        )
        .child(ask_btn)
        .child(close_btn)
}

fn render_trend_figure(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    ti: i64,
    tk: u64,
    thread_w: f32,
    narrow: bool,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let turn .= s.turns[ti];
    let ch .= turn.chart;
    let is_monthly = s.period == RevenueChartPeriod.Monthly && ch.current.len >= 9;

    var disp_labels: (u8[..16])[..16] = [];
    var disp_cur: f64[..16] = [];
    var disp_prev: f64[..16] = [];
    var has_disp_mark = false;
    var disp_mark: i64 = 0;
    var y_top: f64 = 150.0;
    var y_mid: f64 = 100.0;
    var y_bot: f64 = 50.0;

    if is_monthly {
        let chunk = max(1, ch.current.len / 3);
        var m0_c: f64 = 0.0; var m1_c: f64 = 0.0; var m2_c: f64 = 0.0;
        var m0_p: f64 = 0.0; var m1_p: f64 = 0.0; var m2_p: f64 = 0.0;
        for i in 0..ch.current.len {
            if i < chunk { m0_c += ch.current[i]; }
            else if i < chunk * 2 { m1_c += ch.current[i]; }
            else { m2_c += ch.current[i]; }
        }
        for i in 0..ch.previous.len {
            if i < chunk { m0_p += ch.previous[i]; }
            else if i < chunk * 2 { m1_p += ch.previous[i]; }
            else { m2_p += ch.previous[i]; }
        }
        disp_labels.push(buf16("Jul"));
        disp_labels.push(buf16("Aug"));
        disp_labels.push(buf16("Sep"));
        disp_cur.push(m0_c); disp_cur.push(m1_c); disp_cur.push(m2_c);
        disp_prev.push(m0_p); disp_prev.push(m1_p); disp_prev.push(m2_p);
        has_disp_mark = true;
        disp_mark = 2;
        y_top = 600.0; y_mid = 400.0; y_bot = 200.0;
    } else {
        for l in ch.labels { disp_labels.push(l); }
        for v in ch.current { disp_cur.push(v); }
        for v in ch.previous { disp_prev.push(v); }
        has_disp_mark = ch.has_mark;
        disp_mark = ch.mark;
    }

    let n = disp_cur.len;
    let has_pick = s.active_pick.active && s.active_pick.turn_idx == ti && !s.active_pick.is_bar && !is_monthly;
    var active_idx: i64 = -1;
    if !has_pick {
        if s.has_hover && s.hover_turn_idx == ti && s.hover_point >= 0 && s.hover_point < n {
            active_idx = s.hover_point;
        } else if has_disp_mark && disp_mark >= 0 && disp_mark < n {
            active_idx = disp_mark;
        }
    }

    let prev_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.42) } else { kgpui::hsla(240.0 / 360.0, 0.05, 0.22, 0.42) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.095) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let guide_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.24) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.18) };
    let area_top_alpha: f32 = if p.dark { 0.24 } else { 0.16 };
    let card_bg = p.card;

    let min_y = y_bot as f32;
    let span_y = max(1.0, (y_top - y_bot) as f32);

    var cur_norm: f32[..16] = [];
    for i in 0..n {
        let target_ny = kui_ui::clamp01(((disp_cur[i] as f32) - min_y) / span_y);
        let sn = kui_ui::clamp01(kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "tr-cy"), i), target_ny, 0.28));
        cur_norm.push(sn);
    }
    var prev_norm: f32[..16] = [];
    for i in 0..disp_prev.len {
        let target_ny = kui_ui::clamp01(((disp_prev[i] as f32) - min_y) / span_y);
        let sn = kui_ui::clamp01(kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "tr-py"), i), target_ny, 0.28));
        prev_norm.push(sn);
    }

    let denom: f32 = max(1, n - 1);
    var fallback_idx: i64 = 0;
    if active_idx >= 0 { fallback_idx = active_idx; }
    else if s.has_last_hover && s.last_hover_turn_idx == ti && s.last_hover_point >= 0 && s.last_hover_point < n {
        fallback_idx = s.last_hover_point;
    } else if has_disp_mark && disp_mark >= 0 && disp_mark < n {
        fallback_idx = disp_mark;
    }
    if n > 0 { fallback_idx = max(0, min(n - 1, fallback_idx)); }

    let marker_tx = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "tr-mtx"), fallback_idx / denom, 0.18));
    let m_cy_tgt: f32 = if fallback_idx < cur_norm.len { cur_norm[fallback_idx] } else { 0.5 };
    let m_py_tgt: f32 = if fallback_idx < prev_norm.len { prev_norm[fallback_idx] } else { 0.4 };
    let marker_cy = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "tr-mcy"), m_cy_tgt, 0.18));
    let marker_py = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "tr-mpy"), m_py_tgt, 0.18));

    var s_lo: f32 = 0.0;
    var s_hi: f32 = 0.0;
    var single_pick = false;
    if has_pick {
        let lo_t = min(s.active_pick.from, s.active_pick.to) / denom;
        let hi_t = max(s.active_pick.from, s.active_pick.to) / denom;
        s_lo = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "tr-blo"), lo_t, 0.16));
        s_hi = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "tr-bhi"), hi_t, 0.16));
        single_pick = s.active_pick.from == s.active_pick.to;
    }

    let elapsed_s = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let reveal: f32 = if reduced { 1.0 } else { kui::pro_ease(kui_ui::clamp01(elapsed_s / 0.85)) };
    let show_marker = active_idx >= 0;

    let card_pad: f32 = if narrow { 10.0 } else { 14.0 };
    let axis_lbl_top = format_k_dollars(y_top);
    let axis_w = max(32.0, ceil(kui_ui::measure_text_width(axis_lbl_top, 11.0)) + 2.0);
    let plot_id = key(tk, "trend-plot");
    let measured_pw = ui.bounds_of(plot_id).size.width;
    let est_pw = max(120.0, thread_w - 2.0 * card_pad - 2.0 - axis_w - 10.0);
    let bw = if measured_pw > 16.0 { measured_pw } else { est_pw };
    let bh: f32 = 152.0;

    // Paint trend vector canvas (grid, range brush band, dashed last year, vertical gradient area fill, solid curve, markers)
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if bw > 8.0 && cur_norm.len >= 2 {
        // 3 horizontal grid hairlines (top, middle, bottom)
        for gi in 0..3 {
            let gy = gi * 0.5 * bh;
            pb.reset();
            pb.move_to(kui_ui::point(0.0, gy));
            pb.line_to(kui_ui::point(bw, gy));
            pb.stroke_into(dl, 1.0, grid_stroke, false);
        }

        // Spring-animated week-range brush band
        if has_pick {
            let x0 = if single_pick { max(0.0, s_lo * bw - 12.0) } else { s_lo * bw };
            let x1 = if single_pick { min(bw, s_hi * bw + 12.0) } else { s_hi * bw };
            pb.reset();
            pb.add_rect(x0, 0.0, max(2.0, x1 - x0), bh);
            pb.fill_into(dl, rva_blue.opacity(0.11));
            pb.reset();
            pb.move_to(kui_ui::point(x0, 0.0));
            pb.line_to(kui_ui::point(x0, bh));
            pb.move_to(kui_ui::point(x1, 0.0));
            pb.line_to(kui_ui::point(x1, bh));
            pb.stroke_into(dl, 1.0, rva_blue.opacity(0.55), false);
        }

        // Dashed previous-year curve (3px dash, 3px gap, 1.25px stroke)
        if prev_norm.len >= 2 {
            for i in 0..(prev_norm.len - 1) {
                let p0 = kui_ui::point(i / denom * bw, (1.0 - prev_norm[i]) * bh);
                let p1 = kui_ui::point((i + 1) / denom * bw, (1.0 - prev_norm[i + 1]) * bh);
                paint_dashed_segment(dl, p0, p1, prev_stroke, 1.25, 3.0, 3.0);
            }
        }

        // Vertical linear-gradient area fill under current series (top alpha -> 0.0 at bottom)
        let vis_n = max(2, min(cur_norm.len, (ceil((cur_norm.len - 1) * reveal) as i64) + 1));
        var poly_top_y = bh;
        for i in 0..vis_n {
            let py = (1.0 - cur_norm[i]) * bh;
            if py < poly_top_y { poly_top_y = py; }
        }
        let grad_span = max(1.0, bh - poly_top_y);
        let top_rgba = kui_ui::to_rgba(rva_blue.opacity(area_top_alpha));
        let tri_start = dl.begin_tris();
        for i in 0..(vis_n - 1) {
            let x0 = i / denom * bw;
            let y0 = (1.0 - cur_norm[i]) * bh;
            let x1 = (i + 1) / denom * bw;
            let y1 = (1.0 - cur_norm[i + 1]) * bh;
            let a0 = top_rgba.a * kui_ui::clamp01(1.0 - (y0 - poly_top_y) / grad_span);
            let a1 = top_rgba.a * kui_ui::clamp01(1.0 - (y1 - poly_top_y) / grad_span);
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: a0 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: a1 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: bh, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: 0.0 });
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: a0 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: bh, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: 0.0 });
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: bh, r: top_rgba.r, g: top_rgba.g, b: top_rgba.b, a: 0.0 });
        }
        dl.end_tris(tri_start);

        // Solid current-year curve (1.85px stroke)
        pb.reset();
        for i in 0..vis_n {
            let pt = kui_ui::point(i / denom * bw, (1.0 - cur_norm[i]) * bh);
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.85, rva_blue, true);

        // Spring-gliding active vertical hairline + ringed dots
        if show_marker && fallback_idx < vis_n {
            let mx = marker_tx * bw;
            let cur_pt = kui_ui::point(mx, (1.0 - marker_cy) * bh);
            let prev_pt = kui_ui::point(mx, (1.0 - marker_py) * bh);
            pb.reset();
            pb.move_to(kui_ui::point(mx, 0.0));
            pb.line_to(kui_ui::point(mx, bh));
            pb.stroke_into(dl, 1.0, guide_stroke, false);
            if prev_norm.len > 0 {
                paint_ringed_dot(dl, prev_pt, 3.0, 2.0, prev_stroke, card_bg);
            }
            paint_ringed_dot(dl, cur_pt, 4.0, 2.0, rva_blue, card_bg);
        }
    }

    // Presence-animated dynamic tooltip overlay (left/right flip around marker_tx > 0.52)
    let tip_amt = kui::pro_phase(ui, key(tk, "tr-tip-pres"), show_marker && n > 0, 0.16, 0.12);
    var plot_box = kui_ui::div(ui)
        .id_u64(plot_id)
        .relative().w_full().h(bh)
        .cursor(kgpui::CursorStyle.Crosshair)
        .child(kui_ui::canvas_el(ui, bw, bh, dl.vertices));

    if tip_amt > 0.005 && n > 0 {
        let e = kui::pro_ease(tip_amt);
        let ai = fallback_idx;
        let roll_cur, cur_dy = kui::pro_rolling_value(ui, key(tk, "tr-tip-cur"), disp_cur[ai]);
        let cur_lbl = format_k_dollars_comma(roll_cur);
        let raw_prev: f64 = if ai < disp_prev.len { disp_prev[ai] } else { 0.0 };
        let roll_prev, prev_dy = kui::pro_rolling_value(ui, key(tk, "tr-tip-prv"), raw_prev);
        let prev_lbl = format_k_dollars_comma(roll_prev);
        let on_left = marker_tx > 0.52;
        let tip_w: f32 = 152.0;
        let tip_left = if on_left {
            max(4.0, marker_tx * bw - tip_w - 12.0)
        } else {
            min(max(4.0, bw - tip_w - 4.0), marker_tx * bw + 12.0)
        };
        let tip_box = kui_ui::div(ui)
            .id_u64(key(tk, "tr-tip"))
            .absolute()
            .left(tip_left)
            .top(-2.0 + 4.0 * (1.0 - e))
            .opacity(e)
            .min_w(148.0).w(tip_w)
            .px_pad(10.0).py_pad(7.0)
            .rounded(10.0)
            .bg(if p.dark { kui_ui::rgb(0x252528) } else { p.card })
            .border_1().border_color(p.line_strong)
            .flex_col().gap(4.0)
            .child(kui_ui::text_el(ui, disp_labels[ai]).text_size(12.5).font_medium().text_color(p.strong))
            .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::div(ui).size(7.0).rounded(2.0).bg(rva_blue))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "This year", "今年")).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, cur_lbl).relative().top(cur_dy).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::div(ui).w(7.0).h(2.0).rounded(1.0).bg(prev_stroke))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Last year", "去年")).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, prev_lbl).relative().top(prev_dy).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        plot_box = plot_box.child(tip_box);
    }

    // Invisible interactive columns for hover & click-drag brushing
    var hit_strip = kui_ui::div(ui).absolute().inset_0().flex_row();
    for pi in 0..n {
        hit_strip = hit_strip.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(tk, "tpt"), pi))
                .flex_1().h_full()
                .cursor(kgpui::CursorStyle.Crosshair)
        );
    }
    plot_box = plot_box.child(hit_strip);

    // Header legend + Weekly/Monthly segmented pill with sliding pro_pill_indicator
    var legend_row = kui_ui::div(ui).flex_row().items_center().gap(12.0).flex_wrap()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(rva_blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "This year", "今年")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(2.0)
                        .child(kui_ui::div(ui).w(4.0).h(2.5).rounded(1.0).bg(prev_stroke))
                        .child(kui_ui::div(ui).w(4.0).h(2.5).rounded(1.0).bg(prev_stroke))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Last year", "去年")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    if !narrow && ch.current.len >= 9 {
        let pill_track = key(tk, "per-pill");
        let w_tab_id = key(tk, "per-weekly");
        let m_tab_id = key(tk, "per-monthly");
        let sel_tab_id = if is_monthly { m_tab_id } else { w_tab_id };
        let pill_ready = ui.bounds_of(pill_track).size.width >= 1.0 && ui.bounds_of(sel_tab_id).size.height >= 1.0;

        let pill = kui_ui::div(ui)
            .id_u64(pill_track)
            .relative().h(22.0).p(2.0).rounded_full().bg(p.chip)
            .flex_row().items_center().gap(2.0)
            .child(kui::pro_pill_indicator(ui, pill_track, sel_tab_id, 999.0, p.card, p.line, !p.dark))
            .child(
                kui_ui::div(ui)
                    .id_u64(w_tab_id).role(kgpui::Role.Tab).tab_index(0).selected(!is_monthly)
                    .relative().h(18.0).px_pad(7.0).rounded_full()
                    .bg(if !is_monthly && !pill_ready { p.card } else { kgpui::transparent_black() })
                    .focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Weekly", "周"))
                            .text_size(11.0).whitespace_nowrap()
                            .font_weight(if !is_monthly { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if !is_monthly { p.ink } else { p.muted })
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(m_tab_id).role(kgpui::Role.Tab).tab_index(0).selected(is_monthly)
                    .relative().h(18.0).px_pad(7.0).rounded_full()
                    .bg(if is_monthly && !pill_ready { p.card } else { kgpui::transparent_black() })
                    .focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Monthly", "月"))
                            .text_size(11.0).whitespace_nowrap()
                            .font_weight(if is_monthly { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if is_monthly { p.ink } else { p.muted })
                    )
            );
        legend_row = legend_row.child(pill);
    }

    // X-axis labels
    let first_lbl = if n > 0 { disp_labels[0] } else { buf16("") };
    let mid_lbl = if n > 0 { disp_labels[n / 2] } else { buf16("") };
    let last_lbl = if n > 0 { disp_labels[n - 1] } else { buf16("") };

    let plot_row = kui_ui::div(ui)
        .w_full().flex_row().gap(10.0)
        .child(
            kui_ui::div(ui).h(bh).w(axis_w).flex_none().flex_col().justify_between().items_end()
                .child(kui_ui::text_el(ui, format_k_dollars(y_top)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, format_k_dollars(y_mid)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, format_k_dollars(y_bot)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0)
                .child(plot_box)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, first_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, mid_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, last_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
        );

    let anim_plot = kui::pro_view_transition(ui, key(tk, "tr-mode-vtx"), if is_monthly { 1 } else { 0 }, plot_row);

    var card = kui_ui::div(ui)
        .id_u64(key(tk, "trend-card"))
        .w_full()
        .px_pad(card_pad).pt(if narrow { 12.0 } else { 14.0 }).pb(10.0)
        .rounded(14.0).bg(p.card).border_1().border_color(rva_edge)
        .flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, if turn.has_caption { turn.caption[..] } else { "" }).text_size(12.5).text_color(p.muted))
                .child(legend_row)
        );

    // Presence-animated inline pick ask popover
    let is_ask_open = has_pick && s.active_pick.ask_open;
    let ask_amt = kui::pro_phase(ui, key(tk, "tr-ask-pres"), is_ask_open, 0.18, 0.13);
    if ask_amt > 0.005 {
        let foc = if is_ask_open {
            s.current_focus_for_pick(s.active_pick)
        } else if s.last_pick_turn_idx == ti && !s.last_pick_is_bar {
            s.last_pick_focus
        } else {
            RevenueChartFocus {}
        };
        if foc.valid {
            let e = kui::pro_ease(ask_amt);
            card = card.child(
                kui_ui::div(ui)
                    .w_full().max_h(64.0 * e).overflow_hidden().opacity(e).relative().top(-4.0 * (1.0 - e))
                    .child(s.render_pick_ask_box(ui, foc, rva_blue, rva_edge, p))
            );
        }
    }

    card
        .child(anim_plot)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Drag across the chart to ask about those weeks", "在图表上横向拖动即可针对所选周提问"))
                .text_size(12.0).text_color(p.faint)
        )
}

fn render_forecast_figure(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    ti: i64,
    tk: u64,
    thread_w: f32,
    narrow: bool,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let turn .= s.turns[ti];
    let ch .= turn.chart;
    let n = ch.labels.len;

    let has_pick = s.active_pick.active && s.active_pick.turn_idx == ti && !s.active_pick.is_bar;
    var active_idx: i64 = -1;
    if !has_pick && n > 0 {
        if s.has_hover && s.hover_turn_idx == ti && s.hover_point >= 0 && s.hover_point < n {
            active_idx = s.hover_point;
        } else {
            active_idx = n - 1;
        }
    }

    let violet_c = if p.dark { kui_ui::rgb(0xa78bfa) } else { kui_ui::rgb(0x7c3aed) };
    let target_c = if p.dark { p.amber.opacity(0.78) } else { kui_ui::rgb(0xd97706) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.095) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let fc_band_alpha: f32 = if p.dark { 0.16 } else { 0.12 };
    let card_bg = p.card;
    let min_v: f32 = 60.0;
    let span: f32 = 100.0;
    let denom: f32 = max(1, n - 1);

    var act_idx: i64[..16] = [];
    var act_val: f32[..16] = [];
    for i in 0..n {
        if i < ch.has_actual.len && ch.has_actual[i] {
            let sv = kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "fc-av"), i), ch.actual[i] as f32, 0.28);
            act_idx.push(i);
            act_val.push(sv);
        }
    }
    var fc_idx: i64[..16] = [];
    var fc_val: f32[..16] = [];
    for i in 0..n {
        if i < ch.has_forecast.len && ch.has_forecast[i] {
            let sv = kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "fc-fv"), i), ch.forecast[i] as f32, 0.28);
            fc_idx.push(i);
            fc_val.push(sv);
        }
    }

    let marker_ai = if active_idx >= 0 { active_idx } else { max(0, n - 1) };
    var marker_raw_val: f64 = 110.0;
    var marker_is_actual = false;
    if marker_ai < ch.has_actual.len && ch.has_actual[marker_ai] {
        marker_raw_val = ch.actual[marker_ai];
        marker_is_actual = true;
    } else if marker_ai < ch.has_forecast.len && ch.has_forecast[marker_ai] {
        marker_raw_val = ch.forecast[marker_ai];
    }

    let marker_tx = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "fc-mtx"), marker_ai / denom, 0.18));
    let marker_val = kui::pro_spring_f32(ui, key(tk, "fc-mval"), marker_raw_val as f32, 0.18);

    var s_lo: f32 = 0.0;
    var s_hi: f32 = 0.0;
    var single_pick = false;
    if has_pick {
        let lo_t = min(s.active_pick.from, s.active_pick.to) / denom;
        let hi_t = max(s.active_pick.from, s.active_pick.to) / denom;
        s_lo = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "fc-blo"), lo_t, 0.16));
        s_hi = kui_ui::clamp01(kui::pro_spring_f32(ui, key(tk, "fc-bhi"), hi_t, 0.16));
        single_pick = s.active_pick.from == s.active_pick.to;
    }

    let card_pad: f32 = if narrow { 10.0 } else { 14.0 };
    let axis_w: f32 = 34.0;
    let plot_id = key(tk, "fc-plot");
    let measured_pw = ui.bounds_of(plot_id).size.width;
    let est_pw = max(120.0, thread_w - 2.0 * card_pad - 2.0 - axis_w - 10.0);
    let bw = if measured_pw > 16.0 { measured_pw } else { est_pw };
    let bh: f32 = 152.0;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if bw > 8.0 && n >= 2 {
        for gi in 0..3 {
            let gy = gi * 0.5 * bh;
            pb.reset();
            pb.move_to(kui_ui::point(0.0, gy));
            pb.line_to(kui_ui::point(bw, gy));
            pb.stroke_into(dl, 1.0, grid_stroke, false);
        }

        if has_pick {
            let x0 = if single_pick { max(0.0, s_lo * bw - 12.0) } else { s_lo * bw };
            let x1 = if single_pick { min(bw, s_hi * bw + 12.0) } else { s_hi * bw };
            pb.reset();
            pb.add_rect(x0, 0.0, max(2.0, x1 - x0), bh);
            pb.fill_into(dl, violet_c.opacity(0.11));
        }

        if ch.has_target {
            let ty = (1.0 - kui_ui::clamp01(((ch.target as f32) - min_v) / span)) * bh;
            paint_dashed_segment(dl, kui_ui::point(0.0, ty), kui_ui::point(bw, ty), target_c, 1.1, 4.0, 4.0);
        }

        if act_idx.len >= 2 {
            pb.reset();
            for k in 0..act_idx.len {
                let x = act_idx[k] / denom * bw;
                let y = (1.0 - kui_ui::clamp01((act_val[k] - min_v) / span)) * bh;
                if k == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
            }
            pb.stroke_into(dl, 1.7, rva_blue, true);
        }

        if fc_idx.len >= 2 {
            // Confidence band polygon
            let band_rgba = kui_ui::to_rgba(violet_c.opacity(fc_band_alpha));
            let tstart = dl.begin_tris();
            for k in 0..(fc_idx.len - 1) {
                let sp0: f32 = 4.0 + k * 1.6;
                let sp1: f32 = 4.0 + (k + 1) * 1.6;
                let x0 = fc_idx[k] / denom * bw;
                let x1 = fc_idx[k + 1] / denom * bw;
                let y0_hi = (1.0 - kui_ui::clamp01((fc_val[k] + sp0 - min_v) / span)) * bh;
                let y1_hi = (1.0 - kui_ui::clamp01((fc_val[k + 1] + sp1 - min_v) / span)) * bh;
                let y1_lo = (1.0 - kui_ui::clamp01((fc_val[k + 1] - sp1 - min_v) / span)) * bh;
                let y0_lo = (1.0 - kui_ui::clamp01((fc_val[k] - sp0 - min_v) / span)) * bh;
                dl.emit_tri(x0, y0_hi, x1, y1_hi, x1, y1_lo, band_rgba);
                dl.emit_tri(x0, y0_hi, x1, y1_lo, x0, y0_lo, band_rgba);
            }
            dl.end_tris(tstart);

            // Dashed forecast curve (1.6px, 3.5px dash / 3.0px gap)
            for k in 0..(fc_idx.len - 1) {
                let p0 = kui_ui::point(fc_idx[k] / denom * bw, (1.0 - kui_ui::clamp01((fc_val[k] - min_v) / span)) * bh);
                let p1 = kui_ui::point(fc_idx[k + 1] / denom * bw, (1.0 - kui_ui::clamp01((fc_val[k + 1] - min_v) / span)) * bh);
                paint_dashed_segment(dl, p0, p1, violet_c, 1.6, 3.5, 3.0);
            }
        }

        if active_idx >= 0 {
            let m_ty = 1.0 - kui_ui::clamp01((marker_val - min_v) / span);
            let m_pt = kui_ui::point(marker_tx * bw, m_ty * bh);
            paint_ringed_dot(dl, m_pt, 4.0, 2.0, if marker_is_actual { rva_blue } else { violet_c }, card_bg);
        }
    }

    var hit_strip = kui_ui::div(ui).absolute().inset_0().flex_row();
    for pi in 0..n {
        hit_strip = hit_strip.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(tk, "fcpt"), pi))
                .flex_1().h_full()
                .cursor(kgpui::CursorStyle.Crosshair)
        );
    }

    let plot_box = kui_ui::div(ui)
        .id_u64(plot_id)
        .relative().w_full().h(bh)
        .cursor(kgpui::CursorStyle.Crosshair)
        .child(kui_ui::canvas_el(ui, bw, bh, dl.vertices))
        .child(hit_strip);

    // Dynamic readout + rolling value
    var right_hdr = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(12.0);
    if active_idx >= 0 && active_idx < n {
        let roll_v, roll_dy = kui::pro_rolling_value(ui, key(tk, "fc-readout-val"), marker_raw_val);
        let kind_str = if marker_is_actual { kui::tr(ui, "Actual", "实际") } else { kui::tr(ui, "Forecast", "预测") };
        let readout_s = str(ch.labels[active_idx], " · ", kind_str, " ", format_k_dollars_comma(roll_v));
        right_hdr = right_hdr.child(
            kui_ui::text_el(ui, readout_s)
                .relative().top(roll_dy)
                .text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()
        );
    }
    right_hdr = right_hdr
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(rva_blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Actual", "实际")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(violet_c))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Forecast", "预测")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    let pace_ratio: f32 = if ch.has_target && ch.target > 0.0 {
        let cur_v = if active_idx >= 0 { marker_raw_val } else { 121.0 };
        kui_ui::clampf((cur_v / (ch.target * 1.2)) as f32, 0.08, 1.0)
    } else {
        0.88
    };

    var card = kui_ui::div(ui)
        .id_u64(key(tk, "fc-card"))
        .w_full()
        .px_pad(card_pad).pt(14.0).pb(10.0)
        .rounded(14.0).bg(p.card).border_1().border_color(rva_edge)
        .flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, if turn.has_caption { turn.caption[..] } else { "" }).text_size(12.5).text_color(p.muted))
                .child(right_hdr)
        );

    let is_ask_open = has_pick && s.active_pick.ask_open;
    let ask_amt = kui::pro_phase(ui, key(tk, "fc-ask-pres"), is_ask_open, 0.18, 0.13);
    if ask_amt > 0.005 {
        let foc = if is_ask_open {
            s.current_focus_for_pick(s.active_pick)
        } else if s.last_pick_turn_idx == ti && !s.last_pick_is_bar {
            s.last_pick_focus
        } else {
            RevenueChartFocus {}
        };
        if foc.valid {
            let e = kui::pro_ease(ask_amt);
            card = card.child(
                kui_ui::div(ui)
                    .w_full().max_h(64.0 * e).overflow_hidden().opacity(e).relative().top(-4.0 * (1.0 - e))
                    .child(s.render_pick_ask_box(ui, foc, rva_blue, rva_edge, p))
            );
        }
    }

    let first_lbl = if n > 0 { ch.labels[0] } else { buf16("") };
    let mid_lbl = if n > 0 { ch.labels[n / 2] } else { buf16("") };
    let last_lbl = if n > 0 { ch.labels[n - 1] } else { buf16("") };

    card
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).h(bh).w(axis_w).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, "$160K").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "$110K").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "$60K").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0)
                        .child(plot_box)
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, first_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, mid_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, last_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        )
                )
        )
        .child(
            kui_ui::div(ui).pt(4.0).flex_row().flex_wrap().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Plan target pace", "目标达成进度")).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui).w(88.0).flex_none()
                        .child(kui::pro_spring_bar_keyed(ui, key(tk, "fc-pace-bar"), pace_ratio, violet_c, p.chip, 4.0, 2.0))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "· Drag weeks to ask", "· 拖动周区间可追问")).text_size(11.5).text_color(p.faint))
        )
}

fn render_split_figure(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    ti: i64,
    tk: u64,
    narrow: bool,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ch .= s.turns[ti].chart;
    let has_alt = ch.alt_groups.len > 0;
    let using_plans = s.split_grouping == RevenueSplitGrouping.ByPlan && has_alt;
    let g_count = if using_plans { ch.alt_groups.len } else { ch.groups.len };

    var grand_total: f64 = 0.0;
    var max_col: f64 = 1.0;
    for gi in 0..g_count {
        let tot = if using_plans { ch.alt_groups[gi].total() } else { ch.groups[gi].total() };
        grand_total += tot;
        if tot > max_col { max_col = tot; }
    }
    let y_max = max(100000.0, ceil(max_col / 100000.0) * 100000.0);

    // Aggregate part totals across active groups
    var part_names: (u8[..64])[..8] = [];
    var part_vals: f64[..8] = [];
    for gi in 0..g_count {
        let p_len = if using_plans { ch.alt_groups[gi].parts.len } else { ch.groups[gi].parts.len };
        for si in 0..p_len {
            let seg = if using_plans { ch.alt_groups[gi].parts[si] } else { ch.groups[gi].parts[si] };
            var found = false;
            for pi in 0..part_names.len {
                if part_names[pi][..] == seg.name[..] {
                    part_vals[pi] += seg.value;
                    found = true;
                    break;
                }
            }
            if !found && part_names.len < 8 {
                part_names.push(seg.name);
                part_vals.push(seg.value);
            }
        }
    }

    let tones: kgpui::Hsla[4] = [rva_blue, p.teal, p.purple, p.amber];
    let has_bar_pick = s.active_pick.active && s.active_pick.turn_idx == ti && s.active_pick.is_bar;
    let picked_idx = if has_bar_pick { s.active_pick.from } else { -1 };
    let hovered_bar = if s.has_hover && s.hover_turn_idx == ti && s.hover_point >= 0 && s.hover_point < g_count {
        s.hover_point
    } else {
        -1
    };

    var bars_row = kui_ui::div(ui)
        .relative().h(184.0).w_full()
        .border_t_1().border_b_1().border_color(p.line_soft)
        .flex_row().items_end().gap(12.0).px_pad(8.0);
    var labels_row = kui_ui::div(ui)
        .mt(10.0).px_pad(8.0).w_full().flex_row().gap(12.0);

    for gi in 0..g_count {
        let tot = if using_plans { ch.alt_groups[gi].total() } else { ch.groups[gi].total() };
        let gname = if using_plans { ch.alt_groups[gi].name } else { ch.groups[gi].name };
        let cidx = if using_plans { ch.alt_groups[gi].color_idx } else { ch.groups[gi].color_idx };
        let p_len = if using_plans { ch.alt_groups[gi].parts.len } else { ch.groups[gi].parts.len };

        let target_bar_h = kui_ui::clampf(((tot / y_max) * 152.0) as f32, 6.0, 156.0);
        let bar_h = kui_ui::clampf(kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "sbar-h"), gi), target_bar_h, 0.28), 4.0, 160.0);

        let base_c = tones[cidx % 4];
        let picked = picked_idx == gi;
        let dimmed = hovered_bar >= 0 && hovered_bar != gi && !picked;
        let anim_op = kui_ui::clampf(kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "sbar-op"), gi), if dimmed { 0.38 } else { 1.0 }, 0.18), 0.2, 1.0);
        let anim_lift = kui_ui::clampf(kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "sbar-lift"), gi), if picked || hovered_bar == gi { 1.0 } else { 0.0 }, 0.18), 0.0, 1.2);

        // Stacked segments (top = highest index, bottom = index 0 with full shade 1.0)
        var stack = kui_ui::div(ui)
            .w(if narrow { 40.0 } else { 56.0 })
            .h(bar_h)
            .rounded_tl(5.0).rounded_tr(5.0)
            .overflow_hidden()
            .flex_col().gap(2.0);
        for rev in 0..p_len {
            let si = p_len - 1 - rev;
            let seg_v = if using_plans { ch.alt_groups[gi].parts[si].value } else { ch.groups[gi].parts[si].value };
            let target_sh: f32 = if tot > 0.0 { max(3.0, (seg_v / tot * bar_h) as f32) } else { 3.0 };
            let sh = max(2.0, kui::pro_spring_f32(ui, kui_ui::eid_index(key(tk, "sbar-seg"), gi * 8 + si), target_sh, 0.28));
            let shade: f32 = if si == 0 {
                1.0
            } else if si == 1 {
                if p.dark { 0.68 } else { 0.72 }
            } else {
                if p.dark { 0.44 } else { 0.48 }
            };
            stack = stack.child(kui_ui::div(ui).w_full().h(sh).bg(base_c.opacity(shade)));
        }

        let val_lbl = if narrow { format_dollars_axis(tot) } else { format_dollars_comma(tot) };
        let hi_lbl = picked || hovered_bar == gi;
        var col = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(tk, "sbar"), gi))
            .role(kgpui::Role.Button)
            .aria_label(gname)
            .tab_index(0)
            .relative().top(-2.0 * anim_lift)
            .flex_1().min_w_0().h_full()
            .rounded(8.0)
            .opacity(anim_op)
            .focus_ring(p.focus)
            .flex_col().items_center().justify_end().gap(6.0)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, val_lbl)
                    .text_size(12.0).whitespace_nowrap()
                    .font_weight(if hi_lbl { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if hi_lbl { p.strong } else { p.muted })
            )
            .child(stack);
        if picked {
            col = col.border_1().border_color(rva_blue);
        }
        bars_row = bars_row.child(col);
        labels_row = labels_row.child(
            kui_ui::text_el(ui, gname).flex_1().min_w_0().text_center().text_size(12.0).text_color(p.text).truncate()
        );
    }

    var split_body = kui_ui::div(ui)
        .w_full().flex_col()
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).h(184.0).w(38.0).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, format_dollars_axis(y_max)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, format_dollars_axis(y_max * 0.5)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "$0").text_size(11.5).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(bars_row)
                        .child(labels_row)
                )
        );

    // Segment totals breakdown footer (`part_totals`)
    if part_names.len > 0 {
        var foot_parts = kui_ui::div(ui)
            .id_u64(key(tk, "spart-footer"))
            .w_full().mt(14.0).pt(12.0).border_t_1().border_color(p.line)
            .flex_row().flex_wrap().gap(12.0);
        for pi in 0..part_names.len {
            let row_el = render_split_part_row(ui, tk, pi, part_names[pi], part_vals[pi], grand_total, tones[pi % 4], p);
            foot_parts = foot_parts.child(row_el);
        }
        split_body = split_body.child(foot_parts);
    }

    // Header: title + rolling grand total + custom change badge + Regions/Plans toggle
    let hdr = render_split_header(s, ui, tk, ti, grand_total, has_alt, using_plans, p);

    var card = kui_ui::div(ui)
        .id_u64(key(tk, "split-card"))
        .w_full()
        .px_pad(if narrow { 14.0 } else { 20.0 }).pt(18.0).pb(14.0)
        .rounded(14.0).bg(p.card).border_1().border_color(rva_edge)
        .flex_col()
        .child(hdr);

    // Presence-animated inline pick ask popover for clicked bar
    let is_ask_open = has_bar_pick && s.active_pick.ask_open;
    let ask_amt = kui::pro_phase(ui, key(tk, "sbar-ask-pres"), is_ask_open, 0.18, 0.13);
    if ask_amt > 0.005 {
        let foc = if is_ask_open {
            s.current_focus_for_pick(s.active_pick)
        } else if s.last_pick_turn_idx == ti && s.last_pick_is_bar {
            s.last_pick_focus
        } else {
            RevenueChartFocus {}
        };
        if foc.valid {
            let ask_ease = kui::pro_ease(ask_amt);
            card = card.child(
                kui_ui::div(ui)
                    .w_full().mb(10.0 * ask_ease).max_h(64.0 * ask_ease).overflow_hidden().opacity(ask_ease).relative().top(-4.0 * (1.0 - ask_ease))
                    .child(s.render_pick_ask_box(ui, foc, rva_blue, rva_edge, p))
            );
        }
    }

    let anim_body = kui::pro_view_transition(ui, key(tk, "sgrp-vtx"), if using_plans { 1 } else { 0 }, split_body);
    card = card.child(anim_body);

    kui_ui::div(ui)
        .w_full().flex_col().gap(8.0)
        .child(card)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Click a bar to ask about it", "点击任一柱条即可追问"))
                .pl(2.0).text_size(12.0).text_color(p.faint)
        )
}

fn render_split_header(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    tk: u64,
    ti: i64,
    grand_total: f64,
    has_alt: bool,
    using_plans: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ch .= s.turns[ti].chart;
    let roll_tot, tot_dy = kui::pro_rolling_value(ui, key(tk, "split-tot-roll"), grand_total);
    var left_hdr = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, ch.title).text_size(13.0).text_color(p.text))
        .child(kui_ui::text_el(ui, format_dollars_comma(roll_tot)).relative().top(tot_dy).text_size(13.0).font_medium().text_color(p.strong));

    if ch.has_previous_total && ch.previous_total > 0.0 {
        let pct = round((grand_total - ch.previous_total) / ch.previous_total * 100.0) as i64;
        let up = pct >= 0;
        let sign: const u8[:] = if up { "+" } else { "" };
        let badge_txt = if ch.has_since_label {
            str(sign, pct, "% since ", ch.since_label)
        } else {
            str(sign, pct, "%")
        };
        left_hdr = left_hdr.child(
            kui_ui::div(ui)
                .h(22.0).px_pad(6.0).rounded(6.0)
                .bg(if up { p.green_soft } else { p.red_soft })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, badge_txt).text_size(12.0).text_color(if up { p.green_ink } else { p.red_ink }).whitespace_nowrap())
        );
    }

    var hdr = kui_ui::div(ui)
        .w_full().mb(26.0).flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(left_hdr);

    if has_alt {
        let pill_track = key(tk, "sgrp-pill");
        let reg_id = key(tk, "sgrp-reg");
        let pln_id = key(tk, "sgrp-pln");
        let sel_id = if using_plans { pln_id } else { reg_id };
        let pill_ready = ui.bounds_of(pill_track).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

        hdr = hdr.child(
            kui_ui::div(ui)
                .id_u64(pill_track)
                .relative().p(2.0).rounded(8.0).bg(p.chip)
                .flex_row().items_center().gap(2.0)
                .child(kui::pro_pill_indicator(ui, pill_track, sel_id, 6.0, p.card, p.line, !p.dark))
                .child(
                    kui_ui::div(ui)
                        .id_u64(reg_id).role(kgpui::Role.Tab).tab_index(0).selected(!using_plans)
                        .relative().h(24.0).px_pad(10.0).rounded(6.0)
                        .bg(if !using_plans && !pill_ready { p.card } else { kgpui::transparent_black() })
                        .focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Regions", "按地区"))
                                .text_size(12.5).whitespace_nowrap()
                                .font_weight(if !using_plans { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if !using_plans { p.strong } else { p.text })
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(pln_id).role(kgpui::Role.Tab).tab_index(0).selected(using_plans)
                        .relative().h(24.0).px_pad(10.0).rounded(6.0)
                        .bg(if using_plans && !pill_ready { p.card } else { kgpui::transparent_black() })
                        .focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Plans", "按方案"))
                                .text_size(12.5).whitespace_nowrap()
                                .font_weight(if using_plans { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if using_plans { p.strong } else { p.text })
                        )
                )
        );
    }
    hdr
}

fn render_split_part_row(
    ui: kui_ui::Ui&,
    tk: u64,
    pi: i64,
    pname: const u8[:],
    pval: f64,
    grand_total: f64,
    c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ratio: f32 = if grand_total > 0.0 { kui_ui::clampf((pval / grand_total) as f32, 0.04, 1.0) } else { 0.04 };
    let pct: i64 = if grand_total > 0.0 { round(pval / grand_total * 100.0) as i64 } else { 0 };
    kui_ui::div(ui).min_w(140.0).flex_1().flex_row().items_center().gap(8.0)
        .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(c))
        .child(kui_ui::text_el(ui, pname).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
        .child(
            kui_ui::div(ui).w(44.0).flex_none()
                .child(kui::pro_spring_bar_keyed(ui, kui_ui::eid_index(key(tk, "spart-bar"), pi), ratio, c, p.chip, 4.0, 2.0))
        )
        .child(kui_ui::text_el(ui, format_dollars_comma(pval)).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, str(pct, "%")).w(30.0).flex_none().text_right().text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
}

fn render_turn(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    thread_w: f32,
    narrow: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let turn .= s.turns[ti];
    let tk = turn_key(base, ti);

    let rva_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0077ed) };
    let rva_good = if p.dark { kui_ui::rgb(0x7dcf9f) } else { kui_ui::rgb(0x167943) };
    let rva_bad = if p.dark { kui_ui::rgb(0xff8a7a) } else { kui_ui::rgb(0xd72400) };
    let rva_edge = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) };

    if turn.is_user {
        var col = kui_ui::div(ui).id_u64(tk).w_full().flex_none().flex_col().items_end().gap(4.0);
        if turn.has_quote {
            col = col.child(
                kui_ui::div(ui)
                    .id_u64(key(tk, "quote"))
                    .max_w(thread_w * 0.82)
                    .relative().pl(10.0).pr(10.0).py_pad(3.0)
                    .rounded(8.0).bg(rva_blue.opacity(0.08)).overflow_hidden()
                    .flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).absolute().left(0.0).top(0.0).bottom(0.0).w(2.0).bg(rva_blue))
                    .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 13.0, rva_blue))
                    .child(kui_ui::text_el(ui, turn.quote).text_size(12.5).line_height(18.0).text_color(p.text))
            );
        }
        col = col.child(
            kui_ui::div(ui)
                .max_w(thread_w * 0.80)
                .px_pad(14.0).py_pad(9.0)
                .rounded(16.0).bg(p.chip)
                .child(kui_ui::text_el(ui, turn.text).text_size(14.0).line_height(21.0).text_color(p.ink))
        );
        return col;
    }

    // Assistant turn
    let mark_color = if p.dark { kui_ui::rgba(0x4d8dffd9) } else { kui_ui::rgba(0x0060e2c7) };
    let vis_bytes = stream_visible_bytes(turn, kui_ui::now_secs());
    let thinking_only = turn.streaming && vis_bytes == 0;

    if thinking_only {
        var row = kui_ui::div(ui)
            .id_u64(tk).w_full().flex_none()
            .flex_row().items_center().gap(12.0);
        if !narrow {
            row = row.child(analyst_pixel_mark(ui, mark_color, true, elapsed_ms, reduced).id_u64(key(tk, "mark")));
        }
        return row.child(
            kui_ui::text_el(ui, kui::tr(ui, "Reading Stripe and HubSpot…", "正在读取 Stripe 与 HubSpot 数据…"))
                .text_size(13.0).text_color(p.muted)
        );
    }

    // Top prose row: 16px pixel mark + 12px gap on desktop; hidden on narrow.
    // All output widgets below sit flush-left with the pixel mark (exact -28px offset parity with Rust).
    let prose_txt = if turn.streaming {
        str(turn.text[0..vis_bytes], "▍")
    } else {
        str(turn.text)
    };
    var prose_row = kui_ui::div(ui)
        .w_full().flex_none()
        .flex_row().items_start().gap(if narrow { 0.0 } else { 12.0 });
    if !narrow {
        prose_row = prose_row.child(
            kui_ui::div(ui).id_u64(key(tk, "mark")).mt(3.0).flex_none()
                .child(analyst_pixel_mark(ui, mark_color, turn.streaming, elapsed_ms, reduced))
        );
    }
    prose_row = prose_row.child(
        kui_ui::div(ui).id_u64(key(tk, "prose")).flex_1().min_w_0()
            .child(kui_ui::text_el(ui, prose_txt).w_full().text_size(14.0).line_height(22.0).text_color(p.ink))
    );

    var wrap = kui_ui::div(ui).id_u64(tk).w_full().flex_none().flex_col().gap(16.0).child(prose_row);
    if turn.streaming {
        let st_vtx .= ui.state_of(key(tk, "turn-out-vtx"));
        st_vtx.initialized = true;
        st_vtx.int_val = 0;
        return wrap;
    }

    var out_col = kui_ui::div(ui).w_full().min_w_0().flex_col().gap(16.0);

    // KPI row(s): mobile stacks 3 cards as 1 full-width + 2 half-width (`gap(8)`), desktop 1 row (`gap(10)`)
    if turn.kpis.len > 0 {
        if narrow {
            var rows = kui_ui::div(ui).id_u64(key(tk, "kpis")).w_full().flex_col().gap(8.0);
            if turn.kpis.len == 3 {
                rows = rows
                    .child(render_kpi_card(ui, turn.kpis[0], rva_edge, rva_good, rva_bad, p).id_u64(key(tk, "kpi-0")))
                    .child(
                        kui_ui::div(ui).w_full().flex_row().gap(8.0)
                            .child(kui_ui::div(ui).flex_1().min_w_0().child(render_kpi_card(ui, turn.kpis[1], rva_edge, rva_good, rva_bad, p).id_u64(key(tk, "kpi-1"))))
                            .child(kui_ui::div(ui).flex_1().min_w_0().child(render_kpi_card(ui, turn.kpis[2], rva_edge, rva_good, rva_bad, p).id_u64(key(tk, "kpi-2"))))
                    );
            } else {
                for ki in 0..turn.kpis.len {
                    rows = rows.child(render_kpi_card(ui, turn.kpis[ki], rva_edge, rva_good, rva_bad, p));
                }
            }
            out_col = out_col.child(rows);
        } else {
            var krow = kui_ui::div(ui).id_u64(key(tk, "kpis")).w_full().flex_row().gap(10.0);
            for ki in 0..turn.kpis.len {
                krow = krow.child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(key(tk, "kpi"), ki)).flex_1().min_w_0()
                        .child(render_kpi_card(ui, turn.kpis[ki], rva_edge, rva_good, rva_bad, p))
                );
            }
            out_col = out_col.child(krow);
        }
    }

    // Inline chart figure
    match turn.chart.kind {
        Trend => {
            out_col = out_col.child(s.render_trend_figure(ui, ti, tk, thread_w, narrow, rva_blue, rva_edge, reduced, p));
        },
        Forecast => {
            out_col = out_col.child(s.render_forecast_figure(ui, ti, tk, thread_w, narrow, rva_blue, rva_edge, p));
        },
        Split => {
            out_col = out_col.child(s.render_split_figure(ui, ti, tk, narrow, rva_blue, rva_edge, p));
        },
        None => {},
    }

    // Footer: sources + SQL toggle + Copy / Export / Like / Regenerate
    let is_copied = s.copied_turn_idx == ti && (kui_ui::now_secs() - s.copied_at) < 1.8;
    let sql_open = turn.sql_expanded;

    var left_meta = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    if turn.sources.len > 0 {
        left_meta = left_meta.child(kui_ui::text_el(ui, kui::tr(ui, "From", "数据来自")).text_size(12.0).text_color(p.muted));
        for si in 0..turn.sources.len {
            let src = turn.sources[si];
            left_meta = left_meta.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(tk, "src"), si))
                    .role(kgpui::Role.Button).aria_label(src).tab_index(0)
                    .h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover)
                    .focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, src).text_size(12.0).text_color(p.text).whitespace_nowrap())
            );
        }
    }
    left_meta = left_meta.child(
        kui_ui::div(ui)
            .id_u64(key(tk, "sql-btn"))
            .role(kgpui::Role.Button).aria_label(kui::tr(ui, "SQL & methodology", "查询与口径")).tab_index(0)
            .expanded(sql_open)
            .h(20.0).px_pad(7.0).rounded(6.0)
            .bg(if sql_open { p.accent_soft } else { p.chip }).hover_bg(p.chip_hover)
            .focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(4.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "SQL & methodology", "查询与口径")).text_size(11.5).text_color(if sql_open { rva_blue } else { p.muted }).whitespace_nowrap())
            .child(kui::pro_icon(ui, if sql_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, if sql_open { rva_blue } else { p.muted }))
    );

    let regen_el, _ = kui::pro_icon_btn(
        ui,
        str(s.id_str, ":act-regen:", ti),
        kui::ProIcon.Refresh,
        kui::tr(ui, "Regenerate", "重新生成"),
        28.0,
        false,
    );

    let foot = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(left_meta)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(2.0).flex_none()
                .child(render_action_icon_btn(
                    ui, key(tk, "act-copy"),
                    if is_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy answer", "复制回答") },
                    if is_copied { CHECK_LINE_SVG } else { COPY_OVERLAP_SVG },
                    is_copied, p,
                ))
                .child(render_action_icon_btn(
                    ui, key(tk, "act-dl"),
                    kui::tr(ui, "Open revenue sheet", "打开营收数据表"),
                    DOWNLOAD_ARROW_SVG, false, p,
                ))
                .child(render_action_icon_btn(
                    ui, key(tk, "act-like"),
                    kui::tr(ui, "Good answer", "回答有帮助"),
                    THUMBS_UP_SVG, turn.liked, p,
                ))
                .child(regen_el)
        );
    out_col = out_col.child(foot);

    // Animated SQL & methodology drawer fold (0.24s)
    let sql_amt = kui::pro_phase(ui, key(tk, "sql-fold-phase"), sql_open, 0.24, 0.24);
    if sql_amt > 0.001 {
        let snippet = sql_for_turn(turn);
        let cp_sql_el, _ = kui::pro_btn_icon(
            ui,
            str(s.id_str, ":copy-sql:", ti),
            kui::ProIcon.Copy,
            kui::tr(ui, "Copy SQL", "复制 SQL"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        let sql_card = kui_ui::div(ui)
            .w_full().p(12.0).rounded(11.0).bg(p.subtle).border_1().border_color(rva_edge)
            .flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Read-only warehouse query · accrual net of refunds", "只读数仓查询 · 已扣除退款净额口径")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(cp_sql_el)
            )
            .child(
                kui_ui::div(ui).w_full().px_pad(10.0).py_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_soft)
                    .child(kui_ui::text_el(ui, snippet).text_size(11.5).line_height(17.0).text_color(p.text))
            );
        out_col = out_col.child(kui::pro_fold(ui, key(tk, "sql-fold"), sql_amt, 104.0, sql_card));
    }

    // Follow-up suggestion chips (rendered on every assistant turn with `next` entries)
    if turn.next.len > 0 {
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for ni in 0..turn.next.len {
            let prompt = turn.next[ni];
            chips = chips.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(tk, "next"), ni))
                    .role(kgpui::Role.Button).aria_label(prompt).tab_index(0)
                    .min_h(30.0).pl(12.0).pr(10.0).py_pad(5.0)
                    .rounded(9.0).bg(p.card).border_1().border_color(rva_edge)
                    .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, prompt).text_size(13.0).line_height(20.0).text_color(p.text).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.faint))
            );
        }
        out_col = out_col.child(chips);
    }

    let out_vtx = kui::pro_view_transition(ui, key(tk, "turn-out-vtx"), 1, out_col);
    wrap.child(out_vtx)
}

fn render_composer(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let col_pad: f32 = if narrow { 12.0 } else { 24.0 };
    let draft_trim = trimmed_slice(s.composer_editor.value);
    let can_send = draft_trim.len > 0 && !s.loading;
    let cur_model = model_name(s.selected_model);

    let active_menu = if s.open_menu != ComposerMenu.None { s.open_menu } else { s.last_menu };
    let menu_key_i: i64 = match active_menu {
        Add => 1,
        Approval => 2,
        Model => 3,
        None => 1,
    };

    // Build floating popover menu card
    let add_apps: (const u8[:])[4] = ["Stripe", "HubSpot", "Google Drive", "Slack"];
    var menu_card = kui_ui::div(ui);
    if active_menu == ComposerMenu.Add {
        var m = kui_ui::div(ui)
            .id_u64(key(base, "rva-add-menu"))
            .role(kgpui::Role.Menu)
            .w(228.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.muted));
        for ai in 0..4 {
            m = m.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "rva-add"), ai))
                    .role(kgpui::Role.MenuItem).aria_label(add_apps[ai]).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(kui::pro_app_tile(ui, add_apps[ai], 18.0))
                    .child(kui_ui::text_el(ui, add_apps[ai]).text_size(13.0).text_color(p.ink))
            );
        }
        menu_card = kui_ui::div(ui).w_full().flex_row().justify_start().child(m);
    } else if active_menu == ComposerMenu.Approval {
        let pol_modes: RevenueApprovalMode[3] = [
            RevenueApprovalMode.RequestApproval,
            RevenueApprovalMode.AutoReads,
            RevenueApprovalMode.FullAutonomy,
        ];
        let pol_idx: i64 = match s.approval_mode {
            RequestApproval => 0,
            AutoReads => 1,
            FullAutonomy => 2,
        };
        let pol_track = key(base, "rva-pol-pill");
        let sel_pol_id = kui_ui::eid_index(key(base, "rva-pol"), pol_idx);
        let pill_ready = ui.bounds_of(pol_track).size.width >= 1.0 && ui.bounds_of(sel_pol_id).size.height >= 1.0;

        var list = kui_ui::div(ui)
            .id_u64(pol_track).relative().w_full().flex_col().gap(2.0)
            .child(kui::pro_pill_indicator(ui, pol_track, sel_pol_id, 7.0, p.select, kgpui::transparent_black(), false));
        for mi in 0..3 {
            let chosen = pol_idx == mi;
            let is_alert = mi == 2;
            var r = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "rva-pol"), mi))
                .role(kgpui::Role.ListBoxOption).tab_index(0).selected(chosen)
                .relative().h(32.0).px_pad(8.0).rounded(7.0)
                .bg(if chosen && !pill_ready { p.select } else { kgpui::transparent_black() })
                .focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, approval_label(ui, pol_modes[mi])).text_size(13.0).text_color(if is_alert { p.red_ink } else { p.ink }));
            if !chosen { r = r.hover_bg(p.hover); }
            if chosen { r = r.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
            list = list.child(r);
        }
        let m = kui_ui::div(ui)
            .id_u64(key(base, "rva-approval-menu"))
            .role(kgpui::Role.ListBox)
            .w(248.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.muted))
            .child(list);
        menu_card = kui_ui::div(ui).w_full().flex_row().justify_start().child(m);
    } else {
        let mdl_track = key(base, "rva-mdl-pill");
        let sel_mdl_id = kui_ui::eid_index(key(base, "rva-mdl"), s.selected_model);
        let pill_ready = ui.bounds_of(mdl_track).size.width >= 1.0 && ui.bounds_of(sel_mdl_id).size.height >= 1.0;

        var m = kui_ui::div(ui)
            .id_u64(mdl_track)
            .role(kgpui::Role.ListBox)
            .relative().w(210.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(kui::pro_pill_indicator(ui, mdl_track, sel_mdl_id, 7.0, p.select, kgpui::transparent_black(), false));
        for mi in 0..4 {
            let chosen = s.selected_model == mi;
            var r = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "rva-mdl"), mi))
                .role(kgpui::Role.ListBoxOption).tab_index(0).selected(chosen)
                .relative().h(30.0).px_pad(8.0).rounded(7.0)
                .bg(if chosen && !pill_ready { p.select } else { kgpui::transparent_black() })
                .focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, model_name(mi)).text_size(13.0).text_color(p.ink));
            if !chosen { r = r.hover_bg(p.hover); }
            if chosen { r = r.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
            m = m.child(r);
        }
        menu_card = kui_ui::div(ui).w_full().flex_row().justify_end().child(m);
    }

    let menu_amt = kui::pro_phase(ui, key(base, "rva-menu-pres"), s.open_menu != ComposerMenu.None, 0.18, 0.13);
    let comp_card_id = key(base, "rva-comp-card");
    let measured_ch = ui.bounds_of(comp_card_id).size.height;
    let comp_h = if measured_ch > 24.0 { measured_ch } else { 92.0 };

    // Animated focus glow & send button blend
    let send_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "rva-send-t"), if can_send { 1.0 } else { 0.0 }, 0.18));
    let comp_focused = ui.is_focused(s.composer_editor.id);
    let focus_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "rva-focus-t"), if comp_focused { 1.0 } else { 0.0 }, 0.18));
    let send_bg = kui::pro_mix_color(p.chip, p.primary, send_t);
    let send_fg = kui::pro_mix_color(p.faint, p.on_primary, send_t);
    let box_border = kui::pro_mix_color(p.line, p.line_strong, focus_t);

    // Right tools: voice dictation bar OR model + mic + send
    var right_tools = kui_ui::div(ui).flex_row().items_center().gap(if s.recording { 6.0 } else { 4.0 }).flex_none();
    if s.recording {
        let secs = max(0, floor(kui_ui::now_secs() - s.recording_started) as i64);
        let zpad: const u8[:] = if secs < 10 { "0" } else { "" };
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(2.5);
        for bi in 0..10 {
            let bh: f32 = if reduced {
                8.0
            } else {
                4.0 + 11.0 * abs(sin(elapsed_ms / 170.0 + bi * 0.65))
            };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        let rec_cancel_el, _ = kui::pro_icon_btn(
            ui, str(s.id_str, ":rva-rec-cancel"), kui::ProIcon.Close,
            kui::tr(ui, "Cancel voice", "取消录音"), 28.0, false,
        );
        right_tools = right_tools
            .child(bars)
            .child(kui_ui::text_el(ui, str("0:", zpad, secs)).text_size(12.0).text_color(p.muted))
            .child(rec_cancel_el)
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "rva-rec-done"))
                    .role(kgpui::Role.Button).aria_label(kui::tr(ui, "Finish voice input", "完成语音输入")).tab_index(0)
                    .size(28.0).rounded(8.0).bg(p.primary).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 14.0, 24.0, p.on_primary))
            );
    } else {
        let mic_el, _ = kui::pro_icon_btn(
            ui, str(s.id_str, ":rva-mic-btn"), kui::ProIcon.Mic,
            kui::tr(ui, "Dictate", "语音输入"), 28.0, false,
        );
        var send_btn = kui_ui::div(ui)
            .id_u64(key(base, "rva-send-btn"))
            .role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send message", "发送")).tab_index(0)
            .size(28.0).ml(2.0).rounded(8.0).bg(send_bg).focus_ring(p.focus)
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, send_fg));
        if can_send { send_btn = send_btn.cursor_pointer(); }
        right_tools = right_tools
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "rva-model-btn"))
                    .role(kgpui::Role.Button).aria_label(cur_model).tab_index(0)
                    .h(28.0).pl(8.0).pr(6.0).rounded(8.0)
                    .bg(if s.open_menu == ComposerMenu.Model { p.chip } else { kgpui::transparent_black() })
                    .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, cur_model).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted))
            )
            .child(mic_el)
            .child(send_btn);
    }

    // Left toolbar: Plus + Approval policy
    let plus_el, _ = kui::pro_icon_btn(
        ui, str(s.id_str, ":rva-plus-btn"), kui::ProIcon.Plus,
        kui::tr(ui, "Add", "添加"), 28.0, s.open_menu == ComposerMenu.Add,
    );
    let pol_fg = if s.approval_mode == RevenueApprovalMode.FullAutonomy { p.red_ink } else { p.muted };
    let pol_lbl = approval_label(ui, s.approval_mode);
    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "rva-approval-btn"))
        .role(kgpui::Role.Button).aria_label(pol_lbl).tab_index(0)
        .h(28.0).pl(8.0).pr(10.0).rounded(8.0)
        .bg(if s.open_menu == ComposerMenu.Approval { p.chip } else { kgpui::transparent_black() })
        .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg));
    if !narrow {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, pol_lbl).text_size(13.0).text_color(pol_fg).whitespace_nowrap());
    }

    // Composer card with attachments fold + persistent multiline editor (`InputMode.InlineMulti`, `kui::input_multi`)
    let ph = kui::tr(ui, "Ask about revenue, customers or plans…", "询问营收、客户或订阅方案…");
    var comp_card = kui_ui::div(ui)
        .id_u64(comp_card_id)
        .w_full().pt(14.0).px_pad(10.0).pb(10.0)
        .rounded(16.0)
        .bg(if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card })
        .border_1().border_color(box_border)
        .flex_col().gap(12.0);

    let att_amt = kui::pro_phase(ui, key(base, "rva-att-phase"), s.attachments.len > 0, 0.24, 0.24);
    if att_amt > 0.001 {
        let show_list = if s.attachments.len > 0 { s.attachments } else { s.last_attachments };
        var att_row = kui_ui::div(ui).w_full().px_pad(4.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..show_list.len {
            att_row = att_row.child(
                kui_ui::div(ui).h(22.0).px_pad(8.0).rounded(6.0).bg(p.chip)
                    .flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, show_list[ai]).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "rva-att-rm"), ai))
                            .role(kgpui::Role.Button).aria_label(kui::tr(ui, "Remove attachment", "移除附件")).tab_index(0)
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
                    )
            );
        }
        comp_card = comp_card.child(kui::pro_fold(ui, key(base, "rva-att-fold"), att_amt, 24.0, att_row));
    }

    comp_card = comp_card
        .child(
            kui_ui::div(ui).w_full().px_pad(4.0)
                .child(kui::input_multi(ui, s.composer_editor, ph, 13.0, 20.0, 28.0, 120.0, p.ink, p.faint, p.accent_soft))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(plus_el).child(appr_btn))
                .child(right_tools)
        );

    var inner_wrap = kui_ui::div(ui)
        .relative().w_full().max_w(760.0)
        .flex_col()
        .child(comp_card);

    // Floating popover menu positioned above composer (overlay, never shifts thread!)
    if menu_amt > 0.005 {
        let e = kui::pro_ease(menu_amt);
        let menu_vtx = kui::pro_view_transition(ui, key(base, "rva-menu-vtx"), menu_key_i, menu_card);
        inner_wrap = inner_wrap.child(
            kui_ui::div(ui)
                .absolute().overlay().z_index(20)
                .left(0.0).right(0.0).bottom(comp_h + 8.0)
                .child(
                    kui_ui::div(ui)
                        .w_full().relative().top(6.0 * (1.0 - e)).opacity(e)
                        .child(menu_vtx)
                )
        );
    }

    kui_ui::div(ui)
        .flex_none().w_full()
        .px_pad(col_pad).pb(if narrow { 12.0 } else { 20.0 })
        .flex_col().items_center()
        .child(inner_wrap)
}

fn render_loading_skeleton(ui: kui_ui::Ui&, narrow: bool, phase: f32) -> kui_ui::El {
    var kpi_row = kui_ui::div(ui).w_full().flex_row().gap(10.0)
        .child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.20).w_full()))
        .child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.25).w_full()));
    if !narrow {
        kpi_row = kpi_row.child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.30).w_full()));
    }
    kui_ui::div(ui)
        .w_full().max_w(760.0).pt(32.0).pb(24.0).flex_col().gap(28.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(kui::pro_skeleton_bar_shimmer(ui, 246.0, 38.0, 16.0, phase))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(16.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, phase))
                        .child(
                            kui_ui::div(ui).flex_1().flex_col().gap(7.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 260.0 } else { 480.0 }, 14.0, 5.0, phase + 0.08))
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 190.0 } else { 340.0 }, 14.0, 5.0, phase + 0.14))
                        )
                )
                .child(kpi_row)
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 300.0 } else { 680.0 }, 210.0, 14.0, phase + 0.35).w_full())
        )
}

fn render_empty_starter(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let starters: (const u8[:])[4] = [
        "How did revenue develop last quarter?",
        "Split it by region",
        "Forecast Q4",
        "Why did week 35 jump?",
    ];
    var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().justify_center().gap(8.0);
    for si in 0..4 {
        chips = chips.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "starter"), si))
                .role(kgpui::Role.Button).aria_label(starters[si]).tab_index(0)
                .min_h(30.0).pl(12.0).pr(10.0).py_pad(5.0)
                .rounded(9.0).bg(p.card).border_1().border_color(p.line)
                .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, starters[si]).text_size(13.0).text_color(p.text).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.faint))
        );
    }
    kui_ui::div(ui)
        .w_full().max_w(760.0).min_h(360.0).pt(32.0).pb(24.0)
        .flex_col().items_center().justify_center().gap(16.0)
        .child(kui::pro_empty_state(
            ui,
            kui::ProIcon.UsageChart,
            kui::tr(ui, "Ask about revenue, customers or plans", "探索营收、客户与增长趋势"),
            kui::tr(
                ui,
                "Answers with KPI cards, weekly YoY curves, regional splits, and forecasts from Stripe and HubSpot.",
                "基于 Stripe 与 HubSpot 实时数据生成指标卡、同比曲线、区域拆分与季度预测。",
            ),
        ))
        .child(chips)
}

fn render_work_panel_body(
    s: const AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El, const u8[:] {
    let kidx: i64 = match s.artifact_kind {
        StripeLedger => 0,
        HubSpotDeals => 1,
        WeeklyCsv => 2,
    };
    let title: const u8[:] = match s.artifact_kind {
        StripeLedger => kui::tr(ui, "Stripe · Q3 revenue", "Stripe · Q3 营收账本"),
        HubSpotDeals => kui::tr(ui, "HubSpot · Closed deals", "HubSpot · 签约商机"),
        WeeklyCsv => "q3-weekly-revenue.csv",
    };
    let bar_tint = match s.artifact_kind {
        StripeLedger => p.blue,
        HubSpotDeals => p.teal,
        WeeklyCsv => p.purple,
    };

    let tab_labels: (const u8[:])[3] = ["Stripe", "HubSpot", kui::tr(ui, "Weekly CSV", "周度表")];
    let art_track = key(base, "art-pill");
    let sel_tab_id = kui_ui::eid_index(key(base, "art-tab"), kidx);
    let pill_ready = ui.bounds_of(art_track).size.width >= 1.0 && ui.bounds_of(sel_tab_id).size.height >= 1.0;

    var tab_strip = kui_ui::div(ui)
        .id_u64(art_track).relative().w_full().flex_row().items_center().gap(4.0)
        .child(kui::pro_pill_indicator(ui, art_track, sel_tab_id, 6.0, p.chip, p.line, false));
    for ki in 0..3 {
        let on = kidx == ki;
        tab_strip = tab_strip.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "art-tab"), ki))
                .role(kgpui::Role.Tab).aria_label(tab_labels[ki]).tab_index(0).selected(on)
                .relative().h(26.0).px_pad(9.0).rounded(6.0)
                .bg(if on && !pill_ready { p.chip } else { kgpui::transparent_black() })
                .focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center()
                .child(
                    kui_ui::text_el(ui, tab_labels[ki])
                        .text_size(12.0).whitespace_nowrap()
                        .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if on { p.ink } else { p.muted })
                )
        );
    }

    let tabs_wrap = kui_ui::div(ui)
        .w_full().px_pad(12.0).py_pad(8.0).border_b_1().border_color(p.line_soft)
        .child(tab_strip);

    let c1s: (const u8[:])[5] = match s.artifact_kind {
        StripeLedger => ["Gross subscriptions", "Expansion & seats", "Refunds & credits", "Net Q3 revenue", "Ending ARR run-rate"],
        HubSpotDeals => ["University Systems EDU", "Nordisk EdTech Group", "Northwind Logistics", "Lumen Labs", "Fieldwork Studio"],
        WeeklyCsv => ["W33 (Aug 17)", "W34 (Aug 24)", "W35 (Aug 31 · Peak)", "W36 (Sep 7)", "W39 (Sep 28)"],
    };
    let c2s: (const u8[:])[5] = match s.artifact_kind {
        StripeLedger => ["$1,154,000", "$134,200", "-$48,200", "$1,240,000", "$5,180,000"],
        HubSpotDeals => ["Enterprise", "Enterprise", "Pro Annual", "Enterprise", "Pro Annual"],
        WeeklyCsv => ["$93,000", "$97,000", "$134,000", "$104,000", "$109,000"],
    };
    let c3s: (const u8[:])[5] = match s.artifact_kind {
        StripeLedger => ["+19.1%", "+24.6%", "-2.1%", "+18.2%", "+16.8%"],
        HubSpotDeals => ["$28,400", "$19,200", "$14,800", "$12,600", "$11,000"],
        WeeklyCsv => ["$81,000 LY", "$80,000 LY", "$84,000 LY", "$86,000 LY", "$90,000 LY"],
    };
    let ratios: f32[5] = match s.artifact_kind {
        StripeLedger => [0.89, 0.24, 0.11, 0.96, 1.00],
        HubSpotDeals => [1.00, 0.68, 0.52, 0.44, 0.39],
        WeeklyCsv => [0.69, 0.72, 1.00, 0.78, 0.81],
    };

    var snap_hdr = kui_ui::div(ui).flex_row().items_center().gap(7.0);
    if kidx == 0 {
        let art = kui::pro_app_artwork("stripe");
        if art.len > 0 { snap_hdr = snap_hdr.child(kui_ui::svg_el(ui, art, 16.0, 24.0, p.ink)); }
    } else if kidx == 1 {
        let art = kui::pro_app_artwork("hubspot");
        if art.len > 0 { snap_hdr = snap_hdr.child(kui_ui::svg_el(ui, art, 16.0, 24.0, p.ink)); }
    }
    snap_hdr = snap_hdr.child(
        kui_ui::text_el(ui, kui::tr(ui, "Verified source snapshot", "已校验数据源快照"))
            .text_size(12.5).font_medium().text_color(p.ink)
    );

    let cp_csv_el, _ = kui::pro_btn_icon(
        ui, str(s.id_str, ":art-copy-csv"), kui::ProIcon.Copy,
        kui::tr(ui, "Copy CSV", "复制 CSV"), kui::ProBtnStyle.Secondary, 28.0,
    );

    var data_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    for ri in 0..5 {
        var r_el = kui_ui::div(ui).w_full().px_pad(11.0).py_pad(9.0).flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, c1s[ri]).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, c2s[ri]).flex_none().whitespace_nowrap().text_size(12.5).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, c3s[ri]).flex_none().whitespace_nowrap().text_size(11.5).text_color(p.muted))
            )
            .child(kui::pro_spring_bar_keyed(ui, kui_ui::eid_index(key(base, "rva-art-bar"), ri), ratios[ri], bar_tint, p.chip, 3.5, 2.0));
        if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
        data_card = data_card.child(r_el);
    }

    let panel_inner = kui_ui::div(ui)
        .w_full().p(14.0).flex_col().gap(12.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0).child(snap_hdr).child(cp_csv_el))
        .child(data_card);

    let body = kui_ui::div(ui)
        .w_full().flex_col()
        .child(tabs_wrap)
        .child(kui::pro_view_transition(ui, key(base, "rva-art-vtx"), kidx, panel_inner));

    return body, title;
}

fn render_page(
    s: AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let elapsed_s = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let elapsed_ms = elapsed_s * 1000.0;
    let narrow = page_w < 560.0;
    let col_pad: f32 = if narrow { 12.0 } else { 24.0 };
    let thread_w = max(120.0, min(760.0, page_w - 2.0 * col_pad));

    let scroll_id = key(base, "thread-scroll");
    if s.scroll_to_bottom {
        ui.state_of(scroll_id).scroll_y = 100000.0;
        s.scroll_to_bottom = false;
    }

    let mode_key: i64 = if s.loading { 0 } else if s.empty || s.turns.len == 0 { 1 } else { 2 };
    var thread_inner = kui_ui::div(ui);
    if s.loading {
        let phase: f32 = if reduced { 0.0 } else { elapsed_s * 0.72 };
        thread_inner = render_loading_skeleton(ui, narrow, phase);
    } else if s.empty || s.turns.len == 0 {
        thread_inner = render_empty_starter(ui, base, p);
    } else {
        var col = kui_ui::div(ui)
            .w_full().max_w(760.0)
            .pt(if narrow { 44.0 } else { 32.0 }).pb(24.0)
            .flex_col().gap(28.0);
        for ti in 0..s.turns.len {
            col = col.child(s.render_turn(ui, base, ti, thread_w, narrow, elapsed_ms, reduced, p));
        }
        thread_inner = col;
    }

    let thread_body = kui::pro_view_transition(
        ui,
        key(base, "thread-mode-vtx"),
        mode_key,
        kui_ui::div(ui).w_full().flex_col().items_center().child(thread_inner),
    );

    let composer = s.render_composer(ui, base, narrow, elapsed_ms, reduced, p);
    let toast = kui::pro_timed_toast(ui, key(base, "rva-toast"), s.toast_timer, s.toast_msg);

    kui_ui::div(ui)
        .id_u64(base)
        .relative().size_full().bg(p.panel).flex_col().overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(scroll_id)
                .flex_1().min_h_0().w_full().overflow_y_scroll().px_pad(col_pad)
                .child(thread_body)
        )
        .child(composer)
        .child(toast)
}

fn render(s: AiChatRevenueScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = s.has_artifact;
    let was_panel_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if !was_panel_open && s.shell.panel_open && !s.has_artifact {
        s.has_artifact = true;
        s.artifact_kind = RevenueArtifactKind.StripeLedger;
    }
    if was_panel_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    var panel = kui_ui::div(ui);
    var eff_insp_w: f32 = 0.0;
    if s.has_artifact && insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let body, title = s.render_work_panel_body(ui, base, p);
        panel = s.shell.inspector_panel(ui, shell_base, title, kui::ProIcon.ClipboardDoc, body);
        eff_insp_w = insp_w;
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if eff_insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(1.0, ui.viewport_w - side_w - eff_insp_w - inset);
    let page = s.render_page(ui, base, page_w, p);

    let default_items: kui::ShellNavItem[12] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "q3-revenue-review", label: "Q3 revenue review", icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "linen-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, unread: true },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "onboarding-draft", label: "Onboarding email draft", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "aug-calendar", label: "August content calendar", icon: kui::ProIcon.Thread },
    ];
    let default_groups: kui::ShellNavGroup[4] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Pinned", "已置顶"), start_idx: 3, count: 1 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: 4, count: 6 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Chats", "最近对话"), start_idx: 10, count: 2 },
    ];

    let root = if s.has_custom_nav {
        s.shell.app_shell_page(
            ui, page, true, shell_base, "Acme", "Alex Morgan", "alex@acme.ai",
            s.custom_nav_items, s.custom_nav_groups, panel.idx, eff_insp_w,
        )
    } else {
        s.shell.app_shell_page(
            ui, page, true, shell_base, "Acme", "Alex Morgan", "alex@acme.ai",
            default_items, default_groups, panel.idx, eff_insp_w,
        )
    };

    // Propagate AppShell navigation events (including New chat -> empty starter)
    if s.shell.last_event == kui::AppShellEvent.Navigate {
        if s.shell.last_event_arg[..] == "New chat" || s.shell.last_event_arg[..] == "新建对话" {
            s.empty = true;
            ui.request_animation_frame();
        }
        s.emit(AiChatRevenueEventKind.Navigate, s.shell.last_event_arg);
    }

    root
}

// Session-isolated demo previews (supports concurrent preview slots 0..23).
var previews: AiChatRevenueScreen[24] = [AiChatRevenueScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 24 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if kui_ui::begin_demo(ui, "ai-chat-revenue:preview") {
        s = new("ai-chat-revenue");
    }
    s.render(ui)
}
