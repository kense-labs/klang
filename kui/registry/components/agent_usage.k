// AgentUsage — Monthly agent spend forecast vs editable budget cap, project & model cost
// breakdown bars, spend anomaly notes, and synchronized daily-bar & top-tasks inspector.
// Faithful 1:1 pure-K port of KUI registry/src/components/agent_usage.rs.

namespace kui_agent_usage;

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
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const SVG_TREND_UP: const u8[:] = "<path d=\"M3 17L7 13C7.88256 12.1174 8.32385 11.6762 8.86543 11.6274C8.95496 11.6193 9.04504 11.6193 9.13457 11.6274C9.67615 11.6762 10.1174 12.1174 11 13C11.8826 13.8826 12.3238 14.3238 12.8654 14.3726C12.955 14.3807 13.045 14.3807 13.1346 14.3726C13.6762 14.3238 14.1174 13.8826 15 13L20 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 7.27657C16 7.27657 20.101 6.65426 20.7234 7.27661C21.3458 7.89896 20.7234 12 20.7234 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

// Active grouping dimension for the `Where it went` breakdown card.
enum UsageBreakdownView {
    Projects,
    Models,
}

// Selected time window for spend aggregation.
enum UsagePeriod {
    SevenDays,
    ThirtyDays,
    BillingCycle,
}

// Palette tone for project or model breakdown bars.
enum UsageGroupTone {
    Orange,
    Purple,
    Teal,
    Blue,
    Amber,
    Pink,
    Green,
    Gray,
}

// Category of a notable spend observation in `Worth a look`.
enum UsageNoteKind {
    Spike,
    Jump,
    Budget,
}

// Supported ISO 4217 display currencies.
enum UsageCurrency {
    EUR,
    USD,
    GBP,
    JPY,
    CNY,
}

// Top-cost task entry inside a project or model inspector.
struct UsageTaskCost {
    title: const u8[:] = "",
    runs: u32 = 0,
    cost: f64 = 0.0,
}

fn task_cost(title: const u8[:], runs: u32, cost: f64) -> UsageTaskCost {
    UsageTaskCost { title: title, runs: runs, cost: cost }
}

// Spend breakdown group representing either a project or an AI model.
struct UsageBreakdownItem {
    id: const u8[:] = "",
    name: const u8[:] = "",
    // Optional provider brand mark ("Claude", "OpenAI", "Gemini"); empty when none.
    provider_app: const u8[:] = "",
    amount: f64 = 0.0,
    change_pct: i32 = 0,
    tone: UsageGroupTone = UsageGroupTone.Orange,
    daily: f64[..31] = [],
    top_tasks: UsageTaskCost[..6] = [],
}

// Actionable spend observation surfaced under `Worth a look`.
struct UsageNote {
    id: const u8[:] = "",
    kind: UsageNoteKind = UsageNoteKind.Spike,
    text: const u8[:] = "",
    detail: const u8[:] = "",
    badge: const u8[:] = "",
    target_view: UsageBreakdownView = UsageBreakdownView.Projects,
    target_id: const u8[:] = "",
}

// Summary counters displayed along the foot of the monthly spend card.
struct UsageSummaryStats {
    tasks: u32 = 186,
    runs: u32 = 1284,
    tokens: u64 = 48200000,
}

// Notification payload for a newly completed run increment.
struct UsageLatestRun {
    id: u8[..32] = [],
    task: u8[..96] = [],
    cost: f64 = 0.0,
}

// Events emitted by `AgentUsageScreen`.
enum AgentUsageEventKind {
    Navigate,
    Select,
    OpenNote,
    PeriodChanged,
    BudgetChanged,
}

struct AgentUsageEvent {
    kind: AgentUsageEventKind = AgentUsageEventKind.Select,
    id: u8[..64] = [],
    view: UsageBreakdownView = UsageBreakdownView.Projects,
    period: UsagePeriod = UsagePeriod.BillingCycle,
    has_budget: bool = false,
    budget: f64 = 0.0,
}

fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    for i in 0..n { dst.push(src[i]); }
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    set64(out, src);
    out
}

// Forecast calculation result for a monthly spend series.
struct SpendForecast {
    spent_so_far: f64 = 0.0,
    projected_total: f64 = 0.0,
    has_budget_pct: bool = false,
    budget_pct: u32 = 0,
    has_over_budget_day: bool = false,
    // 1-based day of the month on which cumulative spend crosses `budget` at current pace.
    over_budget_day: i64 = 0,
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn period_label(ui: const kui_ui::Ui&, prd: UsagePeriod) -> const u8[:] {
    match prd {
        SevenDays => kui::tr(ui, "7d", "近 7 天"),
        ThirtyDays => kui::tr(ui, "30d", "近 30 天"),
        BillingCycle => kui::tr(ui, "Billing cycle", "账单周期"),
    }
}

fn period_index(prd: UsagePeriod) -> i64 {
    match prd {
        SevenDays => 0,
        ThirtyDays => 1,
        BillingCycle => 2,
    }
}

fn view_index(v: UsageBreakdownView) -> i64 {
    match v {
        Projects => 0,
        Models => 1,
    }
}

fn tone_color(t: UsageGroupTone, p: kui::ProPalette) -> kgpui::Hsla {
    match t {
        Orange => p.orange,
        Purple => p.purple,
        Teal => p.teal,
        Blue => p.blue,
        Amber => p.amber,
        Pink => p.pink,
        Green => p.green,
        Gray => p.faint,
    }
}

fn ascii_eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'a' && ca <= 'z' { ca -= 32; }
        if cb >= 'a' && cb <= 'z' { cb -= 32; }
        if ca != cb { return false; }
    }
    true
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\n' || s[lo] == '\r') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\n' || s[hi - 1] == '\r') { hi -= 1; }
    s[lo..hi]
}

fn currency_from_code(code: const u8[:]) -> UsageCurrency {
    let t = trim_ws(code);
    if ascii_eq_ci(t, "USD") { return UsageCurrency.USD; }
    if ascii_eq_ci(t, "GBP") { return UsageCurrency.GBP; }
    if ascii_eq_ci(t, "JPY") { return UsageCurrency.JPY; }
    if ascii_eq_ci(t, "CNY") { return UsageCurrency.CNY; }
    UsageCurrency.EUR
}

fn currency_symbol(currency: UsageCurrency) -> const u8[:] {
    match currency {
        EUR => "€",
        USD => "$",
        GBP => "£",
        JPY => "¥",
        CNY => "¥",
    }
}

fn currency_symbol(code: const u8[:]) -> const u8[:] {
    currency_symbol(currency_from_code(code))
}

// Format unsigned integer with ASCII comma thousands grouping.
fn format_int_grouped(n: u64) -> u8[..32] {
    var raw: u8[..32] = [];
    format(raw, n);
    var out: u8[..32] = [];
    let len = raw.len;
    for i in 0..len {
        let rem = len - i;
        if i > 0 && (rem % 3) == 0 && out.len < 32 {
            out.push(',');
        }
        if out.len < 32 {
            out.push(raw[i]);
        }
    }
    out
}

fn append_two_decimals(out: u8[..48]&, val: f64) {
    let clamped = if val < 0.0 { 0.0 } else { val };
    let cents: u64 = floor(clamped * 100.0 + 0.5) as u64;
    let whole = cents / 100;
    let frac = cents % 100;
    var tmp: u8[..32] = [];
    format(tmp, whole);
    for b in tmp { if out.len < 48 { out.push(b); } }
    if out.len < 48 { out.push('.'); }
    if frac < 10 && out.len < 48 { out.push('0'); }
    var ftmp: u8[..8] = [];
    format(ftmp, frac);
    for b in ftmp { if out.len < 48 { out.push(b); } }
}

fn format_money(amount: f64, currency: UsageCurrency) -> u8[..48] {
    var out: u8[..48] = [];
    let sym = currency_symbol(currency);
    for b in sym { if out.len < 48 { out.push(b); } }
    if currency == UsageCurrency.JPY {
        let rounded: u64 = floor(max(0.0, amount) + 0.5) as u64;
        let grp = format_int_grouped(rounded);
        for b in grp { if out.len < 48 { out.push(b); } }
        return out;
    }
    if amount >= 1000000.0 {
        append_two_decimals(out, amount / 1000000.0);
        if out.len < 48 { out.push('M'); }
        return out;
    }
    append_two_decimals(out, amount);
    out
}

fn format_money(amount: f64, code: const u8[:]) -> u8[..48] {
    format_money(amount, currency_from_code(code))
}

fn format_money_whole(amount: f64, currency: UsageCurrency) -> u8[..48] {
    var out: u8[..48] = [];
    let sym = currency_symbol(currency);
    for b in sym { if out.len < 48 { out.push(b); } }
    let rounded: u64 = floor(max(0.0, amount) + 0.5) as u64;
    let grp = format_int_grouped(rounded);
    for b in grp { if out.len < 48 { out.push(b); } }
    out
}

fn format_money_whole(amount: f64, code: const u8[:]) -> u8[..48] {
    format_money_whole(amount, currency_from_code(code))
}

fn format_tokens_millions(tokens: u64) -> u8[..32] {
    var out: u8[..32] = [];
    if tokens >= 1000000 {
        let tenths: u64 = floor((tokens / 1000000.0) * 10.0 + 0.5) as u64;
        format(out, tenths / 10, ".", tenths % 10, "M");
        return out;
    }
    if tokens >= 1000 {
        let tenths: u64 = floor((tokens / 1000.0) * 10.0 + 0.5) as u64;
        format(out, tenths / 10, ".", tenths % 10, "K");
        return out;
    }
    format(out, tokens);
    out
}

fn format_change(pct: i32) -> u8[..32] {
    var out: u8[..32] = [];
    if pct >= 1000 {
        let factor: i64 = floor((pct + 100) / 100.0 + 0.5) as i64;
        format(out, "↑", factor, "×");
        return out;
    }
    if pct > 0 {
        format(out, "↑", pct, "%");
        return out;
    }
    if pct < 0 {
        format(out, "↓", -pct, "%");
        return out;
    }
    out.append("0%");
    out
}

// Compute cumulative spend, linear end-of-month pace forecast, and budget crossing day.
fn compute_spend_forecast(
    days: const f64[:],
    days_in_month: i64,
    has_budget: bool,
    budget: f64 = 0.0,
) -> SpendForecast {
    var spent_so_far: f64 = 0.0;
    for d in days {
        spent_so_far += d;
    }
    let elapsed: i64 = days.len;
    let total_days: i64 = max(1, max(days_in_month, elapsed));
    let daily_pace: f64 = if elapsed > 0 { spent_so_far / elapsed } else { 0.0 };
    let projected_total: f64 = if elapsed >= total_days {
        spent_so_far
    } else {
        spent_so_far + daily_pace * (total_days - elapsed)
    };

    var has_budget_pct = false;
    var budget_pct: u32 = 0;
    if has_budget && budget > 0.0 {
        has_budget_pct = true;
        budget_pct = floor(max(0.0, (spent_so_far / budget) * 100.0) + 0.5) as u32;
    }

    var has_over_budget_day = false;
    var over_budget_day: i64 = 0;
    if has_budget && budget > 0.0 && projected_total > budget {
        var acc: f64 = 0.0;
        var found_hist = false;
        for idx in 0..elapsed {
            acc += days[idx];
            if acc >= budget {
                has_over_budget_day = true;
                over_budget_day = idx + 1;
                found_hist = true;
                break;
            }
        }
        if !found_hist && daily_pace > 0.000001 {
            let rem = budget - spent_so_far;
            let extra_days: i64 = max(1.0, ceil(rem / daily_pace)) as i64;
            has_over_budget_day = true;
            over_budget_day = min(total_days, elapsed + extra_days);
        }
    }

    SpendForecast {
        spent_so_far: spent_so_far,
        projected_total: projected_total,
        has_budget_pct: has_budget_pct,
        budget_pct: budget_pct,
        has_over_budget_day: has_over_budget_day,
        over_budget_day: over_budget_day,
    }
}

// Parse cleaned positive decimal string (digits + optional single dot).
fn parse_budget_number(raw: const u8[:]) -> f64, bool {
    var cleaned: u8[..64] = [];
    for b in raw {
        if (b >= '0' && b <= '9') || b == '.' {
            if cleaned.len < 64 { cleaned.push(b); }
        }
    }
    if cleaned.len == 0 { return 0.0, false; }
    var dots: i64 = 0;
    var digits: i64 = 0;
    var int_part: f64 = 0.0;
    var frac_part: f64 = 0.0;
    var frac_div: f64 = 1.0;
    for b in cleaned {
        if b == '.' {
            dots += 1;
            if dots > 1 { return 0.0, false; }
        } else {
            digits += 1;
            let d: f64 = b - '0';
            if dots == 0 {
                int_part = int_part * 10.0 + d;
            } else {
                frac_div *= 10.0;
                frac_part += d / frac_div;
            }
        }
    }
    if digits == 0 { return 0.0, false; }
    let val = int_part + frac_part;
    if val <= 0.0 { return 0.0, false; }
    return val, true;
}

fn has_any_budget_char(raw: const u8[:]) -> bool {
    for b in raw {
        if (b >= '0' && b <= '9') || b == '.' { return true; }
    }
    false
}

// Sums to €270.40 across Nov 1..Nov 19, matching the exact cumulative reference curve.
fn default_days() -> f64[..31] {
    [
        18.10, 12.70, 10.50, 16.90, 18.20, 4.60, 5.50, 19.80, 16.90, 11.00,
        14.30, 18.10, 5.10, 2.10, 16.90, 19.00, 13.10, 28.20, 19.40,
    ]
}

fn default_projects() -> UsageBreakdownItem[..12] {
    [
        UsageBreakdownItem {
            id: "northwind",
            name: "Northwind",
            provider_app: "",
            amount: 118.40,
            change_pct: 23,
            tone: UsageGroupTone.Orange,
            daily: [
                7.80, 6.10, 2.20, 4.30, 8.20, 3.00, 1.30, 8.70, 10.00, 5.20,
                3.90, 6.90, 2.60, 0.50, 4.30, 8.70, 6.90, 18.40, 9.40,
            ],
            top_tasks: [
                task_cost("Competitor scan", 6, 31.20),
                task_cost("Ingest pipeline", 41, 27.80),
                task_cost("Client dashboard", 18, 22.60),
                task_cost("Weekly update", 3, 4.10),
            ],
        },
        UsageBreakdownItem {
            id: "platform",
            name: "Platform",
            provider_app: "",
            amount: 82.10,
            change_pct: -7,
            tone: UsageGroupTone.Purple,
            daily: [
                5.80, 4.10, 4.80, 6.40, 5.10, 0.90, 2.20, 6.10, 4.20, 3.30,
                5.40, 5.90, 1.40, 0.90, 6.20, 4.80, 3.40, 5.30, 5.90,
            ],
            top_tasks: [
                task_cost("PR security review", 64, 29.40),
                task_cost("Schema migration check", 19, 21.80),
                task_cost("Release changelog", 12, 16.50),
                task_cost("Flaky test triage", 28, 14.40),
            ],
        },
        UsageBreakdownItem {
            id: "evalkit",
            name: "Evalkit",
            provider_app: "",
            amount: 46.30,
            change_pct: 102,
            tone: UsageGroupTone.Teal,
            daily: [
                2.40, 1.20, 2.10, 3.80, 2.90, 0.40, 1.10, 2.80, 1.50, 1.40,
                3.20, 3.90, 0.70, 0.40, 4.80, 4.10, 1.90, 3.60, 4.10,
            ],
            top_tasks: [
                task_cost("Nightly regression suite", 19, 24.60),
                task_cost("Hallucination judge", 34, 13.90),
                task_cost("Prompt diff benchmark", 9, 7.80),
            ],
        },
        UsageBreakdownItem {
            id: "internal",
            name: "Internal",
            provider_app: "",
            amount: 23.60,
            change_pct: -22,
            tone: UsageGroupTone.Gray,
            daily: [
                2.10, 1.30, 1.40, 2.40, 2.00, 0.30, 0.90, 2.20, 1.20, 1.10,
                1.80, 1.40, 0.40, 0.30, 1.60, 1.40, 0.90, 0.90, 0.00,
            ],
            top_tasks: [
                task_cost("Support inbox digest", 22, 11.40),
                task_cost("Vendor contract summary", 7, 7.30),
                task_cost("Standup notes", 15, 4.90),
            ],
        },
    ]
}

fn default_models() -> UsageBreakdownItem[..12] {
    [
        UsageBreakdownItem {
            id: "claude-sonnet",
            name: "Claude Sonnet 5.5",
            provider_app: "Claude",
            amount: 142.80,
            change_pct: 18,
            tone: UsageGroupTone.Orange,
            daily: [
                9.60, 6.80, 5.90, 9.10, 9.80, 2.60, 3.10, 10.40, 9.20, 6.10,
                7.90, 9.40, 2.90, 1.20, 8.60, 9.80, 7.10, 13.40, 9.90,
            ],
            top_tasks: [
                task_cost("Ingest pipeline", 41, 27.80),
                task_cost("PR security review", 64, 26.10),
                task_cost("Client dashboard", 18, 22.60),
                task_cost("Flaky test triage", 28, 14.40),
            ],
        },
        UsageBreakdownItem {
            id: "claude-opus",
            name: "Claude Opus 5.5",
            provider_app: "Claude",
            amount: 64.20,
            change_pct: 94,
            tone: UsageGroupTone.Purple,
            daily: [
                2.10, 1.80, 1.40, 2.60, 2.80, 0.60, 0.80, 3.20, 2.70, 1.90,
                2.40, 4.60, 1.10, 0.40, 5.10, 5.80, 3.90, 12.20, 8.80,
            ],
            top_tasks: [
                task_cost("Competitor scan", 6, 31.20),
                task_cost("Nightly regression suite", 19, 21.40),
                task_cost("Schema migration check", 19, 11.60),
            ],
        },
        UsageBreakdownItem {
            id: "openai-gpt",
            name: "OpenAI GPT-5.4",
            provider_app: "OpenAI",
            amount: 41.60,
            change_pct: -11,
            tone: UsageGroupTone.Teal,
            daily: [
                4.10, 2.70, 2.00, 3.30, 3.60, 0.90, 1.00, 3.90, 3.10, 1.90,
                2.50, 2.60, 0.70, 0.30, 2.10, 2.20, 1.40, 1.80, 1.50,
            ],
            top_tasks: [
                task_cost("Hallucination judge", 34, 13.90),
                task_cost("Release changelog", 12, 12.80),
                task_cost("Support inbox digest", 22, 9.40),
            ],
        },
        UsageBreakdownItem {
            id: "gemini-pro",
            name: "Gemini 2.5 Pro",
            provider_app: "Gemini",
            amount: 21.80,
            change_pct: -6,
            tone: UsageGroupTone.Blue,
            daily: [
                2.30, 1.40, 1.20, 1.90, 2.00, 0.50, 0.60, 2.30, 1.90, 1.10,
                1.50, 1.50, 0.40, 0.20, 1.10, 1.20, 0.70, 0.80, 0.00,
            ],
            top_tasks: [
                task_cost("Long-document indexing", 14, 11.90),
                task_cost("Vendor contract summary", 7, 6.40),
                task_cost("Weekly update", 3, 3.50),
            ],
        },
    ]
}

fn default_notes() -> UsageNote[..8] {
    [
        UsageNote {
            id: "note-competitor-scan",
            kind: UsageNoteKind.Spike,
            text: "Competitor scan cost €18.40 yesterday",
            detail: "4× what it usually costs – it read 212 pages instead of 40",
            badge: "4×",
            target_view: UsageBreakdownView.Projects,
            target_id: "northwind",
        },
        UsageNote {
            id: "note-evalkit-jump",
            kind: UsageNoteKind.Jump,
            text: "Evalkit is up 102% on October",
            detail: "Its evals moved to Claude Opus 5.5 on Nov 12",
            badge: "+102%",
            target_view: UsageBreakdownView.Projects,
            target_id: "evalkit",
        },
        UsageNote {
            id: "note-northwind-cap",
            kind: UsageNoteKind.Budget,
            text: "Northwind has used 85% of its €140",
            detail: "At this pace it reaches it around Nov 23",
            badge: "85%",
            target_view: UsageBreakdownView.Projects,
            target_id: "northwind",
        },
    ]
}

// KUI Pro screen tracking monthly agent spend, forecast pace, model/project breakdown, and cost anomalies.
struct AgentUsageScreen {
    id_str: const u8[:] = "agent-usage",
    shell: kui::AppShell = kui::AppShell {
        id_str: "agent-usage-shell",
        preset: kui::AppShellPreset.Agent,
        workspace_idx: 1,
        active_nav: 6, // Usage
        sidebar_width: 272.0,
        panel_width: 332.0,
        side_cards: false,
        has_work_area: true,
        panel_open: true,
    },
    workspace: const u8[:] = "Fieldwork",
    user_name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@fieldwork.co",
    standalone: bool = false,
    month_name: const u8[:] = "November",
    month_short: const u8[:] = "Nov",
    days_in_month: i64 = 30,
    days: f64[..31] = [],
    has_budget: bool = true,
    budget_val: f64 = 500.0,
    currency: UsageCurrency = UsageCurrency.EUR,
    period: UsagePeriod = UsagePeriod.BillingCycle,
    view: UsageBreakdownView = UsageBreakdownView.Projects,
    selected_id: u8[..64] = [],
    projects: UsageBreakdownItem[..12] = [],
    models: UsageBreakdownItem[..12] = [],
    notes: UsageNote[..8] = [],
    stats: UsageSummaryStats = UsageSummaryStats {},
    has_latest_run: bool = false,
    latest_run: UsageLatestRun = UsageLatestRun {},
    scrub_day: i64 = -1,
    hover_scrub_day: i64 = -1,
    panel_scrub_day: i64 = -1,
    editing_budget: bool = false,
    budget_editor: kui::Editor = kui::Editor {
        id: 0,
        mode: kui::InputMode.InlineSingle,
        placeholder: "500",
        ..
    },
    editor_init: bool = false,
    loading: bool = false,
    empty: bool = false,
    boot_at: f64 = -1.0,
    flash_at: f64 = -10.0,
    live_seq: u32 = 1,
    events: AgentUsageEvent[..32] = [],
}

fn new(id: const u8[:] = "agent-usage") -> AgentUsageScreen {
    AgentUsageScreen {
        id_str: id,
        days: default_days(),
        selected_id: buf64("northwind"),
        projects: default_projects(),
        models: default_models(),
        notes: default_notes(),
        boot_at: kui_ui::now_secs(),
    }
}

fn with_standalone(s: AgentUsageScreen, standalone: bool = true) -> AgentUsageScreen {
    AgentUsageScreen { standalone: standalone, ..s }
}

fn with_days(s: AgentUsageScreen, days: f64[..31], days_in_month: i64) -> AgentUsageScreen {
    AgentUsageScreen { days: days, days_in_month: max(1, days_in_month), ..s }
}

fn with_budget(s: AgentUsageScreen, budget: f64) -> AgentUsageScreen {
    if budget > 0.0 {
        return AgentUsageScreen { has_budget: true, budget_val: budget, ..s };
    }
    AgentUsageScreen { has_budget: false, budget_val: 0.0, ..s }
}

fn with_budget(s: AgentUsageScreen, has_budget: bool, budget: f64) -> AgentUsageScreen {
    if has_budget && budget > 0.0 {
        return AgentUsageScreen { has_budget: true, budget_val: budget, ..s };
    }
    AgentUsageScreen { has_budget: false, budget_val: 0.0, ..s }
}

fn without_budget(s: AgentUsageScreen) -> AgentUsageScreen {
    AgentUsageScreen { has_budget: false, budget_val: 0.0, ..s }
}

fn with_currency(s: AgentUsageScreen, currency: UsageCurrency) -> AgentUsageScreen {
    AgentUsageScreen { currency: currency, ..s }
}

fn with_currency(s: AgentUsageScreen, code: const u8[:]) -> AgentUsageScreen {
    AgentUsageScreen { currency: currency_from_code(code), ..s }
}

fn with_period(s: AgentUsageScreen, period: UsagePeriod) -> AgentUsageScreen {
    AgentUsageScreen { period: period, ..s }
}

fn with_default_view(s: AgentUsageScreen, view: UsageBreakdownView) -> AgentUsageScreen {
    var sid: u8[..64] = [];
    match view {
        Projects => { if s.projects.len > 0 { set64(sid, s.projects[0].id); } },
        Models => { if s.models.len > 0 { set64(sid, s.models[0].id); } },
    }
    AgentUsageScreen { view: view, selected_id: sid, ..s }
}

fn with_projects(s: AgentUsageScreen, projects: UsageBreakdownItem[..12]) -> AgentUsageScreen {
    AgentUsageScreen { projects: projects, ..s }
}

fn with_models(s: AgentUsageScreen, models: UsageBreakdownItem[..12]) -> AgentUsageScreen {
    AgentUsageScreen { models: models, ..s }
}

fn with_notes(s: AgentUsageScreen, notes: UsageNote[..8]) -> AgentUsageScreen {
    AgentUsageScreen { notes: notes, ..s }
}

fn with_loading(s: AgentUsageScreen, loading: bool) -> AgentUsageScreen {
    AgentUsageScreen { loading: loading, ..s }
}

fn with_empty(s: AgentUsageScreen, empty: bool) -> AgentUsageScreen {
    AgentUsageScreen { empty: empty, ..s }
}

fn set_loading(s: AgentUsageScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentUsageScreen&, empty: bool) {
    s.empty = empty;
}

fn budget(s: const AgentUsageScreen&) -> f64, bool {
    return s.budget_val, s.has_budget;
}

fn emit_event(s: AgentUsageScreen&, ev: AgentUsageEvent) {
    if s.events.len < 32 {
        s.events.push(ev);
    }
}

// Record a newly completed run, incrementing today's spend and flashing the run badge.
fn record_run(s: AgentUsageScreen&, task: const u8[:], cost: f64) {
    if cost <= 0.0 { return; }
    if s.days.len > 0 {
        s.days[s.days.len - 1] += cost;
    } else if s.days.len < 31 {
        s.days.push(cost);
    }
    if s.projects.len > 0 {
        s.projects[0].amount += cost;
        if s.projects[0].daily.len > 0 {
            let last = s.projects[0].daily.len - 1;
            s.projects[0].daily[last] += cost;
        }
    }
    if s.models.len > 0 {
        s.models[0].amount += cost;
        if s.models[0].daily.len > 0 {
            let last = s.models[0].daily.len - 1;
            s.models[0].daily[last] += cost;
        }
    }
    s.stats.runs += 1;
    s.stats.tokens += 38000;
    let seq = s.live_seq;
    s.live_seq += 1;

    var lr = UsageLatestRun { cost: cost, .. };
    format(lr.id, "run-live-", seq);
    let n = min(task.len, 96);
    var end = n;
    while end > 0 && end < task.len && (task[end] & 0xc0) == 0x80 { end -= 1; }
    for i in 0..end { lr.task.push(task[i]); }
    s.latest_run = lr;
    s.has_latest_run = true;
    s.flash_at = kui_ui::now_secs();
}

fn period_scale(s: const AgentUsageScreen&) -> f64 {
    match s.period {
        SevenDays => {
            var total: f64 = 0.0;
            for d in s.days { total += d; }
            var last7: f64 = 0.0;
            let start = max(0, s.days.len - 7);
            for i in start..s.days.len { last7 += s.days[i]; }
            if total > 0.000001 { last7 / total } else { 1.0 }
        },
        ThirtyDays => 1.0,
        BillingCycle => 1.0,
    }
}

fn active_days(s: const AgentUsageScreen&) -> f64[..31], i64 {
    match s.period {
        SevenDays => {
            var tail: f64[..31] = [];
            let start = max(0, s.days.len - 7);
            for i in start..s.days.len { tail.push(s.days[i]); }
            return tail, max(7, tail.len);
        },
        ThirtyDays => {
            return s.days, s.days_in_month;
        },
        BillingCycle => {
            return s.days, s.days_in_month;
        },
    }
}

fn active_group_count(s: const AgentUsageScreen&) -> i64 {
    match s.view {
        Projects => s.projects.len,
        Models => s.models.len,
    }
}

fn active_group_at(s: const AgentUsageScreen&, idx: i64) -> UsageBreakdownItem {
    match s.view {
        Projects => s.projects[idx],
        Models => s.models[idx],
    }
}

fn selected_group_index(s: const AgentUsageScreen&) -> i64 {
    let n = s.active_group_count();
    if n <= 0 { return -1; }
    if s.selected_id.len > 0 {
        for i in 0..n {
            if s.active_group_at(i).id == s.selected_id { return i; }
        }
    }
    0
}

fn commit_budget_edit(s: AgentUsageScreen&, ui: kui_ui::Ui&) {
    let raw = trim_ws(s.budget_editor.value);
    if !has_any_budget_char(raw) {
        s.has_budget = false;
        s.budget_val = 0.0;
        s.emit_event(AgentUsageEvent {
            kind: AgentUsageEventKind.BudgetChanged,
            has_budget: false,
            budget: 0.0,
        });
    } else {
        let val, ok = parse_budget_number(raw);
        if ok && val > 0.0 {
            s.has_budget = true;
            s.budget_val = val;
            s.emit_event(AgentUsageEvent {
                kind: AgentUsageEventKind.BudgetChanged,
                has_budget: true,
                budget: val,
            });
        }
    }
    s.editing_budget = false;
    ui.clear_focus();
}

// --- Shared visual helpers ---

fn usage_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon: kui::ProIcon,
    has_icon: bool,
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
        .aria_label(label)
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
    if bc.a > 0.001 { el = el.border_1().border_color(bc); }
    if has_icon { el = el.child(kui::pro_icon(ui, icon, isz, fg_c)); }
    el.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn skel_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, radius: f32, phase: f32, reduced: bool, p: kui::ProPalette) -> kui_ui::El {
    let pulse: f32 = if reduced { 0.55 } else { 0.42 + 0.26 * abs(sin(phase * TAU)) };
    kui_ui::div(ui).w(w_px).h(h_px).rounded(radius).bg(p.chip_hover.opacity(pulse))
}

fn skel_bar_full(ui: kui_ui::Ui&, max_w_px: f32, h_px: f32, radius: f32, phase: f32, reduced: bool, p: kui::ProPalette) -> kui_ui::El {
    let pulse: f32 = if reduced { 0.55 } else { 0.42 + 0.26 * abs(sin(phase * TAU)) };
    kui_ui::div(ui).w_full().max_w(max_w_px).h(h_px).rounded(radius).bg(p.chip_hover.opacity(pulse))
}

fn step_group_selection(s: AgentUsageScreen&, delta: i64) {
    let grp_n = s.active_group_count();
    if grp_n <= 0 { return; }
    var cur_idx: i64 = -1;
    for i in 0..grp_n {
        if s.active_group_at(i).id == s.selected_id { cur_idx = i; break; }
    }
    let next_idx: i64 = if cur_idx < 0 { 0 } else { max(0, min(grp_n - 1, cur_idx + delta)) };
    let next_id = s.active_group_at(next_idx).id;
    set64(s.selected_id, next_id);
    s.panel_scrub_day = -1;
    s.shell.panel_open = true;
    s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Select, id: buf64(next_id), view: s.view });
}

fn handle_keys(s: AgentUsageScreen&, ui: const kui_ui::Ui&, day_count: i64) {
    var committed = false;
    for i in 0..ui.events.len {
        if ui.events[i].kind == kui_ui::UiEventKind.TextInput { committed = true; }
    }
    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.ctrl || ev.meta { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        let cp = ev.codepoint;

        if k == "Escape" || k == "escape" {
            if s.scrub_day >= 0 || s.hover_scrub_day >= 0 || s.panel_scrub_day >= 0 {
                s.scrub_day = -1;
                s.hover_scrub_day = -1;
                s.panel_scrub_day = -1;
            }
        } else if k == "Left" || k == "ArrowLeft" || k == "left" {
            if day_count > 0 {
                let cur = if s.scrub_day >= 0 { s.scrub_day } else { day_count - 1 };
                s.scrub_day = max(0, cur - 1);
                s.hover_scrub_day = -1;
            }
        } else if k == "Right" || k == "ArrowRight" || k == "right" {
            if day_count > 0 {
                let last = day_count - 1;
                let cur = if s.scrub_day >= 0 { s.scrub_day } else { 0 };
                s.scrub_day = min(last, cur + 1);
                s.hover_scrub_day = -1;
            }
        } else if k == "Home" || k == "home" {
            if day_count > 0 {
                s.scrub_day = 0;
                s.hover_scrub_day = -1;
            }
        } else if k == "End" || k == "end" {
            if day_count > 0 {
                s.scrub_day = day_count - 1;
                s.hover_scrub_day = -1;
            }
        } else if k == "j" || k == "J" || cp == 106 || cp == 74 || k == "Down" || k == "ArrowDown" || k == "down" {
            s.step_group_selection(1);
        } else if k == "k" || k == "K" || cp == 107 || cp == 75 || k == "Up" || k == "ArrowUp" || k == "up" {
            s.step_group_selection(-1);
        }
    }
}

// --- Frame Input Processing (runs before building elements for zero-lag state transitions) ---

fn update(s: AgentUsageScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    if !s.editor_init {
        s.editor_init = true;
        s.budget_editor = kui::Editor {
            id: key(base, "budget-editor"),
            mode: kui::InputMode.InlineSingle,
            placeholder: "500",
            ..
        };
    }

    // 1. Inline budget editor clicks & keyboard input
    if s.editing_budget {
        if ui.was_clicked(key(base, "save-budget")) {
            s.commit_budget_edit(ui);
            return;
        }
        let ed_focused = ui.is_focused(s.budget_editor.id);
        if ed_focused {
            let ed_ev = s.budget_editor.edit_input(ui);
            match ed_ev {
                Submitted => {
                    s.commit_budget_edit(ui);
                    return;
                },
                Cancelled => {
                    s.editing_budget = false;
                    ui.clear_focus();
                    return;
                },
                _ => {},
            }
            if ui.key_pressed_named("Enter") {
                s.commit_budget_edit(ui);
                return;
            }
        }
        if ui.key_pressed_named("Escape") || ui.key_pressed_named("escape") {
            s.editing_budget = false;
            ui.clear_focus();
            return;
        }
    }

    // 2. Period capsule clicks (`7d` | `30d` | `Billing cycle`)
    let prds: UsagePeriod[3] = [UsagePeriod.SevenDays, UsagePeriod.ThirtyDays, UsagePeriod.BillingCycle];
    for pi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "period"), pi)) {
            s.period = prds[pi];
            s.scrub_day = -1;
            s.hover_scrub_day = -1;
            s.panel_scrub_day = -1;
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.PeriodChanged, period: prds[pi] });
            return;
        }
    }

    // 3. Empty state CTA ("Start a task")
    if s.empty {
        if ui.was_clicked(key(base, "empty-start-task")) {
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Navigate, id: buf64("Tasks") });
        }
        return;
    }

    // 4. Breakdown view tabs (`Projects` | `Models`)
    if ui.was_clicked(key(base, "view-projects")) {
        s.view = UsageBreakdownView.Projects;
        if s.projects.len > 0 {
            let fid = s.projects[0].id;
            set64(s.selected_id, fid);
            s.panel_scrub_day = -1;
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Select, id: buf64(fid), view: UsageBreakdownView.Projects });
        }
        return;
    }
    if ui.was_clicked(key(base, "view-models")) {
        s.view = UsageBreakdownView.Models;
        if s.models.len > 0 {
            let fid = s.models[0].id;
            set64(s.selected_id, fid);
            s.panel_scrub_day = -1;
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Select, id: buf64(fid), view: UsageBreakdownView.Models });
        }
        return;
    }

    if s.loading { return; }

    // 5. Header "+€0.42" simulated live run button
    if ui.was_clicked(key(base, "sim-live-run")) {
        s.record_run("Ingest pipeline", 0.42);
        return;
    }

    // 6. Open inline budget editor
    if !s.editing_budget && ui.was_clicked(key(base, "edit-budget-btn")) {
        s.editing_budget = true;
        var current_raw: u8[..32] = [];
        if s.has_budget {
            format(current_raw, floor(max(0.0, s.budget_val) + 0.5) as u64);
        }
        s.budget_editor.set_text(current_raw);
        s.budget_editor.select_all = s.budget_editor.value.len > 0;
        ui.set_focus(s.budget_editor.id, true);
        return;
    }

    // 7. Spend chart day hit columns (click toggles pin, hover previews live)
    let days, _ = s.active_days();
    var chart_clicked = false;
    var hovered_day: i64 = -1;
    let day_base = key(base, "chart-day");
    for di in 0..days.len {
        let did = kui_ui::eid_index(day_base, di);
        if ui.was_clicked(did) {
            if s.scrub_day == di { s.scrub_day = -1; }
            else { s.scrub_day = di; }
            s.hover_scrub_day = -1;
            chart_clicked = true;
            break;
        }
        if ui.is_hovered(did) {
            hovered_day = di;
        }
    }
    if chart_clicked { return; }
    if ui.has_mouse_move() {
        s.hover_scrub_day = hovered_day;
    }

    // 8. Breakdown group rows click
    let grp_n = s.active_group_count();
    let row_base = key(base, "grp-row");
    for gi in 0..grp_n {
        let g = s.active_group_at(gi);
        if ui.was_clicked(kui_ui::eid_child(row_base, g.id)) {
            set64(s.selected_id, g.id);
            s.panel_scrub_day = -1;
            s.shell.panel_open = true;
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Select, id: buf64(g.id), view: s.view });
            return;
        }
    }

    // 9. Anomaly note "Open" buttons (honoring note.target_view: Projects or Models)
    let note_base = key(base, "note-open");
    for ni in 0..s.notes.len {
        let note = s.notes[ni];
        if ui.was_clicked(kui_ui::eid_child(note_base, note.id)) {
            s.view = note.target_view;
            set64(s.selected_id, note.target_id);
            s.panel_scrub_day = -1;
            s.shell.panel_open = true;
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.OpenNote, id: buf64(note.id) });
            return;
        }
    }

    // 10. Inspector daily bar click scrub
    let pbar_base = key(base, "pbar");
    for slot in 0..31 {
        if ui.was_clicked(kui_ui::eid_index(pbar_base, slot)) {
            if s.panel_scrub_day == slot { s.panel_scrub_day = -1; }
            else { s.panel_scrub_day = slot; }
            return;
        }
    }

    // 11. Keyboard shortcuts (disabled while budget editor or shell overlay is active)
    if s.editing_budget || ui.is_focused(s.budget_editor.id) { return; }
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open { return; }
    s.handle_keys(ui, days.len);
}

// --- Cumulative Spend Chart Canvas ---

fn emit_grad_tri(
    dl: kui_ui::DrawList&,
    x0: f32, y0: f32, a0: f32,
    x1: f32, y1: f32, a1: f32,
    x2: f32, y2: f32, a2: f32,
    r: f32, g: f32, b: f32,
) {
    dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: r, g: g, b: b, a: a0 });
    dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: r, g: g, b: b, a: a1 });
    dl.vertices.push(kui_ui::PathVertex { x: x2, y: y2, r: r, g: g, b: b, a: a2 });
}

fn draw_cumulative_chart(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    cumul: const f32[:],
    total_slots: i64,
    has_budget: bool,
    budget_f32: f32,
    proj_f32: f32,
    max_val: f32,
    is_over: bool,
    scrub_idx: i64,
    reveal: f32,
    pulse_t: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if w_px <= 8.0 || h_px <= 16.0 {
        return kui_ui::canvas_el(ui, max(1.0, w_px), max(1.0, h_px), dl.vertices);
    }

    let pad_top: f32 = 20.0;
    let base_y: f32 = h_px - 4.0;
    let plot_h: f32 = max(20.0, base_y - pad_top);
    let denom: f32 = max(1.0, (total_slots - 1) as f32);

    let line_color = p.blue;
    let budget_stroke = p.faint.opacity(0.65);

    // 1. Baseline
    pb.reset();
    pb.move_to(kui_ui::point(0.0, base_y));
    pb.line_to(kui_ui::point(w_px, base_y));
    pb.stroke_into(dl, 1.0, p.line_soft, false);

    // 2. Dashed budget cap line
    if has_budget && budget_f32 > 0.0 {
        let by = base_y - kui_ui::clamp01(budget_f32 / max_val) * plot_h;
        var dx: f32 = 0.0;
        while dx < w_px {
            let x2 = min(w_px, dx + 4.0);
            pb.reset();
            pb.move_to(kui_ui::point(dx, by));
            pb.line_to(kui_ui::point(x2, by));
            pb.stroke_into(dl, 1.0, budget_stroke, false);
            dx += 8.0;
        }
    }

    if cumul.len == 0 {
        return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
    }

    let vis_n: i64 = if cumul.len <= 1 {
        1
    } else {
        max(1, min(cumul.len, (ceil((cumul.len - 1) * reveal) as i64) + 1))
    };

    // 3. Vertical linear area gradient fill (blue@0.17 at top -> blue@0.0 at baseline)
    if vis_n >= 2 {
        var min_y: f32 = base_y;
        for i in 0..vis_n {
            let yi = base_y - kui_ui::clamp01(cumul[i] / max_val) * plot_h;
            if yi < min_y { min_y = yi; }
        }
        let span_y = max(1.0, base_y - min_y);
        let rgba = kui_ui::to_rgba(line_color);
        let sv = dl.begin_tris();
        for i in 0..(vis_n - 1) {
            let x0 = 1.0 + (i / denom) * (w_px - 2.0);
            let y0 = base_y - kui_ui::clamp01(cumul[i] / max_val) * plot_h;
            let x1 = 1.0 + ((i + 1) / denom) * (w_px - 2.0);
            let y1 = base_y - kui_ui::clamp01(cumul[i + 1] / max_val) * plot_h;
            let a0 = 0.17 * kui_ui::clamp01((base_y - y0) / span_y);
            let a1 = 0.17 * kui_ui::clamp01((base_y - y1) / span_y);
            emit_grad_tri(dl, x0, y0, a0, x1, y1, a1, x1, base_y, 0.0, rgba.r, rgba.g, rgba.b);
            emit_grad_tri(dl, x0, y0, a0, x1, base_y, 0.0, x0, base_y, 0.0, rgba.r, rgba.g, rgba.b);
        }
        dl.end_tris(sv);
    }

    // 4. Dashed forecast segment from today to end of month (appears at reveal >= 0.85)
    if reveal >= 0.85 && cumul.len < total_slots {
        let t_idx = cumul.len - 1;
        let p0x = 1.0 + (t_idx / denom) * (w_px - 2.0);
        let p0y = base_y - kui_ui::clamp01(cumul[t_idx] / max_val) * plot_h;
        let p1x = 1.0 + ((total_slots - 1) / denom) * (w_px - 2.0);
        let p1y = base_y - kui_ui::clamp01(proj_f32 / max_val) * plot_h;
        let dx = p1x - p0x;
        let dy = p1y - p0y;
        let dist = sqrt(dx * dx + dy * dy);
        if dist > 4.0 {
            let steps: i64 = max(2, floor(dist / 8.0) as i64);
            // Exact Rust forecast color: blue@0.55 when over budget, blue@0.40 when on track.
            let forecast_c = if is_over { line_color.opacity(0.55) } else { line_color.opacity(0.40) };
            for s in 0..steps {
                let t0 = (s as f32) / steps;
                let t1 = min(1.0, t0 + 0.5 / steps);
                pb.reset();
                pb.move_to(kui_ui::point(p0x + dx * t0, p0y + dy * t0));
                pb.line_to(kui_ui::point(p0x + dx * t1, p0y + dy * t1));
                pb.stroke_into(dl, 1.5, forecast_c, false);
            }
        }
    }

    // 5. Solid cumulative spend polyline
    if vis_n >= 2 {
        pb.reset();
        for i in 0..vis_n {
            let xi = 1.0 + (i / denom) * (w_px - 2.0);
            let yi = base_y - kui_ui::clamp01(cumul[i] / max_val) * plot_h;
            if i == 0 { pb.move_to(kui_ui::point(xi, yi)); }
            else { pb.line_to(kui_ui::point(xi, yi)); }
        }
        pb.stroke_into(dl, 2.0, line_color, true);
    }

    // 6. Today's dot + 2.2s breathing halo (supports single-day series too!)
    let today_idx = vis_n - 1;
    let tx = 1.0 + (today_idx / denom) * (w_px - 2.0);
    let ty = base_y - kui_ui::clamp01(cumul[today_idx] / max_val) * plot_h;
    if !reduced {
        let halo_r = 4.0 + pulse_t * 8.0;
        let halo_alpha = (1.0 - pulse_t) * 0.34;
        pb.reset();
        pb.add_circle(tx, ty, halo_r, 18);
        pb.fill_into(dl, line_color.opacity(halo_alpha));
    }
    pb.reset();
    pb.add_circle(tx, ty, 5.0, 16);
    pb.fill_into(dl, p.card);
    pb.reset();
    pb.add_circle(tx, ty, 3.5, 16);
    pb.fill_into(dl, line_color);

    // 7. Optional keyboard / click / hover day scrubber cursor
    if scrub_idx >= 0 && scrub_idx < cumul.len {
        let sx = 1.0 + (scrub_idx / denom) * (w_px - 2.0);
        let sy = base_y - kui_ui::clamp01(cumul[scrub_idx] / max_val) * plot_h;
        pb.reset();
        pb.move_to(kui_ui::point(sx, pad_top));
        pb.line_to(kui_ui::point(sx, base_y));
        pb.stroke_into(dl, 1.0, budget_stroke, false);
        pb.reset();
        pb.add_circle(sx, sy, 4.0, 14);
        pb.fill_into(dl, line_color);
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

// --- Section Renderers ---

fn render_kpi_cell(ui: kui_ui::Ui&, label: const u8[:], value: const u8[:], left_border: bool, p: kui::ProPalette) -> kui_ui::El {
    var cell = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .px_pad(16.0)
        .pt(12.0)
        .pb(14.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, label).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
        .child(kui_ui::text_el(ui, value).text_size(15.0).line_height(22.0).font_medium().text_color(p.ink).truncate());
    if left_border {
        cell = cell.border_l_1().border_color(p.line);
    }
    cell
}

fn render_spend_card(
    s: const AgentUsageScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    narrow: bool,
    reveal: f32,
    pulse_t: f32,
    skel_phase: f32,
    show_flash: bool,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if s.loading {
        let heading = str(kui::tr(ui, "Spent in", "本月支出 ·"), " ", s.month_name);
        var footer_skel = kui_ui::div(ui).border_t_1().border_color(p.line).flex_row();
        if narrow {
            footer_skel = kui_ui::div(ui).border_t_1().border_color(p.line).flex_col()
                .child(
                    kui_ui::div(ui).flex_row().border_b_1().border_color(p.line)
                        .child(kui_ui::div(ui).flex_1().px_pad(16.0).py_pad(12.0).flex_col().gap(5.0)
                            .child(skel_bar(ui, 42.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 56.0, 16.0, 4.0, skel_phase, reduced, p)))
                        .child(kui_ui::div(ui).flex_1().px_pad(16.0).py_pad(12.0).border_l_1().border_color(p.line).flex_col().gap(5.0)
                            .child(skel_bar(ui, 42.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 56.0, 16.0, 4.0, skel_phase, reduced, p)))
                )
                .child(
                    kui_ui::div(ui).flex_row()
                        .child(kui_ui::div(ui).flex_1().px_pad(16.0).py_pad(12.0).flex_col().gap(5.0)
                            .child(skel_bar(ui, 42.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 56.0, 16.0, 4.0, skel_phase, reduced, p)))
                        .child(kui_ui::div(ui).flex_1().px_pad(16.0).py_pad(12.0).border_l_1().border_color(p.line).flex_col().gap(5.0)
                            .child(skel_bar(ui, 42.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 56.0, 16.0, 4.0, skel_phase, reduced, p)))
                );
        } else {
            for i in 0..4 {
                var cell = kui_ui::div(ui).flex_1().px_pad(16.0).py_pad(12.0).flex_col().gap(5.0)
                    .child(skel_bar(ui, 42.0, 10.0, 3.0, skel_phase, reduced, p))
                    .child(skel_bar(ui, 56.0, 16.0, 4.0, skel_phase, reduced, p));
                if i > 0 { cell = cell.border_l_1().border_color(p.line); }
                footer_skel = footer_skel.child(cell);
            }
        }
        return kui_ui::div(ui)
            .w_full()
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .pt(16.0)
            .overflow_hidden()
            .flex_col()
            .gap(14.0)
            .child(
                kui_ui::div(ui).px_pad(16.0).flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, heading).text_size(12.0).font_medium().text_color(p.muted))
                    .child(skel_bar_full(ui, 148.0, 28.0, 6.0, skel_phase, reduced, p))
                    .child(skel_bar_full(ui, 196.0, 13.0, 4.0, skel_phase, reduced, p))
            )
            .child(
                kui_ui::div(ui).px_pad(16.0).flex_col().gap(8.0)
                    .child(skel_bar_full(ui, 260.0, 118.0, 6.0, skel_phase, reduced, p))
                    .child(
                        kui_ui::div(ui).w_full().flex_row().justify_between()
                            .child(skel_bar(ui, 34.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 34.0, 10.0, 3.0, skel_phase, reduced, p))
                            .child(skel_bar(ui, 34.0, 10.0, 3.0, skel_phase, reduced, p))
                    )
            )
            .child(footer_skel);
    }

    let days, total_days = s.active_days();
    let active_budget: f64 = if !s.has_budget {
        0.0
    } else if s.period == UsagePeriod.SevenDays {
        s.budget_val * (7.0 / 30.0)
    } else {
        s.budget_val
    };
    let forecast = compute_spend_forecast(days, total_days, s.has_budget, active_budget);

    let spent_heading: u8[>..] = match s.period {
        SevenDays => str(kui::tr(ui, "Spent in last 7 days", "近 7 天累计支出")),
        ThirtyDays => str(kui::tr(ui, "Spent in last 30 days", "近 30 天累计支出")),
        BillingCycle => str(kui::tr(ui, "Spent in", "本月支出 ·"), " ", s.month_name),
    };

    let big_val = format_money(forecast.spent_so_far, s.currency);

    // Inline budget editor vs clickable cap threshold button
    let budget_ctrl = if s.editing_budget {
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(
                kui_ui::div(ui)
                    .w(88.0)
                    .h(26.0)
                    .px_pad(7.0)
                    .rounded(6.0)
                    .bg(p.subtle)
                    .border_1()
                    .border_color(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(3.0)
                    .child(kui_ui::text_el(ui, currency_symbol(s.currency)).flex_none().text_size(12.5).text_color(p.muted))
                    .child(kui::input_line(ui, s.budget_editor, "500", 12.5, 24.0, p.ink, p.muted, p.accent_soft))
            )
            .child(usage_btn(
                ui,
                key(base, "save-budget"),
                kui::tr(ui, "Save", "保存"),
                kui::ProIcon.Check,
                false,
                kui::ProBtnStyle.Primary,
                28.0,
                p,
            ))
    } else {
        let cap_label: u8[>..] = if s.has_budget {
            let pct = if forecast.has_budget_pct { forecast.budget_pct } else { 0 };
            str(kui::tr(ui, "of", "/ 预算"), " ", format_money_whole(active_budget, s.currency), " · ", pct, "%")
        } else {
            str(kui::tr(ui, "Set budget cap", "设置预算上限"))
        };
        kui_ui::div(ui)
            .id_u64(key(base, "edit-budget-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Edit monthly budget threshold", "编辑月度预算阈值"))
            .tab_index(0)
            .px_pad(5.0)
            .py_pad(1.0)
            .rounded(5.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(kui_ui::text_el(ui, cap_label).text_size(13.0).text_color(p.muted).whitespace_nowrap())
    };

    // Auto-dismissing 3.0s flash pill for newly recorded runs (`pro_phase` 0.16s enter / 0.24s leave)
    let flash_amt = kui::pro_phase(ui, key(base, "flash-run-pres"), show_flash, 0.16, 0.24);
    let render_flash = s.has_latest_run && (show_flash || flash_amt > 0.003);

    let proj_str = format_money_whole(forecast.projected_total, s.currency);
    let end_date_str: u8[>..] = if s.period == UsagePeriod.SevenDays {
        str(kui::tr(ui, "end of week", "本周末"))
    } else {
        str(s.month_short, " ", total_days)
    };
    let is_over = forecast.has_over_budget_day;
    let pace_line = if is_over && s.has_budget {
        let b_str = format_money_whole(active_budget, s.currency);
        let warn_txt: u8[>..] = str(
            kui::tr(ui, "Passes", "按当前增速将于"), " ", b_str, " ",
            kui::tr(ui, "around", "前后突破预算 ·"), " ", s.month_short, " ", forecast.over_budget_day,
            " (", proj_str, " ", kui::tr(ui, "by", "预计"), " ", end_date_str, ")"
        );
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 13.0, p.amber_ink).flex_none())
            .child(kui_ui::text_el(ui, warn_txt).text_size(13.0).text_color(p.amber_ink))
    } else {
        let ok_txt: u8[>..] = str(
            kui::tr(ui, "On track for", "按当前节奏预计月底达"), " ", proj_str, " ",
            kui::tr(ui, "by", "·"), " ", end_date_str
        );
        kui_ui::div(ui).child(kui_ui::text_el(ui, ok_txt).text_size(13.0).text_color(p.muted))
    };

    // Cumulative curve series
    var cumul: f32[..31] = [];
    var running_sum: f64 = 0.0;
    for d in days {
        running_sum += d;
        cumul.push(running_sum as f32);
    }
    let max_val: f32 = (max(
        10.0,
        max(
            if s.has_budget { active_budget } else { 0.0 },
            max(forecast.projected_total, forecast.spent_so_far),
        ),
    ) as f32) * 1.12;

    let eff_scrub: i64 = if s.scrub_day >= 0 && s.scrub_day < cumul.len {
        s.scrub_day
    } else if s.hover_scrub_day >= 0 && s.hover_scrub_day < cumul.len {
        s.hover_scrub_day
    } else {
        -1
    };
    let total_slots: i64 = max(2, max(total_days, cumul.len));

    let page_pad: f32 = if narrow { 16.0 } else { 24.0 };
    let est_chart_w: f32 = max(120.0, min(720.0, page_w) - 2.0 * page_pad - 34.0);
    let chart_box_id = key(base, "spend-chart-box");
    let measured_chart_w = ui.bounds_of(chart_box_id).size.width;
    let chart_w: f32 = if measured_chart_w > 8.0 { measured_chart_w } else { est_chart_w };
    let chart_h: f32 = 126.0;

    let chart_canvas = draw_cumulative_chart(
        ui,
        chart_w,
        chart_h,
        cumul,
        total_slots,
        s.has_budget,
        active_budget as f32,
        forecast.projected_total as f32,
        max_val,
        is_over,
        eff_scrub,
        reveal,
        pulse_t,
        reduced,
        p,
    );

    // Interactive invisible day hit columns over the curve for mouse click/hover scrub
    let day_base = key(base, "chart-day");
    var hit_overlay = kui_ui::div(ui).absolute().inset_0().flex_row();
    for di in 0..days.len {
        hit_overlay = hit_overlay.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(day_base, di))
                .flex_1()
                .h_full()
                .cursor_pointer()
        );
    }

    var chart_wrap = kui_ui::div(ui)
        .id_u64(chart_box_id)
        .relative()
        .w_full()
        .h(chart_h)
        .child(chart_canvas);

    if s.has_budget {
        let frac = kui_ui::clamp01((active_budget as f32) / max_val);
        let line_y = 122.0 - frac * 102.0;
        let top_y = max(0.0, line_y - 16.0);
        let lbl: u8[>..] = str(kui::tr(ui, "Budget", "预算"), " ", format_money_whole(active_budget, s.currency));
        chart_wrap = chart_wrap.child(
            kui_ui::div(ui).absolute().right(2.0).top(top_y)
                .child(kui_ui::text_el(ui, lbl).text_size(11.0).text_color(p.faint).whitespace_nowrap())
        );
    }
    chart_wrap = chart_wrap.child(hit_overlay);

    // X-axis date ticks (5 ticks matching Rust)
    var t0: u8[..24] = [];
    var t1: u8[..24] = [];
    var t2: u8[..24] = [];
    var t3: u8[..24] = [];
    var t4: u8[..24] = [];
    if s.period == UsagePeriod.SevenDays {
        let start_d = max(1, s.days.len - 6);
        let end_d = max(7, s.days.len);
        format(t0, s.month_short, " ", start_d);
        format(t1, s.month_short, " ", start_d + 1);
        format(t2, s.month_short, " ", start_d + 3);
        format(t3, s.month_short, " ", start_d + 5);
        format(t4, s.month_short, " ", end_d);
    } else {
        format(t0, s.month_short, " 1");
        format(t1, s.month_short, " 8");
        format(t2, s.month_short, " 15");
        format(t3, s.month_short, " 23");
        format(t4, s.month_short, " ", total_days);
    }
    let ticks_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui_ui::text_el(ui, t0).text_size(11.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, t1).text_size(11.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, t2).text_size(11.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, t3).text_size(11.0).text_color(p.faint))
        .child(kui_ui::text_el(ui, t4).text_size(11.0).text_color(p.faint));

    // KPI summary footer
    let scale = s.period_scale();
    let scaled_tasks: u64 = max(1, floor(s.stats.tasks * scale + 0.5) as i64) as u64;
    let scaled_runs: u64 = max(1, floor(s.stats.runs * scale + 0.5) as i64) as u64;
    let scaled_tokens: u64 = floor(max(0.0, s.stats.tokens * scale) + 0.5) as u64;
    let per_task = forecast.spent_so_far / scaled_tasks;

    let k0 = format_int_grouped(scaled_tasks);
    let k1 = format_int_grouped(scaled_runs);
    let k2 = format_money(per_task, s.currency);
    let k3 = format_tokens_millions(scaled_tokens);

    let stats_footer = if narrow {
        kui_ui::div(ui)
            .w_full()
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .child(
                kui_ui::div(ui).w_full().flex_row().border_b_1().border_color(p.line)
                    .child(render_kpi_cell(ui, kui::tr(ui, "Tasks", "任务数"), k0, false, p))
                    .child(render_kpi_cell(ui, kui::tr(ui, "Runs", "运行次数"), k1, true, p))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row()
                    .child(render_kpi_cell(ui, kui::tr(ui, "Per task", "单任务均价"), k2, false, p))
                    .child(render_kpi_cell(ui, kui::tr(ui, "Tokens", "词元消耗"), k3, true, p))
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .child(render_kpi_cell(ui, kui::tr(ui, "Tasks", "任务数"), k0, false, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Runs", "运行次数"), k1, true, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Per task", "单任务均价"), k2, true, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Tokens", "词元消耗"), k3, true, p))
    };

    var top_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, spent_heading).text_size(12.0).font_medium().text_color(p.muted));

    if eff_scrub >= 0 {
        let day_num: i64 = if s.period == UsagePeriod.SevenDays {
            max(0, s.days.len - days.len) + eff_scrub + 1
        } else {
            eff_scrub + 1
        };
        let sc_txt: u8[>..] = str(
            s.month_short, " ", day_num, " · ",
            format_money(days[eff_scrub], s.currency), " (",
            format_money(cumul[eff_scrub], s.currency), " ",
            kui::tr(ui, "so far", "累计"), ")"
        );
        top_row = top_row.child(
            kui_ui::div(ui)
                .id_u64(key(base, "scrub-readout"))
                .px_pad(7.0)
                .py_pad(1.0)
                .rounded(5.0)
                .bg(p.chip)
                .child(kui_ui::text_el(ui, sc_txt).text_size(11.5).text_color(p.ink).whitespace_nowrap())
        );
    }

    var big_row = kui_ui::div(ui)
        .pt(2.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, big_val).text_size(28.0).line_height(34.0).font_medium().text_color(p.ink))
        .child(budget_ctrl);

    if render_flash {
        let cost_txt: u8[>..] = str("+", format_money(s.latest_run.cost, s.currency));
        let task_txt: u8[>..] = str("· ", s.latest_run.task);
        big_row = big_row.child(
            kui_ui::div(ui)
                .id_u64(key(base, "flash-run-pill"))
                .ml(-4.0 * (1.0 - flash_amt))
                .opacity(flash_amt)
                .px_pad(8.0)
                .py_pad(2.0)
                .rounded(6.0)
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::text_el(ui, cost_txt).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap())
                .child(kui_ui::text_el(ui, task_txt).max_w(150.0).truncate().text_size(12.0).text_color(p.blue))
        );
    }

    var head_col = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .flex_col()
        .gap(4.0)
        .child(top_row)
        .child(big_row)
        .child(pace_line);

    if s.has_budget {
        let ratio = kui_ui::clamp01((forecast.spent_so_far / max(0.000001, active_budget)) as f32);
        let fill_c = if is_over { p.amber } else { p.blue };
        head_col = head_col.child(
            kui_ui::div(ui).w_full().pt(4.0).child(
                kui::pro_spring_bar_keyed(ui, key(base, "spend-budget-bar"), ratio, fill_c, p.line_soft, 6.0, 3.0)
            )
        );
    }

    kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .pt(16.0)
        .overflow_hidden()
        .flex_col()
        .gap(14.0)
        .child(head_col)
        .child(
            kui_ui::div(ui).w_full().px_pad(16.0).flex_col().gap(4.0)
                .child(chart_wrap)
                .child(ticks_row)
        )
        .child(stats_footer)
}

fn render_breakdown_section(
    s: const AgentUsageScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    reveal: f32,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let proj_active = s.view == UsageBreakdownView.Projects;
    let mod_active = s.view == UsageBreakdownView.Models;
    let strip_id = key(base, "view-pill-strip");
    let proj_id = key(base, "view-projects");
    let mod_id = key(base, "view-models");
    let active_tab_id = if proj_active { proj_id } else { mod_id };

    var proj_tab = kui_ui::div(ui)
        .id_u64(proj_id)
        .role(kgpui::Role.Tab)
        .aria_label(kui::tr(ui, "Projects", "按项目"))
        .selected(proj_active)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(10.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Projects", "按项目")).text_size(12.0).font_medium().text_color(if proj_active { p.ink } else { p.muted }).whitespace_nowrap());
    if !proj_active { proj_tab = proj_tab.hover_bg(p.hover); }

    var mod_tab = kui_ui::div(ui)
        .id_u64(mod_id)
        .role(kgpui::Role.Tab)
        .aria_label(kui::tr(ui, "Models", "按模型"))
        .selected(mod_active)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(10.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Models", "按模型")).text_size(12.0).font_medium().text_color(if mod_active { p.ink } else { p.muted }).whitespace_nowrap());
    if !mod_active { mod_tab = mod_tab.hover_bg(p.hover); }

    let seg_switch = kui_ui::div(ui)
        .id_u64(strip_id)
        .relative()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, strip_id, active_tab_id, 6.0, p.card, p.line, true))
        .child(proj_tab)
        .child(mod_tab);

    let head = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Where it went", "费用流向")).text_size(12.0).font_medium().text_color(p.muted))
        .child(seg_switch);

    if s.loading {
        var skel_list = kui_ui::div(ui)
            .w_full()
            .p(4.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        for i in 0..4 {
            var row = kui_ui::div(ui)
                .w_full()
                .h(44.0)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(skel_bar(ui, 8.0, 8.0, 2.0, skel_phase, reduced, p))
                .child(skel_bar(ui, 96.0, 12.0, 4.0, skel_phase, reduced, p));
            if i > 0 { row = row.border_t_1().border_color(p.line_soft); }
            if !narrow {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0().child(skel_bar_full(ui, 140.0, 6.0, 3.0, skel_phase, reduced, p)));
            } else {
                row = row.child(kui_ui::div(ui).flex_1().min_w_0());
            }
            row = row
                .child(skel_bar(ui, 56.0, 12.0, 4.0, skel_phase, reduced, p))
                .child(skel_bar(ui, 38.0, 11.0, 4.0, skel_phase, reduced, p));
            skel_list = skel_list.child(row);
        }
        return kui_ui::div(ui).w_full().flex_col().gap(8.0).child(head).child(skel_list);
    }

    let scale = s.period_scale();
    let n = s.active_group_count();
    var total_amt: f64 = 0.0;
    var max_amt: f64 = 0.000001;
    for i in 0..n {
        let a = s.active_group_at(i).amount * scale;
        total_amt += a;
        if a > max_amt { max_amt = a; }
    }

    var list_card = kui_ui::div(ui)
        .w_full()
        .p(4.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();

    let row_base = key(base, "grp-row");
    let bar_base = key(base, "brk-bar");
    for idx in 0..n {
        let item = s.active_group_at(idx);
        let scaled_amt = item.amount * scale;
        let share_pct: u64 = if total_amt > 0.000001 {
            floor((scaled_amt / total_amt) * 100.0 + 0.5) as u64
        } else {
            0
        };
        let bar_frac = max(0.03, min(1.0, ((scaled_amt / max_amt) as f32) * reveal));
        let tone_c = tone_color(item.tone, p);
        let is_current = s.selected_id == item.id;

        let lead_mark = if item.provider_app.len > 0 {
            kui::pro_app_tile(ui, item.provider_app, 20.0)
        } else {
            kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(tone_c)
        };

        let amt_txt = format_money(scaled_amt, s.currency);
        let aria_txt: u8[>..] = str(item.name, ": ", amt_txt, ", ", share_pct, "%");
        let share_txt: u8[>..] = str(share_pct, "%");
        let chg_txt = format_change(item.change_pct);

        var name_el = kui_ui::text_el(ui, item.name).text_size(13.0).text_color(p.ink).truncate();
        if narrow {
            name_el = name_el.flex_1().min_w_0();
        } else {
            name_el = name_el.w(148.0).flex_none();
        }

        var row_btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(row_base, item.id))
            .role(kgpui::Role.Button)
            .aria_label(aria_txt)
            .selected(is_current)
            .tab_index(0)
            .w_full()
            .min_h(44.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(if is_current { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(12.0)
            .cursor_pointer()
            .child(lead_mark)
            .child(name_el);

        if !narrow {
            row_btn = row_btn.child(
                kui_ui::div(ui).flex_1().min_w(40.0).child(
                    kui::pro_spring_bar_keyed(
                        ui,
                        kui_ui::eid_index(bar_base, idx),
                        bar_frac,
                        tone_c,
                        p.line_soft,
                        6.0,
                        3.0,
                    )
                )
            );
        }

        row_btn = row_btn.child(
            kui_ui::div(ui).w(78.0).flex_none().flex_row().justify_end()
                .child(kui_ui::text_el(ui, amt_txt).text_size(13.0).text_color(p.ink).whitespace_nowrap())
        );

        if !narrow {
            row_btn = row_btn.child(
                kui_ui::div(ui).w(34.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, share_txt).text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
        }

        row_btn = row_btn
            .child(
                kui_ui::div(ui).w(50.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, chg_txt).text_size(12.0).text_color(if item.change_pct > 0 { p.amber_ink } else { p.muted }).whitespace_nowrap())
            )
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.faint));

        var wrap_row = kui_ui::div(ui).w_full().child(row_btn);
        if idx > 0 { wrap_row = wrap_row.border_t_1().border_color(p.line_soft); }
        list_card = list_card.child(wrap_row);
    }

    let brk_vtx_key: i64 = view_index(s.view) * 4 + period_index(s.period);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(head)
        .child(kui::pro_view_transition(ui, key(base, "usage-brk-vtx"), brk_vtx_key, list_card))
}

fn render_notes_section(
    s: const AgentUsageScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let heading = kui_ui::text_el(ui, kui::tr(ui, "Worth a look", "值得关注"))
        .text_size(12.0)
        .font_medium()
        .text_color(p.muted);

    if s.loading {
        var skel_card = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .py_pad(2.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        for i in 0..3 {
            var row = kui_ui::div(ui)
                .w_full()
                .min_h(56.0)
                .py_pad(8.0)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(skel_bar(ui, 28.0, 28.0, 7.0, skel_phase, reduced, p))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(5.0)
                        .child(skel_bar_full(ui, 190.0, 12.0, 4.0, skel_phase, reduced, p))
                        .child(skel_bar_full(ui, 230.0, 10.0, 3.0, skel_phase, reduced, p))
                )
                .child(skel_bar(ui, 36.0, 18.0, 4.0, skel_phase, reduced, p))
                .child(skel_bar(ui, 52.0, 28.0, 6.0, skel_phase, reduced, p));
            if i > 0 { row = row.border_t_1().border_color(p.line_soft); }
            skel_card = skel_card.child(row);
        }
        return kui_ui::div(ui).w_full().flex_col().gap(8.0).child(heading).child(skel_card);
    }

    var card = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(2.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();

    let note_base = key(base, "note-open");
    for idx in 0..s.notes.len {
        let note = s.notes[idx];
        let is_spike = note.kind == UsageNoteKind.Spike;
        let is_warn = note.kind == UsageNoteKind.Spike || note.kind == UsageNoteKind.Jump;
        let icon_tile_bg = if is_spike { p.amber_soft } else { p.chip };
        let icon_fg = if is_spike { p.amber_ink } else { p.muted };
        let glyph = match note.kind {
            Spike => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, icon_fg),
            Jump => kui::pro_svg(ui, SVG_TREND_UP, 14.0, 24.0, icon_fg),
            Budget => kui::pro_icon(ui, kui::ProIcon.UsageChart, 14.0, icon_fg),
        };

        let badge_el = kui_ui::div(ui)
            .px_pad(6.0)
            .h(18.0)
            .flex_none()
            .rounded(4.0)
            .bg(if is_warn { p.amber_soft } else { p.chip })
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, note.badge).text_size(11.0).font_medium().text_color(if is_warn { p.amber_ink } else { p.muted }).whitespace_nowrap());

        let open_btn = usage_btn(
            ui,
            kui_ui::eid_child(note_base, note.id),
            kui::tr(ui, "Open", "查看"),
            kui::ProIcon.ChevronRight,
            false,
            kui::ProBtnStyle.Secondary,
            28.0,
            p,
        );

        var row = kui_ui::div(ui)
            .w_full()
            .min_h(56.0)
            .py_pad(8.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(
                kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(icon_tile_bg)
                    .flex_row().items_center().justify_center().child(glyph)
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(160.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, note.text).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, note.detail).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
            )
            .child(badge_el)
            .child(open_btn);
        if idx > 0 { row = row.border_t_1().border_color(p.line_soft); }
        if narrow { row = row.flex_wrap(); }
        card = card.child(row);
    }

    kui_ui::div(ui).w_full().flex_col().gap(8.0).child(heading).child(card)
}

fn render_inspector_content(
    s: const AgentUsageScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El, const u8[:], kui::ProIcon {
    if s.empty {
        let empty_body = kui_ui::div(ui)
            .w_full()
            .p(24.0)
            .min_h(220.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Select a project or model once spend begins.",
                        "产生费用后，可在此查看单日趋势与高成本任务。",
                    ),
                )
                .text_size(13.0)
                .text_color(p.muted)
                .text_center()
            );
        return empty_body, kui::tr(ui, "Details", "详情"), kui::ProIcon.UsageChart;
    }

    if s.loading {
        var tk_skels = kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(skel_bar(ui, 104.0, 11.0, 3.0, skel_phase, reduced, p));
        for _ in 0..4 {
            tk_skels = tk_skels.child(skel_bar_full(ui, 240.0, 36.0, 6.0, skel_phase, reduced, p));
        }
        let skel_body = kui_ui::div(ui)
            .w_full()
            .p(16.0)
            .flex_col()
            .gap(20.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(skel_bar(ui, 8.0, 8.0, 2.0, skel_phase, reduced, p))
                    .child(skel_bar(ui, 88.0, 15.0, 4.0, skel_phase, reduced, p))
            )
            .child(
                kui_ui::div(ui).flex_col().gap(6.0)
                    .child(skel_bar(ui, 110.0, 22.0, 5.0, skel_phase, reduced, p))
                    .child(skel_bar(ui, 92.0, 12.0, 4.0, skel_phase, reduced, p))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(8.0)
                    .child(skel_bar(ui, 68.0, 11.0, 3.0, skel_phase, reduced, p))
                    .child(skel_bar_full(ui, 240.0, 68.0, 6.0, skel_phase, reduced, p))
            )
            .child(tk_skels);
        return skel_body, kui::tr(ui, "Details", "详情"), kui::ProIcon.Folder;
    }

    let sel_idx = s.selected_group_index();
    if sel_idx < 0 {
        let none_body = kui_ui::div(ui).w_full().p(24.0).min_h(160.0).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "No breakdown items.", "暂无明细项。")).text_size(13.0).text_color(p.muted));
        return none_body, kui::tr(ui, "Details", "详情"), kui::ProIcon.UsageChart;
    }

    let scale = s.period_scale();
    let n = s.active_group_count();
    var total_amt: f64 = 0.0;
    for i in 0..n { total_amt += s.active_group_at(i).amount * scale; }

    let selected = s.active_group_at(sel_idx);
    let scaled_amt = selected.amount * scale;
    let share_pct: u64 = if total_amt > 0.000001 {
        floor((scaled_amt / total_amt) * 100.0 + 0.5) as u64
    } else {
        0
    };
    let tone_c = tone_color(selected.tone, p);

    let tab_icon = if selected.provider_app.len > 0 { kui::ProIcon.Sparkles } else { kui::ProIcon.Folder };
    let head_mark = if selected.provider_app.len > 0 {
        kui::pro_app_tile(ui, selected.provider_app, 22.0)
    } else {
        kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(tone_c)
    };

    var bar_values: f64[..31] = [];
    if s.period == UsagePeriod.SevenDays {
        let start = max(0, selected.daily.len - 7);
        for i in start..selected.daily.len { bar_values.push(selected.daily[i]); }
    } else {
        for v in selected.daily { bar_values.push(v); }
    }
    let bar_slots: i64 = if s.period == UsagePeriod.SevenDays {
        7
    } else {
        max(s.days_in_month, bar_values.len)
    };
    var max_bar: f64 = 0.000001;
    for v in bar_values { if v > max_bar { max_bar = v; } }

    let active_scrub: i64 = if s.panel_scrub_day >= 0 && s.panel_scrub_day < bar_values.len {
        s.panel_scrub_day
    } else {
        -1
    };

    let bars_caption: u8[>..] = if active_scrub >= 0 {
        let day_num: i64 = if s.period == UsagePeriod.SevenDays {
            max(0, selected.daily.len - bar_values.len) + active_scrub + 1
        } else {
            active_scrub + 1
        };
        str(s.month_short, " ", day_num, " · ", format_money(bar_values[active_scrub], s.currency))
    } else if s.period == UsagePeriod.SevenDays {
        let start_d = max(1, selected.daily.len - 6);
        let end_d = max(7, selected.daily.len);
        str(s.month_short, " ", start_d, " – ", s.month_short, " ", end_d, " · ", format_money(scaled_amt, s.currency))
    } else {
        str(s.month_short, " 1 – ", s.month_short, " ", bar_values.len, " · ", format_money(scaled_amt, s.currency))
    };

    var bars_row = kui_ui::div(ui).h(72.0).w_full().flex_row().items_end().gap(2.0);
    let pbar_base = key(base, "pbar");
    let pbar_h_base = key(base, "pbar-h");
    for slot in 0..bar_slots {
        if slot < bar_values.len {
            let v = bar_values[slot];
            let target_h = max(2.0, min(70.0, ((v / max_bar) as f32) * 68.0));
            let h_px = kui::pro_spring_f32(ui, kui_ui::eid_index(pbar_h_base, slot), target_h, 0.24);
            let is_hi = (active_scrub == slot) || (active_scrub < 0 && slot + 1 == bar_values.len);
            let alpha: f32 = if is_hi { 1.0 } else { 0.74 };
            bars_row = bars_row.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(pbar_base, slot))
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .flex_1()
                    .h_full()
                    .flex_row()
                    .items_end()
                    .cursor_pointer()
                    .child(kui_ui::div(ui).w_full().h(h_px).rounded(2.0).bg(tone_c.opacity(alpha)))
            );
        } else {
            bars_row = bars_row.child(
                kui_ui::div(ui).flex_1().h_full().flex_row().items_end()
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(2.0).bg(p.line_soft))
            );
        }
    }

    var max_tk_cost: f64 = 0.000001;
    for tk in selected.top_tasks {
        let tc = tk.cost * scale;
        if tc > max_tk_cost { max_tk_cost = tc; }
    }

    var tasks_card = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(2.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();

    let tk_bar_base = key(base, "tk-cost-bar");
    for ti in 0..selected.top_tasks.len {
        let tk = selected.top_tasks[ti];
        let tk_cost = tk.cost * scale;
        let tk_runs: u64 = max(1, floor(tk.runs * scale + 0.5) as i64) as u64;
        let tk_frac = max(0.04, min(1.0, (tk_cost / max_tk_cost) as f32));
        let runs_lbl: u8[>..] = str(
            tk_runs, " ",
            if tk_runs == 1 { kui::tr(ui, "run", "次运行") } else { kui::tr(ui, "runs", "次运行") }
        );
        let cost_s = format_money(tk_cost, s.currency);
        var row = kui_ui::div(ui)
            .w_full()
            .py_pad(8.0)
            .flex_col()
            .gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, tk.title).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, runs_lbl).text_size(12.0).line_height(16.0).text_color(p.muted))
                    )
                    .child(kui_ui::text_el(ui, cost_s).flex_none().text_size(13.0).text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui::pro_spring_bar_keyed(
                    ui,
                    kui_ui::eid_index(tk_bar_base, ti),
                    tk_frac,
                    tone_c,
                    p.line_soft,
                    4.0,
                    2.0,
                )
            );
        if ti > 0 { row = row.border_t_1().border_color(p.line_soft); }
        tasks_card = tasks_card.child(row);
    }

    let share_scope: u8[>..] = if s.period == UsagePeriod.SevenDays {
        str(kui::tr(ui, "of 7d", "占近 7 天"))
    } else {
        str(kui::tr(ui, "of", "占"), " ", s.month_name)
    };
    let share_txt: u8[>..] = str(share_pct, "% ", share_scope);
    let chg_txt: u8[>..] = str(format_change(selected.change_pct), " ", kui::tr(ui, "vs last month", "较上月"));

    let body = kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(9.0)
                .child(head_mark)
                .child(kui_ui::text_el(ui, selected.name).flex_1().min_w_0().text_size(15.0).line_height(22.0).font_medium().text_color(p.ink).truncate())
        )
        .child(
            kui_ui::div(ui).mt(-10.0).flex_col().gap(3.0)
                .child(
                    kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, format_money(scaled_amt, s.currency)).text_size(22.0).line_height(28.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, share_txt).text_size(13.0).text_color(p.faint))
                )
                .child(kui_ui::text_el(ui, chg_txt).text_size(12.0).text_color(if selected.change_pct > 0 { p.amber_ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Day by day", "逐日分布")).text_size(12.0).font_medium().text_color(p.muted))
                .child(bars_row)
                .child(kui_ui::text_el(ui, bars_caption).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What cost the most", "最高消耗任务")).text_size(12.0).font_medium().text_color(p.muted))
                .child(tasks_card)
        );

    let insp_vtx_key = kui_ui::eid_child(
        kui_ui::eid_index(base, view_index(s.view) * 8 + period_index(s.period)),
        selected.id,
    ) as i64;
    let wrapped = kui::pro_view_transition(ui, key(base, "usage-insp-vtx"), insp_vtx_key, body);
    return wrapped, selected.name, tab_icon;
}

fn render_empty_page(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let empty_box = kui_ui::div(ui)
        .w_full()
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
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
                .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Nothing spent yet", "本月暂无支出"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Completed agent runs and tool calls appear here day by day against your monthly budget.",
                    "智能体完成任务运行后，其模型与工具消耗将按日累计并对照预算预测月底走势。",
                ),
            )
            .max_w(320.0)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center()
        )
        .child(
            kui_ui::div(ui).pt(4.0).child(
                usage_btn(
                    ui,
                    key(base, "empty-start-task"),
                    kui::tr(ui, "Start a task", "发起任务"),
                    kui::ProIcon.Plus,
                    false,
                    kui::ProBtnStyle.Secondary,
                    28.0,
                    p,
                )
            )
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(720.0)
        .px_pad(24.0)
        .py_pad(36.0)
        .flex_col()
        .child(empty_box)
}

fn render_page(
    s: const AgentUsageScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    panel_closed: bool,
    reveal: f32,
    pulse_t: f32,
    skel_phase: f32,
    show_flash: bool,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let narrow = page_w < 620.0;
    let mobile = !s.standalone && ui.viewport_w < 680.0;

    // Capsule period selector (`7d` | `30d` | `Billing cycle`) with sliding `pro_pill_indicator`
    let prd_strip_id = key(base, "period-pill-strip");
    let prd_base = key(base, "period");
    let prd_sel_id = kui_ui::eid_index(prd_base, period_index(s.period));
    let prds: UsagePeriod[3] = [UsagePeriod.SevenDays, UsagePeriod.ThirtyDays, UsagePeriod.BillingCycle];

    var period_pills = kui_ui::div(ui)
        .id_u64(prd_strip_id)
        .relative()
        .p(2.0)
        .rounded_full()
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, prd_strip_id, prd_sel_id, 999.0, p.card, p.line, true));

    for pi in 0..3 {
        let prd = prds[pi];
        let sel = s.period == prd;
        let lbl = period_label(ui, prd);
        var pill = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(prd_base, pi))
            .role(kgpui::Role.Tab)
            .aria_label(lbl)
            .selected(sel)
            .tab_index(0)
            .relative()
            .h(22.0)
            .px_pad(9.0)
            .rounded_full()
            .flex_row()
            .items_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::text_el(ui, lbl).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap());
        if !sel { pill = pill.hover_bg(p.hover); }
        period_pills = period_pills.child(pill);
    }

    var head_right = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(period_pills);

    if !narrow && !s.loading && !s.empty {
        head_right = head_right.child(
            usage_btn(
                ui,
                key(base, "sim-live-run"),
                "+€0.42",
                kui::ProIcon.Bolt,
                true,
                kui::ProBtnStyle.Ghost,
                28.0,
                p,
            )
        );
    }

    let header = kui_ui::div(ui)
        .id_u64(key(base, "usage-header"))
        .w_full()
        .h(48.0)
        .pl(if mobile { 46.0 } else { 20.0 })
        .pr(if panel_closed { 50.0 } else { 16.0 })
        .flex_none()
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "用量统计")).flex_none().text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, s.month_name).min_w_0().truncate().text_size(13.0).text_color(p.faint))
        )
        .child(head_right);

    let page_body = if s.empty {
        render_empty_page(ui, base, p)
    } else {
        let page_pad: f32 = if narrow { 16.0 } else { 24.0 };
        kui_ui::div(ui)
            .w_full()
            .max_w(720.0)
            .px_pad(page_pad)
            .pt(page_pad)
            .pb(48.0)
            .flex_col()
            .gap(if narrow { 24.0 } else { 28.0 })
            .child(s.render_spend_card(ui, base, page_w, narrow, reveal, pulse_t, skel_phase, show_flash, reduced, p))
            .child(s.render_breakdown_section(ui, base, narrow, reveal, skel_phase, reduced, p))
            .child(s.render_notes_section(ui, base, narrow, skel_phase, reduced, p))
    };

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .tab_index(0)
        .relative()
        .size_full()
        .min_h_0()
        .min_w_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "usage-scroll"))
                .w_full()
                .flex_1()
                .min_h_0()
                .overflow_y_scroll()
                .flex_col()
                .items_center()
                .child(page_body.flex_none())
        )
}

fn render(s: AgentUsageScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }

    s.update(ui, base);

    let now = kui_ui::now_secs();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let elapsed: f32 = max(0.0, (now - s.boot_at) as f32);
    let reveal: f32 = if reduced { 1.0 } else { kui::pro_ease(kui_ui::clamp01(elapsed / 0.85)) };
    let pulse_t: f32 = if reduced {
        0.0
    } else {
        let cyc = elapsed / 2.2;
        cyc - floor(cyc)
    };
    let skel_phase: f32 = if reduced { 0.25 } else { elapsed * 0.85 };
    let flash_age = now - s.flash_at;
    let show_flash = s.has_latest_run && s.flash_at >= 0.0 && flash_age >= 0.0 && flash_age < 3.0;

    if !reduced && !s.empty && (s.loading || elapsed < 0.9 || show_flash || s.days.len > 0) {
        ui.request_animation_frame();
    }

    if s.standalone {
        return s.render_page(ui, base, max(320.0, ui.viewport_w), false, reveal, pulse_t, skel_phase, show_flash, reduced, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = true;
    let prev_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if prev_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if s.shell.panel_open && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(320.0, ui.viewport_w - side_w - insp_w - inset);
    let panel_closed = !s.shell.panel_open;

    let page = s.render_page(ui, base, page_w, panel_closed, reveal, pulse_t, skel_phase, show_flash, reduced, p);

    // Always construct a valid panel El (`panel.idx >= 0`, NEVER -1) so AppShell never falls back to default work tabs.
    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let insp_body, insp_title, insp_icon = s.render_inspector_content(ui, base, skel_phase, reduced, p);
        panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body.id_u64(key(base, "inspector-scroll")));
    }

    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "5" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 },
    ];

    let prev_nav = s.shell.active_nav;
    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        s.workspace,
        s.user_name,
        s.email,
        items,
        groups,
        panel.idx,
        insp_w,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: const u8[:][9] = [
            "Thread", "Inbox", "Tasks", "Memory",
            "Schedules", "Activity", "Usage", "Permissions", "Settings",
        ];
        if nav >= 0 && nav < names.len {
            s.emit_event(AgentUsageEvent { kind: AgentUsageEventKind.Navigate, id: buf64(names[nav]) });
        }
    }
    root
}

var previews: AgentUsageScreen[24] = [AgentUsageScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-usage:preview") {
        s = new("agent-usage");
    }
    s.render(ui)
}
