// AiChatSpend — Conversational AI spend planner inside AppShell (Inset, collapsed 48px rail)
// with provider/team stacked columns, floating breakdown tooltips, interactive week-range brush
// with inline ask box, draggable Role.Slider savings levers with pro_rolling_value & live
// six-month spring-morphed forecast, SQL & methodology fold, persistent multiline composer
// with floating popovers and voice dictation, and right-hand usage/billing/rules inspector.
// 100% source-accurate pure-K port of KUI registry/src/components/ai_chat_spend.rs.

namespace kui_ai_chat_spend;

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
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const COPY_OVERLAP_SVG: const u8[:] = "<path d=\"M7.5 14.5C7.5 11.2002 7.5 9.55025 8.52513 8.52513C9.55025 7.5 11.2002 7.5 14.5 7.5C17.7998 7.5 19.4497 7.5 20.4749 8.52513C21.5 9.55025 21.5 11.2002 21.5 14.5C21.5 17.7998 21.5 19.4497 20.4749 20.4749C19.4497 21.5 17.7998 21.5 14.5 21.5C11.2002 21.5 9.55025 21.5 8.52513 20.4749C7.5 19.4497 7.5 17.7998 7.5 14.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.5 16.5C6.10355 16.5 5.40533 16.5 4.84402 16.3036C3.83866 15.9518 3.0482 15.1613 2.69641 14.156C2.5 13.5947 2.5 12.8964 2.5 11.5V9.5C2.5 6.20017 2.5 4.55025 3.52513 3.52513C4.55025 2.5 6.20017 2.5 9.5 2.5H11.5C12.8964 2.5 13.5947 2.5 14.156 2.69641C15.1613 3.0482 15.9518 3.83866 16.3036 4.84402C16.5 5.40533 16.5 6.10355 16.5 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const DOWNLOAD_ARROW_SVG: const u8[:] = "<path d=\"M16.9504 12.1817C17.1981 12.814 16.5076 13.5726 15.1267 15.0899C13.6702 16.6902 12.9201 17.4904 12 17.5C11.0799 17.4904 10.3298 16.6902 8.87331 15.0899C7.49239 13.5726 6.80193 12.814 7.04964 12.1817C7.05868 12.1586 7.06851 12.1359 7.0791 12.1135C7.34928 11.542 8.24477 11.5029 10 11.5002V4.99998C10 4.53501 10 4.30253 10.0511 4.11179C10.1898 3.59414 10.5941 3.1898 11.1118 3.05111C11.3025 3 11.535 3 12 3C12.4649 3 12.6974 3 12.8882 3.05111C13.4058 3.1898 13.8102 3.59414 13.9489 4.11179C14 4.30253 14 4.53501 14 4.99998V11.5002C15.7552 11.5029 16.6507 11.542 16.9209 12.1135C16.9315 12.1359 16.9413 12.1586 16.9504 12.1817Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.00006 21H19.0001\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const THUMBS_UP_SVG: const u8[:] = "<path d=\"M2 12.5C2 11.3954 2.89543 10.5 4 10.5C5.65685 10.5 7 11.8431 7 13.5V17.5C7 19.1569 5.65685 20.5 4 20.5C2.89543 20.5 2 19.6046 2 18.5V12.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.4787 7.80626L15.2124 8.66634C14.9942 9.37111 14.8851 9.72349 14.969 10.0018C15.0369 10.2269 15.1859 10.421 15.389 10.5487C15.64 10.7065 16.0197 10.7065 16.7791 10.7065H17.1831C19.7532 10.7065 21.0382 10.7065 21.6452 11.4673C21.7145 11.5542 21.7762 11.6467 21.8296 11.7437C22.2965 12.5921 21.7657 13.7351 20.704 16.0211C19.7297 18.1189 19.2425 19.1678 18.338 19.7852C18.2505 19.8449 18.1605 19.9013 18.0683 19.9541C17.116 20.5 15.9362 20.5 13.5764 20.5H13.0646C10.2057 20.5 8.77628 20.5 7.88814 19.6395C7 18.7789 7 17.3939 7 14.6239V13.6503C7 12.1946 7 11.4668 7.25834 10.8006C7.51668 10.1344 8.01135 9.58664 9.00069 8.49112L13.0921 3.96056C13.1947 3.84694 13.246 3.79012 13.2913 3.75075C13.7135 3.38328 14.3652 3.42464 14.7344 3.84235C14.774 3.8871 14.8172 3.94991 14.9036 4.07554C15.0388 4.27205 15.1064 4.37031 15.1654 4.46765C15.6928 5.33913 15.8524 6.37436 15.6108 7.35715C15.5838 7.46692 15.5488 7.5801 15.4787 7.80626Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const CHECK_LINE_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

// --- Public Data Types (1:1 Parity with ai_chat_spend.rs) ---

enum SpendApprovalMode {
    RequestApproval,
    AutoReads,
    FullAutonomy,
}

enum SpendBarTone {
    Coral,
    Teal,
    Blue,
    Purple,
    Amber,
}

enum SpendArtifactKind {
    UsageApi,
    BillingInvoice,
    RoutingRules,
}

enum SpendLeverKind {
    Range { max_pct: u32 },
    Switch,
}

struct SpendKpi {
    label: u8[..32] = [],
    value: u8[..32] = [],
    has_change: bool = false,
    change: u8[..48] = [],
    good: bool = false,
}

struct SpendModelPart {
    name: u8[..32] = [],
    value: f64 = 0.0,
}

struct SpendSplitGroup {
    name: u8[..32] = [],
    has_logo: bool = false,
    logo: u8[..16] = [],
    tone: SpendBarTone = SpendBarTone.Coral,
    parts: SpendModelPart[..4] = [],
}

struct SpendLever {
    id: u8[..32] = [],
    label: u8[..64] = [],
    detail: u8[..96] = [],
    kind: SpendLeverKind = SpendLeverKind.Switch,
    base_dollars: f64 = 0.0,
    save_rate: f64 = 0.0,
    value: f64 = 0.0,
}

enum SpendChart {
    None,
    Split {
        title: u8[..40] = [],
        has_prev_total: bool = false,
        previous_total: f64 = 0.0,
        has_since_label: bool = false,
        since_label: u8[..32] = [],
        groups: SpendSplitGroup[..4] = [],
        has_alt_tabs: bool = false,
        alt_tab0: u8[..24] = [],
        alt_tab1: u8[..24] = [],
        alt_groups: SpendSplitGroup[..4] = [],
    },
    Trend {
        labels: u8[..12][..12] = [],
        current: f64[..12] = [],
        previous: f64[..12] = [],
        has_mark: bool = false,
        mark: i64 = 0,
    },
    Plan {
        now_dollars: f64 = 48200.0,
        months: u8[..12][..8] = [],
        monthly_growth: f64 = 0.08,
        levers: SpendLever[..6] = [],
    },
}

struct SpendChartFocus {
    turn_id: u8[..24] = [],
    from_idx: i64 = 0,
    to_idx: i64 = 0,
    label: u8[..48] = [],
    detail: u8[..64] = [],
}

enum SpendTurn {
    User {
        id: u8[..24] = [],
        has_quote: bool = false,
        quote: u8[..160] = [],
        text: u8[..256] = [],
    },
    Assistant {
        id: u8[..24] = [],
        text: u8[..320] = [],
        kpis: SpendKpi[..3] = [],
        chart: SpendChart = SpendChart.None,
        has_caption: bool = false,
        caption: u8[..96] = [],
        sources: u8[..24][..4] = [],
        next: u8[..48][..4] = [],
        liked: bool = false,
        streaming: bool = false,
    },
}

enum AiChatSpendEvent {
    Navigate { label: u8[..48] },
    Ask { question: u8[..256], has_focus: bool, focus: SpendChartFocus },
    SelectChartPart { focus: SpendChartFocus },
    AdjustLever { id: u8[..32], value: f64 },
    ApplyPlan { monthly_savings: f64 },
    CopyAnswer { turn_id: u8[..24] },
    OpenSource { source: u8[..32] },
    ExportLedger { turn_id: u8[..24] },
    Feedback { turn_id: u8[..24], liked: bool },
    Regenerate { turn_id: u8[..24] },
}

enum ComposerMenu {
    None,
    Add,
    Approval,
    Model,
}

struct ActivePick {
    active: bool = false,
    turn_id: u8[..24] = [],
    anchor: i64 = 0,
    from_idx: i64 = 0,
    to_idx: i64 = 0,
    is_bar: bool = false,
    ask_open: bool = false,
}

struct PlanProjection {
    monthly_save: f64 = 0.0,
    six_mo_save: f64 = 0.0,
    baseline_k: f64[..8] = [],
    planned_k: f64[..8] = [],
}

// --- Safe UTF-8 Fixed-Buffer Helpers ---

fn utf8_prefix_len(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf12(s: const u8[:]) -> u8[..12] {
    var out: u8[..12] = [];
    let n = utf8_prefix_len(s, 12);
    if n > 0 { out.append(s[0..n]); }
    out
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

fn buf40(s: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_prefix_len(s, 40);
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

fn buf160(s: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_prefix_len(s, 160);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_prefix_len(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf320(s: const u8[:]) -> u8[..320] {
    var out: u8[..320] = [];
    let n = utf8_prefix_len(s, 320);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn utf8_char_count(s: const u8[:]) -> i64 {
    var n: i64 = 0;
    for b in s {
        if (b & 0xc0) != 0x80 { n += 1; }
    }
    n
}

fn utf8_take_chars(s: const u8[:], count: i64) -> const u8[:] {
    if count <= 0 { return s[0..0]; }
    var pos: i64 = 0;
    var taken: i64 = 0;
    while pos < s.len && taken < count {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        taken += 1;
    }
    s[0..pos]
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\n' || s[lo] == '\r') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\n' || s[hi - 1] == '\r') { hi -= 1; }
    s[lo..hi]
}

// --- Constructors & Domain Logic (Exact Rust Parity) ---

fn spend_kpi(label: const u8[:], value: const u8[:], change: const u8[:], good: bool) -> SpendKpi {
    SpendKpi {
        label: buf32(label),
        value: buf32(value),
        has_change: change.len > 0,
        change: buf48(change),
        good: good,
    }
}

fn spend_kpi_plain(label: const u8[:], value: const u8[:], good: bool) -> SpendKpi {
    SpendKpi {
        label: buf32(label),
        value: buf32(value),
        has_change: false,
        change: [],
        good: good,
    }
}

fn spend_model_part(name: const u8[:], value: f64) -> SpendModelPart {
    SpendModelPart { name: buf32(name), value: value }
}

fn group_total(g: const SpendSplitGroup&) -> f64 {
    var tot: f64 = 0.0;
    for part in g.parts { tot += part.value; }
    tot
}

fn lever_monthly_savings(lv: const SpendLever&) -> f64 {
    match lv.kind {
        Range r => {
            let clamped = min(r.max_pct as f64, max(0.0, lv.value));
            lv.base_dollars * (clamped / 100.0) * lv.save_rate
        },
        Switch => {
            if lv.value >= 0.5 { lv.base_dollars * lv.save_rate } else { 0.0 }
        },
    }
}

fn lever_is_active(lv: const SpendLever&) -> bool {
    lever_monthly_savings(lv) > 1.0
}

fn resolve_tone(tone: SpendBarTone, p: kui::ProPalette) -> kgpui::Hsla {
    match tone {
        Coral => if p.dark { kui_ui::rgb(0xE07D5B) } else { kui_ui::rgb(0xD97757) },
        Teal => if p.dark { kui_ui::rgb(0x25BFA9) } else { kui_ui::rgb(0x13B3A0) },
        Blue => if p.dark { kui_ui::rgb(0x1E96FF) } else { kui_ui::rgb(0x0190FE) },
        Purple => p.purple,
        Amber => p.amber,
    }
}

fn approval_label(ui: const kui_ui::Ui&, m: SpendApprovalMode) -> const u8[:] {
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

fn append_1dp(out: u8[..64]&, v: f64) {
    let tenths = floor(abs(v) * 10.0 + 0.5) as i64;
    if v < 0.0 && tenths > 0 { out.push('-'); }
    format(out, tenths / 10, ".", tenths % 10);
}

fn format_k_axis(dollars: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let k_whole = floor(max(0.0, dollars / 1000.0) + 0.5) as i64;
    format(out, "$", k_whole, "k");
    out
}

fn format_bar_top(dollars: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let k = dollars / 1000.0;
    let rounded = floor(k + 0.5);
    if k >= 10.0 || abs(k - rounded) < 0.05 {
        format(out, "$", rounded as i64, "k");
    } else {
        let t = floor(max(0.0, k) * 10.0 + 0.5) as i64;
        format(out, "$", t / 10, ".", t % 10, "k");
    }
    out
}

fn format_spend_short(dollars: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let k = dollars / 1000.0;
    if k >= 1.0 {
        let t = floor(k * 10.0 + 0.5) as i64;
        format(out, "$", t / 10, ".", t % 10, "K");
    } else {
        let whole = floor(max(0.0, dollars) + 0.5) as i64;
        format(out, "$", whole);
    }
    out
}

fn format_dollars_comma(dollars: f64) -> u8[..32] {
    let whole = floor(max(0.0, dollars) + 0.5) as u64;
    var raw: u8[..24] = [];
    format(raw, whole);
    var out: u8[..32] = [];
    out.push('$');
    for i in 0..raw.len {
        let rem = raw.len - i;
        if i > 0 && (rem % 3) == 0 && out.len < 32 {
            out.push(',');
        }
        if out.len < 32 { out.push(raw[i]); }
    }
    out
}

fn format_save_k_mo(dollars: f64, signed_minus: bool) -> u8[..24] {
    var out: u8[..24] = [];
    let tenths = floor(max(0.0, dollars / 1000.0) * 10.0 + 0.5) as i64;
    if tenths == 0 {
        out.append("$0/mo");
        return out;
    }
    if signed_minus {
        format(out, "-$", tenths / 10, ".", tenths % 10, "K/mo");
    } else {
        format(out, "$", tenths / 10, ".", tenths % 10, "K/mo");
    }
    out
}

fn compute_split_bar_focus(groups: const SpendSplitGroup[:], index: i64) -> u8[..48], u8[..64], bool {
    if index < 0 || index >= groups.len {
        return buf48(""), buf64(""), false;
    }
    var grand: f64 = 0.0;
    for g in groups { grand += group_total(g); }
    let grp = groups[index];
    let tot = group_total(grp);
    let pct: i64 = if grand > 0.0 { floor(tot / grand * 100.0 + 0.5) as i64 } else { 0 };
    var detail: u8[..64] = [];
    let short = format_spend_short(tot);
    format(detail, short, " · ", pct, "% of spend");
    return buf48(grp.name), detail, true;
}

fn compute_plan_projection(
    now_dollars: f64,
    month_count: i64,
    monthly_growth: f64,
    levers: const SpendLever[:],
) -> PlanProjection {
    var monthly_save: f64 = 0.0;
    for lv in levers { monthly_save += lever_monthly_savings(lv); }
    let save_ratio: f64 = if now_dollars > 0.0 {
        min(0.85, max(0.0, monthly_save / now_dollars))
    } else {
        0.0
    };
    let n = min(8, max(2, month_count));
    var proj = PlanProjection {
        monthly_save: monthly_save,
        six_mo_save: 0.0,
        baseline_k: [],
        planned_k: [],
    };
    var mult: f64 = 1.0;
    for m in 0..n {
        let base_m = now_dollars * mult;
        let plan_m = if m == 0 { base_m } else { base_m * (1.0 - save_ratio) };
        if m > 0 { proj.six_mo_save += base_m - plan_m; }
        proj.baseline_k.push(base_m / 1000.0);
        proj.planned_k.push(plan_m / 1000.0);
        mult *= (1.0 + monthly_growth);
    }
    proj
}

// --- Sample Data & Domain Responder (Exact 1:1 with ai_chat_spend.rs) ---

fn sample_provider_groups() -> SpendSplitGroup[..4] {
    var gs: SpendSplitGroup[..4] = [];
    var g0 = SpendSplitGroup { name: buf32("Anthropic"), has_logo: true, logo: buf16("claude"), tone: SpendBarTone.Coral, parts: [] };
    g0.parts.push(spend_model_part("Claude Opus 5.5", 26400.0));
    g0.parts.push(spend_model_part("Claude Sonnet 5.5", 8800.0));
    g0.parts.push(spend_model_part("Claude Haiku 5.5", 2100.0));
    gs.push(g0);

    var g1 = SpendSplitGroup { name: buf32("OpenAI"), has_logo: true, logo: buf16("openai"), tone: SpendBarTone.Teal, parts: [] };
    g1.parts.push(spend_model_part("GPT-6", 5100.0));
    g1.parts.push(spend_model_part("GPT-6 mini", 1900.0));
    gs.push(g1);

    var g2 = SpendSplitGroup { name: buf32("Google"), has_logo: true, logo: buf16("gemini"), tone: SpendBarTone.Blue, parts: [] };
    g2.parts.push(spend_model_part("Gemini 3 Pro", 2700.0));
    g2.parts.push(spend_model_part("Gemini 3 Flash", 1200.0));
    gs.push(g2);
    gs
}

fn sample_team_groups() -> SpendSplitGroup[..4] {
    var gs: SpendSplitGroup[..4] = [];
    var g0 = SpendSplitGroup { name: buf32("Platform"), has_logo: false, logo: [], tone: SpendBarTone.Coral, parts: [] };
    g0.parts.push(spend_model_part("Opus 5.5", 13800.0));
    g0.parts.push(spend_model_part("Sonnet 5.5", 4100.0));
    g0.parts.push(spend_model_part("GPT-6", 1500.0));
    gs.push(g0);

    var g1 = SpendSplitGroup { name: buf32("Product"), has_logo: false, logo: [], tone: SpendBarTone.Purple, parts: [] };
    g1.parts.push(spend_model_part("Opus 5.5", 8200.0));
    g1.parts.push(spend_model_part("Sonnet 5.5", 4200.0));
    g1.parts.push(spend_model_part("Gemini 3", 2400.0));
    gs.push(g1);

    var g2 = SpendSplitGroup { name: buf32("Growth"), has_logo: false, logo: [], tone: SpendBarTone.Teal, parts: [] };
    g2.parts.push(spend_model_part("Opus 5.5", 3100.0));
    g2.parts.push(spend_model_part("GPT-6", 3600.0));
    g2.parts.push(spend_model_part("Gemini 3", 1900.0));
    gs.push(g2);

    var g3 = SpendSplitGroup { name: buf32("Support"), has_logo: false, logo: [], tone: SpendBarTone.Blue, parts: [] };
    g3.parts.push(spend_model_part("Haiku & mini", 3400.0));
    g3.parts.push(spend_model_part("Sonnet 5.5", 2000.0));
    gs.push(g3);
    gs
}

fn sample_plan_levers() -> SpendLever[..6] {
    var out: SpendLever[..6] = [];
    out.push(SpendLever {
        id: buf32("sonnet-routing"),
        label: buf64("Route routine steps to Sonnet 5.5"),
        detail: buf96("Classification, file lookups and short summaries currently on Opus 5.5"),
        kind: SpendLeverKind.Range { max_pct: 80 },
        base_dollars: 26400.0,
        save_rate: 0.62,
        value: 50.0,
    });
    out.push(SpendLever {
        id: buf32("prompt-cache"),
        label: buf64("Cache repeated system & repo prompts"),
        detail: buf96("Long agent runs resend ~42K context tokens on every tool step"),
        kind: SpendLeverKind.Range { max_pct: 90 },
        base_dollars: 18200.0,
        save_rate: 0.45,
        value: 60.0,
    });
    out.push(SpendLever {
        id: buf32("batch-evals"),
        label: buf64("Batch overnight evaluations & digests"),
        detail: buf96("50% off batch pricing for scheduled non-interactive runs"),
        kind: SpendLeverKind.Switch,
        base_dollars: 6400.0,
        save_rate: 0.50,
        value: 1.0,
    });
    out
}

fn sample_spend_turns() -> SpendTurn[..12] {
    var turns: SpendTurn[..12] = [];
    turns.push(SpendTurn.User {
        id: buf24("u-1"),
        has_quote: false,
        quote: [],
        text: buf256("Where does our AI spend go?"),
    });

    var kpis: SpendKpi[..3] = [];
    kpis.push(spend_kpi("Spend this month", "$48.2K", "+22.0% vs. October", false));
    kpis.push(spend_kpi("Per active user", "$3.10", "+4.2% vs. October", false));
    kpis.push(spend_kpi("Runs", "18.4K", "+31.5% vs. October", true));

    var sources: u8[..24][..4] = [];
    sources.push(buf24("Usage API"));
    sources.push(buf24("Billing"));

    var next: u8[..48][..4] = [];
    next.push(buf48("Where can we save?"));
    next.push(buf48("Show the trend"));
    next.push(buf48("Which team spends most?"));

    turns.push(SpendTurn.Assistant {
        id: buf24("a-1"),
        text: buf320("You spent $48.2K on AI this month – 22% more than in October. Opus 5.5 is more than half of it, mostly long agent runs; GPT-6 and Gemini are small and steady."),
        kpis: kpis,
        chart: SpendChart.Split {
            title: buf40("November"),
            has_prev_total: true,
            previous_total: 39500.0,
            has_since_label: true,
            since_label: buf32("October"),
            groups: sample_provider_groups(),
            has_alt_tabs: true,
            alt_tab0: buf24("Providers"),
            alt_tab1: buf24("Teams"),
            alt_groups: sample_team_groups(),
        },
        has_caption: false,
        caption: [],
        sources: sources,
        next: next,
        liked: false,
        streaming: false,
    });
    turns
}

fn build_spend_answer(question: const u8[:], has_focus: bool = false, focus: SpendChartFocus = SpendChartFocus {}) -> SpendTurn {
    if has_focus {
        var txt: u8[..320] = [];
        format(
            txt,
            focus.label,
            " (",
            focus.detail,
            ") is driven by multi-step code review and repository indexing agents; enabling prompt caching cuts repeated input tokens by 44%.",
        );
        var kpis: SpendKpi[..3] = [];
        kpis.push(spend_kpi("Focused slice", focus.label, focus.detail, false));
        kpis.push(spend_kpi("Uncached input", "61%", "Eligible for 5m cache", true));
        kpis.push(spend_kpi("Est. savings", "-$6.4K/mo", "With routing + cache", true));
        var sources: u8[..24][..4] = [];
        sources.push(buf24("Usage API"));
        sources.push(buf24("Billing"));
        var next: u8[..48][..4] = [];
        next.push(buf48("Where can we save?"));
        next.push(buf48("Which team spends most?"));
        return SpendTurn.Assistant {
            id: buf24("a-focus"),
            text: txt,
            kpis: kpis,
            chart: SpendChart.None,
            has_caption: false,
            caption: [],
            sources: sources,
            next: next,
            liked: false,
            streaming: false,
        };
    }

    if kui::contains_ci(question, "rule") {
        var kpis: SpendKpi[..3] = [];
        kpis.push(spend_kpi("Active rules", "3", "Staged for review", true));
        kpis.push(spend_kpi("Projected Dec", "$31.9K", "-33.8% vs. November", true));
        kpis.push(spend_kpi("Latency impact", "-18%", "Faster Sonnet steps", true));
        var sources: u8[..24][..4] = [];
        sources.push(buf24("Usage API"));
        sources.push(buf24("Routing rules"));
        var next: u8[..48][..4] = [];
        next.push(buf48("Show the trend"));
        next.push(buf48("Which team spends most?"));
        return SpendTurn.Assistant {
            id: buf24("a-rules"),
            text: buf320("Staged three routing rules in model-routing.toml: routine classification and file lookups move to Sonnet 5.5, repository contexts above 16K tokens enable 5-minute prompt caching, and nightly evaluations run on the Batch API."),
            kpis: kpis,
            chart: SpendChart.None,
            has_caption: false,
            caption: [],
            sources: sources,
            next: next,
            liked: false,
            streaming: false,
        };
    }

    if kui::contains_ci(question, "save") || kui::contains_ci(question, "plan") || kui::contains_ci(question, "lever") {
        var kpis: SpendKpi[..3] = [];
        kpis.push(spend_kpi("Current pace", "$48.2K/mo", "+8% monthly growth", false));
        kpis.push(spend_kpi("With default plan", "$31.9K/mo", "-33.8% vs. current", true));
        kpis.push(spend_kpi("Quality impact", "None", "Keeps Opus on synthesis", true));
        var months: u8[..12][..8] = [];
        months.push(buf12("Nov"));
        months.push(buf12("Dec"));
        months.push(buf12("Jan"));
        months.push(buf12("Feb"));
        months.push(buf12("Mar"));
        months.push(buf12("Apr"));
        var sources: u8[..24][..4] = [];
        sources.push(buf24("Usage API"));
        sources.push(buf24("Billing"));
        var next: u8[..48][..4] = [];
        next.push(buf48("Show the trend"));
        next.push(buf48("Which team spends most?"));
        return SpendTurn.Assistant {
            id: buf24("a-plan"),
            text: buf320("Three changes trim about $16.3K a month without touching final code-generation quality. Adjust the levers below to see how the six-month forecast responds."),
            kpis: kpis,
            chart: SpendChart.Plan {
                now_dollars: 48200.0,
                months: months,
                monthly_growth: 0.08,
                levers: sample_plan_levers(),
            },
            has_caption: false,
            caption: [],
            sources: sources,
            next: next,
            liked: false,
            streaming: false,
        };
    }

    if kui::contains_ci(question, "trend") || kui::contains_ci(question, "week") {
        var kpis: SpendKpi[..3] = [];
        kpis.push(spend_kpi("Peak week (W46)", "$13.6K", "+38.8% vs. W44", false));
        kpis.push(spend_kpi("Weekly average", "$12.1K", "+22.0% vs. October", false));
        kpis.push(spend_kpi("Cost per run", "$2.62", "-7.4% vs. October", true));
        var labels: u8[..12][..12] = [];
        for w in 40..48 {
            var lb: u8[..12] = [];
            format(lb, "W", w);
            labels.push(lb);
        }
        var cur: f64[..12] = [9.4, 9.8, 10.2, 10.9, 11.4, 12.2, 13.6, 12.8];
        var prev: f64[..12] = [8.1, 8.4, 8.6, 8.9, 9.2, 9.6, 10.1, 9.9];
        var sources: u8[..24][..4] = [];
        sources.push(buf24("Usage API"));
        sources.push(buf24("Billing"));
        var next: u8[..48][..4] = [];
        next.push(buf48("Where can we save?"));
        next.push(buf48("Which team spends most?"));
        return SpendTurn.Assistant {
            id: buf24("a-trend"),
            text: buf320("Weekly AI spend climbed from $9.8K at the start of November to $13.6K in W46 when autonomous test-fixing rolled out across Platform."),
            kpis: kpis,
            chart: SpendChart.Trend {
                labels: labels,
                current: cur,
                previous: prev,
                has_mark: true,
                mark: 6,
            },
            has_caption: true,
            caption: buf96("Weekly AI spend ($K) · W46 Platform agent rollout"),
            sources: sources,
            next: next,
            liked: false,
            streaming: false,
        };
    }

    var kpis: SpendKpi[..3] = [];
    kpis.push(spend_kpi("Platform", "$19.4K", "40% of total · +29% MoM", false));
    kpis.push(spend_kpi("Product", "$14.8K", "31% of total · +18% MoM", false));
    kpis.push(spend_kpi("Support & Growth", "$14.0K", "29% of total · +14% MoM", true));
    var sources: u8[..24][..4] = [];
    sources.push(buf24("Usage API"));
    sources.push(buf24("Billing"));
    var next: u8[..48][..4] = [];
    next.push(buf48("Where can we save?"));
    next.push(buf48("Show the trend"));
    SpendTurn.Assistant {
        id: buf24("a-teams"),
        text: buf320("Platform accounts for 40% of November spend ($19.4K), mostly background CI triage and migration agents on Opus 5.5. Product and Growth together make up $23.4K."),
        kpis: kpis,
        chart: SpendChart.Split {
            title: buf40("November by team"),
            has_prev_total: true,
            previous_total: 39500.0,
            has_since_label: true,
            since_label: buf32("October"),
            groups: sample_team_groups(),
            has_alt_tabs: true,
            alt_tab0: buf24("Teams"),
            alt_tab1: buf24("Providers"),
            alt_groups: sample_provider_groups(),
        },
        has_caption: false,
        caption: [],
        sources: sources,
        next: next,
        liked: false,
        streaming: false,
    }
}

// --- Screen Struct, Builders & Runtime Methods ---

struct AiChatSpendScreen {
    id_str: const u8[:] = "ai-chat-spend",
    shell: kui::AppShell = kui::AppShell {
        id_str: "ai-chat-spend-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        workspace_idx: 0,
        active_nav: 8,
        side_cards: false,
        sidebar_collapsed: true,
        has_work_area: true,
        panel_open: false,
        panel_width: 360.0,
        ..
    },
    workspace: const u8[:] = "Acme",
    user_name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@acme.ai",
    standalone: bool = false,
    turns: SpendTurn[..12] = [],
    alt_split_turns: u8[..24][..12] = [],
    trend_recent_turns: u8[..24][..12] = [],
    has_hovered_point: bool = false,
    hovered_turn_id: u8[..24] = [],
    hovered_idx: i64 = 0,
    has_last_hovered: bool = false,
    last_hovered_turn_id: u8[..24] = [],
    last_hovered_idx: i64 = 0,
    keyboard_point: i64 = 0,
    active_pick: ActivePick = ActivePick {},
    has_last_pick_focus: bool = false,
    last_pick_turn_id: u8[..24] = [],
    last_pick_is_bar: bool = false,
    last_pick_focus: SpendChartFocus = SpendChartFocus {},
    dragging_pick: bool = false,
    dragging_slider: bool = false,
    dragging_slider_turn_id: u8[..24] = [],
    dragging_slider_idx: i64 = -1,
    has_artifact: bool = false,
    artifact_kind: SpendArtifactKind = SpendArtifactKind.UsageApi,
    has_copied_turn: bool = false,
    copied_turn_id: u8[..24] = [],
    copied_at: f64 = -10.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_msg: u8[..96] = [],
    expanded_sql_turns: u8[..24][..12] = [],
    approval_mode: SpendApprovalMode = SpendApprovalMode.RequestApproval,
    selected_model: i64 = 0,
    open_menu: ComposerMenu = ComposerMenu.None,
    last_menu: ComposerMenu = ComposerMenu.Add,
    attachments: u8[..24][..6] = [],
    last_attachments: u8[..24][..6] = [],
    recording: bool = false,
    recording_started: f64 = -1.0,
    composer_editor: kui::Editor = kui::Editor {
        id: 0,
        mode: kui::InputMode.InlineMulti,
        ..
    },
    pick_editor: kui::Editor = kui::Editor {
        id: 0,
        mode: kui::InputMode.InlineSingle,
        ..
    },
    prev_composer_focused: bool = false,
    streaming_active: bool = false,
    stream_turn_id: u8[..24] = [],
    stream_full_text: u8[..320] = [],
    stream_started: f64 = -1.0,
    loading: bool = false,
    empty: bool = false,
    boot_at: f64 = -1.0,
    scroll_to_bottom_pending: bool = false,
    scroll_clamp_pending: bool = false,
    turn_seq: i64 = 2,
    events: AiChatSpendEvent[..32] = [],
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn turn_key(base: u64, prefix: const u8[:], turn_id: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, prefix), turn_id)
}

fn turn_idx_key(base: u64, prefix: const u8[:], turn_id: const u8[:], idx: i64) -> u64 {
    kui_ui::eid_index(turn_key(base, prefix, turn_id), idx)
}

fn slider_eid(base: u64, turn_id: const u8[:], lever_idx: i64) -> u64 {
    turn_idx_key(base, "lever-rng", turn_id, lever_idx)
}

fn switch_eid(base: u64, turn_id: const u8[:], lever_idx: i64) -> u64 {
    turn_idx_key(base, "lever-sw", turn_id, lever_idx)
}

fn new(id: const u8[:] = "ai-chat-spend") -> AiChatSpendScreen {
    let sh = kui::app_shell_new("ai-chat-spend-shell", kui::AppShellLayout.Inset)
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_active(8)
        .app_shell_with_side_cards(false)
        .app_shell_with_sidebar_collapsed(true)
        .app_shell_with_work_area(true, false)
        .app_shell_with_panel_width(360.0);
    let base = kui_ui::eid_hash(id);
    AiChatSpendScreen {
        id_str: id,
        shell: sh,
        turns: sample_spend_turns(),
        composer_editor: kui::Editor {
            id: key(base, "composer-ed"),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask about spend, models or teams…",
            ..
        },
        pick_editor: kui::Editor {
            id: key(base, "pick-ed"),
            mode: kui::InputMode.InlineSingle,
            placeholder: "Ask about this selection…",
            ..
        },
        boot_at: kui_ui::now_secs(),
        turn_seq: 2,
        ..
    }
}

fn with_standalone(s: AiChatSpendScreen, standalone: bool = true) -> AiChatSpendScreen {
    AiChatSpendScreen { standalone: standalone, ..s }
}

fn with_turns(s: AiChatSpendScreen, turns: SpendTurn[..12]) -> AiChatSpendScreen {
    AiChatSpendScreen { turns: turns, turn_seq: turns.len, ..s }
}

fn with_panel_open(s: AiChatSpendScreen, open: bool) -> AiChatSpendScreen {
    var out = s;
    if open && !out.has_artifact {
        out.has_artifact = true;
        out.artifact_kind = SpendArtifactKind.UsageApi;
    }
    out.shell.panel_open = open;
    out
}

fn with_loading(s: AiChatSpendScreen, loading: bool) -> AiChatSpendScreen {
    AiChatSpendScreen { loading: loading, ..s }
}

fn with_empty(s: AiChatSpendScreen, empty: bool) -> AiChatSpendScreen {
    AiChatSpendScreen { empty: empty, ..s }
}

fn set_loading(s: AiChatSpendScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AiChatSpendScreen&, empty: bool) {
    s.empty = empty;
}

fn emit_event(s: AiChatSpendScreen&, ev: AiChatSpendEvent) {
    if s.events.len < 32 {
        s.events.push(ev);
    }
}

fn show_toast(s: AiChatSpendScreen&, msg: const u8[:]) {
    s.toast_msg = buf96(msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

fn open_artifact(s: AiChatSpendScreen&, kind: SpendArtifactKind) {
    s.has_artifact = true;
    s.artifact_kind = kind;
    s.shell.panel_open = true;
}

fn has_turn_flag(list: const u8[..24][:], tid: const u8[:]) -> bool {
    for x in list {
        if x == tid { return true; }
    }
    false
}

fn set_turn_flag(list: u8[..24][..12]&, tid: const u8[:], on: bool) {
    var found: i64 = -1;
    for i in 0..list.len {
        if list[i] == tid { found = i; break; }
    }
    if on {
        if found < 0 && list.len < 12 {
            list.push(buf24(tid));
        }
    } else if found >= 0 {
        for i in found..(list.len - 1) { list[i] = list[i + 1]; }
        list.resize(list.len - 1);
    }
}

fn toggle_turn_flag(list: u8[..24][..12]&, tid: const u8[:]) {
    let cur = has_turn_flag(list, tid);
    set_turn_flag(list, tid, !cur);
}

fn ask_with_quote(
    s: AiChatSpendScreen&,
    question: const u8[:],
    has_focus: bool,
    focus: SpendChartFocus,
    has_explicit_quote: bool,
    explicit_quote: const u8[:],
    reduced: bool,
) -> bool {
    if s.loading { return false; }
    let trimmed = trim_ws(question);
    if trimmed.len == 0 { return false; }

    s.empty = false;
    s.active_pick.active = false;
    s.dragging_pick = false;
    s.attachments.resize(0);

    // Keep room for both user + assistant turns within bounded 12-turn buffer
    while s.turns.len > 10 {
        for i in 0..(s.turns.len - 1) { s.turns[i] = s.turns[i + 1]; }
        s.turns.resize(s.turns.len - 1);
    }

    var q_has = false;
    var q_buf: u8[..160] = [];
    if has_explicit_quote && explicit_quote.len > 0 {
        q_has = true;
        q_buf = buf160(explicit_quote);
    } else if has_focus {
        q_has = true;
        format(q_buf, focus.label, " · ", focus.detail);
    }

    s.turn_seq += 1;
    var uid: u8[..24] = [];
    format(uid, "u-", s.turn_seq);
    s.turns.push(SpendTurn.User {
        id: uid,
        has_quote: q_has,
        quote: q_buf,
        text: buf256(trimmed),
    });

    s.turn_seq += 1;
    var aid: u8[..24] = [];
    let built = build_spend_answer(trimmed, has_focus, focus);
    let suffix_tag: const u8[:] = match built {
        Assistant a => {
            if kui::contains_ci(a.id, "plan") { "plan" }
            else if kui::contains_ci(a.id, "trend") { "trend" }
            else if kui::contains_ci(a.id, "rule") { "rules" }
            else if kui::contains_ci(a.id, "focus") { "focus" }
            else { "teams" }
        },
        User _ => "ans",
    };
    format(aid, "a-", s.turn_seq, "-", suffix_tag);

    var target_text: u8[..320] = [];
    var final_turn = built;
    match final_turn {
        Assistant a => {
            target_text = a.text;
            var a2 = a;
            a2.id = aid;
            if !reduced {
                a2.text = [];
                a2.streaming = true;
            }
            final_turn = SpendTurn.Assistant {
                id: a2.id,
                text: a2.text,
                kpis: a2.kpis,
                chart: a2.chart,
                has_caption: a2.has_caption,
                caption: a2.caption,
                sources: a2.sources,
                next: a2.next,
                liked: a2.liked,
                streaming: a2.streaming,
            };
        },
        User _ => {},
    }
    s.turns.push(final_turn);

    if !reduced {
        s.streaming_active = true;
        s.stream_turn_id = aid;
        s.stream_full_text = target_text;
        s.stream_started = kui_ui::now_secs();
    } else {
        s.streaming_active = false;
    }

    s.scroll_to_bottom_pending = true;
    s.emit_event(AiChatSpendEvent.Ask {
        question: buf256(trimmed),
        has_focus: has_focus,
        focus: focus,
    });
    true
}

fn ask(s: AiChatSpendScreen&, question: const u8[:], reduced: bool = false) -> bool {
    ask_with_quote(s, question, false, SpendChartFocus {}, false, "", reduced)
}

fn ask(s: AiChatSpendScreen&, question: const u8[:], has_focus: bool, focus: SpendChartFocus, reduced: bool = false) -> bool {
    ask_with_quote(s, question, has_focus, focus, false, "", reduced)
}

fn set_lever_value(s: AiChatSpendScreen&, turn_id: const u8[:], lever_idx: i64, raw_val: f64) -> bool {
    var emitted = false;
    var emit_id: u8[..32] = [];
    var emit_val: f64 = 0.0;

    for ti in 0..s.turns.len {
        var matched = false;
        var next_turn = s.turns[ti];
        match next_turn {
            Assistant a => {
                if a.id == turn_id {
                    match a.chart {
                        Plan pl => {
                            if lever_idx >= 0 && lever_idx < pl.levers.len {
                                var pl2 = pl;
                                let lv = pl2.levers[lever_idx];
                                let next_v: f64 = match lv.kind {
                                    Range r => {
                                        let stepped = round(raw_val / 5.0) * 5.0;
                                        min(r.max_pct as f64, max(0.0, stepped))
                                    },
                                    Switch => if raw_val >= 0.5 { 1.0 } else { 0.0 },
                                };
                                if abs(lv.value - next_v) > 0.0001 {
                                    pl2.levers[lever_idx].value = next_v;
                                    emitted = true;
                                    emit_id = lv.id;
                                    emit_val = next_v;
                                    var a2 = a;
                                    a2.chart = SpendChart.Plan {
                                        now_dollars: pl2.now_dollars,
                                        months: pl2.months,
                                        monthly_growth: pl2.monthly_growth,
                                        levers: pl2.levers,
                                    };
                                    next_turn = SpendTurn.Assistant {
                                        id: a2.id,
                                        text: a2.text,
                                        kpis: a2.kpis,
                                        chart: a2.chart,
                                        has_caption: a2.has_caption,
                                        caption: a2.caption,
                                        sources: a2.sources,
                                        next: a2.next,
                                        liked: a2.liked,
                                        streaming: a2.streaming,
                                    };
                                    matched = true;
                                }
                            }
                        },
                        _ => {},
                    }
                }
            },
            User _ => {},
        }
        if matched {
            s.turns[ti] = next_turn;
        }
    }
    if emitted {
        s.emit_event(AiChatSpendEvent.AdjustLever { id: emit_id, value: emit_val });
    }
    emitted
}

fn current_focus_for_pick(s: const AiChatSpendScreen&, pick: const ActivePick&) -> SpendChartFocus, bool {
    if !pick.active { return SpendChartFocus {}, false; }
    for ti in 0..s.turns.len {
        match s.turns[ti] {
            Assistant a => {
                if a.id == pick.turn_id {
                    match a.chart {
                        Split sp => {
                            let use_alt = has_turn_flag(s.alt_split_turns, a.id) && sp.alt_groups.len > 0;
                            let active = if use_alt { sp.alt_groups } else { sp.groups };
                            if active.len == 0 { return SpendChartFocus {}, false; }
                            let idx = min(active.len - 1, max(0, pick.from_idx));
                            let lbl, det, ok = compute_split_bar_focus(active, idx);
                            if !ok { return SpendChartFocus {}, false; }
                            return SpendChartFocus {
                                turn_id: pick.turn_id,
                                from_idx: idx,
                                to_idx: idx,
                                label: lbl,
                                detail: det,
                            }, true;
                        },
                        Trend tr_ch => {
                            if tr_ch.current.len == 0 || tr_ch.labels.len == 0 { return SpendChartFocus {}, false; }
                            let max_i = min(tr_ch.current.len, tr_ch.labels.len) - 1;
                            let lo = min(max_i, max(0, min(pick.from_idx, pick.to_idx)));
                            let hi = min(max_i, max(0, max(pick.from_idx, pick.to_idx)));
                            var sum_cur: f64 = 0.0;
                            var sum_prev: f64 = 0.0;
                            for k in lo..(hi + 1) {
                                sum_cur += tr_ch.current[k];
                                if k < tr_ch.previous.len { sum_prev += tr_ch.previous[k]; }
                            }
                            var lbl: u8[..48] = [];
                            if lo == hi {
                                format(lbl, tr_ch.labels[lo]);
                            } else {
                                format(lbl, tr_ch.labels[lo], " – ", tr_ch.labels[hi]);
                            }
                            var det: u8[..64] = [];
                            det.push('$');
                            append_1dp(det, sum_cur);
                            det.push('K');
                            if sum_prev > 0.0 {
                                let pct = (sum_cur - sum_prev) / sum_prev * 100.0;
                                det.append(" · ");
                                if pct >= 0.0 { det.push('+'); }
                                append_1dp(det, pct);
                                det.append("% vs. prior");
                            }
                            return SpendChartFocus {
                                turn_id: pick.turn_id,
                                from_idx: lo,
                                to_idx: hi,
                                label: lbl,
                                detail: det,
                            }, true;
                        },
                        _ => { return SpendChartFocus {}, false; },
                    }
                }
            },
            User _ => {},
        }
    }
    return SpendChartFocus {}, false;
}

// --- Frame Streaming & Interaction Update ---

fn advance_streaming(s: AiChatSpendScreen&, ui: kui_ui::Ui&, reduced: bool) {
    let now = kui_ui::now_secs();
    if s.streaming_active {
        let elapsed_ms = max(0.0, (now - s.stream_started) * 1000.0) as f32;
        if reduced || elapsed_ms >= 1150.0 {
            for ti in 0..s.turns.len {
                var updated = false;
                var nt = s.turns[ti];
                match nt {
                    Assistant a => {
                        if a.id == s.stream_turn_id {
                            nt = SpendTurn.Assistant {
                                id: a.id,
                                text: s.stream_full_text,
                                kpis: a.kpis,
                                chart: a.chart,
                                has_caption: a.has_caption,
                                caption: a.caption,
                                sources: a.sources,
                                next: a.next,
                                liked: a.liked,
                                streaming: false,
                            };
                            updated = true;
                        }
                    },
                    User _ => {},
                }
                if updated {
                    s.turns[ti] = nt;
                    if ti == s.turns.len - 1 { s.scroll_to_bottom_pending = true; }
                }
            }
            s.streaming_active = false;
        } else {
            let think_ms: f32 = 260.0;
            if elapsed_ms > think_ms {
                let frac = kui_ui::clamp01((elapsed_ms - think_ms) / 890.0);
                let total_chars = utf8_char_count(s.stream_full_text);
                let vis_chars = min(total_chars, ceil(total_chars * frac) as i64);
                let partial = buf320(utf8_take_chars(s.stream_full_text, vis_chars));
                for ti in 0..s.turns.len {
                    var updated = false;
                    var nt = s.turns[ti];
                    match nt {
                        Assistant a => {
                            if a.id == s.stream_turn_id {
                                nt = SpendTurn.Assistant {
                                    id: a.id,
                                    text: partial,
                                    kpis: a.kpis,
                                    chart: a.chart,
                                    has_caption: a.has_caption,
                                    caption: a.caption,
                                    sources: a.sources,
                                    next: a.next,
                                    liked: a.liked,
                                    streaming: true,
                                };
                                updated = true;
                            }
                        },
                        User _ => {},
                    }
                    if updated { s.turns[ti] = nt; }
                }
            }
            ui.request_animation_frame();
        }
    }

    if s.has_copied_turn {
        if (now - s.copied_at) >= 2.45 {
            s.has_copied_turn = false;
        } else if !reduced {
            ui.request_animation_frame();
        }
    }
    if (s.loading || s.recording) && !reduced {
        ui.request_animation_frame();
    }
}

fn in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

fn col_at_x(b: kui_ui::Bounds, x: f32, n: i64) -> i64 {
    if n <= 1 || b.size.width <= 1.0 { return 0; }
    let frac = kui_ui::clamp01((x - b.origin.x) / b.size.width);
    min(n - 1, max(0, floor(frac * n) as i64))
}

fn build_plan_summary_quote(levers: const SpendLever[:], monthly_save: f64) -> u8[..160] {
    var out: u8[..160] = [];
    out.append("Plan · ");
    let sav = format_save_k_mo(monthly_save, true);
    out.append(sav);
    out.append(" (");
    var any_active = false;
    for lv in levers {
        if !lever_is_active(lv) { continue; }
        if any_active { out.append(", "); }
        any_active = true;
        match lv.kind {
            Range _ => {
                let pct = floor(lv.value + 0.5) as i64;
                var part: u8[..80] = [];
                format(part, pct, "% ", lv.label);
                let rem = max(0, 158 - out.len);
                let take = utf8_prefix_len(part, rem);
                if take > 0 { out.append(part[0..take]); }
            },
            Switch => {
                let rem = max(0, 158 - out.len);
                let take = utf8_prefix_len(lv.label, rem);
                if take > 0 { out.append(lv.label[0..take]); }
            },
        }
    }
    if !any_active { out.append("no changes"); }
    if out.len < 160 { out.push(')'); }
    out
}

fn sql_for_turn(turn_id: const u8[:]) -> const u8[:] {
    if kui::contains_ci(turn_id, "plan") {
        return "SELECT step_kind, model, SUM(uncached_input_tokens) AS uncached_tok,\n       SUM(cost_usd) * 0.62 AS sonnet_route_savings_usd\nFROM telemetry.llm_runs WHERE month = '2026-11' GROUP BY 1, 2;";
    }
    if kui::contains_ci(turn_id, "trend") {
        return "SELECT date_trunc('week', started_at) AS wk, SUM(cost_usd) / 1000.0 AS spend_k\nFROM telemetry.llm_runs WHERE started_at >= '2026-10-01' GROUP BY 1 ORDER BY 1;";
    }
    "SELECT provider, model, SUM(input_usd + cached_usd + output_usd) AS spend_usd\nFROM billing.model_usage_daily WHERE billing_month = '2026-11'\nGROUP BY 1, 2 ORDER BY spend_usd DESC;"
}

fn update_interactions(s: AiChatSpendScreen&, ui: kui_ui::Ui&, base: u64, reduced: bool) {
    let comp_id = key(base, "composer-ed");
    let pick_id = key(base, "pick-ed");
    s.composer_editor.id = comp_id;
    s.composer_editor.mode = kui::InputMode.InlineMulti;
    s.pick_editor.id = pick_id;
    s.pick_editor.mode = kui::InputMode.InlineSingle;

    // Close open composer menu whenever composer editor gains focus
    let comp_focused = ui.is_focused(comp_id);
    if comp_focused && !s.prev_composer_focused {
        s.open_menu = ComposerMenu.None;
    }
    s.prev_composer_focused = comp_focused;

    let shell_blocking = s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open;

    // 1. Live Editor input handling (`composer_editor` & `pick_editor`)
    // Prevent stale kgpui keyboard focus activation (Space/Return) from phantom-clicking
    // buttons or bars while typing inside either text editor.
    if (ui.is_focused(comp_id) || ui.is_focused(pick_id)) && ui.key_press_eid != 0 {
        ui.clicked_eid = 0;
    }

    let comp_ev = kui::edit_input(s.composer_editor, ui);
    if comp_ev == kui::EditEvent.Submitted {
        let draft = buf256(s.composer_editor.value);
        if s.ask(draft, reduced) {
            s.composer_editor.set_text("");
            s.open_menu = ComposerMenu.None;
        }
        return;
    } else if comp_ev == kui::EditEvent.Cancelled && s.recording {
        s.recording = false;
        s.recording_started = -1.0;
        return;
    }

    let pick_ev = kui::edit_input(s.pick_editor, ui);
    if pick_ev == kui::EditEvent.Submitted {
        let val = buf256(s.pick_editor.value);
        let focus, has_f = s.current_focus_for_pick(s.active_pick);
        if s.ask(val, has_f, focus, reduced) {
            s.pick_editor.set_text("");
            s.active_pick.active = false;
            ui.clear_focus();
        }
        return;
    } else if pick_ev == kui::EditEvent.Cancelled {
        s.active_pick.active = false;
        ui.clear_focus();
        return;
    }

    // 2. Empty-state starter chips
    if s.empty || s.turns.len == 0 {
        let starters: const u8[:][4] = [
            "Where does our AI spend go?",
            "Where can we save?",
            "Show the trend",
            "Which team spends most?",
        ];
        for si in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(key(base, "starter"), si)) {
                let _ = s.ask(starters[si], reduced);
                break;
            }
        }
    }

    // 3. Inline pick ask box submit & close
    if s.active_pick.active && s.active_pick.ask_open {
        let focus, has_f = s.current_focus_for_pick(s.active_pick);
        if ui.was_clicked(key(base, "pick-ask-submit")) && has_f {
            let trimmed = trim_ws(s.pick_editor.value);
            var q_buf: u8[..256] = [];
            if trimmed.len == 0 {
                format(q_buf, "What drives ", focus.label, " spend?");
            } else {
                q_buf = buf256(trimmed);
            }
            if s.ask(q_buf, true, focus, reduced) {
                s.pick_editor.set_text("");
                s.active_pick.active = false;
                ui.clear_focus();
            }
        }
        if ui.was_clicked(key(base, "pick-ask-close")) {
            s.active_pick.active = false;
            ui.clear_focus();
        }
    }

    // 4. Per-turn interactive controls (Split tabs/bars/hover, Trend range/brush/hover, Plan sliders/switch/apply, Footer/SQL/next)
    var focused_slider_handled = false;
    let turns_n = s.turns.len;
    for ti in 0..turns_n {
        let turn_snap = s.turns[ti];
        match turn_snap {
            User _ => {},
            Assistant a => {
                if a.streaming { continue; }
                let tid = a.id;

                // --- Chart interactions ---
                match a.chart {
                    Split sp => {
                        let has_alt = sp.alt_groups.len > 0 && sp.has_alt_tabs;
                        if has_alt {
                            if ui.was_clicked(turn_idx_key(base, "sp-tab", tid, 0)) {
                                set_turn_flag(s.alt_split_turns, tid, false);
                                if s.active_pick.active && s.active_pick.turn_id == tid { s.active_pick.active = false; }
                            }
                            if ui.was_clicked(turn_idx_key(base, "sp-tab", tid, 1)) {
                                set_turn_flag(s.alt_split_turns, tid, true);
                                if s.active_pick.active && s.active_pick.turn_id == tid { s.active_pick.active = false; }
                            }
                        }
                        let using_alt = has_alt && has_turn_flag(s.alt_split_turns, tid);
                        let active_groups = if using_alt { sp.alt_groups } else { sp.groups };
                        var hovered_any_bar = false;
                        for gi in 0..active_groups.len {
                            let bid = turn_idx_key(base, "pbar", tid, gi);
                            if ui.is_hovered(bid) {
                                hovered_any_bar = true;
                                if ui.has_mouse_move() {
                                    s.has_hovered_point = true;
                                    s.hovered_turn_id = tid;
                                    s.hovered_idx = gi;
                                    s.keyboard_point = gi;
                                }
                            }
                            if ui.was_clicked(bid) {
                                let pk = ActivePick {
                                    active: true,
                                    turn_id: tid,
                                    anchor: gi,
                                    from_idx: gi,
                                    to_idx: gi,
                                    is_bar: true,
                                    ask_open: true,
                                };
                                s.active_pick = pk;
                                let foc, ok = s.current_focus_for_pick(pk);
                                if ok { s.emit_event(AiChatSpendEvent.SelectChartPart { focus: foc }); }
                                s.pick_editor.set_text("");
                                ui.set_focus(s.pick_editor.id, false);
                            }
                        }
                        if ui.has_mouse_move() && !hovered_any_bar && s.has_hovered_point && s.hovered_turn_id == tid {
                            s.has_hovered_point = false;
                        }
                    },
                    Trend tr_ch => {
                        let can_zoom = tr_ch.current.len > 4;
                        if can_zoom {
                            if ui.was_clicked(turn_idx_key(base, "sp-rng", tid, 0)) {
                                set_turn_flag(s.trend_recent_turns, tid, false);
                                if s.active_pick.active && s.active_pick.turn_id == tid { s.active_pick.active = false; }
                            }
                            if ui.was_clicked(turn_idx_key(base, "sp-rng", tid, 1)) {
                                set_turn_flag(s.trend_recent_turns, tid, true);
                                if s.active_pick.active && s.active_pick.turn_id == tid { s.active_pick.active = false; }
                            }
                        }
                        let recent_only = can_zoom && has_turn_flag(s.trend_recent_turns, tid);
                        let offset: i64 = if recent_only { tr_ch.current.len - 4 } else { 0 };
                        let n = tr_ch.current.len - offset;
                        let plot_id = turn_key(base, "sp-tr-plot", tid);
                        let plot_b = ui.bounds_of(plot_id);
                        if plot_b.size.width > 8.0 && n > 0 {
                            for ev in ui.events {
                                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && in_bounds(plot_b, ev.x, ev.y) {
                                    let ci = col_at_x(plot_b, ev.x, n);
                                    let abs_pi = offset + ci;
                                    s.dragging_pick = true;
                                    s.active_pick = ActivePick {
                                        active: true,
                                        turn_id: tid,
                                        anchor: abs_pi,
                                        from_idx: abs_pi,
                                        to_idx: abs_pi,
                                        is_bar: false,
                                        ask_open: false,
                                    };
                                    s.has_hovered_point = true;
                                    s.hovered_turn_id = tid;
                                    s.hovered_idx = abs_pi;
                                    s.keyboard_point = abs_pi;
                                } else if ev.kind == kui_ui::UiEventKind.MouseMove {
                                    if s.dragging_pick && s.active_pick.active && s.active_pick.turn_id == tid {
                                        let ci = col_at_x(plot_b, ev.x, n);
                                        let abs_pi = offset + ci;
                                        s.active_pick.from_idx = min(s.active_pick.anchor, abs_pi);
                                        s.active_pick.to_idx = max(s.active_pick.anchor, abs_pi);
                                        s.has_hovered_point = true;
                                        s.hovered_turn_id = tid;
                                        s.hovered_idx = abs_pi;
                                        s.keyboard_point = abs_pi;
                                    } else if !s.dragging_pick {
                                        if in_bounds(plot_b, ev.x, ev.y) {
                                            let ci = col_at_x(plot_b, ev.x, n);
                                            let abs_pi = offset + ci;
                                            s.has_hovered_point = true;
                                            s.hovered_turn_id = tid;
                                            s.hovered_idx = abs_pi;
                                            s.keyboard_point = abs_pi;
                                        } else if s.has_hovered_point && s.hovered_turn_id == tid {
                                            s.has_hovered_point = false;
                                        }
                                    }
                                } else if ev.kind == kui_ui::UiEventKind.MouseUp && ev.button == 1 {
                                    if s.dragging_pick && s.active_pick.active && s.active_pick.turn_id == tid {
                                        if !ev.cancelled {
                                            let ci = col_at_x(plot_b, ev.x, n);
                                            let abs_pi = offset + ci;
                                            s.active_pick.from_idx = min(s.active_pick.anchor, abs_pi);
                                            s.active_pick.to_idx = max(s.active_pick.anchor, abs_pi);
                                        }
                                        s.dragging_pick = false;
                                        s.active_pick.ask_open = true;
                                        let foc, ok = s.current_focus_for_pick(s.active_pick);
                                        if ok { s.emit_event(AiChatSpendEvent.SelectChartPart { focus: foc }); }
                                        s.pick_editor.set_text("");
                                        ui.set_focus(s.pick_editor.id, false);
                                    }
                                }
                            }
                        }
                    },
                    Plan pl => {
                        for li in 0..pl.levers.len {
                            let lv = pl.levers[li];
                            match lv.kind {
                                Range r => {
                                    let sid = slider_eid(base, tid, li);
                                    let sb = ui.bounds_of(sid);
                                    // Pointer click-to-seek and continuous drag on slider track
                                    for ev in ui.events {
                                        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1
                                            && (ui.is_pressed(sid) || ui.was_clicked(sid) || in_bounds(sb, ev.x, ev.y))
                                        {
                                            s.dragging_slider = true;
                                            s.dragging_slider_turn_id = tid;
                                            s.dragging_slider_idx = li;
                                            s.keyboard_point = li;
                                            ui.set_focus(sid, false);
                                            if sb.size.width > 8.0 {
                                                let frac = kui_ui::clamp01((ev.x - sb.origin.x) / sb.size.width);
                                                let _ = s.set_lever_value(tid, li, (frac as f64) * r.max_pct);
                                            }
                                        } else if s.dragging_slider && s.dragging_slider_turn_id == tid && s.dragging_slider_idx == li
                                            && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp)
                                        {
                                            if !ev.cancelled && sb.size.width > 8.0 {
                                                let frac = kui_ui::clamp01((ev.x - sb.origin.x) / sb.size.width);
                                                let _ = s.set_lever_value(tid, li, (frac as f64) * r.max_pct);
                                            }
                                            if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                                                s.dragging_slider = false;
                                                s.dragging_slider_idx = -1;
                                            }
                                        }
                                    }
                                    // Direct keyboard control when this Role.Slider is focused
                                    if !shell_blocking && ui.is_focused(sid) {
                                        for ev in ui.events {
                                            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
                                            let kn = ui.event_key_name(ev);
                                            if kn == "Left" || kn == "ArrowLeft" {
                                                let _ = s.set_lever_value(tid, li, lv.value - 5.0);
                                                s.keyboard_point = li;
                                                focused_slider_handled = true;
                                            } else if kn == "Right" || kn == "ArrowRight" {
                                                let _ = s.set_lever_value(tid, li, lv.value + 5.0);
                                                s.keyboard_point = li;
                                                focused_slider_handled = true;
                                            } else if kn == "Home" {
                                                let _ = s.set_lever_value(tid, li, 0.0);
                                                s.keyboard_point = li;
                                                focused_slider_handled = true;
                                            } else if kn == "End" {
                                                let _ = s.set_lever_value(tid, li, r.max_pct);
                                                s.keyboard_point = li;
                                                focused_slider_handled = true;
                                            }
                                        }
                                    }
                                },
                                Switch => {
                                    let sw_id = switch_eid(base, tid, li);
                                    if ui.was_clicked(sw_id) {
                                        s.keyboard_point = li;
                                        let next_v: f64 = if lv.value >= 0.5 { 0.0 } else { 1.0 };
                                        let _ = s.set_lever_value(tid, li, next_v);
                                    }
                                },
                            }
                        }

                        // Apply plan ("Turn into rules")
                        if ui.was_clicked(turn_key(base, "apply-plan", tid)) {
                            // Re-read current levers after any lever adjustments in this frame
                            var cur_levers = pl.levers;
                            match s.turns[ti] {
                                Assistant a_now => {
                                    match a_now.chart {
                                        Plan pl_now => { cur_levers = pl_now.levers; },
                                        _ => {},
                                    }
                                },
                                User _ => {},
                            }
                            let proj = compute_plan_projection(pl.now_dollars, pl.months.len, pl.monthly_growth, cur_levers);
                            let quote = build_plan_summary_quote(cur_levers, proj.monthly_save);
                            s.emit_event(AiChatSpendEvent.ApplyPlan { monthly_savings: proj.monthly_save });
                            s.show_toast(kui::tr(ui, "Staged 3 routing rules in model-routing.toml", "已生成 3 条模型路由规则"));
                            s.open_artifact(SpendArtifactKind.RoutingRules);
                            let _ = s.ask_with_quote(
                                "Turn this plan into routing rules",
                                false,
                                SpendChartFocus {},
                                true,
                                quote,
                                reduced,
                            );
                        }
                    },
                    None => {},
                }

                // --- Source pills ---
                for si in 0..a.sources.len {
                    if ui.was_clicked(turn_idx_key(base, "src", tid, si)) {
                        let src = a.sources[si];
                        let kind = if kui::contains_ci(src, "billing") {
                            SpendArtifactKind.BillingInvoice
                        } else if kui::contains_ci(src, "rule") {
                            SpendArtifactKind.RoutingRules
                        } else {
                            SpendArtifactKind.UsageApi
                        };
                        s.open_artifact(kind);
                        s.emit_event(AiChatSpendEvent.OpenSource { source: buf32(src) });
                    }
                }

                // --- SQL & methodology toggle & copy ---
                if ui.was_clicked(turn_key(base, "sql-btn", tid)) {
                    toggle_turn_flag(s.expanded_sql_turns, tid);
                }
                if ui.was_clicked(turn_key(base, "copy-sql", tid)) {
                    let _ = kui::clipboard_write(ui, sql_for_turn(tid));
                    s.show_toast(kui::tr(ui, "Copied SQL query", "已复制 SQL 查询"));
                }

                // --- Action icon buttons ---
                if ui.was_clicked(turn_key(base, "act-copy", tid)) {
                    let _ = kui::clipboard_write(ui, a.text);
                    s.has_copied_turn = true;
                    s.copied_turn_id = tid;
                    s.copied_at = kui_ui::now_secs();
                    s.show_toast(kui::tr(ui, "Copied summary to clipboard", "已复制成本分析"));
                    s.emit_event(AiChatSpendEvent.CopyAnswer { turn_id: tid });
                }
                if ui.was_clicked(turn_key(base, "act-dl", tid)) {
                    s.open_artifact(SpendArtifactKind.UsageApi);
                    s.show_toast(kui::tr(ui, "Opened November usage ledger", "已打开 11 月用量账本"));
                    s.emit_event(AiChatSpendEvent.ExportLedger { turn_id: tid });
                }
                if ui.was_clicked(turn_key(base, "act-like", tid)) {
                    let new_liked = !a.liked;
                    var a_cur = s.turns[ti];
                    match a_cur {
                        Assistant aa => {
                            a_cur = SpendTurn.Assistant {
                                id: aa.id,
                                text: aa.text,
                                kpis: aa.kpis,
                                chart: aa.chart,
                                has_caption: aa.has_caption,
                                caption: aa.caption,
                                sources: aa.sources,
                                next: aa.next,
                                liked: new_liked,
                                streaming: aa.streaming,
                            };
                        },
                        User _ => {},
                    }
                    s.turns[ti] = a_cur;
                    s.emit_event(AiChatSpendEvent.Feedback { turn_id: tid, liked: new_liked });
                }
                if ui.was_clicked(turn_key(base, "act-regen", tid)) {
                    if !reduced {
                        let regen_target = a.text;
                        var a_cur = s.turns[ti];
                        match a_cur {
                            Assistant aa => {
                                a_cur = SpendTurn.Assistant {
                                    id: aa.id,
                                    text: [],
                                    kpis: aa.kpis,
                                    chart: aa.chart,
                                    has_caption: aa.has_caption,
                                    caption: aa.caption,
                                    sources: aa.sources,
                                    next: aa.next,
                                    liked: aa.liked,
                                    streaming: true,
                                };
                            },
                            User _ => {},
                        }
                        s.turns[ti] = a_cur;
                        s.streaming_active = true;
                        s.stream_turn_id = tid;
                        s.stream_full_text = regen_target;
                        s.stream_started = kui_ui::now_secs();
                    }
                    s.emit_event(AiChatSpendEvent.Regenerate { turn_id: tid });
                }

                // --- Follow-up chips ---
                for ni in 0..a.next.len {
                    if ui.was_clicked(turn_idx_key(base, "next", tid, ni)) {
                        let prompt = a.next[ni];
                        let _ = s.ask(prompt, reduced);
                        break;
                    }
                }
            },
        }
    }

    if !ui.mouse_down_left {
        if s.dragging_slider {
            s.dragging_slider = false;
            s.dragging_slider_idx = -1;
        }
        if s.dragging_pick {
            s.dragging_pick = false;
            if s.active_pick.active && !s.active_pick.ask_open {
                s.active_pick.ask_open = true;
                let foc, ok = s.current_focus_for_pick(s.active_pick);
                if ok { s.emit_event(AiChatSpendEvent.SelectChartPart { focus: foc }); }
                s.pick_editor.set_text("");
                ui.set_focus(s.pick_editor.id, false);
            }
        }
    }

    // 5. Composer toolbar, menus, attachments, voice dictation, send
    if ui.was_clicked(key(base, "spc-plus-btn")) {
        s.open_menu = if s.open_menu == ComposerMenu.Add { ComposerMenu.None } else { ComposerMenu.Add };
    }
    if ui.was_clicked(key(base, "spc-approval-btn")) {
        s.open_menu = if s.open_menu == ComposerMenu.Approval { ComposerMenu.None } else { ComposerMenu.Approval };
    }
    if ui.was_clicked(key(base, "spc-model-btn")) {
        s.open_menu = if s.open_menu == ComposerMenu.Model { ComposerMenu.None } else { ComposerMenu.Model };
    }
    if ui.was_clicked(key(base, "spc-mic-btn")) {
        s.recording = true;
        s.recording_started = kui_ui::now_secs();
        s.open_menu = ComposerMenu.None;
    }
    if ui.was_clicked(key(base, "spc-rec-cancel")) {
        s.recording = false;
        s.recording_started = -1.0;
    }
    if ui.was_clicked(key(base, "spc-rec-done")) {
        s.recording = false;
        s.recording_started = -1.0;
        s.composer_editor.set_text("Where can we save on Opus runs?");
    }
    if ui.was_clicked(key(base, "spc-send-btn")) {
        let draft = buf256(s.composer_editor.value);
        if s.ask(draft, reduced) {
            s.composer_editor.set_text("");
            s.open_menu = ComposerMenu.None;
        }
    }

    let add_apps: const u8[:][4] = ["Claude", "OpenAI", "Google Drive", "Slack"];
    for ai in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "spc-add"), ai)) {
            let app = add_apps[ai];
            var exists = false;
            for cur in s.attachments { if cur == app { exists = true; break; } }
            if !exists && s.attachments.len < 6 {
                s.attachments.push(buf24(app));
            }
            s.open_menu = ComposerMenu.None;
        }
    }
    var rm_idx: i64 = -1;
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "spc-att-rm"), ai)) {
            rm_idx = ai;
            break;
        }
    }
    if rm_idx >= 0 {
        for i in rm_idx..(s.attachments.len - 1) { s.attachments[i] = s.attachments[i + 1]; }
        s.attachments.resize(s.attachments.len - 1);
    }

    let pol_modes: SpendApprovalMode[3] = [
        SpendApprovalMode.RequestApproval,
        SpendApprovalMode.AutoReads,
        SpendApprovalMode.FullAutonomy,
    ];
    for pi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "spc-pol"), pi)) {
            s.approval_mode = pol_modes[pi];
            s.open_menu = ComposerMenu.None;
        }
    }
    for mi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "spc-mdl"), mi)) {
            s.selected_model = mi;
            s.open_menu = ComposerMenu.None;
        }
    }

    // 6. Work panel tabs & copy button
    let art_kinds: SpendArtifactKind[3] = [
        SpendArtifactKind.UsageApi,
        SpendArtifactKind.BillingInvoice,
        SpendArtifactKind.RoutingRules,
    ];
    for ki in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "sp-art-tab"), ki)) {
            s.has_artifact = true;
            s.artifact_kind = art_kinds[ki];
        }
    }
    if ui.was_clicked(key(base, "sp-art-copy")) {
        let _ = kui::clipboard_write(ui, "provider,spend_usd\nAnthropic,37300\nOpenAI,7000\nGoogle,3900");
        s.show_toast(kui::tr(ui, "Copied ledger to clipboard", "已复制账本到剪贴板"));
    }

    // 7. Screen-level keyboard shortcuts (exact parity with ai_chat_spend.rs:864-1040)
    if shell_blocking { return; }
    let any_editor_focused = ui.is_focused(comp_id) || ui.is_focused(pick_id);

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        if k == "Escape" {
            if s.active_pick.active || s.dragging_pick || s.open_menu != ComposerMenu.None || s.recording {
                s.active_pick.active = false;
                s.dragging_pick = false;
                s.open_menu = ComposerMenu.None;
                s.recording = false;
                s.recording_started = -1.0;
            }
            return;
        }
        if any_editor_focused || focused_slider_handled { continue; }

        if k == "/" && !ev.ctrl && !ev.meta && !ev.alt {
            ui.set_focus(comp_id, true);
            return;
        }

        // Find latest assistant turn with a chart
        var last_idx: i64 = -1;
        var ti = s.turns.len - 1;
        while ti >= 0 {
            match s.turns[ti] {
                Assistant a => {
                    match a.chart {
                        None => {},
                        _ => { last_idx = ti; break; },
                    }
                },
                User _ => {},
            }
            ti -= 1;
        }
        if last_idx < 0 { continue; }

        let last_turn = s.turns[last_idx];
        match last_turn {
            User _ => {},
            Assistant a => {
                let last_id = a.id;
                match a.chart {
                    Plan pl => {
                        if pl.levers.len == 0 { continue; }
                        let idx = min(pl.levers.len - 1, max(0, s.keyboard_point));
                        let lv = pl.levers[idx];
                        if k == "Up" || k == "ArrowUp" || k == "k" || k == "K" {
                            s.keyboard_point = max(0, idx - 1);
                        } else if k == "Down" || k == "ArrowDown" || k == "j" || k == "J" {
                            s.keyboard_point = min(pl.levers.len - 1, idx + 1);
                        } else if k == "Left" || k == "ArrowLeft" {
                            match lv.kind {
                                Range _ => { let _ = s.set_lever_value(last_id, idx, lv.value - 5.0); },
                                Switch => {},
                            }
                        } else if k == "Right" || k == "ArrowRight" {
                            match lv.kind {
                                Range _ => { let _ = s.set_lever_value(last_id, idx, lv.value + 5.0); },
                                Switch => {},
                            }
                        } else if k == "Home" {
                            match lv.kind {
                                Range _ => { let _ = s.set_lever_value(last_id, idx, 0.0); },
                                Switch => {},
                            }
                        } else if k == "End" {
                            match lv.kind {
                                Range r => { let _ = s.set_lever_value(last_id, idx, r.max_pct); },
                                Switch => {},
                            }
                        } else if k == " " || k == "Space" {
                            match lv.kind {
                                Switch => {
                                    let nxt: f64 = if lv.value >= 0.5 { 0.0 } else { 1.0 };
                                    let _ = s.set_lever_value(last_id, idx, nxt);
                                },
                                Range _ => {},
                            }
                        }
                    },
                    Split sp => {
                        let using_alt = sp.alt_groups.len > 0 && has_turn_flag(s.alt_split_turns, last_id);
                        let count = if using_alt { sp.alt_groups.len } else { sp.groups.len };
                        if count == 0 { continue; }
                        if k == "Left" || k == "ArrowLeft" || k == "h" || k == "H" {
                            s.keyboard_point = max(0, min(count - 1, s.keyboard_point) - 1);
                            s.has_hovered_point = true;
                            s.hovered_turn_id = last_id;
                            s.hovered_idx = s.keyboard_point;
                        } else if k == "Right" || k == "ArrowRight" || k == "l" || k == "L" {
                            s.keyboard_point = min(count - 1, s.keyboard_point + 1);
                            s.has_hovered_point = true;
                            s.hovered_turn_id = last_id;
                            s.hovered_idx = s.keyboard_point;
                        } else if k == "Return" || k == "Enter" || k == " " || k == "Space" {
                            let pt = min(count - 1, max(0, s.keyboard_point));
                            let pk = ActivePick {
                                active: true,
                                turn_id: last_id,
                                anchor: pt,
                                from_idx: pt,
                                to_idx: pt,
                                is_bar: true,
                                ask_open: true,
                            };
                            s.active_pick = pk;
                            let foc, ok = s.current_focus_for_pick(pk);
                            if ok { s.emit_event(AiChatSpendEvent.SelectChartPart { focus: foc }); }
                            s.pick_editor.set_text("");
                            ui.set_focus(s.pick_editor.id, true);
                        }
                    },
                    Trend tr_ch => {
                        let count = tr_ch.labels.len;
                        if count == 0 { continue; }
                        if k == "Left" || k == "ArrowLeft" || k == "h" || k == "H" {
                            s.keyboard_point = max(0, min(count - 1, s.keyboard_point) - 1);
                            s.has_hovered_point = true;
                            s.hovered_turn_id = last_id;
                            s.hovered_idx = s.keyboard_point;
                            if s.active_pick.active && s.active_pick.turn_id == last_id && !s.active_pick.ask_open {
                                s.active_pick.from_idx = min(s.active_pick.anchor, s.keyboard_point);
                                s.active_pick.to_idx = max(s.active_pick.anchor, s.keyboard_point);
                            }
                        } else if k == "Right" || k == "ArrowRight" || k == "l" || k == "L" {
                            s.keyboard_point = min(count - 1, s.keyboard_point + 1);
                            s.has_hovered_point = true;
                            s.hovered_turn_id = last_id;
                            s.hovered_idx = s.keyboard_point;
                            if s.active_pick.active && s.active_pick.turn_id == last_id && !s.active_pick.ask_open {
                                s.active_pick.from_idx = min(s.active_pick.anchor, s.keyboard_point);
                                s.active_pick.to_idx = max(s.active_pick.anchor, s.keyboard_point);
                            }
                        } else if k == "Return" || k == "Enter" {
                            let pt = min(count - 1, max(0, s.keyboard_point));
                            if s.active_pick.active && s.active_pick.turn_id == last_id && !s.active_pick.ask_open {
                                s.active_pick.ask_open = true;
                                let foc, ok = s.current_focus_for_pick(s.active_pick);
                                if ok { s.emit_event(AiChatSpendEvent.SelectChartPart { focus: foc }); }
                                s.pick_editor.set_text("");
                                ui.set_focus(s.pick_editor.id, true);
                            } else {
                                s.active_pick = ActivePick {
                                    active: true,
                                    turn_id: last_id,
                                    anchor: pt,
                                    from_idx: pt,
                                    to_idx: pt,
                                    is_bar: false,
                                    ask_open: false,
                                };
                            }
                        }
                    },
                    None => {},
                }
            },
        }
    }
}

// --- Visual Drawing Primitives (Vertical Gradient Area, Pixel-Length Dashing, Ringed Dot, Pixel Mark) ---

fn rounded_t(e: kui_ui::El, r: f32) -> kui_ui::El {
    e.rounded_tl(r).rounded_tr(r)
}

fn border_l_2(e: kui_ui::El) -> kui_ui::El {
    e.ui.nodes[e.idx].style.border_widths.left = 2.0;
    e
}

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

fn paint_vertical_grad_area(
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    count: i64,
    bh: f32,
    color: kgpui::Hsla,
    top_alpha: f32,
) {
    if count < 2 { return; }
    var min_y: f32 = bh;
    for i in 0..count {
        if ys[i] < min_y { min_y = ys[i]; }
    }
    let span_y = max(1.0, bh - min_y);
    let rgba = kui_ui::to_rgba(color);
    let sv = dl.begin_tris();
    for i in 0..(count - 1) {
        let x0 = xs[i];
        let y0 = ys[i];
        let x1 = xs[i + 1];
        let y1 = ys[i + 1];
        let a0 = top_alpha * kui_ui::clamp01((bh - y0) / span_y);
        let a1 = top_alpha * kui_ui::clamp01((bh - y1) / span_y);
        emit_grad_tri(dl, x0, y0, a0, x1, y1, a1, x1, bh, 0.0, rgba.r, rgba.g, rgba.b);
        emit_grad_tri(dl, x0, y0, a0, x1, bh, 0.0, x0, bh, 0.0, rgba.r, rgba.g, rgba.b);
    }
    dl.end_tris(sv);
}

fn paint_dashed_segment(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    color: kgpui::Hsla,
    stroke_w: f32,
    dash: f32,
    gap: f32,
) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let dist = sqrt(dx * dx + dy * dy);
    if dist <= 0.5 { return; }
    let step = dash + gap;
    var d: f32 = 0.0;
    while d < dist {
        let t0 = d / dist;
        let t1 = min(1.0, (d + dash) / dist);
        pb.reset();
        pb.move_to(kui_ui::point(x0 + dx * t0, y0 + dy * t0));
        pb.line_to(kui_ui::point(x0 + dx * t1, y0 + dy * t1));
        pb.stroke_into(dl, stroke_w, color, false);
        d += step;
    }
}

fn paint_ringed_dot(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32, cy: f32,
    inner_r: f32, ring_w: f32,
    fill_c: kgpui::Hsla, ring_c: kgpui::Hsla,
) {
    pb.reset();
    pb.add_circle(cx, cy, inner_r + ring_w, 16);
    pb.fill_into(dl, ring_c);
    pb.reset();
    pb.add_circle(cx, cy, inner_r, 16);
    pb.fill_into(dl, fill_c);
}

fn planner_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla, busy: bool, elapsed_ms: f32, reduced: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("SpendPlanner");
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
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

fn spend_logo_el(ui: kui_ui::Ui&, logo: const u8[:], size_px: f32, p: kui::ProPalette) -> kui_ui::El, bool {
    if logo == "claude" {
        return kui::brand_mark_el(ui, kui::BrandMark.Claude, size_px, p.ink), true;
    }
    if logo == "openai" {
        return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, size_px, p.ink), true;
    }
    if logo == "gemini" {
        return kui::brand_mark_el(ui, kui::BrandMark.Gemini, size_px, p.blue), true;
    }
    return kui_ui::div(ui), false;
}

fn action_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    svg_markup: const u8[:],
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let act_t = kui_ui::clamp01(kui::pro_spring_f32(ui, kui_ui::eid_child(eid, "act-t"), if active { 1.0 } else { 0.0 }, 0.18));
    let fg = kui::pro_mix_color(p.muted, p.blue, act_t);
    let bg = kui::pro_mix_color(kgpui::transparent_black(), p.accent_soft, act_t);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(28.0)
        .rounded(7.0)
        .bg(bg)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, svg_markup, 14.0, 24.0, fg))
}

fn render_kpi_card(
    ui: kui_ui::Ui&,
    kpi: const SpendKpi&,
    edge: kgpui::Hsla,
    good_c: kgpui::Hsla,
    bad_c: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(edge)
        .flex_col()
        .gap(2.0)
        .min_w_0()
        .child(kui_ui::text_el(ui, kpi.label).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
        .child(kui_ui::text_el(ui, kpi.value).text_size(20.0).line_height(28.0).font_medium().text_color(p.ink).truncate());
    if kpi.has_change {
        card = card.child(
            kui_ui::text_el(ui, kpi.change)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(if kpi.good { good_c } else { bad_c })
                .truncate()
        );
    }
    card
}

fn render_pick_ask_box(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    focus: const SpendChartFocus&,
    spc_blue: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var pill_txt: u8[..120] = [];
    format(pill_txt, focus.label, " · ", focus.detail);
    let ask_btn = kui_ui::div(ui)
        .id_u64(key(base, "pick-ask-submit"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Ask", "提问"))
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Ask", "提问")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());
    let close_btn = kui_ui::div(ui)
        .id_u64(key(base, "pick-ask-close"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Close", "关闭"))
        .tab_index(0)
        .size(24.0)
        .flex_none()
        .rounded(7.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted));

    kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(8.0)
        .rounded(11.0)
        .bg(if p.dark { kui_ui::rgb(0x232327) } else { p.subtle })
        .border_1()
        .border_color(spc_edge)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .px_pad(8.0)
                .py_pad(2.0)
                .rounded(6.0)
                .bg(spc_blue.opacity(0.12))
                .child(kui_ui::text_el(ui, pill_txt).text_size(12.0).font_medium().text_color(spc_blue).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(160.0)
                .h(22.0)
                .flex_row()
                .items_center()
                .child(kui::input_line(
                    ui,
                    s.pick_editor,
                    kui::tr(ui, "Ask about this selection…", "针对所选部分提问…"),
                    13.0,
                    22.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                ))
        )
        .child(ask_btn)
        .child(close_btn)
}

// --- Split Stacked Column Card (Providers / Teams + Floating Tooltip + Inline Pick Ask) ---

fn render_split_card(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    turn_id: const u8[:],
    title: const u8[:],
    has_prev_total: bool,
    previous_total: f64,
    has_since_label: bool,
    since_label: const u8[:],
    groups: const SpendSplitGroup[:],
    has_alt_tabs: bool,
    alt_tab0: const u8[:],
    alt_tab1: const u8[:],
    alt_groups: const SpendSplitGroup[:],
    narrow: bool,
    spc_blue: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let has_alt = alt_groups.len > 0 && has_alt_tabs;
    let using_alt = has_alt && has_turn_flag(s.alt_split_turns, turn_id);
    let active_groups = if using_alt { alt_groups } else { groups };

    var grand_total: f64 = 0.0;
    var max_col: f64 = 1.0;
    for grp in active_groups {
        let gt = group_total(grp);
        grand_total += gt;
        if gt > max_col { max_col = gt; }
    }
    let y_max: f64 = if max_col <= 40000.0 {
        40000.0
    } else {
        max(20000.0, ceil(max_col / 10000.0) * 10000.0)
    };

    let bar_pick_active = s.active_pick.active && s.active_pick.turn_id == turn_id && s.active_pick.is_bar;
    let bar_pick_idx: i64 = if bar_pick_active { s.active_pick.from_idx } else { -1 };
    let hovered_bar: i64 = if s.has_hovered_point && s.hovered_turn_id == turn_id && s.hovered_idx >= 0 && s.hovered_idx < active_groups.len {
        s.hovered_idx
    } else {
        -1
    };

    // Presence-animated inline pick ask box
    let is_ask_open = bar_pick_active && s.active_pick.ask_open;
    let cur_foc, has_cur_foc = s.current_focus_for_pick(s.active_pick);
    let has_ask_foc = (is_ask_open && has_cur_foc) || (s.has_last_pick_focus && s.last_pick_turn_id == turn_id && s.last_pick_is_bar);
    let ask_foc = if is_ask_open && has_cur_foc { cur_foc } else { s.last_pick_focus };
    let ask_amt = kui::pro_phase(ui, turn_key(base, "sp-bar-ask-pres", turn_id), is_ask_open, 0.18, 0.13);

    // Presence-animated floating tooltip when hovering a column
    let tip_open = !bar_pick_active && hovered_bar >= 0;
    let tip_amt = kui::pro_phase(ui, turn_key(base, "sp-tip-pres", turn_id), tip_open, 0.16, 0.12);
    let tip_idx: i64 = if hovered_bar >= 0 {
        hovered_bar
    } else if s.has_last_hovered && s.last_hovered_turn_id == turn_id && s.last_hovered_idx >= 0 && s.last_hovered_idx < active_groups.len {
        s.last_hovered_idx
    } else {
        0
    };

    var has_hover_tip = false;
    var hover_tip_el = kui_ui::div(ui);
    if active_groups.len > 0 && (tip_open || tip_amt > 0.003) {
        has_hover_tip = true;
        let grp = active_groups[tip_idx];
        let tot = group_total(grp);
        let base_c = resolve_tone(grp.tone, p);
        let on_right = tip_idx == 0;
        let e = kui::pro_ease(tip_amt);

        var head_row = kui_ui::div(ui)
            .mb(2.0).flex_row().items_center().gap(6.0);
        if grp.has_logo {
            let lg_el, ok = spend_logo_el(ui, grp.logo, 13.0, p);
            if ok { head_row = head_row.child(lg_el); }
        }
        head_row = head_row.child(kui_ui::text_el(ui, grp.name).text_size(12.5).font_medium().text_color(p.ink));

        var tip_card = kui_ui::div(ui)
            .id_u64(turn_key(base, "sp-tip-card", turn_id))
            .min_w(214.0)
            .px_pad(12.0)
            .py_pad(10.0)
            .rounded(10.0)
            .bg(if p.dark { kui_ui::rgb(0x232326) } else { p.card })
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(5.0)
            .child(head_row);

        for si in 0..grp.parts.len {
            let part = grp.parts[si];
            let ratio: f32 = if tot > 0.0 { min(1.0, max(0.04, (part.value / tot) as f32)) } else { 0.04 };
            let pct: i64 = if tot > 0.0 { floor(part.value / tot * 100.0 + 0.5) as i64 } else { 0 };
            let shade: f32 = if si == 0 { 1.0 } else if si == 1 { 0.58 } else { 0.34 };
            let fill_c = base_c.opacity(shade);
            let pct_s: u8[>..] = str(pct, "%");
            let val_s = format_spend_short(part.value);

            tip_card = tip_card.child(
                kui_ui::div(ui)
                    .w_full().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(fill_c))
                    .child(kui_ui::text_el(ui, part.name).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
                    .child(
                        kui_ui::div(ui).w(34.0).flex_none().child(kui::pro_spring_bar_keyed(
                            ui,
                            turn_idx_key(base, "sp-tip-bar", turn_id, si),
                            ratio,
                            fill_c,
                            p.chip,
                            3.5,
                            2.0,
                        ))
                    )
                    .child(kui_ui::text_el(ui, pct_s).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, val_s).min_w(44.0).flex_none().text_right().text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap())
            );
        }

        let tot_s = format_dollars_comma(tot);
        tip_card = tip_card.child(
            kui_ui::div(ui)
                .w_full().mt(4.0).pt(5.0).border_t_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "合计")).text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, tot_s).text_size(12.0).font_medium().text_color(p.strong))
        );

        var tip_pos = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(12)
            .top(28.0 + 4.0 * (1.0 - e))
            .opacity(e)
            .child(tip_card);
        if on_right { tip_pos = tip_pos.right(16.0); } else { tip_pos = tip_pos.left(16.0); }
        hover_tip_el = tip_pos;
    }

    let grid_line_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };

    var bars_row = kui_ui::div(ui).relative().size_full().px_pad(8.0).flex_row().items_end().gap(12.0);
    var labels_row = kui_ui::div(ui).w_full().mt(10.0).px_pad(8.0).flex_row().gap(12.0);
    var share_row = kui_ui::div(ui).w_full().mt(14.0).pt(12.0).border_t_1().border_color(p.line).flex_row().flex_wrap().gap(12.0);

    for gi in 0..active_groups.len {
        let grp = active_groups[gi];
        let tot = group_total(grp);
        let target_bar_h: f32 = min(194.0, max(5.0, ((tot / y_max) * 200.0) as f32));
        let bar_h = min(196.0, max(4.0, kui::pro_spring_f32(ui, turn_idx_key(base, "pbar-h", turn_id, gi), target_bar_h, 0.28)));

        let base_c = resolve_tone(grp.tone, p);
        let picked = bar_pick_idx == gi;
        let dimmed = hovered_bar >= 0 && hovered_bar != gi && !picked;
        let anim_op = min(1.0, max(0.2, kui::pro_spring_f32(ui, turn_idx_key(base, "pbar-op", turn_id, gi), if dimmed { 0.35 } else { 1.0 }, 0.18)));
        let anim_lift = min(1.2, max(0.0, kui::pro_spring_f32(ui, turn_idx_key(base, "pbar-lift", turn_id, gi), if picked || hovered_bar == gi { 1.0 } else { 0.0 }, 0.18)));

        var stack = rounded_t(
            kui_ui::div(ui)
                .w(if narrow { 44.0 } else { 64.0 })
                .h(bar_h)
                .overflow_hidden()
                .flex_col()
                .gap(2.0),
            5.0,
        );
        // Reverse order: smallest part on top, primary part at bottom (exact match rs:2150)
        var si = grp.parts.len - 1;
        while si >= 0 {
            let seg = grp.parts[si];
            let target_sh: f32 = if tot > 0.0 { max(3.0, ((seg.value / tot) * bar_h) as f32) } else { 3.0 };
            let sh = max(2.0, kui::pro_spring_f32(ui, kui_ui::eid_index(turn_idx_key(base, "pbar-seg", turn_id, gi), si), target_sh, 0.28));
            let shade: f32 = if si == 0 { 1.0 } else if si == 1 { 0.52 } else { 0.30 };
            stack = stack.child(kui_ui::div(ui).w_full().h(sh).bg(base_c.opacity(shade)));
            si -= 1;
        }

        let top_lbl = format_bar_top(tot);
        var bar_col = kui_ui::div(ui)
            .id_u64(turn_idx_key(base, "pbar", turn_id, gi))
            .role(kgpui::Role.Button)
            .aria_label(grp.name)
            .tab_index(0)
            .relative()
            .top(-2.0 * anim_lift)
            .flex_1()
            .h_full()
            .rounded(8.0)
            .opacity(anim_op)
            .flex_col()
            .items_center()
            .justify_end()
            .gap(6.0)
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, top_lbl)
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(if picked || hovered_bar == gi { p.strong } else { p.muted })
            )
            .child(stack);
        if picked { bar_col = bar_col.border_1().border_color(spc_blue); }
        bars_row = bars_row.child(bar_col);

        // X-axis label row
        let active_lbl = hovered_bar == gi || picked;
        let dim_lbl = hovered_bar >= 0 && hovered_bar != gi && !active_lbl;
        var lbl_item = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .justify_center()
            .gap(5.0);
        if dim_lbl { lbl_item = lbl_item.opacity(0.5); }
        var showed_logo = false;
        if grp.has_logo {
            let lg_el, ok = spend_logo_el(ui, grp.logo, 13.0, p);
            if ok {
                lbl_item = lbl_item.child(lg_el);
                showed_logo = true;
            }
        }
        // Hide text next to logos on narrow viewports (exact parity rs:2356-2358)
        if !narrow || !showed_logo {
            var n_el = kui_ui::text_el(ui, grp.name)
                .truncate()
                .text_size(12.0)
                .text_color(if active_lbl { p.strong } else { p.text });
            if active_lbl { n_el = n_el.font_medium(); }
            lbl_item = lbl_item.child(n_el);
        }
        labels_row = labels_row.child(lbl_item);

        // Share footer row
        let ratio: f32 = if grand_total > 0.0 { min(1.0, max(0.04, (tot / grand_total) as f32)) } else { 0.04 };
        let pct: i64 = if grand_total > 0.0 { floor(tot / grand_total * 100.0 + 0.5) as i64 } else { 0 };
        let pct_txt: u8[>..] = str(pct, "%");
        share_row = share_row.child(
            kui_ui::div(ui)
                .min_w(140.0)
                .flex_1()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(base_c))
                .child(kui_ui::text_el(ui, grp.name).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
                .child(
                    kui_ui::div(ui).w(48.0).flex_none().child(kui::pro_spring_bar_keyed(
                        ui,
                        turn_idx_key(base, "sp-share-bar", turn_id, gi),
                        ratio,
                        base_c,
                        p.chip,
                        4.0,
                        2.0,
                    ))
                )
                .child(kui_ui::text_el(ui, pct_txt).w(32.0).flex_none().text_right().text_size(12.0).font_medium().text_color(p.ink))
        );
    }

    var plot_area = kui_ui::div(ui)
        .relative()
        .h(200.0)
        .w_full()
        .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).h(1.0).bg(grid_line_c))
        .child(kui_ui::div(ui).absolute().top(100.0).left(0.0).right(0.0).h(1.0).bg(grid_line_c))
        .child(kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(1.0).bg(grid_line_c))
        .child(bars_row);
    if has_hover_tip { plot_area = plot_area.child(hover_tip_el); }

    let split_body = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .h(200.0)
                        .w(36.0)
                        .flex_none()
                        .flex_col()
                        .justify_between()
                        .items_end()
                        .child(kui_ui::text_el(ui, format_k_axis(y_max)).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, format_k_axis(y_max * 0.5)).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$0").text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(plot_area)
                        .child(labels_row)
                )
        )
        .child(share_row);

    // Header row with title, grand total, change pill, and Providers/Teams segmented pill
    var hdr_left = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, title).text_size(13.0).text_color(p.text))
        .child(kui_ui::text_el(ui, format_dollars_comma(grand_total)).text_size(13.0).font_medium().text_color(p.strong));

    if has_prev_total && previous_total > 0.0 {
        let pct_i = floor((grand_total - previous_total) / previous_total * 100.0 + 0.5) as i64;
        var pill_lbl: u8[..48] = [];
        if pct_i >= 0 { pill_lbl.push('+'); }
        if has_since_label && since_label.len > 0 {
            format(pill_lbl, pct_i, "% since ", since_label);
        } else {
            format(pill_lbl, pct_i, "%");
        }
        let up_bg = if p.dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.58, 0.14) } else { kgpui::hsla(143.0 / 360.0, 0.69, 0.39, 0.10) };
        let up_fg = if p.dark { kui_ui::rgb(0x5FD08F) } else { kui_ui::rgb(0x1A7F45) };
        hdr_left = hdr_left.child(
            kui_ui::div(ui)
                .h(22.0)
                .px_pad(6.0)
                .rounded(6.0)
                .bg(up_bg)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, pill_lbl).text_size(12.5).text_color(up_fg).whitespace_nowrap())
        );
    }

    var hdr = kui_ui::div(ui)
        .w_full()
        .mb(28.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(hdr_left);

    if has_alt {
        let pill_surf = turn_key(base, "sp-tab-pill", turn_id);
        let t0_id = turn_idx_key(base, "sp-tab", turn_id, 0);
        let t1_id = turn_idx_key(base, "sp-tab", turn_id, 1);
        let sel_id = if using_alt { t1_id } else { t0_id };
        let pill_ready = ui.bounds_of(pill_surf).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

        let tab_strip = kui_ui::div(ui)
            .id_u64(pill_surf)
            .relative()
            .p(2.0)
            .rounded(8.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .gap(2.0)
            .child(kui::pro_pill_indicator(ui, pill_surf, sel_id, 6.0, p.card, p.line, !p.dark))
            .child(
                kui_ui::div(ui)
                    .id_u64(t0_id)
                    .role(kgpui::Role.Tab)
                    .aria_label(alt_tab0)
                    .tab_index(0)
                    .selected(!using_alt)
                    .relative()
                    .h(24.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(if !using_alt && !pill_ready { p.card } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, alt_tab0)
                            .text_size(12.5)
                            .font_weight(if !using_alt { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if !using_alt { p.strong } else { p.text })
                            .whitespace_nowrap()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(t1_id)
                    .role(kgpui::Role.Tab)
                    .aria_label(alt_tab1)
                    .tab_index(0)
                    .selected(using_alt)
                    .relative()
                    .h(24.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(if using_alt && !pill_ready { p.card } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, alt_tab1)
                            .text_size(12.5)
                            .font_weight(if using_alt { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if using_alt { p.strong } else { p.text })
                            .whitespace_nowrap()
                    )
            );
        hdr = hdr.child(tab_strip);
    }

    var card = kui_ui::div(ui)
        .w_full()
        .px_pad(if narrow { 14.0 } else { 20.0 })
        .pt(18.0)
        .pb(14.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(spc_edge)
        .flex_col()
        .child(hdr);

    if has_ask_foc && (is_ask_open || ask_amt > 0.003) {
        let e = kui::pro_ease(ask_amt);
        let box_el = render_pick_ask_box(s, ui, base, ask_foc, spc_blue, spc_edge, p);
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .mb(10.0 * e)
                .max_h(64.0 * e)
                .overflow_hidden()
                .opacity(e)
                .relative()
                .top(-4.0 * (1.0 - e))
                .child(box_el)
        );
    }

    let tab_vtx_key: i64 = if using_alt { 1 } else { 0 };
    card = card.child(kui::pro_view_transition(ui, turn_key(base, "sp-split-vtx", turn_id), tab_vtx_key, split_body));

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(card)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Click a bar to ask about it", "点击任一柱条即可追问")).pl(2.0).text_size(12.0).text_color(p.faint))
}

// --- Weekly Trend Curve Card (Vertical Gradient Area, Pixel-Length Dashing, Brush-to-Ask) ---

fn render_trend_card(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    turn_id: const u8[:],
    has_caption: bool,
    caption: const u8[:],
    labels: const u8[..12][:],
    current: const f64[:],
    previous: const f64[:],
    has_mark: bool,
    mark: i64,
    col_w: f32,
    narrow: bool,
    spc_blue: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let can_zoom = current.len > 4;
    let recent_only = can_zoom && has_turn_flag(s.trend_recent_turns, turn_id);
    let offset: i64 = if recent_only { current.len - 4 } else { 0 };
    let n = current.len - offset;
    let disp_mark: i64 = if has_mark && mark >= offset && (mark - offset) < n { mark - offset } else { -1 };

    let pick_active = s.active_pick.active && s.active_pick.turn_id == turn_id && !s.active_pick.is_bar;
    let active_idx: i64 = if pick_active {
        -1
    } else if s.has_hovered_point && s.hovered_turn_id == turn_id && s.hovered_idx >= offset && (s.hovered_idx - offset) < n {
        s.hovered_idx - offset
    } else {
        disp_mark
    };

    let prev_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.28) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let guide_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.13) };

    let min_v: f32 = 4.0;
    let span: f32 = 12.0; // 4..16
    let denom: f32 = max(1.0, (n - 1) as f32);

    var cur_norm: f32[..12] = [];
    for i in 0..n {
        let target_ny = kui_ui::clamp01(((current[offset + i] as f32) - min_v) / span);
        cur_norm.push(kui_ui::clamp01(kui::pro_spring_f32(ui, turn_idx_key(base, "sp-tr-cy", turn_id, i), target_ny, 0.28)));
    }
    var prev_norm: f32[..12] = [];
    for i in 0..n {
        if offset + i < previous.len {
            let target_ny = kui_ui::clamp01(((previous[offset + i] as f32) - min_v) / span);
            prev_norm.push(kui_ui::clamp01(kui::pro_spring_f32(ui, turn_idx_key(base, "sp-tr-py", turn_id, i), target_ny, 0.28)));
        }
    }

    let marker_ai: i64 = if active_idx >= 0 { active_idx } else { max(0, n - 1) };
    let marker_tx = kui_ui::clamp01(kui::pro_spring_f32(ui, turn_key(base, "sp-tr-mtx", turn_id), marker_ai / denom, 0.18));
    let m_target_cy: f32 = if marker_ai >= 0 && marker_ai < cur_norm.len { cur_norm[marker_ai] } else { 0.5 };
    let marker_cy = kui_ui::clamp01(kui::pro_spring_f32(ui, turn_key(base, "sp-tr-mcy", turn_id), m_target_cy, 0.18));

    var has_band = false;
    var band_lo_f: f32 = 0.0;
    var band_hi_f: f32 = 0.0;
    var band_single = false;
    if pick_active && n > 0 {
        has_band = true;
        let lo_rel = min(n - 1, max(0, min(s.active_pick.from_idx, s.active_pick.to_idx) - offset));
        let hi_rel = min(n - 1, max(0, max(s.active_pick.from_idx, s.active_pick.to_idx) - offset));
        band_lo_f = kui_ui::clamp01(kui::pro_spring_f32(ui, turn_key(base, "sp-tr-blo", turn_id), lo_rel / denom, 0.16));
        band_hi_f = kui_ui::clamp01(kui::pro_spring_f32(ui, turn_key(base, "sp-tr-bhi", turn_id), hi_rel / denom, 0.16));
        band_single = lo_rel == hi_rel;
    }

    let elapsed_s: f32 = if s.boot_at >= 0.0 { max(0.0, (kui_ui::now_secs() - s.boot_at) as f32) } else { 1.0 };
    let reveal: f32 = if reduced { 1.0 } else { kui::pro_ease(kui_ui::clamp01(elapsed_s / 0.8)) };
    if !reduced && elapsed_s < 0.85 { ui.request_animation_frame(); }

    let plot_id = turn_key(base, "sp-tr-plot", turn_id);
    let measured_w = ui.bounds_of(plot_id).size.width;
    let est_w = max(140.0, col_w - (if narrow { 64.0 } else { 76.0 }));
    let bw: f32 = if measured_w > 8.0 { measured_w } else { est_w };
    let bh: f32 = 152.0;

    // Build Trend canvas geometry
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if bw > 8.0 && cur_norm.len >= 2 {
        // 1. 3 horizontal grid hairlines
        for gi in 0..3 {
            let gy = (gi * 0.5) * bh;
            pb.reset();
            pb.move_to(kui_ui::point(0.0, gy));
            pb.line_to(kui_ui::point(bw, gy));
            pb.stroke_into(dl, 1.0, grid_stroke, false);
        }

        // 2. Brush selection band
        if has_band {
            let x0 = if band_single { max(0.0, band_lo_f * bw - 12.0) } else { band_lo_f * bw };
            let x1 = if band_single { min(bw, band_hi_f * bw + 12.0) } else { band_hi_f * bw };
            pb.reset();
            pb.add_rect(x0, 0.0, max(2.0, x1 - x0), bh);
            pb.fill_into(dl, spc_blue.opacity(0.11));
            pb.reset();
            pb.move_to(kui_ui::point(x0, 0.0));
            pb.line_to(kui_ui::point(x0, bh));
            pb.stroke_into(dl, 1.0, spc_blue.opacity(0.55), false);
            pb.reset();
            pb.move_to(kui_ui::point(x1, 0.0));
            pb.line_to(kui_ui::point(x1, bh));
            pb.stroke_into(dl, 1.0, spc_blue.opacity(0.55), false);
        }

        // 3. Pixel-length dashed October line (1.25px, 3px dash / 3px gap)
        for i in 0..(prev_norm.len - 1) {
            let x0 = (i / denom) * bw;
            let y0 = (1.0 - prev_norm[i]) * bh;
            let x1 = ((i + 1) / denom) * bw;
            let y1 = (1.0 - prev_norm[i + 1]) * bh;
            paint_dashed_segment(dl, pb, x0, y0, x1, y1, prev_stroke, 1.25, 3.0, 3.0);
        }

        // 4. Vertical linear gradient area fill under November series (0.20 -> 0.0)
        let vis_n = min(cur_norm.len, max(2, (ceil((cur_norm.len - 1) * reveal) as i64) + 1));
        var xs: f32[..12] = [];
        var ys: f32[..12] = [];
        for i in 0..vis_n {
            xs.push((i / denom) * bw);
            ys.push((1.0 - cur_norm[i]) * bh);
        }
        paint_vertical_grad_area(dl, xs, ys, vis_n, bh, spc_blue, 0.20);

        // 5. Solid November stroke (1.65px)
        pb.reset();
        for i in 0..vis_n {
            let pt = kui_ui::point(xs[i], ys[i]);
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.65, spc_blue, true);

        // 6. Active vertical guide hairline + ringed dot
        if active_idx >= 0 && marker_ai < vis_n {
            let mx = marker_tx * bw;
            let my = (1.0 - marker_cy) * bh;
            pb.reset();
            pb.move_to(kui_ui::point(mx, 0.0));
            pb.line_to(kui_ui::point(mx, bh));
            pb.stroke_into(dl, 1.0, guide_stroke, false);
            paint_ringed_dot(dl, pb, mx, my, 4.0, 2.0, spc_blue, p.card);
        }
    }

    let plot_canvas = kui_ui::canvas_el(ui, bw, bh, dl.vertices);

    // Interactive crosshair hit strip overlay
    var hit_strip = kui_ui::div(ui).absolute().inset_0().flex_row();
    for pi in 0..n {
        hit_strip = hit_strip.child(
            kui_ui::div(ui)
                .id_u64(turn_idx_key(base, "spt", turn_id, pi))
                .flex_1()
                .h_full()
                .cursor(kgpui::CursorStyle.Crosshair)
        );
    }

    // Inline pick ask box (presence-animated)
    let is_ask_open = pick_active && s.active_pick.ask_open;
    let cur_foc, has_cur_foc = s.current_focus_for_pick(s.active_pick);
    let has_ask_foc = (is_ask_open && has_cur_foc) || (s.has_last_pick_focus && s.last_pick_turn_id == turn_id && !s.last_pick_is_bar);
    let ask_foc = if is_ask_open && has_cur_foc { cur_foc } else { s.last_pick_focus };
    let ask_amt = kui::pro_phase(ui, turn_key(base, "sp-tr-ask-pres", turn_id), is_ask_open, 0.18, 0.13);

    // Header right (readout + legend + All 8W / Last 4W pill)
    var hdr_right = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(12.0);
    if active_idx >= 0 && offset + active_idx < labels.len && offset + active_idx < current.len {
        var r_txt: u8[..64] = [];
        format(r_txt, labels[offset + active_idx], " · $");
        append_1dp(r_txt, current[offset + active_idx]);
        r_txt.push('K');
        hdr_right = hdr_right.child(kui_ui::text_el(ui, r_txt).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
    }
    hdr_right = hdr_right
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(spc_blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "November", "11 月")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(1.0).bg(prev_stroke))
                .child(kui_ui::text_el(ui, kui::tr(ui, "October", "10 月")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    if !narrow && can_zoom {
        let rng_surf = turn_key(base, "sp-rng-pill", turn_id);
        let r0_id = turn_idx_key(base, "sp-rng", turn_id, 0);
        let r1_id = turn_idx_key(base, "sp-rng", turn_id, 1);
        let sel_id = if recent_only { r1_id } else { r0_id };
        let pill_ready = ui.bounds_of(rng_surf).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

        hdr_right = hdr_right.child(
            kui_ui::div(ui)
                .id_u64(rng_surf)
                .relative()
                .h(22.0)
                .p(2.0)
                .rounded_full()
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, rng_surf, sel_id, 999.0, p.card, p.line, !p.dark))
                .child(
                    kui_ui::div(ui)
                        .id_u64(r0_id)
                        .role(kgpui::Role.Tab)
                        .tab_index(0)
                        .selected(!recent_only)
                        .relative()
                        .h(18.0)
                        .px_pad(7.0)
                        .rounded_full()
                        .bg(if !recent_only && !pill_ready { p.card } else { kgpui::transparent_black() })
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "All 8W", "近 8 周"))
                                .text_size(11.0)
                                .font_weight(if !recent_only { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if !recent_only { p.ink } else { p.muted })
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(r1_id)
                        .role(kgpui::Role.Tab)
                        .tab_index(0)
                        .selected(recent_only)
                        .relative()
                        .h(18.0)
                        .px_pad(7.0)
                        .rounded_full()
                        .bg(if recent_only && !pill_ready { p.card } else { kgpui::transparent_black() })
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Last 4W", "近 4 周"))
                                .text_size(11.0)
                                .font_weight(if recent_only { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if recent_only { p.ink } else { p.muted })
                                .whitespace_nowrap()
                        )
                )
        );
    }

    let lbl_first: const u8[:] = if n > 0 && offset < labels.len { labels[offset] } else { "" };
    let lbl_mid: const u8[:] = if n > 0 && offset + n / 2 < labels.len { labels[offset + n / 2] } else { "" };
    let lbl_last: const u8[:] = if n > 0 && offset + n - 1 < labels.len { labels[offset + n - 1] } else { "" };

    let plot_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .h(152.0)
                .flex_none()
                .flex_col()
                .justify_between()
                .items_end()
                .child(kui_ui::text_el(ui, "$16K").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "$10K").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "$4K").text_size(11.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(plot_id)
                        .relative()
                        .w_full()
                        .h(152.0)
                        .child(plot_canvas)
                        .child(hit_strip)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, lbl_first).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, lbl_mid).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, lbl_last).text_size(11.0).text_color(p.muted))
                )
        );

    var card = kui_ui::div(ui)
        .w_full()
        .px_pad(if narrow { 10.0 } else { 14.0 })
        .pt(14.0)
        .pb(10.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(spc_edge)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, if has_caption { caption } else { "" }).text_size(12.5).text_color(p.muted))
                .child(hdr_right)
        );

    if has_ask_foc && (is_ask_open || ask_amt > 0.003) {
        let e = kui::pro_ease(ask_amt);
        let box_el = render_pick_ask_box(s, ui, base, ask_foc, spc_blue, spc_edge, p);
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .max_h(64.0 * e)
                .overflow_hidden()
                .opacity(e)
                .relative()
                .top(-4.0 * (1.0 - e))
                .child(box_el)
        );
    }

    let rng_vtx_key: i64 = if recent_only { 1 } else { 0 };
    card
        .child(kui::pro_view_transition(ui, turn_key(base, "sp-tr-vtx", turn_id), rng_vtx_key, plot_row))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Drag across weeks to ask about that stretch", "横向拖动即可针对所选周区间追问")).text_size(12.0).text_color(p.faint))
}

// --- Interactive Savings Plan Card (Draggable Role.Slider Tracks + pro_rolling_value + Live 6-Month Forecast) ---

fn render_plan_card(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    turn_id: const u8[:],
    now_dollars: f64,
    months: const u8[..12][:],
    monthly_growth: f64,
    levers: const SpendLever[:],
    col_w: f32,
    narrow: bool,
    spc_blue: kgpui::Hsla,
    spc_good: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let proj = compute_plan_projection(now_dollars, months.len, monthly_growth, levers);
    let base_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.28) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    // Spring-morphed planned curve points (0.28s)
    var plan_f32: f32[..8] = [];
    for mi in 0..proj.planned_k.len {
        plan_f32.push(kui::pro_spring_f32(ui, turn_idx_key(base, "plan-pt", turn_id, mi), proj.planned_k[mi] as f32, 0.28));
    }

    let fcast_id = turn_key(base, "plan-fcast-box", turn_id);
    let measured_fw = ui.bounds_of(fcast_id).size.width;
    let est_fw = max(140.0, col_w - 76.0);
    let bw: f32 = if measured_fw > 8.0 { measured_fw } else { est_fw };
    let bh: f32 = 136.0;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if bw > 8.0 && plan_f32.len >= 2 {
        let min_v: f32 = 20.0;
        let span: f32 = 60.0; // 20..80
        let denom: f32 = plan_f32.len - 1;

        for gi in 0..3 {
            let gy = (gi * 0.5) * bh;
            pb.reset();
            pb.move_to(kui_ui::point(0.0, gy));
            pb.line_to(kui_ui::point(bw, gy));
            pb.stroke_into(dl, 1.0, grid_stroke, false);
        }

        // Pixel-length dashed baseline trajectory (1.3px, 3.5px dash / 3.0px gap)
        for i in 0..(proj.baseline_k.len - 1) {
            let x0 = (i / denom) * bw;
            let y0 = (1.0 - kui_ui::clamp01(((proj.baseline_k[i] as f32) - min_v) / span)) * bh;
            let x1 = ((i + 1) / denom) * bw;
            let y1 = (1.0 - kui_ui::clamp01(((proj.baseline_k[i + 1] as f32) - min_v) / span)) * bh;
            paint_dashed_segment(dl, pb, x0, y0, x1, y1, base_stroke, 1.3, 3.5, 3.0);
        }

        // Vertical linear gradient area fill (spc_blue@0.18 -> 0.0)
        var xs: f32[..8] = [];
        var ys: f32[..8] = [];
        for i in 0..plan_f32.len {
            xs.push((i / denom) * bw);
            ys.push((1.0 - kui_ui::clamp01((plan_f32[i] - min_v) / span)) * bh);
        }
        paint_vertical_grad_area(dl, xs, ys, plan_f32.len, bh, spc_blue, 0.18);

        // Solid planned trajectory line (1.75px) + ringed end dot
        pb.reset();
        for i in 0..plan_f32.len {
            let pt = kui_ui::point(xs[i], ys[i]);
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.75, spc_blue, true);
        let last_i = plan_f32.len - 1;
        paint_ringed_dot(dl, pb, xs[last_i], ys[last_i], 4.0, 2.0, spc_blue, p.card);
    }

    let forecast_canvas = kui_ui::canvas_el(ui, bw, bh, dl.vertices);

    // Levers card with draggable Role.Slider tracks + capsule pro_switch
    var levers_card = kui_ui::div(ui)
        .w_full()
        .px_pad(if narrow { 14.0 } else { 16.0 })
        .py_pad(4.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(spc_edge)
        .flex_col();

    for li in 0..levers.len {
        let lv = levers[li];
        let save = lever_monthly_savings(lv);
        let active = lever_is_active(lv);
        let roll_save, roll_dy = kui::pro_rolling_value(ui, turn_idx_key(base, "lv-roll", turn_id, li), save);
        let show_zero = !active && roll_save <= 1.0;
        let save_lbl: u8[..24] = if show_zero { buf24("$0/mo") } else { format_save_k_mo(roll_save, true) };
        let save_el = kui_ui::div(ui)
            .flex_none()
            .overflow_hidden()
            .child(
                kui_ui::text_el(ui, save_lbl)
                    .relative()
                    .top(roll_dy)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(if active { spc_good } else { p.faint })
                    .whitespace_nowrap()
            );

        match lv.kind {
            Range r => {
                let max_p: f64 = max(1.0, r.max_pct as f64);
                let pct_ratio = kui_ui::clamp01((lv.value / max_p) as f32);
                let is_drag = s.dragging_slider && s.dragging_slider_turn_id == turn_id && s.dragging_slider_idx == li;
                let sid = slider_eid(base, turn_id, li);
                let anim_ratio = kui_ui::clamp01(kui::pro_spring_f32(
                    ui,
                    turn_idx_key(base, "lever-fill", turn_id, li),
                    pct_ratio,
                    if is_drag { 0.09 } else { 0.24 },
                ));
                let thumb_scale = min(1.25, max(0.9, kui::pro_spring_f32(
                    ui,
                    turn_idx_key(base, "lever-th", turn_id, li),
                    if is_drag { 1.12 } else { 1.0 },
                    0.15,
                )));
                let thumb_sz = 16.0 * thumb_scale;

                let track_b = ui.bounds_of(sid);
                let track_w: f32 = if track_b.size.width > 8.0 { track_b.size.width } else { max(120.0, col_w - 86.0) };
                let thumb_left = anim_ratio * track_w - thumb_sz * 0.5;
                let pct_i = floor(lv.value + 0.5) as i64;
                let pct_txt: u8[>..] = str(pct_i, "%");

                var row = kui_ui::div(ui)
                    .w_full()
                    .py_pad(14.0)
                    .flex_col()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .justify_between()
                            .gap(16.0)
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w_0()
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, lv.label).text_size(13.5).font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, lv.detail).text_size(12.5).text_color(p.muted))
                            )
                            .child(save_el)
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(12.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(sid)
                                    .role(kgpui::Role.Slider)
                                    .aria_label(lv.label)
                                    .tab_index(0)
                                    .relative()
                                    .flex_1()
                                    .h(20.0)
                                    .flex_row()
                                    .items_center()
                                    .focus_ring(p.focus)
                                    .cursor_pointer()
                                    .child(
                                        kui_ui::div(ui)
                                            .w_full()
                                            .h(4.0)
                                            .rounded(2.0)
                                            .bg(p.ink.opacity(0.10))
                                            .overflow_hidden()
                                            .child(kui_ui::div(ui).h_full().w_pct(anim_ratio).rounded(2.0).bg(spc_blue))
                                    )
                                    .child(
                                        kui_ui::div(ui)
                                            .absolute()
                                            .left(thumb_left)
                                            .top((20.0 - thumb_sz) * 0.5)
                                            .size(thumb_sz)
                                            .rounded_full()
                                            .bg(kui_ui::rgb(0xFFFFFF))
                                            .border_1()
                                            .border_color(kgpui::hsla(0.0, 0.0, 0.0, 0.20))
                                    )
                            )
                            .child(kui_ui::text_el(ui, pct_txt).w(36.0).flex_none().text_right().text_size(12.5).text_color(p.text))
                    );
                if li > 0 { row = row.border_t_1().border_color(spc_edge); }
                levers_card = levers_card.child(row);
            },
            Switch => {
                let checked = lv.value >= 0.5;
                let sw_id = switch_eid(base, turn_id, li);
                let rm = kui::disabled_motion() || ui.reduced_motion;
                let pos = kui::pro_phase(ui, kui_ui::eid_child(sw_id, "pos"), checked, 0.28, 0.28);
                let tint = kui::pro_phase(ui, kui_ui::eid_child(sw_id, "tint"), checked, 0.22, 0.22);
                let hov = kui::pro_snappy(ui, kui_ui::eid_child(sw_id, "hov"), ui.is_hovered(sw_id));
                let pressed = ui.control_pressed(sw_id) && ui.is_hovered(sw_id);
                let extra: f32 = if rm { 0.0 } else { 3.5 * kui::pro_snappy(ui, kui_ui::eid_child(sw_id, "str"), pressed) };
                let off_track = if p.dark { kui_ui::rgb(0x3A3A3F) } else { kui_ui::rgb(0xE2E2E2) };
                let off_hover = kui::pro_mix_color(off_track, p.ink, 0.08 * hov);
                let track_bg = kui::pro_mix_color(off_hover, p.primary, tint);
                let thumb_bg = kui::pro_mix_color(kgpui::white(), p.on_primary, tint);
                let thumb_x = 2.0 + pos * (14.0 - extra);

                var thumb = kui_ui::div(ui)
                    .absolute()
                    .left(thumb_x)
                    .top(2.0)
                    .w(16.0 + extra)
                    .h(16.0)
                    .rounded_full()
                    .bg(thumb_bg);
                if !p.dark { thumb = thumb.shadow_sm(); }

                let sw_el = kui_ui::div(ui)
                    .id_u64(sw_id)
                    .role(kgpui::Role.Switch)
                    .aria_label(lv.label)
                    .tab_index(0)
                    .checked(checked)
                    .relative()
                    .flex_none()
                    .w(34.0)
                    .h(20.0)
                    .rounded_full()
                    .bg(track_bg)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .child(thumb);

                var row = kui_ui::div(ui)
                    .w_full()
                    .py_pad(14.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(14.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .gap(2.0)
                            .child(kui_ui::text_el(ui, lv.label).text_size(13.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, lv.detail).text_size(12.5).text_color(p.muted))
                    )
                    .child(save_el)
                    .child(sw_el);
                if li > 0 { row = row.border_t_1().border_color(spc_edge); }
                levers_card = levers_card.child(row);
            },
        }
    }

    // Forecast card
    var months_row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between();
    for m in months {
        months_row = months_row.child(kui_ui::text_el(ui, m).text_size(11.0).text_color(p.muted));
    }

    let forecast_card = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .pt(14.0)
        .pb(10.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(spc_edge)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Six-month spend forecast", "未来六个月成本预测")).text_size(12.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(spc_blue))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "With plan", "应用方案后")).text_size(12.0).text_color(p.muted))
                        )
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(1.0).bg(base_stroke))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Current trajectory", "原增长趋势")).text_size(12.0).text_color(p.muted))
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .h(136.0)
                        .flex_none()
                        .flex_col()
                        .justify_between()
                        .items_end()
                        .child(kui_ui::text_el(ui, "$80K").text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$50K").text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$20K").text_size(11.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(8.0)
                        .child(kui_ui::div(ui).id_u64(fcast_id).w_full().h(136.0).child(forecast_canvas))
                        .child(months_row)
                )
        );

    // Summary bar with pro_rolling_value monthly & 6-month savings + spring meter + Apply button
    let roll_mo, dy_mo = kui::pro_rolling_value(ui, turn_key(base, "plan-roll-mo", turn_id), proj.monthly_save);
    let roll_6m, dy_6m = kui::pro_rolling_value(ui, turn_key(base, "plan-roll-6m", turn_id), proj.six_mo_save);
    let mo_str = format_save_k_mo(roll_mo, false);
    let six_k = floor(max(0.0, roll_6m / 1000.0) + 0.5) as i64;
    var six_str: u8[..40] = [];
    format(six_str, "· $", six_k, "K over 6 months");

    let save_capture_ratio: f32 = if now_dollars > 0.0 {
        kui_ui::clamp01((proj.monthly_save / (now_dollars * 0.50)) as f32)
    } else {
        0.0
    };

    let summary_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(2.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Saves", "预计节省")).text_size(13.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).overflow_hidden().child(
                        kui_ui::text_el(ui, mo_str)
                            .relative()
                            .top(dy_mo)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
                )
                .child(
                    kui_ui::div(ui).overflow_hidden().child(
                        kui_ui::text_el(ui, six_str)
                            .relative()
                            .top(dy_6m)
                            .text_size(13.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
                )
                .child(
                    kui_ui::div(ui).w(64.0).flex_none().child(kui::pro_spring_bar_keyed(
                        ui,
                        turn_key(base, "plan-save-bar", turn_id),
                        save_capture_ratio,
                        spc_good,
                        p.chip,
                        4.5,
                        2.25,
                    ))
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(turn_key(base, "apply-plan", turn_id))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Turn into rules", "生成路由规则"))
                .tab_index(0)
                .h(30.0)
                .px_pad(14.0)
                .rounded(9.0)
                .bg(p.primary)
                .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Turn into rules", "生成路由规则")).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(12.0)
        .child(levers_card)
        .child(forecast_card)
        .child(summary_bar)
}

// --- Turn Renderer ---

fn render_turn(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    turn: const SpendTurn&,
    col_w: f32,
    narrow: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let spc_blue = if p.dark { kui_ui::rgb(0x4FB0FE) } else { kui_ui::rgb(0x0190FE) };
    let spc_good = if p.dark { kui_ui::rgb(0x7DCF9F) } else { kui_ui::rgb(0x1E7A47) };
    let spc_bad = if p.dark { kui_ui::rgb(0xFF8A7A) } else { kui_ui::rgb(0xD72400) };
    let spc_edge = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };

    match turn {
        User u => {
            var wrap = kui_ui::div(ui).w_full().flex_col().items_end().gap(4.0);
            if u.has_quote && u.quote.len > 0 {
                let q_banner = border_l_2(
                    kui_ui::div(ui)
                        .max_w(col_w * 0.82)
                        .pl(8.0)
                        .pr(10.0)
                        .py_pad(3.0)
                        .rounded(8.0)
                        .bg(spc_blue.opacity(0.08))
                        .border_color(spc_blue)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Sliders, 13.0, spc_blue).flex_none())
                        .child(kui_ui::text_el(ui, u.quote).text_size(12.5).line_height(18.0).text_color(p.text))
                );
                wrap = wrap.child(q_banner);
            }
            wrap.child(
                kui_ui::div(ui)
                    .max_w(col_w * 0.80)
                    .px_pad(14.0)
                    .py_pad(9.0)
                    .rounded(16.0)
                    .bg(p.chip)
                    .child(kui_ui::text_el(ui, u.text).text_size(14.0).line_height(21.0).text_color(p.ink))
            )
        },
        Assistant a => {
            let mark_color = if p.dark { kui_ui::rgba(0x4D8DFFD9) } else { kui_ui::rgba(0x0060E2C7) };
            let tid = a.id;

            // Thinking state before first character streams
            if a.streaming && a.text.len == 0 {
                var thinking = kui_ui::div(ui).w_full().flex_row().items_center().gap(12.0);
                if !narrow {
                    thinking = thinking.child(planner_pixel_mark(ui, mark_color, true, elapsed_ms, reduced));
                }
                return thinking.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Reading your usage…", "正在读取模型用量与账单…"))
                        .text_size(13.0)
                        .text_color(p.muted)
                );
            }

            // Header row: [16px pixel mark + 12px gap] + prose (offset +28px on desktop)
            // Outputs below are full-width (aligning flush-left with the 3x3 pixel mark, exact -28px relative to prose)
            var head_row = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(if narrow { 0.0 } else { 12.0 });
            if !narrow {
                head_row = head_row.child(
                    kui_ui::div(ui)
                        .id_u64(turn_key(base, "pmark", tid))
                        .mt(3.0)
                        .flex_none()
                        .child(planner_pixel_mark(ui, mark_color, a.streaming, elapsed_ms, reduced))
                );
            }
            var prose_buf: u8[..328] = [];
            prose_buf.append(a.text);
            if a.streaming { prose_buf.append("▍"); }
            head_row = head_row.child(
                kui_ui::div(ui)
                    .id_u64(turn_key(base, "prose", tid))
                    .flex_1()
                    .min_w_0()
                    .child(kui_ui::text_el(ui, prose_buf).text_size(14.0).line_height(22.0).text_color(p.ink))
            );

            var turn_col = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(16.0)
                .child(head_row);

            if !a.streaming {
                var out_col = kui_ui::div(ui).w_full().flex_col().gap(16.0).min_w_0();

                // 1. KPI cards (desktop: 3-col row; mobile: 1 full + 2 half stacked)
                if a.kpis.len > 0 {
                    let kpi_el = if narrow {
                        var rows = kui_ui::div(ui).id_u64(turn_key(base, "kpi-row", tid)).w_full().flex_col().gap(8.0);
                        if a.kpis.len == 3 {
                            rows = rows
                                .child(render_kpi_card(ui, a.kpis[0], spc_edge, spc_good, spc_bad, p).id_u64(turn_idx_key(base, "kpi", tid, 0)))
                                .child(
                                    kui_ui::div(ui)
                                        .w_full()
                                        .flex_row()
                                        .gap(8.0)
                                        .child(kui_ui::div(ui).flex_1().min_w_0().child(render_kpi_card(ui, a.kpis[1], spc_edge, spc_good, spc_bad, p).id_u64(turn_idx_key(base, "kpi", tid, 1))))
                                        .child(kui_ui::div(ui).flex_1().min_w_0().child(render_kpi_card(ui, a.kpis[2], spc_edge, spc_good, spc_bad, p).id_u64(turn_idx_key(base, "kpi", tid, 2))))
                                );
                        } else {
                            for ki in 0..a.kpis.len {
                                rows = rows.child(render_kpi_card(ui, a.kpis[ki], spc_edge, spc_good, spc_bad, p).id_u64(turn_idx_key(base, "kpi", tid, ki)));
                            }
                        }
                        rows
                    } else {
                        var row = kui_ui::div(ui).id_u64(turn_key(base, "kpi-row", tid)).w_full().flex_row().gap(10.0);
                        for ki in 0..a.kpis.len {
                            row = row.child(kui_ui::div(ui).flex_1().min_w_0().child(render_kpi_card(ui, a.kpis[ki], spc_edge, spc_good, spc_bad, p).id_u64(turn_idx_key(base, "kpi", tid, ki))));
                        }
                        row
                    };
                    out_col = out_col.child(kpi_el);
                }

                // 2. Inline chart / planner
                match a.chart {
                    Split sp => {
                        out_col = out_col.child(render_split_card(
                            s, ui, base, tid,
                            sp.title, sp.has_prev_total, sp.previous_total,
                            sp.has_since_label, sp.since_label,
                            sp.groups, sp.has_alt_tabs, sp.alt_tab0, sp.alt_tab1, sp.alt_groups,
                            narrow, spc_blue, spc_edge, p,
                        ));
                    },
                    Trend tr_ch => {
                        out_col = out_col.child(render_trend_card(
                            s, ui, base, tid,
                            a.has_caption, a.caption,
                            tr_ch.labels, tr_ch.current, tr_ch.previous,
                            tr_ch.has_mark, tr_ch.mark,
                            col_w, narrow, spc_blue, spc_edge, reduced, p,
                        ));
                    },
                    Plan pl => {
                        out_col = out_col.child(render_plan_card(
                            s, ui, base, tid,
                            pl.now_dollars, pl.months, pl.monthly_growth, pl.levers,
                            col_w, narrow, spc_blue, spc_good, spc_edge, p,
                        ));
                    },
                    None => {},
                }

                // 3. Footer (sources + SQL toggle + action icons)
                let now = kui_ui::now_secs();
                let is_copied = s.has_copied_turn && s.copied_turn_id == tid && (now - s.copied_at) < 1.8;
                let sql_open = has_turn_flag(s.expanded_sql_turns, tid);

                var src_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
                if a.sources.len > 0 {
                    src_row = src_row.child(kui_ui::text_el(ui, kui::tr(ui, "From", "数据来自")).text_size(12.0).text_color(p.muted));
                    for si in 0..a.sources.len {
                        let src = a.sources[si];
                        src_row = src_row.child(
                            kui_ui::div(ui)
                                .id_u64(turn_idx_key(base, "src", tid, si))
                                .role(kgpui::Role.Button)
                                .aria_label(src)
                                .tab_index(0)
                                .h(20.0)
                                .px_pad(7.0)
                                .rounded(6.0)
                                .bg(p.chip)
                                .hover_bg(p.chip_hover)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, src).text_size(12.0).text_color(p.text).whitespace_nowrap())
                        );
                    }
                }
                src_row = src_row.child(
                    kui_ui::div(ui)
                        .id_u64(turn_key(base, "sql-btn", tid))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "SQL & methodology", "查询与口径"))
                        .tab_index(0)
                        .h(20.0)
                        .px_pad(7.0)
                        .rounded(6.0)
                        .bg(if sql_open { p.accent_soft } else { p.chip })
                        .hover_bg(p.chip_hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "SQL & methodology", "查询与口径")).text_size(11.5).text_color(if sql_open { spc_blue } else { p.muted }).whitespace_nowrap())
                        .child(kui::pro_icon(ui, if sql_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, if sql_open { spc_blue } else { p.muted }))
                );

                let regen_btn = kui_ui::div(ui)
                    .id_u64(turn_key(base, "act-regen", tid))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Regenerate", "重新生成"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 14.5, p.muted));

                let foot = kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(src_row)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(2.0)
                            .child(action_icon_btn(
                                ui,
                                turn_key(base, "act-copy", tid),
                                if is_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy answer", "复制回答") },
                                if is_copied { CHECK_LINE_SVG } else { COPY_OVERLAP_SVG },
                                is_copied,
                                p,
                            ))
                            .child(action_icon_btn(
                                ui,
                                turn_key(base, "act-dl", tid),
                                kui::tr(ui, "Open spend ledger", "打开用量账单"),
                                DOWNLOAD_ARROW_SVG,
                                false,
                                p,
                            ))
                            .child(action_icon_btn(
                                ui,
                                turn_key(base, "act-like", tid),
                                kui::tr(ui, "Good answer", "回答有帮助"),
                                THUMBS_UP_SVG,
                                a.liked,
                                p,
                            ))
                            .child(regen_btn)
                    );
                out_col = out_col.child(foot);

                // 4. SQL & methodology fold drawer (0.24s pro_fold, UI sans font 11.5/17 matching rs:1716-1717)
                let sql_amt = kui::pro_phase(ui, turn_key(base, "sql-fold-ph", tid), sql_open, 0.24, 0.18);
                if sql_open || sql_amt > 0.003 {
                    let sql_snippet = sql_for_turn(tid);
                    let copy_sql_btn = kui_ui::div(ui)
                        .id_u64(turn_key(base, "copy-sql", tid))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Copy SQL", "复制 SQL"))
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(9.0)
                        .rounded(7.0)
                        .bg(p.card)
                        .hover_bg(p.chip_hover)
                        .border_1()
                        .border_color(p.line_strong)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.0, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Copy SQL", "复制 SQL")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
                    let sql_card = kui_ui::div(ui)
                        .w_full()
                        .p(12.0)
                        .rounded(11.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(spc_edge)
                        .flex_col()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(8.0)
                                .child(
                                    kui_ui::text_el(ui, kui::tr(
                                        ui,
                                        "Usage telemetry query · billed input/cache/output rates",
                                        "监控用量查询 · 按输入/缓存/输出实际单价折算",
                                    )).text_size(11.5).font_medium().text_color(p.muted)
                                )
                                .child(copy_sql_btn)
                        )
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .px_pad(10.0)
                                .py_pad(8.0)
                                .rounded(8.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line_soft)
                                .child(kui_ui::text_el(ui, sql_snippet).text_size(11.5).line_height(17.0).text_color(p.text))
                        );
                    out_col = out_col.child(kui::pro_fold(ui, turn_key(base, "sql-fold", tid), sql_amt, 104.0, sql_card));
                }

                // 5. Follow-up chips on EVERY assistant turn with `next`
                if a.next.len > 0 {
                    var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
                    for ni in 0..a.next.len {
                        let prompt = a.next[ni];
                        chips = chips.child(
                            kui_ui::div(ui)
                                .id_u64(turn_idx_key(base, "next", tid, ni))
                                .role(kgpui::Role.Button)
                                .aria_label(prompt)
                                .tab_index(0)
                                .min_h(30.0)
                                .pl(12.0)
                                .pr(10.0)
                                .py_pad(5.0)
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(spc_edge)
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, prompt).text_size(13.0).line_height(20.0).text_color(p.text).whitespace_nowrap())
                                .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.faint))
                        );
                    }
                    out_col = out_col.child(chips);
                }

                let out_vtx = kui::pro_view_transition(ui, turn_key(base, "turn-out-vtx", tid), 1, out_col);
                turn_col = turn_col.child(out_vtx);
            } else {
                let _ = kui::pro_view_transition(ui, turn_key(base, "turn-out-vtx", tid), 0, kui_ui::div(ui));
            }
            turn_col
        },
    }
}

// --- Persistent Multiline Composer & Floating Popovers ---

fn render_composer_popover(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    active_menu: ComposerMenu,
    p: kui::ProPalette,
) -> kui_ui::El {
    match active_menu {
        Add => {
            let add_apps: const u8[:][4] = ["Claude", "OpenAI", "Google Drive", "Slack"];
            var card = kui_ui::div(ui)
                .id_u64(key(base, "spc-add-menu"))
                .role(kgpui::Role.Menu)
                .w(228.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.5).text_color(p.muted))
                );
            for ai in 0..4 {
                card = card.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "spc-add"), ai))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(add_apps[ai])
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .cursor_pointer()
                        .child(kui::pro_app_tile(ui, add_apps[ai], 18.0))
                        .child(kui_ui::text_el(ui, add_apps[ai]).text_size(13.0).text_color(p.ink))
                );
            }
            ui.nodes[card.idx].style.stop_propagation = true;
            card
        },
        Approval => {
            let pol_modes: SpendApprovalMode[3] = [
                SpendApprovalMode.RequestApproval,
                SpendApprovalMode.AutoReads,
                SpendApprovalMode.FullAutonomy,
            ];
            let sel_pi: i64 = match s.approval_mode { RequestApproval => 0, AutoReads => 1, FullAutonomy => 2 };
            let pol_surf = key(base, "spc-pol-pill");
            let sel_id = kui_ui::eid_index(key(base, "spc-pol"), sel_pi);
            let pill_ready = ui.bounds_of(pol_surf).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(pol_surf)
                .relative()
                .flex_col()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, pol_surf, sel_id, 7.0, p.select, kgpui::transparent_black(), false));
            for pi in 0..3 {
                let chosen = sel_pi == pi;
                let is_alert = pi == 2;
                var row = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "spc-pol"), pi))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(approval_label(ui, pol_modes[pi]))
                    .tab_index(0)
                    .selected(chosen)
                    .relative()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .bg(if chosen && !pill_ready { p.select } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, approval_label(ui, pol_modes[pi])).text_size(13.0).text_color(if is_alert { p.red_ink } else { p.ink }));
                if !chosen { row = row.hover_bg(p.hover); }
                if chosen { row = row.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
                list = list.child(row);
            }
            let card = kui_ui::div(ui)
                .id_u64(key(base, "spc-approval-menu"))
                .role(kgpui::Role.ListBox)
                .w(248.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批策略变更？")).text_size(11.5).text_color(p.muted))
                )
                .child(list);
            ui.nodes[card.idx].style.stop_propagation = true;
            card
        },
        Model => {
            let sel_mi = min(3, max(0, s.selected_model));
            let mdl_surf = key(base, "spc-mdl-pill");
            let sel_id = kui_ui::eid_index(key(base, "spc-mdl"), sel_mi);
            let pill_ready = ui.bounds_of(mdl_surf).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

            var card = kui_ui::div(ui)
                .id_u64(mdl_surf)
                .role(kgpui::Role.ListBox)
                .w(210.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .relative()
                .flex_col()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, mdl_surf, sel_id, 7.0, p.select, kgpui::transparent_black(), false));
            for mi in 0..4 {
                let chosen = sel_mi == mi;
                let nm = model_name(mi);
                var row = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "spc-mdl"), mi))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(nm)
                    .tab_index(0)
                    .selected(chosen)
                    .relative()
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .bg(if chosen && !pill_ready { p.select } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, nm).text_size(13.0).text_color(p.ink));
                if !chosen { row = row.hover_bg(p.hover); }
                if chosen { row = row.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
                card = card.child(row);
            }
            ui.nodes[card.idx].style.stop_propagation = true;
            card
        },
        None => kui_ui::div(ui),
    }
}

fn render_composer(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let col_pad: f32 = if narrow { 12.0 } else { 24.0 };
    let trimmed = trim_ws(s.composer_editor.value);
    let can_send = trimmed.len > 0 && !s.loading;
    let cur_model = model_name(min(3, max(0, s.selected_model)));

    let pol_fg = if s.approval_mode == SpendApprovalMode.FullAutonomy { p.red_ink } else { p.muted };
    let comp_focused = ui.is_focused(s.composer_editor.id);

    let send_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "spc-send-t"), if can_send { 1.0 } else { 0.0 }, 0.18));
    let focus_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "spc-focus-t"), if comp_focused { 1.0 } else { 0.0 }, 0.18));
    let send_bg = kui::pro_mix_color(p.chip, p.primary, send_t);
    let send_fg = kui::pro_mix_color(p.faint, p.on_primary, send_t);
    let box_border = kui::pro_mix_color(p.line, p.line_strong, focus_t);

    // Floating popover (NEVER shifts composer layout: zero-height anchor + absolute().overlay().bottom(8))
    let menu_open = s.open_menu != ComposerMenu.None;
    let active_menu = if menu_open { s.open_menu } else { s.last_menu };
    let menu_amt = kui::pro_phase(ui, key(base, "spc-menu-pres"), menu_open, 0.18, 0.13);

    var comp_inner = kui_ui::div(ui)
        .relative()
        .w_full()
        .max_w(760.0)
        .flex_col();

    if menu_open || menu_amt > 0.003 {
        let e = kui::pro_ease(menu_amt);
        let menu_key: i64 = match active_menu { Add => 1, Approval => 2, Model => 3, None => 0 };
        let menu_card = render_composer_popover(s, ui, base, active_menu, p);
        let animated_pop = kui_ui::div(ui)
            .relative()
            .top(6.0 * (1.0 - e))
            .opacity(e)
            .child(kui::pro_view_transition(ui, key(base, "spc-menu-vtx"), menu_key, menu_card));
        var anchored = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .bottom(8.0)
            .child(animated_pop);
        if active_menu == ComposerMenu.Model { anchored = anchored.right(0.0); } else { anchored = anchored.left(0.0); }
        comp_inner = comp_inner.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchored));
    }

    // Right tools: Voice recording (10 bars + live elapsed 0:ss) OR Model + Mic + Send
    let right_tools = if s.recording {
        let secs: i64 = if s.recording_started >= 0.0 {
            max(0, (kui_ui::now_secs() - s.recording_started) as i64)
        } else {
            0
        };
        let mins = secs / 60;
        let rem_s = secs % 60;
        var timer_txt: u8[..16] = [];
        if rem_s < 10 {
            format(timer_txt, mins, ":0", rem_s);
        } else {
            format(timer_txt, mins, ":", rem_s);
        }
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(2.5);
        for bi in 0..10 {
            let bh: f32 = if reduced {
                8.0
            } else {
                4.0 + 11.0 * abs(sin(elapsed_ms / 170.0 + bi * 0.65))
            };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        let rec_cancel = kui_ui::div(ui)
            .id_u64(key(base, "spc-rec-cancel"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Cancel voice", "取消录音"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.5, p.muted));
        let rec_done = kui_ui::div(ui)
            .id_u64(key(base, "spc-rec-done"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Use transcript", "使用语音转写"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(8.0)
            .bg(p.primary)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 14.0, 24.0, p.on_primary));
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(bars)
            .child(kui_ui::text_el(ui, timer_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(rec_cancel)
            .child(rec_done)
    } else {
        let mdl_btn = kui_ui::div(ui)
            .id_u64(key(base, "spc-model-btn"))
            .role(kgpui::Role.Button)
            .aria_label(cur_model)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(6.0)
            .rounded(8.0)
            .bg(if s.open_menu == ComposerMenu.Model { p.chip } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(4.0)
            .cursor_pointer()
            .child(kui_ui::text_el(ui, cur_model).text_size(13.0).text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));
        let mic_btn = kui_ui::div(ui)
            .id_u64(key(base, "spc-mic-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Dictate", "语音输入"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.5, p.muted));
        var send_btn = kui_ui::div(ui)
            .id_u64(key(base, "spc-send-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Send message", "发送"))
            .tab_index(0)
            .size(28.0)
            .ml(2.0)
            .flex_none()
            .rounded(8.0)
            .bg(send_bg)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, send_fg));
        if can_send { send_btn = send_btn.cursor_pointer(); }
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(mdl_btn)
            .child(mic_btn)
            .child(send_btn)
    };

    // Attachments fold row (ordered list preserved!)
    let att_open = s.attachments.len > 0;
    let att_amt = kui::pro_phase(ui, key(base, "spc-att-ph"), att_open, 0.24, 0.18);

    let plus_btn = kui_ui::div(ui)
        .id_u64(key(base, "spc-plus-btn"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Add", "添加"))
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .bg(if s.open_menu == ComposerMenu.Add { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.5, if s.open_menu == ComposerMenu.Add { p.ink } else { p.muted }));

    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "spc-approval-btn"))
        .role(kgpui::Role.Button)
        .aria_label(approval_label(ui, s.approval_mode))
        .tab_index(0)
        .h(28.0)
        .pl(8.0)
        .pr(10.0)
        .rounded(8.0)
        .bg(if s.open_menu == ComposerMenu.Approval { p.chip } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg));
    if !narrow {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, s.approval_mode)).text_size(13.0).text_color(pol_fg).whitespace_nowrap());
    }

    var comp_card = kui_ui::div(ui)
        .id_u64(key(base, "spc-composer-card"))
        .w_full()
        .pt(14.0)
        .px_pad(10.0)
        .pb(10.0)
        .rounded(16.0)
        .bg(if p.dark { kui_ui::rgb(0x1C1C1E) } else { p.card })
        .border_1()
        .border_color(box_border)
        .flex_col()
        .gap(12.0);

    if att_open || att_amt > 0.003 {
        let items = if s.attachments.len > 0 { s.attachments } else { s.last_attachments };
        var att_row = kui_ui::div(ui).px_pad(4.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..items.len {
            att_row = att_row.child(
                kui_ui::div(ui)
                    .h(22.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, items[ai]).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "spc-att-rm"), ai))
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Remove attachment", "移除附件"))
                            .tab_index(0)
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
                    )
            );
        }
        comp_card = comp_card.child(kui::pro_fold(ui, key(base, "spc-att-fold"), att_amt, 24.0, att_row));
    }

    let ph = kui::tr(ui, "Ask about spend, models or teams…", "询问 AI 成本、模型占比或团队用量…");
    comp_card = comp_card
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(4.0)
                .child(kui::input_multi(
                    ui,
                    s.composer_editor,
                    ph,
                    13.0,
                    20.0,
                    28.0,
                    120.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                ))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(plus_btn).child(appr_btn))
                .child(right_tools)
        );

    comp_inner = comp_inner.child(comp_card);

    kui_ui::div(ui)
        .flex_none()
        .w_full()
        .px_pad(col_pad)
        .pb(if narrow { 12.0 } else { 20.0 })
        .flex_col()
        .items_center()
        .child(comp_inner)
}

// --- Loading Skeleton & Empty Starter ---

fn render_loading_skeleton(ui: kui_ui::Ui&, narrow: bool, phase: f32) -> kui_ui::El {
    var kpi_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .gap(10.0)
        .child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.2)))
        .child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.25)));
    if !narrow {
        kpi_row = kpi_row.child(kui_ui::div(ui).flex_1().child(kui::pro_skeleton_bar_shimmer(ui, 200.0, 76.0, 12.0, phase + 0.3)));
    }
    kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .pt(32.0)
        .pb(24.0)
        .flex_col()
        .gap(28.0)
        .child(kui_ui::div(ui).w_full().flex_row().justify_end().child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 38.0, 16.0, phase)))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, phase))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .flex_col()
                                .gap(7.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 250.0 } else { 490.0 }, 14.0, 5.0, phase + 0.08))
                                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 180.0 } else { 320.0 }, 14.0, 5.0, phase + 0.14))
                        )
                )
                .child(kpi_row)
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 300.0 } else { 680.0 }, 246.0, 14.0, phase + 0.35))
        )
}

fn render_empty_starter(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let starters: const u8[:][4] = [
        "Where does our AI spend go?",
        "Where can we save?",
        "Show the trend",
        "Which team spends most?",
    ];
    var chips = kui_ui::div(ui).flex_row().flex_wrap().justify_center().gap(8.0);
    for si in 0..4 {
        chips = chips.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "starter"), si))
                .role(kgpui::Role.Button)
                .aria_label(starters[si])
                .tab_index(0)
                .min_h(30.0)
                .pl(12.0)
                .pr(10.0)
                .py_pad(5.0)
                .rounded(9.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, starters[si]).text_size(13.0).text_color(p.text).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.0, p.faint))
        );
    }
    kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .min_h(360.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(16.0)
        .child(kui::pro_empty_state(
            ui,
            kui::ProIcon.Coins,
            kui::tr(ui, "Ask about spend, models or teams", "分析 AI 成本、模型占比与节省空间"),
            kui::tr(
                ui,
                "Inspect provider spend, simulate model-routing and prompt-caching levers, and turn plans into live rules.",
                "查看各模型提供商成本占比，交互调节模型路由与提示词缓存比例，并一键生成路由策略。",
            ),
        ))
        .child(chips)
}

// --- Right-Hand Usage / Billing / Routing Rules Work Panel (Mounted in AppShell.inspector_panel) ---

fn render_work_panel_body(
    s: const AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El, const u8[:] {
    let kind = s.artifact_kind;
    let title: const u8[:] = match kind {
        UsageApi => kui::tr(ui, "Usage API · November", "Usage API · 11 月明细"),
        BillingInvoice => kui::tr(ui, "Billing · November", "账单汇总 · 11 月"),
        RoutingRules => kui::tr(ui, "model-routing.toml", "model-routing.toml"),
    };
    let kind_idx: i64 = match kind { UsageApi => 0, BillingInvoice => 1, RoutingRules => 2 };

    let tab_surf = key(base, "spc-art-pill");
    let sel_id = kui_ui::eid_index(key(base, "sp-art-tab"), kind_idx);
    let pill_ready = ui.bounds_of(tab_surf).size.width >= 1.0 && ui.bounds_of(sel_id).size.height >= 1.0;

    let tab_lbls: const u8[:][3] = ["Usage API", "Billing", kui::tr(ui, "Rules", "规则")];
    var tab_row = kui_ui::div(ui)
        .id_u64(tab_surf)
        .relative()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, tab_surf, sel_id, 6.0, p.chip, p.line, false));
    for ki in 0..3 {
        let on = kind_idx == ki;
        var tab = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(base, "sp-art-tab"), ki))
            .role(kgpui::Role.Tab)
            .aria_label(tab_lbls[ki])
            .tab_index(0)
            .selected(on)
            .relative()
            .h(26.0)
            .px_pad(9.0)
            .rounded(6.0)
            .bg(if on && !pill_ready { p.chip } else { kgpui::transparent_black() })
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, tab_lbls[ki])
                    .text_size(12.0)
                    .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if on { p.ink } else { p.muted })
                    .whitespace_nowrap()
            );
        if !on { tab = tab.hover_bg(p.hover); }
        tab_row = tab_row.child(tab);
    }

    let tabs = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(8.0)
        .border_b_1()
        .border_color(p.line_soft)
        .child(tab_row);

    let bar_tint = match kind {
        UsageApi => resolve_tone(SpendBarTone.Coral, p),
        BillingInvoice => p.blue,
        RoutingRules => p.green,
    };

    var card = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col();

    if kind_idx == 0 {
        let c1: const u8[:][6] = ["Claude Opus 5.5", "Claude Sonnet 5.5", "GPT-6", "Gemini 3 Pro", "Claude Haiku 5.5", "GPT-6 mini + Flash"];
        let c2: const u8[:][6] = ["$26,400", "$8,800", "$5,100", "$2,700", "$2,100", "$3,100"];
        let c3: const u8[:][6] = ["54.8%", "18.3%", "10.6%", "5.6%", "4.4%", "6.3%"];
        let rs: f32[6] = [0.92, 0.34, 0.21, 0.12, 0.09, 0.14];
        for ri in 0..6 {
            var r_el = kui_ui::div(ui)
                .w_full()
                .px_pad(11.0)
                .py_pad(9.0)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
                        .child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_spring_bar_keyed(ui, kui_ui::eid_index(key(base, "spc-art-bar"), ri), rs[ri], bar_tint, p.chip, 3.5, 2.0));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    } else if kind_idx == 1 {
        let c1: const u8[:][5] = ["Anthropic Enterprise", "OpenAI Platform", "Google Vertex AI", "Committed credits", "Net November total"];
        let c2: const u8[:][5] = ["$37,300", "$7,000", "$3,900", "-$4,000", "$44,200"];
        let c3: const u8[:][5] = ["+26% MoM", "+8% MoM", "+5% MoM", "Applied", "Due Dec 1"];
        let rs: f32[5] = [0.84, 0.19, 0.11, 0.10, 1.00];
        for ri in 0..5 {
            var r_el = kui_ui::div(ui)
                .w_full()
                .px_pad(11.0)
                .py_pad(9.0)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
                        .child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_spring_bar_keyed(ui, kui_ui::eid_index(key(base, "spc-art-bar"), ri), rs[ri], bar_tint, p.chip, 3.5, 2.0));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    } else {
        let c1: const u8[:][4] = ["classify / summarize", "repo context >= 16K", "overnight evals", "architecture / codegen"];
        let c2: const u8[:][4] = ["Sonnet 5.5", "Prompt cache", "Batch API", "Opus 5.5"];
        let c3: const u8[:][4] = ["-62% cost", "5m TTL", "-50% cost", "Unchanged"];
        let rs: f32[4] = [0.62, 0.45, 0.50, 1.00];
        for ri in 0..4 {
            var r_el = kui_ui::div(ui)
                .w_full()
                .px_pad(11.0)
                .py_pad(9.0)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
                        .child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_spring_bar_keyed(ui, kui_ui::eid_index(key(base, "spc-art-bar"), ri), rs[ri], bar_tint, p.chip, 3.5, 2.0));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    }

    let copy_btn = kui_ui::div(ui)
        .id_u64(key(base, "sp-art-copy"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Copy", "复制"))
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.card)
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(p.line_strong)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.0, p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Copy", "复制")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    let panel_inner = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Live workspace ledger", "工作区实时成本账本")).text_size(12.5).font_medium().text_color(p.ink))
                .child(copy_btn)
        )
        .child(card);

    let body = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(tabs)
        .child(kui::pro_view_transition(ui, key(base, "spc-art-vtx"), kind_idx, panel_inner));
    return body, title;
}

// --- Full Page & AppShell Renderer ---

fn render_page(
    s: AiChatSpendScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let narrow = page_w < 560.0;
    let col_pad: f32 = if narrow { 12.0 } else { 24.0 };
    let col_w = max(240.0, min(760.0, page_w - 2.0 * col_pad));

    // Pending scroll-to-bottom on new question submission
    let scroll_eid = key(base, "thread-scroll");
    if s.scroll_to_bottom_pending {
        s.scroll_to_bottom_pending = false;
        s.scroll_clamp_pending = true;
        ui.state_of(scroll_eid).scroll_y = 100000.0;
    } else if s.scroll_clamp_pending {
        s.scroll_clamp_pending = false;
        let col_h = ui.bounds_of(key(base, "thread-col")).size.height;
        let view_h = ui.bounds_of(scroll_eid).size.height;
        if col_h > 0.0 && view_h > 0.0 {
            let max_s = max(0.0, col_h - view_h);
            let rst .= ui.state_of(scroll_eid);
            if rst.scroll_y > max_s { rst.scroll_y = max_s; }
        }
    }

    let thread_state_key: i64 = if s.loading { 0 } else if s.empty || s.turns.len == 0 { 1 } else { 2 };
    let thread_inner = if s.loading {
        let phase: f32 = if reduced { 0.0 } else { (elapsed_ms / 1000.0) * 0.72 };
        render_loading_skeleton(ui, narrow, phase)
    } else if s.empty || s.turns.len == 0 {
        render_empty_starter(ui, base, p)
    } else {
        var col = kui_ui::div(ui)
            .id_u64(key(base, "thread-col"))
            .w_full()
            .max_w(760.0)
            .pt(if narrow { 44.0 } else { 32.0 })
            .pb(24.0)
            .flex_col()
            .gap(28.0);
        for ti in 0..s.turns.len {
            let t_el = render_turn(s, ui, base, s.turns[ti], col_w, narrow, elapsed_ms, reduced, p);
            col = col.child(t_el);
        }
        col
    };

    let thread_body = kui::pro_view_transition(ui, key(base, "thread-mode-vtx"), thread_state_key, thread_inner);
    let composer = render_composer(s, ui, base, narrow, elapsed_ms, reduced, p);

    var page = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h_0()
        .min_w_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(scroll_eid)
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .px_pad(col_pad)
                .flex_col()
                .items_center()
                .child(thread_body.flex_none().items_center())
        )
        .child(composer);

    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "spc-toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28)
        );
    }
    page
}

fn render(s: AiChatSpendScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }
    s.events.resize(0);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    s.advance_streaming(ui, reduced);
    s.update_interactions(ui, base, reduced);

    // Snapshot last-active states for smooth exit transitions
    if s.open_menu != ComposerMenu.None {
        s.last_menu = s.open_menu;
    }
    if s.attachments.len > 0 {
        s.last_attachments = s.attachments;
    }
    if s.has_hovered_point {
        s.has_last_hovered = true;
        s.last_hovered_turn_id = s.hovered_turn_id;
        s.last_hovered_idx = s.hovered_idx;
    }
    if s.active_pick.active && s.active_pick.ask_open {
        let foc, ok = s.current_focus_for_pick(s.active_pick);
        if ok {
            s.has_last_pick_focus = true;
            s.last_pick_turn_id = s.active_pick.turn_id;
            s.last_pick_is_bar = s.active_pick.is_bar;
            s.last_pick_focus = foc;
        }
    }

    let elapsed_ms: f32 = max(0.0, (kui_ui::now_secs() - s.boot_at) * 1000.0) as f32;

    if s.standalone {
        return s.render_page(ui, base, max(320.0, ui.viewport_w), elapsed_ms, reduced, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = s.has_artifact;
    let prev_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if s.shell.panel_open && !s.has_artifact {
        s.has_artifact = true;
        s.artifact_kind = SpendArtifactKind.UsageApi;
    }
    if prev_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if s.shell.panel_open && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(320.0, ui.viewport_w - side_w - insp_w - inset);
    let page = s.render_page(ui, base, page_w, elapsed_ms, reduced, p);

    // Always construct a valid panel El (`panel.idx >= 0`) so AppShell never falls back to built-in generic tabs
    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 && s.has_artifact {
        let insp_body, insp_title = render_work_panel_body(s, ui, base, p);
        panel = s.shell.inspector_panel(ui, shell_base, insp_title, kui::ProIcon.Coins, insp_body);
    }

    // Exact 4 sidebar groups matching sample_spend_nav_groups (ai_chat_spend.rs:4961-5002)
    let items: kui::ShellNavItem[11] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "nov-ai-spend", label: "AI spend in November", icon: kui::ProIcon.Coins },
        kui::ShellNavItem { id: "onboarding-draft", label: "Onboarding email draft", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "aug-calendar", label: "August content calendar", icon: kui::ProIcon.Thread },
    ];
    let groups: kui::ShellNavGroup[4] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Pinned", "已置顶"), start_idx: 3, count: 1 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: 4, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Chats", "最近对话"), start_idx: 8, count: 3 },
    ];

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

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let lbl = buf48(s.shell.last_event_arg);
        if lbl == "New chat" || lbl == "新建对话" {
            s.empty = true;
            ui.request_animation_frame();
        }
        s.emit_event(AiChatSpendEvent.Navigate { label: lbl });
    }
    root
}

// --- Session-Isolated Demo Entrypoint (`previews[16]` + `begin_demo`) ---

var previews: AiChatSpendScreen[16] = [AiChatSpendScreen { .. }; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("ai-chat-spend:preview") {
        s = new("ai-chat-spend");
    }
    s.render(ui)
}
